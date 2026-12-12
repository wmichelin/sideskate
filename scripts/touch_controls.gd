class_name TouchControls
extends CanvasLayer
## Left thumb steers, right thumb performs tricks. Only InputMap feeds the player.

const _PlatformCaps := preload("res://scripts/platform_caps.gd")
const Pad := preload("res://scripts/touch_pad.gd")
const JOYPAD_MOTION_DEADZONE := 0.25
const GAMEPLAY_ACTIONS := [&"move_left", &"move_right", &"move_up", &"move_down",
		&"ollie", &"flip", &"grind", &"transfer", &"rotate_left", &"rotate_right"]
const FLIP_SWIPE := 40.0
const NO_FINGER := -1
const MOUSE := -2
## InputEventAction tracks this source separately from keyboard/gamepad events.
## Input.action_release would clear every device's state for the action.
const TOUCH_INPUT_DEVICE := -100

@export var pause_menu_path: NodePath = NodePath("../PauseMenu")

@onready var _root: Pad = %Root
@onready var _player := get_node_or_null("../Player")

var _pause_menu: Node = null
var _joypad_hidden: bool = false
var _window_focused: bool = true
## Ignore phantom gamepad noise briefly after the overlay appears (common on mobile Web).
var _joypad_hide_armed_msec: int = 0
var _steering_finger := NO_FINGER
var _steering_start_y := 0.0
var _trick_finger := NO_FINGER
var _trick_start := Vector2.ZERO
var _catch_finger := NO_FINGER
## Only actions currently held by this overlay.
var _held_actions: Dictionary[StringName, bool] = {}
enum Lesson { NONE, WARM_UP, RAIL, AIR_OUT }
var _lesson := Lesson.NONE


## Horizontal presses steer immediately. Depth is relative to the initial
## contact so a low or high press still starts on a straight line.
static func steering_input(x_from_center: float, drag_y: float) -> Vector2:
	var x := signf(x_from_center) * clampf((absf(x_from_center) - 36.0) / 42.0, 0.0, 1.0)
	var y := signf(drag_y) * clampf((absf(drag_y) - 24.0) / 64.0, 0.0, 1.0)
	return Vector2(x, y)


func _ready() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 10 # Observe the player and tutorial after their ticks.
	_pause_menu = get_node_or_null(pause_menu_path)
	_root.pause.pressed.connect(_on_pause_pressed)
	visibility_changed.connect(_cancel_when_inactive)
	_root.visibility_changed.connect(_cancel_when_inactive)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	_refresh_visibility()


func _exit_tree() -> void:
	_clear_all_actions()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_window_focused = false
		_clear_all_actions()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_window_focused = true


func _process(_delta: float) -> void:
	# Re-evaluate every tick: web probes / touchscreen can become true after load,
	# and CanvasLayer.visible must flip (not only Root).
	if _joypad_hidden:
		return
	_refresh_visibility()


func _physics_process(_delta: float) -> void:
	if _player == null or not is_overlay_active():
		return
	var sim: PlayerSim = _player.get_sim()
	if sim == null:
		return
	var airborne := sim.state.is_airborne()
	_root.set_airborne(airborne)
	# A held Flip becomes Ollie when the window closes. Keep an existing
	# Ollie hold intact through a pipe launch or after a swipe.
	var held := _trick_finger != NO_FINGER
	var can_flip := _lesson in [Lesson.NONE, Lesson.WARM_UP] and airborne and sim.tricks.can_flip(sim.state.velocity.z)
	var flip := can_flip and (not held or _root.primary == &"flip")
	_root.set_primary(&"flip" if flip else &"ollie", held, sim.ollie_charge if held else 0.0)
	if _catch_finger == NO_FINGER and _lesson == Lesson.NONE:
		var action := _catch_action(sim)
		_root.catch_button.visible = action != &""
		_root.set_secondary(action, false)


