class_name TrickRun
extends RefCounted
## An ollie or pipe launch allows one airborne flip. Trick timing never
## changes the trajectory or contact solver.

enum Kind { OLLIE, KICKFLIP, TRE_FLIP, DOUBLE_KICKFLIP }
const NAMES := ["Ollie", "Kickflip", "Tre flip", "Double kickflip"]
const POINTS := [50, 100, 250, 300]
const NONE := -1
const MIN_SNAP_SPEED := 280.0
const MIN_FLIP_TIME := 0.29
const MIN_COMPOUND_TIME := 0.42
const CATCH := 0.70 # Rear shoe reaches the bolts at frame 42 of 60.
const FIELDS := ["active", "launch_speed", "flip_speed", "progress", "score",
	"landed", "half_turns", "award", "too_late"]

var active := NONE
var launch_speed := 0.0
var flip_speed := 0.0
var progress := 0.0
var score := 0
var landed := NONE
var half_turns := 0
var award := 0
var too_late := false


func cancel() -> void:
	active = NONE
	launch_speed = 0.0
	flip_speed = 0.0
	progress = 0.0
	award = 0
	too_late = false


func observe(state: SimState, popped: bool, contact_yaw: float, flip: bool, flip_direction: float,
		plan: ManeuverPlan = null) -> void:
	award = 0
	too_late = false
	if state.falling or not state.alive or (plan != null and plan.kind == ManeuverPlan.Kind.TRANSFER):
		cancel()
		return
	if not state.is_airborne():
		if launch_speed > 0.0:
			_land(state, contact_yaw)
		return
	var speed := state.velocity.z
	if popped and speed >= MIN_SNAP_SPEED:
		launch_speed = speed
		active = Kind.OLLIE
	elif state.is_hanging() or (plan != null and plan.kind == ManeuverPlan.Kind.FLY_OUT):
		# A natural pipe launch opens the flip window without awarding an ollie.
		# Keep the same arc when an air-out continues into a fly-out.
		launch_speed = maxf(launch_speed, speed)
	if flip and launch_speed > 0.0 and active in [NONE, Kind.OLLIE]:
		_try_flip(speed, flip_direction)
	if active == NONE:
		return
	var arc := clampf(0.5 * (1.0 - speed / launch_speed), 0.0, 1.0)
	if active == Kind.OLLIE:
		progress = arc
	else:
		# Join the flick after the nose has risen. Retain the rear-foot catch
		# even when the player requests the flip close to the apex.
		var start := minf(0.18, 0.5 * (1.0 - flip_speed / launch_speed))
		var remaining := clampf((speed + launch_speed) / (flip_speed + launch_speed), 0.0, 1.0)
		# Releasing a stored ollie charge after the flick can add height.
		# Keep the board moving through a single rotation.
		progress = maxf(progress, lerpf(1.0, start, remaining))


func can_flip(speed: float, compound := false) -> bool:
	# Estimate time back to takeoff height. Higher terrain can interrupt
	# the trick early, in which case the catch gate still applies.
	var required := MIN_COMPOUND_TIME if compound else MIN_FLIP_TIME
	return (active in [NONE, Kind.OLLIE] and launch_speed >= MIN_SNAP_SPEED
			and speed + launch_speed > absf(SimTolerances.GRAVITY) * required)


func _try_flip(speed: float, flip_direction: float) -> void:
	var compound := absf(flip_direction) > 0.5
	if not can_flip(speed, compound):
		too_late = true
		return
	flip_speed = speed
	progress = 0.0
	active = Kind.KICKFLIP
	if compound:
		active = Kind.TRE_FLIP if flip_direction > 0 else Kind.DOUBLE_KICKFLIP


func _land(state: SimState, contact_yaw: float) -> void:
	var caught := active != NONE and progress >= CATCH and state.surface_id != "__void_floor__"
	var trick := active
	cancel()
	if caught:
		landed = trick
		half_turns = roundi(absf(contact_yaw) / PI)
		award = POINTS[trick] + 100 * half_turns
		score += award


func restore(data: Dictionary) -> bool:
	if data.score < 0 or data.launch_speed < 0 or data.progress < 0 or data.progress > 1:
		return false
	for kind in [data.active, data.landed]:
		if kind < NONE or kind >= NAMES.size():
			return false
	if data.active != NONE and (data.launch_speed < MIN_SNAP_SPEED or data.flip_speed <= -data.launch_speed):
		return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	return true
