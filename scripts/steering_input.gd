class_name SteeringInput
extends RefCounted
## Resolve the same movement axes on each physics tick in every park and line.
## Axis Y is positive toward the far side of the park.

var wish := Vector2.ZERO
var spin := 0
var stick_held := false
var turn := 0
var transfer := false
# A held brake becomes one reversal. Keep its destination until the thumb
# returns to center, even when the camera swings around behind the rider.
var _reverse := Vector2.ZERO
var _stopped_ticks := 0
var _takeoff_steer := 0.0
var _ground_turn := preload("res://scripts/ground_turn_input.gd").new()
# A late press cannot take over from a released transfer hold.
var _transfer_direction := 0.0
var _transfer_shortcut := false


func reset() -> void:
	_ground_turn.reset()
	_reverse = Vector2.ZERO
	_stopped_ticks = 0
	_takeoff_steer = 0.0
	_transfer_direction = 0.0
	_transfer_shortcut = false


## The rolling frame is shared by the left stick, board and chase camera.
## Preserve the last heading at rest. A spin never changes this vector.
static func travel_direction(sim: PlayerSim, previous: Vector2) -> Vector2:
	var state := sim.state
	if state.falling or not state.alive:
		return previous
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
		roll = Vector2(state.grind_along, 0.0)
	return roll.normalized() if roll.length() > SimTolerances.FACING_SPEED_EPS else previous


func sample(sim: PlayerSim, axis: Vector2, shortcut := false, rear_forward := Vector2.ZERO) -> void:
	var raw := axis
	if rear_forward != Vector2.ZERO:
		axis = _rear_axis(sim, raw, rear_forward)
	var airborne := sim.state.is_airborne()
	var direction := signf(axis.x) if absf(axis.x) >= 0.5 and absf(axis.x) > absf(axis.y) else 0.0
	if rear_forward != Vector2.ZERO and raw.y < 0.5:
		direction = 0.0
	if not airborne:
		_takeoff_steer = signf(raw.x) if absf(raw.x) > 0.25 else 0.0
		_transfer_direction = direction
		_transfer_shortcut = shortcut
	else:
		if direction != _transfer_direction:
			_transfer_direction = 0.0
		_transfer_shortcut = _transfer_shortcut and shortcut
	turn = 0
	if sim.state.is_grounded() and not sim.state.falling:
		turn = _ground_turn.sample(raw)
		if _ground_turn.consuming():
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
	# An ollie carries its launch depth until centered. The dominant axis
	# controls spin, so a diagonal cannot request two opposing turns.
	var spin_axis := axis.x
	stick_held = false
	if airborne and sim.state.ollie_in_flight:
		stick_held = axis.length_squared() >= 0.15 * 0.15
		if absf(axis.y) > absf(axis.x):
			spin_axis = -axis.y
		wish.y = 0.0
	if rear_forward != Vector2.ZERO:
		# A carve held through takeoff is not a new command to spin.
		if absf(raw.x) < 0.18 or raw.x * _takeoff_steer < 0.0:
			_takeoff_steer = 0.0
		spin_axis = raw.x if _takeoff_steer == 0.0 else 0.0
		stick_held = stick_held and absf(raw.x) >= 0.15
	spin = int(signf(spin_axis)) if airborne and absf(spin_axis) > 0.25 else 0


## Map thumb axes into the same rolling frame the chase camera follows.
## Never sample the eased Camera3D transform or the spinning rider.
func _rear_axis(sim: PlayerSim, raw: Vector2, forward: Vector2) -> Vector2:
	var state := sim.state
	var moving := state.tangent_velocity.length_squared() > 0.001
	if raw.y > -0.20 or state.falling:
		_reverse = Vector2.ZERO
		_stopped_ticks = 0
	elif state.is_grounded():
		if _reverse == Vector2.ZERO:
			_reverse = -forward
		# Give the player a short window to stop without reversing.
		if not moving and _stopped_ticks < 9:
			_stopped_ticks += 1
			return Vector2.ZERO
		return _reverse
	var push := raw.y if raw.y >= 0.15 else 0.0
	var amount := clampf((absf(raw.x) - 0.10) / 0.90, 0.0, 1.0)
	var steer := signf(raw.x) * amount * (0.38 + 0.62 * amount)
	if state.is_grounded() and not moving and steer != 0.0:
		return forward
	return forward * push + Vector2(forward.y, -forward.x) * steer
