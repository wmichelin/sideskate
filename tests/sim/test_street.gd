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
	return ["ollie_depth", "slappy", "curb_landing", "curb_contact", "wall_arc", "wall_pop", "wall_guards", "connected_sides", "endcap_guards", "carve_off_endcap"]


func run() -> bool:
	return ollie_depth() and slappy() and curb_landing() and curb_contact() and wall_arc() and wall_pop() and wall_guards() and connected_sides() and endcap_guards() and carve_off_endcap()


func ollie_depth() -> bool:
	for amount in [-0.6, 0.0, 0.6]:
		var sim := PlayerSim.new()
		var level := FileAccess.get_file_as_string("res://tests/levels/runtime/spin_landing.ssk")
		if not sim.setup_from_text(level):
			return false
		for tick in 18:
			sim.set_input(Vector2(1, amount), false, false, true)
			sim.tick()
		var speed := sim.state.tangent_velocity.y
		sim.set_input(Vector2(1, amount), false, false, false, true)
		sim.tick()
		if not sim.state.ollie_in_flight or sim.state.velocity.y != speed:
			return false
		var snapshot := sim.gameplay_snapshot()
		var restored := PlayerSim.new()
		if not restored.setup_from_text(level) or not restored.restore_snapshot(snapshot):
			return false
		for tick in 12:
			for session in [sim, restored]:
				session.set_input(Vector2.ZERO, false, false, false, false, tick < 4, tick >= 4)
				session.stick_held = tick != 7
				session.tick()
			if sim.state.velocity.y != (speed if tick < 7 else 0.0) or sim.gameplay_hash() != restored.gameplay_hash():
				return false
		sim.set_input(Vector2.ZERO, false, false)
		for tick in 60:
			sim.tick()
			if sim.state.is_grounded():
				break
		if sim.state.ollie_in_flight or not sim.state.is_grounded():
			return false
		sim.set_input(Vector2.DOWN, false, false)
		sim.tick()
		if sim.state.tangent_velocity.y <= 0:
			return false
	return true


func slappy() -> bool:
	return _roll(1) and _roll(-1) and _approach()


func curb_landing() -> bool:
	for direction in [-1, 1]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(FileAccess.get_file_as_string(GameSession.RAIL_LEVEL)):
			return false
		var curb: RailSurface = sim.model.rails.values()[0]
		sim.state.tangent_velocity.x = direction * 350.0
		sim.state.face_momentum(sim.state.tangent_velocity.x)
		for i in 18:
			sim.set_input(Vector2.UP if i == 17 else Vector2.ZERO, false, false, true)
			sim.tick()
		# Approach yellow before takeoff. Center above it without pressing Ollie again.
		for i in 65:
			var steer := Vector2.UP if absf(sim.state.position.y - curb.z) > 2 else Vector2.ZERO
			sim.set_input(steer, false, false, false, i == 0)
			sim.tick()
			if sim.state.has_support():
				break
		if not sim.state.is_grinding() or sim.state.surface_id != curb.id \
				or sim.state.position.z != curb.top_height or sim.state.grind_along * direction < 300:
			return false
		# Straight hops keep the line alive. Steering clear banks it.
		for steer in [Vector2.ZERO, Vector2.ZERO, Vector2.DOWN]:
			for i in 18:
				sim.set_input(Vector2.ZERO, false, false, true)
				sim.tick()
			if "Slappy" not in sim.tricks.parts:
				return false
			for i in 65:
				sim.set_input(steer, false, false, false, i == 0)
				sim.tick()
				if i == 0 and not sim.state.is_airborne():
					return false
				if sim.state.has_support():
					break
			if steer == Vector2.ZERO:
				if not sim.state.is_grinding() or sim.state.surface_id != curb.id \
						or sim.state.position.z != curb.top_height or sim.state.grind_along * direction < 300:
					return false
			elif not sim.state.is_grounded() or sim.tricks.award <= 0 \
					or absf(sim.state.position.y - curb.z) <= RailSurface.CURB_CATCH:
				return false
	return true


func curb_contact() -> bool:
	# A fast descent crosses the curb and the floor in a single tick.
	for test in ["slide", "tweak", "wide", "past_end", "slow", "cooldown", "rising"]:
		var sim := PlayerSim.new()
		if not sim.setup_from_text(CURBS, "curb_contact"):
			return false
		var curb: RailSurface = sim.model.rails[sim.model.all_rail_ids()[1]]
		var state := sim.state
		state.mode = SimState.Mode.AIRBORNE
		state.surface_id = ""
		state.position = Vector3(curb.x_min + 30, curb.z, curb.top_height + 1)
		state.velocity = Vector3(300, 0, -900)
		match test:
			"slide": state.spin_yaw = PI / 2
			"wide": state.position.y += RailSurface.CURB_CATCH + 1
			"past_end": state.position.x = curb.x_max + 1
			"slow": state.velocity.x = 20
			"cooldown": state.grind_remount_cooldown = 0.2
			"rising":
				state.position.z = curb.top_height - 1
				state.velocity.z = 300
		sim.grind_tweak = Vector2.UP
		sim.tick()
		if test in ["slide", "tweak"]:
			var expected := SimState.Grind.BOARDSLIDE if test == "slide" else SimState.Grind.NOSEGRIND
			if not state.is_grinding() or state.grind_kind != expected:
				return false
		elif state.is_grinding():
			return false
	return true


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


