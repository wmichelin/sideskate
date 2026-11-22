import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { chromium } from 'playwright';

test('a note stays on the originally reviewed frame and revision', { timeout: 40000 }, async () => {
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
    // Two revisions reuse the same frame numbers. Neither the draft nor the saved
    // note should move when the reviewer scrubs, switches recordings, or reloads.
    server = spawn('python3', [tool, '--data', root, 'serve', '--port', '0'], { stdio: ['ignore', 'pipe', 'ignore'] });
    const lines = createInterface({ input: server.stdout });
    const first = await lines[Symbol.asyncIterator]().next();
    const url = first.value?.match(/http:\/\/127\.0\.0\.1:\d+\//)?.[0];
    assert.ok(url, 'Review room started');
    browser = await chromium.launch({ headless: true });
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
      return Math.abs(shade(still) - shade(document.querySelector('video')));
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
  } finally {
    await browser?.close();
    if (server && server.exitCode === null) {
      const closed = new Promise(resolve => server.once('close', resolve));
      server.kill();
      await closed;
    }
    await rm(root, { recursive: true, force: true });
  }
});
