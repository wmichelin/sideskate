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
	if not _eligible(state):
		return false
	var speed := state.velocity.x if state.is_airborne() else state.tangent_velocity.x
	if absf(speed) < MIN_SPEED:
		return false
	var deck := model.get_patch(hit.get("wall_deck_id", hit.surface_id))
	if deck == null or deck.height - deck.base_height < 60.0 or next.z < deck.base_height - 1.0:
		return false
	var side := signf(steer)
	# A corner alone is not enough. Require a short stretch ahead on the same face.
	var top := deck.wallride_top(next.x, hit.wall_depth, side)
	var ahead := deck.wallride_top(next.x + signf(speed) * 36.0, hit.wall_depth, side)
	if is_nan(top) or next.z > top - 12.0 or is_nan(ahead) or ahead < deck.base_height + 4.0:
		return false
	var at := Vector3(next.x, hit.wall_depth - side * CLEARANCE, maxf(next.z, deck.base_height))
	_mount(state, deck.id, at, Vector2(speed, 0.0), side)
	return true


## Steer outward from the bank, or carry an angled jump into the same
## face. Coasting around the rim without turning remains a full lap.
static func try_rim(bowl: PlazaBowl, state: SimState, next: Vector3, wish: Vector2) -> bool:
	if bowl.rim_walls.is_empty():
		return false
	var radial := Vector2(next.x, next.y) - bowl.center
	var track := bowl.wall_radius() - CLEARANCE
	if radial.length_squared() < (track - 2.0) * (track - 2.0) or not _eligible(state):
		return false
	var normal := radial.normalized()
	var roll := state.tangent_velocity
	if state.is_airborne():
		roll = Vector2(state.velocity.x, state.velocity.y)
		# A hop parallel to the wall still belongs to the player.
		if roll.dot(normal) < 15.0 or next.z < bowl.wall_base() or next.z > bowl.wall_base() + PlazaBowl.WALL_HEIGHT - 24.0:
			return false
	elif wish.dot(normal) < 0.22:
		return false
	var along := normal.cross(roll)
	if absf(along) < MIN_SPEED or bowl.wall_gap(radial.angle()) > 0.0 \
			or bowl.wall_gap(radial.angle() + signf(along) * 60.0 / track) > 0.0:
		return false
	var p := bowl.center + normal * track
	var at := Vector3(p.x, p.y, maxf(next.z, bowl.wall_base()))
	var tangent := Vector2(-normal.y, normal.x) * signf(along)
	_mount(state, bowl.surface_id, at, tangent * roll.length(), signf(along))
	return true


static func _eligible(state: SimState) -> bool:
	return state.alive and state.wall_side == 0.0 and not state.falling and not state.request_fall \
			and not state.has_maneuver() and not state.is_hanging() and not state.spin_settling and not state.spin_pending_rebase


static func _mount(state: SimState, id: String, at: Vector3, roll: Vector2, side: float) -> void:
	state.wall_side = side
	state.wall_time = 0.0
	state.wall_entry = at.z
	state.position = at
	state.mode = SimState.Mode.WALLRIDE
	state.surface_id = id
	state.velocity = Vector3.ZERO
	state.tangent_velocity = roll
	state.face_momentum(roll.x)
	state.reset_air_spin()
	state.board_align_to_facing = true
	state.clear_air_peak()
	state.free_air_upright = false


