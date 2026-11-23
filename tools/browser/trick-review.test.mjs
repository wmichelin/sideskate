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
      '-frames:v', '20', '-c:v', 'libvpx-vp9', src]);
    for (const revision of ['1', '2']) {
      execFileSync('python3', [tool, '--data', root, 'prepare', src, '--name', 'Ollie', '--revision', revision,
        '--fps', '12', '--frames', '20', '--pose', '0=Load', '--pose', '2=Pop', '--pose', '10=Catch', '--pose', '19=End', '--ffmpeg', ffmpeg]);
    }
    // Older local revisions need to acquire the new playback images at startup.
    await rm(join(root, 'ollie-v1', 'sheet-1.jpg'));
    server = spawn('python3', [tool, '--data', root, 'serve', '--port', '0'], { stdio: ['ignore', 'pipe', 'ignore'] });
    const lines = createInterface({ input: server.stdout });
    const first = await lines[Symbol.asyncIterator]().next();
    const url = first.value?.match(/http:\/\/127\.0\.0\.1:\d+\//)?.[0];
    assert.ok(url, 'Review room started');
    browser = await chromium.launch({ channel: process.env.PLAYWRIGHT_CHROMIUM_CHANNEL });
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
    assert.equal(await page.locator('#readout').textContent(), 'Frame 2 / 19');
    await page.getByRole('button', { name: 'Next frame' }).click();
    await page.getByRole('textbox').fill('Bring the front foot down later.');
    await page.getByRole('button', { name: /Catch Frame 10/ }).click();
    assert.equal(await page.locator('#draft-frame').textContent(), 'Note on frame 3');
    async function expectSelectedPose() {
      await page.waitForFunction(() => {
        const still = document.querySelector('.pose[aria-pressed=true] img');
        if (!still?.naturalWidth) return false;
        const ctx = document.createElement('canvas').getContext('2d');
        ctx.drawImage(still, 0, 0, 1, 1);
        const reference = ctx.getImageData(0, 0, 1, 1).data[0];
        const pixel = document.querySelector('#picture').getContext('2d').getImageData(2, 2, 1, 1).data[0];
        return Math.abs(pixel - reference) < 5;
      });
    }
    await expectSelectedPose();

    // A slow response for a previous revision must not paint over the new selection.
    let release, started;
    const delayed = new Promise(resolve => { release = resolve; });
    const requested = new Promise(resolve => { started = resolve; });
    await page.route('**/ollie-v2/sheet-0.jpg', async route => { started(); await delayed; await route.continue(); });
    await page.locator('#takes').selectOption('ollie-v2');
    await requested;
    assert.equal(await page.getByRole('textbox').inputValue(), '');
    await page.locator('#takes').selectOption('ollie-v1');
    await page.getByRole('button', { name: /Catch Frame 10/ }).click();
    const oldSheet = page.waitForResponse(r => r.url().endsWith('/ollie-v2/sheet-0.jpg'));
    release();
    await (await oldSheet).finished();
    await expectSelectedPose();
    await page.getByRole('button', { name: 'Post note' }).click();
    await page.getByRole('link', { name: 'Frame 3' }).waitFor();
    await page.reload();
    await page.getByRole('link', { name: 'Frame 3' }).click();
    assert.equal(await page.locator('#readout').textContent(), 'Frame 3 / 19');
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
    // A phone can advance its native media clock while presenting the same video image.
    await page.addInitScript(() => {
      const draw = CanvasRenderingContext2D.prototype.drawImage;
      CanvasRenderingContext2D.prototype.drawImage = function(source, ...args) {
        if (source instanceof HTMLVideoElement && !source.paused) return;
        return draw.call(this, source, ...args);
      };
    });
    await page.goto(url + '?take=ollie-v1&frame=19');
    await page.locator('main:not([hidden])').waitFor();
    const media = new URL('/media/ollie-v1/take.webm', url).href;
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

    const shades = await page.locator('.pose img').evaluateAll(async images => {
      const ctx = document.createElement('canvas').getContext('2d');
      return Promise.all([images[0], images.at(-1)].map(async img => {
        await img.decode(); ctx.drawImage(img, 0, 0, 1, 1);
        return ctx.getImageData(0, 0, 1, 1).data[0];
      }));
    });
    const last = Number(await page.locator('#scrub').getAttribute('max'));
    // The fixture changes linearly from dark to light. Read a pixel from the painted
    // frame and compare it with the independently encoded endpoint thumbnails.
    async function expectVisible(min, max) {
      await page.waitForFunction(({ min, max, last, shades }) => {
        const frame = Number(document.querySelector('#scrub').value);
        const pixel = document.querySelector('#picture').getContext('2d').getImageData(2, 2, 1, 1).data[0];
        const expected = shades[0] + (shades[1] - shades[0]) * frame / last;
        return frame >= min && frame <= max && Math.abs(pixel - expected) < 5;
      }, { min, max, last, shades }, { polling: 25, timeout: 5000 });
    }
    await expectVisible(last, last);
    await page.locator('#speed').selectOption('1');
    await page.getByRole('button', { name: 'Replay', exact: true }).tap();
    for (let pass = 0; pass < 2; pass++) {
      await expectVisible(0, 3);
      await expectVisible(last - 2, last);
    }
    await expectVisible(0, 3);

    const slider = await page.getByRole('slider').boundingBox();
    await page.touchscreen.tap(slider.x + slider.width - 1, slider.y + slider.height / 2);
    await expectVisible(last, last);
    await page.touchscreen.tap(slider.x + 1, slider.y + slider.height / 2);
    await expectVisible(0, 0);
    await page.getByRole('button', { name: 'Play video' }).tap();
    await expectVisible(4, 8);
    await page.getByRole('button', { name: 'Replay', exact: true }).tap();
    await expectVisible(0, 2);
    await expectVisible(4, 8);

    await page.getByRole('button', { name: /Catch Frame 10/ }).tap();
    await expectVisible(10, 10);
    const next = await page.getByRole('button', { name: 'Next frame' }).boundingBox();
    await page.touchscreen.tap(next.x + next.width / 2, next.y + next.height / 2);
    await page.touchscreen.tap(next.x + next.width / 2, next.y + next.height / 2);
    await expectVisible(12, 12);
    assert.equal(await page.evaluate(() => visualViewport.scale), 1);
    assert.equal(await page.evaluate(() => getComputedStyle(document.body).touchAction), 'manipulation');
  }));
