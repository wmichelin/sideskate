extends RefCounted

const M = preload("res://scripts/sim/school_missions.gd")


func cases() -> Array:
	return ["profile", "rolling", "landings", "wall", "endless", "spines", "grab_collection", "rail_chain", "legacy_access", "switch_grinds", "score_goals"]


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
	old.set_value(M.PARK, "missions_v1", M.OLLIE | 128)
	if old.save(path) != OK:
		return false
	var p := ParkProgress.new(path)
	var ok := not p.basics_complete() and p.completed & M.OLLIE and not p.completed & M.WALL
	ok = ok and p.complete(M.CHANGE | M.GRIND) == (M.CHANGE | M.GRIND)
	ok = ok and p.complete(M.FLIP | M.WALL) == (M.FLIP | M.WALL)
	ok = ok and not p.basics_complete() and p.complete(M.ROLL) == M.ROLL
	p = ParkProgress.new(path)
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	return ok and p.basics_complete() and p.completed & M.CHANGE and p.completed & M.WALL \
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
	return _steer(sim, Vector2(1, 1).normalized(), 30) == 0


func landings() -> bool:
	for expected in [M.OLLIE, M.FLIP, M.GRAB | M.OLLIE, M.LINK | M.FLIP | M.GRAB]:
		var sim := _park()
		for i in 18:
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.tick()
		var events := 0
		for i in 90:
			var swipe := TrickRun.NONE
			if expected & M.FLIP and i == 0:
				swipe = TrickRun.Kind.IMPOSSIBLE
			var grab := TrickRun.Grab.INDY if expected & M.GRAB and i > 2 and i < 15 else TrickRun.NONE
			sim.set_input(Vector2.ZERO, false, false, false, i == 0, false, false, false, false, 0, swipe, Vector2.ZERO, grab)
			sim.tick()
			events |= sim.school.events
			if sim.school.events & M.GRAB and sim.school.grabs != 1 << TrickRun.Grab.INDY:
				return false
		if events != expected:
			return false
	return true


func wall() -> bool:
	for pop in [true, false]:
		var sim := _park()
		# Cross the seam halfway up the wall.
		sim.state.position.x += sim.model.wrap_x * 0.5 - 290.0
		sim.state.tangent_velocity.x = 350.0
		var wrapped := false
		var landed := false
		for i in 160:
			sim.set_input(Vector2.DOWN, false, false, pop and i < 58, pop and i == 58)
			sim.tick()
			if sim.wrap_shift_x:
				wrapped = sim.state.is_wallriding()
			if pop and i == 58 and (not sim.state.is_airborne() or sim.state.velocity.z <= 0):
				return false
			if not pop and sim.state.is_airborne() and sim.state.position.z > 0:
				return false
			if sim.school.events & M.WALL:
				landed = sim.state.is_grounded()
		if not wrapped or not landed or sim.state.is_wallriding() or sim.state.falling:
			return false
	return true


func endless() -> bool:
	for direction in [-1, 1]:
		var sim := _park()
		sim.state.tangent_velocity.x = direction * 610.0
		_steer(sim, Vector2.UP, 36)
		if not sim.state.is_grinding():
			return false
		var wraps := 0
		var before := sim.tricks.grind_distance
		var replay := _park()
		if not replay.restore_snapshot(sim.gameplay_snapshot()):
			return false
		for i in 1300:
			sim.tick()
			replay.tick()
			if sim.wrap_shift_x != 0.0:
				wraps += 1
			if not sim.state.is_grinding() or sim.tricks.parts != ["Slappy"]:
				return false
		var travel := sim.tricks.grind_distance - before
		if wraps < 5 or absf(travel - 1300 * absf(sim.state.grind_along) / 60) > 1.0:
			return false
		if sim.gameplay_hash() != replay.gameplay_hash():
			return false
	return true


