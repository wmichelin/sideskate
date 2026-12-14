class_name WallrideSolver
extends RefCounted
## Ride a deck side and its flush quarterpipe or bank endcaps as one face.

const MIN_SPEED := 160.0
const DURATION := 0.78
const CLEARANCE := SimTolerances.CAPSULE_RADIUS + 1.0
const PUSH_TIME := 0.15


static func try_mount(model: ParkModel, state: SimState, hit: Dictionary, next: Vector3, steer: float) -> bool:
	if not hit.has("wall_depth") or hit.sign * steer > -0.25:
		return false
	if not state.alive or state.wall_side != 0.0 or state.falling or state.request_fall \
			or state.has_maneuver() or state.is_hanging() or state.spin_settling or state.spin_pending_rebase:
		return false
	var speed := state.velocity.x if state.is_airborne() else state.tangent_velocity.x
	if absf(speed) < MIN_SPEED:
		return false
	var deck := model.get_patch(hit.get("wall_deck_id", hit.surface_id))
	if deck == null or deck.height - deck.base_height < 60.0 or next.z < deck.base_height - 1.0:
		return false
	var side := signf(steer)
	# A corner alone is not enough. Require a short stretch ahead on the same face.
	var top := _ride_ceiling(deck, next.x, hit.wall_depth, side, speed)
	var ahead := deck.wallride_top(next.x + signf(speed) * 36.0, hit.wall_depth, side)
	if is_nan(top) or next.z > top - 12.0 or is_nan(ahead) or ahead < deck.base_height + 4.0:
		return false
	state.wall_side = side
	state.wall_time = 0.0
	state.wall_entry = maxf(next.z, deck.base_height)
	state.position = Vector3(next.x, hit.wall_depth - side * CLEARANCE, state.wall_entry)
	state.mode = SimState.Mode.WALLRIDE
	state.surface_id = deck.id
	state.velocity = Vector3.ZERO
	state.tangent_velocity = Vector2(speed, 0.0)
	state.face_momentum(speed)
	state.reset_air_spin()
	state.board_align_to_facing = true
	state.clear_air_peak()
	state.free_air_upright = false
	return true


## A quarterpipe is vertical at the coping. Start descending on the deck
## along the tangent at 45 degrees, then follow the shallower lower curve.
static func _ride_ceiling(deck: SupportPatch, x: float, depth: float, side: float, speed: float) -> float:
	var top := deck.wallride_top(x, depth, side)
	if is_nan(top):
		return NAN
	for cap in deck.wallride_ends:
		if cap.side != side or absf(cap.depth - depth) > 0.001 or not cap.slope is PipeSurface:
			continue
		var pipe: PipeSurface = cap.slope
		if pipe.outward_sign() * speed >= 0.0:
			continue
		var distance := (x - pipe.x_at_theta(depth, PI * 0.25)) * pipe.outward_sign()
		if distance > 0.0:
			var sample := pipe.sample_at_z(depth)
			var gradient := (deck.height - deck.base_height) / float(sample.radius)
			top = minf(top, pipe.height_at_theta(depth, PI * 0.25) + gradient * distance)
	return top


static func step(model: ParkModel, state: SimState, delta: float) -> void:
	var deck: SupportPatch = model.patches[state.surface_id]
	var x := state.position.x + state.tangent_velocity.x * delta
	var depth := state.position.y + state.wall_side * CLEARANCE
	var top := _ride_ceiling(deck, x, depth, state.wall_side, state.tangent_velocity.x)
	if is_nan(top) or top <= deck.base_height + 4.0:
		leave(state)
		return
	state.wall_time += delta
	state.position.x = x
	# Ease from the actual catch height up to the apex, then down to the base.
	var t := minf(1.0, state.wall_time / DURATION)
	var peak := minf(deck.height - 10.0, maxf(state.wall_entry + 20.0,
			deck.base_height + absf(state.tangent_velocity.x) * 0.22))
	var low := state.wall_entry if t < 0.5 else deck.base_height + 4.0
	var arc := lerpf(low, peak, 4.0 * t * (1.0 - t))
	state.position.z = minf(top - 4.0, arc)
	if t >= 1.0:
		leave(state)


static func leave(state: SimState, pop := 0.0) -> void:
	state.mode = SimState.Mode.AIRBORNE
	state.wall_exit_id = state.surface_id
	state.surface_id = ""
	state.air_launch_surface_id = ""
	state.velocity = Vector3(state.tangent_velocity.x, -state.wall_side * 100.0, pop)
	state.tangent_velocity = Vector2.ZERO
	state.wall_time = 0.0
	state.wall_entry = 0.0
	state.wall_push = PUSH_TIME
	state.reset_air_spin()
	state.note_air_height(state.position.z)
	state.free_air_upright = true


## Give the trucks room to clear. One continuous push into a face cannot
## score a second ride without steering away or centering first.
static func exit_steer(model: ParkModel, state: SimState, wish: Vector2, delta: float) -> Vector2:
	if state.wall_side == 0.0 or state.is_wallriding():
		return wish
	if state.wall_push > 0.0:
		state.wall_push = maxf(0.0, state.wall_push - delta)
		wish.y = -state.wall_side * 0.60
	else:
		var deck: SupportPatch = model.patches.get(state.wall_exit_id)
		if wish.y * state.wall_side < 0.15 or deck == null or state.position.z > deck.height \
				or not _beside_face(deck, state):
			state.wall_side = 0.0
			state.wall_exit_id = ""
		else:
			wish.y = 0.0
	return wish


static func _beside_face(deck: SupportPatch, state: SimState) -> bool:
	var probe := state.position.y + state.wall_side * 32.0
	if deck.contains_xz(state.position.x, probe):
		return true
	for cap in deck.wallride_ends:
		if cap.side == state.wall_side and cap.slope.contains_xz(state.position.x, probe):
			return true
	return false
