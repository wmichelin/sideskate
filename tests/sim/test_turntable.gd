extends RefCounted
## Lines ridden from the real spawn with the normal steering sampler.

const FLICKS := {
	88: TrickRun.Kind.HEELFLIP, 164: TrickRun.Kind.IMPOSSIBLE, 379: TrickRun.Kind.KICKFLIP,
}


var _model: ParkModel


func cases() -> Array:
	return ["opening_line", "across_boxes", "square_line", "diagonal_link", "hold_and_carve",
		"rim_geometry", "wallrides", "wall_pop", "wall_ends", "wall_catch", "wall_line",
		"quarter_geometry", "quarter_carve", "quarter_edges", "quarter_pop", "quarter_snapshot"]


func run() -> bool:
	for name in cases():
		if not call(name):
			return false
	return true


func _park() -> PlayerSim:
	if _model == null:
		_model = IdlCompiler.compile_path(GameSession.TURNTABLE_LEVEL)
	var sim := PlayerSim.new()
	if not sim.setup_from_model(_model):
		return null
	if sim.model.plaza == null or sim.goals == null or sim.model.name != ParkGoals.TURNTABLE:
		return null
	return sim


func _tick(sim: PlayerSim, input: SteeringInput, heading: Vector2, axis: Vector2, hold: bool,
		release := false, flick := TrickRun.NONE) -> Vector2:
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
		for side: float in [-1.0, 1.0]:
			var dir := rail.axis.orthogonal() * side
			var slope := bowl.sample(center - dir * bowl.box_width * 0.6)
			if slope.z <= 0.0 or slope.z >= rail.base_height or Vector2(slope.x, slope.y).dot(dir) <= 0:
				return false
			for fraction: float in [0.25, 0.75]:
				for held in [true, false]:
					for landing in [false, true]:
						if not _square_approach(rail, fraction, dir, held, landing):
							print("Missed low bar ", rail.id, " ", fraction, " ", dir, " held=", held, " landing=", landing)
							return false
	return true


func _square_approach(rail: RailSurface, fraction: float, dir: Vector2, held: bool, landing: bool) -> bool:
	var sim := _park()
	var input := SteeringInput.new()
	var p := rail.at(fraction * rail.span())
	var start := Vector2(p.x, p.y) - dir * (9.0 if landing else 155.0)
	var s := sim.state
	s.position = Vector3(start.x, start.y, sim.model.plaza.height_at(start.x, start.y))
	if landing:
		s.surface_id = ""
		s.mode = SimState.Mode.AIRBORNE
		s.position.z = rail.top_height + 4.0
		s.velocity = Vector3(dir.x * sim.max_speed, dir.y * sim.max_speed, -680)
	else:
		s.tangent_velocity = dir * sim.max_speed
	var sign_along := 1.0 if fraction < 0.5 else -1.0
	for tick in 21:
		var heading := _tick(sim, input, dir, Vector2.ZERO, held)
		if s.is_grinding():
			return s.surface_id == rail.id and s.grind_along * sign_along > 630.0 \
					and heading.dot(rail.axis) * sign_along > 0.999
		if s.falling or landing:
			return false
	return false


func square_line() -> bool:
	# From spawn carry the first curb into a manual, then steer left.
	# The horizontal edge turns us directly into the next vertical curb.
	var run := _park()
	var input := SteeringInput.new()
	var heading := Vector2.RIGHT
	for tick in 310:
		var prev := heading
		var riding := run.state.is_grinding()
		var axis := Vector2.LEFT if tick >= 85 and tick < 132 else Vector2.ZERO
		heading = _tick(run, input, heading, axis, true)
		if not riding and run.state.is_grinding():
			var rail: RailSurface = run.model.rails[run.state.surface_id]
			if rail.curb and absf(prev.dot(rail.axis)) < 0.01:
				return heading.dot(prev) < 0.01 and absf(run.state.grind_along) > 675.0
	return false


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


