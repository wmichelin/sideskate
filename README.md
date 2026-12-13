# SlashFM Arcade Skateboarding

Godot 4.7 3D skate prototype with an analytical simulation in logical X/Z + height.

Gameplay authority is the analytical sim ([`docs/movement_contract.md`](docs/movement_contract.md)). Overview: [`docs/gameplay.md`](docs/gameplay.md).

## Run

Open the project in Godot **4.7** and play. Choose **Play** to browse the parks.
For a fresh checkout, the unattended setup below installs the pinned engine and
imports are handled by the check commands.

## My skater

Choose a hairstyle and a hat independently. Regular puts your left foot forward and Goofy puts your right foot forward. Tap the rider at home to edit. Drag to spin and pinch or scroll to zoom on either screen. **Save look** keeps your choices on this device.

## Controls

| Input | Action |
|-------|--------|
| WASD / arrows / left stick | Steer on the ground. Hold toward a reachable pipe through takeoff to transfer. Otherwise hold outward through the lip to deck out and spin. Start A/D, ← / → or the left stick sideways in air to spin in place. ↑ / ↓ still changes depth. |
| Space / Cross (×) | Hold to charge ollie; release to jump |
| 1–8 / numpad 1–8 | Tap while holding Space to pick a flip, or tap in midair to start or chain flips |
| F / Square (□) | Tap in the air after an ollie or quarter-pipe launch to kickflip |
| Right stick | Sideways for kickflip, up for tre flip, down for double kickflip |
| Up + F / Down + F | Tre flip / double kickflip |
| P / T / R2 | Hold before takeoff for a spine (rising) or acid drop (falling) |
| Q / L1 · E / R1 | Air spin CCW / CW |
| Hold Space / Cross (×) through landing | Coast in a manual. Transitions add a revert. Release to pop again before the board slows to a stop. |
| Hold Space / Cross (×) in the air | Catch a rail. Release to ollie off or keep holding to ride to the end. |
| Esc / Options | Pause (Return to Main Menu from pause) |
| Y | Fall |

On a keyboard, hold **Space** until the bar fills, tap **1**, release **Space**,
then tap **2** in the air for a kickflip into a heelflip. Tap **1** again instead
to repeat the kickflip. Skip the number for a plain ollie. Press **Esc** and
choose **Controls** to see all eight keys.

On touch, drag anywhere on the **left half** to steer or spin. Hold anywhere on the **right half** to charge Ollie. Lift to jump or swipe to flip. Repeat in the air to chain tricks. Hold through landing for a manual or over a rail to grind. Hold toward the next pipe **before takeoff** to transfer. A fresh drag in the air spins, even beside a reachable pipe.

Swipe →, ↓ or ← for a kickflip, heelflip or double heelflip. The lower diagonals ↘ and ↙ give a 360 hardflip or 360 inward heel. Quickly swipe ↖, ↑ or ↗ at takeoff, off a rail or in the air for a frontside shove-it, impossible or backside shove-it. Hold those directions in the air to grab Melon, Nosegrab or Indy.

## Levels

Choose **Play** and swipe or press left and right to preview six parks. Start at **Rail School**. You can leave at any time and pick up where you left off.

1. Roll on the flat and steer the other way to brake.
2. Change lanes while rolling. Drag up on the left to go farther from the camera or down to come closer. Use W/S or the left stick on other devices.
3. Hold Ollie, release and land on the flat.
4. Land any swipe trick. Try holding on the right and swiping right for a kickflip.

After braking, try lanes and ollies in either order. Finishing either opens the flip mission. All four basics open the other parks together. Pause to pin a mission or check your progress.

For extra practice, release Ollie at the gold stripes and hold again to grind any of the five rails. Try landing a grab, linking two flips in one jump or transferring over the spine in the far lane. On approach, hold toward the opposite pipe through takeoff.

The other five parks each have three medals. Pause to check their objectives. Medals, best scores and combos stay on this device.

**Dawn Halfpipe** is one uninterrupted halfpipe. Push left or right up to speed,
then let go and coast between the walls. Swipe as you clear the coping to flip.
For more airtime, charge an ollie and release high on the wall.

**Harbor Yard** starts in line with a long rail. Grind it, drift toward the fence
for the second rail and cut back toward the camera for the last one. The banks
along the edges give you another way across.

**Lava Loop** has three ramp jumps. Build speed on the straight and ride up each
ramp to clear the lava. To go around the gaps, take the near lane, then the
fence lane, then the near lane again. Watch for the rails on those routes.

**Moonlit Bowls** links three bowls with two spines. Get up to speed and
hold toward the next pipe through both crossings. Skate
around the first spine near the camera or the second along the fence.

**Sunset Run** has a flat runway between two quarter pipes. Skate right and
slightly toward the fence to find the gold rail. The starting lane stays clear
for flips. Hold Space or Cross for a quarter second, release for an ollie, then
tap 1 or Square during the rise. Hold ← or → to spin. Release to stop. Land at any angle. The rider and board pivot together to the nearest half-turn.

On a quarter pipe, coast through the lip and swipe right during the rise to
kickflip back into the pipe. For a fly-out, steer outward at the lip and
swipe right while rising. Both work without charging an ollie.

Playable parks live at the top of `levels/`. The retired tutorial maps remain as geometry fixtures in `levels/tutorial/`. Layers and Offset Demo remain available as `layered_demo`
and `offset_demo` in `debug_levels/` with debug tools enabled.
Format: [docs/level_format.md](docs/level_format.md).

## Unattended checks

