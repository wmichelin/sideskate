extends RefCounted
## Ride the shipped center lines with the same inputs as a player.

func cases() -> Array:
	return ["harbor_grind", "lava_jumps", "linked_spines"]


func run() -> bool:
	return harbor_grind() and lava_jumps() and linked_spines()


func _park(path: String) -> PlayerSim:
	var sim := PlayerSim.new()
	return sim if sim.setup_from_text(FileAccess.get_file_as_string(path)) else null


func harbor_grind() -> bool:
	var sim := _park(GameSession.HARBOR_LEVEL)
	if sim == null:
		return false
	var mounted := false
	for tick in 150:
		var approach := tick < 22
		sim.set_input(Vector2.RIGHT if approach else Vector2.ZERO, false, false,
				approach, tick == 22, false, false, not approach)
		sim.tick()
		if sim.state.falling or not sim.state.alive:
			return false
		if sim.state.is_grinding():
			mounted = true
		if mounted and sim.state.is_grounded():
			return sim.state.tangent_velocity.x > 0
	return false


func lava_jumps() -> bool:
	var sim := _park(GameSession.LAVA_LEVEL)
	if sim == null:
		return false
	var launches := {}
	for tick in 350:
		sim.set_input(Vector2.RIGHT, false, false)
		sim.tick()
		var state := sim.state
		if not state.alive or state.falling:
			return false
		if state.is_airborne() and sim.model.ramps.has(state.air_launch_surface_id):
			launches[state.air_launch_surface_id] = true
		if launches.size() == 3 and state.is_grounded() and sim.model.patches.has(state.surface_id):
			return state.tangent_velocity.x > 0
	return false


func linked_spines() -> bool:
	var sim := _park(GameSession.BOWLS_LEVEL)
	if sim == null:
		return false
	var landings := {}
	var target := ""
	for tick in 350:
		var push := sim.state.is_grounded() and (sim.state.u < 0.70 or sim.state.tangent_velocity.x < 0.0)
		sim.set_input(Vector2.RIGHT if push else Vector2.ZERO, true, tick == 0)
		sim.tick()
		var state := sim.state
		if not state.alive or state.falling:
			return false
		if state.has_maneuver() and state.maneuver.kind == ManeuverPlan.Kind.TRANSFER:
			target = state.maneuver.dest_pipe_id
		if not target.is_empty() and state.is_grounded() and state.surface_id == target:
			landings[target] = true
			target = ""
		if landings.size() == 2 and state.is_grounded() and sim.model.patches.has(state.surface_id):
			return state.tangent_velocity.x > 0
	return false
