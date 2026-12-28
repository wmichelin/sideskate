extends RefCounted
## Travel, score, collision and geometry all share the same rail axis.

const HEADER := "ssk 2\nname Crossings\n---\nlayer 0\nheight 0\n"
const AXES := [Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(1, 0)]


func cases() -> Array:
	return ["compile_and_draw", "coast_both_ways", "pop_off", "curbs", "curb_angles", "curb_landings", "curb_reach", "curb_during_pivot"]


func run() -> bool:
	for name in cases():
		if not call(name):
			return false
	return true


func _fixture(dir: Vector2i, curb := false) -> String:
	var result := HEADER
	for row in 24:
		var line := "=".repeat(24)
		if row == 2:
			line[3] = "@"
		for i in range(-6, 7):
			if row == 12 - dir.y * i:
				line[12 + dir.x * i] = "C" if curb else "R"
		result += line + "\n"
	return result


func compile_and_draw() -> bool:
	var hashes := []
	for dir: Vector2i in AXES:
		for curb in [true, false]:
			var sim := PlayerSim.new()
			if not sim.setup_from_text(_fixture(dir, curb)) or sim.model.rails.size() != 1:
				return false
			var rail: RailSurface = sim.model.rails.values()[0]
			if not rail.axis.is_equal_approx(Vector2(dir).normalized()) or rail.curb != curb:
				return false
			if sim.model.model_hash in hashes:
				return false
			hashes.append(sim.model.model_hash)
			var middle := rail.at(rail.span() * 0.5)
			var blocker := sim.query.blocker_at(middle - Vector3(0, 0, 1))
			if not curb and blocker.get("surface_id", "") != rail.id:
				return false
			if rail.in_span(rail.at(-1.0)) or rail.in_span(rail.at(rail.span() + 1.0)):
				return false
			var count := 0
			for part in CompiledParkMeshBuilder.build_parts(sim.model):
				if part.meta.surface_id != rail.id:
					continue
				count += 1
				var lo := INF
				var hi := -INF
				for vertex in part.faces:
					var p := WorldSpace.world_to_logical(vertex)
					var point := Vector3(p.x, p.z, p.height)
					if not rail.in_span(point, 0.01) or absf(rail.offset(point)) > 6.51:
						return false
					lo = minf(lo, rail.along(point))
					hi = maxf(hi, rail.along(point))
				if part.material_key == "rail" and (lo > 0.01 or hi < rail.span() - 0.01):
					return false
			if count != (1 if curb else 3):
				return false
	return true


func _tick(sim: PlayerSim, hold := false, pop := false, axis := Vector2.ZERO) -> void:
	sim.set_input(axis, false, false, hold, pop)
	sim.carving = true
	sim.tick()


func _mount(sim: PlayerSim, dir: Vector2i, direction: float, hold: bool) -> bool:
	if not sim.setup_from_text(_fixture(dir)):
		return false
	var rail: RailSurface = sim.model.rails.values()[0]
	var state := sim.state
	state.mode = SimState.Mode.AIRBORNE
	state.surface_id = ""
	state.position = rail.at(rail.span() * 0.5) + Vector3(0, 0, 1)
	var roll := rail.axis * direction * 510.0
	state.velocity = Vector3(roll.x, roll.y, -240.0)
	_tick(sim, hold)
	return state.is_grinding() and is_equal_approx(state.grind_along, direction * 510.0) \
			and SteeringInput.travel_direction(sim, Vector2.RIGHT).is_equal_approx(rail.axis * direction)


func coast_both_ways() -> bool:
	var scores := []
	for dir: Vector2i in AXES:
		for direction: float in [-1.0, 1.0]:
			var sim := PlayerSim.new()
			if not _mount(sim, dir, direction, false):
				return false
			var rail: RailSurface = sim.model.rails.values()[0]
			var start := sim.state.position
			for i in 120:
				_tick(sim)
				if not sim.state.is_grinding():
					break
				var distance := start.distance_to(sim.state.position)
				if absf(sim.tricks.grind_distance - distance) > 0.01 or absf(rail.offset(sim.state.position)) > 0.01:
					return false
			var v := sim.state.velocity
			if not sim.state.is_airborne() or not Vector2(v.x, v.y).is_equal_approx(rail.axis * 510.0 * direction):
				return false
			if rail.in_span(sim.state.position) or sim.tricks.base <= 0:
				return false
			if dir.x == 0 or dir.y == 0:
				scores.append(sim.tricks.base)
	return scores.count(scores[0]) == 4