func rim_geometry() -> bool:
	var sim := _park()
	if sim == null or sim.model.plaza.rim_walls.size() != 4:
		return false
	var bowl := sim.model.plaza
	var count := 0
	for part in CompiledParkMeshBuilder.build_parts(sim.model):
		if part.material_key != "rim_wall":
			continue
		count += 1
		for v in part.faces:
			var p := WorldSpace.world_to_logical(v)
			var radial := Vector2(p.x, p.z) - bowl.center
			if absf(radial.length() - bowl.wall_radius()) > 0.01 or bowl.wall_gap(radial.angle()) > 0.0001:
				return false
			if p.height < bowl.wall_base() - 0.01 or p.height > bowl.wall_base() + PlazaBowl.WALL_HEIGHT + 0.01:
				return false
	return count == bowl.rim_walls.size()


func _at_wall(angle: float, sense: float, speed := 640.0) -> PlayerSim:
	var sim := _park()
	var bowl := sim.model.plaza
	var n := Vector2.from_angle(angle)
	var pos := bowl.center + n * (bowl.wall_radius() - WallrideSolver.CLEARANCE)
	sim.state.position = Vector3(pos.x, pos.y, bowl.wall_base())
	sim.state.tangent_velocity = Vector2(-n.y, n.x) * (sense * speed)
	return sim


func wallrides() -> bool:
	for arc in _park().model.plaza.rim_walls:
		for sense: float in [1.0, -1.0]:
			var angle := arc.x - sense * 0.12
			var sim := _at_wall(angle, sense)
			var bowl := sim.model.plaza
			var input := SteeringInput.new()
			var heading := sim.state.tangent_velocity.normalized()
			var peak := 0.0
			for tick in 80:
				var steer := Vector2.RIGHT * sense if tick < 8 else Vector2.ZERO
				heading = _tick(sim, input, heading, steer, true)
				var state := sim.state
				if state.falling or not state.alive:
					return false
				if tick == 20:
					var copy := _park()
					if not copy.restore_snapshot(sim.gameplay_snapshot()) or copy.gameplay_hash() != sim.gameplay_hash():
						return false
					sim = copy
				if tick in [4, 20, 43] and not state.is_wallriding():
					return false
				if state.is_wallriding():
					var radial := Vector2(state.position.x, state.position.y) - bowl.center
					var distance := bowl.wall_radius() - radial.length()
					if absf(distance - WallrideSolver.CLEARANCE) > 0.01 or absf(heading.dot(radial.normalized())) > 0.001:
						return false
					if state.tangent_velocity.length() < 639.9 or signf(radial.cross(heading)) != sense:
						return false
					peak = maxf(peak, state.position.z - bowl.wall_base())
			if peak < 130.0 or not sim.state.is_grounded() or sim.tricks.parts != ["Wallride", "Manual"]:
				return false
	return true


func wall_pop() -> bool:
	for sense: float in [1.0, -1.0]:
		var sim := _at_wall(PI, sense)
		var input := SteeringInput.new()
		var heading := sim.state.tangent_velocity.normalized()
		for tick in 24:
			heading = _tick(sim, input, heading, Vector2.RIGHT * sense, true)
		if not sim.state.is_wallriding():
			return false
		var speed := sim.state.tangent_velocity.length()
		_tick(sim, input, heading, Vector2.ZERO, false, true)
		var v := sim.state.velocity
		var away := Vector2(v.x, v.y)
		if not sim.state.is_airborne() or v.z <= 0 or absf(away.length() - speed) > 0.01 or away.x < 140:
			return false
	return true


func wall_ends() -> bool:
	for sense: float in [1.0, -1.0]:
		for start: float in [0.23, 0.29, 0.36]:
			var sim := _at_wall(start * sense, sense)
			var input := SteeringInput.new()
			var heading := sim.state.tangent_velocity.normalized()
			for tick in 20:
				heading = _tick(sim, input, heading, Vector2.RIGHT * sense, true)
			if start < 0.24:
				if not sim.state.is_airborne() or sim.tricks.parts != ["Wallride"]:
					return false
			elif not sim.state.is_grounded() or sim.tricks.parts.has("Wallride"):
				return false
	return true


