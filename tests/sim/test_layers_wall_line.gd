extends RefCounted

const LAYERS := "res://levels/layers.ssk"
const Phase := WallReturnLine.Phase


func cases() -> Array:
	return ["natural_wall_return_replays", "another_wall_cannot_score", "spin_cancels_return",
			"interrupted_rollaway_cannot_score", "target_must_identify_a_wall"]


func run() -> bool:
	return natural_wall_return_replays() and another_wall_cannot_score() and spin_cancels_return() \
			and interrupted_rollaway_cannot_score() and target_must_identify_a_wall()


func _ride_to_wall(wrong := false) -> PlayerSim:
	var sim := PlayerSim.new()
	if not sim.setup_from_path(LAYERS) or sim.wall_return == null:
		return null
	for i in 120:
		var depth := 1.0 if wrong and i >= 60 else -1.0
		sim.set_input(Vector2(-1, depth), false, false)
		sim.tick()
		if not wrong and sim.wall_return.phase == Phase.APPROACH:
			break
	var steering := Vector2.RIGHT
	for i in 180:
		if not wrong and sim.wall_return.phase == Phase.CLIMB:
			steering = Vector2.ZERO
		sim.set_input(steering, false, false)
		sim.tick()
		var state := sim.state
		if state.is_hanging() and sim.model.walls.has(sim.model.edges[state.hang_edge_id].from_surface_id):
			return sim
	return null


func _coast(sim: PlayerSim, count: int) -> void:
	for i in count:
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()


func natural_wall_return_replays() -> bool:
	var sim := _ride_to_wall()
	if sim == null or sim.wall_return.phase != Phase.AIR_OUT or not sim.start_recording():
		return false
	for i in 100:
		_coast(sim, 1)
		if sim.wall_return.phase == Phase.REMOUNT:
			break
	if sim.wall_return.phase != Phase.REMOUNT or sim.state.surface_id != sim.wall_return.wall.id:
		return false
	for i in 100:
		_coast(sim, 1)
		if sim.wall_return.phase == Phase.COMPLETE:
			break
	var recording := sim.stop_recording()
	var replay := PlayerSim.new()
	return sim.wall_return.phase == Phase.COMPLETE and sim.state.is_grounded() \
			and sim.model.patches[sim.state.surface_id].kind == SimKinds.SurfaceKind.FLOOR and sim.state.tangent_velocity.x < 0.0 \
			and replay.setup_from_model(sim.model) and SimTrace.replay(recording, replay).get("ok", false) \
			and replay.gameplay_hash() == sim.gameplay_hash()


func another_wall_cannot_score() -> bool:
	var sim := _ride_to_wall(true)
	if sim == null or sim.model.edges[sim.state.hang_edge_id].from_surface_id == sim.wall_return.wall.id:
		return false
	_coast(sim, 120)
	return sim.wall_return.phase == Phase.FIND_BOWL


func spin_cancels_return() -> bool:
	var sim := _ride_to_wall()
	if sim == null:
		return false
	sim.set_input(Vector2.ZERO, false, false, false, false, true)
	sim.tick()
	_coast(sim, 110)
	return sim.wall_return.phase == Phase.MISSED


func interrupted_rollaway_cannot_score() -> bool:
	var sim := _ride_to_wall()
	if sim == null:
		return false
	for i in 120:
		_coast(sim, 1)
		if sim.wall_return.phase == Phase.REMOUNT and sim.model.patches.has(sim.state.surface_id):
			break
	if sim.wall_return.phase != Phase.REMOUNT or not sim.model.patches.has(sim.state.surface_id):
		return false
	sim.begin_fall()
	_coast(sim, 130)
	return sim.wall_return.phase == Phase.MISSED


func target_must_identify_a_wall() -> bool:
	var text := FileAccess.get_file_as_string(LAYERS).replace("wall_return 20 21", "wall_return 19 21")
	var model := IdlCompiler.compile_text(text)
	return model.compile_errors.size() == 1 and "must identify a compiled wall" in model.compile_errors[0]
