class_name TitleRider
extends Node3D
## A slow-motion loop of the authored clips for the title screen only.
## Both shoes and deck use the same animation sample as the gameplay rig.

const SKATER := preload("res://assets/characters/ssk_skater.glb")
const BOARD_SIZE := Vector3(0.40, 0.05, 0.14) * (1.738 / 0.55)
const FLIGHT := 3.8
const PERIOD := 6.0

var _editing := false
var _yaw := 0.0
var zoom := 1.0
var _zoom_out: Tween
var _blend := 0.0
var _start_pose: Array[Transform3D] = []
var _start_rotation: Vector3
var _start_height: float
var _enter_yaw := 150.0
@onready var _rider: Node3D = (load("res://assets/street/street_skater.glb") if GameSession.street else SKATER).instantiate()
@onready var _camera: Camera3D = $"../Camera"
@onready var _wide_size := _camera.size
@onready var _wide_position := _camera.position

var _clock := 1.10
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _bone: int
var _stance: SkaterStance
var _goofy := false
var _deck := MeshInstance3D.new()


func _ready() -> void:
	if GameSession.street:
		$"../Key".rotation_degrees = Vector3(-28, -117, 0)
		$"../Key".light_color = Color("#ffd497")
		$"../Key".light_energy = 1.26
		$"../Key".shadow_enabled = true
		$"../Key".directional_shadow_max_distance = 8.0
		$"../Rim".rotation_degrees = Vector3(-19, -51, 0)
		$"../Rim".light_energy = 1.78
		$"../Environment".environment = $"../Environment".environment.duplicate()
		$"../Environment".environment.ambient_light_color = Color("#e4dada")
		$"../Environment".environment.ambient_light_energy = 0.40
	add_child(_rider)
	GameSession.skater_look.apply(_rider)
	_goofy = GameSession.skater_look.goofy
	_player = _rider.find_children("*", "AnimationPlayer", true, false)[0]
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_skeleton = _rider.find_children("*", "Skeleton3D", true, false)[0]
	_stance = SkaterStance.new(_skeleton)
	_bone = _skeleton.find_bone("board_pose")
	_deck.mesh = Skateboard.build(Vector3(0.87, 0.092, 0.223) if GameSession.street else BOARD_SIZE)
	add_child(_deck)
	_sample()


func edit_look(enabled: bool) -> void:
	_stance.restore()
	_start_pose.clear()
	for i in _skeleton.get_bone_count():
		_start_pose.append(_skeleton.get_bone_pose(i))
	_start_rotation = rotation
	_start_height = position.y
	if enabled:
		_enter_yaw = (180 - rotation_degrees.y if _goofy else rotation_degrees.y) - _yaw
	_editing = enabled
	preview(GameSession.skater_look)


func preview(look: SkaterLook) -> void:
	look.apply(_rider)
	_goofy = look.goofy
	_sample()


func turn(degrees: float) -> void:
	_yaw += degrees
	_sample()


func set_zoom(value: float) -> void:
	if _zoom_out != null:
		_zoom_out.kill()
	zoom = clampf(value, 1.0, 2.2)
	_frame()


func show_outfit() -> void:
	if zoom <= 1.0 or (_zoom_out != null and _zoom_out.is_running()):
		return
	_zoom_out = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_zoom_out.tween_property(self, "zoom", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func reset_view() -> void:
	_yaw = 0.0
	_enter_yaw = 150.0
	set_zoom(1.0)
	_sample()


func _frame() -> void:
	var close := (zoom - 1.0) / 1.2
	if GameSession.street:
		_camera.size = lerpf(1.91, 2.18, _blend) / zoom
		_camera.position.y = lerpf(0.91 - 0.08 * _blend, 1.35, close)
		return
	_camera.size = lerpf(_wide_size, 2.45, _blend) / zoom
	_camera.position.y = lerpf(lerpf(_wide_position.y, 0.78, _blend), 1.34 + position.y, close)


func _physics_process(delta: float) -> void:
	_clock = fmod(_clock + delta, PERIOD)
	_blend = move_toward(_blend, 1.0 if _editing else 0.0, delta / 0.30)
	_sample()


func _sample() -> void:
	_stance.restore()
	if GameSession.street:
		rotation_degrees.y = 163.0 + _yaw
		_pose(&"street_idle", _clock / PERIOD)
		_deck.basis = Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT)
		_deck.position = Vector3(-0.404, 0.435, 0.11)
		_frame()
		return
	if _editing:
		position.y = 0
		var yaw := _enter_yaw + _yaw
		rotation_degrees = Vector3(0, 180.0 - yaw if _goofy else yaw, 0)
		var duration := _player.get_animation(SkaterAnimationController.RIDE).length
		_pose(SkaterAnimationController.RIDE, fmod(_clock, duration) / duration)
	else:
		_sample_trick()
	if not _start_pose.is_empty():
		var t := smoothstep(0.0, 1.0, _blend if _editing else 1.0 - _blend)
		position.y = lerpf(_start_height, position.y, t)
		rotation = Vector3(0, lerp_angle(_start_rotation.y, rotation.y, t), lerp_angle(_start_rotation.z, rotation.z, t))
		for i in _start_pose.size():
			_skeleton.set_bone_pose(i, _start_pose[i].interpolate_with(_skeleton.get_bone_pose(i), t))
		if t >= 1.0:
			_start_pose.clear()
	_frame()
	_deck.basis = Skateboard.marker_rotation(_skeleton, _bone)
	if _goofy:
		_stance.mirror()
		_deck.basis = SkaterStance.board(_deck.basis)
	_deck.position = _deck.basis * Vector3.DOWN * BOARD_SIZE.y * 0.5


func _sample_trick() -> void:
	var t := clampf(_clock / FLIGHT, 0.0, 1.0)
	# Linger through the flick, then compress into the landing.
	var phase := t + sin(TAU * t) * 0.085
	var lift := 4.0 * phase * (1.0 - phase)
	position.y = 0.57 * lift
	var yaw := 168 - 18 * lift + _yaw
	rotation_degrees = Vector3(0, 180.0 - yaw if _goofy else yaw, 9 * lift)
	if _clock < FLIGHT:
		_pose(SkaterAnimationController.KICKFLIP, phase)
	elif _clock < 4.55:
		_pose(SkaterAnimationController.LAND, inverse_lerp(FLIGHT, 4.55, _clock))
	elif _clock < 5.22:
		_pose(SkaterAnimationController.RIDE, inverse_lerp(4.55, 5.22, _clock))
	else:
		_pose(SkaterAnimationController.CHARGE, inverse_lerp(5.22, PERIOD, _clock))


func _pose(clip: StringName, progress: float) -> void:
	if _player.current_animation != clip:
		_player.play(clip)
	_player.seek(progress * _player.get_animation(clip).length, true)
	_player.advance(0.0)