func wall_catch() -> bool:
	for sense: float in [-1.0, 1.0]:
		for test in ["angled", "parallel", "above", "slow", "locked"]:
			var sim := _at_wall(0.0, sense)
			var bowl := sim.model.plaza
			var state := sim.state
			state.mode = SimState.Mode.AIRBORNE
			state.surface_id = ""
			state.position.x -= 3.0
			state.position.z += 48.0
			state.velocity = Vector3(120.0, sense * 580.0, -80.0)
			state.tangent_velocity = Vector2.ZERO
			match test:
				"parallel": state.velocity.x = 0.0
				"above": state.position.z += PlazaBowl.WALL_HEIGHT
				"slow": state.velocity.y *= 0.1
				"locked":
					state.wall_side = sense
					state.wall_push = WallrideSolver.PUSH_TIME
					state.wall_exit_id = bowl.surface_id
			var input := SteeringInput.new()
			for i in 3:
				_tick(sim, input, Vector2.DOWN * sense, Vector2.ZERO, false)
			if state.is_wallriding() != (test == "angled"):
				return false
	return true


func wall_line() -> bool:
	# One right turn after the opening curb. Flick off, then catch a manual.
	var sim := _park()
	var input := SteeringInput.new()
	var heading := Vector2.RIGHT
	for tick in 480:
		var steer := Vector2.RIGHT * 0.8 if tick >= 360 and tick < 380 else Vector2.ZERO
		var flick := TrickRun.Kind.HEELFLIP if tick == 390 else TrickRun.NONE
		heading = _tick(sim, input, heading, steer, tick < 390 or tick >= 399, tick == 390, flick)
		if sim.state.falling or sim.tricks.score != 0:
			return false
	return sim.tricks.parts.slice(-4) == ["Manual", "Wallride", "Heelflip", "Manual"] \
			and sim.tricks.combo().total >= 18000


func quarter_geometry() -> bool:
	var sim := _park()
	var bowl := sim.model.plaza
	var count := 0
	for part in CompiledParkMeshBuilder.build_parts(sim.model):
		if part.material_key != "rim_quarter":
			continue
		count += 1
		for v in part.faces:
			var p := WorldSpace.world_to_logical(v)
			if not bowl.contains(Vector2(p.x, p.z)) or absf(p.height - bowl.height_at(p.x, p.z)) > 0.02:
				return false
	var n := Vector2.from_angle(bowl.rim_quarters[0].x)
	var toe := bowl.sample(bowl.center + n * bowl.radius)
	var lip := bowl.sample(bowl.center + n * bowl.quarter_point(PlazaBowl.LIP).x)
	return count == 4 and absf(toe.x / n.x - 2.0 * PlazaBowl.RIM_RISE) < 0.001 \
			and lip.x / n.x > 12.0 and lip.z - toe.z > 150.0


func _approach(angle: float, tilt: float) -> PlayerSim:
	var sim := _park()
	var bowl := sim.model.plaza
	var n := Vector2.from_angle(angle)
	var pos := bowl.center + n * (bowl.radius - 345.0)
	sim.state.position = Vector3(pos.x, pos.y, bowl.sample(pos).z)
	sim.state.tangent_velocity = n.rotated(tilt) * sim.max_speed
	return sim


