class_name BridgeHud
extends QuickLineView
## Input and session transitions. The trial owns skating on the physics tick.

const MOVE_KEYS := [KEY_A, KEY_D, KEY_W, KEY_S, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_Q, KEY_E]

var _toggle_duel := false
var player: Node
# The pad that started a line owns it between holds, including in the air.
var line_pad := -1
var _switch := -1
var _restart := false
var _finger := -1
var _origin := Vector2.ZERO
var _key := KEY_NONE
var _keys: Array[Key] = []
var _pad_axis := Vector2.ZERO
var _release := false
var _released_flip := TrickRun.NONE
var _pad_button := -1
var _leaving := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)
	_pad = GameSession.using_gamepad
	_touch = not _pad and PlatformCaps.should_show_touch_controls()
	_line = GameSession.quick_line_goal
	var record := GameSession.progress.bridge_record(GameSession.pending_level_path)
	_best = record.best
	_film = record.marks
	_layout()
	get_viewport().size_changed.connect(_layout)


func _layout() -> void:
	_fit(UiChrome.safe_area(get_viewport()))


func _home() -> void:
	if not _leaving:
		_leaving = true
		GameSession.return_to_menu()


func _next_course() -> void:
	if duel != null or _leaving or not _between_runs():
		return
	_leaving = true
	GameSession.quick_line_goal = _line
	GameSession.quick_course = BridgeTrial.COURSES[_next_index()]
	GameSession.play_level(GameSession.quick_course, false)


func _duel_action() -> void:
	if _between_runs():
		_toggle_duel = true


