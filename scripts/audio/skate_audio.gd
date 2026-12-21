class_name SkateAudio
extends Node
## The player publishes completed physics ticks. This node only controls sound.

@export var wheels: AudioStreamWAV
@export var rail: AudioStreamWAV
@export var pop: AudioStreamWAV
@export var landing: AudioStreamWAV
@export var fall: AudioStreamWAV

const MOTION_THRESHOLD := 8.0

@onready var _contact: AudioStreamPlayer = $Contact
@onready var _impact: AudioStreamPlayer = $Impact
@onready var _scuff: AudioStreamPlayer = $Scuff
const FLICK := preload("res://assets/audio/flick.wav")
const CATCH := preload("res://assets/audio/catch.wav")
var _shoe := AudioStreamPlayer.new()
var _board_pitch := 1.0
var _previous_progress := 0.0
var _vertical_speed := 0.0
var _last_state: SimState
var _was_airborne := false
var _was_falling := false


func set_board_pitch(pitch: float) -> void:
	_board_pitch = pitch
	_shoe.pitch_scale = pitch


func _ready() -> void:
	add_child(_shoe)
	for player in [_contact, _impact, _scuff, _shoe]:
		player.bus = AudioMix.GAME_BUS
	get_node("../Player").completed_tick.connect(observe_tick)


func observe_tick(state: SimState, popped: bool) -> void:
	# Reload and respawn are not landings. A new sim owns its own contact history.
	if state != _last_state or not state.alive:
		_was_airborne = false
		_was_falling = false
		_last_state = state
		_previous_progress = 0.0
		_vertical_speed = 0.0
		_shoe.stop()
		_scuff.stop()
	if not state.alive:
		_contact.stop()
		_impact.stop()
		return
	var sim: PlayerSim = $"../Player".get_sim()
	var reverting := sim != null and sim.tricks.is_reverting()
	if not reverting and _scuff.playing:
		_scuff.stop()
	if state.falling and not _was_falling:
		_play_impact(fall, -3.0)
	elif popped:
		_play_impact(pop, -5.0, _board_pitch)
	elif _was_airborne and state.is_grounded() and not state.falling:
		var force := smoothstep(730.0, 1100.0, -_vertical_speed)
		_play_impact(landing, -4.0 + force * 2.5, (1.0 - force * 0.23) * _board_pitch)
	if reverting and state.spin_settle_elapsed == 0.0:
		_scuff.pitch_scale = lerpf(0.94, 1.06, smoothstep(0.0, SimTolerances.DEFAULT_MAX_SPEED, state.tangent_velocity.length()))
		_scuff.play()
	_vertical_speed = state.velocity.z
	if sim != null:
		_flip_sound(sim.tricks)
	_was_airborne = state.is_airborne() and not state.falling
	_was_falling = state.falling
	if state.falling or state.is_airborne():
		_contact.stop()
		return
	var grinding := state.is_grinding()
	var speed := absf(state.grind_along) if grinding else state.tangent_velocity.length()
	if speed < MOTION_THRESHOLD:
		_contact.stop()
		return
	var amount := clampf(speed / SimTolerances.DEFAULT_MAX_SPEED, 0.0, 1.0)
	var stream := rail if grinding else wheels
	if _contact.stream != stream:
		_contact.stream = stream
	_contact.pitch_scale = lerpf(0.72, 1.47, amount)
	_contact.volume_db = lerpf(-26.0, -9.0 if grinding else -12.0, sqrt(amount))
	if not _contact.playing:
		_contact.play()


func _flip_sound(run: TrickRun) -> void:
	var progress := run.progress if run.active > TrickRun.Kind.OLLIE else 0.0
	if progress < _previous_progress:
		_previous_progress = 0.0
	if _previous_progress < TrickRun.CATCH and progress >= TrickRun.CATCH:
		_shoe.stream = CATCH
		_shoe.volume_db = -7.0
		_shoe.play()
		if OS.has_feature("mobile"):
			Input.vibrate_handheld(22)
	elif _previous_progress < 0.20 and progress >= 0.20:
		_shoe.stream = FLICK
		_shoe.volume_db = -10.0
		_shoe.play()
	_previous_progress = progress


func _play_impact(stream: AudioStream, volume: float, pitch := 1.0) -> void:
	_impact.pitch_scale = pitch
	_impact.stream = stream
	_impact.volume_db = volume
	_impact.play()