func quarter_carve() -> bool:
	for arc in _park().model.plaza.rim_quarters:
		for turn: float in [-0.38, 0.0, 0.38]:
			var sim := _approach(arc.x, turn)
			var bowl := sim.model.plaza
			var input := SteeringInput.new()
			var heading := sim.state.tangent_velocity.normalized()
			var launch := Vector2.ZERO
			var peak := 0.0
			var returned := false
			for tick in 185:
				var before := sim.state.position
				heading = _tick(sim, input, heading, Vector2.ZERO, true)
				var s := sim.state
				var p := Vector2(s.position.x, s.position.y)
				if s.falling or not s.alive or not bowl.contains(p) or absf(s.position.z - before.z) > 16.0:
					return false
				if s.is_grounded() and absf(s.position.z - bowl.sample(p).z) > 0.02:
					return false
				if s.quarter_speed > 0.0:
					if launch == Vector2.ZERO:
						launch = p - bowl.center
					peak = maxf(peak, s.position.z)
				elif launch != Vector2.ZERO and not returned:
					var radial := p - bowl.center
					if not s.is_grounded() or heading.dot(radial.normalized()) >= -0.5:
						return false
					if turn != 0.0 and launch.angle_to(radial) * signf(turn) < 0.035:
						return false
					returned = true
				if returned and p.distance_to(bowl.center) < bowl.radius - 340:
					break
			if not returned or peak < bowl.quarter_point(PlazaBowl.LIP).y + 70.0 \
					or sim.state.tangent_velocity.length() < 670.0 or sim.tricks.parts != ["Revert", "Manual"]:
				return false
	return true


func quarter_edges() -> bool:
	for side: float in [-1, 1]:
		for distance: float in [0.02, 0.12, 0.32]:
			var sim := _approach(PI * 0.25 + side * distance, side * 0.63)
			var bowl := sim.model.plaza
			var input := SteeringInput.new()
			var heading := sim.state.tangent_velocity.normalized()
			for tick in 210:
				heading = _tick(sim, input, heading, Vector2.ZERO, true)
				var s := sim.state
				var p := Vector2(s.position.x, s.position.y)
				if s.falling or not s.alive or not bowl.contains(p) or s.position.z < bowl.sample(p).z - 0.02:
					return false
				if bowl.wall_gap((p - bowl.center).angle()) <= 0.0 and p.distance_to(bowl.center) >= bowl.wall_radius():
					return false
			if sim.state.is_grounded() and sim.state.tangent_velocity.length() < 500:
				return false
	return true


func quarter_pop() -> bool:
	# Flick on approach, partway up the face or just after a natural crest.
	for tick_to_pop: int in [26, 39, 53]:
		var sim := _approach(PI * 0.25, -0.10)
		var input := SteeringInput.new()
		var heading := sim.state.tangent_velocity.normalized()
		for tick in 152:
			var flick := tick == tick_to_pop
			if flick and tick == 53 and not sim.quarter_release():
				return false
			heading = _tick(sim, input, heading, Vector2.ZERO, tick < tick_to_pop or tick >= tick_to_pop + 8,
					flick, TrickRun.Kind.KICKFLIP if flick else TrickRun.NONE)
			if flick and (sim.state.quarter_speed <= 0 or sim.quarter_release()):
				return false
			if sim.state.falling or not sim.state.alive:
				return false
		if sim.tricks.parts.slice(0, 3) != ["Kickflip", "Revert", "Manual"]:
			return false
	return true


func quarter_snapshot() -> bool:
	var sim := _approach(-PI * 0.75, 0.40)
	var input := SteeringInput.new()
	var heading := sim.state.tangent_velocity.normalized()
	for i in 62:
		heading = _tick(sim, input, heading, Vector2.ZERO, true)
	if sim.state.quarter_speed == 0.0:
		return false
	var saved := sim.gameplay_snapshot()
	var copy := _park()
	if not copy.restore_snapshot(saved) or sim.gameplay_hash() != copy.gameplay_hash():
		return false
	for i in 84:
		heading = _tick(sim, input, heading, Vector2.ZERO, true)
		copy.restore_input(sim.input_snapshot())
		copy.tick()
	if sim.gameplay_hash() != copy.gameplay_hash() or copy.state.quarter_speed > 0.0:
		return false
	saved.state.position = Vector3.ZERO
	return not copy.restore_snapshot(saved)
