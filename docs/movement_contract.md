# SideSkate movement contract

Executable specification for the analytical park simulation (`scripts/sim/`).
This document is authoritative over implementation comments. If code disagrees, the code is wrong.

## Units and frame

| Quantity | Unit | Notes |
|----------|------|-------|
| Position X / Z / height | logical | Same as `.ssk` / `LevelSpec` |
| Velocity | logical / second | Fixed physics timestep only |
| Gravity | logical / s² | Default `-1900` (= −19.0 m/s² × `LOGIC_PER_METER`) |
| Timestep | seconds | `1/60` fixed; never render/idle |
| Capsule radius | logical | `9` (= 0.09 m × 100) |
| Capsule cylinder height | logical | `22` |
| Feet → capsule center | logical | `radius + cylinder/2` |

Coordinate signs match [`docs/level_format.md`](level_format.md): X left→right, Z near→far (row 0 = far), height up.

Godot 3D transforms are presentation / blocker reporting only. Gameplay pose is always logical.

## Aerial vocabulary

Logical axes in this document: **X** left/right, **Z** near/far, **height** up. (Presentation may map height→Y.)

| Term | Alias | Meaning |
|------|-------|---------|
| **Air-out** | hang | Leave a compiled open edge with **X locked** to its anchor. Motion is height (+ optionally Z) only. Stick does **not** unlock X. Keeps surface lean. |
| **Fly-out** | **deck-out** (same action) | Exit X-lock and travel **away** from the pipe: left on a left pipe, right on a right pipe (world outward). Free-air XZ control after unlock. Resets presentation lean upright. |
| **Air spin** | — | Hold rotate left/right while airborne (incl. transfer). Continuous yaw from bout zero; live facing flips at odd *N×180°*; never changes `vx`. Any spin angle can land. Score the nearest half-turn at contact. The rider and board pivot together to finish it, including switch landings. Gameplay facing still follows the roll. |
| **Spine** | — | Explicit transfer to an opposite-facing pipe. Requires the transfer input and an eligible target; ordinary contact never performs a spine. |
| **Acid** | — | Explicit descending transfer onto a pipe, using the same transfer input and `TRANSFER` plan. |

Spine and acid select a candidate in the facing half-plane, on the opposite side,
above the target's effective hang lip. The gap must be within the phase's cast
range and reachable at the current maximum skating speed before gravity brings
the skater down to lip contact. Transfer input must begin on support. Carry
the direction or shortcut through takeoff. Releasing it cancels that request.
An airborne press cannot start or resume a hold. A grounded tap can accept
immediately. A hold accepts after `transfer_hold_delay` (default 0.08 seconds) of continuous eligibility.
A horizontal hold toward a reachable pipe also requests a transfer at half
stick strength or higher. On a rising air-out, one fixed tick of lookahead
reserves the direction before a fly-out can consume it. Only a live target
starts the hold clock. While an eligible acid is pending, the automatic
turn back into the pipe waits for the request to resolve. With no target,
ordinary fly-out and spin rules apply.
Both use normal gravity and a time-phased `TRANSFER` plan: X and lean advance from
0→1, facing stays fixed, and arrival clears `vx` and re-anchors air-out. Depth stays
free-air. A descending acid can originate from deck ollie/ride-off free air.
Ordinary deck-to-pipe contact follows the contact rules below.

### Manuals

A held Ollie landing into a manual or revert allows normal depth steering.
Along the roll it coasts without braking or charge acceleration. Ground drag increases by 55 logical
units/s². Gravity remains active. Stopping or rolling back ends the manual and
banks the line. The same hold preserves charge without adding speed.

### Fly-out / deck-out activation

While air-out (hang) or perched on an `OPEN` / `SHARED_SPINE` coping, and height above coping is within `FLY_OUT_ABOVE`:

