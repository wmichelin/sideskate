extends RefCounted

const FLAT := "res://tests/levels/runtime/flat.ssk"


func cases() -> Array:
	return ["airborne_input_and_replay", "spin_bonus", "weak_pop_and_fall", "early_contact", "timing_window"]


func run() -> bool:
	for test in cases():
		if not call(test):
			return false
	return true


func _session() -> PlayerSim:
	var sim := PlayerSim.new()
	sim.setup_from_path(FLAT)
	sim.ollie_accel = 0.0
	return sim


func _flip(sim: PlayerSim, depth := 0.0) -> void:
	sim.set_input(Vector2(0, depth), false, false, false, false, false, false, false, true)
	sim.tick()


func _jump(sim: PlayerSim, ticks := 16) -> void:
	for i in ticks:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
	sim.set_input(Vector2.ZERO, false, false, false, true)
	sim.tick()


func _finish(sim: PlayerSim, spin_ticks := 0) -> void:
	for i in 65:
		sim.set_input(Vector2.ZERO, false, false, false, false, false, i < spin_ticks)
		sim.tick()


func airborne_input_and_replay() -> bool:
	var sim := _session()
	if not sim.start_recording():
		return false
	var total := 0
	for kind in TrickRun.Kind.values():
		_jump(sim)
		for i in 9:
			sim.tick()
		if sim.tricks.active != TrickRun.Kind.OLLIE:
			return false
		if kind != TrickRun.Kind.OLLIE:
			_flip(sim, [0.0, 0.0, 1.0, -1.0][kind])
			_flip(sim) # Cannot overwrite a committed trick.
		if sim.tricks.active != kind or sim.tricks.score != total:
			return false
		var copy := _session()
		if not copy.restore_snapshot(sim.gameplay_snapshot()):
			return false
		_finish(sim)
		_finish(copy)
		total += TrickRun.POINTS[kind]
		if sim.tricks.score != total or sim.tricks.landed != kind or sim.gameplay_hash() != copy.gameplay_hash():
			return false
	var result := SimTrace.replay(sim.stop_recording(), _session())
	return result.ok and result.final_hash == sim.gameplay_hash()


func spin_bonus() -> bool:
	var sim := _session()
	_jump(sim)
	_flip(sim)
	_finish(sim, 24)
	return sim.tricks.half_turns == 1 and sim.tricks.score == 200


func weak_pop_and_fall() -> bool:
	var sim := _session()
	_flip(sim)
	_jump(sim, 1)
	_finish(sim)
	if sim.tricks.score != 0:
		return false
	_jump(sim, 4)
	_flip(sim)
	if sim.tricks.active != TrickRun.Kind.KICKFLIP:
		return false
	sim.begin_fall()
	_finish(sim)
	return sim.tricks.active == TrickRun.NONE and sim.tricks.score == 0


func early_contact() -> bool:
	var sim := _session()
	_jump(sim)
	_flip(sim)
	sim.state.mode = SimState.Mode.GRINDING
	sim.tricks.observe(sim.state, false, 0.0, false, 0.0)
	return sim.tricks.active == TrickRun.NONE and sim.tricks.score == 0


func timing_window() -> bool:
	var sim := _session()
	_flip(sim)
	_jump(sim)
	for i in 22:
		sim.tick()
	if sim.tricks.active != TrickRun.Kind.OLLIE:
		return false
	_flip(sim)
	_finish(sim)
	if sim.tricks.landed != TrickRun.Kind.KICKFLIP:
		return false
	_jump(sim)
	for i in 38:
		sim.tick()
	_flip(sim)
	if not sim.tricks.too_late:
		return false
	_finish(sim)
	return sim.tricks.landed == TrickRun.Kind.OLLIE and sim.tricks.score == 150
