extends RefCounted

const PRACTICE := "res://tests/levels/sim/rail_line.ssk"


func cases() -> Array:
	return [
		"parallel_lanes", "quarter_pipe_returns", "clean_line_replays_from_rail", "interrupted_line_stays_missed",
		"short_landing_resets_on_next_pop", "direct_landing_replays_into_grind",
		"off_center_landing", "steering_keeps_rail_locked", "early_exit_misses_runout",
		"rolling_past_without_popping", "legacy_recording_preserves_approach_checkpoints",
		"legacy_instant_recovery_allows_second_pop", "snapshot_reason_validation",
		"other_parks_have_no_line_state",
	]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _practice() -> PlayerSim:
	var sim := PlayerSim.new()
	return sim if sim.setup_from_text(FileAccess.get_file_as_string(PRACTICE)) else null


func _tick(sim: PlayerSim, wish := Vector2.ZERO, charge := false, release := false, grind := false) -> void:
	sim.set_input(wish, false, false, charge, release, false, false, grind)
	sim.tick()


func _roll_to_stripe(sim: PlayerSim) -> void:
	var stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w)
	for tick in 240:
		_tick(sim, Vector2.RIGHT, true)
		if sim.state.position.x >= stripe:
			break


func _ride_to_rail(early := false) -> PlayerSim:
	var sim := _practice()
	if sim == null:
		return null
	if early:
		# A slower, earlier takeoff gives sustained steering time on the rail.
		# Start the same short approach ten cells before the rail on the longer flat.
		sim.state.position.x = sim.rail_line.rail.x_min - 9.5 * sim.model.cell_w
		for tick in 15:
			_tick(sim, Vector2.RIGHT, true)
	else:
		_roll_to_stripe(sim)
	for tick in 90:
		_tick(sim, Vector2.ZERO, false, tick == 0, true)
		if sim.state.is_grinding():
			return sim
	return null


func parallel_lanes() -> bool:
	for offset in [-2, -1, 0, 1, 2]:
		var sim := _practice()
		if sim == null or sim.model.rails.size() != 5:
			return false
		var lane_ticks := roundi(3 * sim.model.cell_h / (sim.max_speed_z * SimTolerances.FIXED_DT))
		for i in absi(offset) * lane_ticks:
			_tick(sim, Vector2(0, signi(offset)))
		_roll_to_stripe(sim)
		var caught := false
		var earned := false
		for tick in 190:
			_tick(sim, Vector2.ZERO, false, tick == 0, true)
			if sim.school.events & SchoolMissions.GRIND:
				if not caught or not sim.state.is_grounded():
					return false
				earned = true
			if sim.state.is_grinding():
				caught = true
				if absf(sim.state.position.y - sim.model.spawn_z - offset * 3 * sim.model.cell_h) > 1.0:
					return false
			if sim.rail_line.phase == RailLine.Phase.COMPLETE:
				break
		if not earned or sim.rail_line.phase != RailLine.Phase.COMPLETE:
			return false
	return true


func quarter_pipe_returns() -> bool:
	for direction in [Vector2.LEFT, Vector2.RIGHT]:
		var sim := _practice()
		for i in 10:
			_tick(sim, Vector2.UP)
		var launched := false
		var returned := false
		for i in 620:
			_tick(sim, Vector2.ZERO if launched else direction)
			if not sim.state.alive or sim.state.falling:
				return false
			launched = launched or sim.state.is_hanging()
			if launched and sim.state.is_grounded() and sim.model.patches.has(sim.state.surface_id):
				returned = sim.state.tangent_velocity.x * direction.x < 0.0
				break
		if not returned:
			return false
	return true


func clean_line_replays_from_rail() -> bool:
	var sim := _ride_to_rail()
	if sim == null or sim.rail_line.phase != RailLine.Phase.GRIND or not sim.start_recording():
		return false
	for tick in 160:
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
		if sim.rail_line.phase == RailLine.Phase.COMPLETE:
			break
	var session := sim.stop_recording()
	var replay := PlayerSim.new()
	if not replay.setup_from_model(sim.model) or not SimTrace.replay(session, replay).get("ok", false):
		return false
	return sim.rail_line.phase == RailLine.Phase.COMPLETE and replay.gameplay_hash() == sim.gameplay_hash()