- A/D, arrows, left stick and left thumb must carry the outward input through takeoff. A fresh airborne press spins in place. Holding through a fly-out also rotates the rider. On a rear deck, launch speed is capped to leave 40% of the distance to the park boundary for rollout.
- Stick must be **X-dominant** and **outward** (into the lip / toward leaving the pipe): −X on left pipes, +X on right pipes.
- Accepting fly-out clears hang, seeds outward free-air velocity from climb/air speed, ends X-lock, and stands the skater upright (`free_air_upright` — no carried pipe/wall lean).

Same-height outward `#` decks are fly/air corridor — they do **not** auto-mount from the pipe.
Free-air landings on the coping column prefer that pipe over an abutting outward `#` pad for
ownership — but a **foreign** pipe upper ollie-lip band is a crash wall (Reject + fall), not a
drop-in. Same-slope remount may still seat. Past the coping into the deck remains ordinary
deck land / fly-out.

### Air-out landing

While air-out (X-locked):

- The state retains the launch edge and may **retarget** `hang_edge_id` onto a
  colinear same-side `OPEN` coping whose lock X matches when depth leaves the
  launch span.
- Between those spans, hang keeps a synthetic X-lock (does **not** become free air).
  Leaving Z alone never clears hang — that requires fly-out / land / remount.
- Descending through the current (possibly retargeted) edge returns to its source
  pipe or explicit wall with fall speed preserved.
- Starting an air spin before or at the apex cancels the automatic turn for
  that hang, even after the player releases the spin button. Depth input and
  leaving the launch Z span still allow the turn. Depth-turn yaw remains additive.
- Ordinary contact must **never** accept an opposite-facing pipe; that requires an explicit spine or acid plan.
- Hang remount prefers same-facing X-aligned pipe/wall via the retained/retargeted
  edge anchor. Cross-story rear decks under the lock must not steal remount while a
  remountable pipe/wall is available. Touching an upper-story deck edge at the
  retained wall’s top is a return corridor and must not queue a fall.
- If no remountable pipe is under the lock (outside the pipe / gap), land the nearest
  floor, deck, lava, or void. Floor/deck flat land clears hang and starts a **fall bout**;
  lava still kills.
- If hang clears mid-air while still on the launch coping X, descending free-air contact
  with that pipe’s wall remounts the wall face (into the bowl) — never bounce-freeze
  beside a coplanar abutting deck.

## High-level states

Exactly one of:

1. **Grounded** — `{ surface_id, u, v, tangent_velocity (Vector2 in surface UV speed), facing }`
2. **Airborne** — `{ position (Vector3: x,z,height), velocity (Vector3), maneuver: ManeuverPlan|null, hang_edge_id: String }`
3. **Grinding** — `{ grind_rail_id, grind_along, grind_kind, position }`, with depth and height locked to the rail and signed speed along world X.
4. **Wallriding** — `surface_id` owns the contacted deck, `tangent_velocity.x` preserves travel, and `wall_side`, `wall_time` and `wall_entry` describe the depth-facing arc.

`hang_edge_id` empty ⇒ free air (XZ control). Non-empty ⇒ **air-out**: X is locked to that edge’s anchor at current Z (depth steering on natural air-outs, carried depth on ollies, ballistic height). Hang clears on fly-out, land, or remount. Leaving the launch edge’s Z span **retargets** onto a colinear same-side OPEN edge when available, otherwise keeps a synthetic X-lock across the gap (does not clear).

Death is a grounded→overlay path after **lava** contact only. Death and fall bouts are independent of the three motion modes. Sudden-stop contacts classified by `CrashClassifier` start a **fall bout** (`begin_fall`): world borders, deck walls/volumes, ramp **or pipe** outer-back, an actual deck-launch outer/back wall, underside, or lateral solid hit before a valid ride-surface crossing, free-air into a **foreign pipe** upper ollie-lip band (`u ≥ 1 - ollie_lip_frac` — Reject, never Mount), and hang / X-lock clipping or landing floor/deck. Excluded: deck-seam support/lip ownership contact, same-slope remount (including upper band), foreign pipe below the lip band, ordinary descending ride-surface crossing, hang remount of owned pipe/wall, hang on the coping lip-column of an abutting `#`, free-air into the launch slope’s own outward `#` (lip/peak leave), own-slope peak leave / outer-back, intentional deck-back ride-off. After the fall bout, soft-restore uses the same floor/deck `CHECKPOINT_HISTORY_SEC` window as lava respawn (no death overlay). Invisible `__void_floor__` still catches fall-through. Lava / pipe / wall / void never count as checkpoints.