static func step(model: ParkModel, state: SimState, delta: float) -> void:
	var deck: SupportPatch = model.patches[state.surface_id]
	var base := deck.base_height
	var ceiling := deck.height
	var speed := absf(state.tangent_velocity.x)
	var top: float
	if deck.plaza != null:
		var bowl := deck.plaza
		base = bowl.wall_base()
		ceiling = base + PlazaBowl.WALL_HEIGHT
		speed = state.tangent_velocity.length()
		var radius := bowl.wall_radius() - CLEARANCE
		var radial := Vector2(state.position.x, state.position.y) - bowl.center
		var angle := radial.angle() + state.wall_side * speed * delta / radius
		var normal := Vector2.from_angle(angle)
		var at := bowl.center + normal * radius
		state.position.x = at.x
		state.position.y = at.y
		state.tangent_velocity = Vector2(-normal.y, normal.x) * (state.wall_side * speed)
		state.face_momentum(state.tangent_velocity.x)
		top = ceiling if bowl.wall_gap(angle) <= 0.0 else NAN
	else:
		state.position.x += state.tangent_velocity.x * delta
		var depth := state.position.y + state.wall_side * CLEARANCE
		top = deck.wallride_top(state.position.x, depth, state.wall_side)
	state.wall_time += delta
	# Ease from the actual catch height up to the apex, then down to the base.
	var t := minf(1.0, state.wall_time / DURATION)
	var peak := minf(ceiling - 10.0, maxf(state.wall_entry + 20.0, base + speed * 0.22))
	var floor_clearance := 0.0 if model.wrap_x > 0.0 else 4.0
	var low := state.wall_entry if t < 0.5 else base + floor_clearance
	var arc := lerpf(low, peak, 4.0 * t * (1.0 - t))
	# The wall can support the natural arc but cannot pull the board down.
	# Carry its tangent into free air when the face ends or drops away.
	state.position.z = arc
	if t >= 1.0:
		leave(model, state)
	elif is_nan(top) or arc > top - 4.0:
		var vertical_speed := (peak - low) * 4.0 * (1.0 - 2.0 * t) / DURATION
		leave(model, state, vertical_speed)


static func leave(model: ParkModel, state: SimState, vertical_speed := 0.0) -> void:
	state.mode = SimState.Mode.AIRBORNE
	state.wall_exit_id = state.surface_id
	state.surface_id = ""
	state.air_launch_surface_id = ""
	var roll := Vector2(state.tangent_velocity.x, -state.wall_side * 100.0)
	if model.plaza != null:
		# Peel off toward the park in the local frame, keeping speed.
		var radial := Vector2(state.position.x, state.position.y) - model.plaza.center
		var speed := state.tangent_velocity.length()
		var push := 0.44 if vertical_speed > 0.0 else 0.26
		roll = (state.tangent_velocity - radial.normalized() * (speed * push)).normalized() * speed
	state.velocity = Vector3(roll.x, roll.y, vertical_speed)
	state.tangent_velocity = Vector2.ZERO
	state.wall_time = 0.0
	state.wall_entry = 0.0
	state.wall_push = PUSH_TIME
	state.reset_air_spin()
	state.note_air_height(state.position.z)
	state.free_air_upright = true


## Give the trucks room to clear. One continuous push into a face cannot
## score a second ride without steering away or centering first.
static func exit_steer(model: ParkModel, state: SimState, wish: Vector2, delta: float, stick_held := false) -> Vector2:
	if state.wall_side == 0.0 or state.is_wallriding():
		return wish
	if model.plaza != null:
		state.wall_push = maxf(0.0, state.wall_push - delta)
		var radial := Vector2(state.position.x, state.position.y) - model.plaza.center
		if state.wall_push <= 0.0 and (wish.dot(radial.normalized()) < 0.15 or radial.length() < model.plaza.radius - 100.0):
			state.wall_side = 0.0
			state.wall_exit_id = ""
		return wish
	if state.wall_push > 0.0:
		state.wall_push = maxf(0.0, state.wall_push - delta)
		# The wall supplies a short clearance push, not sustained steering.
		if state.wall_push == 0.0 and state.ollie_in_flight and not state.falling:
			state.velocity.y = 0.0
		wish.y = -state.wall_side * 0.60
	elif state.ollie_in_flight and (stick_held or wish.y * state.wall_side >= 0.15):
		# Spinning above the deck does not count as releasing the wall approach.
		wish.y = 0.0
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
