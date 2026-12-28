class_name RearCamera
extends RefCounted
## Follow the same rolling frame as the controls. The board's trick rotation
## is independent, and no eased render value feeds back into the simulation.

const MAX_ORBIT := 5.3 # radians per second, including a deliberate reversal
const ORBIT_ACCEL := 54.0 # radians per second squared
const LIP_ANGLE := deg_to_rad(64.0)
const RETURN_ANGLE := deg_to_rad(84.0)

var _heading := 0.0
var _orbit_speed := 0.0
var _pace := 0.0
var _steep := 0.0
var _flank := 0.0
var _launch_height := 0.0
var _lift := 0.0
var _initialized := false
var sky_travel := 0.0


func follow(rig: Node3D, camera: Camera3D, focus: Vector3, motion: Vector3, direction: Vector2,
		sim: PlayerSim, delta: float) -> void:
	var middle := WorldSpace.logic_to_meters(sim.model.depth) * 0.5
	var state := sim.state
	var steep := 1.0 if state.is_hanging() else 0.0
	if state.is_grounded() and sim.model.pipes.has(state.surface_id):
		steep = smoothstep(0.0, 0.90, state.u)
	var plaza := sim.model.plaza
	var target := direction.angle() if plaza != null else _course(sim, direction, middle - focus.z)
	var bank := 0.0
	if plaza != null:
		# Open the inside of the curve. While the trucks follow the rim,
		# show the next way back into the park instead of empty deck.
		var radial := Vector2(-focus.x - middle, focus.z - middle)
		bank = smoothstep(middle - WorldSpace.logic_to_meters(plaza.bank_width), middle, radial.length())
		# Swing the boom to the inside of a wall before it could cross
		# the face. Keep the rider in profile against the painted track.
		var wall := 1.0 - smoothstep(0.0, 0.23, plaza.wall_gap(radial.angle()))
		var near_quarter := plaza.quarter_at(radial.angle()) != Vector2.ZERO
		var side := radial.normalized().cross(direction)
		var offset := lerpf(14.0, -26.0, wall * smoothstep(0.2, 0.95, bank))
		if near_quarter:
			offset = -21.0
		target += side * bank * deg_to_rad(offset)
		var distance := WorldSpace.meters_to_logic(radial.length())
		var quarter := state.quarter_speed > 0.0 or (state.is_grounded() and plaza.on_quarter(state.position))
		if quarter or (_flank != 0.0 and distance > plaza.radius - 230.0 and near_quarter):
			# Watch the apex from inside the bowl. Hold the same shoulder
			# through a straight approach and a change of direction.
			if _flank == 0.0:
				_flank = -1.0 if side < -0.03 else 1.0
			var theta := plaza.quarter_angle(distance)
			var climb := smoothstep(PlazaBowl.TOE, PlazaBowl.LIP, theta)
			steep = 1.0 if state.quarter_speed > 0.0 else climb
			var outward := radial.normalized().dot(direction)
			var yaw := lerpf(LIP_ANGLE, RETURN_ANGLE, 0.5 - 0.5 * outward)
			# Stay in front of the face while the board rolls back down.
			# Wait for space behind the rider before completing the turn.
			var returning := smoothstep(0.0, 0.35, -outward)
			var room := smoothstep(plaza.radius - 230.0, plaza.radius - 70.0, distance)
			var track := maxf(steep, returning * room)
			target = lerp_angle(target, radial.angle() + _flank * yaw, track)
		else:
			_flank = 0.0
	var speed := Vector2(motion.x, motion.z).length() if state.is_airborne() else motion.length()
	var pace := _pace if state.is_hanging() or state.quarter_speed > 0.0 else smoothstep(0.0, 7.0, speed)
	if not _initialized:
		_heading = target
		_launch_height = focus.y
		_lift = focus.y
		_pace = pace
		_steep = steep
		_initialized = true
	var arc := angle_difference(_heading, target)
	if absf(arc) >= PI - 0.001:
		# Pick the outside orbit on a full stop and reverse.
		arc = PI * (1.0 if direction.x * (focus.z - middle) >= 0.0 else -1.0)
	# Stay close to an ordinary carve. When a rail, wall or reversal changes
	# heading in one tick, ease into the orbit and out of it at the same rate.
	var dt := minf(delta, 1.0 / 24.0)
	if dt > 0.0:
		var rate := arc * (1.0 - exp(-15.0 * dt)) / dt
		_orbit_speed = move_toward(_orbit_speed, clampf(rate, -MAX_ORBIT, MAX_ORBIT), ORBIT_ACCEL * dt)
		_heading += _orbit_speed * dt
	var forward := Vector3(-cos(_heading), 0.0, sin(_heading))
	sky_travel = -_heading * 23.0 - cos(_heading) * (focus.z - middle)
	_pace = lerpf(_pace, pace, 1.0 - exp(-5.0 * delta))
	# Lower the lens toward the coping on the way up. This leaves sky
	# behind the board at the apex. Recover gradually on the way down.
	_steep = lerpf(_steep, steep, 1.0 - exp(-(12.0 if steep > _steep else 4.2) * delta))

	# Let the skater rise against a stable horizon. Keep the takeoff in
	# frame on ordinary ollies and follow the excess height on tall jumps.
	if not state.is_airborne():
		_launch_height = focus.y
	var rise := maxf(0.0, focus.y - _launch_height)
	var relief := minf((0.50 + 0.24 * _steep) * rise, 0.55)
	var airborne := smoothstep(0.0, 1.30, rise)
	_lift = lerpf(_lift, focus.y - relief, 1.0 - exp(-16.0 * delta))
	_lift = clampf(_lift, focus.y - 0.57, focus.y + 0.09)
	var foot := Vector3(focus.x, _lift, focus.z)
	var boom := 1.43 + 0.23 * _pace + 0.32 * airborne
	var height := 0.96 + 0.13 * _pace - 0.36 * _steep
	var aim := 0.23 - 0.12 * _steep
	if plaza != null:
		boom += 0.09 + 0.24 * bank
		height += 0.16 * bank
		aim += 0.035
	# Raise the sightline and bring the board closer without offsetting the
	# skater from the rail. Keep the full orbit distance on steep walls.
	var flat := 1.0 - _steep
	boom -= flat * (0.215 + 0.055 * airborne)
	height += flat * 0.04
	aim = lerpf(aim, 0.238, flat)
	rig.global_position = foot - forward * boom + Vector3.UP * height
	camera.fov = 54.0 + 5.0 * _pace + 1.8 * airborne
	camera.look_at(foot + forward * lerpf(0.99, 0.22, _steep) + Vector3.UP * aim)