## Transitions

A transition occurs only via:

- a compiled topology edge (seam / explicit wall / open anchor), or
- an accepted immutable `ManeuverPlan`, or
- the earliest swept blocker/hazard along a proposed free-air segment, or
- a grind mount/exit accepted by `GrindSolver`, or
- an exposed side contact or exit accepted by `WallrideSolver`.

| From | To | Gate |
|------|----|------|
| Grounded | Grounded | Continuous support seam, pipe→wall/wall→pipe seam, or same surface UV advance |
| Grounded | Airborne (air-out) | Leave `OPEN` / `SHARED_SPINE` coping with rising along (no fly-out) |
| Grounded | Airborne (free) | Leave unsupported edge / ride-off, or **fly-out** from `OPEN` / `SHARED_SPINE` |
| Airborne (air-out) | Grounded | Descend through the retained anchor to its source pipe/wall only |
| Airborne (air-out) | Airborne (free) | **Fly-out** (X-dominant outward stick in `FLY_OUT_ABOVE` window) |
| Airborne (free) | Grounded | Ordinary descending land; pipes only if same-facing as travel (never opposite); decks only on a descending crossing of the pad top |
| Airborne / grounded | Airborne+plan | **Fly-out** unlock (`FLY_OUT`) or **transfer** X-lerp (`TRANSFER`) on transfer input + candidate |
| Flat or free air | Wallriding | Steer toward an exposed deck side with at least 160 units/s along X and 36 units of face ahead. Minimum deck rise is 60. A flush quarterpipe or ramp endcap shares the deck owner when its base, top and exposed edge match. Preserve signed speed, time and one award across the seam. If the face drops below the natural arc, release to free air with the arc’s vertical velocity and the same signed X speed. |
| Wallriding | Free air | After 0.78 s, the end of the face or an early Ollie/flip, push away for 0.15 s. A continuous hold cannot mount the same face again. |
| Grounded (flat) | Grinding | Roll into a curb or low bar at its base at 30 units/s or faster in any direction. All approaches auto-lock without a button. |
| Airborne (free) | Grinding | Descend at 30 units/s or more along the rail, or in any planar direction for a ride-on edge. Truck reach is 10 units on raised bars and 14 on curbs and funbox bars. The launch curb can catch the next landing. Auto-catch excludes falls, hangs, maneuvers and remount cooldown. |
| Airborne (free) | Grinding | Hold Ollie within `RAIL_SNAP_RADIUS`; alive, no fall/plan/hang, and remount cooldown expired |
| Grinding | Airborne (free) | Charged ollie release or ride past either rail end; preserve signed `grind_along` as world `vx` |
| Any | Death overlay | Grounded lava only |

Invisible world-border walls sit on the park AABB faces (X and Z) so you cannot leave the support footprint and fall out. Edge pipe copings on `x=0` / `x=width` remain rideable. Unplayable `space`, one-sided pipe interiors, **deck volumes** (below the ride top), and compiled wall/backing volumes are solid containment. An invisible `__void_floor__` patch at `VOID_FLOOR` catches fall-through when no other support remains. Tall `#` and `w` decks also support wallrides on exposed depth-facing sides. Map-edge decks/floors are walls.

**Contact ownership (single stream):** each airborne physics tick builds one
ordered contact stream — solid-face sweep, support-top crossings, and hang-anchor
crossing — sorted by time `t`. The earliest non-Corridor hit decides the tick.

Compiled span owners (non-overlapping) on each coping span:

