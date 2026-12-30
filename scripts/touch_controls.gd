class_name TouchControls
extends CanvasLayer
## Left thumb steers, right thumb performs tricks. The player samples swipe releases alongside InputMap on physics ticks.

const _PlatformCaps := preload("res://scripts/platform_caps.gd")
const Pad := preload("res://scripts/touch_pad.gd")
const JOYPAD_MOTION_DEADZONE := 0.25
const GAMEPLAY_ACTIONS := [&"stick_left", &"stick_right", &"move_left", &"move_right", &"move_up", &"move_down",
		&"ollie", &"flip", &"transfer", &"rotate_left", &"rotate_right"]
const FLIP_SWIPE := 34.0
const EXIT_SWIPE_TICKS := 12
const NO_FINGER := -1
const MOUSE := -2
const TRACKPAD := -3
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
var _steering_start := Vector2.ZERO
var _trick_finger := NO_FINGER
# The Mac combines keyboard steering with a trick, including a lift waiting
# for the next physics sample. The mobile overlay stays hidden throughout.
var _trackpad_gesture := false
var _trick_start := Vector2.ZERO
var _swipe := TrickRun.NONE
var grind_tweak := Vector2.ZERO
var _exit_hold := false
var _flick_grab := TrickRun.NONE
var _trick_position := Vector2.ZERO
var _exit_positions: Array[Vector2] = []
enum Release { NONE, LIFT, CANCEL }
var _release := Release.NONE
var _skip_delayed_lift := false
## Only actions currently held by this overlay.
var _held_actions: Dictionary[StringName, bool] = {}


