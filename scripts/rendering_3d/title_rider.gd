class_name TitleRider
extends Node3D
## Live portrait shared by the title screen and the wardrobe.

const SKATER := preload("res://assets/street/street_skater.glb")
const PERIOD := 6.0

var _editing := false
var _yaw := 0.0
var zoom := 1.0
var _zoom_out: Tween
var _blend := 0.0
@onready var _rider: Node3D = SKATER.instantiate()
@onready var _camera: Camera3D = $"../Camera"

var _clock := 1.10
var _player: AnimationPlayer
var _deck := MeshInstance3D.new()
var _design := -1


func _ready() -> void:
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
	_player = _rider.find_children("*", "AnimationPlayer", true, false)[0]
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	add_child(_deck)
	preview(GameSession.skater_look)


func edit_look(enabled: bool) -> void:
	_editing = enabled
	preview(GameSession.skater_look)


func preview(look: SkaterLook) -> void:
	if _design != look.choices.Deck:
		_design = look.choices.Deck
		_deck.mesh = Skateboard.build(Vector3(0.87, 0.092, 0.223), _design)
	look.apply(_rider)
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
	set_zoom(1.0)
	_sample()


func _frame() -> void:
	var close := (zoom - 1.0) / 1.2
	_camera.size = lerpf(1.91, 2.18, _blend) / zoom
	_camera.position.y = lerpf(0.91 - 0.08 * _blend, 1.35, close)


func _physics_process(delta: float) -> void:
	_clock = fmod(_clock + delta, PERIOD)
	_blend = move_toward(_blend, 1.0 if _editing else 0.0, delta / 0.30)
	_sample()


func _sample() -> void:
	rotation_degrees.y = 163.0 + _yaw
	_pose(&"street_idle", _clock / PERIOD)
	_deck.basis = Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT)
	_deck.position = Vector3(-0.404, 0.435, 0.11)
	_frame()


func _pose(clip: StringName, progress: float) -> void:
	if _player.current_animation != clip:
		_player.play(clip)
	_player.seek(progress * _player.get_animation(clip).length, true)
	_player.advance(0.0)
