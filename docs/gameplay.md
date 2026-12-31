# slashFM skateboarding — gameplay & systems

Intent brief for humans and agents. Motion law lives in [`movement_contract.md`](movement_contract.md) — if this file disagrees, the contract wins. ASCII IDL: [`level_format.md`](level_format.md).

## Product shape

Godot 4.7 **3D** skateboarding game with an analytical simulation in **logical** space:

- **X** — left/right across the plaza
- **Z** — near/far depth (stick “up” = farther)
- **Height** — feet elevation above flat (pipe arc, deck, air)

`WorldSpace` maps `(x, z, height)` to Godot meters as `(-x, height, z) / 100`.
`CameraRig3D` follows the interpolated skater with a perspective `Camera3D`;
distance, pitch, yaw and field of view control the view. World dimensions remain
`columns × cell_x` / `rows × cell_z` (both cell sizes default to **47**).
The 3D park contains floors, decks, elliptical pipe ribbons, ramps, rails and walls.
Legacy projection helpers support debug/calibration queries.

## Mobile rendering

The first park draws three extra frames behind the loading cover on native
phones and tablets. The skater and run clock stay still. Later park changes
and retries skip the extra draws.

The 3D pixel budget is 3 megapixels on iOS and 1.6 megapixels on Android.
Both use 2× MSAA. Android devices with ≤3 GiB of RAM or ≤4 CPU cores use
a smaller budget of 1088 × 612 pixels, no MSAA and a 1024-pixel shadow
atlas. The canvas and touch coordinates keep their full resolution.
The iOS simulator keeps its separate software rendering settings.

## Rear camera playtest

