extends RefCounted

const CURBS := """ssk 2
name Street
---
layer 0
height 0
================
======----======
==@===cccc======
================
"""


func run() -> bool:
	return _roll(1) and _roll(-1) and _approach()


func _roll(direction: int) -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(CURBS, "slappy"):
		return false
	var curb: RailSurface = sim.model.rails[sim.model.all_rail_ids()[1]]
	sim.state.position.x = curb.x_min - 1 if direction > 0 else curb.x_max + 1
	sim.state.tangent_velocity.x = direction * 300.0
	sim.set_input(Vector2.ZERO, false, false)
	sim.tick()
	if not sim.state.is_grinding() or sim.state.position.z != curb.top_height or sim.state.grind_along * direction < 280:
		return false
	sim.tick()
	if sim.tricks.parts != ["Slappy"]:
		return false
	for i in 90:
		sim.tick()
		if sim.state.is_grounded():
			return sim.tricks.award > 0 and sim.state.tangent_velocity.x * direction > 0
	return false


func _approach() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(CURBS, "slappy_side"):
		return false
	var bar: RailSurface = sim.model.rails[sim.model.all_rail_ids()[0]]
	var curb: RailSurface = sim.model.rails[sim.model.all_rail_ids()[1]]
	sim.state.position = Vector3(bar.x_min - 1, bar.z, 0)
	sim.state.tangent_velocity.x = 300
	sim.tick()
	if not sim.state.is_grounded():
		return false
	sim.set_input(Vector2.UP, false, false)
	for i in 30:
		sim.tick()
		if sim.state.is_grinding():
			break
	if sim.state.surface_id != curb.id:
		return false
	sim.set_input(Vector2.ZERO, false, false, true)
	sim.grind_tweak = Vector2.UP
	sim.tick()
	if sim.state.grind_kind != SimState.Grind.NOSEGRIND:
		return false
	sim.set_input(Vector2.ZERO, false, false, false, true)
	sim.tick()
	return sim.state.is_airborne() and sim.state.velocity.z > 0
