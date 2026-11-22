import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { chromium, devices } from 'playwright';

async function withReviewRoom(check) {
  const root = await mkdtemp(join(tmpdir(), 'sideskate-trick-review-'));
  const tool = fileURLToPath(new URL('../art/trick_review.py', import.meta.url));
  const ffmpeg = process.env.FFMPEG || 'ffmpeg';
  const src = join(root, 'input.webm');
  let server, browser;
  try {
    execFileSync(ffmpeg, ['-loglevel', 'error', '-f', 'lavfi', '-i', 'nullsrc=s=96x64:r=12,geq=lum=32+9*N:cb=128:cr=128',
      '-frames:v', '16', '-c:v', 'libvpx-vp9', src]);
    for (const revision of ['1', '2']) {
      execFileSync('python3', [tool, '--data', root, 'prepare', src, '--name', 'Ollie', '--revision', revision,
        '--fps', '12', '--frames', '16', '--pose', '2=Pop', '--pose', '10=Catch', '--ffmpeg', ffmpeg]);
    }
    server = spawn('python3', [tool, '--data', root, 'serve', '--port', '0'], { stdio: ['ignore', 'pipe', 'ignore'] });
    const lines = createInterface({ input: server.stdout });
    const first = await lines[Symbol.asyncIterator]().next();
    const url = first.value?.match(/http:\/\/127\.0\.0\.1:\d+\//)?.[0];
    assert.ok(url, 'Review room started');
    browser = await chromium.launch({ headless: true });
    await check(browser, url);
  } finally {
    await browser?.close();
    if (server && server.exitCode === null) {
      const closed = new Promise(resolve => server.once('close', resolve));
      server.kill();
      await closed;
    }
    await rm(root, { recursive: true, force: true });
  }
}

test('a note stays on the originally reviewed frame and revision', { timeout: 40000 }, () =>
  withReviewRoom(async (browser, url) => {
    const page = await browser.newPage();
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    await page.goto(url + '?take=ollie-v1&frame=2');
    await page.waitForSelector('main:not([hidden])');
    assert.equal(await page.locator('#readout').textContent(), 'Frame 2 / 15');
    await page.getByRole('button', { name: 'Next frame' }).click();
    await page.getByRole('textbox').fill('Bring the front foot down later.');
    await page.getByRole('button', { name: /Catch Frame 10/ }).click();
    assert.equal(await page.locator('#draft-frame').textContent(), 'Note on frame 3');
    await page.waitForFunction(() => !document.querySelector('video').seeking);
    // Every source frame is a distinct gray. Check the displayed pose against
    // its named thumbnail as well as the frame number shown by the controls.
    const shadeDifference = await page.evaluate(async () => {
      const still = document.querySelector('.pose[aria-pressed=true] img');
      await still.decode();
      const ctx = document.createElement('canvas').getContext('2d');
      const shade = image => {
        ctx.drawImage(image, 0, 0, 1, 1);
        return ctx.getImageData(0, 0, 1, 1).data[0];
      };
      return Math.abs(shade(still) - shade(document.querySelector('#picture')));
    });
    assert.ok(shadeDifference < 5, 'The paused recording matches the selected keyframe');
    await page.locator('#takes').selectOption('ollie-v2');
    await page.waitForSelector('main:not([hidden])');
    assert.equal(await page.getByRole('textbox').inputValue(), '');
    await page.locator('#takes').selectOption('ollie-v1');
    await page.getByRole('button', { name: 'Post note' }).click();
    await page.getByRole('link', { name: 'Frame 3' }).waitFor();
    await page.reload();
    await page.getByRole('link', { name: 'Frame 3' }).click();
    assert.equal(await page.locator('#readout').textContent(), 'Frame 3 / 15');
    assert.match(await page.locator('#notes').textContent(), /Bring the front foot down later/);
    await page.getByRole('button', { name: 'Play', exact: true }).click();
    await page.waitForFunction(() => Number(document.querySelector('#scrub').value) >= 5);
    await page.getByRole('button', { name: 'Pause', exact: true }).click();
    await page.locator('#takes').selectOption('ollie-v2');
    await page.getByText('No notes on this revision yet.').waitFor();
    assert.deepEqual(errors, []);
  }));

test('a phone can loop the clip, replay from the end and play after scrubbing to zero', { timeout: 40000 }, () =>
  withReviewRoom(async (browser, url) => {
    const page = await browser.newPage(devices['Pixel 7']);
    // Embedded WebKit can advertise frame callbacks while delivering none after a seek.
    await page.addInitScript(() => { HTMLVideoElement.prototype.requestVideoFrameCallback = () => 1; });
    await page.goto(url + '?take=ollie-v1&frame=0');
    await page.locator('main:not([hidden])').waitFor();
    const media = await page.locator('video').evaluate(video => video.currentSrc);
    const full = await page.request.get(media);
    const bytes = await full.body();
    const range = await page.request.get(media, { headers: { Range: 'bytes=0-1' } });
    assert.equal(range.status(), 206);
    assert.equal(range.headers()['content-range'], 'bytes 0-1/' + bytes.length);
    assert.deepEqual(await range.body(), bytes.subarray(0, 2));
    const tail = await page.request.get(media, { headers: { Range: 'bytes=-8' } });
    assert.deepEqual(await tail.body(), bytes.subarray(-8));
    const outside = await page.request.get(media, { headers: { Range: 'bytes=' + bytes.length + '-' } });
    assert.equal(outside.status(), 416);

    const next = await page.getByRole('button', { name: 'Next frame' }).boundingBox();
    const x = next.x + next.width / 2, y = next.y + next.height / 2;
    await page.touchscreen.tap(x, y);
    await page.touchscreen.tap(x, y);
    assert.equal(await page.locator('#readout').textContent(), 'Frame 2 / 15');
    assert.equal(await page.evaluate(() => visualViewport.scale), 1);
    assert.equal(await page.evaluate(() => getComputedStyle(document.body).touchAction), 'manipulation');

    await page.locator('#speed').selectOption('1');
    await page.evaluate(() => {
      window.completedPasses = 0;
      document.querySelector('video').addEventListener('ended', () => window.completedPasses++);
    });
    await page.getByRole('button', { name: 'Play video' }).tap();
    await page.waitForFunction(() => window.completedPasses >= 2 && Number(document.querySelector('#scrub').value) >= 3);
    await page.getByRole('button', { name: /Catch Frame 10/ }).tap();
    const slider = await page.getByRole('slider').boundingBox();
    await page.touchscreen.tap(slider.x + 1, slider.y + slider.height / 2);
    await page.waitForFunction(() => {
      const video = document.querySelector('video');
      return video.paused && !video.seeking && video.currentTime === 0 && document.querySelector('#scrub').value === '0';
    });
    const startShade = await page.locator('#picture').evaluate(canvas => canvas.getContext('2d').getImageData(2, 2, 1, 1).data[0]);
    await page.getByRole('button', { name: 'Play', exact: true }).tap();
    await page.waitForFunction(start => {
      const pixel = document.querySelector('#picture').getContext('2d').getImageData(2, 2, 1, 1).data;
      return !document.querySelector('video').paused && Number(document.querySelector('#scrub').value) >= 4 && pixel[0] > start + 20;
    }, startShade);

    await page.getByRole('slider').press('End');
    assert.equal(await page.locator('#readout').textContent(), 'Frame 15 / 15');
    await page.getByRole('button', { name: 'Replay', exact: true }).tap();
    await page.waitForFunction(() => {
      const frame = Number(document.querySelector('#scrub').value);
      return !document.querySelector('video').paused && frame > 0 && frame < 6;
    });
  }));
