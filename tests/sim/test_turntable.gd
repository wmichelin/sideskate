extends RefCounted
## Lines ridden from the real spawn with the normal steering sampler.

const FLICKS := {
	88: TrickRun.Kind.HEELFLIP, 164: TrickRun.Kind.IMPOSSIBLE, 379: TrickRun.Kind.KICKFLIP,
}


func cases() -> Array:
	return ["opening_line", "diagonal_link", "hold_and_carve"]


func run() -> bool:
	for name in cases():
		if not call(name):
			return false
	return true


func _park() -> PlayerSim:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FileAccess.get_file_as_string(GameSession.TURNTABLE_LEVEL)):
		return null
	if sim.model.plaza == null or sim.goals == null or sim.model.name != ParkGoals.TURNTABLE:
		return null
	return sim


func _tick(sim: PlayerSim, input: SteeringInput, heading: Vector2, axis: Vector2, hold: bool,
		release: bool, flick := TrickRun.NONE) -> Vector2:
	input.sample(sim, axis, false, heading, hold)
	sim.set_input(input.wish, input.transfer, false, hold, release, input.spin < 0, input.spin > 0,
			false, false, 0.0, flick, Vector2.ZERO, TrickRun.NONE, input.turn, 0.0, input.stick_held, true)
	sim.tick()
	return SteeringInput.travel_direction(sim, heading)


func opening_line() -> bool:
	# A plain lift from the starting curb reaches the mint bar. Allow
	# a timing window on either side of the painted chevrons.
	for pop: int in [77, 79, 88, 98, 109]:
		var sim := _park()
		if not sim:
			return false
		var input := SteeringInput.new()
		var heading := Vector2.RIGHT
		for tick in 162:
			var hold := (tick >= 8 and tick < pop) or tick >= pop + 12
			heading = _tick(sim, input, heading, Vector2.ZERO, hold, tick == pop)
			if sim.state.falling or not sim.state.alive:
				return false
		if not sim.state.is_grinding() or sim.model.rails[sim.state.grind_rail_id].curb:
			return false
		if sim.tricks.rails.size() != 2 or absf(sim.state.grind_along) < 679.0:
			return false
	return true


func diagonal_link() -> bool:
	var sim := _park()
	if not sim:
		return false
	var input := SteeringInput.new()
	var heading := Vector2.RIGHT
	var bars := {}
	for tick in 461:
		var hold := (tick >= 8 and tick < 88) or (tick >= 101 and tick < 164) or (tick >= 171 and tick < 379)
		# Turn through the manual, then let the diagonal curb take the board.
		var axis := Vector2.RIGHT * (103.0 / 108.0) if tick >= 276 and tick < 334 else Vector2.ZERO
		heading = _tick(sim, input, heading, axis, hold, tick in FLICKS, FLICKS.get(tick, TrickRun.NONE))
		if sim.state.falling or not sim.state.alive:
			return false
		if sim.state.is_grinding():
			bars[sim.state.grind_rail_id] = true
		if tick == 320 and sim.tricks.stance != TrickRun.Stance.MANUAL:
			return false
		if tick == 369:
			if not sim.state.is_grinding() or heading.dot(Vector2(-1, -1).normalized()) < 0.999:
				return false
			var copy := _park()
			if not copy.restore_snapshot(sim.gameplay_snapshot()) or copy.gameplay_hash() != sim.gameplay_hash():
				return false
			sim = copy
	return bars.size() == 4 and sim.goals.medals == 7 and sim.tricks.best_combo > 18000 \
			and sim.tricks.best_combo == sim.tricks.score


func hold_and_carve() -> bool:
	var sim := _park()
	if not sim:
		return false
	var input := SteeringInput.new()
	var heading := Vector2.RIGHT
	var high := false
	for tick in 650:
		heading = _tick(sim, input, heading, Vector2.ZERO, true, false)
		if sim.state.falling or not sim.state.alive:
			return false
		if tick > 300:
			high = high or sim.state.position.z > 120
			if sim.tricks.stance != TrickRun.Stance.MANUAL or sim.state.tangent_velocity.length() < 679.0:
				return false
	return high and heading.x < -0.9
