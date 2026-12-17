import { PNG } from 'pngjs';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';

// The follow camera keeps the rider nearly centered during the jump. Track
// the lower edge of the denim against the far fence on School Yard. Both
// remain visible when the rider's shadow leaves the cropped screencast.
function stanceToFence(image) {
  const { width, height, data } = image;
  let left = width, right = -1, bottom = -1, denim = 0;
  for (let y = Math.floor(height * 0.45); y < height * 0.625; y++) {
    for (let x = Math.floor(width * 0.44); x < width * 0.56; x++) {
      const i = 4 * (y * width + x);
      const r = data[i], g = data[i + 1], b = data[i + 2];
      // The court has much more green than the denim. Restrict detection
      // to the centered rider so the indigo fence posts cannot extend the stance.
      if (r > 69 || g > 64 || b <= r * 1.5 || b <= g + 4 || b <= 32) continue;
      denim++;
      left = Math.min(left, x);
      right = Math.max(right, x);
      bottom = Math.max(bottom, y);
    }
  }
  const stance = right - left + 1;
  if (denim < 12 || stance < 5 || stance > width * 0.15) return null;
  // Look just to the left of the legs for the long dark footing of the
  // fence. The concrete below it is much lighter than the steel.
  for (let y = bottom - Math.round(height * 0.10); y > height * 0.25; y--) {
    let steel = 0;
    const span = Math.round(height * 0.11);
    for (let x = left - 2 * span; x < left - span; x++) {
      const i = 4 * (y * width + x);
      if (data[i] < 108 && data[i + 1] < 94 && data[i + 2] < 91) steel++;
    }
    if (steel > span * 0.7) return { distance: bottom - y, stance };
  }
  return null;
}

export async function observeOllie(page, label, setHeld, check, out) {
  const session = await page.context().newCDPSession(page);
  let gaps = [];
  let observingJump = false;
  let baseline = 0;
  let stance = 0;
  let peak = 0;
  let airborne = null;
  session.on('Page.screencastFrame', ({ data, sessionId }) => {
    session.send('Page.screencastFrameAck', { sessionId }).catch(() => {});
    const buffer = Buffer.from(data, 'base64');
    const frame = PNG.sync.read(buffer);
    const sample = stanceToFence(frame);
    if (sample !== null) {
      if (!stance) stance = sample.stance;
      const distance = sample.distance / stance;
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
    const settleBy = Date.now() + 30000;
    while (gaps.length < 4 && Date.now() < settleBy) await page.waitForTimeout(50);
    check(label + ':omitted_ollie_stays_grounded',
      gaps.length > 1 && baseline > 0.95 && gaps.every(gap => Math.abs(gap) < 0.30), { resting_distance: baseline, lift_in_stance_widths: gaps.slice() });
    gaps = [];
    observingJump = true;
    await setHeld(true);
    // Allow a full 250 ms charge from rest on the flat runway.
    await Promise.all([
      page.waitForTimeout(300),
      page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))),
    ]);
    await setHeld(false);
    const until = Date.now() + 45000;
    while (Date.now() < until && !completedJump()) await page.waitForTimeout(40);
    check(label + ':ollie_lifts_and_lands', completedJump(), { resting_distance: baseline, lift_in_stance_widths: gaps.slice() });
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