func _input(event: InputEvent) -> void:
	if _leaving or GameSession._loading.visible:
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event.device != line_pad and (line_pad != -1 or in_play() or _steering_finger != -1):
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		_home()
	elif event is InputEventJoypadMotion:
		if event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return
		_pad_move(event)
	elif event is InputEventJoypadButton:
		if event.pressed:
			_pad = true
			_touch = false
		_pad_input(event)
	elif event is InputEventKey and not event.echo:
		var code: Key = event.physical_keycode
		if code in MOVE_KEYS:
			if not event.pressed:
				_keys.erase(code)
			elif line_pad == -1 and not event.is_command_or_control_pressed() and not event.alt_pressed:
				if not code in _keys:
					_keys.append(code)
				_pad = false
				_touch = false
			return
		if (event.is_command_or_control_pressed() or event.alt_pressed) and (event.pressed or code != _key):
			return
		_pad = false
		if event.pressed and code == KEY_P:
			_duel_action()
		elif event.pressed and code == KEY_C:
			_next_course()
		elif event.pressed and code in [KEY_R, KEY_TAB, KEY_M]:
			if code == KEY_M:
				GameSession.audio.toggle_mute()
				queue_redraw()
			elif duel != null:
				return
			elif code == KEY_TAB:
				_switch = int(not _line)
			else:
				_restart = true
		elif code == KEY_SPACE or (code >= KEY_1 and code <= KEY_8):
			_touch = false
			if event.pressed and line_pad == -1 and _finger == -1 and _pad_button == -1:
				if _key == KEY_NONE:
					_key = code
					_begin_hold()
				if code != KEY_SPACE:
					_selected = KeyboardFlips.TRICKS[code - KEY_1]
			elif not event.pressed and code == _key:
				_key = KEY_NONE
				_end_hold()
				queue_redraw()
		else:
			return
	elif event is InputEventScreenTouch:
		_pad = false
		_touch = true
		_pointer(event.index, event.pressed, event.canceled, make_canvas_position_local(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		_pad = false
		_pointer(-2, event.pressed, event.canceled, make_canvas_position_local(event.position))
	elif event is InputEventScreenDrag:
		var point := make_canvas_position_local(event.position)
		if event.index == _steering_finger:
			var delta := point - _steering_start
			_thumb = TouchControls.steering_input(delta, UiChrome.touch_size(get_viewport(), 54))
			queue_redraw()
		elif event.index == _finger:
			_aim(point)
	elif event is InputEventMouseMotion and _finger == -2:
		_aim(make_canvas_position_local(event.position))
	else:
		return
	GameSession.note_device(event)
	get_viewport().set_input_as_handled()


func _begin_hold(device := -1) -> void:
	if device >= 0 and device != line_pad:
		_take_pad(device)
	_held = true
	# A new press can follow a landing or interruption before the next
	# physics tick. Keep this press when resetting the trial.
	if _restart or (trial != null and trial.finished):
		_restart = false
		_go_again = true
		_release = false
		_selected = TrickRun.NONE


# Freeze the released trick before another press or drag can change it.
# Only the first lift in a physics interval can spend the current charge.
func _end_hold() -> void:
	_held = false
	if trial == null or not trial.started or trial.finished:
		line_pad = -1
		_pad_axis = Vector2.ZERO
	if not _release:
		_released_flip = _selected
		_release = true
	_selected = TrickRun.NONE


static func _pad_strength(value: float, action: StringName) -> float:
	var deadzone := InputMap.action_get_deadzone(action)
	return signf(value) * maxf(0.0, absf(value) - deadzone) / (1.0 - deadzone)


func _take_pad(device: int) -> void:
	# A stick tilted on the results screen may send no new motion at retry.
	line_pad = device
	_pad_axis = Vector2(
		_pad_strength(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), &"stick_left"),
		-_pad_strength(Input.get_joy_axis(device, JOY_AXIS_LEFT_Y), &"move_up"))


# Input.get_axis combines every controller. Keep both axes with the pad that
# started the line, even while the player has released the jump button.
func _pad_move(event: InputEventJoypadMotion) -> void:
	# Stick centering on the results screen must not drop the pad that
	# still owns the jump button. Wait for its release before handoff.
	if trial != null and trial.finished and not _go_again:
		return
	var horizontal := event.axis == JOY_AXIS_LEFT_X
	var value := _pad_strength(event.axis_value, &"stick_left" if horizontal else &"move_up")
	if line_pad == -1:
		if absf(value) < 0.15 or not _keys.is_empty():
			return
		_take_pad(event.device)
		_pad = true
		_touch = false
	if horizontal:
		_pad_axis.x = value
	else:
		_pad_axis.y = -value
	if not _held and not in_play() and _pad_axis == Vector2.ZERO:
		line_pad = -1


func _pad_input(event: InputEventJoypadButton) -> void:
	var button := event.button_index
	if button == JOY_BUTTON_DPAD_DOWN and event.pressed:
		_duel_action()
	elif button == JOY_BUTTON_DPAD_UP and event.pressed:
		_next_course()
	elif button == JOY_BUTTON_LEFT_SHOULDER and event.pressed and duel == null:
		_restart = true
	elif button == JOY_BUTTON_RIGHT_SHOULDER and event.pressed and duel == null:
		_switch = int(not _line)
	elif button in [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_Y]:
		if event.pressed and _finger == -1 and _key == KEY_NONE and _pad_button == -1:
			_pad_button = button
			_begin_hold(event.device)
			if button != JOY_BUTTON_A:
				_selected = TrickRun.Kind.KICKFLIP if button == JOY_BUTTON_X else TrickRun.Kind.HEELFLIP
		elif not event.pressed and button == _pad_button and event.device == line_pad:
			_pad_button = -1
			_end_hold()
	queue_redraw()


# Keep device ownership from the first press through the last landing.
func in_play() -> bool:
	return _go_again or (trial != null and not trial.finished and (trial.started or _held))


func trackpad_input(phase: StringName, point: Vector2) -> void:
	if _leaving:
		return
	if phase == &"begin":
		if line_pad != -1 or _finger != -1 or _key != KEY_NONE or _pad_button != -1:
			return
		GameSession.note_trackpad()
		_pad = false
		_touch = false
		_begin_trick(TouchControls.TRACKPAD, point)
	elif _finger == TouchControls.TRACKPAD:
		if phase == &"move":
			_aim(point)
		elif phase == &"end" or phase == &"cancel":
			_pointer(_finger, false, phase == &"cancel", point)


func _begin_trick(id: int, point: Vector2) -> void:
	_origin = point
	_finger = id
	_begin_hold()


func _pointer(id: int, down: bool, cancelled: bool, point: Vector2) -> void:
	if down:
		if _button_area(HOME).has_point(point):
			_home()
		elif _button_area(SCORE).has_point(point) or _button_area(LINE).has_point(point):
			if duel == null:
				_switch = int(_button_area(LINE).has_point(point))
		elif _button_area(SOUND).has_point(point):
			GameSession.audio.toggle_mute()
			queue_redraw()
		elif _button_area(RETRY).has_point(point):
			if duel != null:
				_duel_action()
			else:
				_restart = true
		elif _button_area(DUEL).has_point(point) and _between_runs() and duel == null:
			_duel_action()
		elif _button_area(NEXT).has_point(point) and _between_runs() and duel == null:
			_next_course()
		elif line_pad != -1:
			return
		elif id >= 0 and point.x < size.x * 0.5:
			if _steering_finger == -1:
				_steering_start = point
				_steering_finger = id
				queue_redraw()
		elif _finger == -1 and _key == KEY_NONE and _pad_button == -1:
			_begin_trick(id, point)
	elif id == _steering_finger:
		_steering_finger = -1
		_thumb = Vector2.ZERO
		queue_redraw()
	elif id == _finger:
		if cancelled:
			interrupt()
			return
		_aim(point)
		_finger = -1
		_end_hold()
		queue_redraw()


func _aim(point: Vector2) -> void:
	var delta := point - _origin
	if delta.length() >= TouchControls.FLIP_SWIPE:
		var screen := TrickRun.sector(delta.normalized())
		var sector: int = player.trick_sector(screen)
		_selected = TrickRun.TOUCH_FLIPS[sector]


func interrupt() -> void:
	# A line can still be running between presses. Only unfinished lines
	# return to ready. Keep the result even if a thumb was still down.
	if _pad and not GameSession.using_gamepad:
		_pad = false
		_touch = PlatformCaps.should_show_touch_controls()
	_clear_input()
	_toggle_duel = false
	_go_again = false
	_switch = -1
	_restart = trial != null and trial.started and not trial.finished
	queue_redraw()


func _clear_steering() -> void:
	_keys.clear()
	_pad_axis = Vector2.ZERO
	_steering_finger = -1
	_thumb = Vector2.ZERO


func _clear_input() -> void:
	line_pad = -1
	_pad_button = -1
	_clear_steering()
	_key = KEY_NONE
	_finger = -1
	_held = false
	_selected = TrickRun.NONE
	_release = false


func reset_pending() -> bool:
	return _restart or _switch >= 0 or _go_again or _toggle_duel


func reset_trial(sim: PlayerSim) -> void:
	if _toggle_duel or (_switch >= 0 and bool(_switch) != _line):
		GameSession.stats.play.leave()
	elif trial != null:
		GameSession.stats.play.reset()
	if _toggle_duel:
		duel = QuickDuel.new() if duel == null else null
		_toggle_duel = false
		_switch = -1
		_restart = true
		_previous = -1.0
	elif duel != null and _go_again:
		duel.rematch()
	if _switch >= 0:
		_line = bool(_switch)
	if _restart or _switch >= 0:
		_clear_input()
	_restart = false
	_go_again = false
	_switch = -1
	trial = BridgeTrial.new(sim.model)
	_before = _best
	_new_marks = 0
	_new_board = false
	if trial.course == BridgeTrial.SPLIT:
		_street = GameSession.progress.split_best(true)
		_rails = GameSession.progress.split_best(false)
	_combo = 0
	_caption = ""
	_curb_cue = ""
	_where = trial.start
	_air = false
	_on_rail = false
	queue_redraw()


func _movement() -> Vector2:
	if line_pad != -1:
		return _pad_axis
	if _steering_finger != -1:
		return Vector2(_thumb.x, -_thumb.y)
	return Vector2(
		int(KEY_RIGHT in _keys or KEY_D in _keys) - int(KEY_LEFT in _keys or KEY_A in _keys),
		int(KEY_UP in _keys or KEY_W in _keys) - int(KEY_DOWN in _keys or KEY_S in _keys))


## Called only by Player on the physics clock. A fresh press after landing
## starts another line using the existing compiled park, camera and audio.
func play_tick(sim: PlayerSim) -> bool:
	if _leaving:
		return false
	if trial == null:
		reset_trial(sim)
	if trial.finished:
		_release = false
		return false
	var rotation := 0 if line_pad != -1 else int(KEY_E in _keys) - int(KEY_Q in _keys)
	var starting := not trial.started
	trial.step(sim, _held, _release, _released_flip if _release else TrickRun.NONE, rotation, _movement())
	_release = false
	if not trial.started:
		return false
	if starting:
		GameSession.stats.play.start_quick(trial.course, _line, duel != null)
	var state := sim.state
	_air = state.is_airborne()
	_on_rail = state.is_grinding() and trial.caught
	_where = state.position.x
	if not trial.caught and trial.takeoff < 0:
		_curb_cue = QuickLineTips.approach(state, sim.model.rails[trial.curb_id])
	var live := sim.tricks.combo(state.spin_yaw if _air else 0.0)
	_combo = trial.bank if trial.finished else trial.points(live)
	_multiplier = trial.multiplier(live)
	var moves: Array = trial.names if trial.finished else live.names
	_caption = "  +  ".join(moves).replace("Grind", "50-50")
	if _caption.length() > 74:
		_caption = "%d moves   /   …   +   " % moves.size() + "  +  ".join(moves.slice(-3)).replace("Grind", "50-50")
	if trial.finished:
		if trial.bank > 0:
			GameSession.stats.play.landed()
		GameSession.stats.play.finish(trial.bank, _result_target())
		if not _held:
			line_pad = -1
		# A solo player can keep steering through Retry. Pass a neutral
		# device to the other skater when playing a Duel.
		if duel != null:
			_clear_steering()
			duel.bank(trial.bank)
			queue_redraw()
			return true
		_previous = trial.takeoff
		if _line:
			_new_marks = trial.marks & ~_film
			_film |= trial.marks
		else:
			_best = maxi(_best, trial.bank)
		_new_board = GameSession.progress.finish_bridge(_best if _line else trial.bank, _film, trial.course, 0 if _line else trial.marks)
	queue_redraw()
	return true
