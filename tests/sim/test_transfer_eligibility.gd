extends RefCounted
## Only a reachable open pipe/wall can own a transfer. Ascents and descents
## use their independently tunable spine and acid distances.

func cases() -> Array:
	return [
		"cast_boundaries",
		"acid_rejects_distant_and_late_drops",
		"held_acid_reaches_nearby_pipe_at_skating_speed",
		"legal_destinations",
		"_layered_next_spine_keeps_l1_past_l0_lip",
		"_transfer_rejects_below_hang_lip_after_floor_ollie",
		"_transfer_shared_x_spine_reanchors_hang",
	]

func run() -> bool:
	var ok := true
	for method in cases():
		ok = bool(call(method)) and ok
	return ok

func _approach(features: String, distance_cells: float, vertical_speed: float, height: float = 180.0) -> PlayerSim:
	var row := "=".repeat(20) + features + "=".repeat(4)
	var text := "ssk 2\n---\nlayer 0\nheight 0\n%s\n@%s\n%s\n" % [row, row.substr(1), row]
	var sim := PlayerSim.new()
	if not sim.setup_from_text(text):
		return null
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.state.surface_id = ""
	sim.state.position = Vector3((20.0 - distance_cells) * sim.model.cell_w, sim.model.depth * 0.5, height)
	sim.state.velocity = Vector3(0, 0, vertical_speed)
	sim.state.set_facing_side("r")
	sim.state.note_air_height(sim.state.position.z)
	return sim

func cast_boundaries() -> bool:
	var original_spine := SimTolerances.FACING_COPING_CELLS
	var original_acid := SimTolerances.ACID_COPING_CELLS
	var success := true
	for limits in [[3, 16], [5, 7]]:
		SimTolerances.FACING_COPING_CELLS = limits[0]
		SimTolerances.ACID_COPING_CELLS = limits[1]
		for vertical_speed in [-100.0, 100.0]:
			var limit: int = limits[1] if vertical_speed < 0.0 else limits[0]
			for extra_cell in [0, 1]:
				# Give every in-range candidate enough airtime to isolate the cast limit.
				var sim := _approach("((", limit + extra_cell, vertical_speed, 1000.0)
				if sim == null:
					success = false
					continue
				sim.set_input(Vector2.ZERO, true, true)
				sim.tick()
				if sim.state.has_maneuver() != (extra_cell == 0):
					push_error("Transfer at %d cells, vertical speed %s, ranges %s" % [limit + extra_cell, vertical_speed, limits])
					success = false
	SimTolerances.FACING_COPING_CELLS = original_spine
	SimTolerances.ACID_COPING_CELLS = original_acid
	return success

func acid_rejects_distant_and_late_drops() -> bool:
	for approach in [
		{"cells": 8.0, "height": 800.0, "vz": -100.0, "max_speed": 880.0},
		{"cells": 3.5, "height": 180.0, "vz": -680.0, "max_speed": 880.0},
		{"cells": 2.5, "height": 180.0, "vz": -100.0, "max_speed": 320.0},
	]:
		var sim := _approach("((", approach.cells, approach.vz, approach.height)
		if sim == null:
			return false
		sim.max_speed = approach.max_speed
		var start_x := sim.state.position.x
		for tick in 90:
			sim.set_input(Vector2.ZERO, true, tick == 0)
			sim.tick()
			if (sim.state.has_maneuver() or sim.transfer_hold_eligible > 0.0
					or not is_equal_approx(sim.state.position.x, start_x)):
				push_error("T pulled toward an unreachable pipe: %s, tick %d" % [approach, tick])
				return false
			if sim.state.is_grounded():
				break
	return true

func held_acid_reaches_nearby_pipe_at_skating_speed() -> bool:
	# Near the speed limit, even the final tick onto the lip must stay in budget.
	var sim := _approach("((", 3.5, -100.0, 178.0)
	if sim == null:
		return false
	var target: PipeSurface = sim.model.pipes[sim.model.all_pipe_ids()[0]]
	var accepted := false
	for tick in 60:
		var previous_x := sim.state.position.x
		sim.set_input(Vector2.ZERO, true, false)
		sim.tick()
		if absf(sim.state.position.x - previous_x) > sim.max_speed * SimTolerances.FIXED_DT + 0.001:
			push_error("Acid exceeded skating speed on tick %d" % tick)
			return false
		accepted = accepted or sim.state.has_maneuver()
		if sim.state.is_grounded():
			break
	if not accepted or sim.state.surface_id != target.id or sim.state.falling:
		push_error("Holding T did not complete the nearby acid drop")
		return false
	return true

