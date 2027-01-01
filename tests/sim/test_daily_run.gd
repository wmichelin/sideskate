extends RefCounted

const FLAT := "ssk 2\nname daily_probe\n---\nlayer 0\nheight 0\n" + \
		"=========@====================================================================================\n"
const DAY := 20754


func cases() -> Array:
	return ["starts_on_input", "final_landing", "compact_replay", "carving_replay", "reject_bad_data", "trace_compatibility"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _sim() -> PlayerSim:
	var sim := PlayerSim.new()
	sim.setup_from_text(FLAT)
	sim.daily_elapsed = 0
	return sim


func starts_on_input() -> bool:
	var sim := _sim()
	var run := DailyRun.new(DAY)
	var start := sim.gameplay_hash()
	for i in 30:
		run.step(sim)
	if sim.gameplay_hash() != start or sim.daily_elapsed != 0:
		return false
	sim.set_input(Vector2.RIGHT, false, false)
	run.step(sim)
	if sim.daily_elapsed != 1:
		return false
	sim.begin_fall()
	for i in 145:
		sim.set_input(Vector2.ZERO, false, false)
		run.step(sim)
	if sim.daily_elapsed != 146 or sim.state.falling:
		return false
	for i in DailyRun.DURATION:
		run.step(sim)
	var last := sim.gameplay_hash()
	sim.tick()
	if sim.daily_elapsed != DailyRun.DURATION or sim.gameplay_hash() != last or not run.finished(sim):
		return false
	sim = _sim()
	sim.set_input(Vector2.ZERO, false, false, false, true, false, false, false, false, 0.0,
			TrickRun.Kind.KICKFLIP)
	sim.tick()
	return sim.daily_elapsed == 1 and sim.state.is_airborne()


func _line(sim: PlayerSim, run: DailyRun, offset := 0, carving := false) -> String:
	for i in 80:
		var swipe := TrickRun.Kind.KICKFLIP if i == 17 else TrickRun.NONE
		var grab := TrickRun.Grab.INDY if i == 29 else TrickRun.NONE
		var charging := i < 17
		var axis := Vector2(0.75, -0.125) if charging else Vector2.ZERO
		sim.set_input(axis, i < 3, i == 0, charging, i == 17, i > 19 and i < 38,
				i == 43, false, false, 0.0, swipe, Vector2(0.25, 0.375), grab,
				-1 if i == 18 else 0, -0.25, i < 27, carving)
		run.step(sim)
		if sim.daily_elapsed != offset + i + 1:
			return ""
		if sim.tricks.award > 0:
			return run.bank_replay(sim)
	return ""


func final_landing() -> bool:
	var sim := _sim()
	_line(sim, DailyRun.new(DAY))
	var offset := DailyRun.DURATION - sim.daily_elapsed
	sim = _sim()
	var run := DailyRun.new(DAY)
	sim.daily_elapsed = offset
	_line(sim, run, offset)
	if not run.finished(sim) or sim.tricks.award <= 0:
		return false
	sim = _sim()
	sim.daily_elapsed = offset + 1
	_line(sim, run, offset + 1)
	return run.finished(sim) and sim.tricks.score == 0 and sim.state.is_airborne()


func compact_replay() -> bool:
	return _round_trip(false)


func carving_replay() -> bool:
	return _round_trip(true)


func _round_trip(carving: bool) -> bool:
	var sim := _sim()
	var data := _line(sim, DailyRun.new(DAY), 0, carving)
	if data.is_empty() or Marshalls.base64_to_raw(data).slice(0, 4).get_string_from_ascii() != ("DS02" if carving else "DS01"):
		return false
	var score := sim.tricks.best_combo
	if score <= 100 or not DailyRun.valid_replay(data, DAY, score):
		return false
	if data.length() != 16 + sim.daily_elapsed * 32:
		return false
	var playback := DailyRun.new(DAY, data)
	var copy := _sim()
	for i in playback.duration:
		copy.set_input(Vector2.LEFT, false, false, true)
		playback.step(copy)
	if playback.invalid or not playback.watching or not playback.finished(copy) or not playback.bank_replay(copy).is_empty():
		return false
	playback.step(copy)
	return copy.carving == carving and sim.gameplay_hash() == copy.gameplay_hash()


func reject_bad_data() -> bool:
	var sim := _sim()
	var data := _line(sim, DailyRun.new(DAY))
	var score := sim.tricks.best_combo
	if DailyRun.valid_replay(data, DAY - 1, score) or DailyRun.valid_replay(data, DAY, score + 1):
		return false
	for bad in [data.substr(1), data + " ", "!".repeat(48), "A".repeat(DailyRun.MAX_LENGTH + 32)]:
		if not DailyRun.new(DAY, bad).invalid:
			return false
	var bytes := Marshalls.base64_to_raw(data)
	for pair in [[0, 0], [3, 51], [8, 0], [32, 128], [33, 1], [33, 16], [34, 10], [35, 3]]:
		var copy := bytes.duplicate()
		if pair[0] == 8:
			copy.encode_u32(8, 0)
		else:
			copy[pair[0]] = pair[1]
		if DailyRun.valid_replay(Marshalls.raw_to_base64(copy), DAY, score):
			return false
	for value in [INF, NAN, -2.0]:
		var copy := bytes.duplicate()
		copy.encode_float(12, value)
		if DailyRun.valid_replay(Marshalls.raw_to_base64(copy), DAY, score):
			return false
	bytes.encode_u32(8, score + 1)
	var forged := DailyRun.new(DAY, Marshalls.raw_to_base64(bytes))
	var target := _sim()
	for i in forged.duration:
		forged.step(target)
	return forged.invalid and target.tricks.best_combo == score


func trace_compatibility() -> bool:
	var sim := _sim()
	if not sim.start_recording() or _line(sim, DailyRun.new(DAY)).is_empty():
		return false
	var recording := sim.stop_recording()
	var target := PlayerSim.new()
	if not recording.error.is_empty() or not target.setup_from_model(sim.model):
		return false
	var replay := SimTrace.replay(recording, target)
	if not replay.ok or replay.final_hash != sim.gameplay_hash():
		return false
	var snapshot := sim.gameplay_snapshot()
	snapshot.sim.daily_elapsed = DailyRun.DURATION + 1
	if target.restore_snapshot(snapshot):
		return false
	snapshot.sim.erase("daily_elapsed")
	return target.restore_snapshot(snapshot) and target.daily_elapsed == -1
