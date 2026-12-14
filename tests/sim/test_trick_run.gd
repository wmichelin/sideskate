extends RefCounted

const FLAT := "res://tests/levels/runtime/flat.ssk"


func cases() -> Array:
	return ["turn_gestures", "manual_pivots", "flat_reverts", "charged_flat_reverts", "grab_landings", "manual_chain", "manual_coast", "revert_manual", "revert_direction", "rail_combo", "rail_angles", "rail_tweaks", "transfer_bonus", "ramp_swipe", "swipe_chains", "airborne_input_and_replay", "spin_bonus", "weak_pop_and_fall", "early_contact", "timing_window",
		"pipe_kickflip", "pipe_fly_out", "pipe_ollie", "charged_pipe_flip", "pipe_no_flip", "pipe_transfer"]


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
	for kind in [TrickRun.Kind.OLLIE, TrickRun.Kind.KICKFLIP, TrickRun.Kind.TRE_FLIP, TrickRun.Kind.DOUBLE_KICKFLIP]:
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


func _swipe(sim: PlayerSim, kind: int, pop := false) -> void:
	sim.set_input(Vector2.ZERO, false, false, false, pop, false, false, false, false, NAN, kind)
	sim.tick()


func ramp_swipe() -> bool:
	var sim := PlayerSim.new()
	sim.setup_from_text(FileAccess.get_file_as_string("res://tests/levels/runtime/ramp.ssk"))
	for i in 180:
		sim.set_input(Vector2.RIGHT, false, false)
		sim.tick()
		if sim.state.is_airborne():
			break
	if not sim.tricks.can_swipe(sim.state, sim.query) or sim.tricks.active != TrickRun.NONE:
		return false
	var plain := PlayerSim.new()
	plain.setup_from_model(sim.model)
	if not plain.restore_snapshot(sim.gameplay_snapshot()):
		return false
	_swipe(sim, TrickRun.Kind.LASER_FLIP)
	plain.set_input(Vector2.ZERO, false, false)
	plain.tick()
	return sim.tricks.active == TrickRun.Kind.LASER_FLIP and sim.state.state_hash() == plain.state.state_hash()


func swipe_chains() -> bool:
	var sim := _session()
	if not sim.start_recording():
		return false
	var total := 0
	for i in TrickRun.SWIPES.size():
		var first: int = TrickRun.SWIPES[i]
		var second: int = TrickRun.SWIPES[(i + 1) % TrickRun.SWIPES.size()]
		for tick in 16:
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.tick()
		_swipe(sim, first, true)
		if sim.tricks.active != first:
			return false
		_swipe(sim, second)
		var copy := _session()
		if sim.tricks.queued != second or not copy.restore_snapshot(sim.gameplay_snapshot()):
			return false
		_finish(sim)
		_finish(copy)
		total += 2 * (TrickRun.POINTS[first] + TrickRun.POINTS[second])
		if sim.tricks.landed != second or sim.tricks.score != total or sim.gameplay_hash() != copy.gameplay_hash():
			return false
	_jump(sim)
	_swipe(sim, TrickRun.Kind.KICKFLIP)
	_swipe(sim, TrickRun.Kind.HEELFLIP)
	sim.begin_fall()
	if sim.tricks.queued != TrickRun.NONE or not sim.tricks.chain.is_empty() or sim.tricks.score != total:
		return false
	var result := SimTrace.replay(sim.stop_recording(), _session())
	return result.ok and result.final_hash == sim.gameplay_hash()


func spin_bonus() -> bool:
	var sim := _session()
	_jump(sim)
	_flip(sim)
	_finish(sim, 24)
	return sim.tricks.half_turns == 1 and sim.tricks.score == 400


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


func _pipe_session() -> PlayerSim:
	var sim := PlayerSim.new()
	sim.setup_from_text(FileAccess.get_file_as_string("res://tests/levels/runtime/spine.ssk"))
	return sim