func legal_destinations() -> bool:
	for features in ["<<", "<<=(("]:
		var sim := _approach(features, 0.5, -100.0)
		if sim == null:
			return false
		sim.set_input(Vector2.ZERO, true, true)
		sim.tick()
		if features == "<<":
			if sim.state.has_maneuver():
				push_error("Ramp-only approach accepted a transfer")
				return false
			continue
		if not sim.state.has_maneuver() or not sim.model.pipes.has(sim.state.maneuver.dest_pipe_id):
			push_error("Nearer ramp hid the reachable pipe")
			return false
		var target: String = sim.state.maneuver.dest_pipe_id
		for tick in 90:
			sim.set_input(Vector2.ZERO, false, false)
			sim.tick()
			if not sim.state.has_maneuver():
				break
		if not sim.state.is_hanging() or sim.model.edges[sim.state.hang_edge_id].from_surface_id != target:
			push_error("Transfer did not re-anchor on its selected pipe")
			return false
	return true


## Next-spine: facing cast, opposite side, above target lip; never self lip.
func _layered_next_spine_keeps_l1_past_l0_lip() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_path("res://debug_levels/layered_demo.ssk"):
		push_error("next spine: setup")
		return false
	var left: PipeSurface = sim.model.pipes.get("pipe_2_L0_S0")
	var l1_right: PipeSurface = sim.model.pipes.get("pipe_5_L1_S1")
	if left == null or l1_right == null:
		push_error("next spine: missing layered pipes")
		return false
	var z := 1700.0
	var cx := left.coping_x_at(z)
	var l0_h := left.height_at_theta(z, PI * 0.5)
	var l1_h := l1_right.height_at_theta(z, PI * 0.5)
	# Below the L1 lip — must not count an above-facing target.
	sim.state.mode = SimState.Mode.GROUNDED
	sim.state.surface_id = left.id
	sim.state.u = 1.0
	sim.state.position = Vector3(cx, z, l0_h)
	sim.state.tangent_velocity = Vector2(300.0, 0.0)
	sim.state.set_facing_side("l")
	sim.debug.capture(sim.state, sim.model, sim.query)
	sim.debug.refresh_transfer_candidates(sim.state, sim.query, sim.max_speed)
	for c in sim.debug.candidates:
		if str(c.get("id", "")) == l1_right.coping_id:
			push_error("next spine: L1 counted while below its lip %s" % [c])
			return false
	# Above the L1 lip at the shared X — opposite right lip counts.
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.state.surface_id = ""
	sim.state.air_launch_surface_id = left.id
	sim.state.position = Vector3(cx - SimTolerances.CAPSULE_RADIUS * 0.5, z, l1_h + 20.0)
	sim.state.velocity = Vector3(-200.0, 0.0, 50.0)
	sim.state.set_facing_side("l")
	sim.debug.capture(sim.state, sim.model, sim.query)
	sim.debug.refresh_transfer_candidates(sim.state, sim.query, sim.max_speed)
	if sim.debug.candidates.is_empty() \
			or str(sim.debug.candidates[0].get("id", "")) != l1_right.coping_id:
		push_error(
			"next spine: want L1 right from above got %s" % [sim.debug.candidates]
		)
		return false
	# Gravity turn on an L1 left pipe: facing right must not report that same lip.
	var l1_left: PipeSurface = sim.model.pipes.get("pipe_4_L1_S0")
	if l1_left == null:
		push_error("next spine: missing pipe_4_L1_S0")
		return false
	var z1 := (l1_left.z_min + l1_left.z_max) * 0.5
	var th: float = 0.7 * PI * 0.5
	sim.state.mode = SimState.Mode.GROUNDED
	sim.state.surface_id = l1_left.id
	sim.state.u = 0.7
	sim.state.air_launch_surface_id = ""
	sim.state.position = Vector3(
		l1_left.x_at_theta(z1, th), z1, l1_left.height_at_theta(z1, th)
	)
	sim.state.tangent_velocity = Vector2(-200.0, 0.0)
	sim.state.set_facing_side("r")
	sim.debug.capture(sim.state, sim.model, sim.query)
	sim.debug.refresh_transfer_candidates(sim.state, sim.query, sim.max_speed)
	var self_cope := l1_left.coping_id
	for c in sim.debug.candidates:
		if str(c.get("id", "")) == self_cope:
			push_error("next spine: self lip reported after gravity turn %s" % [c])
			return false
	return true


