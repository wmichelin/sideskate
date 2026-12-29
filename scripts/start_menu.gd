extends Control
## The portrait and its camera live through the entire wardrobe transition.

const CONTROLS_SCENE := preload("res://scenes/controls_panel.tscn")
@onready var _stage: Control = $Stage
@onready var _center: VBoxContainer = $Stage/Center
@onready var _rider: TitleRider = $Stage/Portrait/Showcase/Rider
@onready var _home: Array[Button] = [%TrainingButton, %DailyButton, %PlayButton, %SkaterButton, %ControlsButton, %BridgeButton]
@onready var _reset: Button = %ResetView

var _audio := AudioControls.new()
var _creator: SkaterCreator
var _picker: ParkPicker
var _daily: DailyHub
var _controls_panel: Control
var _safe := Rect2()
var _contacts := {}
var _origin := Vector2.ZERO
var _dragged := false
var _transition: Tween


func _ready() -> void:
	for button in _home:
		UiChrome.apply_menu_button(button, 32, Vector2(470, 70))
	_style_home()
	add_child(_audio)
	_audio.settings_toggled.connect(func(open: bool):
		_contacts.clear()
		_stage.visible = not open)
	%PlayButton.pressed.connect(_play)
	%DailyButton.pressed.connect(_open_daily)
	%BridgeButton.pressed.connect(_quick_lines)
	%TrainingButton.pressed.connect(GameSession.start_training)
	%ControlsButton.pressed.connect(_open_controls)
	%SkaterButton.pressed.connect(_open_creator)
	UiChrome.apply_menu_button(_reset, 23, Vector2(220, 88))
	_reset.pressed.connect(_reset_view)
	_layout()
	if GameSession.stats.take_launch_prompt():
		_audio.open_stats_offer(_start)
		return
	_start()


func _start() -> void:
	if GameSession.learned_basics():
		%PlayButton.grab_focus()
	else:
		%TrainingButton.grab_focus()
	if GameSession.preview_start:
		GameSession.preview_start = false
		GameSession.play_level.call_deferred(GameSession.TURNTABLE_LEVEL, false)
		return
	if GameSession.daily_return_day >= 0:
		_open_daily()


func _quick_lines() -> void:
	GameSession.quick_line_goal = false
	GameSession.play_level(GameSession.quick_course, false)