func _climb(sim: PlayerSim, charge := false) -> bool:
	for tick in 100:
		sim.set_input(Vector2.RIGHT, false, false, charge)
		sim.tick()
		if sim.model.pipes.has(sim.state.surface_id) and sim.state.u > 0.65:
			return true
	return false


func _air_out(sim: PlayerSim, charge := false) -> bool:
	if not _climb(sim, charge):
		return false
	for tick in 30:
		sim.set_input(Vector2.ZERO, false, false, charge)
		sim.tick()
		if sim.state.is_hanging():
			return true
	return false


func pipe_kickflip() -> bool:
	var sim := _pipe_session()
	if not sim.start_recording() or not _air_out(sim):
		return false
	var plain := _pipe_session()
	if not plain.restore_snapshot(sim.gameplay_snapshot()):
		return false
	for tick in 70:
		var flip := tick == 3
		sim.set_input(Vector2.ZERO, false, false, false, false, false, false, false, flip)
		plain.set_input(Vector2.ZERO, false, false)
		sim.tick()
		plain.tick()
		if sim.state.state_hash() != plain.state.state_hash():
			return false
		if flip and (not sim.state.is_hanging() or sim.tricks.active != TrickRun.Kind.KICKFLIP):
			return false
		if sim.state.is_grounded():
			break
	var replay := SimTrace.replay(sim.stop_recording(), _pipe_session())
	return (replay.ok and replay.final_hash == sim.gameplay_hash() and plain.tricks.score == 0
			and sim.state.facing == "l" and sim.tricks.landed == TrickRun.Kind.KICKFLIP
			and sim.tricks.award == 100 and sim.tricks.score == 100)


func pipe_fly_out() -> bool:
	for before in [true, false]:
		var sim := _pipe_session()
		if not _air_out(sim):
			return false
		if before:
			_flip(sim)
		sim.set_input(Vector2.RIGHT, false, false)
		sim.tick()
		if not sim.state.is_airborne() or sim.state.is_hanging():
			return false
		if not before:
			_flip(sim)
		_flip(sim, 1.0)
		if sim.tricks.active != TrickRun.Kind.KICKFLIP:
			return false
	return true


func pipe_ollie() -> bool:
	var sim := _pipe_session()
	if not _climb(sim, true):
		return false
	sim.set_input(Vector2.ZERO, false, false, false, true, false, false, false, true)
	sim.tick()
	if not sim.state.is_hanging() or sim.tricks.active != TrickRun.Kind.KICKFLIP:
		return false
	_finish(sim)
	return sim.tricks.landed == TrickRun.Kind.KICKFLIP and sim.tricks.score == 100


func charged_pipe_flip() -> bool:
	var sim := _pipe_session()
	if not _climb(sim, true):
		return false
	for tick in 30:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
		if sim.state.is_hanging():
			break
	if not sim.state.is_hanging():
		return false
	for tick in 10:
		sim.set_input(Vector2.ZERO, false, false, true, false, false, false, false, tick == 0)
		sim.tick()
	var before := sim.tricks.progress
	sim.set_input(Vector2.ZERO, false, false, false, true)
	sim.tick()
	if before <= 0.0 or sim.tricks.progress < before or sim.tricks.active != TrickRun.Kind.KICKFLIP:
		return false
	_finish(sim)
	return sim.tricks.landed == TrickRun.Kind.KICKFLIP and sim.tricks.score == 100


func pipe_no_flip() -> bool:
	var sim := _pipe_session()
	if not _air_out(sim) or not sim.tricks.can_flip(sim.state.velocity.z):
		return false
	for tick in 60:
		if not sim.tricks.can_flip(sim.state.velocity.z):
			break
		sim.tick()
	_flip(sim)
	if not sim.tricks.too_late:
		return false
	_finish(sim)
	return sim.tricks.score == 0 and not sim.tricks.can_flip(800.0)