## Floor ollie mid-band (above geometric L0 lip, below WALL_EXTENSION hang lip):
## transfer must reject — accepting snaps X through the ramp and falls forever.
func _transfer_rejects_below_hang_lip_after_floor_ollie() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_path("res://debug_levels/layered_demo.ssk"):
		push_error("below-hang transfer: setup")
		return false
	var l1r: PipeSurface = sim.model.pipes.get("pipe_5_L1_S1")
	var l0l: PipeSurface = sim.model.pipes.get("pipe_2_L0_S0")
	if l1r == null or l0l == null:
		push_error("below-hang transfer: missing pipes")
		return false
	var z := 1700.0
	var cx := float(l1r.coping_x_at(z))
	var geom_h := float(sim.model.copings[l0l.coping_id].sample_at_z(z).height)
	var hang_h := sim.query.transfer_hang_height(l0l.coping_id, z)
	if hang_h <= geom_h + 10.0:
		push_error(
			"below-hang transfer: expected WALL_EXTENSION hang above geom (%.1f / %.1f)"
			% [hang_h, geom_h]
		)
		return false
	var mid_h := (geom_h + hang_h) * 0.5
	var floor_id := ""
	for pid in sim.model.patches.keys():
		if str(pid).begins_with("floor"):
			floor_id = str(pid)
			break
	if floor_id.is_empty():
		push_error("below-hang transfer: no floor")
		return false
	# Free air after floor ollie, bowl-side of L1 right, facing the L0 left wall.
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.state.surface_id = ""
	sim.state.air_launch_surface_id = floor_id
	sim.state.position = Vector3(cx - 60.0, z, mid_h)
	sim.state.velocity = Vector3(200.0, 0.0, 80.0)
	sim.state.set_facing_side("r")
	sim.state.clear_hang()
	sim.state.maneuver = null
	var cands := sim.query.transfer_candidates(sim.state, sim.max_speed)
	for c in cands:
		if str(c.get("coping_id", "")) == l0l.coping_id:
			push_error(
				"below-hang transfer: L0 wall listed while below hang lip (h=%.1f hang=%.1f)"
				% [mid_h, hang_h]
			)
			return false
	sim.set_input(Vector2(1, 0), false, true)
	sim.tick()
	if sim.state.has_maneuver():
		push_error(
			"below-hang transfer: accepted unreachable plan land_h=%.1f start_h=%.1f"
			% [(sim.state.maneuver as ManeuverPlan).land_height, mid_h]
		)
		return false
	# Stay alive above the void — no snap-through forever fall.
	for _i in range(90):
		sim.set_input(Vector2(1, 0), false, false)
		sim.tick()
		if not sim.state.alive:
			push_error("below-hang transfer: died mid air")
			return false
		if sim.state.position.z < SimTolerances.VOID_FLOOR + 5.0 and sim.state.has_maneuver():
			push_error(
				"below-hang transfer: fell through while still maneuvering h=%.1f"
				% sim.state.position.z
			)
			return false
	return true


