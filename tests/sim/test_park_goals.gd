extends RefCounted


func cases() -> Array:
	return ["lava_route", "distinct_features", "local_records"]


func run() -> bool:
	return lava_route() and distinct_features() and local_records()


func _park(file: String) -> PlayerSim:
	var sim := PlayerSim.new()
	sim.setup_from_text(FileAccess.get_file_as_string("res://tests/levels/legacy/" + file + ".ssk"))
	return sim


func lava_route() -> bool:
	for flip in [true, false]:
		var sim := _park("lava_loop")
		var restored := _park("lava_loop")
		for tick in 300:
			var swipe := TrickRun.Kind.KICKFLIP if flip and sim.state.is_airborne() and sim.tricks.active == -1 else -1
			sim.set_input(Vector2.RIGHT, false, false, false, false, false, false, false, false, NAN, swipe)
			sim.tick()
			if tick == 140 and (not restored.restore_snapshot(sim.gameplay_snapshot()) or restored.gameplay_hash() != sim.gameplay_hash()):
				return false
			if sim.goals.visited.size() == 3:
				break
		if sim.goals.medals != (7 if flip else 5):
			print("Lava medals ", sim.goals.medals, " ", sim.goals.visited, " ", sim.goals.flipped)
			return false
	return true


func distinct_features() -> bool:
	var sim := _park("harbor_yard")
	var run := sim.tricks
	run.award = 1
	run.rails = [sim.model.all_rail_ids()[0], sim.model.all_rail_ids()[0]]
	sim.goals.observe(sim.model, sim.state, run, 0.0, false)
	if sim.goals.medals != 1:
		return false
	run.rails = sim.model.all_rail_ids().slice(1)
	sim.goals.observe(sim.model, sim.state, run, 0.0, false)
	if sim.goals.medals != 7:
		return false
	sim = _park("moonlit_bowls")
	run.transfer_x = [1034.0, 1128.0]
	sim.goals.observe(sim.model, sim.state, run, 0.0, false)
	if sim.goals.medals != 1:
		return false
	run.transfer_x = [2209.0]
	sim.goals.observe(sim.model, sim.state, run, 0.0, false)
	run.transfer_x.clear()
	run.landed = TrickRun.Kind.HEELFLIP
	run.half_turns = 2
	sim.goals.observe(sim.model, sim.state, run, 0.0, false)
	return sim.goals.medals == 7


func local_records() -> bool:
	var sim := _park("sunset")
	var path := "user://test-records-%d.cfg" % OS.get_process_id()
	var profile := ParkProgress.new(path)
	sim.tricks.score = 2700
	sim.tricks.best_combo = 2400
	sim.tricks.award = 2400
	sim.tricks.parts = ["Kickflip"]
	sim.goals.observe(sim.model, sim.state, sim.tricks, 0.0, false)
	var earned := profile.update(sim.model.name, sim.goals, sim.tricks)
	var loaded := ParkProgress.new(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var record := loaded.record(ParkGoals.SUNSET)
	return earned == 5 and loaded.record(ParkGoals.LAVA).score == 0 and record.score == 2700 \
		and record.combo == 2400 and record.medals == 5