Requires Python **3.11+**. Automatic engine setup supports Linux x86_64 and macOS;
Linux rendering uses Xvfb (setup caches it on apt-based systems when missing).
An explicit `GODOT` selects the engine. Otherwise checks prefer the pinned tool
cache, then `godot4`/`godot` on `PATH` and the macOS application. Web checks
require templates for the selected engine’s exact patch and release status. Engine/template downloads have pinned checksums
in `tools/godot.py`; the default cache is `~/.cache/sideskate`
(`SIDESKATE_TOOL_CACHE` overrides it).

```bash
./tools/check.sh setup
./tools/check.sh all
```

`all` imports the project, runs the tests and complete gameplay scenarios, then
captures all five required debug maps. It uses the OpenGL Compatibility renderer by
default and drives the real player/menu inputs without an editor or user input.
Each child process has a timeout; success requires a completed nonempty report
and no unexpected engine/script errors or invariant diagnostics.

For focused iteration:

```bash
./tools/check.sh audio               # verify skate cues and capture the native audio mix
./tools/check.sh tests
./tools/check.sh tests --test test_sim_replay.gd
./tools/check.sh tests --test test_sim_replay.gd --sim-soak --no-debug-tools
./tools/check.sh gameplay --scenario all
./tools/check.sh gameplay --scenario tutorial  # menu, missions and park access with all three input devices
./tools/check.sh replay       # compare 30/60/120 FPS and replay every recording
./tools/check.sh gameplay --level res://levels/sunset.ssk --scenario spawn
./tools/check.sh render --level plaza_default
./tools/render_iteration.sh plaza_default spawn pair
```

Use an existing playable `.ssk` path for `--level`; debug map basenames also work.
Gameplay scenarios are `spawn`, `gameplay` (menu/movement/ollie/pause), `air-out`,
`fly-out`, `spine`, `acid`, `ramp-peak`, `grind`, `fall`, `lava`, `animation`, `flips`, `pipe-flips`, and `all`.
Use `--max-fps 30`, `60`, or `120` to compare native gameplay hashes at equal
physics checkpoints; physics remains at 60 Hz. Only capture pose `spawn` is
supported. Legacy `pair` performs real Escape → pause
→ main menu → reload. `--renderer forward_plus` selects the production renderer
when the host supports it; the legacy render script defaults to Forward+.

Reports, logs, screenshots and recordings go to `artifacts/checks/`; `--out DIR`
chooses another destination. The legacy script keeps
`artifacts/render_compare/<level>/spawn/`. Inspect screenshots as well as reports.
Test suites also run from `tests/TestRunner.tscn` with F6 after import.
`python3 tools/verification/runner_contract.py` verifies failure handling by
injecting broken scripts into a temporary checkout. CI runs these checks and
uploads evidence; scheduled/manual runs also include the longer memory soak.

## Record gameplay

With the engine/display setup above and `ffmpeg` installed:

```bash
python3 tools/record_gameplay.py
python3 tools/record_gameplay.py --scenario animation
python3 tools/record_gameplay.py --scenario flips
```

This drives real game inputs with the normal follow camera, checks the gameplay
report and replays the recorded sessions, then encodes a 720p, 60 FPS MP4 at
`artifacts/checks/video/sideskate-gameplay.mp4`. Use `--out DIR` to choose another
destination. Video capture uses the Forward+ renderer and requires a compatible
GPU or software Vulkan driver.

## Local Web checks

Web smoke checks need Node.js/npm, Chromium and matching Godot export templates:

```bash
./tools/check.sh setup --web
npm ci --prefix tools/browser
npm run --prefix tools/browser install-browser
./tools/check.sh export
./tools/check.sh web
```

`export` writes `build/html5/index.html` and its packaged resources.
`web` exports the same local release build, serves it on loopback and runs
browser checks with screenshots and console/network diagnostics under
`artifacts/checks/web/`. It does not publish. Synthetic browser touch input supplements actual-device testing.
Release builds exclude debug tools/maps and do not retain ordinary sim traces;
explicit diagnostic recording is separate from debug UI availability.

## Android

Run `./tools/android.sh VERSION_CODE [GIT_REVISION]` on the signing Mac with a
new version code. The script tests a clean export and verifies signatures,
levels and skyline shaders in both packages. It uses Godot 4.7.1, JDK 17 and
Android SDK 36 with Build Tools 36.1.0. Set the SDK paths in Godot Editor Settings.

The APK in `build/android/` updates SideSkate Direct in place. The Play bundle
has a separate package ID and save data. Both builds stay local.

## iOS

Run `python3 tools/ios.py device` on macOS for an unsigned device build.
See [iOS builds and Simulator setup](docs/ios.md) for requirements and testing.

## Deploy (itch.io HTML5)

Prod page: [wmichelin.itch.io/sideskater](https://wmichelin.itch.io/sideskater)

Prerequisites:

1. Godot **4.7** with **Web** export templates installed
2. [butler](https://itch.io/docs/butler/installing.html) on `PATH` and `butler login`

```bash
./tools/deploy_prod.sh
```

Exports a clean release Web build (no debug tools) to `build/html5/`, then pushes
channel `html5` on `wmichelin/sideskater` (overrides that channel’s previous build).

- `DRY_RUN=1 ./tools/deploy_prod.sh` — export only
- `GODOT=/path/to/Godot` — override binary
- `USERVERSION=1.2.3` — override butler version label (default: git short SHA)

After the **first** push, on the itch Edit game page: set kind to **HTML**, mark the
`html5` upload playable in browser, then delete/hide any old manual upload.
Prod currently uses a **no-threads** Web build (SharedArrayBuffer not required).