func spines() -> bool:
	var p := ParkProgress.new("")
	p.complete(M.STREET & ~M.WALL)
	if p.spines_open():
		return false
	p.complete(M.WALL)
	if not p.spines_open():
		return false
	for dir in [-1, 1]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(FileAccess.get_file_as_string(GameSession.SPINE_LEVEL)):
			return false
		var transfers := 0
		var wraps := 0
		var earned := 0
		for i in 960:
			var grab := TrickRun.Grab.INDY if sim.state.is_airborne() else TrickRun.NONE
			sim.set_input(Vector2(dir, 0), true, false, false, false, false, true,
					false, false, 0, TrickRun.NONE, Vector2.ZERO, grab)
			sim.tick()
			earned |= sim.school.events
			if sim.school.events & M.TRANSFER:
				transfers += 1
			if sim.wrap_shift_x != 0:
				wraps += 1
			if sim.state.falling:
				return false
		if transfers < 4 or wraps < 2 or not earned & M.GRAB or sim.school.lesson != M.AIR:
			return false
		# Ordinary air is free to spin even when a transfer has a fixed trajectory.
		sim.setup_from_text(FileAccess.get_file_as_string(GameSession.SPINE_LEVEL))
		for i in 95:
			sim.set_input(Vector2.ZERO, false, false, i < 18, i == 18, false, i > 18 and i < 48)
			sim.tick()
			earned |= sim.school.events
		if not earned & M.SPIN:
			return false
	return true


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
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	return ok and p.completed == (M.BASICS | M.GRAB | M.TRIO) and p.basics_complete()


func legacy_access() -> bool:
	var path := "user://legacy_%d.cfg" % OS.get_process_id()
	var old := ConfigFile.new()
	old.set_value(M.PARK, "missions_v1", M.LEGACY_BASICS | 1024 | 2048)
	if old.save(path) != OK:
		return false
	var p := ParkProgress.new(path)
	p.complete(M.GRIND)
	p = ParkProgress.new(path)
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	return p.basics_complete() and not p.spines_open() and not p.completed & (M.CHAIN | M.WALL)


func rail_chain() -> bool:
	var run := TrickRun.new()
	run.parts = ["Grind", "Manual", "Grind"]
	run.rails = ["a", "a"]
	if M.rail_chain(run):
		return false
	run.rails = ["a", "b"]
	run.parts = ["Manual", "Grind", "Grind"]
	if M.rail_chain(run):
		return false
	for dir in [1, -1]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(FileAccess.get_file_as_string(GameSession.RAILS_LEVEL)):
			return false
		var release := -20
		var pops := 0
		var wrapped := false
		for i in 900:
			if sim.state.is_grounded() and pops < 2:
				for rail: RailSurface in sim.model.rails.values():
					var dx := rail.x_min - sim.state.position.x if dir == 1 else sim.state.position.x - rail.x_max
					if dx > 0 and dx <= 3.6 * sim.model.cell_w:
						release = i
						pops += 1
			if pops == 2 and sim.state.is_grinding():
				var current := sim.model.get_rail(sim.state.grind_rail_id)
				var end := current.x_max if dir > 0 else current.x_min
				if absf(end - sim.state.position.x) < 250:
					release = i
					pops += 1
			var flip := TrickRun.Kind.KICKFLIP if pops == 3 and i == release else TrickRun.NONE
			sim.set_input(Vector2(dir, 0), false, false, i - release > 3 and pops < 3,
					i == release, false, false, false, false, 0.0, flip)
			sim.tick()
			if sim.wrap_shift_x:
				wrapped = sim.tricks.stance == TrickRun.Stance.MANUAL
			if sim.tricks.award:
				break
			if sim.school.events & M.CHAIN or sim.state.falling:
				return false
		if not wrapped or (sim.school.events & (M.CHAIN | M.EXIT)) != (M.CHAIN | M.EXIT):
			return false
	return true


func switch_grinds() -> bool:
	for mode in ["entry", "change", "fall"]:
		var sim := _park()
		_steer(sim, Vector2.RIGHT, 50)
		_steer(sim, Vector2.UP, 35)
		if not sim.state.is_grinding():
			return false
		var earned := 0
		var mounted := false
		var restored := false
		for i in 165:
			var axis := Vector2.DOWN if mounted and mode != "entry" else Vector2.ZERO
			sim.set_input(Vector2.DOWN, false, false, i < 24, i == 24, false, false, false, false, 0, TrickRun.NONE, axis)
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
	p.completed = M.ROLL | M.OLLIE | M.WALL
	for row in [[1999, 4999, 1999, 0], [2000, 4999, 0, 0], [2000, 4999, 2000, M.COMBO],
			[2000, 5000, 1, M.SCORE], [2000, 5000, 1, 0]]:
		run.best_combo = row[0]
		run.score = row[1]
		run.award = row[2]
		sim.school.observe(sim.model, sim.state, run, sim.state.position, Vector2.ZERO, false, true, false)
		if p.complete(sim.school.events) != row[3]:
			return false
	return p.completed == (M.ROLL | M.OLLIE | M.WALL | M.COMBO | M.SCORE)
