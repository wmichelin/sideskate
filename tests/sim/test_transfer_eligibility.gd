extends RefCounted
## Only a reachable open pipe/wall can own a transfer. Ascents and descents
## use their independently tunable spine and acid distances.

func cases() -> Array:
	return ["cast_boundaries", "legal_destinations"]

func run() -> bool:
	return cast_boundaries() and legal_destinations()

func _approach(features: String, distance_cells: float, vertical_speed: float) -> PlayerSim:
	var row := "=".repeat(20) + features + "=".repeat(4)
	var text := "ssk 2\n---\nlayer 0\nheight 0\n%s\n@%s\n%s\n" % [row, row.substr(1), row]
	var sim := PlayerSim.new()
	if not sim.setup_from_text(text):
		return null
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.state.surface_id = ""
	sim.state.position = Vector3((20.0 - distance_cells) * sim.model.cell_w, sim.model.depth * 0.5, 180.0)
	sim.state.velocity = Vector3(0, 0, vertical_speed)
	sim.state.set_facing_side("r")
	sim.state.note_air_height(sim.state.position.z)
	return sim

func cast_boundaries() -> bool:
	var original_spine := SimTolerances.FACING_COPING_CELLS
	var original_acid := SimTolerances.ACID_COPING_CELLS
	var success := true
	for limits in [[3, 16], [5, 7]]:
		SimTolerances.FACING_COPING_CELLS = limits[0]
		SimTolerances.ACID_COPING_CELLS = limits[1]
		for vertical_speed in [-100.0, 100.0]:
			var limit: int = limits[1] if vertical_speed < 0.0 else limits[0]
			for extra_cell in [0, 1]:
				var sim := _approach("((", limit + extra_cell, vertical_speed)
				if sim == null:
					success = false
					continue
				sim.set_input(Vector2.ZERO, true, true)
				sim.tick()
				if sim.state.has_maneuver() != (extra_cell == 0):
					push_error("Transfer at %d cells, vertical speed %s, ranges %s" % [limit + extra_cell, vertical_speed, limits])
					success = false
	SimTolerances.FACING_COPING_CELLS = original_spine
	SimTolerances.ACID_COPING_CELLS = original_acid
	return success

func legal_destinations() -> bool:
	for features in ["<<", "<<=(("]:
		var sim := _approach(features, 2.0, -100.0)
		if sim == null:
			return false
		sim.set_input(Vector2.ZERO, true, true)
		sim.tick()
		if features == "<<":
			if sim.state.has_maneuver():
				push_error("Ramp-only approach accepted a transfer")
				return false
			continue
		if not sim.state.has_maneuver() or not sim.model.pipes.has(sim.state.maneuver.dest_pipe_id):
			push_error("Nearer ramp hid the reachable pipe")
			return false
		var target: String = sim.state.maneuver.dest_pipe_id
		for tick in 90:
			sim.set_input(Vector2.ZERO, false, false)
			sim.tick()
			if not sim.state.has_maneuver():
				break
		if not sim.state.is_hanging() or sim.model.edges[sim.state.hang_edge_id].from_surface_id != target:
			push_error("Transfer did not re-anchor on its selected pipe")
			return false
	return true
