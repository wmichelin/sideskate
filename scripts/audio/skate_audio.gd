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
var _last_state: SimState
var _was_airborne := false
var _was_falling := false


func _ready() -> void:
	get_node("../Player").completed_tick.connect(observe_tick)


func observe_tick(state: SimState, popped: bool) -> void:
	# Reload and respawn are not landings. A new sim owns its own contact history.
	if state != _last_state or not state.alive:
		_was_airborne = false
		_was_falling = false
		_last_state = state
	if not state.alive:
		_contact.stop()
		_impact.stop()
		return
	if state.falling and not _was_falling:
		_play_impact(fall, -3.0)
	elif popped:
		_play_impact(pop, -5.0)
	elif _was_airborne and state.is_grounded() and not state.falling:
		_play_impact(landing, -4.0)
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
	var amount := clampf(speed / 880.0, 0.0, 1.0)
	var stream := rail if grinding else wheels
	if _contact.stream != stream:
		_contact.stream = stream
	_contact.pitch_scale = lerpf(0.72, 1.47, amount)
	_contact.volume_db = lerpf(-26.0, -9.0 if grinding else -12.0, sqrt(amount))
	if not _contact.playing:
		_contact.play()


func _play_impact(stream: AudioStream, volume: float) -> void:
	_impact.stream = stream
	_impact.volume_db = volume
	_impact.play()