| Role | Owns | Typical disposition |
|------|------|---------------------|
| `LIP_COLUMN` | Coping column / bowl-side lip (pipe or wall) | **Mount** when descending |
| `OUTWARD_DECK` | Abutting `#` pad clearly outward of coping | **Mount** if deck land gates pass; else **Reject** (exterior, no `vz=0` freeze) |
| `OPEN_CORRIDOR` | Deck-backed `OPEN` / `SHARED_SPINE` from clearly outward | **Corridor** (acid only; no ordinary mount) |
| `WALL_CLIMB` | Explicit wall face | **Mount** hang source / free-air remount of launch wall; else **Reject** or outward-exit **Corridor**. `upper_partner_pipe_id` is transfer-only — never free-air Mount (outer-back smash must not lip-seat the upper pipe) |
| `HANG_ANCHOR` | Retained air-out edge | **Mount** source pipe/wall |

Three dispositions only: **Mount** (ground on that owner), **Reject** (stay
exterior with normal-consistent velocity — never kill vertical while still
intersecting), **Corridor** (continue to the next event). Hang remounts only the
retained source; foreign lips under the X-lock are Corridor. `supports_below`
fills UV/height for a chosen Mount — it is not a competing lander.

Outward `#` remains `OPEN`. Riding off that deck is ordinary free air with
`air_launch` = the deck. The initial deck-seam support/lip ownership event is a
**Corridor** only while **not** falling: it neither Mounts nor crashes, so
gravity carries the rider toward the transition. The adjoining pipe/ramp Mounts
only when the descending free-air sweep crosses its sampled ride surface from
above. An actual outer/back wall, underside, or lateral solid face hit before
that crossing Rejects and starts a fall. Once a fall bout is active, every
deck-launch contact with that abutting pipe/ramp **Rejects** (never Corridor or
Mount) and clearance stays on the approach / outward side. Accepted **Acid** and
**Spine** transfer plans use their own target-seat rules. Into-face wall/bounds
Rejects park on the approach side at `WALL_REJECT_CLEAR` with lean away from the
face. The exact pipe coping is not inside either pipe solid; contact still
returns a stable feature / owner id, surface, projection, normal, and time.

## Tolerances (`SimTolerances`)

| Name | Default (logical) | Use |
|------|-------------------|-----|
| `CONTACT_EPS` | `1.5` | Support contact / land window |
| `SEAM_EPS` | `0.75` | Height match for support seams; coping classification |
| `ALIGN_EPS` | `2.0` | Target coping alignment / Z overlap slack |
| `MAX_EDGE_CROSSINGS` | `8` | Per-tick seam chain bound |
| `FLY_OUT_ABOVE` | `40` | Max height above coping for fly-out window |
| `DECK_LAND_MIN_ABOVE` | `20` | Air-bout peak must exceed pad by this before free-air deck land |
| `CHECKPOINT_HISTORY_SEC` | `1.5` | Lava respawn restores this many seconds back on floor/deck |
| `FACING_SPEED_EPS` | `1` logical/s | Minimum absolute roll speed to override facing (strictly greater) |
| `APEX_FACING_DELAY` | `0.05` s | Centered local-Y hang turn duration into the source pipe |
| `FACING_COPING_CELLS` | `3` | Spine cast range in cells |
| `ACID_COPING_CELLS` | `4` | Maximum acid cast range in cells. Remaining airtime can shorten the reach. |
| `VOID_FLOOR` | `-200` | Invisible safety floor under the park AABB |
| `RAIL_OFFSET` | `56` | Rail top above its layer base |
| `RAIL_SNAP_RADIUS` | `36` | Maximum distance for an assisted airborne grind mount |

No other magic epsilons in solvers.

## Coping spans and wall surfaces

Every geometric `CopingEdge` is partitioned into non-overlapping Z spans. Global
story breakpoints are classification inputs only: adjacent spans with identical
behavior are merged so they cannot become artificial hang seams. Each remaining
span has one behavior and one topology edge:

