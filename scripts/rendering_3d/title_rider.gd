extends Node3D
## A slow-motion loop of the authored clips for the title screen only.
## Both shoes and deck use the same animation sample as the gameplay rig.

const SKATER := preload("res://assets/characters/ssk_skater.glb")
const BOARD_SIZE := Vector3(0.40, 0.05, 0.14) * (1.738 / 0.55)
const FLIGHT := 3.8
const PERIOD := 6.0

var _clock := 1.10
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _bone: int
var _deck := MeshInstance3D.new()


func _ready() -> void:
	var rider := SKATER.instantiate()
	add_child(rider)
	GameSession.skater_look.apply(rider)
	_player = rider.find_children("*", "AnimationPlayer", true, false)[0]
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_skeleton = rider.find_children("*", "Skeleton3D", true, false)[0]
	_bone = _skeleton.find_bone("board_pose")
	_deck.mesh = Skateboard.build(BOARD_SIZE)
	add_child(_deck)
	_sample()


func _physics_process(delta: float) -> void:
	_clock = fmod(_clock + delta, PERIOD)
	_sample()


func _sample() -> void:
	var t := clampf(_clock / FLIGHT, 0.0, 1.0)
	# Linger through the flick, then compress into the landing.
	var phase := t + sin(TAU * t) * 0.085
	var lift := 4.0 * phase * (1.0 - phase)
	position.y = 0.57 * lift
	rotation_degrees = Vector3(0, 168 - 18 * lift, 9 * lift)
	if _clock < FLIGHT:
		_pose(SkaterAnimationController.KICKFLIP, phase)
	elif _clock < 4.55:
		_pose(SkaterAnimationController.LAND, inverse_lerp(FLIGHT, 4.55, _clock))
	elif _clock < 5.22:
		_pose(SkaterAnimationController.RIDE, inverse_lerp(4.55, 5.22, _clock))
	else:
		_pose(SkaterAnimationController.CHARGE, inverse_lerp(5.22, PERIOD, _clock))
	_deck.basis = Skateboard.marker_rotation(_skeleton, _bone)
	_deck.position = _deck.basis * Vector3.DOWN * BOARD_SIZE.y * 0.5


func _pose(clip: StringName, progress: float) -> void:
	if _player.current_animation != clip:
		_player.play(clip)
	_player.seek(progress * _player.get_animation(clip).length, true)
	_player.advance(0.0)
