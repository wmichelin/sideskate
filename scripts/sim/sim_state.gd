class_name SimState
extends RefCounted
## Single authoritative simulation state.


enum Grind { FIFTY_FIFTY, NOSEGRIND, FIVE_O, CROOK, OVERCROOK, SMITH, FEEBLE, BOARDSLIDE }

enum Mode {
	GROUNDED = 0,
	AIRBORNE = 1,
	GRINDING = 2,
	WALLRIDE = 3,
}

var mode: int = Mode.GROUNDED
var surface_id: String = ""
var u: float = 0.0
var v: float = 0.0
## Grounded: UV speeds (u=along-surface, v=along-Z). Airborne unused.
var tangent_velocity: Vector2 = Vector2.ZERO
## World pose always valid for presentation: Vector3(x, z, height).
var position: Vector3 = Vector3.ZERO
## Airborne world velocity Vector3(vx, vz, vh).
var velocity: Vector3 = Vector3.ZERO
var facing: String = "r"
## Presentation-facing stays on the takeoff side during a sagittal hang turn.
## At hang exit it catches up to authoritative `facing` without a visual pop.
var visual_facing: String = "r"
## Centered local-Y facing turn (radians). 0 when settled; hangs lerp 0→±π.
var facing_yaw: float = 0.0
var maneuver = null ## ManeuverPlan or null
## Non-empty while air-out is anchored to a compiled OPEN edge.
var hang_edge_id: String = ""
## Launch edge for this hang bout (unchanged by depth retarget). Lock-X and
## apex facing use this even when hang_edge_id retargets across a gap.
var hang_launch_edge_id: String = ""
## |along| at air-out leave (vertical seed). Remount restores this so depth
## travel / apex cannot slow the return into the bowl.
var hang_launch_along: float = 0.0
## Max height reached this airborne bout (hang / free / fly-out). Used so deck
## lands require a real arc above the pad, not a lip/apex skim.
var air_peak_height: float = -INF
## Surface left when this air bout began (ollie / ride-off). Same-pad returns
## skip the tall DECK_LAND_MIN_ABOVE skim gate so short ollies remount.
var air_launch_surface_id: String = ""
## Ollies and flips carry launch depth velocity until centering or contact.
var ollie_in_flight := false
## Return speed down a curved quarter. Zero outside its airborne arc.
var quarter_speed := 0.0
## Free air after fly-out / deck-out: presentation must stand upright (no carried
## pipe/ramp lean). Cleared on hang, land, or a lean-keeping launch (ollie).
var free_air_upright: bool = false
## Once per hang: face into the source pipe after apex (+ delay).
var hang_apex_facing_done: bool = false
## Elapsed time since hang apex; < 0 until apex is reached.
var hang_apex_timer: float = -1.0
## Local-Y turn endpoints for the hang apex turn (set when apex is reached).
var hang_apex_from_yaw: float = 0.0
var hang_apex_to_yaw: float = 0.0
var alive: bool = true
var tick: int = 0
## Debug: last rejection reasons.
var last_reject: String = ""
## Fall bout — not a motion mode. Input lock + planar stop + side lean.
var falling: bool = false
var fall_elapsed: float = 0.0
## +1 facing r, −1 facing l — presentation lean sign at fall enter.
var fall_lean_sign: float = 1.0
## When true, begin_fall keeps fall_lean_sign (crash stamped approach/away side).
var fall_lean_locked: bool = false
## Captured planar speeds at fall enter (air: world vx/vy; ground: tangent).
var fall_start_vx: float = 0.0
var fall_start_vy: float = 0.0
## Solvers stamp this; PlayerSim calls begin_fall() after the step.
var request_fall: bool = false
## Pipe id to eject outside of on lip-top crash (cleared after eject).
var fall_eject_pipe_id: String = ""
## Presentation FallBox clamps — logical support / optional impact half-spaces.
var fall_support_point: Vector3 = Vector3.ZERO
var fall_support_normal: Vector3 = Vector3(0.0, 0.0, 1.0)
var fall_impact_point: Vector3 = Vector3.ZERO
var fall_impact_normal: Vector3 = Vector3.ZERO
var fall_has_impact_plane: bool = false
## Air-bout yaw from bout zero (rad). Presentation composes with facing_yaw.
var spin_yaw: float = 0.0
## Last signed air turn this jump, including after the player releases rotation.
var air_turn_direction: int = 0
## Discrete facing at bout zero — live flips derived from spin_yaw half-turns.
var spin_takeoff_facing: String = "r"
## One-shot: presentation board tracker ignores spin clear (no reverse / unwind).
var spin_handoff: bool = false
## Legacy explicit board-snap latch retained in version-1 snapshots; landing leaves it off.
var board_align_to_facing: bool = false
## Ease the contact angle to the scored half-turn.
var spin_settling: bool = false
var spin_settle_from: float = 0.0
var spin_settle_to: float = 0.0
var spin_settle_elapsed: float = 0.0
var spin_settle_speed: float = 0.0
## After settle hits N×π: hold one tick so board sees it, then handoff-clear.
var spin_pending_rebase: bool = false
## Signed roll speed at spin contact, before any subsequent ground steering.
var spin_land_momentum_x: float = 0.0
## Signed depth toward a flat wall, or angular direction along a circular
## wall. Remains latched through push-off.
var wall_side := 0.0
var wall_time := 0.0
var wall_entry := 0.0
var wall_push := 0.0
var wall_exit_id := ""
const WALL_FIELDS := ["wall_side", "wall_time", "wall_entry", "wall_push"]

