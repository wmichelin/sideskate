class_name SteeringInput
extends RefCounted
## Resolve the same movement axes on each physics tick in every park and line.
## Axis Y is positive toward the far side of the park.

const REVERSE_TICKS := 15

var wish := Vector2.ZERO
var spin := 0
var stick_held := false
var turn := 0
var transfer := false
# A held brake becomes one reversal. Keep its destination until the thumb
# returns to center, even when the camera swings around behind the rider.
var _reverse := Vector2.ZERO
var _stopped_ticks := 0
var _steer := 0.0
var _ground_turn := preload("res://scripts/ground_turn_input.gd").new()
# A late press cannot take over from a released transfer hold.
var _transfer_direction := 0.0
var _transfer_shortcut := false


func reset() -> void:
	_ground_turn.reset()
	_reverse = Vector2.ZERO
	_stopped_ticks = 0
	_steer = 0.0
	_transfer_direction = 0.0
	_transfer_shortcut = false


## The rolling frame is shared by the left stick, board and chase camera.
## Preserve the last heading at rest. A spin never changes this vector.
static func travel_direction(sim: PlayerSim, previous: Vector2) -> Vector2:
	var state := sim.state
	if state.falling or not state.alive:
		return previous
	if state.quarter_speed > 0.0:
		var radial := Vector2(state.position.x, state.position.y) - sim.model.plaza.center
		var along := Vector2(state.velocity.x, state.velocity.y)
		return (along + radial.normalized() * state.quarter_speed * (1.0 if state.velocity.z >= 0.0 else -1.0)).normalized()
	if state.is_hanging():
		var edge: TopologyEdge = sim.model.edges.get(state.hang_launch_edge_id)
		if edge != null and sim.model.pipes.has(edge.from_surface_id):
			var sign_x: float = sim.model.pipes[edge.from_surface_id].outward_sign()
			return Vector2(-sign_x if state.velocity.z < 0.0 else sign_x, 0.0)
		return previous
	if state.has_maneuver():
		return Vector2(state.maneuver.travel_sign, 0.0)
	var roll := Vector2(state.velocity.x, state.velocity.y)
	if state.is_grounded() or state.is_wallriding():
		roll = sim.ground.roll_momentum(state)
	elif state.is_grinding():
		roll = sim.grind.momentum(state)
	return roll.normalized() if roll.length() > SimTolerances.FACING_SPEED_EPS else previous


func sample(sim: PlayerSim, axis: Vector2, shortcut := false,
		rear_forward := Vector2.ZERO, ollie_down := false) -> void:
	var rear := rear_forward != Vector2.ZERO
	var raw := axis.limit_length() if rear else axis
	if rear:
		axis = _rear_axis(sim, raw, rear_forward, ollie_down)
	var airborne := sim.state.is_airborne()
	var direction := signf(axis.x) if absf(axis.x) >= 0.5 and absf(axis.x) > absf(axis.y) else 0.0
	if rear and raw.y < 0.5:
		direction = 0.0
	if not airborne:
		_transfer_direction = direction
		_transfer_shortcut = shortcut
	else:
		if direction != _transfer_direction:
			_transfer_direction = 0.0
		_transfer_shortcut = _transfer_shortcut and shortcut
	turn = 0
	if sim.state.is_grounded() and not sim.state.falling:
		turn = _ground_turn.sample(raw, rear)
		# The latch debounces a revert. It must never lock out the next
		# turn just because the thumb is still touching the screen.
		if not rear and _ground_turn.consuming():
			axis = Vector2.ZERO
			_transfer_direction = 0.0
	else:
		_ground_turn.reset()
	var crossing := sim.directional_transfer(_transfer_direction)
	if crossing:
		axis.x = 0.0
	transfer = crossing or _transfer_shortcut
	# Only a hold carried across the lip can trigger a fly-out.
	var carried := sim.state.is_hanging() and signf(sim.last_wish.x) == signf(axis.x) \
			and absf(sim.last_wish.x) > 0.15
	wish = axis
	if airborne and not carried:
		wish.x = 0.0
	stick_held = airborne and sim.state.ollie_in_flight and axis.length_squared() >= 0.15 * 0.15
	var spin_axis := axis.x
	if airborne and sim.state.ollie_in_flight:
		if absf(axis.y) > absf(axis.x):
			spin_axis = -axis.y
		wish.y = 0.0
	if rear:
		# Sample the thumb directly. Even a held turn can spin immediately
		# on takeoff, independent of the ground steering response.
		var dead := 0.17 + 0.16 * absf(raw.y)
		spin = int(signf(raw.x)) if airborne and absf(raw.x) > dead else 0
		stick_held = stick_held and spin != 0
	else:
		spin = int(signf(spin_axis)) if airborne and absf(spin_axis) > 0.25 else 0


## Use the board's rolling frame, never the eased camera or the spinning rider.
## The sim records the resulting park-space sample on each physics tick.
func _rear_axis(sim: PlayerSim, raw: Vector2, forward: Vector2, ollie_down: bool) -> Vector2:
	var state := sim.state
	var grounded := state.is_grounded() and not state.falling
	var moving := state.tangent_velocity.length_squared() > 0.001
	# A sideways thumb often drifts down. Reserve braking for a distinct
	# pull back, with a wider release zone to avoid pumping the brake.
	var braking := _reverse != Vector2.ZERO
	var down := -raw.y
	var threshold := maxf(0.30, absf(raw.x) * 1.2) if not braking else maxf(0.20, absf(raw.x))
	if grounded and down >= threshold:
		_steer = 0.0
		if not braking:
			_reverse = -forward
		if not moving and _stopped_ticks < REVERSE_TICKS:
			_stopped_ticks = _stopped_ticks + 1 if down >= 0.75 else 0
			return Vector2.ZERO
		return _reverse
	_reverse = Vector2.ZERO
	_stopped_ticks = 0

	var push := raw.y if raw.y >= 0.15 else 0.0
	var margin := 0.08 + 0.08 * push
	var amount := clampf((absf(raw.x) - margin) / (0.78 + 0.20 * push - margin), 0.0, 1.0)
	var target := signf(raw.x) * amount * (0.47 + 0.53 * amount) * (1.0 - 0.45 * push)
	if grounded:
		# Build a carve progressively. Release holds the exact heading and
		# a correction takes effect without first unwinding old steering.
		if target == 0.0:
			_steer = 0.0
		elif target * _steer < 0.0:
			_steer = move_toward(_steer, 0.0, 0.5)
		var response := 10.0 if absf(target) > absf(_steer) else 22.0
		_steer = lerpf(_steer, target, 1.0 - exp(-response * SimTolerances.FIXED_DT))
		# At a standstill the last rolling heading still includes depth.
		# Record it in park space so an Ollie restart replays the same way.
		if not moving and (_steer != 0.0 or ollie_down):
			return forward
		target = _steer
	else:
		_steer = 0.0
	return forward * push + Vector2(forward.y, -forward.x) * target
