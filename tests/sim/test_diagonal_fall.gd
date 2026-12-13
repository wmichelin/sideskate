extends RefCounted
## Grounded and airborne falls carry the time-based planar envelope until a
## real collision removes its into-wall component.

func cases() -> Array:
	return ["open_ground", "open_air", "wall_slide"]

func run() -> bool:
	return open_ground() and open_air() and wall_slide()

func open_ground() -> bool:
	return _verify_envelope(false)

func open_air() -> bool:
	return _verify_envelope(true)

func _flat() -> PlayerSim:
	var sim := PlayerSim.new()
	var row := "=".repeat(20)
	var rows := PackedStringArray()
	for i in range(20):
		rows.append(row if i != 10 else row.substr(0, 10) + "@" + row.substr(11))
	var text := "ssk 2\n---\nlayer 0\nheight 0\n" + "\n".join(rows) + "\n"
	if not sim.setup_from_text(text):
		return null
	return sim

func _verify_envelope(airborne: bool) -> bool:
	var sim := _flat()
	if sim == null:
		return false
	var entry := Vector2(200, -80)
	if airborne:
		sim.state.mode = SimState.Mode.AIRBORNE
		sim.state.surface_id = ""
		sim.state.position.z = 2000.0
		sim.state.velocity = Vector3(entry.x, entry.y, 0)
	else:
		sim.state.tangent_velocity = entry
	sim.begin_fall()
	for i in range(62):
		var expected := entry * maxf(0.0, 1.0 - sim.state.fall_elapsed / sim.fall_stop_duration)
		var previous := Vector2(sim.state.position.x, sim.state.position.y)
		sim.set_input(Vector2(-1, 1), false, false)
		sim.tick()
		var actual := Vector2(sim.state.velocity.x, sim.state.velocity.y) if airborne else sim.state.tangent_velocity
		var now := Vector2(sim.state.position.x, sim.state.position.y)
		if not actual.is_equal_approx(expected) or now.distance_to(previous + expected * SimTolerances.FIXED_DT) > 0.002:
			push_error("Diagonal fall tick %d: expected %s, got %s (movement %s)" % [i, expected, actual, now - previous])
			return false
	return true

func wall_slide() -> bool:
	var sim := _flat()
	if sim == null:
		return false
	sim.state.position.x = sim.model.width - 2.0
	sim.state.tangent_velocity = Vector2(200.0, 80.0)
	sim.set_input(Vector2(1, 80.0 / sim.max_speed_z), false, false)
	sim.tick()
	if not sim.state.falling or sim.state.tangent_velocity.x != 0.0 or sim.state.tangent_velocity.y < 79.0:
		push_error("Diagonal wall crash lost tangent speed: %s" % sim.state.tangent_velocity)
		return false
	var impact := sim.state.position
	for tick in range(30):
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
	if absf(sim.state.position.x - impact.x) > 0.001 or sim.state.position.y < impact.y + 25.0 or absf(sim.state.tangent_velocity.y - 40.0) > 0.05:
		push_error("Diagonal wall fall did not slide and slow on the contact plane")
		return false
	return true