func pop_off() -> bool:
	for dir: Vector2i in AXES:
		for direction: float in [-1.0, 1.0]:
			for side in [-1, 0, 1]:
				var sim := PlayerSim.new()
				if not _mount(sim, dir, direction, true):
					return false
				for i in 8:
					_tick(sim, true)
				var speed := absf(sim.state.grind_along)
				var forward := Vector2(dir).normalized() * direction
				var across := Vector2(-forward.y, forward.x)
				_tick(sim, false, true, forward if side == 0 else across * side)
				var v := sim.state.velocity
				var roll := Vector2(v.x, v.y)
				if not sim.state.is_airborne() or v.z <= 0 or absf(roll.length() - speed) > 0.01:
					return false
				if side == 0 and not roll.normalized().is_equal_approx(forward):
					return false
				if side != 0 and roll.dot(across) * side < 100:
					return false
	return true


func curbs() -> bool:
	for dir: Vector2i in AXES:
		for direction: float in [-1.0, 1.0]:
			var sim := PlayerSim.new()
			if not sim.setup_from_text(_fixture(dir, true)):
				return false
			var rail: RailSurface = sim.model.rails.values()[0]
			var state := sim.state
			state.position = rail.at(-3.0 if direction > 0.0 else rail.span() + 3.0)
			state.position.z = rail.base_height
			state.tangent_velocity = rail.axis * direction * 550.0
			_tick(sim, true)
			if not state.is_grinding() or direction * state.grind_along < 550:
				return false
	return true


func curb_angles() -> bool:
	for dir: Vector2i in AXES:
		for side: int in [-1, 1]:
			for fraction: float in [0.25, 0.75]:
				for angle: int in [-75, -30, -5, 0, 5, 30, 75]:
					var sim := PlayerSim.new()
					if not sim.setup_from_text(_fixture(dir, true)):
						return false
					var rail: RailSurface = sim.model.rails.values()[0]
					var across := Vector2(-rail.axis.y, rail.axis.x) * side
					var theta := deg_to_rad(angle)
					var roll := (across * cos(theta) + rail.axis * sin(theta)) * 500.0
					var state := sim.state
					state.position = rail.at(rail.span() * fraction) - Vector3(across.x, across.y, 0) * 15.0
					state.position.z = rail.base_height
					state.tangent_velocity = roll
					_tick(sim)
					var direction := signf(angle) if angle != 0 else signf(0.5 - fraction)
					if not state.is_grinding() or direction * state.grind_along < 490.0:
						return false
					if absf(rail.offset(state.position)) > 0.01 or state.position.z != rail.top_height:
						return false
	return true


func curb_landings() -> bool:
	for dir: Vector2i in AXES:
		for hold in [true, false]:
			for side: int in [-1, 1]:
				var sim := PlayerSim.new()
				if not sim.setup_from_text(_fixture(dir, true)):
					return false
				var rail: RailSurface = sim.model.rails.values()[0]
				var state := sim.state
				state.mode = SimState.Mode.AIRBORNE
				state.surface_id = ""
				state.position = rail.at(rail.span() * 0.8) + Vector3(0, 0, 1)
				state.velocity = Vector3(-rail.axis.y * side * 550, rail.axis.x * side * 550, -900)
				_tick(sim, hold)
				if not state.is_grinding() or not is_equal_approx(state.grind_along, -550.0):
					return false
				for i in 9:
					_tick(sim, true)
				_tick(sim, false, true)
				if not state.is_airborne() or state.velocity.z <= 0 or state.grind_remount_cooldown <= 0:
					return false
	return true


func curb_reach() -> bool:
	# Starting inside truck reach must still catch when rolling into the curb.
	for side in [1, -1]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(_fixture(Vector2i.RIGHT, true)):
			return false
		var rail: RailSurface = sim.model.rails.values()[0]
		var state := sim.state
		state.position = Vector3(rail.x_min + 50, rail.z - 12, rail.base_height)
		state.tangent_velocity = Vector2(0, side * 120.0)
		_tick(sim)
		if state.is_grinding() != (side > 0):
			return false
	return true


func curb_during_pivot() -> bool:
	# The board can still be settling from a spin when the trucks
	# reach the edge. Lock to it instead of passing through.
	var sim := PlayerSim.new()
	if not sim.setup_from_text(_fixture(Vector2i.RIGHT, true)):
		return false
	var rail: RailSurface = sim.model.rails.values()[0]
	var state := sim.state
	state.position = Vector3(rail.x_min + 50, rail.z - 17, rail.base_height)
	state.tangent_velocity = Vector2(0, 550.0)
	state.spin_yaw = PI * 0.4
	state.begin_spin_land_settle(0.0, 0.0)
	if not state.spin_settling:
		return false
	_tick(sim)
	return state.is_grinding() and not state.spin_settling and state.grind_along > 540.0
