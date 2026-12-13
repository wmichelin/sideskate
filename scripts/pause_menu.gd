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
var _missions := Button.new()
var _sheet := VBoxContainer.new()
var _safe := Rect2()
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
	_pause_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_missions.text = "Missions"
	_pause_box.add_child(_missions)
	_pause_box.move_child(_missions, 2)
	_missions.pressed.connect(_open_sheet)
	_root.add_child(_sheet)
	_sheet.add_theme_constant_override("separation", 16)
	_sheet.hide()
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
	_missions.visible = GameSession.pending_level_path == GameSession.RAIL_LEVEL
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
	_layout()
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
	_sheet.hide()
	_open = false
	_root.visible = false
	hide()
	var tree := get_tree()
	if tree != null:
		tree.paused = _was_paused
	resumed.emit()


func toggle_pause() -> void:
	if _sheet.visible:
		_close_sheet()
		return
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
		toggle_pause()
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
	_sheet.hide()
	_open = false
	_root.visible = false
	hide()
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	quit_to_menu.emit()


func _process(_delta: float) -> void:
	if _open and _safe != UiChrome.safe_area(get_viewport()):
		_layout()


func _layout() -> void:
	_safe = UiChrome.safe_area(get_viewport())
	var height := UiChrome.touch_size(get_viewport(), 48)
	for button in [_resume, _controls, _missions, _quit]:
		UiChrome.apply_menu_button(button, 26, Vector2(500, height))
	_goals.reset_size()
	_pause_box.reset_size()
	var extra := _goals.size.y + 26.0 if _goals.visible else 0.0
	_pause_box.position = _safe.get_center() - (_pause_box.size + Vector2(0, extra)) * 0.5
	_goals.position = Vector2(_safe.get_center().x - _goals.size.x / 2, _pause_box.get_rect().end.y + 26)
	_sheet.reset_size()
	_sheet.position = _safe.get_center() - _sheet.size / 2


func _open_sheet() -> void:
	_pause_box.hide()
	for child in _sheet.get_children():
		child.free()
	var progress := GameSession.progress
	var title := Label.new()
	title.text = "RAIL SCHOOL    /    Choose a mission to pin"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", UiChrome.BOLD)
	title.add_theme_font_size_override("font_size", 28)
	_sheet.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	_sheet.add_child(grid)
	var opened := SchoolMissions.available(progress.completed)
	var height := UiChrome.touch_size(get_viewport())
	for id in SchoolMissions.NAMES:
		var button := Button.new()
		button.text = SchoolMissions.NAMES[id]
		var status := "Basic" if id & SchoolMissions.BASICS else "Extra"
		if id & progress.completed:
			status = "✓ Done"
		elif not id & opened:
			status = "Locked"
		elif id == progress.pinned:
			status = "Pinned"
		button.text += "    ·    " + status
		button.disabled = not (id & opened)
		UiChrome.apply_menu_button(button, 24, Vector2(480, height))
		button.add_theme_color_override("font_disabled_color", UiChrome.MINT if id & progress.completed else Color("#abbaD5"))
		button.pressed.connect(_pin.bind(id))
		grid.add_child(button)
	var back := Button.new()
	back.text = "Back"
	UiChrome.apply_menu_button(back, 24, Vector2(480, height))
	back.pressed.connect(_close_sheet)
	_sheet.add_child(back)
	_sheet.show()
	_layout()
	back.grab_focus()


func _pin(id: int) -> void:
	GameSession.progress.pinned = 0 if GameSession.progress.pinned == id else id
	close_pause()


func _close_sheet() -> void:
	_sheet.hide()
	_show_pause_root()
	_missions.grab_focus()