| Class | Behavior |
|-------|----------|
| `OPEN` | Air-out on rise; fly-out when stick-outward in window |
| `SUPPORT_SEAM` | Auto-roll onto abutting **floor** at matching height only |
| `WALL_EXTENSION` | Seam from pipe `u=1` to an explicit `WallSurface`; wall `u` independently remains in `[0,1]` |
| `SHARED_SPINE` | Opposite-facing pair at matching height within gap | Spine target; air-out / fly-out like `OPEN` |

Outward `#` decks (any height) ⇒ `OPEN` (air/fly corridor). Matching-height `=` floor ⇒ `SUPPORT_SEAM`. A taller outward floor or cross-story opposite pipe compiles an explicit wall only for the occupied Z spans. The upper opposite coping is stored as an action-only transfer target, never an ordinary seam.

Wall faces are one-sided. Riding off a deck through its backing wall enters ordinary
free air and preserves gravity. A wall can be mounted from its source pipe seam,
through the retained air-out anchor, or by the documented free-air remount of the
launch wall. Foreign walls follow the Reject/corridor rules above; an upper partner
pipe remains an explicit transfer target.

## Velocity rules

On successful landing and while rolling, facing follows signed momentum after
contact resolution. Use world X on flats and signed travel along the rail on grinds. On slopes use along speed
times the outward sign, including the source pipe sign on a vertical wall.
This faces downhill on either air-out return even when airborne X was locked.
At or below `FACING_SPEED_EPS`, retain the completed turn or existing facing.
Facing never changes velocity, spin classification or trick credit.

- Grounded X / along: integrate control. Neutral stick coasts (`friction` / `ramp_friction`); stick opposite velocity brakes (`brake`); aligned stick accelerates (`accel`). Default acceleration is 2200 logical units/s² with steering and 260 logical units/s² with Ollie alone. **`max_speed` (default 680 logical units/s) is an absolute `|vx|` / along ceiling** (gravity on pipes/walls included).
- Grounded **depth (Z)** follows stick × `max_speed_z` (default 170 logical units/s). On an ollie, including a flip, carry the launch depth velocity. Centering brakes depth to zero. Later input cannot add depth velocity until contact. On a rail the release input sets the departure velocity. Wallrides supply their own brief outward push. Natural air-outs and ride-offs retain depth steering.
- Free-air **X**: ballistic — no friction/coast decay; stick steers toward `wish × max_speed` (or brakes when opposite). Aligned stick must **not** slow existing `|vx|` toward a lower wish fraction, but `|vx|` is hard-clamped to `max_speed`. Release conserves vx within that cap. Height integrates gravity only.
- Seam crossing: transport world tangent speed onto the destination surface; no dead-stop.
- Pipe→wall and wall→pipe seams preserve tangent speed and consume the crossing once.
- Air-out leave: seed vertical from wall/pipe tangent; `vx = 0`; retain and lock to the launch edge anchor until fly-out / return (depth may retarget onto a colinear same-side OPEN edge or hold a synthetic X-lock across a gap). At the apex, the rider turns once around the centered local Y axis into the source pipe over `APEX_FACING_DELAY` (0 = instant) unless the player has already started an air spin. Presentation depth-turn yaw remains a separate additive layer.
- Fly-out / deck-out: clear hang, keep rising height, and seed outward free-air X from climb/air speed. Deck grounding from free air requires a descending pad crossing **and** that this air bout peaked at least `DECK_LAND_MIN_ABOVE` above the pad. A wall face sharing a rear `#` X owns the full climb band (including the bottom `CONTACT_EPS` seam) — never deck-rescue mid-climb.
- Ordinary land: require descending support crossing; pipes only same-facing (air-out: also coping-X aligned, any height); never opposite-facing. Free-air land onto pipe/ramp maps along from world velocity projected onto the slope tangent (not a forced downhill seed; not vx-only). Hang remount into the bowl **always** seeds downhill along from stored air-out takeoff `|along|` (`hang_launch_along`) via one helper — every path (HANG_ANCHOR, LIP_COLUMN, support-top, snap, ordinary land), never hang world-vel projection (`vx` is locked to 0). **Transfer** stamps that takeoff into `ManeuverPlan.land_along` before `clear_hang` (which zeros `hang_launch_along`) and restores it on dest hang re-anchor — otherwise dest remount collapses to the 120 floor (spine drag). Free-air acid (deck ollie / skate-off with hang stamp cleared) stamps `|vx|` the same way. Air-out prefers remountable pipes; if none are under the lock, ordinary-land the nearest flat (floor/deck/lava/void) and clear hang.
- Pipe/ramp lip leave with **no abutting support** (park-edge void): clamp on the lip and kill downhill along — do not free-air eject. Void eject + same-slope remount punch (≥80 downhill) trapped stick-out reverse at border lips (`>>>` against the left wall).
- Maneuver plans: `FLY_OUT` exits X-lock and seeds outward free air; `TRANSFER` carries accepted spine/acid motion to its fixed target. No mid-plan retargeting.
- Grinding: keep signed entry `vx` as `grind_along` regardless of steering. Holding Ollie on contact charges a rail jump. Riding off the end clears that charge. Both exits preserve speed and start the remount cooldown.

