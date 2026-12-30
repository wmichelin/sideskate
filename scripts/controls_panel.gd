extends Control
## Direct topic buttons and a single Next action for quick controller browsing.

signal closed

@onready var _back: Button = %BackButton
@onready var _next: Button = %NextButton
@onready var _rows: VBoxContainer = %Rows

var _page := ControlsCatalog.Topic.PARKS
var _tabs: Array[Button] = []
var _last_safe := Rect2()
var _touch := false
var _trackpad := false


func _ready() -> void:
	var group := ButtonGroup.new()
	for i in ControlsCatalog.PAGES.size():
		var button := Button.new()
		button.text = ControlsCatalog.PAGES[i]
		UiChrome.apply_menu_button(button, 22, Vector2(172, 88))
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.add_theme_stylebox_override("pressed", UiChrome.button_style(UiChrome.accent, UiChrome.accent))
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_open_page.bind(i))
		$Center/Pages.add_child(button)
		_tabs.append(button)
	_next.pressed.connect(func(): _open_page((_page + 1) % _tabs.size()))
	_back.pressed.connect(_on_back)
	visibility_changed.connect(_open_guide)
	_open_guide()


func _player() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("Player") if scene else null


func _open_guide() -> void:
	if not is_visible_in_tree():
		return
	if _player() != null and (GameSession.daily_day >= 0 or GameSession.timed_run):
		_open_page(ControlsCatalog.Topic.TIMED)
	else:
		_open_page(ControlsCatalog.Topic.PARKS)
	_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		_on_back()
		get_viewport().set_input_as_handled()


func _on_back() -> void:
	closed.emit()


func _open_page(index: ControlsCatalog.Topic) -> void:
	_page = index
	_tabs[index].button_pressed = true
	_next.text = "Next   ›   " + ControlsCatalog.PAGES[(index + 1) % _tabs.size()]
	_refresh_controls()


func _show_touch() -> bool:
	return PlatformCaps.should_show_touch_controls() and not GameSession.using_gamepad


func _show_trackpad() -> bool:
	return (GameSession.using_trackpad or PlatformCaps.has_trackpad_input()) and not GameSession.using_gamepad


func _process(_delta: float) -> void:
	if is_visible_in_tree() and (UiChrome.safe_area(get_viewport()) != _last_safe or _touch != _show_touch()
			or _trackpad != _show_trackpad()):
		_refresh_controls()


func _refresh_controls() -> void:
	_touch = _show_touch()
	_trackpad = _show_trackpad()
	var font_size := 24
	var player := _player()
	var mirrored: bool = player.mirrored_tricks() if player else GameSession.skater_look.goofy
	var rolling_left: bool = player != null and player.tricks_left()
	var rear := GameSession.rear_view
	var entries := ControlsCatalog.page(_page, _touch, mirrored, rolling_left, rear, _trackpad)
	$Center/Title.text = "CONTROLS"
	if rear and _page in [ControlsCatalog.Topic.PARKS, ControlsCatalog.Topic.FLIPS,
			ControlsCatalog.Topic.RAILS, ControlsCatalog.Topic.MANUALS]:
		$Center/Title.text += "    /    REAR VIEW"
	elif _page in [ControlsCatalog.Topic.FLIPS, ControlsCatalog.Topic.RAILS]:
		$Center/Title.text += "    /    RIDING LEFT" if rolling_left else "    /    RIDING RIGHT"
	for button in [_back, _next]:
		UiChrome.apply_menu_button(button, 25, Vector2(360, UiChrome.touch_size(get_viewport(), 48)))
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	for entry in entries:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		var left := Label.new()
		left.text = entry[0]
		left.custom_minimum_size = Vector2(410, 0)
		left.add_theme_color_override("font_color", UiChrome.accent)
		left.add_theme_font_size_override("font_size", font_size)
		var right := Label.new()
		right.text = entry[1]
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92, 1))
		right.add_theme_font_size_override("font_size", font_size)
		row.add_child(left)
		row.add_child(right)
		_rows.add_child(row)
	_last_safe = UiChrome.safe_area(get_viewport())
	$Center.size = Vector2(1100, 0)
	var fit := minf(1.0, minf(_last_safe.size.x / $Center.size.x, _last_safe.size.y / $Center.size.y))
	$Center.scale = Vector2.ONE * fit
	$Center.position = _last_safe.get_center() - $Center.size * fit / 2
