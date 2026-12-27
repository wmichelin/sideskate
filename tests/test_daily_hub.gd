extends RefCounted

const MENU := preload("res://scenes/start_menu.tscn")


func run() -> bool:
	var saved := GameSession.daily_progress
	var look := GameSession.skater_look
	GameSession.daily_progress = DailyProgress.new("")
	GameSession.skater_look = SkaterLook.new()
	var ok := _exercise()
	GameSession.daily_day = -1
	GameSession.daily_replay = ""
	GameSession.daily_progress = saved
	GameSession.skater_look = look
	return ok


func _exercise() -> bool:
	var today := DailySpots.day_now()
	var spot := DailySpots.for_day(today)
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(spot.path)):
		return false
	sim.daily_elapsed = 0
	var attempt := DailyRun.new(today)
	for i in 90:
		sim.set_input(Vector2.ZERO, false, false, i < 17, i == 17, false, false, false, false, 0.0,
				TrickRun.Kind.KICKFLIP if i == 17 else TrickRun.NONE)
		attempt.step(sim)
		if sim.tricks.award > 0:
			break
	var score := sim.tricks.award
	var replay := attempt.bank_replay(sim)
	if score <= 0 or replay.is_empty():
		return false
	GameSession.daily_day = today
	GameSession.daily_replay = replay
	GameSession.daily_bank(score, replay)
	var ok := GameSession.daily_best() == 0
	GameSession.daily_replay = ""
	GameSession.daily_bank(score, replay)
	GameSession.daily_bank(score + 1, replay)
	ok = ok and GameSession.daily_best() == score and GameSession.skater_look.option_count("Deck") == 2
	GameSession.daily_day = -1
	var menu = MENU.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(menu)
	menu.get_node("%DailyButton").pressed.emit()
	var daily: DailyHub = menu._daily
	ok = ok and daily._spot == spot and not daily._mine.disabled and daily._next.disabled
	ok = ok and GameSession.daily_ranks._pending.is_empty()
	daily._previous.pressed.emit()
	var board := {"top": [{"score": score, "name": "Mint Cat 4210"}], "rank": 1,
			"score": score, "name": "Mint Cat 4210", "error": "", "replay": replay}
	GameSession.daily_ranks.updated.emit(today, board)
	ok = ok and daily._day == today - 1 and daily._leader.disabled and daily._mine.disabled and daily._post.disabled
	daily._today_button.pressed.emit()
	GameSession.daily_ranks.updated.emit(today, board)
	ok = ok and not daily._leader.disabled and daily._post.disabled and not daily._mine.disabled
	ok = ok and daily._rivals().is_empty()
	board.top.append({"score": score - 1, "name": "Sun Owl B182"})
	GameSession.daily_ranks.updated.emit(today, board)
	var rivals := daily._rivals()
	ok = ok and rivals == [board.top[1]]
	# A new reply, reordering or a change of date must not move a live target.
	board.top[1].score = 1
	daily._previous.pressed.emit()
	GameSession.daily_ranks.updated.emit(today, board)
	ok = ok and daily._rivals().is_empty() and rivals[0].score == score - 1
	daily.closed.emit()
	ok = ok and menu._daily == null and menu.get_node("%DailyButton").has_focus()
	menu.free()
	return ok