static func _catch_action(sim: PlayerSim) -> StringName:
	var park := sim.model
	var state := sim.state
	if not park.pipes.is_empty():
		var source := state.air_launch_surface_id if state.is_airborne() else state.surface_id
		if park.rails.is_empty() or state.is_hanging() or park.pipes.has(source) or park.walls.has(source) \
				or not sim.query.transfer_candidates(state, sim.max_speed).is_empty():
			return &"transfer"
	return &"grind" if not park.rails.is_empty() else &""


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_PlatformCaps.note_screen_touch()
		_joypad_hidden = false
		_refresh_visibility()
	if event is InputEventKey and event.pressed and not event.echo and _is_gameplay_key(event):
		_PlatformCaps.note_keyboard_gameplay()
		_clear_all_actions()
		_refresh_visibility()
	if not is_overlay_active():
		return
	var handled := false
	if event is InputEventScreenTouch:
		handled = _pointer(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		handled = _drag(event.index, event.position)
	elif event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			handled = _pointer(MOUSE, event.position, event.pressed, event.canceled)
		elif event is InputEventMouseMotion:
			handled = _drag(MOUSE, event.position)
	if handled:
		get_viewport().set_input_as_handled()
		return
	if Time.get_ticks_msec() < _joypad_hide_armed_msec:
		return
	if event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			_hide_for_joypad()
			return
	# Motion-only hide is desktop/pad; mobile Web often emits noisy axes.
	if event is InputEventJoypadMotion and not OS.has_feature("web"):
		var jm := event as InputEventJoypadMotion
		if absf(jm.axis_value) >= JOYPAD_MOTION_DEADZONE:
			_hide_for_joypad()


func _pointer(index: int, pos: Vector2, down: bool, canceled: bool) -> bool:
	if canceled or not down:
		if index == _steering_finger:
			_steering_finger = NO_FINGER
			_steer(Vector2.ZERO)
		elif index == _trick_finger:
			if _root.primary == &"flip" and not canceled:
				_flip(&"flip_right")
			_release_trick()
		elif index == _catch_finger:
			_release_catch()
		else:
			return false
		return true
	if _steering_finger == NO_FINGER and _root.steering.get_global_rect().has_point(pos):
		_steering_finger = index
		_steering_start_y = pos.y
		return _drag(index, pos)
	if _catch_finger == NO_FINGER and _root.catch_button.visible and _root.catch_button.get_global_rect().has_point(pos):
		_press_catch(index)
		return true
	if _trick_finger == NO_FINGER and _root.trick.visible and _root.trick.get_global_rect().has_point(pos):
		_trick_finger = index
		_trick_start = pos
		_root.set_primary(_root.primary, true, 0.0)
		# The sim only charges on support. A tap can still flip in the air.
		_set_action(&"ollie", true)
		return true
	return false


func _drag(index: int, pos: Vector2) -> bool:
	if index == _steering_finger:
		var center := _root.steering.get_global_rect().get_center()
		_steer(steering_input(pos.x - center.x, pos.y - _steering_start_y))
		return true
	if index != _trick_finger:
		return index == _catch_finger
	var delta := pos - _trick_start
	if _root.primary == &"ollie" and not _root.airborne \
			and _catch_finger == NO_FINGER and _root.catch_button.visible \
			and _root.catch_button.get_global_rect().grow(-12).has_point(pos):
		_release_trick()
		_press_catch(index)
	elif _root.primary == &"flip" and delta.length() >= FLIP_SWIPE:
		if absf(delta.y) > absf(delta.x):
			_flip(&"flip_up" if delta.y < 0 else &"flip_down")
		else:
			_flip(&"flip_left" if delta.x < 0 else &"flip_right")
		_root.set_primary(&"ollie", true, 0.0)
	return true


func _flip(action: StringName) -> void:
	_set_action(action, true)
	_set_action(action, false)


func _release_trick() -> void:
	_trick_finger = NO_FINGER
	_set_action(&"ollie", false)
	_root.set_primary(_root.primary, false, 0.0)


func _press_catch(index: int) -> void:
	_catch_finger = index
	_root.set_secondary(_root.secondary, true)
	_set_action(_root.secondary, true)


func _release_catch() -> void:
	_catch_finger = NO_FINGER
	_set_action(_root.secondary, false)
	_root.set_secondary(_root.secondary, false)


func show_lesson(lesson: Lesson) -> void:
	if _lesson == lesson:
		return
	_lesson = lesson
	_release_trick()
	_release_catch()
	_root.trick.visible = lesson != Lesson.AIR_OUT
	_root.catch_button.visible = lesson != Lesson.WARM_UP
	_root.set_secondary(&"transfer" if lesson == Lesson.AIR_OUT else &"grind", false)


func is_overlay_active() -> bool:
	return visible and _root != null and _root.visible and not _joypad_hidden \
		and _window_focused and not _is_pause_open()


func _refresh_visibility() -> void:
	var show_overlay: bool = _PlatformCaps.should_show_touch_controls() and not _joypad_hidden
	if show_overlay and not visible:
		_joypad_hide_armed_msec = Time.get_ticks_msec() + 1500
	visible = show_overlay
	_root.visible = show_overlay and not _is_pause_open()
	_cancel_when_inactive()


func _cancel_when_inactive() -> void:
	if not is_overlay_active():
		_clear_all_actions()


func _hide_for_joypad() -> void:
	_joypad_hidden = true
	_clear_all_actions()
	_root.visible = false
	visible = false


func _is_pause_open() -> bool:
	if _pause_menu == null:
		return false
	if _pause_menu.has_method("is_open"):
		return bool(_pause_menu.call("is_open"))
	return false


func _on_pause_pressed() -> void:
	if _pause_menu != null and _pause_menu.has_method("open_pause"):
		_pause_menu.call("open_pause")
		_refresh_visibility()


func _apply_safe_area() -> void:
	# Web/itch: DisplayServer safe-area often uses a different coordinate space than
	# the game canvas, which can collapse this Control to zero size (invisible HUD).
	if OS.has_feature("web"):
		_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_root.offset_left = 16.0
		_root.offset_top = 16.0
		_root.offset_right = -16.0
		_root.offset_bottom = -16.0
		return
	if not OS.has_feature("mobile"):
		return
	var viewport := get_viewport()
	var bounds := viewport.get_visible_rect()
	var safe := _safe_rect(bounds, viewport.get_screen_transform(), DisplayServer.get_display_safe_area())
	_root.offset_left = safe.position.x - bounds.position.x
	_root.offset_top = safe.position.y - bounds.position.y
	_root.offset_right = safe.end.x - bounds.end.x
	_root.offset_bottom = safe.end.y - bounds.end.y


static func _safe_rect(bounds: Rect2, to_screen: Transform2D, safe_pixels: Rect2) -> Rect2:
	# Insets are physical pixels. Letterboxing may already protect the entire
	# playfield, so intersect in canvas coordinates before moving the buttons.
	if is_zero_approx(to_screen.determinant()):
		return bounds
	var safe := bounds.intersection(to_screen.affine_inverse() * safe_pixels)
	if safe.size.x < bounds.size.x * 0.5 or safe.size.y < bounds.size.y * 0.5:
		return bounds
	return safe


func _steer(value: Vector2) -> void:
	_root.steer(value)
	_set_move_axis(&"stick_left", -value.x)
	_set_move_axis(&"stick_right", value.x)
	_set_move_axis(&"move_up", -value.y)
	_set_move_axis(&"move_down", value.y)


func _set_move_axis(action: StringName, strength: float) -> void:
	if strength > 0.001:
		_send_action(action, true, strength)
		_held_actions[action] = true
	else:
		_set_action(action, false)


func _set_action(action: StringName, down: bool) -> void:
	if down == _held_actions.has(action) or (down and not is_overlay_active()):
		return
	if down:
		_held_actions[action] = true
	else:
		_held_actions.erase(action)
	_send_action(action, down, 1.0 if down else 0.0)


func _send_action(action: StringName, down: bool, strength: float = 0.0) -> void:
	var event := InputEventAction.new()
	event.device = TOUCH_INPUT_DEVICE
	event.action = action
	event.pressed = down
	event.strength = strength
	Input.parse_input_event(event)


func _clear_all_actions() -> void:
	if _steering_finger != NO_FINGER:
		_steering_finger = NO_FINGER
		_steer(Vector2.ZERO)
	if _trick_finger != NO_FINGER:
		_release_trick()
	if _catch_finger != NO_FINGER:
		_release_catch()


func _is_gameplay_key(event: InputEventKey) -> bool:
	for action: StringName in GAMEPLAY_ACTIONS:
		if event.is_action(action):
			return true
	return false
