# slashFM skateboarding

A 3D arcade skateboarding game for touch, controller and keyboard. Built with Godot 4.7.

Gameplay authority is the analytical sim ([`docs/movement_contract.md`](docs/movement_contract.md)). Overview: [`docs/gameplay.md`](docs/gameplay.md).

## Run

Open the project in Godot **4.7.1** and play. Choose **Tutorial** to learn the controls on your board. You can also go straight to **Skate Parks** for Trick Match and Free Skate.
For a fresh checkout, the unattended setup below installs the pinned engine and
imports are handled by the check commands.

## Mac trackpad

The native Mac app hides the pointer and keeps it centered while you skate.
Press **Esc** to get the pointer back. Use **A / D** to steer or spin and
**W / S** to change lanes. Release the keys to stop spinning. You can keep
steering while you use the whole trackpad.

- Rest one finger on the trackpad to charge. **Lift to ollie.** No click is needed.
- **Swipe as you lift to flip.** In side view, riding right in regular stance,
  swipe ↑ for a kickflip or ↓ for a heelflip. The arrows next to 1–8 show the
  directions for your current stance and view.
- Swipe again in the air to grab. Hold to extend the grab. In Quick Lines,
  lift or swipe in gold to jump to the rail.

Use **Space** and **1–8** for keyboard tricks, including in the browser.
Choose **Esc → Controls → Flip / Grab** to check the eight directions.

To build on macOS, install the Xcode command line tools, CMake 3.24+,
Python 3.11+ and the macOS export template matching your Godot 4.7.x editor.
Run `python3 tools/macos.py --export` for a local, ad hoc signed universal
app and ZIP in `build/macos/`. The first build fetches the pinned Godot C++
bindings. Run without `--export` to install and test just the trackpad
extension for development. Restart any open editor after building it.