Run `godot --path . -- --rear-preview` in a debug build or use the
`--rear-preview` flag for the [Mac](../README.md#mac-trackpad) or
[iOS](ios.md#testflight) export. The first run opens
Turntable in Free Skate. **Pause → Use Side View** or **Use Rear View**
switches in place without restarting or resetting the score. A preview
export remembers this choice. Selecting Side View restores the usual
Home screen at launch. The switch is available in Skate Parks, including
Trick Match. Tutorial uses the rear camera for its practice spots without
changing this preference. Rail School, Quick Lines and Daily Spot keep
the side view.

The raised camera stays centered behind the skater for rail approaches
and follows more of the jump to keep the board in view. On steep walls
it eases back into the coping orbit. In these parks the keyboard guide
sits in the lower left, clear of the wheels.

Push up once and release to keep rolling in rear view. Left and right
carve. Nudge to adjust, steer diagonally for a wide turn or hold
sideways to tighten the arc. The board keeps its heading when you
let go. Pull back to brake and hold fully down to reverse once.

Hold Ollie to accelerate along the current heading. Lift on the opening
gold curb and press again before landing to carry speed through a grind
or manual. Follow the outside bank for a lap, cut across the raised record
or steer through a manual into a diagonal curb. To wallride, lean toward
the mint stripe on the outer bank. On the opening line, hold Ollie past
the third grind, then steer right as the speakers come up. Center, flick
off the wall and hold again before landing.

Orange arrows mark the curved quarter pipes between the walls. Aim at
the arrows for height, or approach at an angle to carve along the lip.
Hold Ollie all the way up, flick as the board clears the gold stripe
and press again before touchdown for a revert into manual. A new drag
in the air still grabs the board. Pause and choose Level Select
to replay Turntable in Free Skate or start a 60-second Trick Match.

An ollie carries the launch direction and speed. Hold left or right
through takeoff or steer in the air to spin. Lift to stop spinning.
For swipes and the right stick the nose always points up. In regular stance, flick left for a Kickflip, right for a
Heelflip, up for a Frontside shove-it or down for a Pop shuv-it.
The chosen goofy stance mirrors
the trick names. Riding switch keeps your flick directions, including
diagonals, after a 180 or a pivot. Hold up on the right through landing
for a nose manual.
Keyboard numbers keep their named moves.

## Skating playtest

Add the custom feature `skate_preview` to a Godot export preset to start
in Endless Alley Free Skate with High Pop selected and separate saves. Leave it off for regular builds.
Press V to restart the same park with the next setting, Shift+V to go back,
or choose a setting in Pause. Each run starts at the same spawn.

| Setting | Top speed | Full charge | What to compare |
| --- | ---: | ---: | --- |
| Street | 4.2 m/s | 320 ms | Low ollies and quick catches |
| Heavy | 3.2 m/s | 450 ms | Slower push, longer windup and firmest contact |
| High Pop | 4.08 m/s | 400 ms | Quicker push than Heavy, moderate lift, slower flips and a slightly closer camera |
| Original | 6.8 m/s | 250 ms | Regular scene defaults |

The [presets](../scripts/skate_feel.gd) tune the fixed-step simulation. They
keep steering strong on slopes so you can still reach the coping. Lower speed
shortens the distance to landing, so take off closer to rails and gaps.
For a repeatable comparison, roll right for a second, coast, hold Space for
half a second, then release. Repeat with a tap of 1 during the hold to kickflip.

## Quick Lines

Quick Lines opens Bridge Run. Next cycles through Neon Split and Pier Relay. The left thumb, WASD, arrows and left stick share the same `SteeringInput` as park skating. Drag to steer and brake on the ground or rotate in the air. On touch, each thumb retains its half even when it crosses the middle. Hold on the right to charge, lift in the gold band to jump and swipe on release to flip.

A hold without steering starts a straight approach. The first deliberate movement starts the run on its own and disables the straight approach for the rest of that attempt. Centering or lifting then allows coasting. Rail catches stay assisted. The cue points back toward the curb when the player leaves the lane. Each attempt lasts up to eight seconds. A pink notch shows the previous takeoff. Hold again after the result to start on the next physics tick without reloading the scene. See [controls and courses](../README.md#quick-lines).

`QuickLineView` places the score at the safe top edge and the jump meter, in-air cue or result at the safe bottom edge. Buttons and their larger touch areas follow the same corners, including on iPad and wide phones. Keep the middle clear so the board, rail and landing stay visible.

`BridgeTrial` feeds `PlayerSim` and measures contacts in order. The first raised rail has to be in the banked line for a score. Quick Lines values every flip at 300 points, including the two available from a controller. The first pair of different flips landed on new obstacles or on the exit adds one multiplier step for Mix. A hop onto the same obstacle keeps its trick and rotation points outside the multiplier. The hop and repeated grind cannot earn Mix or increase the multiplier. Travel along the obstacle still counts. Ordinary parks and Daily Spot continue to use `TrickRun` directly. An early return to the curb gives another chance to clear the gap. Grind IDs distinguish a Boardslide on a curb from one on a raised rail.

**Score** saves the best line per course and separate street and two-rail bests for Neon Split. **Line** hides the points and saves the union of three marks per course. After earning Pit Crew, Score shows a mint band 50–260 cm from the Bridge Run start for an optional flip onto the curb. The opening is always playable. A full charge in the final 2.5 m reaches the next rail. On Neon Split a flip 3–4.3 m before the end of rail one takes the street exit. On Pier Relay the spin mark requires all three rails in order. These routes allow repeated approaches on the curb, then one contact per raised rail.

**2P Duel** alternates six attempts on the same device. `QuickDuel` keeps the higher score for each skater, allows a draw and swaps the starting player on a rematch. It never writes solo progress. Losing focus or the active controller discards the unfinished attempt without consuming a turn. The result survives an interruption after landing. Each lift keeps its chosen flip even when the next hold starts in the same physics interval. A solo player can keep a steering thumb or key down while starting another line. Duel clears these holds between players. When a controller takes a turn, its current stick position applies immediately. Only that controller steers the skater and spins between jumps.

## Daily Spot

`DailySpots` selects one of 16 authored courses in `levels/daily/` by UTC day, each with its own route hint, palette and three combo targets. `DailyHub` shows the real park through a one-frame preview, today's reset countdown and up to 89 earlier dates for practice. Returning from a run or replay restores the selected date. The spot stays fixed during a run across midnight. A late bank can improve the old local best, but the closed date cannot extend a streak or receive posts.

`PlayerSim.daily_elapsed` is inactive at −1, waits at zero for the first skating input, then advances on each of 1,200 physics ticks including falls. A clean bank on the last tick counts. Pause stops the clock. R, the top gamepad button and Retry reset the trial in the same park on the next physics tick. The HUD compares a live line with the previous best, medal or chosen rival. After a run, Chase offers the next higher posted score from the visit when one is available. The game uses the regular movement settings even in a skating playtest. `DailyRun` records input through the best bank. Playing it back runs those inputs through the simulation, checks the last bank and cannot update records.

`DailyProgress` stores each day's best score and replay locally. A positive bank on a new day continues the streak if the previous day was played. The longest streak keeps the deck, shirt and headwear options earned at 1, 3 and 7 days available in My Skater.

The hub opens offline. **View rankings** fetches the selected day. Browsing other dates or returning directly from a run keeps this choice until Close or leaving the hub. Closing cancels outstanding reads. A confirmed write can complete in the background. **Post best** requires a second action to share a score and replay inputs. A local random key generates a different credential per day for future reads, posts and removals.

The [rankings service](../tools/daily-ranks/README.md) retains up to 90 UTC dates, with the leading replay only. It checks format and bounds. Scores are client-reported and playback checks the bank. **Remove score** deletes that result and any leading replay it owns. The next leader can opt to supply the missing replay for the current date. No local record or gear depends on the network. Settings includes offline privacy information, a link to the full policy and bundled credits.

## Optional play stats

The [event guide](../tools/gameanalytics/README.md) describes the iOS and
Web consent flow and the difference between starts, resets and retries.
The first menu checks for the one-time question before opening Home or
loading Turntable. Players can later change the choice in Settings → Play stats.
`PlayStats` owns consent, sessions and network delivery. `PlayEvents` reads
completed outcomes only. Neither changes gameplay or consumes the game's RNG.
The build label comes from the release archive commit. Test runners, headless
checks, debug builds and skate previews make no live analytics calls.

## Trick Match

Skate Parks and Level Select focus the 60-second Trick Match button for the six regular parks. Free Skate, Tutorial and debug levels run untimed. The first playable physics tick spends the first of 3,600 ticks, even with no input. Falls consume time, pausing freezes it and the last tick can still bank a line.

`TrickMatch` builds its pools from the compiled park, including curb and rail types, walls, open copings and shared spines. Two different moves from the Ollie, eight flips and eight grabs open each run alongside a park obstacle. Match any of the three visible calls. The completed slot refills from seeded choices with a different first move. At least one call remains a plain Ollie or flip. Hints update with the device and stance. Steering never rerolls a call.

`PlayerSim` observes landed elements and changes of grind. A **+** group requires the moves together. **→** joins steps within one combo. In **360 flip + Any grab + 180°**, every grab counts, including Method. A contact can finish one call. A link in progress takes priority, followed by more matching moves, a finished call and a specific move over a generic one.

A live manual, grind or wallride can hold several pending matches. Ground contact banks completed calls and clears partial progress. A fall or time expiry restores the prior choices and discards unbanked matches. The saved park best stays outside simulation identity. The new call state replaces the old queue in diagnostic recordings. Re-record old Trick Match test traces before comparing checkpoints. Existing player bests and Daily Spot DS01 replays retain their formats.

## Tutorial and Rail School

### Rear tutorial

In the rear preview choose Tutorial on Home or from Pause in a park.
There are 24 spots on 13 small maps. Spots opens a paused picker with
every move available. Press R or controller Y to retry. Press Enter or
controller A after a landing to continue. Tab or the controller View
button opens Spots. The final landing leads to Free Skate at the previously
selected park. The picker also leads back to Rail School and Free Skate.

On a phone or tablet, the first visit opens the two-thumb guide. Hold one
thumb on each half, then lift both. Skip goes straight to the spot. Both
choices save `thumbs_v1` locally, independent of spot checkmarks. Spots →
Thumb Guide replays the exercise with the current attempt paused. The mint
left half controls movement and the gold right half controls tricks. The
labels disappear once the board rolls.

Each attempt starts at rest on a compiled spawn facing the obstacle.
Gold marks the stopping box or the recommended release window. Mint
marks the turn, ride-on approach or finish. Hold the loaded wheels
across the checkered line for the manual lessons. The regular controls
and contact solvers apply throughout, including on the crosswise
funbox, curved wall and quarter. Each success needs its own evidence,
such as a changed grind after contact or two distinct rails in one combo.

SkateLesson observes the completed PlayerSim tick. A miss freezes that
attempt for 36 physics ticks, then the player starts a fresh sim using the
same compiled park. Old fingers and camera history are cleared. Remedial
text remains until the next push. A success holds the landing until the
player chooses another attempt or spot. No idle timeout or unlock gate
applies. ParkProgress stores cleared spots in `spots_v1`, separate from
Rail School missions and score records. Stable spot IDs are append-only.
The four Basics spots clear Start Here. With play stats enabled a visit
keeps one run across spot changes. Only the existing introduction labels
are emitted for newly learned moves.

### Side-view lessons

Skate Parks opens all six parks immediately. Pause → Level Select uses the same picker and keeps the current run frozen until you start another park. Endless Alley shares the Street layout with independent medals and records. In the regular side-view release Tutorial opens Rail School on Street with a fresh checklist on every entry. Roll and brake, Ollie and First Flip form the three introductory steps. They use the same observed landings and braking as Street, in any order. On touch the moving cue appears in the relevant half of the screen until that thumb is down. The card follows the current steering, charge or swipe. Completing the three steps removes the Start Here badge and puts focus on Skate Parks on the next visit to Home. The tutorial can still be replayed.

Rail School continues after the introduction. It has three endless lessons. Each has its own set of missions that can be completed in any order. The Missions sheet lets players switch between earned lessons. GameSession.training tracks this visit and GameSession.progress stores lifetime accomplishments. A single gesture cue can be pinned by tapping the hint or choosing Missions from Pause. A queue shows each completed objective below it.

- Street teaches rolling and braking, an Ollie, a swipe flip, a wallride, a slappy and changing trucks on the curb.
- Spines opens after Street. Transfer across a spine, land a grab, spin at least 180°, land three distinct grabs and combine a flip and a grab in one jump.
- Rails opens after Spines. Approach either way between the dashes and release Ollie at the gold chevrons. Land on top or tap to pull onto the rail. Practice 50-50s, boardslides and flip exits. Rail to Rail requires banking one line with two distinct rails linked by a manual or nose manual. High Combo and High Score require a banked 2,000-point line and a 5,000-point session.

`SchoolMissions` observes physics events before horizontal wrapping. `ParkProgress` saves only the current lesson's achievements to `missions_v1` and shares best scores across lessons. Saved grab collections, other park medals and matching missions survive the change. Bits 2, 1024 and 2048 from retired missions stay reserved.

## Simulation law

All gameplay simulation runs on the **fixed physics timestep** (`_physics_process` / physics `delta`) only — never on render frames. Debug/UI may read state in `_process` but must not step the world.

**Authority:** [`scripts/sim/`](../scripts/sim/) (`PlayerSim` + compiled `ParkModel`). Godot collision is presentation / optional blocker reporting only — it must never slide, depenetrate, select a surface, retarget an action, or rewrite gameplay velocity.

See also [AGENTS.md](../AGENTS.md) and [movement_contract.md](movement_contract.md).

## Park model (compiled)

`.ssk` → `IdlCompiler` → immutable `ParkModel`: support footprints (including holes), pipes, ramps, rails, explicit walls, coping spans, and topology edges. Adjacent equivalent spans are merged so unrelated story breakpoints never create physical coping seams.

| Coping class | Behavior |
|--------------|----------|
| `OPEN` | Air-out on rise; stick fly-out / deck-out in window |
| `SUPPORT_SEAM` | Auto-roll onto abutting **floor** at matching height |
| `WALL_EXTENSION` | Pipe seam to an explicit vertical wall; wall top then mounts or opens to air |
| `SHARED_SPINE` | Same-height opposite-facing pair; action target; air/fly like `OPEN` |

`RampLevel` shares the compiled model with `PlayerSim` and the `MeshPart` builders consumed by visual and collision nodes. Numerical geometry checks cover surface positions, normals and support footprints. Model hashes include dimensions, spawn, footprint, geometric samples and topology.

Classification is per Z span. Cross-story upper copings are action-only targets, not automatic seams. Same-height outward `#` is an air/fly corridor (`OPEN`), not an auto-mount.

Glyphs: `=` / `#` / `x` solid; `.` hole (fall to lower support or invisible void floor); space = solid invisible wall. World AABB has invisible border walls. Lava (`x`): airborne OK; **any grounded contact** kills (`alive = false`) and the death overlay plays then respawns ~1.5s back on the floor/deck history. You cannot fall out of the park.

## Grounded motion

Stick → wish. Per axis:

- **X / along:** Neutral → **coast** (`friction` / `ramp_friction`; default 0). Opposite → **brake**. Aligned → **accel** toward max (default accel 2200, max X 680). `max_speed_x` is an absolute `|vx|` / along ceiling (air + pipe gravity included).
- **Z (depth)** follows the stick on the ground, up to 170 units/s by default. Ollies carry the takeoff velocity until the player centers the stick or makes contact.

**Facing** `l`/`r`: follows the direction you roll from touchdown through coasting and reversals. Dropping back into a halfpipe faces you into the bowl. At rest you keep the completed turn or current facing. Spawn uses `spawn_facing`.

Holding **Ollie** (Space) alone accelerates in the facing direction at 260 units/s². It takes about 2.6 seconds to reach top speed from rest on flat ground. Braking skips the push. Speed lines trail the rider at the cap.

The jump charges **while grounded, grinding or wallriding**. Release pops up to charge% × `ollie_height_flat` (floor/deck) or `ollie_height_pipe` (pipe/ramp/wall) level units (tunable charge time / heights). One jump charge — spent on release, restored on ground, rail or wallride contact. Below the lip / air-out band on pipes, free-air takeoff carries full along → world X. Pipe upper band (`ollie lip` slider, default top 50%) X-locks into hang air. **Ramps never hang / X-lock / fly-out** — peak leave and lip-band ollie are free air (adjacent pipes do not steal the ride). Pipe air keeps pre-takeoff lean until fly-out; ramp free-air leave from the upper `ollie lip` band (and peak leave) sets `free_air_upright` and presentation lerps lean upright (`free_air_upright_duration`), mid-ramp keeps lean.

**Pipe:** UV along-arc (+along = toward coping), always `u∈[0,1]`; gravity projects onto the tangent. A compiled seam enters a separate `WallSurface`, whose own `u∈[0,1]` runs bottom→top. Rise scales with glyph run × `step_height` (see `level_format.md`).

## Air

| Mode | Enter | X | Height |
|------|-------|---|--------|
| **Air-out** | Leave a compiled open pipe/wall edge with along | Locked to that edge anchor | Ballistic |
| **Free** (fly-out / deck-out) | Outward X-dominant stick in `FLY_OUT_ABOVE`, or ride-off | Unlocked; ballistic (keyboard left/right still steers) | Gravity only |
| **Maneuver** | Fly-out unlock, or transfer X-lerp | Plan owns X (transfer) / unlock seed (fly-out) | Gravity (transfer) / plan seed (fly-out) |

**Fly-out / deck-out:** same unlock — clear X-lock, keep rising height, seed outward free-air X from climb/air speed, and **reset surface lean upright**. Stick must be outward to accept; after unlock X is ballistic. Cross-story walls gate the height window on the connected upper lip; outward stick stays with the source-pipe climb direction.

**Air spin** uses A/D, the left/right arrows, left stick or left thumb while airborne, including during transfers. Center it or lift to stop spinning. During an ollie or flip, up and down also spin counterclockwise and clockwise respectively. A hold through takeoff starts spinning once airborne. The dominant axis controls spin, with horizontal winning ties. Centering stops spin and depth travel. Moving again can restart spin but cannot steer in depth until landing. This applies to the left stick, movement keys and left thumb. Natural air-outs retain vertical depth control. Steering resumes on ordinary landings. When no transfer is available, hold outward across the lip to fly out and continue spinning. Start the direction after leaving the lip to spin over the coping. Keyboard and shoulder buttons still spin with **Q** / **L1** (CCW) and **E** / **R1** (CW). Spin leaves `velocity.x` unchanged. Release freezes airborne yaw. On valid contact, every angle lands and the nearest half-turn scores. The rider and board pivot together to that angle, keeping a switch stance after an odd half-turn on flat ground. Gameplay facing follows the roll. The pivot carries rotation toward the target and eases to a stop. A 90° correction takes 0.32 seconds by default, with smaller corrections finishing sooner. A quick ollie carries any unfinished turn visually without adding to the new spin score.

**Manual, nose manual and revert.** Hold Ollie on landing to carry the combo on the trailing wheels. Hold the right stick or right-side drag toward travel through contact to balance on the front wheels instead. Both diagonals toward travel count, including in switch. Keyboard players can hold J while rolling left or L while rolling right in the air. On a flat landing the rider lifts the free wheels during descent after any flip catch. The skater shifts weight over the loaded truck and counterbalances with both arms. The two rolling wheels leave a short mint trail in a manual and a gold trail in a nose manual. A pipe, ramp or wall adds a ground half-turn before the manual. The board coasts without braking or the Ollie push. Depth steering stays active. The rider and deck lean up to 8.5° into grounded turns together, even when riding switch. Drag takes off 55 speed units per second and slopes still apply gravity. Release to pop again. Rolling to a stop or landing without holding banks the line.

On flat ground, sweep a quick half-circle with the left stick, left thumb or movement keys. Either direction works. Center between turns. In a manual this pivots 180° on the loaded truck, switching between manual and nose manual while keeping the combo live. Each completed pivot adds one multiplier. Rolling on four wheels, the same motion does a flat revert worth 100 points. Holding Ollie keeps charging throughout a flat revert. Release to pop.

**Slappies** — Roll onto a low yellow curb from either end, steer in from the side or land an Ollie on top at rolling speed. The trucks lock automatically from any angle and keep your speed. The low bars on Turntable’s funboxes catch the same way, even with Ollie released. Hit it square on and the board turns toward the longer end. Jump straight up to grind the same curb again. Hold toward or away from the camera as you pop to exit. Center once clear. Use the same grind changes and exits as a high rail.

**Wallrides** — Roll toward a tall side face at speed, or aim your approach before takeoff and carry it into the wall. Try the continuous wall in Endless Alley. The sides of quarterpipes and banks that meet the deck flush are part of the same wallride. Try the side of a spine in Skate Park. The board climbs and returns automatically on a long wall. When the wall drops away under the board, the skater continues into the air. Release a charged Ollie or flick a flip to leave early. Each ride adds 150 points to the line. Center the stick before catching the same wall again.

**Rail grind:** glyph `-` (along-X), represented by `SimState.Mode.GRINDING`.
Land directly on the rail at rolling speed to grind. Tap **Ollie** (Space / Cross) while descending for a wider catch and a quick pull down. A brief tap leaves you grinding. Hold and release to jump off. Hangs, transfers, falls and the remount cooldown prevent catches. The rail retains signed entry `vx` and locks depth and height.
Steering does not disturb the grind. Charge begins on rail contact.
Hold the right stick or a right-thumb drag on approach or during the grind.
On the rail, hold Space and J, K or L for Crook, Nosegrind or Overcrook. U, I and O give Smith, 5-0 and Feeble. Centering the hold returns to a 50-50. Landing within 20° of perpendicular
locks a boardslide for that rail, even while holding a tweak. Other approach
angles without a tweak give a 50-50. Sparks follow the contacting trucks or deck.
Changing the hold changes the pose and combo label while keeping a single rail multiplier.

The [direction table](../README.md#trick-directions) covers all rail poses. Toward travel selects Nosegrind, back selects 5-0 and the diagonals select the angled poses.

Release to jump off or keep holding to ride past the end. Riding off clears the rail
charge so lifting just after the end cannot trigger a midair jump. Both exits
preserve signed speed and briefly prevent remount.
Without the hold the rail
is a solid Reject. Thickness: debug **rail thick** (collision live; remesh on reload).

**Air-out** (and ollie free air) keep pre-takeoff pipe/wall lean. Do not confuse with fly-out.

**Free-air land on pipe/ramp:** along is the projection of world velocity onto the
slope tangent (X + height). Skating onto a ramp with mostly horizontal speed keeps
uphill along; falling back in after an air-out / fly-out includes the descent so you
drop into the bowl instead of seeding fake uphill (which felt like friction). Hang
remount into the bowl still seeds downhill along.

**Air-out land:** descending through the retained edge returns to its exact source pipe/wall with speed preserved. Never auto-land the opposite-facing transfer target. Same-facing X-aligned pipes still win over flats under the lock. If nothing remountable is under the lock (outside the pipe), land the nearest floor/deck/void and clear hang (drop lip lean / X-lock).

**Deck contact in free air:** rising or apex through a `#` volume keeps height. Grounding needs a descending pad crossing and an air-bout peak ≥ `DECK_LAND_MIN_ABOVE` above the pad, so lip/apex skims cannot sticky-mount. Only stick-gated fly-out unlocks onto a rear deck from a wall top. A wall face that shares the deck’s rear X owns the full climb band — the overhanging pad must not mid-climb rescue onto the deck.

**Deck back ride-off:** crosses the one-sided backing wall into ordinary free air. It never mounts the wall or creates an implicit acid drop.

**Deck open-side skate-off** (`####(((=====` and mirrors): grounded leave is free air (`air_launch` = that `#`). The initial deck-seam support/lip ownership event is a Corridor only outside a fall bout, so it does not Mount or crash. Gravity then carries the rider toward the abutting pipe/ramp, which Mounts only when the descending free-air sweep crosses its sampled ride surface from above. An actual outer/back wall, underside, or lateral solid-face hit first Rejects and starts a fall. While falling, every contact with that abutting slope Rejects and clears on the approach/outward side — never Corridor or Mount through the pipe. Acid and Spine are explicit transfer plans and use their own target-seat rules.

**Transfer.** Start holding the left thumb, left stick, A/D or an arrow toward a reachable pipe before takeoff. A horizontal hold at half strength or more takes priority over a deck-out or spin. The same hold keeps the crossing steady. T, P and R2 also require input before takeoff. An airborne release or direction change cancels the pending hold. A new sideways press spins, and a new shortcut press is ignored until landing. Holding transfer auto-fires after `transfer_hold_delay` of continuous eligibility (candidate present) — debug slider **xfer hold**, default 0.08s; delay does not arm before a candidate exists. Normal gravity. Progress is **time-phased** 0→1 from accept (never pre-seeded — that snaps lean/X). Lean is upright at the ballistic apex (`apex_frac`); if already falling, upright at mid-pull. Lateral X follows the same clock; finishes on lip touch. Keeps facing; zeros `vx` on arrival; re-anchors hang on that open edge. Takeoff `|along|` (hang stamp, else grounded `|tv.x|`, else free-air `|vx|`) rides `plan.land_along` → restored `hang_launch_along` on dest hang so remount keeps climb/approach speed (not the 120 floor). Depth (logical Z) stays free. Lean rolls start → upright → dest (never the inverted backflip half).

Hang stores `hang_edge_id` (and launch id for lock/apex); it clears on fly-out, land, or return. Leaving the launch Z span retargets onto a colinear same-side OPEN edge or keeps a synthetic X-lock across the gap — it does not free-air / level out. Fly-out plans never retarget mid-flight. Starting a spin before or at the apex skips the automatic turn for that air-out, even if you release the spin button early. Otherwise, the rider and board turn into the source pipe at the apex over `APEX_FACING_DELAY`. Depth input still adds its own visual turn.

## Motion vectors

`MotionVectors.Kind` for debug arrows / wish display:

| Kind | Signal |
|------|--------|
| **INPUT** | Stick wish × max speeds (planar) |
| **MOMENTUM** | Integrated control (`tangent_velocity` / air `velocity`) |
| **ACTUAL** | Same as momentum for the analytical sim (measured rates) |

Fly-out gates on **INPUT** only.

## Presentation

Physics ticks publish `_pose_prev` / `_pose_curr`; `LogicalPosePresenter3D` and
`CameraRig3D` interpolate on `_process`. `scenes/main.tscn` uses the same skater as the home screen
(`assets/street/street_skater.glb`) with the selected deck. The capsule remains the fallback for an unassigned skinned rider.
`SkaterAnimationController` observes completed physics ticks and blends riding,
charge crouch, successful ollie pop, airborne, landing, manual, nose manual and grind clips. The fall clip serves as a fallback for rigs without the crash joints.
Holding Ollie lowers the rider into a crouch. A hold started in midair begins charging on the landing tick, including when mounting a rail. Release after landing for the next ollie.
See the [eight-direction controls](../README.md#trick-directions). A right-side swipe or right-stick flick on a surface launches a flip. On a rail or in a manual, flick from the held position to exit. A stick used for launch must center before a grab. The nose points along travel. Goofy reflects the lateral axis. In side view a switch landing also reflects it. In rear view the same flick always calls the same trick for your chosen stance, even after a 180 or a pivot. The rider changes footwork to keep a right flick rolling right and a left flick rolling left. Midair inputs use takeoff facing.

On keyboard hold **Space**, tap a number, then release **Space**. F or Square launches a kickflip from support. Swipes get at least 20% jump charge, including gestures between physics ticks. The flick and catch take up to 0.40 seconds.

**Grabs.** In flight, swipe again, flick the right stick or press a number. F and Square select Indy. J, K and L select Benihana, Nosegrab and Shifty mute. A quick input gives 12 physics ticks of grab, or until landing. An early input waits for the flip catch. Maintain the input for a longer grab. Each jump earns one grab worth 100 points plus 3 per grab tick.
Release the grab to land normally. Keep holding to manual on flat ground or
revert into a manual on a transition. Rail catches take priority over held grabs.
A plain pipe launch earns no points.

Land after the catch to bank the flip. Kickflips and heelflips earn 100, frontside shove-its and pop shuv-its 150, hardflips and inward heels 200, 360 flips and laser flips 250. Older recordings retain the 300-point Impossible. A plain ollie earns 50. Spin adds 100 per half-turn once per landing.
Rails keep a combo alive and earn 100 points per metre of actual grind travel.
Completing a spine adds 250 and an acid adds 200. Each flip, grab, spin, grind,
transfer, revert and manual counts once toward the multiplier. Plain ollies add no multiplier.
Kickflip + 12-tick Indy + 180° banks 336 × 3 on clean ground contact. A fall or
lava clears pending points. An interrupted flip earns nothing.
Recording format v2 includes the swipe queue, combo and park challenge state.
Saved local personal records are independent of replay state.

Board yaw is presentation-owned and independent of facing; hang apex co-rotates
the board, and depth-turn yaw is temporary on both. Hang keeps coping lean.
Depth input adds a centered local-Y body turn mirrored by facing. During a fall,
the torso rides **RiderFall** and the board tumbles separately. The head, arms
and legs start in the impact pose. Shoulder, hip and neck joints limit swing
and twist. Elbows and knees hinge as the limbs contact the park. Recovery
releases the joints and restores the riding pose. The camera tracks RiderFall X
while holding world Y/Z from fall start, then resumes full follow after recovery.

Skating sound follows completed physics ticks. Wheels roll on ground, trucks scrape on a rail, and speed changes their pitch and volume. A successful ollie, a clean landing, and the start of a fall each sound once. A revert adds a soft wheel scuff over the landing and two faint wheel trails through the pivot. The scene tree pauses these gameplay sounds with the pause menu.

“Concrete Sunset” plays continuously through Home, skating, Tutorial and Pause. GameSession owns the 56-bar loop. Settings on Home and Pause adjust Game and Music independently. At 100% each keeps the original mix. Mute silences both without changing either slider. The game saves both levels and mute in `user://audio.cfg`. Web browsers may require a tap or keypress before playing sound.

### My Skater

Open **My Skater** or tap the rider on the right of the home screen. Both views support drag to spin and pinch or mouse wheel to zoom. Select curls, a crop, shag, braids, a ponytail or a bald head. Add a beanie, forward or backward cap, bucket hat or no hat. Hair and hat colors stay saved when their swatches are inactive. Shades are independent. The other swatches set skin, hoodie, pants and shoes.

Regular leads with the left foot. Goofy leads with the right. The presenter swaps paired bones and reflects the authored pose and board rotation across the deck, preserving wheel contact, movement and spin direction. The two
arrows rotate the preview and **Zoom** shows the face. **Shuffle** rolls
a new look and **Reset** restores the original outfit in the preview.
**Cancel** or Escape discards edits. **Save look** updates the title rider and
the skater in every park. The one local outfit lives in `user://skater.cfg`,
independent of records and replay data.

The Boards tab shows the underside of the same curved mesh used in the park. `BoardGraphics` keeps Classic and Mint Flash at their original IDs. Two texture sheets supply eight more prints with matching stripes on the grip. `BoardRack` can display any design. Only owned boards can be saved or chosen by Shuffle. See the [board requirements](../README.md#my-skater). Availability comes from existing records, including records made before the boards were added.

`ProfileFile` accepts the old configuration format, verifies new files before replacing them and retains a readable backup. Settings and progress display a warning for failed saves. Changing an outfit never clears progress.

## Debug overlays

Gated by autoload `DebugTools` (`OS.is_debug_build()` or export feature `debug_tools`). Force off: `godot --path . -- --no-debug-tools`.

| Piece | Role |
|-------|------|
| Head arrows | INPUT / MOMENTUM / ACTUAL |
| Overlay | Zone / surface / next coping candidate |
| TUNING sliders | Gravity, fly-out window, apex turn duration, depth-turn angle, spin rate, spin settle, rail thick, spine/acid cast cells, ollie accel / charge ms / height / lip %, ollie charge bar, speeds, accel, brake, friction, cell size, camera |
| Cell / facing cast / edge lattice | Presentation-only highlight |

Tunable sim values sync into `SimTolerances` / `PlayerSim` each physics tick. Cast-cell highlight distance is debug draw only (not a separate gameplay path).

## Key scripts

**PlayerSim** is the sole gameplay authority. `player.gd` is a thin shell.

| Script | Role |
|--------|------|
| [`sim/player_sim.gd`](../scripts/sim/player_sim.gd) | Orchestrator |
| [`sim/idl_compiler.gd`](../scripts/sim/idl_compiler.gd) | `.ssk` → `ParkModel` |
| [`sim/surface_query.gd`](../scripts/sim/surface_query.gd) | Separate support projection, edge lookup, and deterministic swept solid contact |
| [`sim/ground_solver.gd`](../scripts/sim/ground_solver.gd) | Grounded + wall climb + seams |
| [`sim/air_solver.gd`](../scripts/sim/air_solver.gd) | Free air + maneuvers |
| [`sim/grind_solver.gd`](../scripts/sim/grind_solver.gd) | Rail mount, coast, ollie/end leave |
| [`sim/crash_classifier.gd`](../scripts/sim/crash_classifier.gd) | Sudden-stop fall / wipeout policy |
| [`sim/maneuver_planner.gd`](../scripts/sim/maneuver_planner.gd) | Fly-out + transfer X-lerp plans |
| [`sim/sim_tolerances.gd`](../scripts/sim/sim_tolerances.gd) | Epsilons, gravity, cast ranges |
| [`sim/sim_state.gd`](../scripts/sim/sim_state.gd) | Authoritative motion/action state |
| [`sim/sim_snapshot.gd`](../scripts/sim/sim_snapshot.gd) | Versioned canonical serialization and hashes |
| [`sim/sim_trace.gd`](../scripts/sim/sim_trace.gd) | Bounded diagnostic history, explicit recording and replay |
| [`sim/bridge_trial.gd`](../scripts/sim/bridge_trial.gd) and [`bridge_hud.gd`](../scripts/bridge_hud.gd) | Quick Lines contacts, marks, input and handoffs |
| [`sim/trick_match.gd`](../scripts/sim/trick_match.gd) | Three active calls and provisional matches |
| [`sim/daily_run.gd`](../scripts/sim/daily_run.gd) and [`daily_hub.gd`](../scripts/daily_hub.gd) | Daily clock, replay inputs, dates and rankings |
| [`skater_creator.gd`](../scripts/skater_creator.gd) and [`rendering_3d/board_graphics.gd`](../scripts/rendering_3d/board_graphics.gd) | Outfit editor and stable deck IDs |
| [`player.gd`](../scripts/player.gd) | Input → tick → pose sync |
| [sim/skate_lesson.gd](../scripts/sim/skate_lesson.gd) | Practice windows, attempt results and retry ticks |
| [lesson_coach.gd](../scripts/lesson_coach.gd) and [lesson_hud.gd](../scripts/rendering_3d/lesson_hud.gd) | Device-specific instructions, gesture demonstrations and retry actions |
| [lesson_markings.gd](../scripts/rendering_3d/lesson_markings.gd) | Course markings drawn from the practice windows |
| [lesson_picker.gd](../scripts/lesson_picker.gd) | Paused practice selection |
| [`ramp_level.gd`](../scripts/ramp_level.gd) | Load `.ssk`, compile shared model, debug sample |
| [`mesh/level_geometry.gd`](../scripts/mesh/level_geometry.gd) | Compiled model → shared `MeshPart` geometry |
| [`mesh/compiled_park_mesh_builder.gd`](../scripts/mesh/compiled_park_mesh_builder.gd) | Tessellates authoritative support footprints, slopes, walls and rails |
| [`world_space.gd`](../scripts/world_space.gd) | Logical units ↔ Godot meters |
| [`physics/level_collision_3d.gd`](../scripts/physics/level_collision_3d.gd) | Visual/blocker trimeshes (not gameplay authority) |
| [`rendering_3d/*`](../scripts/rendering_3d/) | Park mesh + pose presenter + camera |
| [`rendering_3d/logical_pose_presenter_3d.gd`](../scripts/rendering_3d/logical_pose_presenter_3d.gd) | Skinned rider, board and fall bodies; capsule fallback |
| [`rendering_3d/skater_animation_controller.gd`](../scripts/rendering_3d/skater_animation_controller.gd) | Gameplay-driven clip transitions and fixed-tick animation playback |
| [`rendering_3d/fall_box_constraint.gd`](../scripts/rendering_3d/fall_box_constraint.gd) | RiderFall / BoardFall plane clamp (visual only) |
| [`platform_caps.gd`](../scripts/platform_caps.gd) | OS feature gates (`should_show_touch_controls`) |
| [`touch_controls.gd`](../scripts/touch_controls.gd) | Mobile steering, shared screen and Mac trackpad trick gestures |
| [`tools/macos/`](../tools/macos/) | Optional AppKit trackpad responder and Godot extension |
| [`touch_pad.gd`](../scripts/touch_pad.gd) | Draw feedback at active touch origins |
| [`tests/runtime/gameplay_driver.gd`](../tests/runtime/gameplay_driver.gd) | Real scene/input scenarios, checkpoints, screenshots and recordings |
| [`tests/runtime/physics_observer.gd`](../tests/runtime/physics_observer.gd) | Observe scenario state after the player's physics tick |
| [`tools/check.sh`](../tools/check.sh) | Supervised setup, tests, gameplay, render and local Web checks |

## Mobile touch controls

The **Controls** guide in either menu follows the active input device. These gestures apply in the parks, Tutorial and Daily Spot. Quick Lines shares steering and air rotation. See its jump timing and rail assists above.

| Move | Gesture |
|------|---------|
| Steer | Drag horizontally anywhere on the left. Lift or return to the starting point to coast. |
| Change depth | Drag up for farther or down for nearer on the left. |
| Ollie | Hold anywhere on the right to charge. Lift to jump. |
| Flip | Swipe at takeoff. See the [direction table](../README.md#trick-directions). |
| Grab | Swipe in the air. Hold to extend the grab. |
| Spin | Drag horizontally on the left in the air. During an ollie you can also drag vertically. Lift or center to stop spin and depth travel. |
| Grind | Land on top or tap the right side on descent for help. Drag and hold to choose a grind. Hold and release to jump off. |
| Manual | Hold on the right through landing to coast. Drag up or down on the left to change lanes. A transition adds a revert. |
| Transfer | Hold toward the next pipe before takeoff. Lift once the transfer begins. |

Each thumb uses its first contact as its origin. The marker stays inside the safe area and disappears on lift. Crossing the midpoint never hands a gesture to the other side. The pause button retains its normal tap. InputMap holds have separate device ownership. The player reads each swipe once on the next physics tick. Only the simulation decides whether a trick, grind or transfer succeeds.

`PlatformCaps.should_show_touch_controls()` enables the overlay on native mobile and HTML5 phones and tablets. A real screen touch also enables it on desktop web. Joypad input hides it and another screen touch restores it. Losing focus or disconnecting the active controller pauses ordinary runs. Resume discards stale gestures. Touch holds clear on pause, hiding and scene exit without releasing another device’s buttons.

### Native Mac trackpad

The [Mac build](../README.md#mac-trackpad) registers a responder on the
game's content view for the lifetime of the gameplay scene. AppKit routes
each new contact to the view under the pointer. After a successful attachment,
the game uses Godot's captured mouse mode to keep the pointer hidden and
centered while skating. Pausing, leaving the game window, viewing results
or returning to the menu releases it. The first
non-resting finger owns the gesture until lift or cancellation. A stationary
finger can keep charging. Coordinates use the device's physical point size
with Y flipped for screen directions. The 34-point swipe threshold is about
12 mm on a trackpad.

The whole surface acts like the trick side of the phone. WASD stays live
throughout a hold, with no mobile overlay or mouse hit testing. The scene
routes contacts to `TouchControls` or `BridgeHud` for Quick Lines. The
physics tick consumes the lift and direction together. Pause and focus loss
cancel the hold. Keyboard and controller controls also work without the library.

`python3 tools/macos.py` checks the responder with synthetic AppKit contact
snapshots and loads the extension in Godot. `./tools/check.sh gameplay
--scenario trackpad` exercises the scene callback with WASD, checks flips,
spins and landings in both the side view and Turntable's rear view, and
verifies a plain ollie and pause cancellation. A separate process replays
the recordings. Older debug recordings of parks with angled or crosswise
rails may need recapturing after the rail identity fix.

For a physical check in the side view, charge without clicking while holding
D, swipe up and lift, then release D in the air.

### Fall bout

`PlayerSim.begin_fall()` starts a soft wipeout: clears hang/maneuver/ollie charge, ignores stick/transfer/ollie, keeps analytical collision + gravity, lerps planar X/depth to 0 over `fall_stop_duration`, leans onto the approach / facing side over `fall_anim_duration`, and after `fall_duration` soft-restores to the last floor/deck checkpoint (same ~1.5s history as lava, no death overlay) — even if still airborne against a Reject crash wall. Triggers live in [`sim/crash_classifier.gd`](../scripts/sim/crash_classifier.gd): level walls, deck walls/volumes, ramp/pipe outer-back, an actual deck-launch outer/back, underside, or lateral solid-face hit before a real descending ride-surface crossing, free-air **into-face** on a foreign pipe’s upper `ollie_lip_frac` band (Reject + fall, never Mount), hang clip/land onto floor/deck. Non-falling deck-seam support/lip ownership Corridor, same-slope remount, the valid descending deck-launch ride-surface crossing, hang on the coping lip-column of an abutting `#`, and free-air into the launch slope’s own outward `#` (lip/peak leave) stay playable. `SimState` stamps support/impact planes on Reject; presentation moves the character onto **RiderFall** and replaces the ride board with **BoardFall**. These visual-only `FallBoxConstraint` bodies tumble under gravity and clamp to those planes; they never write sim state. Camera and debug HUD track **RiderFall** X only. Dev invoke: **Y** / InputMap `fall`. Debug TUNING exposes the three durations and a head countdown bar (`show_fall_cooldown`).

Analytical suites: [`tests/sim/`](../tests/sim/).

## Behavioral invariants

1. Sim only on physics ticks.
2. No gameplay state depends on layer index, collider order, scene-tree order, render FPS, or depenetration.
3. Every grounded pose has one surface owner; pipe/wall `u` always stays in `[0,1]`.
4. Fly-out plans unlock free air immediately; they never retarget.
5. Ordinary contact cannot switch to an opposite-facing pipe; an explicit spine/acid plan is required.
6. Shared boundaries have one compiled owner and every crossing consumes motion once.
7. Sim, presentation and collision consume the same compiled `ParkModel`; sampled geometry agreement must also pass.

## Autonomous verification and recordings

Use `./tools/check.sh tests` for imported headless checks and
`./tools/check.sh gameplay --scenario all` for real scene-tree input scenarios.
The latter covers menu controls, movement/braking, charged ollie, pause/resume,
Controls back, quit/reload and the aerial, rail, fall and lava stories. Inputs are
scheduled on physics ticks; rendering only observes and captures their results.
Only the `spawn` capture pose is supported. A `pair` render gate uses real Escape
routing through pause and the menu before reloading.

Reports under `artifacts/checks/` include completion, named checks, diagnostics,
state checkpoints, screenshots and recording paths. A successful process exit
alone is insufficient: the wrapper requires a completed nonempty report and
rejects unexpected engine/script errors or invariant diagnostics. Compare complete
`gameplay_hash()` checkpoints at equal physics ticks when varying render rate;
PNG bytes are not a portable rendering identity. See [README](../README.md) for
setup, scenario selection and local browser checks.

Ordinary debug history uses a 180-frame ring. Release and `--no-debug-tools` retain
no diagnostic frames and avoid full per-tick serialization. Explicit recordings
still work: `PlayerSim.start_recording(path)` streams a versioned JSONL file;
`stop_recording()` closes it and returns the event count/final hash/error status.
With no path, recording retains the complete session in memory. Use
`SimSnapshot.encode()`/`decode()` for typed JSON transport,
`SimTrace.read_recording(path)` to load a stream and `SimTrace.replay(data, sim)`
to restore the initial state and verify every event against the compiled model.
Check each returned error/`ok` field. `trace.final_hash()` hashes the current full
gameplay state on demand; `trace.replay_hashes()` covers only the retained window.
