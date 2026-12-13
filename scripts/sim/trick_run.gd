class_name TrickRun
extends RefCounted
## Flip timing and scoring never change the trajectory or contact solver.

enum Kind { OLLIE, KICKFLIP, TRE_FLIP, DOUBLE_KICKFLIP, HEELFLIP, DOUBLE_HEELFLIP,
	LASER_FLIP, HARD_FLIP_360, INWARD_HEEL_360 }
const NAMES := ["Ollie", "Kickflip", "Tre flip", "Double kickflip", "Heelflip",
	"Double heelflip", "Laser flip", "360 hardflip", "360 inward heel"]
const POINTS := [50, 100, 250, 300, 100, 300, 250, 250, 250]
# Clockwise from up in screen space.
const SWIPES := [Kind.KICKFLIP, Kind.TRE_FLIP, Kind.DOUBLE_KICKFLIP, Kind.HARD_FLIP_360,
	Kind.HEELFLIP, Kind.INWARD_HEEL_360, Kind.DOUBLE_HEELFLIP, Kind.LASER_FLIP]
const SWIPE_DURATION := 0.40
const MIN_SWIPE_AIR := 0.16
const NONE := -1
const MIN_SNAP_SPEED := 280.0
const MIN_FLIP_TIME := 0.29
const MIN_COMPOUND_TIME := 0.42
const CATCH := 0.70 # Rear shoe reaches the bolts at frame 42 of 60.
const FIELDS := ["active", "launch_speed", "flip_speed", "progress", "score",
	"landed", "half_turns", "award", "too_late", "chain", "queued"]

var active := NONE
var launch_speed := 0.0
var flip_speed := 0.0
var progress := 0.0
var score := 0
var landed := NONE
var half_turns := 0
var award := 0
var too_late := false
var chain: Array = []
var queued := NONE


func cancel() -> void:
	chain.clear()
	queued = NONE
	active = NONE
	launch_speed = 0.0
	flip_speed = 0.0
	progress = 0.0
	award = 0
	too_late = false


func observe(state: SimState, popped: bool, contact_yaw: float, flip: bool, flip_direction: float,
		plan: ManeuverPlan = null, swipe := NONE, query: SurfaceQuery = null) -> void:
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
	if popped and (speed >= MIN_SNAP_SPEED or (swipe != NONE and speed > 0.0)):
		launch_speed = speed
		active = Kind.OLLIE
	elif state.is_hanging() or (plan != null and plan.kind == ManeuverPlan.Kind.FLY_OUT):
		# A natural pipe launch opens the flip window without awarding an ollie.
		# Keep the same arc when an air-out continues into a fly-out.
		launch_speed = maxf(launch_speed, speed)
	if swipe != NONE:
		# A ramp peak or ride-off has no ollie or pipe launch stamp.
		if launch_speed == 0.0:
			var impact := _impact_speed(state, query)
			if _has_time(speed, impact):
				launch_speed = impact
		if queued == NONE:
			queued = swipe
	elif flip and launch_speed > 0.0 and active in [NONE, Kind.OLLIE]:
		_try_flip(speed, flip_direction)
	# Keep a fast second swipe until the shoes catch the current rotation.
	if queued != NONE and (active <= Kind.OLLIE or progress >= CATCH):
		if launch_speed > 0.0 and (popped or _has_time(speed, launch_speed)):
			if chain.is_empty() and active > Kind.OLLIE:
				chain.append(active)
			active = queued
			chain.append(active)
			flip_speed = speed
			progress = 0.0
		else:
			too_late = true
		queued = NONE
	if active == NONE:
		return
	var arc := clampf(0.5 * (1.0 - speed / launch_speed), 0.0, 1.0)
	if active == Kind.OLLIE:
		progress = arc
	else:
		# Join the flick after the nose has risen. Retain the rear-foot catch
		# even when the player requests the flip close to the apex.
		var start := minf(0.18, 0.5 * (1.0 - flip_speed / launch_speed))
		if chain.size() > 1:
			# Start from a level catch so the nose rises into the next flick.
			start = 0.0
		var remaining := clampf((speed + launch_speed) / (flip_speed + launch_speed), 0.0, 1.0)
		# A swipe gets its own flick and catch within the jump. Keep the
		# authored full-arc timing for existing keyboard and stick recordings.
		if not chain.is_empty() and SimTolerances.GRAVITY != 0.0:
			var span := minf(flip_speed + launch_speed, SWIPE_DURATION * absf(SimTolerances.GRAVITY))
			remaining = clampf(1.0 - (flip_speed - speed) / span, 0.0, 1.0)
		# Releasing a stored ollie charge after the flick can add height.
		# Keep the board moving through a single rotation.
		progress = maxf(progress, lerpf(1.0, start, remaining))


func can_swipe(state: SimState, query: SurfaceQuery) -> bool:
	if not state.is_airborne() or state.falling or not state.alive or state.has_maneuver():
		return false
	var impact := launch_speed if launch_speed > 0.0 else _impact_speed(state, query)
	return _has_time(state.velocity.z, impact)


static func _has_time(speed: float, impact: float) -> bool:
	return impact > 0.0 and speed + impact > absf(SimTolerances.GRAVITY) * MIN_SWIPE_AIR


static func _impact_speed(state: SimState, query: SurfaceQuery) -> float:
	# Estimate only. The contact solver still decides where the rider lands.
	var p := state.position
	var support := query.top_support(p.x, p.y, p.z) if query != null else {}
	var drop := maxf(0.0, p.z - float(support.get("height", p.z)))
	return sqrt(state.velocity.z ** 2 + 2.0 * absf(SimTolerances.GRAVITY) * drop)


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
	var points: int = POINTS[trick] if caught else 0
	for i in range(chain.size() - 1):
		points += POINTS[chain[i]]
	cancel()
	if caught:
		landed = trick
		half_turns = roundi(absf(contact_yaw) / PI)
		award = points + 100 * half_turns
		score += award


func restore(data: Dictionary) -> bool:
	if data.score < 0 or data.launch_speed < 0 or data.progress < 0 or data.progress > 1:
		return false
	for kind in [data.active, data.landed]:
		if kind < NONE or kind >= NAMES.size():
			return false
	for kind in data.chain:
		if not kind is int or kind not in SWIPES:
			return false
	if data.queued != NONE and data.queued not in SWIPES:
		return false
	if not data.chain.is_empty() and data.chain.back() != data.active:
		return false
	if data.active != NONE and (data.launch_speed <= 0.0 or data.flip_speed <= -data.launch_speed):
		return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	return true
