extends Control
## Full-screen Controls view. Emits `closed` when Back / Esc is used.

signal closed

@onready var _back: Button = %BackButton
@onready var _rows: VBoxContainer = %Rows


var _page := 0
var _nav := HBoxContainer.new()
var _next := Button.new()
var _last_safe := Rect2()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	$Center.set_anchors_preset(PRESET_TOP_LEFT)
	$Center/Spacer.hide()
	$Center.add_child(_nav)
	_back.reparent(_nav)
	_nav.add_theme_constant_override("separation", 20)
	_nav.alignment = BoxContainer.ALIGNMENT_CENTER
	_nav.add_child(_next)
	_next.pressed.connect(_turn.bind(1))
	_refresh_controls()
	_back.grab_focus()
	_back.pressed.connect(_on_back)
	visibility_changed.connect(_on_visibility_changed)


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_page = 0
		_refresh_controls()
		_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		_on_back()
		get_viewport().set_input_as_handled()


func _on_back() -> void:
	closed.emit()


func _turn(direction: int) -> void:
	_page += direction
	_refresh_controls()


func _process(_delta: float) -> void:
	if visible and UiChrome.safe_area(get_viewport()) != _last_safe:
		_refresh_controls()


func _refresh_controls() -> void:
	var touch := PlatformCaps.should_show_touch_controls() and not GameSession.using_gamepad
	var font_size := 24
	_rows.add_theme_constant_override("separation", 8)
	var player := get_tree().current_scene.get_node_or_null("Player")
	var mirrored: bool = player.mirrored_tricks() if player else GameSession.skater_look.goofy
	var rolling_left: bool = player != null and player.tricks_left()
	var entries := ControlsCatalog.touch_rows(mirrored, rolling_left) if touch else ControlsCatalog.rows(mirrored, rolling_left)
	var pages := ceili(entries.size() / 8.0)
	_page = posmod(_page, pages)
	$Center/Title.text = "Controls    %d / %d" % [_page + 1, pages]
	_next.text = "Next page" if _page + 1 < pages else "First page"
	for button in [_back, _next]:
		UiChrome.apply_menu_button(button, 25, Vector2(360, UiChrome.touch_size(get_viewport(), 48)))
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	for entry in entries.slice(_page * 8, (_page + 1) * 8):
		var input_label := str(entry[0])
		var action_label := str(entry[1])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		var left := Label.new()
		left.text = input_label
		left.custom_minimum_size = Vector2(410, 0)
		left.add_theme_color_override("font_color", UiChrome.accent)
		left.add_theme_font_size_override("font_size", font_size)
		var right := Label.new()
		right.text = action_label
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92, 1))
		right.add_theme_font_size_override("font_size", font_size)
		row.add_child(left)
		row.add_child(right)
		_rows.add_child(row)
	_last_safe = UiChrome.safe_area(get_viewport())
	$Center.size = Vector2(1040, 0)
	$Center.position = _last_safe.get_center() - $Center.size / 2
