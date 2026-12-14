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


func cases() -> Array:
	return ["slappy", "wall_arc", "wall_pop", "wall_guards"]


func run() -> bool:
	return slappy() and wall_arc() and wall_pop() and wall_guards()


func slappy() -> bool:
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


const WALL := """ssk 2
name Street
---
layer 0
height 0
====================
====================
==wwwwwwwwwwwwwwww==
====@===============
====================
"""


func _wall_sim(side: float, speed: float, height: float) -> PlayerSim:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(WALL, "wallride"):
		return null
	var deck: SupportPatch = sim.model.patches.deck_0_L0
	var depth := deck.z_min if side > 0 else deck.z_max
	sim.state.position = Vector3(440, depth - side * 11, height)
	sim.state.tangent_velocity.x = speed
	if height > 0:
		sim.state.mode = SimState.Mode.AIRBORNE
		sim.state.surface_id = ""
		sim.state.tangent_velocity = Vector2.ZERO
		sim.state.velocity = Vector3(speed, 0, 10)
	sim.set_input(Vector2(0, side), false, false)
	sim.tick()
	return sim


func wall_arc() -> bool:
	for side in [-1.0, 1.0]:
		var sim := _wall_sim(side, side * 360, 0)
		if not sim.state.is_wallriding() or sim.tricks.parts != ["Wallride"]:
			return false
		for i in 20:
			sim.tick()
		if sim.state.position.z < 60 or sim.state.wall_side != side:
			return false
		var snapshot := sim.gameplay_snapshot()
		var replay := PlayerSim.new()
		if not replay.setup_from_text(WALL, "wallride") or not replay.restore_snapshot(snapshot):
			return false
		for i in 43:
			sim.tick()
			replay.tick()
			if sim.state.falling or sim.gameplay_hash() != replay.gameplay_hash():
				return false
		if not sim.state.is_grounded() or sim.tricks.score != 150 or sim.state.tangent_velocity.x * side <= 0:
			return false
	return true


func wall_pop() -> bool:
	for trick in [TrickRun.NONE, TrickRun.Kind.KICKFLIP]:
		var sim := _wall_sim(1, -300, 42)
		if not sim.state.is_wallriding():
			return false
		sim.set_input(Vector2.ZERO, false, false, true)
		for i in 15:
			sim.tick()
		sim.set_input(Vector2.ZERO, false, false, false, true)
		sim.swipe_kind = trick
		sim.tick()
		if not sim.state.is_airborne() or sim.state.velocity.z <= 0 or sim.state.velocity.y >= 0:
			return false
		if trick != TrickRun.NONE and sim.tricks.active != trick:
			return false
		for i in 70:
			sim.tick()
		if sim.state.falling or sim.tricks.score <= 150:
			return false
	return true


func wall_guards() -> bool:
	if _wall_sim(1, 80, 0).state.is_wallriding() or _wall_sim(1, 240, 180).state.is_wallriding():
		return false
	var sim := _wall_sim(1, 300, 0)
	sim.begin_fall()
	return sim.state.falling and sim.state.is_airborne() and sim.tricks.parts.is_empty()