`python3 tools/macos.py --export --rear-preview` puts the
[camera playtest](docs/gameplay.md#rear-camera-playtest) in `build/macos-rear/`.
Press **W** to push, use **A / D** to carve or spin, and **S** to brake.
In regular stance, swipe ← for a kickflip or → for a heelflip. Open **Pause**
to switch views.

## Quick Lines

Drag on the left half to steer. Move right toward the curb, move up or down to change lanes, or pull back to brake and reverse. Lift to coast. In the air, drag to spin and lift to stop turning.

Hold on the right half to charge a jump. Holding alone starts a straight approach until you steer. Lift inside the gold band to jump from the curb to the rail, or swipe as you lift to flip. Hold again on the rail and swipe off the end. Land your line within eight seconds. Hold again after landing for the next attempt. Pink marks your previous jump.

**Score** tracks your best landed line. Reach the first raised rail and land clean to score. Each flip is worth 300 points. Land two different flips as you reach new obstacles or finish the line for **Mix**, one extra step on your multiplier. Hops back onto the same obstacle earn their points once. **Line** hides points and saves your marks across attempts.

After earning Pit Crew, look for the early mint band in Bridge Run's Score mode. Flip there to land on the curb, hold again and flip in gold to reach the rail. Add a third flip as you leave the rail. This approach works from the first run, even before the band appears.

| Course | Try this | Marks |
|---|---|---|
| Bridge Run | Flip onto the rail, then flip off it. | Link, Flip in, Flip out |
| Neon Split | Flip off the first rail in mint to finish on the street. Wait for gold to reach both rails. Each exit has its own record. | Street, Both, Mix two different flips |
| Pier Relay | Hold as you approach each rail. Jump in gold to reach the next one. | Pair, Triple, Spin in a three-rail line |

Choose **2P Duel** between attempts. Pass the same device back and forth for three tries each. Highest single line wins. The other skater starts the rematch. Duel scores stay separate from your solo records and rewards.

| Action | Keyboard | Controller |
|---|---|---|
| Hold, then release | Space or 1–8 for flips | A, X for kickflip or Y for heelflip |
| Steer on the ground or spin in the air | WASD or arrows | Left stick |
| Score / Line | Tab | Right shoulder |
| Restart a solo attempt | R | Left shoulder |
| Next course | C | D-pad ↑ |
| Duel / Solo | P | D-pad ↓ |

## Daily Spot

Pick **Daily Spot** on the home screen. Everyone gets the same spot until midnight UTC. Move or ollie to start the 20 seconds. Your highest combo landed before time runs out counts. Retry as often as you want with **R**, the top gamepad face button or **Retry**.

- Land a combo on consecutive days to earn Mint Flash on day 1, a pink shirt color on day 3 and a gold hat color on day 7. Equip them in **My Skater**. You keep them if your streak breaks.
- **Watch mine** replays your best line. The date arrows let you practice old spots without affecting your streak or the rankings.
- Rankings start offline. **View rankings** connects to the leaderboard. If a higher score is available, choose **Chase** after a run to try to beat it. **Watch #1** plays the leading line when its replay is available.
- **Post best** lets you review your score before sharing it and the replay inputs under a generated name. Only the leading replay stays on the board. On the same device, choose the date, **View rankings → Remove → Remove score** to take down your post. Your local best and streak stay put.
- **Close** disconnects from rankings. **Settings → Privacy & credits** explains storage and sharing offline.

## Optional play stats

On iOS and Web, players with sharing off get a one-time choice at launch.
**No thanks** continues without sending stats. **Sure!** helps us see
which runs get a retry, how long the first trick takes and where skaters
leave the tutorial. All modes and rewards work either way.

Change your choice in **Settings → Play stats**. Sharing uses a separate
random ID and leaves out scores, replay inputs and ranking credentials.
Save your stats ID for data requests before turning it off.

## Trick Match

Choose **Skate Parks**, pick a park and start **Trick Match**. The clock starts as soon as the park loads. Match as many challenges as you can in 60 seconds. Free Skate is the untimed choice on the same screen. Training stays separate.

Match **any of the three calls**. The first two come from an Ollie, eight flips and eight grabs. The third uses an obstacle in the park. Each completed call gets a replacement. At least one call always starts with a plain Ollie or a single flip you can land from flat ground. Controls and stance change the hints.

- **+** means do the moves in one jump. **→** connects steps in one continuous combo. Extra moves are fine.
- For **Kickflip → Manual → Heelflip**, land the Kickflip with Ollie held, then flip out of the manual and land clean.
- For **50-50 → Nosegrind**, change the hold on the rail. Jump or ride off and land clean.
- Each contact can finish one call. A linked combo can finish several. Land clean before time runs out to bank them. If you fall, your previous choices return.
- Pause stops the clock. Results show matches, score and best combo. Each park saves its own best match count on this device.

## My Skater

Choose a hairstyle and a hat independently. Regular puts your left foot forward and Goofy puts your right foot forward. Tap the rider at home to edit. Drag to spin and pinch or scroll to zoom on either screen. **Save look** keeps your choices on this device.

Choose **Boards** to see each print on the 3D deck. You can inspect locked boards and see how to earn them. **Shuffle** picks from the boards you own. **Cancel** leaves your saved look alone.

| Boards | How to get them |
|---|---|
| Classic, Blackout, Koi Tide, Ghost Track, Sunset Strip, Viper | Available from the start |
| Mint Flash | Land a combo in today’s Daily Spot |
| Pit Crew | Score 5,000 in Bridge Run or earn all three marks there |
| Orbit | Set a score on both Neon Split exits or earn all three marks there |
| Kraken | Score 20,000 in Pier Relay or earn all three marks there |

## Park controls

Open **Controls** at home or from Pause for the guide. It follows your active input device and stance.

| Input | Action |
|-------|--------|
| WASD / arrows / left stick | Steer on the ground. Hold toward a reachable pipe through takeoff to transfer. Otherwise hold outward through the lip to deck out and spin. Start A/D, ← / → or the left stick sideways in air to spin in place. Up/down changes lanes on the ground. |
| Left stick ↑ / ↓ during an ollie | Hold ↑ through takeoff to spin counterclockwise or ↓ to spin clockwise. Center to stop spinning and drifting between lanes. Push again for spin only. |
| Space / Cross (×) | Hold to charge ollie; release to jump |
| 1–8 / numpad 1–8 | Select a flip while charging, or tap in air for a grab |
| F / Square (□) | Kickflip on takeoff, Indy in flight |
| Right stick | Flick on support to flip, flick in the air to grab. Hold to extend the grab. |
| P / T / R2 | Hold before takeoff for a spine (rising) or acid drop (falling) |
| Q / L1 · E / R1 | Air spin CCW / CW |
| Hold Space / Cross (×) through landing | Coast in a manual. Transitions add a revert. Release to pop again before the board slows to a stop. |
| Hold right stick or right drag toward travel in the air | Land a nose manual. Use J when moving left or L when moving right on keyboard. |
| Quick half-circle on left stick, left touch area or WASD | Pivot a manual into a nose manual or back. On four wheels, revert on flat ground. Center between turns. |
| Tap Space / Cross (×) in the air | Land directly on a rail to grind or tap as you descend for a wider catch. Hold and release to ollie off. |
| Esc / Options | Pause (Return to Main Menu from pause) |
| Y on keyboard | Fall in debug builds |

On a keyboard, hold **Space**, tap **1**, release **Space**, then tap **2** in the air for a kickflip into Indy. Skip the first number for a plain ollie.

Line up your ollie before takeoff. Hold the stick to carry your lane speed. Changing direction in the air changes spin. Centering stops lane movement for the rest of the jump and keeps your forward speed. W/S, ↑/↓ and vertical drags on the left work the same way.

On touch, drag on the left to steer or spin. Hold on the right to charge. Lift to ollie or swipe to flip. Start a fresh swipe in flight for a short grab or hold to extend it. Land on a rail to grind or tap the right side for help catching it. Hold through landing for a manual. Swipe from the held position to flip out of a grind or manual.

### Trick directions

In rear view, flick **↑ for a Frontside shove-it** or **↓ for a Pop shuv-it** on takeoff. A fresh upward flick in the air still grabs the nose.

The table shows side view for a regular skater riding right. Rotate the arrows 180° when riding left. In side view, goofy and switch each exchange up and down, including the diagonals. In rear view the nose points up. Your flicks stay in place when you land switch. A jump keeps its takeoff directions through spins. The number keys always select the same flip and grab.

| Stick or swipe | Number | Flip on support | Grab in air | Hold on a rail with Ollie |
|---|---|---|---|---|
| ↑ | 1 | Kickflip | Method | 50-50 |
| ↗ | 7 | Hardflip | Benihana | Crook (J) |
| → | 3 | Frontside shove-it | Nosegrab | Nosegrind (K) |
| ↘ | 8 | Inward heel | Shifty mute | Overcrook (L) |
| ↓ | 2 | Heelflip | Indy | 50-50 |
| ↙ | 6 | Laser flip | One-foot tailgrab | Feeble (O) |
| ← | 4 | Pop shuv-it | Tailgrab | 5-0 (I) |
| ↖ | 5 | 360 flip | Crossbone | Smith (U) |

Center for a 50-50. Land sideways for a boardslide. Hold toward travel on flat contact for a nose manual.

## Levels

Choose **Skate Parks** to skate any of six parks. Swipe, press left or right, or choose **All parks** for a grid. **Endless Alley** gives the wall and slappy curb their own records and medals. Try School Yard, Shopping Mall, Skate Park, Mexico and New York for five more lines.

In the rear camera playtest, open **Pause → Tutorial** from a park or choose **Tutorial** on Home. The 24 spots start you facing the obstacle. You can take as long as you like before moving. Miss and you return to the same start with a tip. Tap **Again** to replay a landing, **Next** to move on or **Spots** to pick any trick.

- **Manual** starts at the pink pad. Hold on the right, lift in the gold, then hold again before the wheels land. Keep the back wheels rolling to the checkered stripe.
- **Change grind** lines you up square to a low bar. Hold right and roll straight at it. Once the trucks catch, drag up and hold to change to a nosegrind.
- **Switch flip** takes you down four stairs. Spin a 180 and flick again after landing. The same right flick rolls the board right in either stance.

Your cleared spots stay on this device. The next visit starts at the first unfinished spot. **Spots → Rail School** opens the side-view lessons.

In the regular side-view build, **Tutorial** opens Rail School. Roll and brake, land an ollie, then land a flip. On touch, follow the moving dot on the left to steer and the one on the right to jump or flip. You can start anywhere on that half of the screen. After all three moves, Home highlights **Skate Parks**. Stay in the lesson to learn wallrides and grinds.

Replay **Rail School** any time for a fresh checklist. The Missions screen still lets you jump to lessons earned on previous visits.

Tap the hint in the upper right or choose **Missions** from Pause. Pin any hint or follow the suggestions. Every mission in the current lesson counts from the first push. Checkmarks appear below the hint, one for each completed mission.

1. **Street** — Roll and brake, land an Ollie, land a flip and steer up into the wall at speed. Roll onto the yellow curb and change grinds. Jump straight up to keep grinding, or hold up or down as you pop to land on the flat.
2. **Spines** — Hold toward the next pipe through takeoff to transfer. Land a grab, spin at least 180°, try three distinct grabs and link a flip to a grab in one jump.
3. **Rails** — Follow the dashed lane and release Ollie at the gold stripes. Land on top or tap to pull onto the rail. Practice a 50-50, a boardslide and a flip out. For Rail to Rail, keep holding through the end for a manual, release at the next stripe, hold to catch and jump off to bank the line. Aim for 2,000 in one combo and 5,000 in one session.

Finish a lesson to open the next one. Pick a previous lesson from Missions at any time.

All six parks each have three medals. Pause to check their objectives. Medals, best scores and combos stay on this device.

Choose **Level Select** in Pause to switch parks. Back returns to your paused run.

On a quarter pipe, coast through the lip and swipe down during the rise to
grab Indy in regular stance riding right. Swipe up when riding left.
For a fly-out, steer outward through the lip before the grab.

Playable parks live at the top of `levels/`. Quick Lines uses `levels/bridge/` and Daily Spot uses `levels/daily/`. Rear practice maps live in `levels/tutorial/spots/`. Rail School uses `first_line.ssk` and the Spines and Rails maps in `levels/tutorial/`. Layers and Offset Demo remain available as `layered_demo`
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
./tools/check.sh gameplay --scenario trick-match  # full minute, replay, retry and Free Skate
./tools/check.sh gameplay --scenario tutorial  # menu, missions and park access with all three input devices
./tools/check.sh replay       # compare 30/60/120 FPS and replay every recording
./tools/check.sh gameplay --level res://levels/school_yard.ssk --scenario spawn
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
