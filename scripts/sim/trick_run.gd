class_name TrickRun
extends RefCounted
## A supported pop starts an ollie. A fresh airborne flip press can upgrade
## it once. Trick timing never changes the trajectory or contact solver.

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


func observe(state: SimState, popped: bool, contact_yaw: float, flip: bool, depth: float) -> void:
	award = 0
	too_late = false
	if state.falling or not state.alive or state.is_hanging() or state.has_maneuver():
		cancel()
		return
	if popped and state.is_airborne() and state.velocity.z >= MIN_SNAP_SPEED:
		launch_speed = state.velocity.z
		active = Kind.OLLIE
	if active == NONE:
		return
	if not state.is_airborne():
		_land(state, contact_yaw)
		return
	var speed := state.velocity.z
	var arc := clampf(0.5 * (1.0 - speed / launch_speed), 0.0, 1.0)
	if flip and active == Kind.OLLIE:
		_try_flip(speed, depth)
	if active == Kind.OLLIE:
		progress = arc
	else:
		# Join the flick after the nose has risen. Retain the rear-foot catch
		# even when the player requests the flip close to the apex.
		var start := minf(0.18, 0.5 * (1.0 - flip_speed / launch_speed))
		var remaining := clampf((speed + launch_speed) / (flip_speed + launch_speed), 0.0, 1.0)
		progress = lerpf(1.0, start, remaining)


func can_flip(speed: float, compound := false) -> bool:
	# Estimate time back to takeoff height. Higher terrain can interrupt
	# the trick early, in which case the catch gate still applies.
	var required := MIN_COMPOUND_TIME if compound else MIN_FLIP_TIME
	return active == Kind.OLLIE and speed + launch_speed > absf(SimTolerances.GRAVITY) * required


func _try_flip(speed: float, depth: float) -> void:
	var compound := absf(depth) > 0.5
	if not can_flip(speed, compound):
		too_late = true
		return
	flip_speed = speed
	active = Kind.KICKFLIP
	if compound:
		active = Kind.TRE_FLIP if depth > 0 else Kind.DOUBLE_KICKFLIP


func _land(state: SimState, contact_yaw: float) -> void:
	var caught := progress >= CATCH and state.surface_id != "__void_floor__"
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