func _style_home() -> void:
	_center.add_theme_constant_override("separation", 5)
	for button in _home:
		button.text = button.text.to_upper()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_override("font", preload("res://assets/street/Anton-Regular.ttf"))
		button.add_theme_font_size_override("font_size", 46)
		for state in ["normal", "focus", "hover", "pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			button.add_theme_color_override("font_" + state + "_color", Color("#fff9f6"))
		button.add_theme_color_override("font_color", Color("#fff9f6"))
		button.draw.connect(_underline.bind(button))
		button.focus_entered.connect(button.queue_redraw)
		button.focus_exited.connect(button.queue_redraw)


func _badge(button: Button, offset: float, label: String, color: Color) -> void:
	var width := UiChrome.BOLD.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 30
	var corner := Vector2(offset + 22.0, button.size.y * 0.5 - 19)
	button.draw_colored_polygon(PackedVector2Array([
		corner, corner + Vector2(width, 0), corner + Vector2(width - 8, 38), corner + Vector2(-8, 38)]), color)
	button.draw_string(UiChrome.BOLD, corner + Vector2(0, 27), label, HORIZONTAL_ALIGNMENT_CENTER, width - 8, 22, UiChrome.ink)


func _underline(button: Button) -> void:
	var font_size := button.get_theme_font_size("font_size")
	var w := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if button == %TrainingButton and not GameSession.learned_basics():
		_badge(button, w, "START HERE", UiChrome.accent)
	if button == %BridgeButton:
		_badge(button, w, "1–2P", UiChrome.highlight)
	if button == %DailyButton:
		for i in 3:
			var at := Vector2(w + 32 + 15 * i, button.size.y * 0.5 - 16)
			button.draw_line(at, at + Vector2(-12, 32), [ParkPicker.PINK, UiChrome.highlight, UiChrome.accent][i], 9, true)
	if not button.has_focus() and not button.is_hovered():
		return
	var y := button.size.y - 4
	button.draw_colored_polygon(PackedVector2Array([
		Vector2(-12, y), Vector2(25, y-6), Vector2(w, y-10), Vector2(w+32, y-6),
		Vector2(w+13, y-5), Vector2(w+24, y-2), Vector2(51, y+4), Vector2(-6, y+9),
		Vector2(0, y+4)]), UiChrome.accent)


func _process(_delta: float) -> void:
	if _safe != UiChrome.safe_area(get_viewport()):
		_layout()


func _layout() -> void:
	_safe = UiChrome.safe_area(get_viewport())
	var fit := minf(_safe.size.x / 1280.0, _safe.size.y / 720.0)
	_stage.scale = Vector2.ONE * fit
	_stage.position = _safe.get_center() - _stage.size * fit / 2
	var center := _stage.position + Vector2(936, 0) * fit
	$Backdrop.material.set_shader_parameter("sun_x", center.x / get_viewport_rect().size.x)
	$Stage/TitleArt.queue_redraw()
	if _picker != null:
		_picker.queue_redraw()
	if _daily != null:
		_daily.queue_redraw()
	_contacts.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_contacts.clear()


func _input(event: InputEvent) -> void:
	if _daily != null or _picker != null or _controls_panel != null or _audio.is_open():
		return
	if _creator == null and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion):
		var focus := get_viewport().gui_get_focus_owner()
		if focus == _audio.settings or focus == _audio.mute:
			if event.is_action_pressed("ui_left"):
				_home.front().grab_focus()
				get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("ui_right"):
			_audio.settings.grab_focus()
			get_viewport().set_input_as_handled()
			return
		var step := 0
		if event.is_action_pressed("ui_up") or event.is_action_pressed("move_up"):
			step = -1
		elif event.is_action_pressed("ui_down") or event.is_action_pressed("move_down"):
			step = 1
		if step:
			var index := _home.find(get_viewport().gui_get_focus_owner())
			_home[posmod(index + step, _home.size())].grab_focus()
			get_viewport().set_input_as_handled()
			return
	var handled := false
	if event is InputEventScreenTouch:
		handled = _contact(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		handled = _move(event.index, event.position)
	elif event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseMotion:
			handled = _move(-1, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			handled = _contact(-1, event.position, event.pressed, event.canceled)
		elif event.pressed and _on_rider(event.position) and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_rider.set_zoom(_rider.zoom * (1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12))
			_reset.visible = _creator == null
			handled = true
	if handled:
		get_viewport().set_input_as_handled()


func _on_rider(point: Vector2) -> bool:
	if _audio.visible and _audio.shortcuts.get_global_rect().has_point(point):
		return false
	return Rect2(646, 0, 634, 620).has_point(_stage.get_global_transform().affine_inverse() * point)


func _contact(id: int, point: Vector2, down: bool, canceled: bool) -> bool:
	if down:
		if not _on_rider(point) or _contacts.size() >= 2:
			return false
		_dragged = not _contacts.is_empty()
		_origin = point
		_contacts[id] = point
	elif _contacts.has(id):
		_contacts.erase(id)
		if _creator == null and not canceled and not _dragged and _origin.distance_to(point) < 14 and _on_rider(point):
			_open_creator()
	else:
		return false
	return true


func _move(id: int, point: Vector2) -> bool:
	if not _contacts.has(id):
		return false
	var previous: Vector2 = _contacts[id]
	if _contacts.size() == 2:
		var ids := _contacts.keys()
		var other: Vector2 = _contacts[ids[1] if ids[0] == id else ids[0]]
		_rider.set_zoom(_rider.zoom * maxf(12, point.distance_to(other)) / maxf(12, previous.distance_to(other)))
	elif _dragged or point.distance_to(_origin) >= 14:
		# Include the motion inside the tap threshold when a drag begins.
		if not _dragged:
			previous = _origin
		_dragged = true
		_rider.turn((point.x - previous.x) * 0.45 / _stage.scale.x)
	_contacts[id] = point
	_reset.visible = _creator == null and _dragged
	return true


func _reset_view() -> void:
	_rider.reset_view()
	_reset.hide()
	_home.front().grab_focus()


func _home_visible(enabled: bool) -> void:
	_contacts.clear()
	_audio.visible = enabled
	_center.visible = enabled
	_reset.visible = enabled and (_rider.zoom > 1.0 or _rider._yaw != 0)
	$Stage/Portrait.visible = enabled or _creator != null


func _open_daily() -> void:
	_home_visible(false)
	_daily = DailyHub.new()
	_stage.add_child(_daily)
	_daily.closed.connect(func():
		_daily.hide()
		_daily.queue_free()
		_daily = null
		_home_visible(true)
		%DailyButton.grab_focus())


func _play() -> void:
	_home_visible(false)
	_picker = ParkPicker.new()
	_stage.add_child(_picker)
	_picker.closed.connect(func():
		_picker.hide()
		_picker.queue_free()
		_picker = null
		_home_visible(true)
		%PlayButton.grab_focus())


func _animate(panel: Control) -> void:
	if _transition != null:
		_transition.kill()
	_transition = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_transition.tween_property(panel, "modulate:a", 1.0, 0.30).from(0.0)
	_transition.tween_property(panel, "position:x", panel.position.x, 0.30).from(panel.position.x - 72)


func _open_creator() -> void:
	if _creator != null:
		return
	_creator = SkaterCreator.new()
	_home_visible(false)
	$Stage/TitleArt.editing = true
	_stage.add_child(_creator)
	_creator.closed.connect(_close_creator)
	_creator.open(_rider)
	_animate(_creator)


func _close_creator() -> void:
	_creator.hide()
	_creator.queue_free()
	_creator = null
	$Stage/TitleArt.editing = false
	_rider.edit_look(false)
	_home_visible(true)
	_skater_focus()


func _skater_focus() -> void:
	%SkaterButton.grab_focus()
	_center.position.x = 76
	_animate(_center)


func _open_controls() -> void:
	_home_visible(false)
	_controls_panel = CONTROLS_SCENE.instantiate()
	add_child(_controls_panel)
	_controls_panel.closed.connect(func():
		_controls_panel.hide()
		_controls_panel.queue_free()
		_controls_panel = null
		_home_visible(true)
		%ControlsButton.grab_focus())
