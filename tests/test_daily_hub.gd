extends RefCounted

const MENU := preload("res://scenes/start_menu.tscn")


class LocalBoard extends DailyRanks:
	var reads := []
	var posts := []
	var removals := []

	func _request(day: int, method: HTTPClient.Method, body := "") -> void:
		if method == HTTPClient.METHOD_GET:
			reads.append(day)
		elif method == HTTPClient.METHOD_DELETE:
			removals.append(day)
		else:
			posts.append([day, JSON.parse_string(body)])


func run() -> bool:
	var client := GameSession.daily_ranks
	var fixture := LocalBoard.new()
	GameSession.daily_ranks = fixture
	var saved := GameSession.daily_progress
	var look := GameSession.skater_look
	GameSession.daily_progress = DailyProgress.new("")
	GameSession.skater_look = SkaterLook.new()
	var ok := _exercise()
	GameSession.daily_day = -1
	GameSession.daily_replay = ""
	GameSession.daily_progress = saved
	GameSession.skater_look = look
	GameSession.daily_ranks = client
	fixture.free()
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
	ok = ok and GameSession.daily_best() == score and BoardGraphics.MINT in GameSession.skater_look.available_decks()
	GameSession.daily_day = -1
	var menu = MENU.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(menu)
	menu.get_node("%DailyButton").pressed.emit()
	var daily: DailyHub = menu._daily
	ok = ok and daily._spot == spot and not daily._mine.disabled and daily._next.disabled
	var client := GameSession.daily_ranks as LocalBoard
	ok = ok and client.reads.is_empty() and not daily._online and daily._rankings.visible
	daily._previous.pressed.emit()
	var board := {"top": [{"score": score, "name": "Mint Cat 4210"}], "rank": 1,
			"score": score, "name": "Mint Cat 4210", "error": "", "replay": replay}
	GameSession.daily_ranks.updated.emit(today, board)
	ok = ok and daily._day == today - 1 and daily._leader.disabled and daily._mine.disabled and daily._post.disabled
	daily._today_button.pressed.emit()
	client.updated.emit(today, board)
	ok = ok and client.reads.is_empty() and daily._board.is_empty() and daily._post.disabled
	daily._rankings.pressed.emit()
	ok = ok and client.reads == [today] and daily._loading and not daily._rankings.visible
	client.updated.emit(today, board)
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
	daily._disconnect.pressed.emit()
	ok = ok and _posting(daily, score, replay) and _withdraw(daily, score, replay)
	daily.closed.emit()
	ok = ok and menu._daily == null and menu.get_node("%DailyButton").has_focus()
	var count := client.reads.size()
	menu.get_node("%DailyButton").pressed.emit()
	ok = ok and not menu._daily._online and client.reads.size() == count
	menu._daily.closed.emit()
	menu.free()
	return ok


func _posting(hub: DailyHub, score: int, replay: String) -> bool:
	var client := GameSession.daily_ranks as LocalBoard
	var day := hub._today
	# Playing with a valid local best while offline should never offer a post.
	hub._today_button.pressed.emit()
	if not hub._post.disabled:
		return false
	var count := client.reads.size()
	hub._rankings.pressed.emit()
	if not hub._post.disabled or client.reads.size() != count + 1 or client.reads.back() != day:
		return false
	var board := {"top": [], "rank": 0, "score": 0, "replay": "", "error": ""}
	client.updated.emit(day, board)
	hub._publish.pressed.emit()
	hub._post.pressed.emit()
	hub._post.pressed.emit()
	if not hub._cancel.has_focus() or not hub._review.visible or hub._browse.visible \
			or hub._post.get_rect().intersects(hub._publish.get_rect()) or not client.posts.is_empty():
		return false
	var back := InputEventKey.new()
	back.keycode = KEY_ESCAPE
	back.pressed = true
	hub._input(back)
	if hub._review.visible or not hub._post.has_focus():
		return false
	hub._post.pressed.emit()
	hub.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	hub._publish.pressed.emit()
	if hub._review.visible or not client.posts.is_empty():
		return false
	# A late error or a change of date revokes the offer.
	hub._post.pressed.emit()
	client.updated.emit(day, DailyRanks._error("Offline"))
	hub._publish.pressed.emit()
	if hub._review.visible or not hub._post.disabled or not client.posts.is_empty():
		return false
	client.updated.emit(day, board)
	hub._post.pressed.emit()
	hub._select(day - 1)
	hub._publish.pressed.emit()
	if hub._review.visible or not hub._post.disabled or not client.posts.is_empty():
		return false
	hub._select(day)
	client.updated.emit(day, board)
	# Consent refers to this bank, even if the current local record changes.
	hub._post.pressed.emit()
	var saved := GameSession.daily_progress
	GameSession.daily_progress = DailyProgress.new("")
	hub._publish.pressed.emit()
	GameSession.daily_progress = saved
	if hub._review.visible or not client.posts.is_empty():
		return false
	hub._post.pressed.emit()
	hub._publish.pressed.emit()
	hub._publish.pressed.emit()
	if not hub._loading or hub._review.visible or not hub._post.disabled or not hub._post.has_focus() \
			or client.posts.size() != 1:
		return false
	var sent: Array = client.posts[0]
	if sent[0] != day or sent[1].score != score or sent[1].replay != replay:
		return false
	client.updated.emit(day, {"top": [{"score": score, "name": "Mint Cat 4210"}], "rank": 1,
			"score": score, "name": "Mint Cat 4210", "error": "", "replay": replay})
	hub._post.pressed.emit()
	return hub._post.disabled and not hub._review.visible and client.posts.size() == 1


