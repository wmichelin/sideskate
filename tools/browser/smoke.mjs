#!/usr/bin/env node
import { chromium } from 'playwright';
import { observeOllie } from './ollie.mjs';
import { PNG } from 'pngjs';
import { mkdir, readdir, writeFile } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { performance } from 'node:perf_hooks';

// This smoke test observes the exported canvas and sends normal browser input.
// Exact movement/owner/physics assertions belong to the native runtime suite.
function argumentsFrom(argv) {
  const args = { timeout: '180000' };
  const seen = new Set();
  for (let i = 0; i < argv.length; i += 2) {
    const key = argv[i];
    if (!['--url', '--out', '--timeout'].includes(key) || !argv[i + 1] || argv[i + 1].startsWith('--')) {
      throw new Error('Usage: node smoke.mjs --url http://127.0.0.1:PORT --out DIR [--timeout 180000]');
    }
    if (seen.has(key)) throw new Error('Repeated argument: ' + key);
    seen.add(key);
    args[key.slice(2)] = argv[i + 1];
  }
  const url = new URL(args.url);
  if (!['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname) || url.protocol !== 'http:') {
    throw new Error('--url must be a loopback HTTP server');
  }
  if (!args.out || !/^\d+$/.test(args.timeout) || !Number.isSafeInteger(Number(args.timeout)) || Number(args.timeout) < 1000 || Number(args.timeout) > 600000) {
    throw new Error('--out and --timeout in [1000, 600000] milliseconds are required');
  }
  return { url: url.href, out: resolve(args.out), timeout: Number(args.timeout) };
}

const report = {
  schema_version: 1, completed: false, checks: [], errors: [], screenshots: [],
  limitations: [
    'Canvas observations establish release/browser integration; native checks establish exact physics, surface ownership and replay determinism.',
    'Touch input uses Chromium emulation; physical phones, gamepads and other browser engines are not covered.',
    'Pixel comparisons are within this run, with broad regions; they are not universal golden image hashes.',
  ],
};
const consoleLog = [];
const networkLog = [];
let levels;
let browser;
let args;
const started = performance.now();
const sleep = ms => new Promise(resolvePromise => setTimeout(resolvePromise, ms));

function check(name, ok, details = {}) {
  const row = { name, ok: Boolean(ok), elapsed_ms: Math.round(performance.now() - started), ...details };
  report.checks.push(row);
  if (!ok) report.errors.push(name);
  process.stdout.write('BROWSER_CHECK ' + JSON.stringify(row) + '\n');
  return ok;
}

function pixelsIn(image, region, predicate) {
  let count = 0;
  let total = 0;
  const [left, top, right, bottom] = region;
  for (let y = Math.floor(top * image.height); y < Math.floor(bottom * image.height); y += 2) {
    for (let x = Math.floor(left * image.width); x < Math.floor(right * image.width); x += 2) {
      const at = (y * image.width + x) * 4;
      if (predicate(image.data[at], image.data[at + 1], image.data[at + 2])) count++;
      total++;
    }
  }
  return count / Math.max(total, 1);
}

function difference(a, b, region = [0, 0, 1, 1]) {
  if (a.width !== b.width || a.height !== b.height) throw new Error('Cannot compare frames of different dimensions');
  let changed = 0;
  let count = 0;
  const [left, top, right, bottom] = region;
  for (let y = Math.floor(top * a.height); y < Math.floor(bottom * a.height); y += 2) {
    for (let x = Math.floor(left * a.width); x < Math.floor(right * a.width); x += 2) {
      const at = (y * a.width + x) * 4;
      const distance = Math.abs(a.data[at] - b.data[at]) + Math.abs(a.data[at + 1] - b.data[at + 1]) + Math.abs(a.data[at + 2] - b.data[at + 2]);
      if (distance > 30) changed++;
      count++;
    }
  }
  return changed / Math.max(count, 1);
}

function menuRows(image) {
  // Sample the clear space between park names and the right-aligned line labels.
  const x = Math.floor(image.width * 0.25);
  const rows = [];
  let height = 0;
  for (let y = Math.floor(image.height * 0.34); y < Math.floor(image.height * 0.76); y++) {
    const at = (y * image.width + x) * 4;
    const reference = y * image.width * 4;
    const distance = Math.abs(image.data[at] - image.data[reference]) + Math.abs(image.data[at + 1] - image.data[reference + 1]) + Math.abs(image.data[at + 2] - image.data[reference + 2]);
    if (distance > 30) {
      height++;
    } else {
      if (height > image.height * 0.03) rows.push((y - height / 2) / image.height);
      height = 0;
    }
  }
  if (height > image.height * 0.03) rows.push(0.76 - height / image.height / 2);
  return rows;
}

// The short lesson headings can also occupy this region. The large SlashFM
// wordmark fills over a fifth of it on desktop and phone.
const MENU_WORDMARK_FRACTION = 0.14;

function menuTitle(image) {
  return pixelsIn(image, [0.06, 0.10, 0.48, 0.20], (r, g, b) => r > 180 && g > 180 && b > 170);
}

// Godot keeps the 16:9 playfield inside the browser canvas. Wider landscape
// phones have side bars and a 4:3 window has top/bottom bars. Inputs use CSS pixels.
function playfieldIn(canvas) {
  const scale = Math.min(canvas.width / 1280, canvas.height / 720);
  const width = Math.round(1280 * scale);
  const height = Math.round(720 * scale);
  return { x: Math.round(canvas.x + (canvas.width - width) / 2), y: Math.round(canvas.y + (canvas.height - height) / 2), width, height };
}

async function snapshot(page, name, includeBars = false) {
  const captureStarted = performance.now();
  const canvas = await page.locator('#canvas').boundingBox();
  if (!canvas || canvas.width <= 0 || canvas.height <= 0) throw new Error('Missing game canvas bounds');
  const box = includeBars ? canvas : playfieldIn(canvas);
  // The canvas already fills the viewport. Capture its rendered pixels without
  // element scrolling/stability waits across extra costly SwiftShader frames.
  // Playwright preserves viewport/device emulation for desktop and touch.
  const buffer = await page.screenshot({ clip: box, scale: 'css', timeout: 20000 });
  const image = PNG.sync.read(buffer);
  if (image.width !== Math.round(box.width) || image.height !== Math.round(box.height)) {
    throw new Error('Screenshot dimensions do not match the game canvas');
  }
  report.capture_count = (report.capture_count || 0) + 1;
  report.capture_elapsed_ms = (report.capture_elapsed_ms || 0) + Math.round(performance.now() - captureStarted);
  if (name) {
    const path = join(args.out, name + '.png');
    await writeFile(path, buffer);
    report.screenshots.push({ name, path, width: image.width, height: image.height });
  }
  return image;
}

async function menuReady(page, label) {
  const until = performance.now() + Math.min(args.timeout, 90000);
  while (performance.now() < until) {
    const frame = await snapshot(page);
    if (menuTitle(frame) > MENU_WORDMARK_FRACTION) {
      check(label, true, { title_light_fraction: menuTitle(frame) });
      return frame;
    }
    await sleep(250);
  }
  await snapshot(page, label.replaceAll(':', '-') + '-timeout');
  throw new Error(label + ': exported menu did not appear');
}

// The first frame of a park may need to compile materials in SwiftShader.
async function waitForPark(page) {
  const until = performance.now() + 12000;
  while (performance.now() < until) {
    if (menuTitle(await snapshot(page)) < MENU_WORDMARK_FRACTION) return;
    await sleep(100);
  }
  throw new Error("Park did not replace the menu after selection");
}

async function boot(context, label) {
  const page = await context.newPage();
  page.on('console', message => {
    consoleLog.push({ context: label, type: message.type(), text: message.text() });
    if (message.type() === 'error') report.errors.push(label + ' console: ' + message.text());
  });
  page.on('pageerror', error => report.errors.push(label + ' pageerror: ' + error.message));
  page.on('crash', () => report.errors.push(label + ': browser page crashed'));
  page.on('requestfailed', request => {
    networkLog.push({ context: label, url: request.url(), error: request.failure()?.errorText });
    report.errors.push(label + ' request failed: ' + request.url());
  });
  page.on('response', response => {
    networkLog.push({ context: label, url: response.url(), status: response.status() });
    if (response.status() >= 400) report.errors.push(label + ' HTTP ' + response.status() + ': ' + response.url());
  });
  if (label === 'desktop') {
    // Hold one real asset so even a fast loopback load must paint partial progress.
    await page.route('**/*.pck', async route => {
      try {
        const progress = await page.waitForFunction(() => {
          const bar = document.querySelector('#status-progress');
          return bar?.offsetWidth && bar.position > 0 && bar.position < 1 && bar.position;
        }, null, { timeout: 15000 });
        check('desktop:download_progress', true, { fraction: await progress.jsonValue() });
      } catch (error) {
        check('desktop:download_progress', false, { error: error.message });
      } finally {
        await route.continue();
      }
    }, { times: 1 });
  }
  await page.goto(args.url, { waitUntil: 'domcontentloaded', timeout: Math.min(args.timeout, 90000) });
  if (label === 'desktop') {
    await page.waitForFunction(() => document.querySelector('#status-progress')?.position === 1
      && document.querySelector('#phase')?.innerText.includes('Starting'));
    await page.locator('#status').waitFor({ state: 'detached' });
    check('desktop:download_to_startup', true);
    check('desktop:game_title', await page.title() === 'SlashFM Arcade Skateboarding');
  }
  await page.locator('#canvas').waitFor({ state: 'visible', timeout: 30000 });
  await menuReady(page, label + ':release_menu');
  await snapshot(page, label + '-menu');
  return page;
}

async function press(page, key, delay = 250) {
  await page.keyboard.press(key);
  // Let Godot consume the event and render the resulting focus/menu state
  // before sending another command, even when a frame takes longer than delay.
  await page.evaluate(() => new Promise(resolveFrame => requestAnimationFrame(() => requestAnimationFrame(resolveFrame))));
  await sleep(delay);
}

async function quitLevel(page, label) {
  await press(page, 'Escape', 200);
  await press(page, 'Tab', 100);
  await press(page, 'Tab', 100);
  await press(page, 'Enter', 300);
  await menuReady(page, label + ':return_to_menu');
}

async function pauseCycle(page, label) {
  await press(page, 'Escape', 300);
  const paused = await snapshot(page, label + '-paused');
  await sleep(500);
  const still = await snapshot(page);
  const stillDifference = difference(paused, still);
  check(label + ':pause_frame_stable', stillDifference < 0.001, { changed_fraction: stillDifference });
  // Resume is the initial focused button; Tab moves to Controls.
  await press(page, 'Tab', 100);
  await press(page, 'Enter', 300);
  const controls = await snapshot(page, label + '-controls');
  const controlsDifference = difference(paused, controls);
  check(label + ':controls_open', controlsDifference > 0.02, { changed_fraction: controlsDifference });
  await press(page, 'Escape', 250);
  const back = await snapshot(page, label + '-controls-back');
  const backDifference = difference(paused, back, [0.10, 0.02, 0.90, 0.30]);
  check(label + ':controls_back_to_pause', backDifference < 0.005, { changed_fraction: backDifference });
  await press(page, 'Escape', 200);
  const resumed = await snapshot(page, label + '-resumed');
  const resumedDifference = difference(paused, resumed);
  check(label + ':escape_resumes', resumedDifference > 0.02, { changed_fraction: resumedDifference });
  await quitLevel(page, label);
}

async function desktopSmoke() {
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const page = await boot(context, 'desktop');
  const originalMenu = await snapshot(page);
  const jacket = pixelsIn(originalMenu, [0.56, 0.12, 0.95, 0.70],
    (r, g, b) => r > 165 && g > 60 && g < 155 && b < 90 && r > g * 1.45);
  check("desktop:skater_on_right", jacket > 0.01, { orange_fraction: jacket });
  check("desktop:release_catalog", menuRows(originalMenu).length === levels.length, { levels, visible_level_rows: menuRows(originalMenu).length });
  const mapFrames = [];
  for (const [index, level] of levels.entries()) {
    if (index > 0) {
      for (let row = 0; row < index; row++) await press(page, 'ArrowDown');
      const focused = await snapshot(page, level + '-focus');
      const focusDifference = difference(originalMenu, focused, [0.06, 0.36, 0.43, 0.54]);
      check('desktop:keyboard_menu_navigation', focusDifference > 0.01, { changed_fraction: focusDifference });
    }
    await press(page, 'Enter', 1000);
    const spawn = await snapshot(page, level + '-spawn');
    mapFrames.push(spawn);
    const debugInk = pixelsIn(spawn, [12 / 1280, 684 / 720, 120 / 1280, 708 / 720], (r, g, b) => r > 190 && g > 190 && b > 190);
    check(level + ':release_fps_hud_absent', debugInk < 0.002, { bright_fraction_in_fps_label: debugInk });
    check(level + ':keyboard_starts_level', menuTitle(spawn) < MENU_WORDMARK_FRACTION && difference(originalMenu, spawn) > 0.08, { title_light_fraction: menuTitle(spawn) });
    const region = [0.15, 0.20, 0.85, 0.85];
    await page.keyboard.down('d');
    await sleep(350);
    await page.keyboard.up('d');
    const moved = await snapshot(page, level + '-movement');
    const movedDifference = difference(spawn, moved, region);
    check(level + ':keyboard_movement_changes_world', movedDifference > 0.005, { changed_fraction: movedDifference });
    if (level === 'tutorial') await quitLevel(page, level);
    else await pauseCycle(page, level);
    if (level === 'sunset') {
      // Restart at a standstill so other movement cannot satisfy the jump check.
      for (let row = 0; row < index; row++) await press(page, 'ArrowDown');
      await press(page, 'Enter', 1000);
      const shot = await observeOllie(page, 'keyboard', held => held ? page.keyboard.down('Space') : page.keyboard.up('Space'), check, args.out);
      if (shot) report.screenshots.push(shot);
      await quitLevel(page, level + '-ollie');
    }
  }
  check('desktop:distinct_playable_maps', mapFrames.every((frame, i) => mapFrames.slice(0, i).every(other => difference(frame, other) > 0.03)));
  await page.setViewportSize({ width: 960, height: 640 });
  await sleep(400);
  const resized = await snapshot(page, 'desktop-resized-menu', true);
  check('desktop:canvas_resizes', resized.width === 960 && resized.height === 640, { width: resized.width, height: resized.height });
  await page.setViewportSize({ width: 1280, height: 720 });
  await sleep(300);
  await menuReady(page, 'desktop:menu_after_resize');
  await context.close();
}

async function touchPoint(page, x, y) {
  const canvas = await page.locator('#canvas').boundingBox();
  if (!canvas) throw new Error('Missing game canvas bounds');
  const box = playfieldIn(canvas);
  return { x: box.x + box.width * x / 1280, y: box.y + box.height * y / 720 };
}

async function phoneTutorial() {
  const context = await browser.newContext({
    viewport: { width: 844, height: 390 }, deviceScaleFactor: 3, hasTouch: true, isMobile: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36',
  });
  const page = await boot(context, 'phone');
  const menu = await snapshot(page);
  const rows = menuRows(menu);
  check('phone:tutorial_first_choice_and_shipped_parks_fit', rows.length === levels.length, { visible_rows: rows, levels });
  if (!rows.length) throw new Error('Missing phone Tutorial button');
  const tutorial = await touchPoint(page, 316, 720 * rows[0]);
  await page.touchscreen.tap(tutorial.x, tutorial.y);
  await waitForPark(page);
  const ready = await snapshot(page, 'phone-tutorial-ready');
  await snapshot(page, 'phone-full-viewport', true);
  // The top-center lesson card is separate from the thumb contact areas.
  const card = [0.17, 0.02, 0.77, 0.19];
  check('phone:tutorial_tap_opens_lesson', menuTitle(ready) < MENU_WORDMARK_FRACTION && difference(menu, ready) > 0.08);
  const cdp = await context.newCDPSession(page);
  const ollie = await touchPoint(page, 1110, 560);
  // Check a completed lesson here. The native story covers short releases
  // at exact ticks. Touch dispatch alone can take a full charge on SwiftShader.
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ ...ollie, id: 0 }] });
  await sleep(450);
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  await sleep(1600);
  const landed = await snapshot(page, 'phone-tutorial-landed');
  const ollieStep = [0.16, 0.03, 0.247, 0.066];
  const mint = (r, g, b) => r < 145 && g > 180 && b > 140;
  const completed = pixelsIn(landed, ollieStep, mint) - pixelsIn(ready, ollieStep, mint);
  check('phone:ollie_advances_to_flip', completed > 0.01 && difference(ready, landed, card) > 0.012,
    { completed_step_ink: completed });
  const retry = await touchPoint(page, 1010, 63);
  await page.touchscreen.tap(retry.x, retry.y);
  await sleep(850);
  const reset = await snapshot(page, 'phone-tutorial-retried');
  // Retry must return the wheels to spawn and keep the earned checkmark.
  const ground = [0.16, 0.56, 0.42, 0.72];
  const moved = difference(ready, landed, ground);
  const restored = difference(ready, reset, ground);
  // Compare text only. The translucent card shows different scenery at spawn.
  const lessonInk = frame => pixelsIn(frame, [0.17, 0.03, 0.72, 0.15], (r, g, b) => Math.max(r, g, b) > 160);
  const lessonChange = Math.abs(lessonInk(landed) - lessonInk(reset));
  const retained = pixelsIn(reset, ollieStep, mint) - pixelsIn(ready, ollieStep, mint);
  check('phone:one_tap_retry_restores_lesson', moved > 0.05 && restored < 0.02 && retained > 0.01 && lessonChange < 0.003,
    { moved, restored, retained, lessonChange, css_tap: retry });
  // Keep the frame that actually shows the full bar before releasing Ollie.
  const brightGold = (r, g, b) => r > 195 && g > 125 && r > b * 1.6;
  const idleGold = pixelsIn(reset, card, brightGold);
  const field = playfieldIn(await page.locator('#canvas').boundingBox());
  let chargedFrame = null;
  let addedCharge = -Infinity;
  let fullFrames = 0;
  cdp.on('Page.screencastFrame', ({ data, metadata, sessionId }) => {
    cdp.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    if (fullFrames >= 2) return;
    const viewport = PNG.sync.read(Buffer.from(data, 'base64'));
    // Chromium casts the backing window. Convert the emulated canvas CSS
    // bounds to its pixels; its aspect ratio can differ from the phone's.
    const scale = viewport.width / metadata.deviceWidth;
    const x = Math.round(field.x * scale), y = Math.round(field.y * scale);
    const frame = new PNG({ width: Math.round(field.width * scale), height: Math.round(field.height * scale) });
    if (x + frame.width > viewport.width || y + frame.height > viewport.height) return;
    PNG.bitblt(viewport, frame, x, y, frame.width, frame.height, 0, 0);
    const added = pixelsIn(frame, card, brightGold) - idleGold;
    let fullBar = false;
    if (added > 0.012) {
      // The hint wraps to different heights. A full meter spans almost the
      // width of the card; its narrow gold row distinguishes it from the title.
      for (let y = Math.ceil(card[1] * frame.height); y < card[3] * frame.height; y++) {
        if (pixelsIn(frame, [card[0], y / frame.height, card[2], (y + 1) / frame.height], brightGold) > 0.9) {
          fullBar = true;
          fullFrames++;
          break;
        }
      }
    }
    if (fullBar || (fullFrames === 0 && added > addedCharge)) {
      chargedFrame = frame;
      addedCharge = added;
    }
  });
  try {
    await cdp.send('Page.startScreencast', { format: 'png', maxWidth: 844, maxHeight: 390 });
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ ...ollie, id: 0 }] });
    const until = Date.now() + 5000;
    while (fullFrames < 2 && Date.now() < until) await sleep(30);
  } finally {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
    await cdp.send('Page.stopScreencast');
  }
  if (chargedFrame) {
    const name = 'phone-tutorial-charged';
    const path = join(args.out, name + '.png');
    await writeFile(path, PNG.sync.write(chargedFrame));
    report.screenshots.push({ name, path, width: chargedFrame.width, height: chargedFrame.height });
  }
  check('phone:held_ollie_fills_charge_meter', fullFrames > 0 && addedCharge > 0.012,
    { added_gold_fraction: Number.isFinite(addedCharge) ? addedCharge : null, full_meter_frames: fullFrames });
  await context.close();
}

