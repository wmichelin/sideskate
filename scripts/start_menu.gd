extends Control
## Start menu: splash title + buttons for .ssk in res://levels/.
## In debug mode, also lists res://debug_levels/ after the playable set.
## Files whose names start with `_` (e.g. `_template.ssk`) are skipped.
## Arrow / WASD moves focus; Enter selects; list scrolls with focus.

const LEVELS_DIR := "res://levels"
const DEBUG_LEVELS_DIR := "res://debug_levels"
const CONTROLS_SCENE := preload("res://scenes/controls_panel.tscn")

@onready var _list: VBoxContainer = %LevelList
@onready var _scroll: ScrollContainer = %LevelScroll
@onready var _status: Label = %StatusLabel
@onready var _center: VBoxContainer = $Center
@onready var _controls_btn: Button = %ControlsButton

var _buttons: Array[Button] = []
var _controls_panel: Control = null


func _ready() -> void:
	UiChrome.apply_menu_button(_controls_btn, 16, Vector2(180, 36))
	_controls_btn.pressed.connect(_open_controls)
	_populate_levels()


func _input(event: InputEvent) -> void:
	if _controls_panel != null and is_instance_valid(_controls_panel) and _controls_panel.visible:
		return
	if _buttons.is_empty():
		return
	if event.is_action_pressed("ui_up") or _is_key(event, KEY_W):
		_move_focus(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down") or _is_key(event, KEY_S):
		_move_focus(1)
		get_viewport().set_input_as_handled()


func _is_key(event: InputEvent, keycode: Key) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	var k := event as InputEventKey
	return k.keycode == keycode or k.physical_keycode == keycode


func _move_focus(delta: int) -> void:
	if _buttons.is_empty():
		return
	var focused := get_viewport().gui_get_focus_owner()
	var idx := 0
	if focused is Button:
		var found := _buttons.find(focused as Button)
		if found >= 0:
			idx = found
	var next := (idx + delta) % _buttons.size()
	if next < 0:
		next += _buttons.size()
	_buttons[next].grab_focus()


func _debug_levels_enabled() -> bool:
	return DebugTools != null and DebugTools.available


func _populate_levels() -> void:
	for child in _list.get_children():
		child.free()
	_buttons.clear()

	var paths := _scan_level_paths(LEVELS_DIR)
	if paths.has(GameSession.TUTORIAL_LEVEL):
		paths.erase(GameSession.TUTORIAL_LEVEL)
		paths.insert(0, GameSession.TUTORIAL_LEVEL)
	if _debug_levels_enabled():
		paths.append_array(_scan_level_paths(DEBUG_LEVELS_DIR))
	if paths.is_empty():
		_status.text = "No levels found in res://levels/"
		return

	_status.text = "Tap a park to skate" if PlatformCaps.should_show_touch_controls() else "↑ ↓   Choose a park        Enter / Cross   Skate"
	for path in paths:
		var label := "Tutorial" if path == GameSession.TUTORIAL_LEVEL else _display_name_for(path)
		_add_level_button(path, label)

	if not _buttons.is_empty():
		_buttons[0].grab_focus()
		if not _scroll.follow_focus:
			_scroll.follow_focus = true


func _add_level_button(path: String, display: String) -> void:
	var btn := Button.new()
	btn.text = display.capitalize() if path.get_base_dir() == LEVELS_DIR else display
	UiChrome.apply_menu_button(btn, 23, Vector2(420, 64))
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var arrow := Label.new()
	arrow.text = "›"
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	arrow.offset_left = -44
	arrow.offset_top = -24
	arrow.add_theme_font_override("font", UiChrome.BOLD)
	arrow.add_theme_font_size_override("font_size", 32)
	arrow.add_theme_color_override("font_color", UiChrome.INK)
	arrow.visible = false
	btn.add_child(arrow)
	btn.focus_entered.connect(arrow.show)
	btn.focus_exited.connect(arrow.hide)
	btn.pressed.connect(_on_level_pressed.bind(path))
	_list.add_child(btn)
	_buttons.append(btn)


func _scan_level_paths(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if (
			not dir.current_is_dir()
			and file_name.ends_with(".ssk")
			and not file_name.begins_with("_")
		):
			out.append("%s/%s" % [dir_path, file_name])
		file_name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out


func _display_name_for(path: String) -> String:
	if not FileAccess.file_exists(path):
		return path.get_file().get_basename()
	var text := FileAccess.get_file_as_bytes(path).get_string_from_utf8()
	if text.is_empty():
		return path.get_file().get_basename()
	var spec: LevelSpec = LevelLoader.parse_text(text, path.get_file().get_basename(), path)
	if spec != null and spec.name != "":
		return spec.name
	return path.get_file().get_basename()


func _on_level_pressed(path: String) -> void:
	_status.text = "Loading…"
	GameSession.play_level(path)


func _open_controls() -> void:
	_center.visible = false
	_controls_btn.visible = false
	if _controls_panel == null or not is_instance_valid(_controls_panel):
		_controls_panel = CONTROLS_SCENE.instantiate() as Control
		add_child(_controls_panel)
		_controls_panel.closed.connect(_on_controls_closed)
	_controls_panel.visible = true


func _on_controls_closed() -> void:
	if _controls_panel != null and is_instance_valid(_controls_panel):
		_controls_panel.visible = false
	_center.visible = true
	_controls_btn.visible = true
	_controls_btn.grab_focus()
