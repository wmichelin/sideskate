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
  if (!args.out || !/^\d+$/.test(args.timeout) || !Number.isSafeInteger(Number(args.timeout)) || Number(args.timeout) < 1000 || Number(args.timeout) > 3600000) {
    throw new Error('--out and --timeout in [1000, 3600000] milliseconds are required');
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
const statsEndpoint = 'https://slashfm-play-stats.slashfm-skating.workers.dev/v1/webgl';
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
  // Count contiguous bands of bright lettering on the title wedge.
  const rows = [];
  let first = 0;
  for (let y = Math.floor(image.height * 0.34); y < image.height * 0.95; y++) {
    const ink = pixelsIn(image, [0.06, (y + 0.5) / image.height, 0.285, (y + 1.5) / image.height],
      (r, g, b) => r > 180 && g > 155 && b > 125);
    if (ink > 0.045) {
      if (!first) first = y;
    } else if (first) {
      if (y - first > image.height * 0.03) rows.push((first + y) / (2 * image.height));
      first = 0;
    }
  }
  return rows;
}

const accent = (r, g, b) => g > 180 && b > 145 && r < g * 0.72;

// The short lesson headings can also occupy this region. The large slashFM
// wordmark fills over a fifth of it on desktop and phone.
const MENU_WORDMARK_FRACTION = 0.14;

function menuTitle(image) {
  return pixelsIn(image, [0.06, 0.10, 0.48, 0.20], (r, g, b) => r > 215 && g > 180 && b > 160 && r >= b);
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
  const buffer = await page.screenshot({ clip: box, scale: 'css', timeout: 60000 });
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

// Look for both the launch question and its mint purpose line. The Home
// screen also has a mint highlight where the purpose line will be.
function statsOffer(frame) {
  const question = pixelsIn(frame, [0.10, 0.185, 0.875, 0.30], (r, g, b) => r > 190 && g > 190 && b > 180);
  return question > 0.17 && pixelsIn(frame, [0.09, 0.34, 0.88, 0.40], accent) > 0.08;
}

async function chooseStats(page, label, playEvents) {
  const until = performance.now() + Math.min(args.timeout, 90000);
  while (performance.now() < until) {
    const frame = await snapshot(page);
    if (statsOffer(frame)) {
      check(label + ':stats_before_choice', playEvents.length === 0);
      if (label === 'phone') await snapshot(page, 'phone-stats-offer');
      if (label === 'desktop') {
        await press(page, 'Escape');
      } else {
        // Share on the tablet. The phone declines, then opts in through Settings.
        const point = await touchPoint(page, label === 'touch' ? 370 : 910, 545);
        await page.touchscreen.tap(point.x, point.y);
      }
      return;
    }
    await sleep(250);
  }
  await snapshot(page, label + '-offer-timeout');
  throw new Error(label + ': expected play stats choice on first launch');
}

async function menuReady(page, label) {
  const until = performance.now() + Math.min(args.timeout, 90000);
  while (performance.now() < until) {
    const frame = await snapshot(page);
    if (menuTitle(frame) > MENU_WORDMARK_FRACTION && !statsOffer(frame)) {
      check(label, true, { title_light_fraction: menuTitle(frame) });
      return frame;
    }
    await sleep(250);
  }
  await snapshot(page, label.replaceAll(':', '-') + '-timeout');
  throw new Error(label + ': exported menu did not appear');
}

// The yellow Trick Match button belongs to the park picker. Motion in a
// running lesson can also change the preview region after an arrow key.
function matchButtonFraction(frame) {
  return pixelsIn(frame, [0.65, 0.68, 0.92, 0.76], (r, g, b) => r > 230 && g > 180 && b < 125);
}

// The first frame of a park may need to compile materials in SwiftShader.
async function waitForPark(page, name) {
  const until = performance.now() + 90000;
  while (performance.now() < until) {
    const frame = await snapshot(page);
    // Reject the solid indigo loading cover as well as the picker and home.
    const cover = pixelsIn(frame, [0.15, 0.68, 0.85, 0.85],
      (r, g, b) => Math.abs(r - 16) + Math.abs(g - 14) + Math.abs(b - 43) < 12);
    if (cover < 0.9 && menuTitle(frame) < MENU_WORDMARK_FRACTION && matchButtonFraction(frame) < 0.25) {
      if (name) {
        const path = join(args.out, name + '.png');
        await writeFile(path, PNG.sync.write(frame));
        report.screenshots.push({ name, path, width: frame.width, height: frame.height });
      }
      return frame;
    }
    await sleep(100);
  }
  throw new Error("Park did not replace the menu after selection");
}

async function boot(context, label, playEvents = []) {
  const page = await context.newPage();
  // Never send automated plays to a live dashboard. Keep only the labels in
  // this process, so a failure report contains no player or session IDs.
  await page.route(statsEndpoint, async route => {
    const request = route.request();
    const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'Content-Type',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' };
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers });
    if (request.method() === 'GET') {
      playEvents.push('Check');
      return route.fulfill({ json: { ready: true }, headers });
    }
    const batch = request.postDataJSON();
    playEvents.push(...batch.events.map(event => event[0]));
    return route.fulfill({ json: { accepted: true }, headers });
  });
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
    check('desktop:game_title', await page.title() === 'slashFM skateboarding');
  }
  await page.locator('#canvas').waitFor({ state: 'visible', timeout: 30000 });
  await chooseStats(page, label, playEvents);
  await menuReady(page, label + ':release_menu');
  if (label === 'desktop') {
    await page.reload({ waitUntil: 'domcontentloaded' });
    await menuReady(page, label + ':no_repeat_stats_offer');
  }
  if (label === 'touch') {
    check('touch:stats_launch_opt_in', playEvents.join() === 'user');
  } else {
    check(label + ':stats_kept_off', playEvents.length === 0);
  }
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
  await press(page, 'Tab', 100); // Tutorial or Missions
  await press(page, 'Tab', 100); // Level Select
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
  // Resume → Tutorial → Controls.
  await press(page, 'Tab', 100);
  await press(page, 'Tab', 100);
  await press(page, 'Enter', 300);
  const controls = await snapshot(page, label + '-controls');
  const controlsDifference = difference(paused, controls);
  check(label + ':controls_open', controlsDifference > 0.02, { changed_fraction: controlsDifference });
  await press(page, 'Escape', 250);
  const back = await snapshot(page, label + '-controls-back');
  const backDifference = difference(paused, back, [0.10, 0.02, 0.90, 0.26]);
  check(label + ':controls_back_to_pause', backDifference < 0.005, { changed_fraction: backDifference });
  await press(page, 'Escape', 200);
  const resumed = await snapshot(page, label + '-resumed');
  const resumedDifference = difference(paused, resumed);
  check(label + ':escape_resumes', resumedDifference > 0.02, { changed_fraction: resumedDifference });
  await quitLevel(page, label);
}