## Grind lock: along-X rail ride.
var grind_kind := Grind.FIFTY_FIFTY
var grind_rail_id: String = ""
var grind_along: float = 0.0
## Legacy snapshot field. Steering no longer affects rail travel.
var grind_balance: float = 0.0
## Seconds before the skater can remount after end-eject / ollie-out.
var grind_remount_cooldown: float = 0.0


## Lock presentation flop to `sign` (usually wall approach / away-from-impact).
func stamp_fall_lean(sign: float) -> void:
	var s := signf(sign)
	if absf(s) < 0.001:
		return
	fall_lean_sign = s
	fall_lean_locked = true


func is_grounded() -> bool:
	return mode == Mode.GROUNDED


func is_airborne() -> bool:
	return mode == Mode.AIRBORNE


func is_grinding() -> bool:
	return mode == Mode.GRINDING


func is_wallriding() -> bool:
	return mode == Mode.WALLRIDE


func has_support() -> bool:
	return is_grounded() or is_grinding() or is_wallriding()


func clear_grind() -> void:
	grind_kind = Grind.FIFTY_FIFTY
	grind_rail_id = ""
	grind_along = 0.0
	grind_balance = 0.0


func tick_grind_remount_cooldown(delta: float) -> void:
	if grind_remount_cooldown <= 0.0:
		grind_remount_cooldown = 0.0
		return
	grind_remount_cooldown = maxf(grind_remount_cooldown - maxf(delta, 0.0), 0.0)


func is_hanging() -> bool:
	return is_airborne() and not hang_edge_id.is_empty() and maneuver == null


func has_maneuver() -> bool:
	return maneuver != null


func set_facing_side(side: String) -> void:
	facing = "r" if side == "r" else "l"
	visual_facing = facing
	facing_yaw = 0.0


## Keep the board's spin intact. During settle the visual base must account
## for the half-turns still present in spin_yaw until the rebase.
func face_momentum(momentum_x: float) -> void:
	if absf(momentum_x) <= SimTolerances.FACING_SPEED_EPS:
		return
	set_facing_side("r" if momentum_x > 0.0 else "l")
	if spin_settling or spin_pending_rebase:
		visual_facing = facing_after_half_turns(facing, roundi(spin_settle_to / PI))


func clear_hang() -> void:
	hang_edge_id = ""
	hang_launch_edge_id = ""
	hang_launch_along = 0.0
	hang_apex_facing_done = false
	hang_apex_timer = -1.0
	facing_yaw = 0.0
	visual_facing = facing


func begin_hang(edge_id: String) -> void:
	hang_edge_id = edge_id
	hang_launch_edge_id = edge_id
	hang_apex_facing_done = false
	hang_apex_timer = -1.0
	facing_yaw = 0.0
	visual_facing = facing
	hang_apex_from_yaw = 0.0
	hang_apex_to_yaw = 0.0
	free_air_upright = false
	note_air_height(position.z)
	# hang_launch_along is stamped by GroundSolver._enter_air / callers; depth
	# retarget begin_hang must not wipe a stored takeoff along.


func note_air_height(height: float) -> void:
	air_peak_height = maxf(air_peak_height, height)


func clear_air_peak() -> void:
	quarter_speed = 0.0
	air_peak_height = -INF
	air_launch_surface_id = ""
	ollie_in_flight = false
	free_air_upright = false