async function touchSmoke() {
  const context = await browser.newContext({
    viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1, hasTouch: true, isMobile: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel Tablet) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36',
  });
  const page = await boot(context, 'touch');
  const rows = menuRows(await snapshot(page));
  const sunsetRow = rows[levels.indexOf('sunset')];
  if (!sunsetRow) throw new Error('Cannot locate Sunset Run in the release menu');
  const button = await touchPoint(page, 316, 720 * sunsetRow);
  await page.touchscreen.tap(button.x, button.y);
  await waitForPark(page);
  const spawn = await snapshot(page, 'touch-spawn');
  check('touch:tap_starts_level', menuTitle(spawn) < MENU_WORDMARK_FRACTION);
  // Top-left pause icon is absent from the desktop game and visible on touch.
  const pauseInk = pixelsIn(spawn, [0.035, 0.08, 0.115, 0.18], (r, g, b) => r > 185 && g > 185 && b > 175);
  check('touch:controls_visible', pauseInk > 0.006, { icon_light_fraction: pauseInk });
  const cdp = await context.newCDPSession(page);
  const center = await touchPoint(page, 375, 320);
  const outward = await touchPoint(page, 481, 320);
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ ...center, id: 0 }] });
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ ...outward, id: 0 }] });
  await sleep(400);
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  await sleep(100);
  const moved = await snapshot(page, 'touch-movement');
  const changed = difference(spawn, moved, [0.30, 0.15, 0.78, 0.83]);
  check('touch:relative_steering_changes_world', changed > 0.005, { changed_fraction: changed });
  const pause = await touchPoint(page, 96, 96);
  await page.touchscreen.tap(pause.x, pause.y);
  await sleep(300);
  const paused = await snapshot(page, 'touch-paused');
  check('touch:pause_button_changes_ui', difference(moved, paused) > 0.03);
  await sleep(500);
  check('touch:pause_frame_stable', difference(paused, await snapshot(page)) < 0.001);
  const controls = await touchPoint(page, 640, 365);
  await page.touchscreen.tap(controls.x, controls.y);
  await sleep(350);
  const guide = await snapshot(page, 'touch-controls-guide');
  const mint = pixelsIn(guide, [0.07, 0.22, 0.31, 0.74], (r, g, b) => r < 145 && g > 180 && b > 140);
  check('touch:gesture_guide_visible', mint > 0.008, { mint_fraction: mint });
  const back = await touchPoint(page, 640, 585);
  await page.touchscreen.tap(back.x, back.y);
  await sleep(350);
  check('touch:guide_back_to_pause', difference(paused, await snapshot(page), [0.1, 0.02, 0.9, 0.30]) < 0.005);
  const quit = await touchPoint(page, 640, 430);
  await page.touchscreen.tap(quit.x, quit.y);
  await sleep(300);
  await menuReady(page, 'touch:return_to_menu');
  await snapshot(page, 'touch-returned-menu');
  await page.touchscreen.tap(button.x, button.y);
  await waitForPark(page);
  const ollie = await touchPoint(page, 832, 410);
  const shot = await observeOllie(page, 'touch', held => cdp.send('Input.dispatchTouchEvent',
    held ? { type: 'touchStart', touchPoints: [{ ...ollie, id: 0 }] } : { type: 'touchEnd', touchPoints: [] }), check, args.out);
  if (shot) report.screenshots.push(shot);
  await context.close();
}