## Shared-X spine (L1 left OPEN → L0 right WALL_EXTENSION): transfer must
## re-anchor hang onto the L0 wall top — X lerp alone is a no-op at dx=0.
func _transfer_shared_x_spine_reanchors_hang() -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_path("res://debug_levels/layered_demo.ssk"):
		push_error("shared-x transfer: setup")
		return false
	var l1l: PipeSurface = sim.model.pipes.get("pipe_4_L1_S0")
	var l0r: PipeSurface = sim.model.pipes.get("pipe_1_L0_S1")
	if l1l == null or l0r == null:
		push_error("shared-x transfer: missing pipes")
		return false
	var z := clampf(1800.0, l1l.z_min + 5.0, l1l.z_max - 5.0)
	var cx := float(l1l.coping_x_at(z))
	if absf(cx - float(l0r.coping_x_at(z))) > SimTolerances.ALIGN_EPS:
		push_error("shared-x transfer: expected shared cope X")
		return false
	var h_l := l1l.height_at_theta(z, PI * 0.5)
	var src_edge := sim.query.edge_at(l1l.id, z, "coping")
	if src_edge == null:
		push_error("shared-x transfer: missing L1 open edge")
		return false
	var dest_edge := sim.query.open_hang_edge_for_coping(l0r.coping_id, z)
	if dest_edge == null:
		push_error("shared-x transfer: missing L0 hang edge")
		return false
	sim.state.mode = SimState.Mode.AIRBORNE
	sim.state.surface_id = ""
	sim.state.air_launch_surface_id = l1l.id
	sim.state.position = Vector3(cx, z, h_l + 40.0)
	sim.state.velocity = Vector3(0.0, 0.0, 60.0)
	sim.state.set_facing_side("l")
	sim.state.begin_hang(src_edge.id)
	sim.state.maneuver = null
	var cands := sim.query.transfer_candidates(sim.state, sim.max_speed)
	if cands.is_empty() or str(cands[0].coping_id) != l0r.coping_id:
		push_error("shared-x transfer: HUD/cands want L0 right got %s" % [cands])
		return false
	sim.set_input(Vector2.ZERO, false, true)
	sim.tick()
	if not sim.state.has_maneuver() \
			or (sim.state.maneuver as ManeuverPlan).kind != ManeuverPlan.Kind.TRANSFER:
		push_error("shared-x transfer: expected TRANSFER plan got reject=%s" % sim.state.last_reject)
		return false
	var xplan: ManeuverPlan = sim.state.maneuver
	var dest_h := float(xplan.land_height)
	var want_end := -l0r.outward_sign() * (PI * 0.5)
	if absf(wrapf(float(xplan.tilt_end) - want_end, -PI, PI)) > 0.01:
		push_error("shared-x transfer: tilt_end should be L0 geometric lean")
		return false
	var saw_mid_progress := false
	# Must still be transferring while clearly above the hang lip.
	for _i in range(240):
		if sim.state.is_hanging() and sim.state.hang_edge_id == dest_edge.id:
			break
		if not sim.state.has_maneuver() \
				and sim.state.position.z > dest_h + SimTolerances.CAPSULE_RADIUS:
			push_error(
				"shared-x transfer: ended above lip h=%.1f dest=%.1f"
				% [sim.state.position.z, dest_h]
			)
			return false
		if sim.state.has_maneuver():
			var pcur: ManeuverPlan = sim.state.maneuver
			if pcur.progress > 0.15 and pcur.progress < 0.95 \
					and sim.state.position.z > dest_h + 8.0:
				saw_mid_progress = true
		sim.set_input(Vector2.ZERO, false, false)
		sim.tick()
	if not saw_mid_progress:
		push_error("shared-x transfer: never saw mid transfer progress")
		return false
	if not sim.state.is_hanging() or sim.state.hang_edge_id != dest_edge.id:
		push_error(
			"shared-x transfer: hang=%s want %s reject=%s man=%s"
			% [
				sim.state.hang_edge_id,
				dest_edge.id,
				sim.state.last_reject,
				sim.state.maneuver.kind_name() if sim.state.has_maneuver() else "none",
			]
		)
		return false
	if sim.state.air_launch_surface_id != dest_edge.from_surface_id:
		push_error(
			"shared-x transfer: launch=%s want %s"
			% [sim.state.air_launch_surface_id, dest_edge.from_surface_id]
		)
		return false
	if sim.state.facing != "l":
		push_error("shared-x transfer: facing changed to %s" % sim.state.facing)
		return false
	if absf(sim.state.position.x - cx) > SimTolerances.ALIGN_EPS:
		push_error("shared-x transfer: x drifted %.2f" % sim.state.position.x)
		return false
	return true
