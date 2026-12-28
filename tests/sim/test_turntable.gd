extends RefCounted
## Lines ridden from the real spawn with the normal steering sampler.

const FLICKS := {
	88: TrickRun.Kind.HEELFLIP, 164: TrickRun.Kind.IMPOSSIBLE, 379: TrickRun.Kind.KICKFLIP,
}


func cases() -> Array:
	return ["opening_line", "across_boxes", "diagonal_link", "hold_and_carve"]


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
	for pop: int in [65, 77, 79, 88, 98, 109, 119]:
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
		# The earliest hop lands back on the same curb before the approach.
		var contacts := 3 if pop == 65 else 2
		if sim.tricks.score != 0 or sim.tricks.rails.size() != contacts or absf(sim.state.grind_along) < 679.0:
			return false
	return true


func across_boxes() -> bool:
	var sim := _park()
	if not sim or sim.model.plaza.boxes.is_empty():
		return false
	var bowl := sim.model.plaza
	for rail in bowl.boxes:
		var p := rail.at(rail.span() * 0.5)
		var center := Vector2(p.x, p.y)
		if bowl.sample(center) != Vector3(0, 0, rail.top_height - RailSurface.CURB_HEIGHT):
			return false
		var across := rail.axis.orthogonal()
		for side: float in [-1.0, 1.0]:
			var dir := across * side
			var slope := bowl.sample(center - dir * bowl.box_width * 0.6)
			if slope.z <= 0.0 or slope.z >= rail.base_height or Vector2(slope.x, slope.y).dot(dir) <= 0:
				return false
			# Roll across on the pavement and also land directly over the cap.
			for jump in [true, false]:
				var run := _park()
				var input := SteeringInput.new()
				var start := center - dir * 155.0
				run.state.position = Vector3(start.x, start.y, bowl.height_at(start.x, start.y))
				run.state.tangent_velocity = dir * run.max_speed
				if jump:
					run.state.surface_id = ""
					run.state.mode = SimState.Mode.AIRBORNE
					run.state.position.z = 110.0
					run.state.velocity = Vector3(dir.x * run.max_speed, dir.y * run.max_speed, -80)
					run.state.tangent_velocity = Vector2.ZERO
				for tick in 28:
					var heading := _tick(run, input, dir, Vector2.ZERO, true, false)
					if heading.dot(dir) < 0.999 or run.state.is_grinding() or run.state.falling:
						return false
				if not run.state.is_grounded() or run.state.tangent_velocity.dot(dir) < 679:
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