### Rear-view skating in parks

Only an input sample with `carving` set uses the rear controls. The
component-wise stick and centering rules above continue to apply to side
view, Daily Spot, Quick Lines and recorded inputs without that flag.

On support the signed along speed and depth speed form one rolling vector.
A push starts the board. Level ground sustains it automatically to the speed
cap. Steering builds progressively on physics ticks up to 3.2 radians
per second. A nudge preserves speed. Sustained tight turns ease down to
80% of cruise speed at full lock, then accelerate automatically as the
turn opens. Centering preserves the heading. Only a deliberate pull back
brakes. A full hold for another 15 stopped ticks reverses once. Close to
a depth boundary, ease the arc parallel to the fence before contact checks. Slope gravity, surface ownership,
transfer eligibility, falls and rail locks still belong to the same solvers.
Holding Ollie adds its configured acceleration along the rolling vector,
including a restart along the last heading. Braking takes priority. A manual
keeps steering, cuts passive drag from 55 to 8 units/s² and can recover speed
with the held charge. It ends on a stop, not on a turn through zero X.

On a grind, the sign comes from the approach along the rail. The entry speed
is the full planar magnitude, excluding vertical drop. A held charge builds
towards cruise along the rail. Curbs and low bars take the full speed from any
angle, including a perpendicular hit. Within 2% of square in along-rail
speed, follow the longer stretch (positive on a tie). The line from its
first endpoint to its second defines positive progress. Entry, clearance,
score distance, direction at release and the exit nudge all use that line.
Steering on release deflects travel across the bar while keeping its speed.

A round layout is a single floor. Its analytical height and gradient define
the outer bank, hip shoulders and tabletops, including the funboxes below
raised bars. The flat top of each box sits one curb height below the bar.
The shoulders carry ground travel up to the cap. Contact with the low bar
catches a grind from either side, with or without Ollie, including during
a landing pivot. An Ollie that clears the bar keeps its direction.
An ollie adds 65% of uphill speed to its vertical impulse, capped at 180,
and clears the initial incline. Air contacts use decreasing height relative
to the same profile. Approaching the rim on the ground or in flight eases
outward motion onto the circle at constant planar speed. Steering back into
the park leaves this arc immediately. Neutral laps follow the inside
track past all of the rim features.

A curved quarter extends the outer bank in a marked sector. Approach its
face or steer outward to leave the normal perimeter guide. The cross section
starts tangent to the bank and ends at 86°. Integrate radial speed along
that arc and carry tangential speed around the center. A slow approach
can roll back down. A fast climb reaches the lip and launches automatically.
An Ollie on the face or in the last 100 units of a climb can launch earlier.

