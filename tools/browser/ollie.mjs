import { PNG } from 'pngjs';
import { writeFile } from 'node:fs/promises';
import { join } from 'node:path';

// Endless Alley has a level, uninterrupted runway. From behind the rider,
// the dark clothes move up against the lavender pavement during an ollie.
// Track the median occupied row to ignore small distant skyline fragments,
// the shadow off to the side, and the HUD above and below the playfield.
function riderHeight(image) {
  const { width, height, data } = image;
  const rows = [];
  for (let y = Math.floor(height * 0.20); y < height * 0.91; y++) {
    let dark = 0;
    for (let x = Math.floor(width * 0.473); x < width * 0.527; x++) {
      const i = 4 * (y * width + x);
      if (data[i] < 73 && data[i + 1] < 73 && data[i + 2] < 95) dark++;
    }
    if (dark >= width * 0.009) rows.push(y);
  }
  if (rows.length < height * 0.13) return null;
  return rows[Math.floor(rows.length / 2)] / height;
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
    const distance = riderHeight(frame);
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
    const peak = gaps.findIndex(gap => gap > 0.16);
    return peak >= 0 && gaps.slice(peak + 1).some(gap => Math.abs(gap) < 0.075);
  };
  try {
    await session.send('Page.startScreencast', { format: 'png', maxWidth: 400, maxHeight: 240 });
    const settleBy = Date.now() + 30000;
    while (gaps.length < 4 && Date.now() < settleBy) await page.waitForTimeout(50);
    check(label + ':omitted_ollie_stays_grounded',
      gaps.length > 1 && baseline > 0.59 && baseline < 0.80 && gaps.every(gap => Math.abs(gap) < 0.035), { resting_row: baseline, lift_in_screen_heights: gaps.slice() });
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
    check(label + ':ollie_lifts_and_lands', completedJump(), { resting_row: baseline, lift_in_screen_heights: gaps.slice() });
    if (airborne && peak > 0.16) {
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
