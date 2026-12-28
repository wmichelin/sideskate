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
var _reverse := 0.0
var _ground_turn := preload("res://scripts/ground_turn_input.gd").new()
# A late press cannot take over from a released transfer hold.
var _transfer_direction := 0.0
var _transfer_shortcut := false


func reset() -> void:
	_ground_turn.reset()
	_reverse = 0.0
	_transfer_direction = 0.0
	_transfer_shortcut = false


## Signed X travel, independent of both trick rotations and the render clock.
static func travel_sign(sim: PlayerSim, previous: float) -> float:
	var state := sim.state
	if state.falling:
		return previous
	if state.is_hanging() and state.velocity.z < 0.0:
		var edge: TopologyEdge = sim.model.edges.get(state.hang_launch_edge_id)
		if edge != null and sim.model.pipes.has(edge.from_surface_id):
			return -sim.model.pipes[edge.from_surface_id].outward_sign()
	var speed := state.velocity.x
	if state.is_grounded():
		speed = sim.ground.roll_momentum_x(state)
	elif state.is_grinding():
		speed = state.grind_along
	return signf(speed) if absf(speed) > 12.0 else previous


func sample(sim: PlayerSim, axis: Vector2, shortcut := false, rear_sign := 0.0) -> void:
	var across := axis.x
	if rear_sign != 0.0:
		if axis.y >= -0.15:
			_reverse = 0.0
		elif _reverse == 0.0:
			_reverse = -rear_sign
		var roll := axis.y * rear_sign if _reverse == 0.0 else -axis.y * _reverse
		# With +X travel, screen right points toward decreasing park depth.
		axis = Vector2(roll, -across * rear_sign)
	var airborne := sim.state.is_airborne()
	var direction := signf(axis.x) if absf(axis.x) >= 0.5 and absf(axis.x) > absf(axis.y) else 0.0
	if not airborne:
		_transfer_direction = direction
		_transfer_shortcut = shortcut
	else:
		if direction != _transfer_direction:
			_transfer_direction = 0.0
		_transfer_shortcut = _transfer_shortcut and shortcut
	turn = 0
	if sim.state.is_grounded() and not sim.state.falling:
		turn = _ground_turn.sample(axis)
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
	if rear_sign != 0.0:
		# Holding forward through an ollie must never request a spin.
		spin_axis = across
		stick_held = stick_held and absf(across) >= 0.15
	spin = int(signf(spin_axis)) if airborne and absf(spin_axis) > 0.25 else 0
