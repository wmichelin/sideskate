class_name SimTolerances
extends RefCounted
## Centralized logical epsilons — no local magic numbers in solvers.
## See docs/movement_contract.md.
## Tunables are static vars so debug TUNING can adjust them at runtime.

const CONTACT_EPS := 1.5
const SEAM_EPS := 0.75
const ALIGN_EPS := 2.0
const FACING_SPEED_EPS := 1.0
## Fraction of one swept segment used to group simultaneous contacts.
const CONTACT_TIME_EPS := 0.00001
const MAX_EDGE_CROSSINGS := 8
const CAPSULE_RADIUS := 9.0
## Wall / joint Reject clearance — ≥ half presentation body (0.18m) so the fall
## box and camera do not spawn inside the crash face.
const WALL_REJECT_CLEAR := CAPSULE_RADIUS * 2.0
## Height band under a pipe peak that counts as a tip/top skim (eject outside).
const PIPE_TOP_SKIM_BAND := 24.0
const CAPSULE_CYLINDER_H := 22.0
const BODY_FEET_TO_CENTER := CAPSULE_RADIUS + CAPSULE_CYLINDER_H * 0.5
const FIXED_DT := 1.0 / 60.0
const LOGIC_PER_METER := 100.0
const DEFAULT_MAX_SPEED := 680.0
const DEFAULT_MAX_SPEED_Z := 170.0
const DEFAULT_ACCEL := 2200.0
const DEFAULT_OLLIE_ACCEL := 260.0
## Invisible safety floor under every park — catches fall-through; never die from voids.
const VOID_FLOOR := -200.0

## Defaults match movement_contract.md; Player syncs debug sliders here.
static var FLY_OUT_ABOVE: float = 40.0
## Free-air deck land must start this far above the pad. Lip/apex skims within
## a couple units used to sticky-mount (keep vx, kill height) on the next gravity tick.
const DECK_LAND_MIN_ABOVE := 20.0
## How far back (seconds of safe floor/deck time) lava respawn restores.
static var CHECKPOINT_HISTORY_SEC: float = 1.5
static var FACING_COPING_CELLS: int = 3
const DEFAULT_ACID_COPING_CELLS := 4
static var ACID_COPING_CELLS: int = DEFAULT_ACID_COPING_CELLS
static var GRAVITY: float = -1900.0
## Seconds of centered local-Y hang turn into the source pipe (0 = instant).
static var APEX_FACING_DELAY: float = 0.05
## Air spin yaw rate while rotate left/right held (rad/s).
static var SPIN_RATE: float = 7.95
## Legacy recording field. Spin angle no longer rejects a landing.
static var LAND_SPIN_WINDOW: float = deg_to_rad(45.0)
## Seconds to settle a 90° ground pivot. Smaller corrections finish sooner.
static var SPIN_LAND_SETTLE: float = 0.32
## Rail top above layer.height (fixed; thickness is the tunable).
const RAIL_OFFSET: float = 56.0
## Vertical bar thickness (logical); debug slider syncs this.
static var RAIL_THICKNESS: float = 4.0
## Half the truck span for unassisted rail landings.
const RAIL_TRUCK_REACH := 10.0
## Tap or hold to draw the board down over a nearby rail.
const RAIL_PULL_HEIGHT := 72.0
const RAIL_PULL_SPEED := 680.0
const RAIL_TAP_TICKS := 8
## Airborne + Ollie mount proximity to rail top/centerline.
const RAIL_SNAP_RADIUS: float = 36.0
const BOARDSLIDE_WINDOW := deg_to_rad(20.0)
