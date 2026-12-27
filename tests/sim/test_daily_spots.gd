extends RefCounted
## Verify each shipped challenge in calendar order using the production simulation.


func cases() -> Array:
	return ["calendar", "opening_lines", "gold_combos"]


func run() -> bool:
	return calendar() and opening_lines() and gold_combos()


func calendar() -> bool:
	var seen := {}
	for offset in DailySpots.SPOTS.size():
		var day := DailySpots.START_DAY + offset
		var spot := DailySpots.for_day(day)
		if spot.path in seen or spot != DailySpots.for_day(day - DailySpots.SPOTS.size()):
			return false
		seen[spot.path] = true
		if spot.name.length() > 18 or spot.hint.length() > 45 or DailySpots.style_for(spot.name).is_empty():
			return false
		var goals: Array[int] = spot.medals
		if goals.size() != 3 or goals[0] <= 0 or goals[0] >= goals[1] or goals[1] >= goals[2]:
			return false
		if not FileAccess.file_exists(spot.path):
			print("Missing daily spot ", spot.path)
			return false
	return seen.size() >= 7 and DailySpots.style_for(ParkGoals.NYC).is_empty()


func opening_lines() -> bool:
	for offset in DailySpots.SPOTS.size():
		var spot := DailySpots.for_day(DailySpots.START_DAY + offset)
		if not _ride(spot):
			print("Could not ride the opening line at ", spot.name)
			return false
	return true


func _ride(spot: Dictionary) -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(spot.path)):
		return false
	if sim.model.name != spot.name or sim.goals != null or sim.school != null:
		return false
	for patch: SupportPatch in sim.model.patches.values():
		if patch.lethal:
			return false
	var rail_start := false
	for rail: RailSurface in sim.model.rails.values():
		if is_equal_approx(rail.z, sim.model.spawn_z) and rail.x_min < sim.model.spawn_x + 12 * sim.model.cell_w:
			rail_start = not rail.curb
	for tick in 140:
		sim.set_input(Vector2.RIGHT, false, false, rail_start and tick != 20, rail_start and tick == 20)
		sim.tick()
		var state := sim.state
		if state.falling or not state.alive:
			return false
		if state.is_grinding() or sim.model.ramps.has(state.surface_id) or sim.model.pipes.has(state.surface_id):
			return true
	return false


func gold_combos() -> bool:
	# Ride right with transfer held. Kickflip on each charged pop, grab on
	# descent and hold the landing. Let go after four seconds to bank.
	for offset in DailySpots.SPOTS.size():
		var spot := DailySpots.for_day(DailySpots.START_DAY + offset)
		var sim := PlayerSim.new()
		if not sim.setup_from_text(FileAccess.get_file_as_string(spot.path)):
			return false
		var last_pop := 0
		for tick in 360:
			var hold := tick < 240
			var pop := hold and sim.state.has_support() and tick - last_pop >= 20
			if pop:
				last_pop = tick
			var trick := TrickRun.Kind.KICKFLIP if pop else TrickRun.NONE
			var descending := sim.state.is_airborne() and sim.state.velocity.z < 0
			var grab := TrickRun.Grab.INDY if descending else TrickRun.NONE
			sim.set_input(Vector2.RIGHT, true, tick == 0, hold and not pop, pop,
					false, false, false, false, 0.0, trick, Vector2.ZERO, grab)
			sim.tick()
			if sim.state.falling or not sim.state.alive:
				return false
			if sim.tricks.best_combo >= spot.medals[2]:
				break
		if sim.tricks.best_combo < spot.medals[2]:
			print("Could not bank gold at ", spot.name)
			return false
	return true