func interrupted_line_stays_missed() -> bool:
	var sim := _ride_to_rail()
	if sim == null:
		return false
	sim.begin_fall()
	for tick in 150:
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
		if sim.school.events & SchoolMissions.GRIND:
			return false
	return sim.rail_line.miss_reason == RailLine.MissReason.INTERRUPTED and not sim.state.falling


func short_landing_resets_on_next_pop() -> bool:
	var sim := _practice()
	if sim == null:
		return false
	_tick(sim, Vector2.ZERO, true)
	_tick(sim, Vector2.ZERO, true)
	for tick in 60:
		_tick(sim, Vector2.ZERO, false, tick == 0)
		if sim.rail_line.phase == RailLine.Phase.MISSED:
			break
	if sim.rail_line.miss_reason != RailLine.MissReason.LANDED_SHORT or not sim.state.is_grounded() \
			or sim.state.position.x >= sim.rail_line.rail.x_min:
		return false
	_tick(sim, Vector2.ZERO, true)
	_tick(sim, Vector2.ZERO, false, true)
	return sim.rail_line.phase == RailLine.Phase.POPPED and sim.rail_line.miss_reason == RailLine.MissReason.NONE


func direct_landing_replays_into_grind() -> bool:
	var sim := _practice()
	if sim == null:
		return false
	_roll_to_stripe(sim)
	for tick in 90:
		_tick(sim, Vector2.ZERO, false, tick == 0)
		if sim.grind.mount_candidate(sim.state) == sim.rail_line.rail.id:
			break
	# Same pre-mount pose with Ollie held must really mount.
	var target := PlayerSim.new()
	if not target.setup_from_model(sim.model) or not target.restore_snapshot(sim.gameplay_snapshot()):
		return false
	_tick(target, Vector2.ZERO, true)
	if target.rail_line.phase != RailLine.Phase.GRIND:
		return false
	_tick(sim)
	if sim.rail_line.miss_reason != RailLine.MissReason.NONE or not sim.start_recording():
		return false
	for tick in 90:
		_tick(sim)
		if sim.rail_line.phase == RailLine.Phase.GRIND:
			break
	var replay := SimTrace.replay(sim.stop_recording(), target)
	return sim.state.is_grinding() and sim.state.grind_rail_id == sim.rail_line.rail.id \
			and sim.rail_line.phase == RailLine.Phase.GRIND and not sim.state.falling \
			and replay.get("ok", false) and target.gameplay_hash() == sim.gameplay_hash()


func off_center_landing() -> bool:
	var sim := _practice()
	if sim == null:
		return false
	_roll_to_stripe(sim)
	_tick(sim, Vector2.UP, true)
	for tick in 90:
		_tick(sim, Vector2.UP if tick < 17 else Vector2.ZERO, false, tick == 0, true)
		if sim.rail_line.phase == RailLine.Phase.MISSED:
			break
	var rail := sim.rail_line.rail
	return sim.rail_line.miss_reason == RailLine.MissReason.MISALIGNED and sim.state.is_grounded() \
			and rail.contains_x(sim.state.position.x) and absf(sim.state.position.y - rail.z) > SimTolerances.RAIL_SNAP_RADIUS


func steering_keeps_rail_locked() -> bool:
	var sim := _ride_to_rail(true)
	if sim == null:
		return false
	var speed := sim.state.grind_along
	for tick in 90:
		_tick(sim, Vector2.DOWN, true)
		if sim.state.falling or sim.rail_line.phase == RailLine.Phase.MISSED:
			return false
		if not sim.state.is_grinding():
			return tick > 44 and sim.rail_line.phase == RailLine.Phase.RUNOUT and sim.state.velocity.x == speed
	return false


func early_exit_misses_runout() -> bool:
	var sim := _ride_to_rail(true)
	if sim == null:
		return false
	_tick(sim, Vector2.ZERO, true)
	for tick in 90:
		_tick(sim, Vector2.DOWN if tick < 12 else Vector2.ZERO, false, tick == 0)
		if sim.rail_line.phase == RailLine.Phase.MISSED:
			break
	return sim.state.is_grounded() and sim.state.position.x < sim.rail_line.rail.x_max \
			and sim.rail_line.miss_reason == RailLine.MissReason.MISSED_RUNOUT


func rolling_past_without_popping() -> bool:
	var sim := _practice()
	if sim == null:
		return false
	for tick in 240:
		_tick(sim, Vector2.RIGHT)
		if sim.state.position.x >= sim.rail_line.rail.x_min:
			break
		if sim.rail_line.phase != RailLine.Phase.APPROACH:
			return false
	return sim.state.is_grounded() and sim.rail_line.miss_reason == RailLine.MissReason.NO_POP


