class_name TouchControls
extends CanvasLayer
## In-level virtual stick + action buttons. Feeds InputMap; PlayerSim unchanged.

const _PlatformCaps := preload("res://scripts/platform_caps.gd")

const STICK_DEADZONE := 0.15
## A small vertical wobble while rolling straight should not steer off a rail.
const STRAIGHT_TOLERANCE := 0.15
const JOYPAD_MOTION_DEADZONE := 0.25
const MOVE_LEFT := &"move_left"
const MOVE_RIGHT := &"move_right"
const MOVE_UP := &"move_up"
const MOVE_DOWN := &"move_down"
const ACTION_BUTTONS := {
	&"ollie": "%OllieButton",
	&"transfer": "%TransferButton",
	&"grind": "%GrindButton",
	&"flip": "%FlipButton",
	&"rotate_left": "%SpinLeftButton",
	&"rotate_right": "%SpinRightButton",
}
## InputEventAction tracks this source separately from keyboard/gamepad events.
## Input.action_release would clear every device's state for the action.
const TOUCH_INPUT_DEVICE := -100

@export var pause_menu_path: NodePath = NodePath("../PauseMenu")

@onready var _root: Control = %Root
@onready var _pause_btn: Button = %PauseButton
@onready var _stick_base: Control = %StickBase
@onready var _stick_knob: Control = %StickKnob

var _pause_menu: Node = null
var _joypad_hidden: bool = false
var _window_focused: bool = true
## Ignore phantom gamepad noise briefly after the overlay appears (common on mobile Web).
var _joypad_hide_armed_msec: int = 0
var _stick_active: bool = false
var _stick_touch_index: int = -1
## Only actions currently held by this overlay.
var _held_actions: Dictionary[StringName, bool] = {}
var _action_buttons: Dictionary[StringName, Button] = {}
var _finger_actions: Dictionary[int, StringName] = {}
enum Lesson { NONE, RAIL, AIR_OUT }
var _lesson := Lesson.NONE


static func axes_from_stick(v: Vector2, deadzone: float = STICK_DEADZONE) -> Dictionary:
	var out := {"left": 0.0, "right": 0.0, "up": 0.0, "down": 0.0}
	var length := v.length()
	if length <= deadzone:
		return out
	var n := v / length
	if absf(n.y) < STRAIGHT_TOLERANCE:
		n = Vector2(signf(n.x), 0.0)
	var mag := clampf((length - deadzone) / maxf(1.0 - deadzone, 0.0001), 0.0, 1.0)
	var scaled := n * mag
	if scaled.x < 0.0:
		out.left = -scaled.x
	elif scaled.x > 0.0:
		out.right = scaled.x
	# UI Y: negative = up → move_up
	if scaled.y < 0.0:
		out.up = -scaled.y
	elif scaled.y > 0.0:
		out.down = scaled.y
	return out


func _ready() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_menu = get_node_or_null(pause_menu_path)
	_style_chrome()
	_pause_btn.pressed.connect(_on_pause_pressed)
	for action: StringName in ACTION_BUTTONS:
		var button := get_node(ACTION_BUTTONS[action]) as Button
		_style_hit_button(button, 30 if action == &"ollie" else 22)
		# Track fingers directly to avoid GUI mouse emulation and its click timer.
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.toggle_mode = true
		_action_buttons[action] = button
	_stick_base.gui_input.connect(_on_stick_gui_input)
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
		_reset_stick_visual()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_window_focused = true


func _process(_delta: float) -> void:
	# Re-evaluate every tick: web probes / touchscreen can become true after load,
	# and CanvasLayer.visible must flip (not only Root).
	if _joypad_hidden:
		return
	_refresh_visibility()


func _input(event: InputEvent) -> void:
	# Even while hidden: finger down re-enables Web touch UI (after keyboard dismiss).
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		_PlatformCaps.note_screen_touch()
		_joypad_hidden = false
		_refresh_visibility()
	# Desktop Web: pressing gameplay keys dismisses the virtual pad.
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if _is_gameplay_key(event as InputEventKey):
			_PlatformCaps.note_keyboard_gameplay()
			_clear_all_actions()
			_reset_stick_visual()
			_refresh_visibility()
	if not is_overlay_active():
		return
	if event is InputEventScreenTouch:
		if _handle_action_pointer(event.index, event.position, event.pressed and not event.canceled):
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventScreenDrag and _finger_actions.has(event.index):
		_slide_from_ollie(event.index, event.position)
		get_viewport().set_input_as_handled()
		return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.device != InputEvent.DEVICE_ID_EMULATION and _handle_action_pointer(-2, event.position, event.pressed):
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


func _handle_action_pointer(index: int, position: Vector2, down: bool) -> bool:
	if _finger_actions.has(index):
		if not down:
			var held_action := _finger_actions[index]
			_finger_actions.erase(index)
			if held_action not in _finger_actions.values():
				_set_action(held_action, false)
		return true
	if down:
		for action: StringName in _action_buttons:
			var button := _action_buttons[action]
			if button.is_visible_in_tree() and button.get_global_rect().has_point(position):
				_finger_actions[index] = action
				_set_action(action, true)
				return true
	return false


## Move one thumb from charge to a trick. Cross well into the target before
## releasing Ollie. Once there, keep the new hold even if the finger drifts.
func _slide_from_ollie(index: int, position: Vector2) -> void:
	if _finger_actions[index] != &"ollie":
		return
	for action in [&"flip", &"grind"]:
		var button := _action_buttons[action]
		if button.is_visible_in_tree() and button.get_global_rect().grow(-16).has_point(position):
			_handle_action_pointer(index, position, false)
			_handle_action_pointer(index, position, true)
			return