// Give the exported game several opportunities to sample held input even
// when software rendering is slower than the nominal keyboard timings.
async function holdFor(page, milliseconds, frames) {
  await Promise.all([sleep(milliseconds), page.evaluate(count => new Promise(done => {
    const next = () => --count ? requestAnimationFrame(next) : done();
    requestAnimationFrame(next);
  }), frames)]);
}

// A fixed duration may cover too few physics ticks under software rendering.
// Watch the instruction change to brake, then the title advance to step two.
// Both regions exclude the animated thumb and the moving park.
const schoolCues = {
  brake: [0.72, 0.09, 0.976, 0.127],
  ollie: [0.71, 0.04, 0.976, 0.082],
};

async function waitForSchoolCue(page, ready, device, cue) {
  const until = performance.now() + 90000;
  do {
    const frame = await snapshot(page);
    if (difference(ready, frame, schoolCues[cue]) > 0.1) return;
    await sleep(100);
  } while (performance.now() < until);
  await snapshot(page, device + '-' + cue + '-timeout');
  throw new Error(device + ': tutorial did not show the ' + cue + ' cue');
}

async function finishSchool(page, ready) {
  await page.keyboard.down('s');
  try {
    await waitForSchoolCue(page, ready, 'desktop', 'ollie');
  } finally {
    await page.keyboard.up('s');
  }
  const braked = await snapshot(page, 'desktop-braked');
  check('desktop:braking_updates_hint', difference(ready, braked, schoolCues.ollie) > 0.1);
  // Capture through landing. Waiting a fixed number of frames can miss
  // the checkmark when SwiftShader runs well below the physics rate.
  const session = await page.context().newCDPSession(page);
  let notice = 0, caption = 0, toast;
  session.on('Page.screencastFrame', ({ data, sessionId }) => {
    session.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    if (toast) return;
    const buffer = Buffer.from(data, 'base64');
    const frame = PNG.sync.read(buffer);
    // The completion toast is directly under the compact 88px training
    // card. Check the mark and the last word so "First Flip" cannot pass.
    notice = pixelsIn(frame, [0.665, 0.16, 0.70, 0.225], accent);
    caption = pixelsIn(frame, [0.815, 0.16, 0.865, 0.225], (r, g, b) => Math.min(r, g, b) > 200);
    if (notice > 0.015 && caption > 0.015) toast = { buffer, width: frame.width, height: frame.height };
  });
  try {
    for (const flip of [false, true]) {
      await page.keyboard.down('Space');
      await holdFor(page, 380, 4);
      if (flip) {
        await session.send('Page.startScreencast', { format: 'png', maxWidth: 960, maxHeight: 540 });
        await page.keyboard.down('1');
        await holdFor(page, 80, 2);
        await page.keyboard.up('1');
      }
      await page.keyboard.up('Space');
      if (!flip) await holdFor(page, 1200, 11);
    }
    // After landing the flip, carve toward the wall and let the skater
    // roll down. The native suite checks the individual mission flags.
    await holdFor(page, 1100, 10);
    await page.keyboard.down('a');
    await holdFor(page, 205, 2);
    await page.keyboard.up('a');
    await holdFor(page, 1500, 14);
    await snapshot(page, 'desktop-wall');
    const until = Date.now() + 12000;
    while (!toast && Date.now() < until) await sleep(60);
  } finally {
    await session.send('Page.stopScreencast');
    await session.detach();
  }
  check('desktop:tutorial_celebration', !!toast, { notice, caption });
  if (toast) {
    const name = 'desktop-tutorial-complete';
    const path = join(args.out, name + '.png');
    await writeFile(path, toast.buffer);
    report.screenshots.push({ name, path, width: toast.width, height: toast.height });
  }
}

