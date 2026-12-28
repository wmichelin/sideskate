class_name GrindSolver
extends RefCounted
## Straight rail grind: mount, coast, ollie/end leave.


const Grind := SimState.Grind
const AUTO_GRIND_MIN_SPEED := 30.0
const SQUARE_HIT := 0.02 # Ignore about one degree of steering noise.
# Clockwise from the nose in board space. Perpendicular landings alone slide.
const TWEAKS := [Grind.NOSEGRIND, Grind.OVERCROOK, Grind.FIFTY_FIFTY, Grind.FEEBLE,
	Grind.FIVE_O, Grind.SMITH, Grind.FIFTY_FIFTY, Grind.CROOK]

var model: ParkModel
var query: SurfaceQuery


func _init(m: ParkModel = null, q: SurfaceQuery = null) -> void:
	model = m
	query = q


static func held_grind(tweak: Vector2) -> int:
	if tweak.length_squared() < 0.55 * 0.55:
		return Grind.FIFTY_FIFTY
	return TWEAKS[posmod(roundi(Vector2.UP.angle_to(tweak) / (TAU / 8.0)), 8)]


## Curbs catch on entry. Ride-on bars can also be caught by pressing
## Ollie along the top of the box, including just after landing.
func try_slappy(state: SimState, previous: Vector3, tweak: Vector2, carving := false, hold := false) -> void:
	if state.tangent_velocity.length() < AUTO_GRIND_MIN_SPEED or state.falling or state.request_fall or not state.alive:
		return
	for id in model.all_rail_ids():
		var rail: RailSurface = model.rails[id]
		if not (rail.curb or (rail.banked and hold)) or not rail.in_span(state.position):
			continue
		if not _can_follow(rail, state.tangent_velocity):
			continue
		if absf(state.position.z - rail.base_height) > SimTolerances.CONTACT_EPS:
			continue
		var distance := absf(rail.offset(state.position))
		if distance > RailSurface.CURB_CATCH:
			continue
		# A slow start inside truck reach can still roll into the curb.
		# Don't pull a rider who already cleared it back onto the edge.
		if rail.curb and distance > RailSurface.CURB_HALF_WIDTH and rail.in_span(previous) \
				and distance >= absf(rail.offset(previous)):
			continue
		state.grind_kind = held_grind(tweak)
		_enter_grind(state, rail, state.tangent_velocity, carving)
		return


## Airborne + Ollie held + near a rail → lock on. Returns true if mounted.
func try_mount(state: SimState, grind_held: bool, tweak := Vector2.ZERO, carving := false) -> bool:
	if not grind_held:
		return false
	var candidate := mount_candidate(state)
	if candidate.is_empty():
		return false
	mount_air(state, model.rails[candidate], tweak, carving)
	return true


## A new descent can land on the launch curb once the pop cooldown expires.
static func can_land(state: SimState, rail: RailSurface) -> bool:
	var roll := Vector2(state.velocity.x, state.velocity.y)
	return state.velocity.z <= 0 and _eligible(state) and _can_follow(rail, roll) \
			and (rail.curb or absf(roll.dot(rail.axis)) >= AUTO_GRIND_MIN_SPEED)


## Jumping across the box should keep the line across it.
static func _can_follow(rail: RailSurface, roll: Vector2) -> bool:
	if rail.curb:
		return roll.length() >= AUTO_GRIND_MIN_SPEED
	if not rail.banked:
		return true
	var along := absf(roll.dot(rail.axis))
	return along >= AUTO_GRIND_MIN_SPEED and along >= 0.5 * roll.length()


static func _eligible(state: SimState) -> bool:
	return state.is_airborne() and state.alive and not state.falling and not state.request_fall \
			and not state.is_hanging() and not state.has_maneuver() and state.grind_remount_cooldown <= 0.0


## Accelerate only the descent directly over a rail. Keep the usual air sweep.
func pull_down(state: SimState) -> void:
	if not _eligible(state) or state.velocity.z > 0 or state.velocity.z <= -SimTolerances.RAIL_PULL_SPEED:
		return
	var roll := Vector2(state.velocity.x, state.velocity.y)
	for id in model.all_rail_ids():
		var rail: RailSurface = model.rails[id]
		var above := state.position.z - rail.top_height
		if above <= 0 or above > SimTolerances.RAIL_PULL_HEIGHT or not _can_follow(rail, roll):
			continue
		if rail.in_span(state.position) and absf(rail.offset(state.position)) <= SimTolerances.RAIL_SNAP_RADIUS:
			state.velocity.z = -SimTolerances.RAIL_PULL_SPEED
			return


static func mount_air(state: SimState, rail: RailSurface, tweak: Vector2, carving := false) -> void:
	# Sample the board before aligning to the rail. Either end can lead.
	if absf(cos(state.spin_yaw)) <= sin(SimTolerances.BOARDSLIDE_WINDOW):
		state.grind_kind = Grind.BOARDSLIDE
	else:
		state.grind_kind = held_grind(tweak)
	_enter_grind(state, rail, Vector2(state.velocity.x, state.velocity.y), carving)


