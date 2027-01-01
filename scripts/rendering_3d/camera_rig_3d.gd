class_name CameraRig3D
extends Node3D
## Chase camera following the interpolated logical skater pose (render frames).

@export var target_path: NodePath = NodePath("../PlayerVisual")
## Gameplay player — fall bout gates X-only follow.
@export var player_path: NodePath = NodePath("../../Player")
## Presentation RiderFall body (reparented under World3D) — lateral track while falling.
@export var fall_box_path: NodePath = NodePath("../RiderFall")
var _rear := RearCamera.new()
var _cam: Camera3D
var _target: Node3D
var _player: Node
var _fall_box: Node3D
var _fall_lock_active: bool = false
var _fall_lock_y: float = 0.0
var _fall_lock_z: float = 0.0


func _ready() -> void:
	_cam = Camera3D.new()
	_cam.name = "Camera3D"
	_cam.current = true
	add_child(_cam)
	_target = get_node_or_null(target_path) as Node3D
	_player = get_node_or_null(player_path)
	_fall_box = get_node_or_null(fall_box_path) as Node3D
	if _player != null and _player.has_signal("completed_tick"):
		_player.completed_tick.connect(_on_tick)


func _on_tick(state: SimState, _popped: bool) -> void:
	if state.tick == 0:
		_rear = RearCamera.new()
		_fall_lock_active = false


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
	if _player == null or _target == null:
		return
	var sim: PlayerSim = _player.get_sim()
	if sim == null:
		return
	var motion: Vector3 = _player.motion_world(MotionVectors.Kind.MOMENTUM)
	_rear.follow(self, _cam, _focus_point(), motion, _player.travel_direction, sim, delta)


func panorama_travel() -> float:
	return _rear.sky_travel


func _focus_point() -> Vector3:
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
