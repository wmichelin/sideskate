extends RefCounted
## One floor and one rolling frame through a full circle, on either camera.

const SPLIT := 34


func cases() -> Array:
	return ["support", "lap", "bank_pop", "rising_landing", "rim_flight", "side"]


func run() -> bool:
	for name in cases():
		if not call(name):
			return false
	return true


func _floor(glyph := "O") -> String:
	var row := "=".repeat(SPLIT * 2 + 1) + "\n"
	var middle := row
	middle[14] = "@"
	middle[SPLIT] = glyph
	return "ssk 2\nname Plaza\nlayout round\n---\nlayer 0\nheight 0\n" \
			+ row.repeat(SPLIT) + middle + row.repeat(SPLIT)


func _tick(sim: PlayerSim, wish := Vector2.ZERO, held := false, pop := false) -> void:
	sim.set_input(wish, false, false, held, pop)
	sim.carving = true
	sim.tick()


func _valid(sim: PlayerSim) -> bool:
	var s := sim.state
	var p := s.position
	var bowl := sim.model.plaza
	if not s.alive or s.falling or s.request_fall or Vector2(p.x, p.y).distance_to(bowl.center) > bowl.radius:
		return false
	var gap := p.z - bowl.height_at(p.x, p.y)
	if s.is_grounded():
		return absf(gap) < 0.01 and s.surface_id == bowl.surface_id
	return gap > -0.01


func support() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()) or sim.model.plaza == null:
		return false
	if sim.model.model_hash == IdlCompiler.compile_text(_floor("o")).model_hash:
		return false
	var bowl := sim.model.plaza
	var patch: SupportPatch = sim.model.patches[bowl.surface_id]
	if patch.contains_xz(1, 1) or patch.height_at(bowl.radius, bowl.radius) < 95.0:
		return false
	var parts := CompiledParkMeshBuilder.build_parts(sim.model)
	if parts.size() != 1:
		return false
	var faces: PackedVector3Array = parts[0].faces
	for i in range(0, faces.size(), 3):
		var n := (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i])
		if n.y <= 0:
			return false
		var v := WorldSpace.world_to_logical(faces[i])
		if absf(v.height - patch.height_at(v.x, v.z)) > 0.01:
			return false
	return not faces.is_empty()


func lap() -> bool:
	for sign_x: float in [-1.0, 1.0]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(_floor()):
			return false
		var previous := Vector2(sign_x, 0.01).normalized()
		sim.state.tangent_velocity = previous * sim.max_speed
		var turn := 0.0
		for tick in 1350:
			_tick(sim, Vector2.ZERO, true)
			var roll := sim.state.tangent_velocity
			if not _valid(sim) or not sim.state.is_grounded() or roll.length() < sim.max_speed - 0.1:
				return false
			var change := previous.angle_to(roll)
			if absf(change) > 0.07:
				return false
			turn += change
			previous = roll
		if absf(turn) < TAU:
			return false
		# A deliberate cut back towards the middle immediately leaves the rim.
		var v := previous.normalized()
		for tick in 26:
			_tick(sim, v.rotated(signf(turn) * PI * 0.5))
			v = sim.state.tangent_velocity.normalized()
		var p := sim.state.position
		var bowl := sim.model.plaza
		if Vector2(p.x, p.y).distance_to(bowl.center) > bowl.radius - 80:
			return false
	return true


func bank_pop() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()):
		return false
	var bowl := sim.model.plaza
	for i in 8:
		var dir := Vector2.from_angle(i * TAU / 8.0)
		var p := bowl.center - dir * (bowl.hips[0].z * 0.66)
		sim.state.position = Vector3(p.x, p.y, bowl.sample(p).z)
		sim.state.tangent_velocity = dir * 620.0
		sim.ground.launch_height_impulse(sim.state, 480.0)
		var v := sim.state.velocity
		if absf(v.z - 660.0) > 0.1 or not Vector2(v.x, v.y).is_equal_approx(dir * 620.0):
			return false
		for tick in 70:
			_tick(sim)
			if not _valid(sim):
				return false
			if sim.state.is_grounded():
				break
		if not sim.state.is_grounded():
			return false
	return true


func rising_landing() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()):
		return false
	var bowl := sim.model.plaza
	var p := bowl.center - Vector2.RIGHT * (bowl.hips[0].z * 0.66)
	sim.state.position = Vector3(p.x, p.y, bowl.sample(p).z + 2.0)
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.state.surface_id = ""
	sim.state.velocity = Vector3(650, 0, 80)
	_tick(sim)
	return _valid(sim) and sim.state.is_grounded() and sim.state.tangent_velocity.x > 649.0


func rim_flight() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()):
		return false
	sim.state.tangent_velocity = Vector2.LEFT * sim.max_speed
	for tick in 35:
		_tick(sim, Vector2.ZERO, true)
	_tick(sim, Vector2.ZERO, false, true)
	if not sim.state.is_airborne():
		return false
	for tick in 95:
		_tick(sim, Vector2.ZERO, true)
		if not _valid(sim):
			return false
	return sim.state.is_grounded() and sim.tricks.stance == TrickRun.Stance.MANUAL


func side() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_floor()):
		return false
	for i in 400:
		sim.set_input(Vector2.RIGHT, false, false, true, false)
		sim.tick()
		if not _valid(sim) or not sim.state.is_grounded():
			return false
	return true
