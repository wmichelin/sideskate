extends RefCounted
## Full approaches from the authored spawns, using the park's normal control law.

const L = preload("res://scripts/sim/skate_lesson.gd")
const FLIP := TrickRun.Kind.HEELFLIP
var sim: PlayerSim
var lesson: SkateLesson
var stick: SteeringInput
var heading: Vector2


func cases() -> Array:
	return ["ride", "air", "balance", "grinds", "lines", "transitions", "retry", "forgiving_windows"]


func run() -> bool:
	for test in cases():
		if not call(test):
			return false
	return true


func _open(id: int) -> void:
	var path := L.path_for(id)
	var spec := LevelLoader.parse_text(FileAccess.get_file_as_string(path))
	var model := IdlCompiler.compile_spec(spec)
	sim = PlayerSim.new()
	sim.setup_from_model(model)
	lesson = L.new(id, model)
	stick = SteeringInput.new()
	heading = Vector2.RIGHT


func _step(axis := Vector2.ZERO, hold := false, lift := false, flick := TrickRun.NONE,
		tweak := Vector2.ZERO, grab := TrickRun.NONE) -> void:
	stick.sample(sim, axis, false, heading, hold)
	sim.set_input(stick.wish, stick.transfer, false, hold, lift, stick.spin < 0, stick.spin > 0,
			false, false, 0.0, flick, tweak, grab, stick.turn, -tweak.y, stick.stick_held, true)
	lesson.step(sim)
	sim.ollie_just_popped = false
	heading = SteeringInput.travel_direction(sim, heading)


func _ride(id: int, valid := true, lift := 56) -> bool:
	_open(id)
	# Raw steering has positive Y for forward. Tweak uses screen coordinates.
	var forward := Vector2(0, 1)
	for t in 490:
		if lesson.result != L.Result.RIDING:
			break
		if not valid:
			# A plain jump clears the curb but cannot earn a flip, grab, spin,
			# balance or slide. Ride past the takeoff on the straight Ollie.
			var pop := id not in [L.BRAKE, L.CARVE, L.OLLIE, L.FIFTY, L.CHAIN, L.WALL,
				L.QUARTER, L.SPINE, L.FLY_OUT, L.ACID]
			if id in [L.CHANGE, L.EXIT]:
				pop = false
			var miss_at := 24 if id == L.SLAPPY else lift
			var axis := Vector2.ZERO
			if id == L.QUARTER:
				axis = Vector2.RIGHT
			elif id == L.REVERT:
				axis = forward
			_step(axis, t < miss_at if pop else id != L.REVERT, pop and t == miss_at)
			continue
		match id:
			L.BRAKE:
				_step(forward if t < lift else -forward)
			L.CARVE:
				_step(forward if t < 18 else Vector2.RIGHT if t >= 25 and t < 38 else Vector2.ZERO)
			L.SLAPPY:
				_step(forward)
			L.CHANGE:
				_step(Vector2.ZERO, true, false, TrickRun.NONE, Vector2.UP if t >= 80 else Vector2.ZERO)
			L.EXIT:
				_step(Vector2.ZERO, t < 111, t == 111, FLIP if t == 111 else TrickRun.NONE)
			L.CHAIN:
				_step(Vector2.ZERO, t < lift or (t >= 148 and t < 211), t == lift or t == 211)
			L.WALL:
				_step(Vector2.RIGHT if t >= 110 and t < 129 else Vector2.ZERO, true)
			L.QUARTER, L.REVERT:
				_step(forward if id == L.QUARTER else Vector2.ZERO, id == L.REVERT)
			L.SPINE, L.FLY_OUT:
				_step(forward)
			L.ACID:
				_step(forward, t < lift, t == lift)
			_:
				_jump(id, t, lift)
	var expected := L.Result.LANDED if valid else L.Result.MISSED
	if lesson.result != expected:
		print("Unexpected ", L.NAMES[id], " valid=", valid, " at ", lesson.elapsed,
				" ", lesson.result, " ", lesson.reason, " ", sim.tricks.parts, " ", sim.state.position)
		return false
	return true


func _jump(id: int, t: int, lift: int) -> void:
	var axis := Vector2.ZERO
	if id in [L.SPIN, L.SWITCH_FLIP, L.SLIDE] and t >= lift + 4 and t < lift + (16 if id == L.SLIDE else 24):
		axis = Vector2.RIGHT
	if id == L.PIVOT and t >= 125 and t <= 138:
		axis = Vector2.RIGHT.rotated(PI * (t - 125) / 13.0)
	var hold := t < lift
	var release := t == lift
	var flick := FLIP if release and id in [L.FLIP, L.FLIP_GRAB, L.LINK] else TrickRun.NONE
	var tweak := Vector2.ZERO
	if id in [L.MANUAL, L.NOSE, L.PIVOT, L.LINK] and t >= lift + 20:
		hold = true
		if id == L.NOSE:
			tweak = Vector2.UP
	if id in [L.SWITCH_FLIP, L.LINK] and t >= lift + 65:
		hold = t < lift + 90
		release = t == lift + 90
		flick = FLIP if release else TrickRun.NONE
	var grab := (t == lift + 28 and id in [L.GRAB, L.FLIP_GRAB]) or (id == L.NOSE and hold and t > lift)
	_step(axis, hold, release, flick, tweak, TrickRun.Grab.NOSEGRAB if grab else TrickRun.NONE)


func _check_group(first: int) -> bool:
	var ok := true
	for id in range(first, first + 4):
		ok = _ride(id) and ok
		ok = _ride(id, false) and ok
	return ok


func ride() -> bool:
	return _check_group(L.BRAKE)


func air() -> bool:
	return _check_group(L.GRAB)


func balance() -> bool:
	return _check_group(L.MANUAL)


func grinds() -> bool:
	return _check_group(L.SLAPPY)


func lines() -> bool:
	return _check_group(L.EXIT)


func transitions() -> bool:
	return _check_group(L.REVERT)


func retry() -> bool:
	_open(L.FLIP)
	for tick in 610:
		_step()
	if lesson.result != L.Result.RIDING or lesson.elapsed != 0:
		return false
	if not _ride(L.FLIP, false) or lesson.reason.is_empty():
		return false
	for tick in L.RETRY_TICKS - 1:
		if lesson.retry_due():
			return false
	return lesson.retry_due() and _ride(L.FLIP) and not lesson.retry_due()


func forgiving_windows() -> bool:
	for id in [L.OLLIE, L.FLIP, L.GRAB, L.SPIN, L.MANUAL, L.NOSE, L.FIFTY, L.ACID]:
		for lift in ([57, 64, 70] if id == L.ACID else [46, 55, 67]):
			if not _ride(id, true, lift):
				return false
	return _ride(L.BRAKE, true, 40) and _ride(L.BRAKE, true, 80)