## Both axes start at rest wherever the left thumb lands.
static func steering_input(dx: float, dy: float) -> Vector2:
	var x := signf(dx) * clampf((absf(dx) - 12.0) / 52.0, 0.0, 1.0)
	var y := signf(dy) * clampf((absf(dy) - 18.0) / 56.0, 0.0, 1.0)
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
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_window_focused = false
		_clear_all_actions()
	elif what in [NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
		_window_focused = true


func _process(_delta: float) -> void:
	# Re-evaluate every tick: web probes / touchscreen can become true after load,
	# and CanvasLayer.visible must flip (not only Root).
	if _joypad_hidden:
		return
	_refresh_visibility()
	if visible and OS.has_feature("mobile"):
		_apply_safe_area()


func _physics_process(_delta: float) -> void:
	if _player == null or not (is_overlay_active() or _trackpad_gesture):
		return
	var sim: PlayerSim = _player.get_sim()
	if sim == null:
		return
	var airborne := sim.state.is_airborne()
	_root.set_airborne(airborne)
	var held := _trick_finger != NO_FINGER
	# An air contact can become a manual or grind. Its old drag must
	# never fire a second trick unless the thumb flicks again on support.
	if held and (sim.state.is_grinding() or sim.state.is_wallriding() or sim.tricks.stance != TrickRun.Stance.RIDE):
		_exit_hold = true
		# A sustained tweak becomes the new swipe origin. Motion before
		# rail contact cannot count toward the exit flick.
		_exit_positions.append(_trick_position)
		if _exit_positions.size() > EXIT_SWIPE_TICKS:
			_exit_positions.pop_front()
		_aim_swipe(_trick_position)
	var grabbing := airborne and not _exit_hold and not sim.quarter_release()
	_root.set_primary(&"grab" if grabbing else &"ollie", held, sim.ollie_charge if held else 0.0)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_PlatformCaps.note_screen_touch()
		_joypad_hidden = false
		_refresh_visibility()
	if event is InputEventKey and event.pressed and not event.echo and _is_gameplay_key(event):
		_PlatformCaps.note_keyboard_gameplay()
		if not _trackpad_gesture:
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
		GameSession.note_device(event)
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


## Trackpad points are physical distances on the pad, never screen hit targets.
func trackpad_input(phase: StringName, point: Vector2) -> void:
	if phase == &"begin":
		# A lift and a fresh finger can both arrive before Godot flushes the
		# virtual button. Only defer to a hold owned by a different device.
		if not _window_focused or trick_held() or (not _trackpad_gesture and Input.is_action_pressed("ollie")):
			return
		GameSession.note_trackpad()
		_trackpad_gesture = true
		_begin_trick(TRACKPAD, point)
	elif _trick_finger == TRACKPAD:
		if phase == &"move":
			_aim_swipe(point)
		elif phase == &"end" or phase == &"cancel":
			_pointer(TRACKPAD, point, false, phase == &"cancel")


func cancel_trackpad() -> void:
	if _trackpad_gesture:
		_clear_all_actions()
		_release = Release.CANCEL


func _pointer(index: int, pos: Vector2, down: bool, canceled: bool) -> bool:
	if canceled or not down:
		if index == _steering_finger:
			_steering_finger = NO_FINGER
			_root.steering.hide()
			_steer(Vector2.ZERO)
		elif index == _trick_finger:
			if canceled:
				_release = Release.CANCEL
			else:
				_release = Release.LIFT
				_aim_swipe(pos)
				if _grab_input():
					_flick_grab = aimed_grab()
				else:
					_swipe = aimed_trick()
			_release_trick()
		else:
			return false
		return true
	# The top buttons keep normal GUI routing. Once captured,
	# a finger can cross UI or the midpoint without changing ownership.
	var bounds := get_viewport().get_visible_rect()
	if not bounds.has_point(pos) or _root.pause.get_global_rect().has_point(pos):
		return false
	var lesson := get_node_or_null("../LessonHud") as LessonHud
	if lesson != null and lesson.blocks_touch(pos):
		return false
	var retry := get_node_or_null("../DailySpotHud/Retry") as Button
	if retry != null and retry.is_visible_in_tree() and retry.get_global_rect().has_point(pos):
		return false
	if _player != null and _player.daily != null and _player.daily.watching:
		return false
	var missions := get_node_or_null("../LineGuide/Missions") as Button
	if missions != null and missions.is_visible_in_tree() and missions.get_global_rect().has_point(pos):
		return false
	if pos.x < bounds.get_center().x:
		if _steering_finger == NO_FINGER:
			_steering_finger = index
			_steering_start = pos
			_root.show_at(_root.steering, pos)
		return true
	if _trick_finger == NO_FINGER:
		_begin_trick(index, pos)
		_root.show_at(_root.trick, pos)
	return true


func _begin_trick(index: int, pos: Vector2) -> void:
	_trick_finger = index
	_trick_start = pos
	_trick_position = pos
	_root.set_primary(_root.primary, true, 0.0)
	_set_action(&"ollie", true)


func _drag(index: int, pos: Vector2) -> bool:
	if index == _steering_finger:
		var drag := pos - _steering_start
		if GameSession.rear_view:
			# Preserve the angle even beyond the throw. Independent axis clamps
			# turn every long diagonal into the same 45-degree input.
			_steer((drag / UiChrome.touch_size(get_viewport(), 54)).limit_length())
		else:
			_steer(steering_input(drag.x, drag.y))
		return true
	if index != _trick_finger:
		return false
	_aim_swipe(pos)
	return true


func _aim_swipe(pos: Vector2) -> void:
	_trick_position = pos
	var offset := pos - _trick_start
	if _exit_hold:
		var flick := pos - _exit_positions[0]
		if flick.length() >= FLIP_SWIPE:
			# Keep the held truck and combo name while aiming an exit.
			_root.set_sector(_sector(flick))
			return
		_root.set_sector(-1)
	grind_tweak = offset.normalized() if offset.length() >= FLIP_SWIPE else Vector2.ZERO
	if _exit_hold:
		return
	if offset.length() >= FLIP_SWIPE:
		# Retain the last deliberate direction through lift jitter.
		_root.set_sector(_sector(offset))


static func _sector(offset: Vector2) -> int:
	return posmod(roundi(Vector2.UP.angle_to(offset) / (TAU / 8.0)), 8)


func _grab_input() -> bool:
	var sim: PlayerSim = _player.get_sim() if _player != null else null
	return sim != null and sim.state.is_airborne() and not sim.quarter_release()


func _aimed_sector() -> int:
	if _player != null:
		return _player.trick_sector(_root.sector)
	return TrickRun.board_sector(_root.sector, false, false, GameSession.rear_view)


func aimed_grab() -> int:
	var sector := _aimed_sector()
	return TrickRun.AIR_GRABS[sector] if sector >= 0 and not _exit_hold else TrickRun.NONE


func consume_grab() -> int:
	var result := _flick_grab
	_flick_grab = TrickRun.NONE
	if result == TrickRun.NONE and _trick_finger != NO_FINGER:
		result = aimed_grab()
	return result


func aimed_trick() -> int:
	var sector := _aimed_sector()
	return TrickRun.TOUCH_FLIPS[sector] if sector >= 0 and not _grab_input() else TrickRun.NONE


func consume_swipe() -> int:
	var result := _swipe
	_swipe = TrickRun.NONE
	return result


## Canceling a touch or losing focus must not pop the stored charge.
## The virtual action can become unpressed a physics tick before Godot
## reports its release edge. Pop on the contact itself while charge is
## still present, then ignore that one late edge (also after cancellation).
func consume_ollie_release(action_edge: bool) -> bool:
	var contact := _release
	_release = Release.NONE
	if not trick_held():
		_trackpad_gesture = false
	var physical := action_edge and not _skip_delayed_lift
	_skip_delayed_lift = contact != Release.NONE and not action_edge
	if contact != Release.NONE:
		return contact == Release.LIFT
	# A new finger can already be down when a previous release arrives.
	return physical and _trick_finger != TRACKPAD


func _release_trick() -> void:
	grind_tweak = Vector2.ZERO
	_exit_hold = false
	_exit_positions.clear()
	_root.trick.hide()
	_trick_finger = NO_FINGER
	_root.set_sector(-1)
	_set_action(&"ollie", false)
	_root.set_primary(_root.primary, false, 0.0)


func steering_held() -> bool:
	return _steering_finger != NO_FINGER


func trick_held() -> bool:
	return _trick_finger != NO_FINGER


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
	if not _trackpad_gesture and not is_overlay_active():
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
	var safe := UiChrome.safe_area(get_viewport()).grow(-12)
	if _root.get_rect() != safe:
		var bounds := get_viewport().get_visible_rect()
		_root.offset_left = safe.position.x
		_root.offset_top = safe.position.y
		_root.offset_right = safe.end.x - bounds.end.x
		_root.offset_bottom = safe.end.y - bounds.end.y
	_root.pause.position = Vector2(8, 6)
	_root.pause.size = Vector2.ONE * maxf(96.0, UiChrome.touch_size(get_viewport(), 56))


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
	if down == _held_actions.has(action) or (down and not (_trackpad_gesture or is_overlay_active())):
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


## Interruptions and fresh attempts invalidate every device. Ordinary touch
## cancellation below only releases this overlay's own virtual actions.
func cancel_controls() -> void:
	_clear_all_actions()
	_release = Release.CANCEL
	for action in GAMEPLAY_ACTIONS + KeyboardFlips.actions + KeyboardFlips.TRUCKS + [
			&"flip_left", &"flip_right", &"flip_up", &"flip_down", &"fall"]:
		if Input.is_action_pressed(action):
			Input.action_release(action)


func _clear_all_actions() -> void:
	_trackpad_gesture = false
	_flick_grab = TrickRun.NONE
	_swipe = TrickRun.NONE
	if _steering_finger != NO_FINGER:
		_steering_finger = NO_FINGER
		_root.steering.hide()
		_steer(Vector2.ZERO)
	if _trick_finger != NO_FINGER:
		_release = Release.CANCEL
		_release_trick()


func _is_gameplay_key(event: InputEventKey) -> bool:
	for action: StringName in GAMEPLAY_ACTIONS + KeyboardFlips.actions + KeyboardFlips.TRUCKS:
		if event.is_action(action):
			return true
	return false