func show_lesson(lesson: Lesson) -> void:
	if _lesson == lesson:
		return
	_lesson = lesson
	for action: StringName in _action_buttons:
		var show_button := lesson == Lesson.NONE or (lesson == Lesson.RAIL and action in [&"ollie", &"grind"]) \
				or (lesson == Lesson.AIR_OUT and action == &"transfer")
		_action_buttons[action].visible = show_button
		if not show_button:
			for finger in _finger_actions.keys():
				if _finger_actions[finger] == action:
					_finger_actions.erase(finger)
			_set_action(action, false)


func is_overlay_active() -> bool:
	return visible and _root != null and _root.visible and not _joypad_hidden \
		and _window_focused and not _is_pause_open()


func force_show_for_test() -> void:
	_joypad_hidden = false
	visible = true
	_root.visible = true


func apply_stick_for_test(v: Vector2) -> void:
	_apply_stick_vector(v)


func notify_joypad_activity_for_test() -> void:
	_hide_for_joypad()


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
		_reset_stick_visual()


func _hide_for_joypad() -> void:
	_joypad_hidden = true
	_clear_all_actions()
	_reset_stick_visual()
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


func _on_stick_gui_input(event: InputEvent) -> void:
	if not is_overlay_active():
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and not st.canceled:
			if _stick_active:
				return
			_stick_active = true
			_stick_touch_index = st.index
			_update_stick_from_local(st.position)
		elif st.index == _stick_touch_index:
			_stick_active = false
			_stick_touch_index = -1
			_apply_stick_vector(Vector2.ZERO)
			_reset_stick_visual()
		_stick_base.accept_event()
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _stick_active and sd.index == _stick_touch_index:
			_update_stick_from_local(sd.position)
			_stick_base.accept_event()
		return
	# Mouse fallback for editor / forced desktop tests
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION or mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _stick_active:
				return
			_stick_active = true
			_stick_touch_index = -2
			_update_stick_from_local(mb.position)
		elif _stick_touch_index == -2:
			_stick_active = false
			_stick_touch_index = -1
			_apply_stick_vector(Vector2.ZERO)
			_reset_stick_visual()
		_stick_base.accept_event()
		return
	if event is InputEventMouseMotion and _stick_active and _stick_touch_index == -2:
		var mm := event as InputEventMouseMotion
		_update_stick_from_local(mm.position)
		_stick_base.accept_event()


func _update_stick_from_local(local_pos: Vector2) -> void:
	var center := _stick_base.size * 0.5
	var radius := minf(center.x, center.y) * 0.85
	if radius <= 1.0:
		return
	var delta := local_pos - center
	var clamped := delta.limit_length(radius)
	_stick_knob.position = center + clamped - _stick_knob.size * 0.5
	_apply_stick_vector(clamped / radius)


func _apply_stick_vector(v: Vector2) -> void:
	if not is_overlay_active():
		return
	var axes := axes_from_stick(v)
	_set_move_axis(MOVE_LEFT, float(axes.left))
	_set_move_axis(MOVE_RIGHT, float(axes.right))
	_set_move_axis(MOVE_UP, float(axes.up))
	_set_move_axis(MOVE_DOWN, float(axes.down))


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
	if _action_buttons.has(action):
		_action_buttons[action].set_pressed_no_signal(down)
	_send_action(action, down, 1.0 if down else 0.0)


func _send_action(action: StringName, down: bool, strength: float = 0.0) -> void:
	var event := InputEventAction.new()
	event.device = TOUCH_INPUT_DEVICE
	event.action = action
	event.pressed = down
	event.strength = strength
	Input.parse_input_event(event)


func _clear_all_actions() -> void:
	_finger_actions.clear()
	for action: StringName in _held_actions.keys():
		_set_action(action, false)
	_stick_active = false
	_stick_touch_index = -1


func _reset_stick_visual() -> void:
	if _stick_base == null or _stick_knob == null:
		return
	var center := _stick_base.size * 0.5
	_stick_knob.position = center - _stick_knob.size * 0.5


func _style_chrome() -> void:
	_style_hit_button(_pause_btn, 26)
	_stick_base.add_theme_stylebox_override("panel", _panel_style(Color(UiChrome.INK, 0.58)))
	_stick_knob.add_theme_stylebox_override("panel", _panel_style(Color(UiChrome.GOLD, 0.94)))


func _style_hit_button(btn: Button, font_size: int) -> void:
	var normal := _panel_style(Color(UiChrome.INK, 0.78))
	var pressed := _panel_style(UiChrome.MINT)
	if btn == %FlipButton or btn == %OllieButton:
		normal.set_border_width_all(3)
		normal.border_color = UiChrome.MINT if btn == %FlipButton else UiChrome.GOLD
	btn.add_theme_font_override("font", UiChrome.BOLD)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_color_override("font_color", Color("#fffbed"))
	for state in ["pressed", "hover", "hover_pressed"]:
		btn.add_theme_stylebox_override(state, pressed)
		btn.add_theme_color_override("font_" + state + "_color", UiChrome.INK)


func _panel_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(999)
	s.content_margin_left = 8
	s.content_margin_top = 8
	s.content_margin_right = 8
	s.content_margin_bottom = 8
	return s


func _is_gameplay_key(event: InputEventKey) -> bool:
	for action: StringName in ACTION_BUTTONS:
		if event.is_action(action):
			return true
	for action in [MOVE_LEFT, MOVE_RIGHT, MOVE_UP, MOVE_DOWN]:
		if event.is_action(action):
			return true
	return false
