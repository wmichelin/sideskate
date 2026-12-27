extends RefCounted
## Exercise the actual HUD and Player together, with no file or network IO.

const DT := SimTolerances.FIXED_DT


func run() -> bool:
	var previous := GameSession.pending_level_path
	var day := GameSession.daily_day
	var spot := GameSession.daily_spot
	var replay := GameSession.daily_replay
	var profile := GameSession.daily_progress
	var look := GameSession.skater_look
	GameSession.daily_day = DailySpots.day_now() - 1
	GameSession.daily_spot = DailySpots.for_day(GameSession.daily_day)
	GameSession.daily_replay = ""
	GameSession.daily_progress = DailyProgress.new("")
	GameSession.skater_look = SkaterLook.new()
	GameSession.pending_level_path = GameSession.daily_spot.path
	var f := PlayerRuntimeFixture.new()
	var ok := f.setup(GameSession.pending_level_path) and _exercise(f)
	f.tree.paused = false
	if is_instance_valid(f.main):
		f.player.cancel_controls()
		f.main.free()
	f.teardown()
	GameSession.pending_level_path = previous
	GameSession.daily_day = day
	GameSession.daily_spot = spot
	GameSession.daily_replay = replay
	GameSession.daily_progress = profile
	GameSession.skater_look = look
	return ok


func _exercise(f: PlayerRuntimeFixture) -> bool:
	var hud: DailySpotHud = f.main.get_node("DailySpotHud")
	var tricks := f.main.get_node("TrickHud")
	var initial := f.sim.gameplay_hash()
	# A synchronous fixture does not advance the audio mixer.
	f.player.completed_tick.disconnect(f.main.get_node("SkateAudio").observe_tick)
	Input.action_press("ollie")
	Input.action_press("move_right")
	for i in 6:
		f.player._physics_process(DT)
	if f.sim.ollie_charge == 0.0 or f.sim.daily_elapsed == 0:
		return false
	hud._retry.pressed.emit()
	if f.player.get_sim() != f.sim:
		return false
	f.player._physics_process(DT)
	var current: PlayerSim = f.player.get_sim()
	if current == f.sim or current.model != f.sim.model or current.gameplay_hash() != initial:
		return false
	if Input.is_action_pressed("ollie") or Input.is_action_pressed("move_right"):
		return false
	# Bank a real line, then watch it all the way to results.
	var attempt: DailyRun = f.player.daily
	for i in 90:
		current.set_input(Vector2.ZERO, false, false, i < 17, i == 17)
		attempt.step(current)
		if current.tricks.award > 0:
			break
	var score := current.tricks.award
	var replay := attempt.bank_replay(current)
	if score == 0 or not DailyRun.valid_replay(replay, GameSession.daily_day, score):
		return false
	GameSession.daily_bank(score, replay)
	GameSession.daily_replay = replay
	f.player._boot_sim()
	for i in 90:
		f.player._physics_process(DT)
		tricks._physics_process(DT)
		hud._physics_process(DT)
		if f.tree.paused:
			break
	var primary := f.tree.root.gui_get_focus_owner() as Button
	if f.player.daily.invalid or not f.tree.paused or primary == null or tricks.best_line.is_empty():
		return false
	primary.pressed.emit()
	f.player._physics_process(DT)
	tricks._physics_process(DT)
	hud._physics_process(DT)
	return not f.tree.paused and hud.is_physics_processing() and not hud._dim.visible \
			and hud._banner.visible and hud._retry.visible and not GameSession._loading.visible \
			and f.player.get_sim().gameplay_hash() == initial and not f.player.daily.watching \
			and GameSession.daily_replay.is_empty() and GameSession.daily_best() == score \
			and hud._chase.before == score and tricks.best_line.is_empty() and tricks.visible