func pipe_transfer() -> bool:
	var sim := _pipe_session()
	if not _air_out(sim):
		return false
	_flip(sim)
	for tick in 22:
		sim.set_input(Vector2.ZERO, true, true)
		sim.tick()
		if sim.state.has_maneuver():
			_finish(sim)
			return sim.tricks.active == TrickRun.NONE and sim.tricks.score == 700
	return false

func _rail_approach(sim: PlayerSim, angle: float) -> void:
	var rail: RailSurface = sim.model.rails.values()[0]
	var state := sim.state
	state.mode = SimState.Mode.AIRBORNE
	state.surface_id = ""
	state.position = Vector3((rail.x_min + rail.x_max) * 0.5, rail.z, rail.top_height + 1.0)
	state.velocity = Vector3(-230, 0, -75)
	state.spin_yaw = deg_to_rad(angle)


func rail_angles() -> bool:
	var sim := PlayerSim.new()
	sim.setup_from_path("res://tests/levels/runtime/rail.ssk")
	for angle in [-285, -90, -71, 72, 90, 109, 270]:
		_rail_approach(sim, angle)
		if not sim.grind.try_mount(sim.state, true, Vector2.UP):
			return false
		sim.grind.step(sim.state, SimTolerances.FIXED_DT, Vector2.DOWN)
		if sim.state.grind_kind != SimState.Grind.BOARDSLIDE or sim.state.grind_along != -230:
			return false
	for angle in [-180, -69, -40, 0, 39, 69, 111, 225]:
		_rail_approach(sim, angle)
		if not sim.grind.try_mount(sim.state, true) or sim.state.grind_kind != SimState.Grind.FIFTY_FIFTY:
			return false
	return true


func rail_tweaks() -> bool:
	const Grind := SimState.Grind
	var sim := PlayerSim.new()
	sim.setup_from_path("res://tests/levels/runtime/rail.ssk")
	var expected := [Grind.NOSEGRIND, Grind.OVERCROOK, Grind.FIFTY_FIFTY, Grind.FEEBLE,
			Grind.FIVE_O, Grind.SMITH, Grind.FIFTY_FIFTY, Grind.CROOK]
	for i in 8:
		_rail_approach(sim, 48.0)
		var axis := Vector2.UP.rotated(i * PI / 4.0) * 0.8
		if not sim.grind.try_mount(sim.state, true, axis) or sim.state.grind_kind != expected[i]:
			return false
		sim.grind.step(sim.state, SimTolerances.FIXED_DT, axis * 0.25)
		if sim.state.grind_kind != Grind.FIFTY_FIFTY:
			return false
	sim.set_input(Vector2.ZERO, false, false, true, false, false, false, false, false, 0.0, TrickRun.NONE, Vector2.UP)
	sim.tick()
	var saved := sim.gameplay_snapshot()
	var expected_hash := sim.gameplay_hash()
	sim.grind.ollie_out(sim.state, 400.0)
	if sim.state.grind_kind != Grind.FIFTY_FIFTY or not sim.restore_snapshot(saved):
		return false
	if sim.gameplay_hash() != expected_hash or sim.state.grind_kind != Grind.NOSEGRIND:
		return false
	saved.state.grind_kind = 99
	return not sim.restore_snapshot(saved)


func rail_combo() -> bool:
	var sim := _session()
	var run := sim.tricks
	_jump(sim)
	_swipe(sim, TrickRun.Kind.KICKFLIP)
	for i in 20:
		sim.tick()
	sim.state.mode = SimState.Mode.GRINDING
	run.observe(sim.state, false, 0.0, false, 0.0)
	for i in 10:
		run.observe(sim.state, false, 0.0, false, 0.0, null, -1, null, "a", 12.5)
	if run.score != 0 or run.combo().total != 450:
		return false
	sim.state.mode = SimState.Mode.GROUNDED
	run.observe(sim.state, false, 0.0, false, 0.0)
	if run.award != 450 or run.parts != ["Kickflip", "Grind"]:
		return false
	run.observe(sim.state, false, 0.0, false, 0.0)
	return run.award == 0 and run.parts.is_empty() and run.best_combo == 450 and run.score == 450