const CONNECTED := """ssk 2
name Connected
---
layer 0
height 0
====================
====================
======)))##(((======
======)))##(((======
========@===========
====================
"""


func _side_entry(layout: String, side: float, offset: float, speed: float, height: float) -> PlayerSim:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(layout, "connected"):
		return null
	var deck: SupportPatch = sim.model.patches.deck_0_L0
	var seam := deck.x_min if speed > 0.0 else deck.x_max
	var depth := deck.z_min if side > 0.0 else deck.z_max
	sim.state.position = Vector3(seam - signf(speed) * offset, depth - side * 11.0, height)
	if height > 0.0:
		sim.state.mode = SimState.Mode.AIRBORNE
		sim.state.surface_id = ""
		sim.state.velocity.x = speed
	else:
		sim.state.tangent_velocity.x = speed
	sim.set_input(Vector2(0, side), false, false)
	sim.tick()
	return sim


func connected_sides() -> bool:
	for layout in [CONNECTED, CONNECTED.replace(")))", ">>>").replace("(((", "<<<")]:
		for side in [-1.0, 1.0]:
			for speed in [-450.0, 450.0]:
				var sim := _side_entry(layout, side, 55, speed, 15 if side < 0 else 0)
				if sim == null or not sim.state.is_wallriding():
					return false
				var deck: SupportPatch = sim.model.patches[sim.state.surface_id]
				var far_seam := deck.x_max if speed > 0 else deck.x_min
				var along := sim.state.tangent_velocity.x
				var air_ticks := 0
				for i in 52:
					var before := sim.state.position
					sim.tick()
					if sim.state.falling:
						return false
					if sim.state.is_wallriding():
						if sim.tricks.parts != ["Wallride"] or air_ticks > 0:
							return false
					elif sim.state.is_airborne():
						var p := sim.state.position
						if air_ticks == 0:
							if (p.x - far_seam) * signf(speed) <= 0 or p.z < 80.0:
								return false
							if not is_equal_approx(sim.state.velocity.x, along) or sim.state.velocity.y * side >= 0:
								return false
							# The quarterpipe ends under a rising rider. The next tick
							# must carry that climb into free air without a forced drop.
							if layout == CONNECTED and (sim.state.velocity.z <= 0.0 or p.z < before.z):
								return false
						elif air_ticks == 1 and layout == CONNECTED and p.z <= before.z:
							return false
						air_ticks += 1
				if air_ticks < 12 or not sim.state.is_grounded() or sim.tricks.score != 150:
					return false
	return true


func endcap_guards() -> bool:
	# Air above the actual curve and sides with a height mismatch cannot attach.
	if _side_entry(CONNECTED, 1, 60, 360, 70).state.is_wallriding():
		return false
	var offset := CONNECTED.replace("---", "deck_height 180\n---")
	if _side_entry(offset, 1, 50, 360, 0).state.is_wallriding():
		return false
	# Contact precisely at the join should allow a jump without a second lock.
	var sim := _side_entry(CONNECTED, 1, 7, 360, 0)
	if not sim.state.is_wallriding():
		return false
	sim.set_input(Vector2.ZERO, false, false, true)
	for i in 5:
		sim.tick()
	sim.set_input(Vector2.ZERO, false, false, false, true)
	sim.tick()
	return sim.state.is_airborne() and sim.state.velocity.z > 0 and sim.state.velocity.y < 0


func carve_off_endcap() -> bool:
	# At the foot of a slope, an outward diagonal reaches the floor
	# within the seam tolerance but still inside the side collision slab.
	for layout in [CONNECTED, CONNECTED.replace(")))", ">>>").replace("(((", "<<<")]:
		for side in [-1.0, 1.0]:
			var sim := PlayerSim.new()
			if not sim.setup_from_text(layout, "endcap"):
				return false
			var slopes: Dictionary = sim.model.pipes if layout == CONNECTED else sim.model.ramps
			var slope = slopes.values()[0]
			var z: float = slope.z_min + 1.0 if side < 0.0 else slope.z_max - 1.0
			var theta := 0.004
			var state := sim.state
			state.surface_id = slope.id
			state.u = theta / (0.5 * PI)
			state.position = Vector3(slope.x_at_theta(z, theta), z, slope.height_at_theta(z, theta))
			state.tangent_velocity = Vector2(-380, side * 180)
			sim.carving = true
			for i in 3:
				sim.tick()
				if state.falling or not state.is_grounded() or not sim.model.patches.has(state.surface_id):
					return false
				if not sim.query.blocker_at(state.position).is_empty() or side * state.tangent_velocity.y < 150:
					return false
	return true