In flight over the quarter, height follows gravity. The board travels around
the curve at its takeoff radius. At the ends of the arc, redirect remaining
lateral speed down the face. The return speed is part of the replay state.
A charge carried through the lip can still produce a flip on the rise.
Re-entry with Ollie held gives a revert into manual. Ordinary straight
pipe air-outs and their X locks are unchanged.

On an authored rim wall, an outward turn or an angled airborne approach
with at least 160 units/s along the face catches the outside track. A
neutral lap stays on the bank. The wall rotates both the contact point
and rolling vector about the center at fixed speed. Wall rides last up to
0.78 s and score once. Leaving the end, finishing the arc or releasing
Ollie carries speed along the tangent with a bias toward the park.

A jump carries both planar components even after the thumb lifts. A
sideways hold through takeoff or a fresh airborne press spins the skater
independently of the trajectory. Centering stops spin. The same
rule preserves depth on natural launches. Rail departures, wall clearance,
air-out anchors and explicit transfer plans keep their own constraints.
The camera and rider use the fixed-step heading. Neither supplies input
back to the simulation. Record the resolved park-space input on every tick.

For trick input the rear screen origin is the nose (up), independent
of the sign of X. The chosen goofy stance mirrors the trick slots.
Riding switch keeps the same slots. The presenter changes the footwork
and deck roll so each flick keeps its screen direction.
The manual axis measures forward input in this frame. Nose manuals and
ground turns use total rolling speed, including motion across the park.

A rear flip from support gets at least 64% charge. Its animation can use
up to 780 ms of the available flight. The first part of the clip pops
quickly to leave more time for the rotation. The board and both feet
meet the simulation clock again at the catch. Plain ollies still use
the actual charge and grabs wait for the same catch marker.

## Input

