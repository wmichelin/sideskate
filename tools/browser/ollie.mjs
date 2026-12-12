import { PNG } from 'pngjs';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';

// The tighter follow camera can take the shadow offscreen at the apex.
// On Layers, measure the painted tips relative to the fixed far edge of
// the upper plaza instead. The screencast can crop the canvas on macOS.
function deckToEdge(image) {
  const { width, height, data } = image;
  let left = width, right = -1, bottom = -1, red = 0, blue = 0;
  // Restrict the search to the two bright, upturned ends of the deck.
  for (let y = Math.floor(height * 0.48); y < height * 0.86; y++) {
    for (let x = Math.floor(width * 0.40); x < width * 0.89; x++) {
      const i = 4 * (y * width + x);
      const r = data[i], g = data[i + 1], b = data[i + 2];
      if (r > 185 && r > g * 1.55 && b > 60 && g < b * 1.55) red++;
      else if (b > 180 && b > r * 1.5 && b > g * 1.24) blue++;
      else continue;
      left = Math.min(left, x);
      right = Math.max(right, x);
      bottom = Math.max(bottom, y);
    }
  }
  const board = right - left + 1;
  if (red < 3 || blue < 3 || board < 5 || board > width * 0.15) return null;
  // Look just beside the rider to avoid including the shoes and deck.
  for (let y = Math.floor(height * 0.30); y < height; y++) {
    let concrete = 0;
    for (let x = left - Math.round(board * 0.6); x < left - 2; x++) {
      const i = 4 * (y * width + x);
      const r = data[i], g = data[i + 1], b = data[i + 2];
      if (r > 100 && Math.abs(g - r) < 15 && b > r + 12 && b < r + 52) concrete++;
    }
    if (concrete >= Math.ceil(board * 0.25)) return (bottom - y) / board;
  }
  return null;
}

export async function observeOllie(page, label, setHeld, check, out) {
  const session = await page.context().newCDPSession(page);
  let gaps = [];
  let observingJump = false;
  let baseline = 0;
  let peak = 0;
  let airborne = null;
  session.on('Page.screencastFrame', ({ data, sessionId }) => {
    session.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    const buffer = Buffer.from(data, 'base64');
    const frame = PNG.sync.read(buffer);
    const distance = deckToEdge(frame);
    if (distance !== null) {
      if (!observingJump && !gaps.length) baseline = distance;
      const gap = baseline - distance;
      gaps.push(gap);
      if (observingJump && gap > peak) {
        peak = gap;
        airborne = { buffer, width: frame.width, height: frame.height };
      }
    }
  });
  // Several drawn frames can share a physics tick, or a slow renderer can
  // consume several ticks per frame. Observe the arch, regardless of frame index.
  const completedJump = () => {
    const peak = gaps.findIndex(gap => gap > 0.95);
    return peak >= 0 && gaps.slice(peak + 1).some(gap => gap < 0.55);
  };
  try {
    await session.send('Page.startScreencast', { format: 'png', maxWidth: 400, maxHeight: 240 });
    await page.waitForTimeout(1000);
    check(label + ':omitted_ollie_stays_grounded',
      gaps.length > 1 && baseline > 0.95 && gaps.every(gap => Math.abs(gap) < 0.30), { resting_distance: baseline, lift_in_board_widths: gaps.slice() });
    gaps = [];
    observingJump = true;
    await setHeld(true);
    // Charge from rest, before skating toward another surface.
    await Promise.all([
      page.waitForTimeout(160),
      page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))),
    ]);
    await setHeld(false);
    const until = Date.now() + 5000;
    while (Date.now() < until && !completedJump()) await page.waitForTimeout(40);
    check(label + ':ollie_lifts_and_lands', completedJump(), { resting_distance: baseline, lift_in_board_widths: gaps.slice() });
    if (airborne && peak > 0.95) {
      const name = label + '-ollie';
      const path = join(out, name + '.png');
      await writeFile(path, airborne.buffer);
      return { name, path, width: airborne.width, height: airborne.height };
    }
    return null;
  } finally {
    await session.detach();
  }
}