## New air bout: zero spin; remember takeoff facing for live half-turn flips.
func reset_air_spin() -> void:
	if absf(spin_yaw) > 0.0001 or spin_settling or spin_pending_rebase:
		spin_handoff = true
	spin_yaw = 0.0
	air_turn_direction = 0
	spin_takeoff_facing = facing
	_clear_spin_land_settle()


## Abort land settle (fall / death). Leaves mid-angle for presentation.
func cancel_spin_land_settle() -> void:
	_clear_spin_land_settle()


## Preserve the signed contact angle, including full rotations.
## Without roll momentum, keep the completed turn.
func begin_spin_land_settle(nearest: float, momentum_x: float, rate := 0.0) -> void:
	_start_pivot(nearest, rate)
	spin_land_momentum_x = momentum_x
	facing = facing_after_half_turns(spin_takeoff_facing, roundi(nearest / PI))
	visual_facing = spin_takeoff_facing
	facing_yaw = 0.0
	face_momentum(spin_land_momentum_x)


## Continue through the scored angle into a ground half-turn. The rider
## changes stance but downhill momentum and the airborne score stay intact.
func begin_revert(rate: float) -> void:
	var target := roundf(spin_yaw / PI) * PI
	# The shortest correction can point backwards after passing a half-turn.
	# Continue the last actual turn, even after a reversal or a full release.
	var direction := signf(rate) if rate != 0.0 else float(air_turn_direction)
	if is_zero_approx(direction):
		direction = 1.0 if facing == "l" else -1.0
	_start_pivot(target + direction * PI, rate)


func _start_pivot(target: float, rate: float) -> void:
	spin_settle_from = spin_yaw
	spin_settle_to = target
	spin_settle_elapsed = 0.0
	spin_settle_speed = rate if (target - spin_yaw) * rate > 0.0 else 0.0
	spin_settling = absf(spin_yaw - target) >= 0.0001
	spin_pending_rebase = not spin_settling
	if spin_pending_rebase:
		spin_yaw = target


## Advance land settle / deferred rebase. Call every physics tick while alive.
func step_spin_land_settle(delta: float) -> void:
	if spin_settling:
		var arc := spin_settle_to - spin_settle_from
		# Give larger pivots more time. Small corrections stay quick and soft.
		var dur := SimTolerances.SPIN_LAND_SETTLE * lerpf(0.32, 1.0, absf(arc) / (0.5 * PI))
		# A revert can carry up to another half-turn beyond the air correction.
		if absf(arc) > PI * 0.5:
			dur = SimTolerances.SPIN_LAND_SETTLE * (1.0 + 0.30 * (absf(arc) / PI - 0.5))
		spin_settle_elapsed += maxf(delta, 0.0)
		if dur <= 0.0001:
			spin_yaw = spin_settle_to
		else:
			var t := clampf(spin_settle_elapsed / dur, 0.0, 1.0)
			# Cubic Hermite with zero exit velocity. Cap the entry tangent
			# for tiny corrections to avoid overshooting the target.
			var slope := clampf(spin_settle_speed * dur / arc, 0.0, 2.0)
			var weight := smoothstep(0.0, 1.0, t) + slope * t * (1.0 - t) * (1.0 - t)
			spin_yaw = lerpf(spin_settle_from, spin_settle_to, weight)
			if t < 1.0 - 0.0001:
				return
			spin_yaw = spin_settle_to
		spin_settling = false
		# Hold exact N×π for this pose capture so board receives residual.
		spin_pending_rebase = true
		return
	if spin_pending_rebase:
		spin_pending_rebase = false
		spin_settle_speed = 0.0
		commit_spin_land_snap()


## After spun land snap: rebase spin_yaw to 0 without unwinding the trick,
## preserving the landed orientation of both rider and board.
func commit_spin_land_snap() -> void:
	spin_takeoff_facing = facing
	visual_facing = facing
	facing_yaw = 0.0
	# Even a net zero turn can finish switch after returning down a pipe.
	spin_handoff = true
	spin_yaw = 0.0
	air_turn_direction = 0
	board_align_to_facing = false


func _clear_spin_land_settle() -> void:
	spin_settling = false
	spin_settle_from = 0.0
	spin_settle_to = 0.0
	spin_settle_elapsed = 0.0
	spin_pending_rebase = false
	spin_land_momentum_x = 0.0
	spin_settle_speed = 0.0


