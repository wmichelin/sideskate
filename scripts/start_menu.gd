extends Control
## The portrait and its camera live through the entire wardrobe transition.

const CONTROLS_SCENE := preload("res://scenes/controls_panel.tscn")
@onready var _stage: Control = $Stage
@onready var _center: VBoxContainer = $Stage/Center
@onready var _rider: TitleRider = $Stage/Portrait/Showcase/Rider
@onready var _home: Array[Button] = [%PlayButton, %SkaterButton, %ControlsButton]
@onready var _reset: Button = %ResetView

var _creator: SkaterCreator
var _picker: ParkPicker
var _controls_panel: Control
var _safe := Rect2()
var _contacts := {}
var _origin := Vector2.ZERO
var _dragged := false
var _transition: Tween


func _ready() -> void:
	for button in _home:
		UiChrome.apply_menu_button(button, 32, Vector2(470, 96))
	%PlayButton.pressed.connect(_play)
	%ControlsButton.pressed.connect(_open_controls)
	%SkaterButton.pressed.connect(_open_creator)
	UiChrome.apply_menu_button(_reset, 23, Vector2(220, 88))
	_reset.pressed.connect(_reset_view)
	_home.front().grab_focus()
	_layout()


func _process(_delta: float) -> void:
	if _safe != UiChrome.safe_area(get_viewport()):
		_layout()


func _layout() -> void:
	_safe = UiChrome.safe_area(get_viewport())
	var fit := minf(_safe.size.x / 1280.0, _safe.size.y / 720.0)
	_stage.scale = Vector2.ONE * fit
	_stage.position = _safe.get_center() - _stage.size * fit / 2
	$Stage/TitleArt.queue_redraw()
	if _picker != null:
		_picker.queue_redraw()
	_contacts.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_contacts.clear()


func _input(event: InputEvent) -> void:
	if _picker != null or _controls_panel != null:
		return
	if _creator == null:
		var step := 0
		if event.is_action_pressed("ui_up") or event.is_action_pressed("move_up"):
			step = -1
		elif event.is_action_pressed("ui_down") or event.is_action_pressed("move_down"):
			step = 1
		if step:
			var index := _home.find(get_viewport().gui_get_focus_owner())
			_home[posmod(index + step, 3)].grab_focus()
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
	_center.visible = enabled
	_reset.visible = enabled and (_rider.zoom > 1.0 or _rider._yaw != 0)
	$Stage/Portrait.visible = enabled or _creator != null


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
