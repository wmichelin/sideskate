extends RefCounted
## Label only the actions and outcomes the player actually experienced.

const DT := SimTolerances.FIXED_DT

var _labels: Array = []
var _timings: Array = []


func cases() -> Array:
	return ["boundaries", "daily_chase", "first_trick", "tutorial_and_decks", "practice_visit", "quick_lines", "match_clock", "live_and_replay",
			"background", "split_record"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _watch() -> PlayEvents:
	_labels.clear()
	_timings.clear()
	var play := PlayEvents.new()
	play.event.connect(func(label: String, elapsed: int):
		_labels.append(label)
		if elapsed >= 0:
			_timings.append(elapsed))
	return play


func boundaries() -> bool:
	var play := _watch()
	play.start("TrickMatch", 0)
	play.board(0, 3)
	play.set_session(true)
	play.start("TrickMatch", 0)
	play.finish(4, 0, 0, 60000)
	play.finish(9, 4)
	play.reset()
	play.start("TrickMatch", 70000)
	play.finish(5, 4, 0, 130000)
	play.start("TrickMatch", 140001)
	play.finish(5, 5)
	play.leave()
	play.start("TrickMatch")
	play.reset()
	play.leave()
	play.start("TrickMatch")
	play.finish(3, 5)
	play.set_session(false)
	play.start("TrickMatch")
	play.set_session(true)
	play.start("TrickMatch")
	play.leave()
	return _labels == [
		"Run:Start:TrickMatch", "Run:Finish:TrickMatch:First",
		"Run:Retry:TrickMatch:First:Within10s", "Run:Start:TrickMatch", "Run:Finish:TrickMatch:Best",
		"Run:Retry:TrickMatch:Best:Later", "Run:Start:TrickMatch", "Run:Finish:TrickMatch:Tie",
		"Run:Start:TrickMatch", "Run:Reset:TrickMatch", "Run:Start:TrickMatch", "Run:Finish:TrickMatch:Scored",
		"Run:Start:TrickMatch", "Run:Leave:TrickMatch"] and _timings.is_empty()


func daily_chase() -> bool:
	var play := _watch()
	play.set_session(true)
	play.start_daily(false, false)
	play.finish(120, 100)
	play.start_daily(false, true)
	play.finish(180, 120, 180)
	play.start_daily(false, true)
	play.finish(181, 180, 180)
	play.start_daily(false, false)
	play.finish(0, 181)
	play.leave()
	play.start_daily(true, false)
	return _labels == [
		"Run:Start:DailySpot", "Run:Finish:DailySpot:Best",
		"Run:Retry:DailySpot:Best:Within10s", "Run:Start:DailyRival", "Run:Finish:DailyRival:Best",
		"Run:Retry:DailyRival:Best:Within10s", "Run:Start:DailyRival", "Run:Finish:DailyRival:Beat",
		"Run:Retry:DailyRival:Beat:Within10s", "Run:Start:DailySpot", "Run:Finish:DailySpot:Miss",
		"Run:Start:DailyPractice"] and _timings.is_empty()


func first_trick() -> bool:
	var play := _watch()
	play.set_session(true)
	play.landed(100)
	play.start("FreeSkate", 1200)
	play.reset()
	play.start("FreeSkate", 6200)
	play.landed(9100)
	play.landed(9700)
	play.set_session(false)
	play.landed(10000)
	play.set_session(true)
	play.start("Tutorial", 12000)
	play.landed(13400)
	return _timings == [7, 1] and _labels == ["Run:Start:FreeSkate", "Run:Reset:FreeSkate",
			"Run:Start:FreeSkate", "FirstTrick:FreeSkate", "Run:Start:Tutorial", "FirstTrick:Tutorial"]


func tutorial_and_decks() -> bool:
	var play := _watch()
	play.set_session(true)
	play.start("Tutorial")
	play.tutorial(SchoolMissions.WALL, false)
	play.tutorial(SchoolMissions.OLLIE, false)
	play.tutorial(SchoolMissions.ROLL | SchoolMissions.FLIP, true)
	play.tutorial(SchoolMissions.FLIP, true)
	play.leave()
	play.board(0, 0)
	play.board(0, -1)
	play.board(0, BoardGraphics.KOI)
	play.set_session(false)
	play.board(BoardGraphics.KOI, 0)
	return _labels == ["Run:Start:Tutorial", "Tutorial:Ollie", "Tutorial:RollBrake", "Tutorial:Flip",
			"Tutorial:Complete", "Run:Finish:Tutorial:Clear", "Board:KoiTide"]


func practice_visit() -> bool:
	var play := _watch()
	var profile := ParkProgress.new("")
	play.set_session(true)
	for id in [SkateLesson.FLIP, SkateLesson.BRAKE, SkateLesson.OLLIE, SkateLesson.BRAKE, SkateLesson.CARVE, SkateLesson.GRAB]:
		play.start_spots(profile.knows_basics())
		if profile.learn_spot(id):
			play.cleared_spot(id, profile.knows_basics())
	play.leave()
	play.start_spots(profile.knows_basics())
	play.leave()
	return _labels == ["Run:Start:Tutorial", "Tutorial:Flip", "Tutorial:RollBrake", "Tutorial:Ollie",
			"Tutorial:Complete", "Run:Finish:Tutorial:Clear", "Run:Start:Lessons", "Run:Leave:Lessons"]


func _exercise(path: String, timed: bool, scenario: Callable) -> bool:
	var old_path := GameSession.pending_level_path
	var old_timed := GameSession.timed_run
	var old_line := GameSession.quick_line_goal
	var progress := GameSession.progress
	var original := GameSession.stats.play
	GameSession.stats.play = _watch()
	GameSession.stats.play.set_session(true)
	GameSession.progress = ParkProgress.new("")
	if path == BridgeTrial.SPLIT:
		GameSession.progress.finish_bridge(120000, 0, path, BridgeTrial.BOTH)
		GameSession.progress.finish_bridge(100, 0, path, BridgeTrial.STREET)
	GameSession.pending_level_path = path
	GameSession.timed_run = timed
	GameSession.quick_line_goal = false
	var fixture := PlayerRuntimeFixture.new()
	var ok := fixture.setup(path)
	if ok:
		fixture.player.completed_tick.disconnect(fixture.main.get_node("SkateAudio").observe_tick)
		ok = scenario.call(fixture)
	fixture.tree.paused = false
	if is_instance_valid(fixture.main):
		fixture.main.free()
	fixture.teardown()
	GameSession.pending_level_path = old_path
	GameSession.timed_run = old_timed
	GameSession.quick_line_goal = old_line
	GameSession.progress = progress
	GameSession.stats.play = original
	return ok


func quick_lines() -> bool:
	return _exercise(BridgeTrial.COURSE, false, _bridge)


func _bridge(f: PlayerRuntimeFixture) -> bool:
	var hud: BridgeHud = f.player.bridge
	for i in 8:
		f.player._physics_process(DT)
	if not _labels.is_empty():
		return false
	var hand := Vector2(900, 460)
	for tick in 273:
		if tick in [0, 154]:
			hud._pointer(1, true, false, hand)
		if tick in [96, 189]:
			hud._pointer(1, false, false, hand + Vector2(0, -120 if tick == 96 else 120))
		f.player._physics_process(DT)
	if not hud.trial.finished or hud.trial.bank <= 0:
		return false
	hud._pointer(2, true, false, BridgeHud.RETRY.get_center())
	f.player._physics_process(DT)
	if _labels != ["Run:Start:BridgeRun", "FirstTrick:BridgeRun", "Run:Finish:BridgeRun:First"]:
		return false
	hud._pointer(1, true, false, hand)
	f.player._physics_process(DT)
	hud._pointer(2, true, false, BridgeHud.RETRY.get_center())
	f.player._physics_process(DT)
	if _labels.slice(3) != ["Run:Retry:BridgeRun:First:Within10s", "Run:Start:BridgeRun", "Run:Reset:BridgeRun"]:
		return false
	for i in 2:
		GameSession.stats.play.start_quick(BridgeTrial.COURSE, false, true)
		GameSession.stats.play.finish(50, 2)
	return _labels.slice(6) == ["Run:Start:Duel", "Run:Finish:Duel:Scored", "Run:Start:Duel", "Run:Finish:Duel:Scored"]


func match_clock() -> bool:
	return _exercise(GameSession.YARD_LEVEL, true, _match)


func _match(f: PlayerRuntimeFixture) -> bool:
	var hud: TrickMatchHud = f.main.get_node("TrickMatchHud")
	hud._physics_process(DT)
	if not _labels.is_empty():
		return false
	for i in TrickMatch.DURATION:
		f.player._physics_process(DT)
		hud._physics_process(DT)
	return f.tree.paused and _labels == ["Run:Start:TrickMatch", "Run:Finish:TrickMatch:Miss"]


func live_and_replay() -> bool:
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
	var ok := _exercise(GameSession.daily_spot.path, false, _live)
	if ok:
		GameSession.daily_replay = GameSession.daily_progress.record(GameSession.daily_day).replay
		ok = _exercise(GameSession.daily_spot.path, false, _replay)
	GameSession.daily_day = day
	GameSession.daily_spot = spot
	GameSession.daily_replay = replay
	GameSession.daily_progress = profile
	GameSession.skater_look = look
	return ok


func _live(f: PlayerRuntimeFixture) -> bool:
	var hud: DailySpotHud = f.main.get_node("DailySpotHud")
	for i in 10:
		f.player._physics_process(DT)
		hud._physics_process(DT)
	if not _labels.is_empty():
		return false
	Input.action_press("ollie")
	for i in DailyRun.DURATION:
		if i == 17:
			Input.action_release("ollie")
		f.player._physics_process(DT)
		hud._physics_process(DT)
	if not f.tree.paused or GameSession.daily_best() <= 0:
		return false
	return _labels == ["Run:Start:DailyPractice", "FirstTrick:DailyPractice", "Run:Finish:DailyPractice:First"]


func _replay(f: PlayerRuntimeFixture) -> bool:
	var hud: DailySpotHud = f.main.get_node("DailySpotHud")
	if not f.player.daily.watching:
		return false
	for i in f.player.daily.duration:
		f.player._physics_process(DT)
		hud._physics_process(DT)
	return f.tree.paused and not f.player.daily.invalid and _labels.is_empty()


func background() -> bool:
	var play := _watch()
	play.set_session(true)
	play.start("Tutorial")
	play.tutorial(SchoolMissions.ROLL, false)
	play.suspend()
	play.board(1, 2)
	play.set_session(true)
	play.tutorial(SchoolMissions.OLLIE | SchoolMissions.FLIP, true)
	play.leave()
	play.start_daily(false, true)
	play.suspend()
	play.set_session(true)
	play.finish(180, 100, 150)
	play.suspend()
	play.set_session(true)
	play.start_daily(false, true)
	return _labels == ["Run:Start:Tutorial", "Tutorial:RollBrake", "Tutorial:Ollie", "Tutorial:Flip",
			"Tutorial:Complete", "Run:Finish:Tutorial:Clear", "Run:Start:DailyRival",
			"Run:Finish:DailyRival:Beat", "Run:Start:DailyRival"]


func split_record() -> bool:
	return _exercise(BridgeTrial.SPLIT, false, _split)


func _split(f: PlayerRuntimeFixture) -> bool:
	var hud: BridgeHud = f.player.bridge
	var hand := Vector2(860, 405)
	f.player._physics_process(DT)
	for tick in 480:
		if tick == 0 or tick == 124:
			hud._pointer(2, true, false, hand)
		if tick == 96 or tick == 175:
			hud._pointer(2, false, false, hand + (Vector2.UP if tick == 96 else Vector2.DOWN) * 100)
		f.player._physics_process(DT)
		if hud.trial.finished:
			break
	return hud.trial.bank > 100 and hud.trial.bank < 120000 and hud._result_target() == 100 \
			and _labels.back() == "Run:Finish:NeonSplit:Best"
