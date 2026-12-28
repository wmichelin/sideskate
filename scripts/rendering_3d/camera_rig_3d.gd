class_name CameraRig3D
extends Node3D
## Orbit Camera3D following the interpolated logical skater pose (render frames).

@export var target_path: NodePath = NodePath("../PlayerVisual")
## Gameplay player — fall bout gates X-only follow.
@export var player_path: NodePath = NodePath("../../Player")
## Presentation RiderFall body (reparented under World3D) — lateral track while falling.
@export var fall_box_path: NodePath = NodePath("../RiderFall")
## Radial distance from focus (zoom).
@export var distance: float = 2.64
## Elevation angle in degrees. 0 = horizon behind; positive = above looking down.
@export var pitch_deg: float = 26.0
## Orbit yaw in degrees around the focus (0 = behind, looking +Z into the park).
@export var yaw_deg: float = 0.0
@export var fov_deg: float = 64.0
@export var look_ahead: float = 0.42
@export var screen_y_bias: float = 0.115
## Direct follow — no extra physics-step lag; presenter already interpolates.
@export var follow_smooth: float = 0.0

const MAX_LEAD := 0.85
var _framing := 0.0
var _bank_pitch := 0.0
var _last_descent := 0.0
var _impact := 0.0
var _impact_age := 1.0
var _rear: RearCamera
var _cam: Camera3D
var _target: Node3D
var _player: Node
var _fall_box: Node3D
var _manual_origin: Vector3 = Vector3.ZERO
var use_manual_origin: bool = false
var _fall_lock_active: bool = false
var _fall_lock_y: float = 0.0
var _fall_lock_z: float = 0.0


func _ready() -> void:
	_cam = Camera3D.new()
	_cam.name = "Camera3D"
	_cam.current = true
	_cam.fov = fov_deg
	add_child(_cam)
	_target = get_node_or_null(target_path) as Node3D
	_player = get_node_or_null(player_path)
	_fall_box = get_node_or_null(fall_box_path) as Node3D
	if _player != null and _player.has_signal("completed_tick"):
		_player.completed_tick.connect(_on_tick)


func _on_tick(state: SimState, _popped: bool) -> void:
	if state.tick == 0:
		_rear = null
		_last_descent = 0.0
		_impact = 0.0
		_fall_lock_active = false
	if state.is_grounded() and not state.falling and _last_descent > 0.0:
		_impact = smoothstep(400.0, 1050.0, _last_descent)
		_impact_age = 0.0
	_last_descent = maxf(0.0, -state.velocity.z) if state.is_airborne() and not state.falling else 0.0


func set_follow_world(origin: Vector3) -> void:
	use_manual_origin = true
	_manual_origin = origin


func clear_manual_origin() -> void:
	use_manual_origin = false


## During a fall bout: track target X, hold Y/Z from fall start. Otherwise full follow.
func focus_with_fall_lock(target_pos: Vector3, falling: bool) -> Vector3:
	if falling:
		if not _fall_lock_active:
			_fall_lock_active = true
			_fall_lock_y = target_pos.y
			_fall_lock_z = target_pos.z
		return Vector3(target_pos.x, _fall_lock_y, _fall_lock_z)
	_fall_lock_active = false
	return target_pos