| Input | Condition |
|--------|-----------|
| Move | Left/right arrows, the left stick and the touch strip steer on surfaces and spin in the air. Vertical steering also spins CCW (up) or CW (down) during ollies. Hold through release or start in flight. Center to stop spin and depth drift. A/D retains horizontal movement input. |
| Ollie | Hold `ollie`: mild accel toward `max_speed` in **facing** direction; skipped while stick brakes opposite. Charge builds only while **grounded or grinding**. A button held in the air starts charging on the first physics tick of ground contact or rail mount. Time in the air adds no charge. Release pops to peak height `charge_frac × ollie_height_flat` on floor/deck or `charge_frac × ollie_height_pipe` on pipe/ramp/wall (level units; charge over `ollie_charge_ms`, capped at 100%) via `v = √(2|g|h)` if an ollie charge is available. One charge: spent on a successful release jump, restored on grounded contact or a grind mount. On pipes **below** the lip / air-out band the pop is world-up and carries **full** along → world X (peak-ward included). For takeoff only, an uphill ride with enough speed to coast to the lip (along² ≥ 2 × |gravity| × remaining rise) extends a nonzero launch band by 0.20 of the slope. Ramp launches in that window carry at least the vertical speed needed to clear the remaining incline. Foreign contact and downhill movement keep the configured band. In the upper `ollie_lip_frac` of a **pipe** (default top 50%), ollie enters X-locked hang air like a normal air-out (along does not stack onto vertical). **Ramps never hang / X-lock / fly-out** — lip-band ollie and peak leave are free air; Z-adjacent pipes must not auto-mount from a ramp. Free-air leave from a ramp's upper `ollie_lip_frac` (including peak leave) sets `free_air_upright`; presentation lerps tilt upright; mid-ramp free air keeps pre-takeoff lean. |
| Manual / revert | On valid airborne → grounded contact with Ollie still down, floor and deck start a manual. A pipe, ramp or wall extends the landing pivot by a half-turn and then enters manual. Continue the last airborne spin direction even after the player releases rotation. With no spin, keep the downhill pivot. Only airborne yaw counts toward the spin bonus. The hold carries the combo through seams and keeps charging. A rail mount takes priority. Release pops with the existing charge. A clean unheld landing banks the line. Falls and lava cancel it. |
| Flip | Swipe or flick in any of eight directions on ground, ramp, rail or manual. A plain touch release pops an ollie. A flick gets at least 20% charge. In rear view ↑ is Frontside shove-it and ↓ is Pop shuv-it. Regular right in side view uses ↑ for Kickflip and → for Frontside shove-it. Rotate 180° for left travel. In side view, goofy and switch each reflect across the travel axis. In rear view a switch landing preserves the mapping. Keep takeoff facing until contact. See [directions](../README.md#trick-directions). |
| Grab | Any new airborne direction requests a grab. A flick buffers through the flip catch, plays for up to 12 ticks and extends while held. One grab per jump earns 100 plus 3 per tick. Release to bank on ordinary contact. Hold through touchdown to manual on flat or revert into manual on a slope. Rail contact takes priority. |
| Fly-out / deck-out | Same action. X-dominant outward stick (−X left pipe / +X right pipe) while rising in `FLY_OUT_ABOVE` on `OPEN` / `SHARED_SPINE` or while air-out. Cross-story wall tops gate height on the connected upper lip, but outward stick stays with the source pipe that climbed the wall. Clears hang, seeds outward free-air X, and resets presentation lean upright. |
| Spine / Acid | Tap transfer on support with a candidate, or hold from support through `transfer_hold_delay` of continuous eligibility. Target must be in the facing half-plane, opposite-facing, and below the skater at its effective hang lip. Both use `ManeuverPlan.Kind.TRANSFER`; descending transfer is acid. |
| Rail pose | Sample signed spin before alignment. Within 20° of either perpendicular, lock a boardslide until exit. Otherwise sample the held tweak at mount and each rail tick. Use the flip orientation. Center and perpendicular holds select 50-50. For nose manuals use the physical travel direction in side view and screen up in rear view. |
| Grind | Land on top to grind. Tap or hold Ollie for a 36-unit catch. On descent within 72 units above a rail, assisted downward speed is at least 680 units/s. Buffer a tap for 8 ticks. Releasing a short catch tap keeps the grind. Hold and release to ollie off or swipe to flip out. |
| Fall | `fall` input starts the same soft fall bout as a classified crash; gameplay input stays ignored until checkpoint recovery. |

## Tie-breaks

Sort by: directional distance, then absolute height delta, then stable compiled ID (lexicographic string). Never scene-tree order.

## Assertions (must fail loudly)

Non-finite pose, velocity or surface coordinates; multiple/unknown grounded owners;
unknown grind owner; surface `u` outside `[0,1]`; foreign solid penetration outside
an allowed corridor; unplanned opposite-facing surface change; mid-plan retarget;
motion mode disagreement with pose; layer-index branches in solvers; or replay
checkpoint mismatch.

## Recording contract

`PlayerSim.gameplay_snapshot()` includes `SimState`, accepted maneuver details,
input holds/edges, ollie charge/availability, transfer eligibility, checkpoint
history and effective tuning. `gameplay_hash()` identifies this complete state;
`SimState.state_hash()` identifies only the state object. Consumed presentation
latches (`spin_handoff`, `board_align_to_facing`, `ollie_just_popped`) and diagnostic
`last_reject` do not affect gameplay identity.

Recordings store the initial snapshot/model identity and ordered input/tuning
for every physics tick and external fall/respawn command. Recording indices stay
monotonic when checkpoint restoration resets `SimState.tick`. The model hash
includes spawn, dimensions, playable footprint, geometric samples and topology.
Stopping also records input/tuning changed after the last tick, without advancing
physics. Always check the recording's error field and replay result.

`SimSnapshot.VERSION` versions the format. Canonical dictionaries sort their keys;
Godot 4 Variant encoding preserves scalar floating-point precision, engine vector
precision and infinite sentinels. The JSON transport uses base64 with a checksum
to reject corrupted data before decoding those bytes.
There is no decimal quantization or guarantee of identical physics across engine
versions/architectures. Replay checks model/engine compatibility and every event's
complete gameplay hash. See `tests/sim/test_sim_replay.gd` for executable examples.