## Start the orbit on the climb. Stay on the ride side of the coping until
## the board rolls back into the bowl. Keep the chosen side through the apex.
func _course(sim: PlayerSim, direction: Vector2, to_middle: float) -> float:
	var state := sim.state
	var heading := direction.angle()
	var pipe: PipeSurface = sim.model.pipes.get(state.surface_id)
	if state.is_hanging():
		var edge: TopologyEdge = sim.model.edges.get(state.hang_launch_edge_id)
		if edge != null:
			pipe = sim.model.pipes.get(edge.from_surface_id)
	if pipe == null:
		_flank = 0.0
		return heading
	var outward := pipe.outward_sign()
	if _flank == 0.0:
		var side := signf(direction.y) if absf(direction.y) > 0.15 else (1.0 if to_middle >= 0.0 else -1.0)
		_flank = side * outward
	var out_yaw := 0.0 if outward > 0.0 else PI
	if state.is_hanging():
		var launch := maxf(absf(state.hang_launch_along), 1.0)
		var progress := clampf(0.5 - 0.5 * state.velocity.z / launch, 0.0, 1.0)
		return out_yaw + _flank * lerpf(LIP_ANGLE, RETURN_ANGLE, smoothstep(0.0, 0.80, progress))
	if state.tangent_velocity.x <= 0.0:
		# The line of sight over a quarter circle opens gradually on descent.
		var clearance := (1.0 - state.u) * 0.47
		return lerp_angle(out_yaw + _flank * RETURN_ANGLE, heading, clearance)
	return lerp_angle(heading, out_yaw + _flank * LIP_ANGLE, smoothstep(0.06, 1.0, state.u))
