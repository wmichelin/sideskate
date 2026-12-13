extends RefCounted

const M = preload("res://scripts/sim/school_missions.gd")


func cases() -> Array:
	return ["profile", "rolling", "landings", "transfer"]


func run() -> bool:
	return profile() and rolling() and landings() and transfer()


func profile() -> bool:
	var path := "user://school_test_%d.cfg" % OS.get_process_id()
	var old := ConfigFile.new()
	old.set_value(ParkGoals.SUNSET, "medals", 7)
	old.set_value(ParkGoals.SUNSET, "score", 3460)
	old.set_value(ParkGoals.SUNSET, "combo", 1680)
	if old.save(path) != OK:
		return false
	var p := ParkProgress.new(path)
	var ok := not p.parks_open() and p.complete(255) == M.ROLL
	ok = ok and p.complete(M.OLLIE | M.FLIP) == M.OLLIE
	p = ParkProgress.new(path)
	ok = ok and p.complete(M.FLIP) == M.FLIP and p.complete(M.GRAB | M.LINK) == M.GRAB
	ok = ok and not p.parks_open() and p.complete(M.LANES) == M.LANES
	p = ParkProgress.new(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok and p.parks_open() and M.available(p.completed) == (M.GRIND | M.LINK | M.TRANSFER) \
			and p.record(ParkGoals.SUNSET) == {"medals": 7, "score": 3460, "combo": 1680}


func _park() -> PlayerSim:
	var sim := PlayerSim.new()
	sim.setup_from_text(FileAccess.get_file_as_string(GameSession.RAIL_LEVEL))
	return sim


func _steer(sim: PlayerSim, motion: Vector2, ticks: int) -> int:
	var events := 0
	for i in ticks:
		sim.set_input(motion, motion == Vector2.RIGHT, false)
		sim.tick()
		events |= sim.school.events
	return events


func rolling() -> bool:
	var sim := _park()
	if _steer(sim, Vector2.RIGHT, 28) or _steer(sim, Vector2.ZERO, 8):
		return false
	if _steer(sim, Vector2.LEFT, 33) != M.ROLL:
		return false
	# A diagonal input crosses one lane in 43 ticks at the default depth speed.
	var diagonal := Vector2(1, 1).normalized()
	return _steer(sim, diagonal, 42) == 0 and _steer(sim, diagonal, 1) == M.LANES


func landings() -> bool:
	for expected in [M.OLLIE, M.FLIP, M.GRAB | M.OLLIE, M.LINK | M.FLIP]:
		var sim := _park()
		for i in 18:
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.tick()
		var events := 0
		for i in 90:
			var swipe := TrickRun.NONE
			if expected & M.FLIP and i == 0:
				swipe = TrickRun.Kind.IMPOSSIBLE
			elif expected & M.LINK and i == 13:
				swipe = TrickRun.Kind.HEELFLIP
			var grab := TrickRun.Grab.INDY if expected & M.GRAB and i > 2 and i < 15 else TrickRun.NONE
			sim.set_input(Vector2.ZERO, false, false, false, i == 0, false, false, false, false, 0, swipe, Vector2.ZERO, grab)
			sim.tick()
			events |= sim.school.events
		if events != expected:
			return false
	return true


func transfer() -> bool:
	var sim := _park()
	_steer(sim, Vector2.DOWN, 130)
	return _steer(sim, Vector2.RIGHT, 200) & M.TRANSFER != 0