func _withdraw(hub: DailyHub, score: int, replay: String) -> bool:
	var client := GameSession.daily_ranks as LocalBoard
	var day := hub._today
	var local := GameSession.daily_progress.record(day).duplicate()
	var streak := GameSession.daily_progress.streak(day)
	# The previous response came from a v1 service without removal support.
	hub._remove.pressed.emit()
	if hub._remove.visible or hub._review.visible:
		return false
	var board := {"top": [{"score": score, "name": "Mint Cat 4210"}], "rank": 1, "score": score,
			"name": "Mint Cat 4210", "error": "", "replay": replay, "can_remove": true}
	client.updated.emit(day, board)
	hub._remove.pressed.emit()
	hub._remove.pressed.emit()
	if not hub._cancel.has_focus() or not hub._review.visible or hub._publish.text != "Remove score" \
			or hub._remove.get_rect().intersects(hub._publish.get_rect()):
		return false
	hub._cancel.pressed.emit()
	if not hub._remove.has_focus() or not client.removals.is_empty():
		return false
	# A new board, a lost focus or another date invalidates the old review.
	hub._remove.pressed.emit()
	client.updated.emit(day, board)
	hub._publish.pressed.emit()
	hub._remove.pressed.emit()
	hub.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	hub._publish.pressed.emit()
	hub._remove.pressed.emit()
	hub._select(day - 1)
	hub._publish.pressed.emit()
	if not client.removals.is_empty() or hub._review.visible or hub._remove.visible:
		return false
	client.updated.emit(day - 1, board.merged({"replay": ""}, true))
	if not hub._post.disabled or not hub._leader.disabled or not hub._remove.visible:
		return false
	hub._remove.pressed.emit()
	hub._publish.pressed.emit()
	hub._publish.pressed.emit()
	if client.removals != [day - 1] or not hub._loading or not hub._remove.disabled:
		return false
	client.updated.emit(day - 1, DailyRanks._error("Offline"))
	if hub._removed or hub._board.error.is_empty() or hub._remove.visible:
		return false
	hub._refresh.pressed.emit()
	client.updated.emit(day - 1, board.merged({"replay": ""}, true))
	hub._remove.pressed.emit()
	hub._publish.pressed.emit()
	var empty := {"top": [], "rank": 0, "score": 0, "name": "", "error": "", "replay": "", "can_remove": true}
	client.updated.emit(day - 1, empty)
	if not hub._removed or hub._remove.visible or not hub._post.disabled:
		return false
	hub._today_button.pressed.emit()
	# Today's promoted leader can opt in to sharing their matching line.
	client.updated.emit(day, board.merged({"replay": ""}, true))
	if not hub._leader.disabled or hub._post.disabled or hub._post.text != "Post replay":
		return false
	hub._post.pressed.emit()
	hub._cancel.pressed.emit()
	hub._remove.pressed.emit()
	hub._publish.pressed.emit()
	hub._disconnect.pressed.emit()
	client.updated.emit(day, empty)
	if hub._online or hub._removed or not hub._board.is_empty() or not hub._rivals().is_empty():
		return false
	hub._rankings.pressed.emit()
	client.updated.emit(day, board)
	hub._remove.pressed.emit()
	hub._publish.pressed.emit()
	client.updated.emit(day, empty)
	return hub._removed and not hub._remove.visible and not hub._post.disabled and not hub._mine.disabled \
			and client.removals == [day - 1, day - 1, day, day] and client.posts.size() == 1 \
			and GameSession.daily_progress.record(day) == local and GameSession.daily_progress.streak(day) == streak