## Facing after `n` half-turns (π) from takeoff. Odd n flips l↔r.
static func facing_after_half_turns(takeoff: String, half_turns: int) -> String:
	var base := "r" if takeoff == "r" else "l"
	if (abs(half_turns) % 2) == 1:
		return "l" if base == "r" else "r"
	return base


## Live/snapped facing from continuous spin_yaw vs bout takeoff.
func facing_from_spin_yaw() -> String:
	var n := int(floor((absf(spin_yaw) + 0.000001) / PI))
	return facing_after_half_turns(spin_takeoff_facing, n)


func is_falling() -> bool:
	return falling


func clear_fall() -> void:
	falling = false
	fall_elapsed = 0.0
	fall_lean_sign = 1.0
	fall_lean_locked = false
	fall_start_vx = 0.0
	fall_start_vy = 0.0
	request_fall = false
	fall_eject_pipe_id = ""
	clear_fall_planes()


func stamp_fall_planes(
	support_point: Vector3, support_normal: Vector3,
	impact_point: Vector3 = Vector3.ZERO, impact_normal: Vector3 = Vector3.ZERO
) -> void:
	fall_support_point = support_point
	fall_support_normal = support_normal.normalized()
	if fall_support_normal.length_squared() < 0.0001:
		fall_support_normal = Vector3(0.0, 0.0, 1.0)
	fall_impact_point = impact_point
	fall_impact_normal = impact_normal.normalized()
	fall_has_impact_plane = fall_impact_normal.length_squared() >= 0.0001


func clear_fall_planes() -> void:
	fall_support_point = Vector3.ZERO
	fall_support_normal = Vector3(0.0, 0.0, 1.0)
	fall_impact_point = Vector3.ZERO
	fall_impact_normal = Vector3.ZERO
	fall_has_impact_plane = false


## Full restore data. One-shot presenter acknowledgements are excluded only from
## gameplay identity: consuming them must not change a replay checkpoint.
const SNAPSHOT_FIELDS := [
	"mode",
	"surface_id",
	"u",
	"v",
	"tangent_velocity",
	"position",
	"velocity",
	"facing",
	"visual_facing",
	"facing_yaw",
	"hang_edge_id",
	"hang_launch_edge_id",
	"hang_launch_along",
	"air_peak_height",
	"air_launch_surface_id",
	"ollie_in_flight",
	"quarter_speed",
	"free_air_upright",
	"hang_apex_facing_done",
	"hang_apex_timer",
	"hang_apex_from_yaw",
	"hang_apex_to_yaw",
	"alive",
	"tick",
	"last_reject",
	"falling",
	"fall_elapsed",
	"fall_lean_sign",
	"fall_lean_locked",
	"fall_start_vx",
	"fall_start_vy",
	"request_fall",
	"fall_eject_pipe_id",
	"fall_support_point",
	"fall_support_normal",
	"fall_impact_point",
	"fall_impact_normal",
	"fall_has_impact_plane",
	"spin_yaw",
	"air_turn_direction",
	"spin_takeoff_facing",
	"spin_handoff",
	"board_align_to_facing",
	"spin_settling",
	"spin_settle_from",
	"spin_settle_to",
	"spin_settle_elapsed",
	"spin_settle_speed",
	"spin_pending_rebase",
	"spin_land_momentum_x",
	"grind_kind",
	"grind_rail_id",
	"grind_along",
	"grind_balance",
	"grind_remount_cooldown",
	"wall_exit_id",
] + WALL_FIELDS
const PRESENTATION_LATCHES := ["spin_handoff", "board_align_to_facing"]


func to_dict() -> Dictionary:
	var out := SimSnapshot.fields(self, SNAPSHOT_FIELDS)
	out["maneuver"] = maneuver.to_dict() if maneuver != null else null
	return out


static func from_dict(data: Dictionary) -> SimState:
	var restored := SimState.new()
	SimSnapshot.restore_fields(restored, data, SNAPSHOT_FIELDS)
	if data.get("maneuver") != null:
		restored.maneuver = ManeuverPlan.from_dict(data.maneuver)
	return restored


func gameplay_dict() -> Dictionary:
	var out := to_dict()
	for key in PRESENTATION_LATCHES:
		out.erase(key)
	# Diagnostic text does not drive a future gameplay decision.
	out.erase("last_reject")
	return out


func state_hash() -> String:
	return SimSnapshot.digest({"version": SimSnapshot.VERSION, "state": gameplay_dict()})
