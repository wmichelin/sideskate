extends RefCounted
## Exercise the actual HUD and Player together, with no file or network IO.

const DT := SimTolerances.FIXED_DT


func run() -> bool:
	var previous := GameSession.pending_level_path
	var day := GameSession.daily_day
	var spot := GameSession.daily_spot
	var replay := GameSession.daily_replay
	var profile := GameSession.daily_progress
	var rivals := GameSession.daily_rivals
	var look := GameSession.skater_look
	GameSession.daily_day = DailySpots.day_now() - 1
	GameSession.daily_spot = DailySpots.for_day(GameSession.daily_day)
	GameSession.daily_replay = ""
	GameSession.daily_progress = DailyProgress.new("")
	GameSession.daily_rivals = [{"name": "Sun Owl B182", "score": 750}]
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
	GameSession.daily_rivals = rivals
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
	# A replay only offers Skate and Back. The rivalry is optional in live play.
	if hud._results.get_child(-2) != primary:
		return false
	primary.pressed.emit()
	f.player._physics_process(DT)
	tricks._physics_process(DT)
	hud._physics_process(DT)
	if f.tree.paused or not hud.is_physics_processing() or hud._dim.visible or not hud._banner.visible \
			or not hud._retry.visible or GameSession._loading.visible or f.player.get_sim().gameplay_hash() != initial \
			or f.player.daily.watching or not GameSession.daily_replay.is_empty() or GameSession.daily_best() != score \
			or hud._chase.before != score or not tricks.best_line.is_empty() or not tricks.visible:
		return false
	return _check_rival(f, hud, score)


func _check_rival(f: PlayerRuntimeFixture, hud: DailySpotHud, score: int) -> bool:
	for turn in 2:
		var sim: PlayerSim = f.player.get_sim()
		sim.daily_elapsed = DailyRun.DURATION - 1
		f.player._physics_process(DT)
		hud._physics_process(DT)
		if not f.tree.paused or hud._results == null:
			return false
		var choice := hud._results.get_child(-2) as Button
		if choice == null or not choice.text.contains("Sun Owl B182" if turn == 0 else "your best"):
			return false
		choice.pressed.emit()
		f.player._physics_process(DT)
		hud._physics_process(DT)
		if hud._chase.target != (750 if turn == 0 else score) or f.player.get_sim().daily_elapsed != 0:
			return false
	# Exit may already have cleared the session while the old HUD awaits a draw.
	GameSession.daily_day = -1
	GameSession.daily_spot = {}
	hud._draw_banner()
	hud._physics_process(DT)
	return GameSession.daily_ranks._pending.is_empty() and not f.tree.paused