func legacy_recording_preserves_approach_checkpoints() -> bool:
	var sim := _practice()
	if sim == null:
		return false
	_roll_to_stripe(sim)
	if not sim.start_recording():
		return false
	var hashes: Array[String] = []
	for tick in 24:
		_tick(sim, Vector2.RIGHT)
		# In the original two-field format rolling past the rail stayed in APPROACH.
		hashes.append(_legacy_hash(sim, RailLine.Phase.APPROACH))
	if sim.rail_line.miss_reason != RailLine.MissReason.NO_POP:
		return false
	var session := _legacy_recording(sim, hashes)
	var target := PlayerSim.new()
	if not target.setup_from_model(sim.model):
		return false
	var replay := SimTrace.replay(session, target)
	if not replay.get("ok", false) or PlayerSim.snapshot_hash(replay.final_snapshot) != session.final_hash:
		return false
	_tick(target, Vector2.RIGHT)
	return target.rail_line.miss_reason == RailLine.MissReason.NO_POP


func legacy_instant_recovery_allows_second_pop() -> bool:
	var sim := _ride_to_rail(true)
	if sim == null:
		return false
	sim.fall_duration = 0.0
	sim.begin_fall()
	if not sim.start_recording():
		return false
	_tick(sim)
	if not sim.state.is_grounded() or sim.rail_line.phase != RailLine.Phase.RUNOUT:
		return false
	# The original objective saw the restored floor, then evaluated runout next tick.
	var hashes: Array[String] = [_legacy_hash(sim, RailLine.Phase.RUNOUT)]
	_tick(sim, Vector2.ZERO, true)
	hashes.append(_legacy_hash(sim, RailLine.Phase.MISSED))
	_tick(sim, Vector2.ZERO, false, true)
	hashes.append(_legacy_hash(sim, RailLine.Phase.POPPED))
	var session := _legacy_recording(sim, hashes)
	var target := PlayerSim.new()
	if not target.setup_from_model(sim.model):
		return false
	var replay := SimTrace.replay(session, target)
	return replay.get("ok", false) and target.rail_line.phase == RailLine.Phase.POPPED


func _legacy_hash(sim: PlayerSim, phase: RailLine.Phase) -> String:
	var previous := sim.gameplay_snapshot()
	previous.rail_line = {"phase": int(phase), "rolling_ticks": 0}
	return PlayerSim.snapshot_hash(previous)


func _legacy_recording(sim: PlayerSim, hashes: Array[String]) -> Dictionary:
	var session := sim.stop_recording()
	session.initial.rail_line.erase("reason")
	for i in hashes.size():
		session.events[i].hash = hashes[i]
	session.final_hash = hashes.back()
	return session


func snapshot_reason_validation() -> bool:
	var sim := _practice()
	if sim == null:
		return false
	var legacy := sim.gameplay_snapshot()
	legacy.rail_line = {"phase": 5, "rolling_ticks": 0}
	if not sim.restore_snapshot(legacy) or sim.rail_line.miss_reason != RailLine.MissReason.INTERRUPTED:
		return false
	if not sim.rail_line.restore(legacy.rail_line) or legacy.rail_line.has("reason"):
		return false
	var hash_before := sim.gameplay_hash()
	for invalid in [0, 99, "unknown"]:
		var invalid_snapshot := sim.gameplay_snapshot()
		invalid_snapshot.rail_line.reason = invalid
		if sim.restore_snapshot(invalid_snapshot) or sim.gameplay_hash() != hash_before:
			return false
	var wrong_phase := sim.gameplay_snapshot()
	wrong_phase.rail_line.phase = int(RailLine.Phase.POPPED)
	wrong_phase.rail_line.reason = int(RailLine.MissReason.LOST_BALANCE)
	return not sim.restore_snapshot(wrong_phase) and sim.gameplay_hash() == hash_before


func other_parks_have_no_line_state() -> bool:
	var sim := PlayerSim.new()
	var map := FileAccess.get_file_as_string(PRACTICE).replace("challenge rail_line\n", "")
	if not sim.setup_from_text(map):
		return false
	return sim.rail_line == null and not sim.gameplay_snapshot().has("rail_line")
