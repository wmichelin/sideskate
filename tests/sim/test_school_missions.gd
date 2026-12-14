extends RefCounted

const M = preload("res://scripts/sim/school_missions.gd")


func cases() -> Array:
	return ["profile", "rolling", "landings", "transfer", "grab_collection", "manual_combo", "revert", "switch_grinds", "score_goals"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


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
	return ok and p.parks_open() and M.available(p.completed) == (M.GRIND | M.LINK | M.TRANSFER | M.MANUAL | M.REVERT | M.TRIO | M.COMBO | M.SCORE) \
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
	# A diagonal input crosses one lane in 71 ticks at the default depth speed.
	var diagonal := Vector2(1, 1).normalized()
	return _steer(sim, diagonal, 70) == 0 and _steer(sim, diagonal, 1) == M.LANES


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
			if sim.school.events & M.GRAB and sim.school.grabs != 1 << TrickRun.Grab.INDY:
				return false
		if events != expected:
			return false
	return true


func transfer() -> bool:
	var sim := _park()
	_steer(sim, Vector2.DOWN, 210)
	return _steer(sim, Vector2.RIGHT, 200) & M.TRANSFER != 0


func grab_collection() -> bool:
	var path := "user://grabs_test_%d.cfg" % OS.get_process_id()
	var p := ParkProgress.new(path)
	p.completed = M.BASICS
	var ok := p.complete(M.GRAB, 1) == M.GRAB and p.complete(M.GRAB, 1) == 0
	p.pinned = M.TRIO
	ok = ok and p.complete(M.GRAB, 4) == 0 and p.pinned == M.TRIO
	p = ParkProgress.new(path)
	ok = ok and p.grabs == 5 and p.complete(M.GRAB, 2) == M.TRIO
	p = ParkProgress.new(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok and p.completed == (M.BASICS | M.GRAB | M.TRIO) and p.parks_open()


func manual_combo() -> bool:
	if M.manual_combo(["Ollie", "Manual", "Kickflip"]) or M.manual_combo(["Indy", "Manual", "Ollie"]):
		return false
	var sim := _park()
	for i in 18:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
	for jump in 2:
		for i in 85:
			var trick := TrickRun.Kind.KICKFLIP if i == 0 else TrickRun.NONE
			sim.set_input(Vector2.ZERO, false, false, jump == 0 and i > 1, i == 0,
					false, false, false, false, 0, trick)
			sim.tick()
			if sim.school.events & M.MANUAL:
				return jump == 1 and sim.tricks.award > 0 and sim.tricks.parts == ["Kickflip", "Manual", "Kickflip"]
	return false


func revert() -> bool:
	var sim := _park()
	for i in 150:
		_steer(sim, Vector2.LEFT, 1)
		if sim.state.is_hanging():
			break
	var pivot := false
	for i in 100:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
		if sim.school.events & M.REVERT:
			return pivot and sim.tricks.stance == TrickRun.Stance.MANUAL
		pivot = pivot or sim.tricks.stance == TrickRun.Stance.REVERT
	return false


func switch_grinds() -> bool:
	for mode in ["entry", "change", "fall"]:
		var sim := _park()
		var stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w)
		for i in 150:
			sim.set_input(Vector2.RIGHT, false, false, true)
			sim.tick()
			if sim.state.position.x >= stripe:
				break
		var earned := 0
		var mounted := false
		var restored := false
		for i in 165:
			var axis := Vector2.DOWN if mounted and mode != "entry" else Vector2.UP
			sim.set_input(Vector2.ZERO, false, false, i > 0, i == 0, false, false, false, false, 0, TrickRun.NONE, axis)
			sim.tick()
			mounted = mounted or sim.state.is_grinding()
			if sim.school.changed_grind and not restored:
				var snapshot := sim.gameplay_snapshot()
				sim = _park()
				if not sim.restore_snapshot(snapshot):
					return false
				restored = true
			if sim.school.changed_grind and mode == "fall":
				sim.begin_fall()
			if sim.school.events & M.CHANGE and not sim.state.is_grounded():
				return false
			earned |= sim.school.events
		if not mounted or restored != (mode != "entry"):
			return false
		if bool(earned & M.CHANGE) != (mode == "change") or bool(earned & M.GRIND) != (mode != "fall"):
			return false
	return true


func score_goals() -> bool:
	var sim := _park()
	var run := sim.tricks
	var p := ParkProgress.new("")
	p.completed = M.ROLL | M.OLLIE | M.LANES
	if p.complete(M.COMBO | M.SCORE):
		return false
	p.complete(M.FLIP)
	for row in [[1999, 4999, 1999, 0], [2000, 4999, 0, 0], [2000, 4999, 2000, M.COMBO],
			[2000, 5000, 1, M.SCORE], [2000, 5000, 1, 0]]:
		run.best_combo = row[0]
		run.score = row[1]
		run.award = row[2]
		sim.school.observe(sim.model, sim.state, run, sim.state.position, Vector2.ZERO, false, true, false, false)
		if p.complete(sim.school.events) != row[3]:
			return false
	return p.completed == (M.BASICS | M.COMBO | M.SCORE)