async function desktopSmoke() {
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const page = await boot(context, 'desktop');
  const originalMenu = await snapshot(page);
  const shirt = pixelsIn(originalMenu, [0.696, 0.16, 0.79, 0.46],
    (r, g, b) => r < 70 && g < 65 && b < 65);
  check("desktop:skater_on_right", shirt > 0.28, { dark_shirt_fraction: shirt });
  const bolt = pixelsIn(originalMenu, [0.305, 0.035, 0.368, 0.235],
    (r, g, b) => r > 190 && g > 138 && b < 108);
  check('desktop:lightning_bolt', bolt > 0.16, { bolt });
  check('desktop:six_home_actions', menuRows(originalMenu).length === 6);
  const mapFrames = [];
  for (const [index, level] of levels.entries()) {
    // Tutorial has initial focus. Graduates return directly to Skate Parks.
    if (level !== 'first_line') {
      await press(page, 'Enter', 450);
      const picker = await snapshot(page, level + '-picker');
      await press(page, 'ArrowRight', 460);
      const focused = await snapshot(page, level + '-preview');
      const changed = difference(picker, focused, [0.04, 0.23, 0.59, 0.79]);
      const buttons = [picker, focused].map(matchButtonFraction);
      check(level + ':keyboard_browses_parks', buttons.every(value => value > 0.4) && changed > 0.08,
        { button_fractions: buttons, preview_change: changed });
      if (index === 1) await press(page, 'ArrowLeft', 460);
    }
    await press(page, 'Enter', 1000);
    if (level === 'first_line') {
      const lesson = await waitForPark(page, 'desktop-push-and-brake');
      await press(page, 'Tab');
      const spots = await snapshot(page, 'desktop-spots');
      check('desktop:opens_spots', difference(lesson, spots) > 0.25);
      await press(page, 'ArrowRight');
      await press(page, 'ArrowRight');
      await press(page, 'ArrowUp');
      await press(page, 'Enter', 1000);
    }
    const spawn = await waitForPark(page, level + '-spawn');
    mapFrames.push(spawn);
    // FpsDebug uses cool white (0.85, 0.9, 0.95). The mall's lavender
    // reflections can be just as bright, with red stronger than green.
    const debugInk = pixelsIn(spawn, [12 / 1280, 684 / 720, 120 / 1280, 708 / 720],
      (r, g, b) => r > 190 && g >= r && b >= g);
    check(level + ':release_fps_hud_absent', debugInk < 0.002, { bright_fraction_in_fps_label: debugInk });
    check(level + ':keyboard_starts_level', menuTitle(spawn) < MENU_WORDMARK_FRACTION && difference(originalMenu, spawn) > 0.08, { title_light_fraction: menuTitle(spawn) });
    const region = [0.15, 0.20, 0.85, 0.85];
    await page.keyboard.down('w');
    try {
      if (level === 'first_line') await waitForSchoolCue(page, spawn, 'desktop', 'brake');
      else await holdFor(page, 460, 5);
    } finally {
      await page.keyboard.up('w');
    }
    const moved = await snapshot(page, level + '-movement');
    const movedDifference = difference(spawn, moved, region);
    check(level + ':keyboard_movement_changes_world', movedDifference > 0.005, { changed_fraction: movedDifference });
    if (level === 'first_line') {
      await finishSchool(page, spawn);
      await quitLevel(page, level);
    }
    else await pauseCycle(page, level);
    if (level === 'endless_alley') {
      // Restart at a standstill so other movement cannot satisfy the jump check.
      await press(page, 'Enter', 450);
      await press(page, 'Enter', 1000);
      await waitForPark(page);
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
  const playEvents = [];
  const page = await boot(context, 'phone', playEvents);
  const menu = await snapshot(page);
  const rows = menuRows(menu);
  check('phone:six_home_actions', rows.length === 6, { rows });
  const cdp = await context.newCDPSession(page);
  const tap = async (x, y) => {
    const point = await touchPoint(page, x, y);
    await page.touchscreen.tap(point.x, point.y);
    await sleep(480);
  };
  const finger = async (type, x, y) => cdp.send('Input.dispatchTouchEvent', {
    type, touchPoints: type === 'touchEnd' ? [] : [{ ...await touchPoint(page, x, y), id: 0 }] });
  await tap(1160, 72);
  const settings = await snapshot(page, 'phone-settings');
  await tap(860, 145);
  const statsOff = await snapshot(page, 'phone-stats-off');
  await tap(264, 620);
  check('phone:stats_optional', playEvents.length === 0 && difference(settings, statsOff) > 0.08);
  await tap(860, 145);
  const started = page.waitForResponse(r => r.url() === statsEndpoint && r.request().method() === 'POST');
  await tap(992, 620);
  await started;
  await tap(264, 620);
  check('phone:stats_opt_in', playEvents.join() === 'Check,user');
  await tap(520, 310);
  await tap(680, 468);
  const adjusted = await snapshot(page, 'phone-audio-levels');
  const gameTrack = [0.58, 0.42, 0.71, 0.44];
  const musicTrack = [0.58, 0.64, 0.71, 0.66];
  check('phone:adjust_game_and_music', difference(settings, adjusted, gameTrack) > 0.3
    && difference(settings, adjusted, musicTrack) > 0.3);
  await tap(830, 575);
  await menuReady(page, 'phone:settings_back_to_home');
  await tap(950, 320);
  const creator = await snapshot(page, 'phone-skater');
  check('phone:tap_edits_rider', difference(menu, creator, [0, 0, 0.45, 0.75]) > 0.15);
  await tap(530, 156);
  const boards = await snapshot(page, 'phone-boards');
  await tap(308, 303);
  const koi = await snapshot(page, 'phone-board-koi');
  check('phone:board_print', difference(creator, boards, [0.03, 0.31, 0.46, 0.78]) > 0.36
    && difference(boards, koi, [0.69, 0.09, 0.8, 0.64]) > 0.42);
  await tap(110, 650);
  await menuReady(page, 'phone:cancel_to_home');
  // Open the real course and switch the HUD before leaving through Home.
  await tap(172, 650);
  const score = await waitForPark(page, 'phone-bridge-score');
  await tap(187, 40);
  const line = await snapshot(page, 'phone-bridge-line');
  check('phone:bridge_changes_goal', difference(score, line, [0.02, 0.025, 0.18, 0.085]) > 0.5);
  await tap(82, 638);
  const duel = await snapshot(page, 'phone-quick-duel');
  check('phone:two_player_duel', difference(line, duel, [0.02, 0.025, 0.18, 0.085]) > 0.25);
  await tap(1064, 40);
  await tap(1194, 638);
  const split = await waitForPark(page, 'phone-neon-split');
  check('phone:change_course', difference(line, split, [0.02, 0.22, 0.98, 0.66]) > 0.26);
  await tap(1202, 40);
  await menuReady(page, 'phone:bridge_home');
  await tap(236, 425);
  const parks = await snapshot(page, 'phone-picker');
  await finger('touchStart', 630, 300);
  await finger('touchMove', 325, 300);
  await finger('touchEnd');
  await sleep(500);
  const alley = await snapshot(page, 'phone-endless_alley');
  check('phone:swipe_preview', difference(parks, alley, [0.04, 0.23, 0.59, 0.79]) > 0.08);
  await tap(1120, 72);
  await tap(230, 278);
  await waitForPark(page);
  const intro = await snapshot(page, 'phone-thumb-guide');
  const leftThumb = { ...await touchPoint(page, 246, 509), id: 0 };
  const rightThumb = { ...await touchPoint(page, 1000, 509), id: 1 };
  for (const touchPoints of [[leftThumb], [leftThumb, rightThumb], []]) {
    await cdp.send('Input.dispatchTouchEvent', { type: touchPoints.length ? 'touchStart' : 'touchEnd', touchPoints });
    await holdFor(page, 120, 2);
  }
  const lesson = await snapshot(page, 'phone-push-and-brake');
  check('phone:thumb_guide_completed', difference(intro, lesson) > 0.15);
  await tap(190, 64); // Spots
  const spots = await snapshot(page, 'phone-spots');
  check('phone:all_spots', difference(lesson, spots) > 0.25);
  await tap(1000, 66); // Rail School
  await waitForPark(page);
  const ready = await snapshot(page, 'phone-tutorial-ready');
  await snapshot(page, 'phone-full-viewport', true);
  const card = [0.78, 0.025, 0.99, 0.22];
  const meter = [0.755, 0.11, 0.96, 0.23];
  check('phone:tutorial_opens_school', menuTitle(ready) < MENU_WORDMARK_FRACTION && difference(menu, ready) > 0.08);
  const ollie = await touchPoint(page, 1110, 560);
  await finger('touchStart', 290, 430);
  try {
    await finger('touchMove', 290, 280);
    await waitForSchoolCue(page, ready, 'phone', 'brake');
    await finger('touchMove', 290, 575);
    await waitForSchoolCue(page, ready, 'phone', 'ollie');
  } finally {
    await finger('touchEnd');
  }
  // Allow the real client to flush to the intercepted endpoint before
  // turning sharing off, which intentionally discards unsent events.
  const deliveryDeadline = performance.now() + 30000;
  while (!playEvents.includes('Tutorial:RollBrake') && performance.now() < deliveryDeadline) await sleep(100);
  const lanes = await snapshot(page, 'phone-lanes');
  check('phone:braking_updates_hint', difference(ready, lanes, schoolCues.ollie) > 0.1 && difference(ready, lanes, card) > 0.025);
  await tap(74, 75);
  const paused = await snapshot(page, 'phone-paused');
  await tap(1160, 172);
  const muted = await snapshot(page, 'phone-muted');
  await tap(1160, 72);
  const pausedSettings = await snapshot(page, 'phone-paused-settings');
  check('phone:pause_keeps_levels', difference(adjusted, pausedSettings, gameTrack) < 0.05
    && difference(adjusted, pausedSettings, musicTrack) < 0.05);
  await tap(860, 145);
  await tap(992, 620);
  const afterDisable = playEvents.length;
  await tap(860, 145);
  const disabled = await snapshot(page, 'phone-stats-disabled');
  const tutorialStats = {
    started: playEvents.includes('Run:Start:Tutorial'),
    braked: playEvents.includes('Tutorial:RollBrake'),
    previewSent: playEvents.some(event => event.startsWith('Board:')),
  };
  check('phone:stats_tutorial', tutorialStats.started && tutorialStats.braked && !tutorialStats.previewSent, tutorialStats);
  check('phone:stats_off_in_pause', playEvents.filter(e => e === 'user').length === 1
    && difference(statsOff, disabled, [0.08, 0.08, 0.92, 0.76]) < 0.02);
  await tap(264, 620);
  await tap(830, 575);
  await tap(1160, 172);
  const unmuted = await snapshot(page, 'phone-unmuted');
  check('phone:pause_mute_toggle', difference(muted, unmuted, [0.84, 0.19, 0.97, 0.29]) > 0.01);
  await tap(640, 287);
  const sheet = await snapshot(page, 'phone-missions');
  check('phone:checklist', difference(paused, sheet) > 0.06);
  await tap(640, 285); // Ollie, top center of the street grid.
  const reset = await snapshot(page, 'phone-pinned');
  check('phone:pin_resumes_skating', difference(sheet, reset) > 0.3 && difference(reset, lanes, card) > 0.01);
  // Keep the frame that actually shows the full bar before releasing Ollie.
  const brightGold = (r, g, b) => r > 195 && g > 125 && r > b * 1.6;
  const idleGold = pixelsIn(reset, meter, brightGold);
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
    const added = pixelsIn(frame, meter, brightGold) - idleGold;
    let fullBar = false;
    if (added > 0.012) {
      // The hint wraps to different heights. A full meter spans almost the
      // width of the card; its narrow gold row distinguishes it from the title.
      for (let y = Math.ceil(meter[1] * frame.height); y < meter[3] * frame.height; y++) {
        if (pixelsIn(frame, [meter[0], y / frame.height, meter[2], (y + 1) / frame.height], brightGold) > 0.9) {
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
    const until = Date.now() + 30000;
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
  check('phone:no_stats_after_disable', playEvents.length === afterDisable);
  await page.reload({ waitUntil: 'domcontentloaded' });
  await menuReady(page, 'phone:no_offer_after_disable');
  check('phone:stats_still_off', playEvents.length === afterDisable);
  await context.close();
}

async function touchSmoke() {
  const context = await browser.newContext({
    viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1, hasTouch: true, isMobile: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel Tablet) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36',
  });
  const playEvents = [];
  const page = await boot(context, 'touch', playEvents);
  const button = await touchPoint(page, 235, 425);
  const skate = await touchPoint(page, 1010, 518);
  const training = await touchPoint(page, 230, 278);
  const enter = () => page.touchscreen.tap(training.x, training.y);
  await enter();
  await waitForPark(page);
  const intro = await snapshot(page, 'touch-intro');
  const skip = await touchPoint(page, 1180, 58);
  await page.touchscreen.tap(skip.x, skip.y);
  await holdFor(page, 300, 4);
  const spawn = await snapshot(page, 'touch-spawn');
  check('touch:skip_thumb_guide', difference(intro, spawn) > 0.15);
  check('touch:tap_starts_level', menuTitle(spawn) < MENU_WORDMARK_FRACTION);
  // Top-left pause icon is absent from the desktop game and visible on touch.
  const pauseInk = pixelsIn(spawn, [0.035, 0.08, 0.115, 0.18], (r, g, b) => r > 185 && g > 185 && b > 175);
  check('touch:controls_visible', pauseInk > 0.006, { icon_light_fraction: pauseInk });
  const cdp = await context.newCDPSession(page);
  const center = await touchPoint(page, 375, 320);
  const outward = await touchPoint(page, 375, 185);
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
  const controls = await touchPoint(page, 640, 396);
  await page.touchscreen.tap(controls.x, controls.y);
  await holdFor(page, 460, 5);
  const guide = await snapshot(page, 'touch-controls-guide');
  const headings = pixelsIn(guide, [0.07, 0.22, 0.31, 0.74], accent);
  check('touch:gesture_guide_visible', headings > 0.008, { headings });
  const back = await touchPoint(page, 445, 548);
  await page.touchscreen.tap(back.x, back.y);
  await holdFor(page, 460, 5);
  // Back returns focus to the button that opened the panel. Compare the
  // heading and unchanged Missions row, then verify the focused button.
  const checkPauseReturn = async (label, y) => {
    const frame = await snapshot(page, label);
    const heading = difference(paused, frame, [0.1, 0.02, 0.9, 0.16]);
    const missions = difference(paused, frame, [0.30, 0.34, 0.70, 0.44]);
    const focus = pixelsIn(frame, [0.32, y - 0.03, 0.68, y + 0.03],
      (r, g, b) => r > 220 && g > 155 && b < 140);
    check('touch:' + label, heading < 0.005 && missions < 0.005 && focus > 0.65, { heading, missions, focus });
  };
  await checkPauseReturn('guide_back_to_pause', 0.54);
  const select = await touchPoint(page, 640, 505);
  await page.touchscreen.tap(select.x, select.y);
  await holdFor(page, 450, 5);
  check('touch:level_select', difference(paused, await snapshot(page, 'touch-level-select')) > 0.25);
  const close = await touchPoint(page, 1130, 75);
  await page.touchscreen.tap(close.x, close.y);
  await holdFor(page, 350, 4);
  await checkPauseReturn('level_select_back', 0.69);
  const quit = await touchPoint(page, 640, 612);
  await page.touchscreen.tap(quit.x, quit.y);
  await sleep(300);
  await menuReady(page, 'touch:return_to_menu');
  await snapshot(page, 'touch-returned-menu');
  // Play is independent of mission progress.
  await page.touchscreen.tap(button.x, button.y);
  await sleep(500);
  const next = await touchPoint(page, 701, 640);
  await page.touchscreen.tap(next.x, next.y);
  await sleep(500);
  const unlocked = await snapshot(page, 'touch-endless_alley-preview');
  await page.touchscreen.tap(skate.x, skate.y);
  await waitForPark(page);
  const runway = await snapshot(page, 'touch-endless_alley');
  check('touch:open_alley_without_training', difference(unlocked, runway) > 0.3 && difference(spawn, runway) > 0.08);
  const ollie = await touchPoint(page, 832, 410);
  // The board can look grounded a frame before the landing is scored.
  // Wait for the mocked landing request to finish before reloading the page.
  const landing = 'FirstTrick:TrickMatch';
  const [shot] = await Promise.all([
    observeOllie(page, 'touch', held => cdp.send('Input.dispatchTouchEvent',
      held ? { type: 'touchStart', touchPoints: [{ ...ollie, id: 0 }] } : { type: 'touchEnd', touchPoints: [] }), check, args.out),
    page.waitForEvent('requestfinished', {
      predicate: request => request.url() === statsEndpoint && request.method() === 'POST'
        && request.postDataJSON().events.some(event => event[0] === landing),
      timeout: Math.min(args.timeout, 120000),
    }),
  ]);
  if (shot) report.screenshots.push(shot);
  check('touch:stats_first_landing', playEvents.filter(name => name === landing).length === 1);
  const sessions = () => playEvents.filter(name => name === 'user').length;
  const beforeReload = sessions();
  await page.reload({ waitUntil: 'domcontentloaded' });
  await menuReady(page, 'touch:no_repeat_stats_offer');
  // Deliver the old session end before starting the new one.
  const deadline = performance.now() + 12000;
  while (sessions() === beforeReload && performance.now() < deadline) await sleep(100);
  check('touch:stats_choice_restored', beforeReload > 0 && sessions() === beforeReload + 1
    && playEvents.lastIndexOf('session_end') > 0 && playEvents.lastIndexOf('session_end') < playEvents.lastIndexOf('user'));
  await context.close();
}

try {
  args = argumentsFrom(process.argv.slice(2));
  levels = (await readdir(new URL('../../levels/', import.meta.url)))
    .filter(name => name.endsWith('.ssk') && !name.startsWith('_')).sort().map(name => name.slice(0, -4));
  const order = ['first_line', 'endless_alley', 'school_yard', 'shopping_mall', 'skate_park', 'mexico', 'new_york'];
  if (levels.join() !== [...order].sort().join()) throw new Error('Unexpected shipped park catalog');
  const preview = await readdir(new URL('../../levels/preview/', import.meta.url));
  if (!preview.includes('turntable.ssk')) throw new Error('Missing Turntable');
  levels = ['first_line', 'turntable', ...order.slice(1)];
  await mkdir(args.out, { recursive: true });
  await writeFile(join(args.out, 'report.json'), JSON.stringify(report, null, 2));
  report.url = args.url;
  browser = await chromium.launch({ headless: true, timeout: Math.min(args.timeout, 30000), args: ['--window-size=1280,720', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--disable-vulkan'] });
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
