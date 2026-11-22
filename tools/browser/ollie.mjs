import { PNG } from 'pngjs';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';

// On the flat spawn in Layers the brightly painted nose and tail sit directly
// above their shadow. Measure their separation in board widths, so the same
// observation works on desktop, touch, and downscaled Chromium frames.
function shadowGap(image) {
  const { width, height, data } = image;
  let left = width, right = -1, bottom = -1, red = 0, blue = 0;
  for (let y = Math.floor(height * 0.35); y < height * 0.85; y++) {
    for (let x = Math.floor(width * 0.15); x < width * 0.88; x++) {
      const i = 4 * (y * width + x);
      const r = data[i], g = data[i + 1], b = data[i + 2];
      if (r > 170 && r > g * 1.8 && r > b * 1.8) red++;
      else if (b > 110 && b > r * 1.5 && b > g * 1.4) blue++;
      else continue;
      left = Math.min(left, x);
      right = Math.max(right, x);
      bottom = Math.max(bottom, y);
    }
  }
  const board = right - left + 1;
  if (red < 3 || blue < 3 || board < 5 || board > width * 0.15) return null;
  const center = (left + right) / 2;
  for (let y = bottom + 2; y < height; y++) {
    let dark = 0;
    for (let x = Math.floor(center - 0.2 * board); x < Math.min(width, center + 2.5 * board); x++) {
      const i = 4 * (y * width + x);
      if (data[i] < 60 && data[i + 1] < 77 && data[i + 2] < 79) dark++;
    }
    if (dark >= Math.max(2, Math.ceil(board * 0.22))) return (y - bottom) / board;
  }
  return null;
}

export async function observeOllie(page, label, setHeld, check, out) {
  const session = await page.context().newCDPSession(page);
  let gaps = [];
  let observingJump = false;
  let peak = 0;
  let airborne = null;
  session.on('Page.screencastFrame', ({ data, sessionId }) => {
    session.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    const buffer = Buffer.from(data, 'base64');
    const frame = PNG.sync.read(buffer);
    const gap = shadowGap(frame);
    if (gap !== null) {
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
      gaps.length > 0 && gaps.every(gap => gap < 0.65), { shadow_gaps_in_board_widths: gaps.slice() });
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
    check(label + ':ollie_lifts_and_lands', completedJump(), { shadow_gaps_in_board_widths: gaps.slice() });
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
