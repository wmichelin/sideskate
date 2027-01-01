extends RefCounted
## Ride the shipped center lines with the same inputs as a player.

func cases() -> Array:
	return ["separate_lines", "new_york_combo", "districts", "endless_alley", "harbor_grind", "lava_jumps", "linked_spines", "halfpipe_coast"]


func run() -> bool:
	return separate_lines() and new_york_combo() and districts() and endless_alley() and harbor_grind() and lava_jumps() and linked_spines() and halfpipe_coast()


func _park(path: String) -> PlayerSim:
	var sim := PlayerSim.new()
	return sim if sim.setup_from_text(FileAccess.get_file_as_string(path)) else null


func harbor_grind() -> bool:
	var sim := _park("res://tests/levels/legacy/harbor_yard.ssk")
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
	var sim := _park("res://tests/levels/legacy/lava_loop.ssk")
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
	return _cross_bowls(GameSession.PARK_LEVEL) and _cross_bowls("res://tests/levels/legacy/moonlit_bowls.ssk")


func _cross_bowls(path: String) -> bool:
	var sim := _park(path)
	if sim == null:
		return false
	var landings := {}
	var target := ""
	for tick in 650:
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


func halfpipe_coast() -> bool:
	# A short push in either direction should sustain alternating air-outs,
	# including when the skater changes depth in the air.
	for direction in [-1, 1]:
		var sim := _park("res://tests/levels/legacy/dawn_halfpipe.ssk")
		if sim == null or sim.goals == null:
			return false
		var returns := 0
		var side: int = direction
		for tick in 420:
			var was_hanging := sim.state.is_hanging()
			var stick := Vector2(direction if tick < 20 else 0, side if was_hanging else 0)
			sim.set_input(stick, false, false)
			sim.tick()
			var state := sim.state
			if state.falling or not state.alive or sim.goals.medals != 0:
				return false
			if was_hanging and state.is_grounded():
				if not sim.model.pipes.has(state.surface_id) or state.tangent_velocity.x >= 0.0 \
						or signf(state.position.x - sim.model.width * 0.5) != side:
					return false
				returns += 1
				side = -side
		if returns < 5:
			return false
	return true


func districts() -> bool:
	for file in ["school_yard", "shopping_mall", "skate_park", "mexico", "new_york"]:
		var sim := _park("res://levels/" + file + ".ssk")
		if sim == null or sim.school != null or sim.goals == null:
			return false
		# Ride the central line from spawn into its first obstacle.
		var reached := false
		for tick in 140:
			var rail: bool = file in ["school_yard", "new_york"]
			sim.set_input(Vector2.RIGHT, false, false, rail and tick < 20,
					rail and tick == 20, false, false, rail and tick > 20)
			sim.tick()
			if sim.state.falling or not sim.state.alive:
				return false
			if sim.state.is_grinding() or sim.model.ramps.has(sim.state.surface_id) or (file == "skate_park" and sim.model.pipes.has(sim.state.surface_id)):
				reached = true
				break
		if not reached:
			return false
	return true


func endless_alley() -> bool:
	var sim := _park("res://levels/endless_alley.ssk")
	if sim == null or sim.school != null or sim.goals == null or sim.model.wrap_x <= 0:
		return false
	var crossed := false
	for tick in 360:
		sim.set_input(Vector2.RIGHT if tick < 22 else Vector2.UP, false, false, true)
		sim.tick()
		if sim.wrap_shift_x != 0:
			crossed = sim.state.is_grinding()
			break
	if not crossed:
		return false
	for tick in 90:
		sim.set_input(Vector2.DOWN, false, false, false, tick == 0)
		sim.tick()
		if sim.state.is_grounded():
			break
	return sim.goals.medals & 1 != 0 and sim.tricks.score > 0


func separate_lines() -> bool:
	# Even when the camera lines up two lanes, their bars must read separately.
	for path in GameSession.PARKS:
		var model := _park(path).model
		# The bowl has oriented rails at different angles. Measure their
		# actual separation instead of comparing overlapping X projections.
		for rail: RailSurface in model.rails.values():
			for other: RailSurface in model.rails.values():
				if rail == other:
					continue
				if model.plaza != null:
					var pair := Geometry3D.get_closest_points_between_segments(rail.at(0), rail.at(rail.span()), other.at(0), other.at(other.span()))
					if pair[0].distance_to(pair[1]) <= 2.0 * RailSurface.CURB_CATCH:
						return false
				elif maxf(rail.x_min, other.x_min) - minf(rail.x_max, other.x_max) < 5 * model.cell_w:
					return false
	return true


func new_york_combo() -> bool:
	var sim := _park(GameSession.NYC_LEVEL)
	var jumped := {}
	for tick in 650:
		var release := false
		for rail: RailSurface in sim.model.rails.values():
			if rail.id not in jumped and sim.state.position.x >= rail.x_min - 270:
				jumped[rail.id] = true
				release = true
		var hold := not release and sim.state.position.x < 107 * sim.model.cell_w
		sim.set_input(Vector2.RIGHT, false, false, hold, release, false, false, hold)
		sim.tick()
		if sim.goals.medals == 7:
			return true
	return false