func transfer_bonus() -> bool:
	for vz in [-50.0, 50.0]:
		var sim := _session()
		var plan := ManeuverPlan.new()
		plan.kind = ManeuverPlan.Kind.TRANSFER
		plan.start_velocity.z = vz
		sim.tricks.observe(sim.state, false, 0.0, false, 0.0, plan)
		if sim.tricks.score != 0:
			return false
		plan.progress = 1.0
		sim.tricks.observe(sim.state, false, 0.0, false, 0.0, plan)
		if sim.tricks.score != (200 if vz < 0 else 250):
			return false
	return true


func turn_gestures() -> bool:
	var input := preload("res://scripts/ground_turn_input.gd").new()
	for direction in [-1, 1]:
		var triggers := 0
		for step in 25:
			var turn := input.sample(Vector2.RIGHT.rotated(direction * step * TAU / 24.0))
			if turn != 0:
				if turn != direction:
					return false
				triggers += 1
		if triggers != 1:
			return false
		input.sample(Vector2.ZERO)
	for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2.ZERO]:
		if input.sample(axis) != 0:
			return false
	for step in 61:
		if input.sample(Vector2.RIGHT.rotated(step * PI / 60.0)) != 0:
			return false
	return true


func manual_pivots() -> bool:
	for side: float in [-1.0, 1.0]:
		var sim := _session()
		sim.state.tangent_velocity.x = 215.0 * side
		_jump(sim)
		for tick in 90:
			sim.set_input(Vector2.ZERO, false, false, true, false, false, false,
					false, false, 0.0, TrickRun.NONE, Vector2(side, -1).normalized())
			sim.tick()
			if sim.state.is_grounded():
				break
		if not sim.tricks.nose_manual or sim.tricks.parts != ["Ollie", "Nose Manual"]:
			return false
		if not sim.start_recording():
			return false
		for direction in [1, -1]:
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.turn_just = direction
			sim.tick()
			if sim.tricks.turn != TrickRun.Turn.PIVOT or not is_equal_approx(sim.state.spin_settle_to, PI * direction):
				return false
			var copy := _session()
			if not copy.restore_snapshot(sim.gameplay_snapshot()):
				return false
			for tick in 28:
				sim.tick()
				copy.tick()
			if sim.tricks.nose_manual != (direction < 0) or copy.gameplay_hash() != sim.gameplay_hash() \
					or sim.tricks.stance != TrickRun.Stance.MANUAL or sim.tricks.score != 0:
				return false
		if sim.tricks.parts != ["Ollie", "Nose Manual", "Pivot to Manual", "Pivot to Nose Manual"]:
			return false
		if not SimTrace.replay(sim.stop_recording(), _session()).ok:
			return false
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
		if sim.tricks.nose_manual or sim.tricks.award == 0:
			return false
	return SchoolMissions.manual_combo(["Kickflip", "Nose Manual", "Pivot to Manual", "Indy"])


func flat_reverts() -> bool:
	for direction in [1, -1]:
		var sim := _session()
		sim.turn_just = direction
		sim.tick()
		if sim.state.spin_settling:
			return false
		sim.state.tangent_velocity.x = 180.0
		sim.turn_just = direction
		sim.tick()
		if not sim.tricks.is_reverting() or not is_equal_approx(sim.state.spin_settle_to, direction * PI):
			return false
		var awards := 0
		for tick in 36:
			sim.tick()
			if sim.tricks.award > 0:
				awards += 1
			if not sim.state.is_grounded() or sim.tricks.stance != TrickRun.Stance.RIDE:
				return false
		if awards != 1 or sim.tricks.score != 100 or sim.tricks.is_reverting() or sim.state.tangent_velocity.x != 180.0:
			return false
	return true


