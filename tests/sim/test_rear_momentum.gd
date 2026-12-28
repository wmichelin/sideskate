extends RefCounted
## Rear controls use the whole planar velocity in and out of a combo.

const RAILS := """ssk 2
name Crossing
---
layer 0
height 0
===================================
=====------------------------======
==@================================
=====cccccccccccccccccccccccc======
===================================
"""


func cases() -> Array:
	return ["charge_on_heading", "long_manual", "brake_during_manual", "rail_momentum", "curb_momentum"]


func run() -> bool:
	for name in cases():
		if not call(name):
			return false
	return true


func _step(sim: PlayerSim, axis := Vector2.ZERO, hold := false, pop := false) -> void:
	sim.set_input(axis, false, false, hold, pop)
	sim.carving = true
	if pop:
		sim.swipe_kind = TrickRun.Kind.KICKFLIP
	sim.tick()


func _floor() -> String:
	var row := "=".repeat(160) + "\n"
	return "ssk 2\nname Roll\n---\nlayer 0\nheight 0\n" \
			+ row.repeat(6) + "==========@" + row.substr(11) + row.repeat(6)


func charge_on_heading() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()):
		return false
	var origin := sim.state.position
	for i in 8:
		var forward := Vector2.RIGHT.rotated(i * PI / 4.0)
		var speeds := []
		for hold in [false, true]:
			sim.state.position = origin
			sim.state.tangent_velocity = forward * 175.0
			_step(sim, Vector2.ZERO, hold)
			var v := sim.state.tangent_velocity
			if v.normalized().dot(forward) < 0.9999:
				return false
			speeds.append(v.length())
		if not is_equal_approx(speeds[1] - speeds[0], sim.ollie_accel * SimTolerances.FIXED_DT):
			return false
		_step(sim, -forward, true)
		if sim.state.tangent_velocity.length() >= speeds[1]:
			return false
	return true


func _into_manual() -> PlayerSim:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()):
		return null
	for i in 22:
		_step(sim, Vector2.RIGHT, true)
	_step(sim, Vector2.ZERO, false, true)
	for i in 65:
		_step(sim, Vector2.ZERO, true)
		if sim.state.is_grounded():
			return sim if sim.tricks.stance == TrickRun.Stance.MANUAL else null
	return null


func long_manual() -> bool:
	var sim := _into_manual()
	if sim == null:
		return false
	for i in 240:
		_step(sim, Vector2.ZERO, true)
	if sim.tricks.stance != TrickRun.Stance.MANUAL or sim.tricks.score != 0 \
			or sim.state.tangent_velocity.x < 0.95 * sim.max_speed:
		return false
	_step(sim, Vector2.ZERO, false, true)
	if not sim.state.is_airborne() or sim.state.velocity.x < 0.95 * sim.max_speed:
		return false
	for i in 60:
		_step(sim)
		if sim.state.is_grounded():
			return sim.tricks.parts == ["Kickflip", "Manual", "Kickflip"] and sim.tricks.award > 0
	return false


func brake_during_manual() -> bool:
	var sim := _into_manual()
	if sim == null:
		return false
	for i in 45:
		_step(sim, Vector2.LEFT, true)
	return sim.state.tangent_velocity == Vector2.ZERO and sim.tricks.stance == TrickRun.Stance.RIDE \
			and sim.tricks.score > 0


func rail_momentum() -> bool:
	for direction in [-1.0, 1.0]:
		for assisted in [false, true]:
			var sim := PlayerSim.new()
			if not sim.setup_from_text(RAILS):
				return false
			var rail: RailSurface = sim.model.rails.values()[0]
			var state := sim.state
			state.mode = SimState.Mode.AIRBORNE
			state.surface_id = ""
			state.position = Vector3((rail.x_min + rail.x_max) / 2, rail.z, rail.top_height + 1.0)
			state.velocity = Vector3(direction * 300.0, 400.0, -180.0)
			_step(sim, Vector2.ZERO, assisted)
			if not state.is_grinding() or not is_equal_approx(state.grind_along * direction, 500.0):
				return false
			for i in 15:
				_step(sim, Vector2.ZERO, true)
			var speed := state.grind_along
			if speed * direction < 560.0 or speed * direction > sim.max_speed:
				return false
			_step(sim, Vector2.ZERO, false, true)
			if not state.is_airborne() or not is_equal_approx(state.velocity.x, speed):
				return false
	return true


func curb_momentum() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(RAILS):
		return false
	var rail: RailSurface = sim.model.rails.values()[1]
	var state := sim.state
	state.position = Vector3(rail.x_min + 60.0, rail.z, 0)
	var previous := state.position - Vector3(5, 16, 0)
	state.tangent_velocity = Vector2(40, 500)
	sim.grind.try_slappy(state, previous, Vector2.ZERO, true)
	if state.is_grinding():
		return false
	state.tangent_velocity = Vector2(-300, 400)
	sim.grind.try_slappy(state, previous, Vector2.ZERO, true)
	return state.is_grinding() and state.grind_along == -500.0
