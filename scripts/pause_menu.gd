extends CanvasLayer
## In-level pause overlay. Stops the scene tree; Escape toggles / backs out of Controls.

signal resumed
signal quit_to_menu

const CONTROLS_SCENE := preload("res://scenes/controls_panel.tscn")

@onready var _root: Control = %Root
@onready var _pause_box: VBoxContainer = %PauseBox
@onready var _resume: Button = %ResumeButton
@onready var _controls: Button = %ControlsButton
@onready var _quit: Button = %QuitButton

var _controls_panel: Control = null
var _goals := Label.new()
var _open: bool = false
var _was_paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.visible = false
	_goals.add_theme_font_override("font", UiChrome.BOLD)
	_goals.add_theme_font_size_override("font_size", 20)
	_goals.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goals.modulate = UiChrome.GOLD
	_root.add_child(_goals)
	_goals.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_goals.offset_top = 520
	_goals.grow_horizontal = Control.GROW_DIRECTION_BOTH
	UiChrome.apply_menu_button(_resume)
	UiChrome.apply_menu_button(_controls)
	UiChrome.apply_menu_button(_quit)
	_resume.pressed.connect(close_pause)
	_controls.pressed.connect(_open_controls)
	_quit.pressed.connect(_on_quit)
	hide()


func is_open() -> bool:
	return _open


func open_pause() -> void:
	if _open:
		return
	_open = true
	_goals.text = ""
	var player := get_node_or_null("../Player")
	var sim: PlayerSim = player.get_sim() if player != null else null
	if sim != null and sim.goals != null:
		var name_key := sim.model.name
		var flags: int = GameSession.progress.record(name_key).medals
		var lines := PackedStringArray()
		for i in 3:
			var prefix: String = "✓ " if flags & (1 << i) else ""
			lines.append(prefix + ParkGoals.MEDALS[i] + "   ·   " + ParkGoals.TASKS[name_key][i])
		_goals.text = "\n".join(lines)
	_show_pause_root()
	show()
	_root.visible = true
	var tree := get_tree()
	if tree != null:
		_was_paused = tree.paused
		tree.paused = true
	_resume.grab_focus()


func close_pause() -> void:
	if not _open:
		return
	_close_controls_panel()
	_open = false
	_root.visible = false
	hide()
	var tree := get_tree()
	if tree != null:
		tree.paused = _was_paused
	resumed.emit()


func toggle_pause() -> void:
	if _controls_panel != null and is_instance_valid(_controls_panel) and _controls_panel.visible:
		_close_controls_panel()
		_show_pause_root()
		_resume.grab_focus()
		return
	if _open:
		close_pause()
	else:
		open_pause()


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	# Controls panel owns Esc while visible (Back).
	if _controls_panel != null and is_instance_valid(_controls_panel) and _controls_panel.visible:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		close_pause()
		get_viewport().set_input_as_handled()


func _show_pause_root() -> void:
	_goals.visible = not _goals.text.is_empty()
	_pause_box.visible = true


func _open_controls() -> void:
	_goals.hide()
	_pause_box.visible = false
	if _controls_panel == null or not is_instance_valid(_controls_panel):
		_controls_panel = CONTROLS_SCENE.instantiate() as Control
		_root.add_child(_controls_panel)
		_controls_panel.closed.connect(_on_controls_closed)
	_controls_panel.visible = true


func _on_controls_closed() -> void:
	_close_controls_panel()
	_show_pause_root()
	_controls.grab_focus()


func _close_controls_panel() -> void:
	if _controls_panel != null and is_instance_valid(_controls_panel):
		_controls_panel.visible = false


func _on_quit() -> void:
	_close_controls_panel()
	_open = false
	_root.visible = false
	hide()
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	quit_to_menu.emit()
