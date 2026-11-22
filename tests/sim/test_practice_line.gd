extends RefCounted

const PRACTICE := "res://levels/first_line.ssk"


func cases() -> Array:
	return ["clean_line_replays_from_rail", "interrupted_line_stays_missed"]


func run() -> bool:
	return clean_line_replays_from_rail() and interrupted_line_stays_missed()


func _ride_to_rail() -> PlayerSim:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(PRACTICE)) or sim.rail_line == null:
		return null
	var stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w)
	for tick in 90:
		sim.set_input(Vector2.RIGHT, false, false, true)
		sim.tick()
		if sim.state.position.x >= stripe:
			break
	sim.set_input(Vector2.ZERO, false, false, false, true, false, false, true)
	sim.tick()
	for tick in 90:
		sim.set_input(Vector2.ZERO, false, false, false, false, false, false, true)
		sim.tick()
		if sim.state.is_grinding():
			return sim
	return null


func clean_line_replays_from_rail() -> bool:
	var sim := _ride_to_rail()
	if sim == null or sim.rail_line.phase != RailLine.Phase.GRIND or not sim.start_recording():
		return false
	for tick in 160:
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
		if sim.rail_line.phase == RailLine.Phase.COMPLETE:
			break
	var session := sim.stop_recording()
	var replay := PlayerSim.new()
	if not replay.setup_from_model(sim.model) or not SimTrace.replay(session, replay).get("ok", false):
		return false
	return sim.rail_line.phase == RailLine.Phase.COMPLETE and replay.gameplay_hash() == sim.gameplay_hash()


func interrupted_line_stays_missed() -> bool:
	var sim := _ride_to_rail()
	if sim == null:
		return false
	sim.begin_fall()
	for tick in 150:
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
	return sim.rail_line.phase == RailLine.Phase.MISSED and not sim.state.falling
