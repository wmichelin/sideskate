extends CanvasLayer
## Displays the completed physics tick. Retry reloads the authored start.

@onready var _level: RampLevel = $"../RampLevel"
@onready var _player: Node = $"../Player"
@onready var _touch: TouchControls = $"../TouchControls"
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _retry: Button = %Retry
var _pad := false
var _restarting := false


func _ready() -> void:
	visible = false
	_retry.pressed.connect(_restart)
	process_physics_priority = 5


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.3):
		_pad = true
	elif event is InputEventKey and event.pressed:
		_pad = false
	if visible and event.is_action_pressed("retry_line"):
		_restart()
		get_viewport().set_input_as_handled()


func _restart() -> void:
	if not _restarting and not get_tree().paused:
		_restarting = true
		GameSession.play_level(_level.level_path)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = _player.get_sim()
	if sim == null:
		return
	var practice := sim.rail_line != null
	visible = practice or _level.level_path == "res://levels/offset_demo.ssk"
	if not visible:
		return
	var touch := _touch.is_overlay_active()
	var pop := "Ollie" if touch else ("Cross" if _pad else "Space")
	var grind := "Grind" if touch else ("Triangle" if _pad else "R")
	var transfer := "Transfer" if touch else ("R2" if _pad else "T")
	_retry.text = "Retry" if touch else ("Retry · Select" if _pad else "Retry · Backspace")
	if not practice:
		_title.text = "Offset Demo"
		if sim.state.position.x > sim.model.spawn_x + 18.0 * sim.model.cell_w:
			visible = false
			return
		_hint.text = "Coast up the gold lip. Press %s on descent to cross to green." % transfer
		return
	_title.text = "First Line"
	match sim.rail_line.phase:
		RailLine.Phase.APPROACH:
			if absf(sim.state.tangent_velocity.x) < 80.0 and sim.ollie_charge == 0.0:
				_hint.text = "Roll right. Steer left to brake. Hold %s to charge." % pop
			else:
				_hint.text = "Hold %s to charge. Release at the gold stripe." % pop
		RailLine.Phase.POPPED:
			_hint.text = "Hold %s near the rail." % grind
		RailLine.Phase.GRIND:
			_hint.text = "Let go of steering. Coast off the end."
		RailLine.Phase.RUNOUT:
			_hint.text = "Land on the green arrows and roll away."
		RailLine.Phase.MISSED:
			_hint.text = "Line missed. Retry for another run."
		RailLine.Phase.COMPLETE:
			_title.text = "Clean line"
			_hint.text = "Rail to roll-away. Free skate or retry."