## The mount the current physics pose would accept if Ollie were held.
func mount_candidate(state: SimState) -> String:
	if state == null or model == null:
		return ""
	if not _eligible(state):
		return ""
	var best_id := ""
	var best_d := INF
	var roll := Vector2(state.velocity.x, state.velocity.y)
	for id in model.all_rail_ids():
		var rail: RailSurface = model.rails[id]
		if not _can_follow(rail, roll):
			continue
		# Allow the front truck to reach the start of a ride-on bar,
		# without pulling the skater back after clearing its other end.
		if not rail.in_span(state.position, SimTolerances.CONTACT_EPS):
			if not rail.banked or not rail.in_span(state.position, SimTolerances.RAIL_TRUCK_REACH):
				continue
			if (rail.along(state.position) < 0.0) != (roll.dot(rail.axis) > 0.0):
				continue
		if (rail.curb or rail.banked) and state.velocity.z > 0.0:
			continue
		var d := rail.distance_to_pose(state.position)
		if d < best_d:
			best_d = d
			best_id = id
	if best_id.is_empty() or best_d > SimTolerances.RAIL_SNAP_RADIUS:
		return ""
	return best_id


static func _enter_grind(state: SimState, rail: RailSurface, roll: Vector2, carving: bool) -> void:
	# Align planar momentum to the rail without counting the drop as speed.
	var speed := roll.dot(rail.axis)
	if rail.curb and absf(speed) <= roll.length() * SQUARE_HIT:
		# Square hit: take the longer run, independent of world X or camera.
		var first_half := rail.along(state.position) <= rail.span() * 0.5 + SimTolerances.CONTACT_EPS
		speed = roll.length() if first_half else -roll.length()
	elif carving or rail.curb:
		var direction := signf(speed) if speed != 0.0 else (-1.0 if state.facing == "l" else 1.0)
		speed = direction * roll.length()
	state.clear_hang()
	state.maneuver = null
	state.mode = SimState.Mode.GRINDING
	state.surface_id = rail.id
	state.grind_rail_id = rail.id
	state.grind_along = speed
	state.grind_balance = 0.0
	state.grind_remount_cooldown = 0.0
	# Drop any air-spin residue so grind / leave start upright and aligned.
	state.spin_yaw = 0.0
	state.cancel_spin_land_settle()
	state.face_momentum(state.grind_along)
	state.spin_takeoff_facing = state.facing
	state.spin_handoff = false
	state.board_align_to_facing = true
	state.velocity = Vector3.ZERO
	state.tangent_velocity = Vector2.ZERO
	state.position = rail.closest(state.position)
	state.clear_air_peak()
	state.free_air_upright = false


## Physics tick while grinding.
func step(state: SimState, delta: float, tweak := Vector2.ZERO, ollie_accel := 0.0,
		max_speed := SimTolerances.DEFAULT_MAX_SPEED) -> void:
	if state == null or model == null or not state.is_grinding():
		return
	if not model.rails.has(state.grind_rail_id):
		_exit_to_air(state, 0.0)
		return
	var rail: RailSurface = model.rails[state.grind_rail_id]
	# A charge can recover speed on the rail. Never accelerate past cruise.
	if ollie_accel > 0.0 and absf(state.grind_along) < max_speed:
		state.grind_along = move_toward(state.grind_along, signf(state.grind_along) * max_speed, ollie_accel * delta)
	if state.grind_kind != Grind.BOARDSLIDE:
		state.grind_kind = held_grind(tweak)
	var along := state.grind_along
	var tangent := Vector3(rail.axis.x, rail.axis.y, 0.0)
	state.position += tangent * (along * delta)
	if not rail.in_span(state.position, 0.01):
		state.position = rail.closest(state.position)
		_exit_to_air(state, 0.0)
		# Nudge past the end so we do not remount instantly.
		state.position += tangent * signf(along) * maxf(SimTolerances.CONTACT_EPS * 2.0, 4.0)
		state.position.z = rail.top_height + 2.0
		state.grind_remount_cooldown = 0.25
		return


## Ollie release while grinding → free air with pop.
func ollie_out(state: SimState, pop_height_speed: float) -> void:
	if state == null or not state.is_grinding():
		return
	var top := state.position.z
	if model != null and model.rails.has(state.grind_rail_id):
		top = (model.rails[state.grind_rail_id] as RailSurface).top_height
	_exit_to_air(state, maxf(pop_height_speed, 0.0))
	# Clear the rail solid volume so same-tick air contact does not Reject.
	state.position.z = top + SimTolerances.CONTACT_EPS + 2.0
	state.grind_remount_cooldown = 0.2


func momentum(state: SimState) -> Vector2:
	var rail: RailSurface = model.rails.get(state.grind_rail_id) if model != null else null
	return (rail.axis if rail != null else Vector2.RIGHT) * state.grind_along


func _exit_to_air(state: SimState, vz: float) -> void:
	var rail_id := state.grind_rail_id
	var top := state.position.z
	if model != null and model.rails.has(rail_id):
		top = (model.rails[rail_id] as RailSurface).top_height
	var roll := momentum(state)
	state.clear_grind()
	state.mode = SimState.Mode.AIRBORNE
	state.surface_id = ""
	state.air_launch_surface_id = rail_id
	state.velocity = Vector3(roll.x, roll.y, vz)
	state.tangent_velocity = Vector2.ZERO
	state.reset_air_spin()
	state.position.z = maxf(state.position.z, top + SimTolerances.CONTACT_EPS + 1.0)
	state.note_air_height(state.position.z)
	state.free_air_upright = true
