extends RefCounted

const DT := SimTolerances.FIXED_DT
const HAND := Vector2(920, 450)


func cases() -> Array:
	return ["three_each", "sharing_one_course"]


func run() -> bool:
	return three_each() and sharing_one_course()


func three_each() -> bool:
	var game := QuickDuel.new()
	for points in [1800, 1220, 1030, 1800, 980, 1350]:
		if game.finished() or game.player() != game.turns % 2 or game.attempt() != 1 + (game.turns >> 1):
			return false
		game.bank(points)
	game.bank(9000)
	if not game.finished() or game.winner() != -1 or game.best != [1800, 1800]:
		return false
	game.rematch()
	if game.player() != 1 or game.turns != 0 or game.best != [0, 0]:
		return false
	for points in [110, 500, 840, 770, 0, 0]:
		game.bank(points)
	return game.finished() and game.winner() == 1 and game.best == [770, 840]


func sharing_one_course() -> bool:
	var profile := GameSession.progress
	var previous := GameSession.pending_level_path
	var goals := GameSession.quick_line_goal
	var timed := GameSession.timed_run
	GameSession.pending_level_path = BridgeTrial.SPLIT
	GameSession.progress = ParkProgress.new("")
	GameSession.progress.finish_bridge(300, BridgeTrial.STREET, BridgeTrial.SPLIT, BridgeTrial.STREET)
	GameSession.quick_line_goal = true
	GameSession.timed_run = false
	var fixture := PlayerRuntimeFixture.new()
	var ok := fixture.setup(BridgeTrial.SPLIT) and _play(fixture)
	fixture.teardown()
	GameSession.quick_line_goal = goals
	GameSession.progress = profile
	GameSession.pending_level_path = previous
	GameSession.timed_run = timed
	return ok


func _play(fixture: PlayerRuntimeFixture) -> bool:
	var player: Node = fixture.player
	player.completed_tick.disconnect(fixture.main.get_node("SkateAudio").observe_tick)
	var hud: BridgeHud = player.bridge
	player._physics_process(DT)
	hud._touch = true
	hud._pointer(9, true, false, BridgeHud.DUEL.get_center())
	hud._pointer(9, false, false, BridgeHud.DUEL.get_center())
	if hud.duel != null:
		return false
	player._physics_process(DT)
	if hud.duel == null or hud.trial.started:
		return false
	hud._pointer(1, true, false, HAND)
	for tick in 70:
		player._physics_process(DT)
	# A fresh press after interruption belongs to the next line, even
	# when both events arrive before the next physics tick.
	hud.interrupt()
	hud._pointer(3, true, false, HAND)
	player._physics_process(DT)
	if not hud._held or hud._finger != 3 or not hud.trial.started or hud.duel.turns:
		return false
	hud._pointer(3, false, true, HAND)
	player._physics_process(DT)
	if hud.duel.turns or hud.trial.started:
		return false
	for i in 6:
		# A thumb still resting on the left at landing must not own the
		# next player's steering.
		hud._pointer(7, true, false, Vector2(360, 370))
		if hud._steering_finger != 7:
			return false
		var release := 175 if i % 2 == 0 else 194
		for tick in 320:
			if tick in [0, 150]:
				hud._pointer(1, true, false, HAND)
			# On the last turn hold the second press through the landing.
			if tick == 96 or (i != 5 and tick == release):
				hud._pointer(1, false, false, HAND + Vector2.UP * 100)
			player._physics_process(DT)
		if not hud.trial.finished or hud.trial.bank < 3000 or hud.duel.turns != i + 1 or hud._steering_finger != -1:
			return false
		hud._pointer(7, false, false, Vector2(360, 370))
		if i == 5:
			if not hud._held:
				return false
			hud._pointer(1, false, true, HAND)
		else:
			hud.interrupt()
		player._physics_process(DT)
		if not hud.trial.finished or hud.duel.turns != i + 1 or not hud._between_runs():
			return false
	if hud.duel.winner() != 1:
		return false
	# A canceled rematch press before the next tick must keep both scores.
	var scores := hud.duel.best.duplicate()
	hud._pointer(2, true, false, HAND)
	hud._pointer(2, false, true, HAND + Vector2.UP * 120)
	player._physics_process(DT)
	if not hud.trial.finished or not hud.duel.finished() or hud.duel.best != scores or hud.reset_pending():
		return false
	# The rematch lead changes, and the first new press rolls immediately.
	hud._pointer(2, true, false, HAND)
	player._physics_process(DT)
	if not hud.trial.started or hud.duel.turns or hud.duel.player() != 1:
		return false
	hud._pointer(2, false, true, HAND)
	player._physics_process(DT)
	hud._pointer(1, true, false, BridgeHud.RETRY.get_center())
	player._physics_process(DT)
	var saved := GameSession.progress.bridge_record(BridgeTrial.SPLIT)
	return hud.duel == null and not hud.trial.started and hud._line \
			and saved == {"best": 300, "marks": BridgeTrial.STREET} \
			and GameSession.progress.split_best(true) == 300 and GameSession.progress.split_best(false) == 0