func charged_flat_reverts() -> bool:
	for direction in [-1, 1]:
		var sim := _session()
		sim.state.tangent_velocity.x = 180.0 * direction
		sim.set_input(Vector2.ZERO, false, false, true)
		# Sweep both during the windup and once fully crouched.
		for tick in (4 if direction < 0 else 20):
			sim.tick()
		sim.turn_just = direction
		sim.tick()
		if sim.tricks.turn != TrickRun.Turn.FLAT_REVERT or not is_equal_approx(sim.state.spin_settle_to, direction * PI):
			return false
		for tick in 28:
			var charge := sim.ollie_charge
			sim.tick()
			if not sim.state.is_grounded() or sim.ollie_charge < charge or sim.tricks.stance != TrickRun.Stance.RIDE:
				return false
		if sim.tricks.score != 100 or sim.tricks.is_reverting() or sim.ollie_charge != 1.0:
			return false
		sim.set_input(Vector2.ZERO, false, false, false, true)
		sim.tick()
		if not sim.state.is_airborne() or not sim.ollie_just_popped or sim.ollie_charge != 0.0:
			return false
	return true


func manual_chain() -> bool:
	var sim := _session()
	sim.state.tangent_velocity.x = 180.0
	_jump(sim)
	_flip(sim)
	for tick in 90:
		sim.set_input(Vector2.ZERO, false, false, true)
		sim.tick()
	if sim.tricks.stance != TrickRun.Stance.MANUAL or sim.tricks.parts != ["Kickflip", "Manual"] \
			or sim.tricks.score != 0 or sim.ollie_charge != 1.0:
		return false
	var copy := _session()
	if not copy.restore_snapshot(sim.gameplay_snapshot()):
		return false
	sim.begin_fall()
	if not sim.tricks.parts.is_empty() or sim.tricks.stance != TrickRun.Stance.RIDE:
		return false
	_swipe(copy, TrickRun.Kind.HEELFLIP, true)
	_finish(copy)
	return copy.tricks.stance == TrickRun.Stance.RIDE and copy.tricks.score == 600


func manual_coast() -> bool:
	for side: float in [-1.0, 1.0]:
		var sim := _session()
		sim.state.tangent_velocity.x = 165.0 * side
		_jump(sim)
		_flip(sim)
		for tick in 90:
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.tick()
			if sim.state.is_grounded():
				break
		sim.ollie_accel = 650.0
		var lane := sim.state.position.y
		for tick in 210:
			var speed := sim.state.tangent_velocity.x * side
			var depth := 1.0 if tick < 9 else (-1.0 if tick < 18 or tick >= 190 else 0.0)
			var axis := Vector2(side if tick < 60 else -side, depth)
			if tick < 18:
				lane += depth * sim.max_speed_z * SimTolerances.FIXED_DT
			sim.set_input(axis, true, tick == 1, true)
			sim.tick()
			var after := sim.state.tangent_velocity.x * side
			if after < 0.0 or after > speed or not is_equal_approx(sim.state.position.y, lane):
				return false
			if tick == 59 and (absf(after - 110.0) > 0.01 or sim.tricks.stance != TrickRun.Stance.MANUAL):
				return false
		if sim.tricks.stance != TrickRun.Stance.RIDE or sim.tricks.score != 200 or sim.state.tangent_velocity.x != 0.0:
			return false
		var copy := _session()
		if not copy.restore_snapshot(sim.gameplay_snapshot()):
			return false
		copy.tick()
		if copy.state.tangent_velocity.x != 0.0:
			return false
		copy.set_input(Vector2.ZERO, false, false, false, true)
		copy.tick()
		if not copy.state.is_airborne():
			return false
	return true


