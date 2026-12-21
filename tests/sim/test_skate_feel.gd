extends RefCounted

const Player = preload("res://scripts/player.gd")
const FLAT := "ssk 2\nname runway\n---\nlayer 0\nheight 0\n====@========================================================================================\n"
const PIPE := "res://tests/levels/sim/sim_open_fly.ssk"


func run() -> bool:
	var saved := PlayerSim.new().tuning_snapshot()
	var ok := _compare() and _legacy_recording()
	return PlayerSim.new().apply_tuning(saved) and ok


func _sim(index: int, course := FLAT) -> PlayerSim:
	var player := Player.new()
	SkateFeel.configure(player, index)
	var sim := PlayerSim.new()
	player._sim = sim
	player._sync_tuning_to_sim()
	player.free()
	if not sim.setup_from_text(course):
		return null
	return sim


func _compare() -> bool:
	var jumps := []
	for i in SkateFeel.PROFILES.size():
		var sim := _sim(i)
		if sim == null or not sim.start_recording():
			return false
		var half_push := 0.0
		for tick in 60:
			sim.set_input(Vector2.RIGHT, false, false)
			sim.tick()
			if tick == 14:
				half_push = sim.state.tangent_velocity.x
		var speed := sim.state.tangent_velocity.x
		var ollie := _jump(sim, true, TrickRun.NONE)
		var flip := _jump(sim, true, TrickRun.Kind.KICKFLIP)
		var flick := _jump(sim, false, TrickRun.Kind.KICKFLIP)
		print("SKATE_FEEL ", SkateFeel.PROFILES[i].name, " speed ", speed,
				" ollie ", ollie, " flip ", flip, " quick flip ", flick)
		if speed != sim.max_speed or ollie.is_empty() or flip.is_empty() or flick.is_empty():
			return false
		if ollie.peak != flip.peak or ollie.ticks != flip.ticks or flick.peak >= flip.peak:
			return false
		if sim.tricks.score != 250 or not _replays(sim, sim.stop_recording()):
			return false
		if not _can_climb(i):
			return false
		jumps.append({"speed": speed, "push": half_push, "ollie": ollie, "flip": flip, "flick": flick})
	var original: Dictionary = jumps.pop_back()
	if original.speed != SimTolerances.DEFAULT_MAX_SPEED:
		return false
	for run in jumps:
		if run.speed > original.speed * 0.65 or run.push >= original.push * 0.5:
			return false
		if run.flip.caught <= original.flip.caught or run.flick.caught <= original.flick.caught:
			return false
		if run.ollie.impact <= original.ollie.impact:
			return false
	var heavy: Dictionary = jumps[1]
	var high_pop: Dictionary = jumps[SkateFeel.HIGH_POP]
	return jumps[0].ollie.peak < original.ollie.peak and heavy.ollie.impact > jumps[0].ollie.impact \
			and high_pop.speed == original.speed * 0.60 and high_pop.push > heavy.push \
			and heavy.speed < high_pop.speed and high_pop.speed < jumps[0].speed \
			and high_pop.ollie.peak > heavy.ollie.peak and high_pop.ollie.peak < original.ollie.peak * 1.2 \
			and high_pop.flip.caught > heavy.flip.caught


func _jump(sim: PlayerSim, charged: bool, kind: int) -> Dictionary:
	if charged:
		for i in 30:
			sim.set_input(Vector2.ZERO, false, false, true)
			sim.tick()
		if sim.ollie_charge != 1.0:
			return {}
	var peak := 0.0
	var caught := 0
	var impact := 0.0
	for i in 65:
		sim.set_input(Vector2.ZERO, false, false, false, i == 0, false, false, false,
				false, 0.0, kind if i == 0 else TrickRun.NONE)
		sim.tick()
		if sim.state.is_grounded():
			if not caught or sim.tricks.landed != (TrickRun.Kind.OLLIE if kind == TrickRun.NONE else kind):
				return {}
			return {"peak": peak, "caught": caught, "ticks": i, "impact": impact}
		peak = maxf(peak, sim.state.position.z)
		impact = -sim.state.velocity.z
		if not caught and sim.tricks.progress >= TrickRun.CATCH:
			caught = i
	return {}


func _can_climb(index: int) -> bool:
	var sim := _sim(index, FileAccess.get_file_as_string(PIPE))
	for i in 120:
		sim.set_input(Vector2.RIGHT, false, false)
		sim.tick()
		if sim.state.is_hanging():
			return true
	return false


func _legacy_recording() -> bool:
	var sim := _sim(SkateFeel.PROFILES.size() - 1)
	if not sim.start_recording() or _jump(sim, false, TrickRun.Kind.KICKFLIP).is_empty():
		return false
	var data := sim.stop_recording()
	for item in [data.initial] + data.events:
		for field in PlayerSim.LEGACY_TUNING:
			item.tuning.player.erase(field)
	return _replays(sim, data)


func _replays(sim: PlayerSim, data: Dictionary) -> bool:
	var target := PlayerSim.new()
	if not data.error.is_empty() or not target.setup_from_text(FLAT):
		return false
	var replay := SimTrace.replay(data, target)
	return replay.ok and replay.final_hash == sim.gameplay_hash()
