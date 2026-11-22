extends RefCounted
## Enter through the release menu; attempt another wall and a spun air-out before a clean return.

const LEVEL := "res://levels/layers.ssk"
const Phase := WallReturnLine.Phase
var host


func run(driver) -> void:
	host = driver
	await host._release_all()
	host._stop_recording()
	GameSession.return_to_menu()
	if not await host._scene_ready(GameSession.MENU_SCENE):
		return
	var menu: Node = host.get_tree().current_scene
	for i in menu.get_node("%LevelList").get_child_count():
		if _layers_selected():
			break
		await host._tap(KEY_S)
	if not host._check("wall_return:selected_layers", _layers_selected()):
		return
	await host._capture("wall-return-menu")
	host._key(KEY_ENTER, true)
	await host._ticks(1)
	host._key(KEY_ENTER, false)
	if not host._check("wall_return:from_menu", await host._until(func():
			return host._sim() != null and GameSession.pending_level_path == LEVEL, 120)):
		return
	var sim: PlayerSim = host._sim()
	if not host._check("wall_return:authored_spawn", sim.wall_return != null and _fresh(sim)):
		return
	host._check_scene("load:" + LEVEL)
	host._start_recording()
	await host._capture("3d" if host.report.scenario == "wall-return" else "wall-return-start")
	if not await _wrong_wall(sim):
		return
	sim = await _retry(sim)
	if sim == null or not await _ride_to_gold(sim, false):
		return
	host._key(KEY_Q, true)
	await host._ticks(3)
	host._key(KEY_Q, false)
	if not host._check("wall_return:spin_cancels", sim.wall_return.phase == Phase.MISSED
			and "Line missed" in _hint(), host._snapshot()):
		return
	await host._capture("wall-return-missed")
	sim = await _retry(sim)
	if sim == null or not await _ride_to_gold(sim, true):
		return
	var apex: bool = await host._until(func(): return sim.state.is_hanging() and sim.state.velocity.z <= 0.0, 90)
	if not host._check("wall_return:above_marked_lip", apex and sim.state.position.z >
			sim.wall_return.wall.height_at_u(sim.state.position.y, 1.0) + 25.0, host._snapshot()):
		return
	await host._capture("wall-return-air", func(): return sim.wall_return.phase == Phase.AIR_OUT)
	if not host._check("wall_return:source_wall_without_fall", await host._until(
			func(): return sim.state.is_grounded(), 120) and sim.wall_return.phase == Phase.REMOUNT
			and sim.state.surface_id == sim.wall_return.wall.id and sim.state.tangent_velocity.x < -100.0
			and not sim.state.falling and "Wall remount" in _hint(), host._snapshot()):
		return
	host._checkpoint("wall_return_remount")
	await host._capture("wall-return-contact")
	if not host._check("wall_return:green_roll_away", await host._until(
			func(): return sim.wall_return.phase == Phase.COMPLETE, 120) and sim.state.is_grounded()
			and sim.state.alive and not sim.state.falling and sim.state.tangent_velocity.x < 0.0
			and _title() == "Clean wall return", host._snapshot()):
		return
	host._checkpoint("wall_return_floor")
	await host._capture("wall-return-floor")


func _layers_selected() -> bool:
	var focused := host.get_viewport().gui_get_focus_owner() as Button
	return focused != null and focused.text.to_lower() == "layers"


func _fresh(sim: PlayerSim) -> bool:
	return sim.wall_return.phase == Phase.FIND_BOWL and absf(sim.state.position.x - sim.model.spawn_x) < 0.01 \
			and absf(sim.state.position.y - sim.model.spawn_z) < 0.01 and "down-left" in _hint()


func _wrong_wall(sim: PlayerSim) -> bool:
	await host._until(func(): return sim.state.tick >= 30, 60)
	host._key(KEY_A, true)
	host._key(KEY_S, true)
	await host._ticks(60)
	host._key(KEY_S, false)
	host._key(KEY_W, true)
	await host._ticks(60)
	host._key(KEY_A, false)
	host._key(KEY_W, false)
	host._key(KEY_D, true)
	var reached: bool = await host._until(func():
		return sim.state.is_hanging() and sim.model.walls.has(sim.model.edges[sim.state.hang_edge_id].from_surface_id), 180)
	host._key(KEY_D, false)
	if not host._check("wall_return:other_wall_air", reached and
			sim.model.edges[sim.state.hang_edge_id].from_surface_id != sim.wall_return.wall.id
			and sim.wall_return.phase == Phase.FIND_BOWL, host._snapshot()):
		return false
	var other: String = sim.model.edges[sim.state.hang_edge_id].from_surface_id
	var landed: bool = await host._until(func(): return sim.state.is_grounded(), 120)
	if not host._check("wall_return:other_wall_uncredited", landed and sim.state.surface_id == other
			and not sim.state.falling and sim.wall_return.phase == Phase.FIND_BOWL, host._snapshot()):
		return false
	await host._capture("wall-return-other-wall")
	return true


func _retry(old: PlayerSim) -> PlayerSim:
	host._stop_recording()
	host._key(KEY_BACKSPACE, true)
	var changed: bool = await host._until(func(): return host._sim() != null and host._sim() != old, 120)
	host._key(KEY_BACKSPACE, false)
	if not host._check("wall_return:one_action_retry", changed):
		return null
	var sim: PlayerSim = host._sim()
	await host._ticks(1)
	if not host._check("wall_return:fresh_after_retry", _fresh(sim), host._snapshot()):
		return null
	host._start_recording()
	return sim


func _ride_to_gold(sim: PlayerSim, photograph: bool) -> bool:
	await host._until(func(): return sim.state.tick >= 30, 60)
	host._key(KEY_A, true)
	host._key(KEY_S, true)
	var reached: bool = await host._until(func(): return sim.wall_return.phase == Phase.APPROACH, 180)
	host._key(KEY_A, false)
	host._key(KEY_S, false)
	host._key(KEY_D, true)
	if not host._check("wall_return:approach_prompt", reached and "Hold right" in _hint(), host._snapshot()):
		return false
	if photograph:
		await host._capture("wall-return-approach")
	reached = await host._until(func(): return sim.wall_return.phase == Phase.CLIMB, 180)
	host._key(KEY_D, false)
	if not host._check("wall_return:coast_prompt", reached and "Release steering" in _hint()):
		return false
	reached = await host._until(func(): return sim.state.is_hanging(), 120)
	return host._check("wall_return:deck_backed_air_out", reached and sim.wall_return.phase == Phase.AIR_OUT
			and sim.model.edges[sim.state.hang_edge_id].from_surface_id == sim.wall_return.wall.id
			and sim.wall_return.wall.contains_z(sim.state.position.y) and "Stay neutral" in _hint(), host._snapshot())


func _hint() -> String:
	return host.get_tree().current_scene.get_node("LineGuide/%Hint").text


func _title() -> String:
	return host.get_tree().current_scene.get_node("LineGuide/%Title").text