try {
  args = argumentsFrom(process.argv.slice(2));
  levels = (await readdir(new URL('../../levels/', import.meta.url)))
    .filter(name => name.endsWith('.ssk') && !name.startsWith('_')).sort().map(name => name.slice(0, -4));
  levels.unshift('tutorial');
  await mkdir(args.out, { recursive: true });
  await writeFile(join(args.out, 'report.json'), JSON.stringify(report, null, 2));
  report.url = args.url;
  browser = await chromium.launch({ headless: true, timeout: Math.min(args.timeout, 30000), args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--disable-vulkan'] });
  report.browser = browser.version();
  let timer;
  try {
    await Promise.race([
      (async () => { await desktopSmoke(); await touchSmoke(); await phoneTutorial(); })(),
      new Promise((_, reject) => {
        // Include browser startup in the workload budget. The Python supervisor
        // separately permits bounded cleanup and final diagnostic report writes.
        timer = setTimeout(() => reject(new Error('Browser smoke timed out after ' + args.timeout + ' ms')),
          Math.max(1, args.timeout - (performance.now() - started)));
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
} catch (error) {
  report.errors.push(String(error.stack || error));
} finally {
  if (browser) await browser.close().catch(error => report.errors.push(String(error)));
  report.completed = true;
  report.check_count = report.checks.length;
  report.failed = report.checks.filter(row => !row.ok).length;
  report.elapsed_ms = Math.round(performance.now() - started);
  if (args) {
    await writeFile(join(args.out, 'console.json'), JSON.stringify(consoleLog, null, 2));
    await writeFile(join(args.out, 'network.json'), JSON.stringify(networkLog, null, 2));
    await writeFile(join(args.out, 'report.json'), JSON.stringify(report, null, 2));
  }
  process.stdout.write('BROWSER_COMPLETE ' + JSON.stringify({ completed: report.completed, check_count: report.check_count, failed: report.failed, errors: report.errors, report: args ? join(args.out, 'report.json') : '' }) + '\n');
  process.exitCode = report.errors.length === 0 && report.check_count > 0 ? 0 : 1;
}