func _process(delta: float) -> void:
	# Ease in through the crouch and catch. Widen when skating fast so
	# upcoming transitions stay visible. The follow target never changes.
	var framing := 0.0
	var lead := 0.0
	var lead_limit := MAX_LEAD
	var focus := _focus_point()
	_bank_pitch = 0.0
	if _player != null and _player.has_method("get_sim"):
		var sim: PlayerSim = _player.get_sim()
		if sim != null:
			var motion: Vector3 = _player.motion_world(MotionVectors.Kind.MOMENTUM)
			if not use_manual_origin and GameSession.rear_view:
				if _rear == null:
					_rear = RearCamera.new()
					_cam.h_offset = 0.0
					_cam.v_offset = 0.0
					_framing = 0.0
				_rear.follow(self, _cam, focus, motion, _player.travel_direction, sim, delta)
				return
			if not use_manual_origin and sim.model.plaza != null:
				# At the near lip the bank is steeper than the usual side
				# view. Ease above it so the wheels stay in sight.
				var width := WorldSpace.logic_to_meters(sim.model.plaza.bank_width)
				_bank_pitch = 13.0 * (1.0 - smoothstep(0.5 * width, 3.0 * width, focus.z))
			if _rear != null:
				# A past landing in rear view must not kick the side camera.
				_impact_age = 1.0
				_rear = null
			if not use_manual_origin and not sim.state.falling:
				lead = clampf(-motion.x * 0.095, -MAX_LEAD, MAX_LEAD)
				# Looking past the coping puts the camera behind the pipe.
				# Ease back over the board as the ride face turns vertical.
				if sim.model.pipes.has(sim.state.surface_id):
					lead_limit *= 1.0 - smoothstep(0.0, 0.65, sim.state.u)
				elif sim.state.is_hanging() or sim.model.walls.has(sim.state.surface_id):
					lead_limit = 0.0
			framing = 4.0 * absf(sim.state.tangent_velocity.x) / maxf(sim.max_speed, 1.0)
			if PlatformCaps.should_show_touch_controls():
				framing -= 5.0
			if sim.tricks.active != TrickRun.NONE:
				framing = -13.0 * (1.0 - smoothstep(0.62, 1.0, sim.tricks.progress))
			elif sim.ollie_charge > 0:
				framing = -7.0 * sim.ollie_charge
	# Move the view inside the orbit so the follow target stays on the board.
	var offset := lerpf(_cam.h_offset, lead, 1.0 - exp(-5.5 * delta))
	_cam.h_offset = clampf(offset, -lead_limit, lead_limit)
	_impact_age = minf(1.0, _impact_age + delta / 0.20)
	_cam.v_offset = -0.065 * _impact * sin(PI * _impact_age) * (1.0 - _impact_age)
	_framing = lerpf(_framing, framing, 1.0 - exp(-10.0 * delta))
	_cam.fov = clampf(fov_deg + _framing, 10.0, 150.0)
	var desired := focus + _orbit_offset()
	if follow_smooth > 0.0:
		global_position = global_position.lerp(desired, clampf(follow_smooth * delta, 0.0, 1.0))
	else:
		global_position = desired
	var yaw := deg_to_rad(yaw_deg)
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var look_at_pt := focus + forward * look_ahead + Vector3(0.0, screen_y_bias * distance, 0.0)
	var to_focus := look_at_pt - _cam.global_position
	# Avoid look_at singularity when orbiting over the poles (±90° pitch).
	var up := Vector3.UP
	if absf(to_focus.normalized().dot(Vector3.UP)) > 0.98:
		up = Vector3.FORWARD.rotated(Vector3.UP, yaw)
	if to_focus.length_squared() > 0.0001:
		_cam.look_at(look_at_pt, up)


func panorama_travel(side_travel: float) -> float:
	return _rear.sky_travel if _rear != null else side_travel


func _focus_point() -> Vector3:
	if use_manual_origin:
		return _manual_origin
	if _target == null:
		_target = get_node_or_null(target_path) as Node3D
	if _player == null:
		_player = get_node_or_null(player_path)
	var falling := (
		_player != null
		and _player.has_method("is_falling")
		and bool(_player.call("is_falling"))
	)
	# Sim pose often parks X during a fall; the visible tumble is RiderFall.
	var raw := _fall_track_position(falling)
	return focus_with_fall_lock(raw, falling)


## World focus sample: RiderFall X while tumbling, else PlayerVisual.
func _fall_track_position(falling: bool) -> Vector3:
	var base := _target.global_position if _target != null else Vector3.ZERO
	if not falling:
		return base
	if _fall_box == null or not is_instance_valid(_fall_box):
		_fall_box = get_node_or_null(fall_box_path) as Node3D
	if _fall_box == null or not _fall_box.visible:
		return base
	if _fall_box is RigidBody3D and bool((_fall_box as RigidBody3D).freeze):
		return base
	return Vector3(_fall_box.global_position.x, base.y, base.z)


func _orbit_offset() -> Vector3:
	var yaw := deg_to_rad(yaw_deg)
	var pitch := deg_to_rad(pitch_deg + _bank_pitch)
	# Spherical offset: pitch rotates from −Z toward +Y; yaw spins around up.
	var offset := Vector3(0.0, 0.0, -distance)
	offset = offset.rotated(Vector3.RIGHT, pitch)
	offset = offset.rotated(Vector3.UP, yaw)
	return offset


func calibration_error_px(level: RampLevel, samples: Array) -> float:
	## Max |2D project screen − Camera3D.unproject| over sample dicts {x,z,h}.
	if level == null or _cam == null:
		return INF
	var worst := 0.0
	for s in samples:
		var x := float(s.get("x", 0.0))
		var z := float(s.get("z", 0.0))
		var h := float(s.get("h", 0.0))
		var p2: Dictionary = level.project_surface(x, z, h)
		var screen_2d := Vector2(float(p2.screen_x), float(p2.ground_y) - float(p2.surface_screen_h))
		var world := WorldSpace.logical_to_world(x, z, h)
		var screen_3d: Vector2 = _cam.unproject_position(world)
		var err := screen_2d.distance_to(screen_3d)
		worst = maxf(worst, err)
	return worst