func grab_landings() -> bool:
	for pipe in [false, true]:
		var sim := _pipe_session() if pipe else _session()
		if pipe:
			if not _air_out(sim):
				return false
		else:
			sim.state.tangent_velocity.x = 180.0
			_jump(sim)
		sim.set_input(Vector2.ZERO, false, false, false, false, false, false, false,
				false, 0.0, TrickRun.NONE, Vector2.ZERO, TrickRun.Grab.INDY)
		for i in 8:
			sim.tick()
		if sim.tricks.grab_ticks != 8 or not sim.start_recording():
			return false
		for i in 85:
			sim.tick()
			if sim.state.is_grounded():
				break
		if sim.state.falling or sim.tricks.stance != (TrickRun.Stance.REVERT if pipe else TrickRun.Stance.MANUAL):
			return false
		for i in 30:
			sim.tick()
		if sim.tricks.stance != TrickRun.Stance.MANUAL or sim.tricks.parts.count("Indy") != 1 \
				or sim.tricks.parts.count("Revert") != int(pipe) or sim.tricks.score != 0:
			return false
		var copy := _pipe_session() if pipe else _session()
		if not SimTrace.replay(sim.stop_recording(), copy).get("ok", false) or copy.gameplay_hash() != sim.gameplay_hash():
			return false
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
		if sim.tricks.score <= 100 or sim.tricks.stance != TrickRun.Stance.RIDE:
			return false
	return true


func revert_manual() -> bool:
	var sim := _pipe_session()
	if not _air_out(sim):
		return false
	for tick in 100:
		sim.set_input(Vector2.ZERO, false, false, true, false, tick < 20)
		sim.tick()
		if sim.state.is_grounded():
			break
	if sim.tricks.stance != TrickRun.Stance.REVERT or sim.tricks.half_turns != 1 \
			or not is_equal_approx(sim.state.spin_settle_to, TAU):
		return false
	var copy := _pipe_session()
	if not copy.restore_snapshot(sim.gameplay_snapshot()):
		return false
	for tick in 30:
		sim.tick()
		copy.tick()
	return sim.tricks.stance == TrickRun.Stance.MANUAL and sim.tricks.half_turns == 1 \
			and sim.tricks.parts.count("Revert") == 1 and sim.tricks.parts.count("Manual") == 1 \
			and not sim.state.falling and sim.gameplay_hash() == copy.gameplay_hash()


func revert_direction() -> bool:
	# Release on either side of 180, then deliberately change direction
	# before releasing while the net airborne angle still has the old sign.
	for direction in [-1, 1]:
		for turns in [[6, 0], [20, 0], [25, 0], [16, 4], [8, 8]]:
			var sim := _pipe_session()
			if not _air_out(sim, true):
				return false
			for phase in 2:
				var left: bool = (direction > 0) == (phase == 0)
				for tick in turns[phase]:
					sim.set_input(Vector2.ZERO, false, false, true, false, left, not left)
					sim.tick()
			if not sim.state.is_airborne():
				return false
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.tick()
			var copy := _pipe_session()
			if not copy.restore_snapshot(sim.gameplay_snapshot()):
				return false
			for tick in 100:
				if sim.state.is_grounded():
					break
				sim.tick()
				copy.tick()
			var sign_expected: int = direction if turns[1] == 0 else -direction
			var scored := roundf(sim.state.spin_yaw / PI) * PI
			if sim.tricks.stance != TrickRun.Stance.REVERT or sim.gameplay_hash() != copy.gameplay_hash() \
					or not is_equal_approx(sim.state.spin_settle_to, scored + sign_expected * PI):
				return false
			for tick in 32:
				var yaw := sim.state.spin_yaw
				sim.tick()
				if (sim.state.spin_yaw - yaw) * sign_expected < -0.0001:
					return false
				if sim.state.spin_pending_rebase:
					break
			if not sim.state.spin_pending_rebase:
				return false
			sim.tick()
			if sim.tricks.stance != TrickRun.Stance.MANUAL:
				return false
	return true
