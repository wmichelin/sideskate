class_name BridgeHud
extends QuickLineView
## Input and session transitions. The trial owns skating on the physics tick.

var _toggle_duel := false
var player: Node
# The pad that started a line owns it between holds, including in the air.
var line_pad := -1
var _switch := -1
var _restart := false
var _finger := -1
var _origin := Vector2.ZERO
var _key := KEY_NONE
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
	var bounds := UiChrome.safe_area(get_viewport())
	scale = Vector2.ONE * minf(bounds.size.x / 1280.0, bounds.size.y / 720.0)
	position = bounds.get_center() - size * scale / 2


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
		if line_pad != -1 and event.device != line_pad:
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		_home()
	elif event is InputEventJoypadButton:
		if event.pressed:
			_pad = true
			_touch = false
		_pad_input(event)
	elif event is InputEventKey and not event.echo:
		var code: Key = event.physical_keycode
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
			if event.pressed and _finger == -1 and _pad_button == -1:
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
	elif event is InputEventScreenDrag and _finger == event.index or event is InputEventMouseMotion and _finger == -2:
		_aim(make_canvas_position_local(event.position))
	else:
		return
	GameSession.note_device(event)
	get_viewport().set_input_as_handled()


func _begin_hold(device := -1) -> void:
	line_pad = device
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
	if not _release:
		_released_flip = _selected
		_release = true
	_selected = TrickRun.NONE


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


# The second thumb can arrive before the first press has moved the skater.
func in_play() -> bool:
	return _go_again or (trial != null and not trial.finished and (trial.started or _held))


func _pointer(id: int, down: bool, cancelled: bool, point: Vector2) -> void:
	if down:
		if HOME.has_point(point):
			_home()
		elif SCORE.has_point(point) or LINE.has_point(point):
			if duel == null:
				_switch = int(LINE.has_point(point))
		elif SOUND.has_point(point):
			GameSession.audio.toggle_mute()
			queue_redraw()
		elif RETRY.has_point(point):
			if duel != null:
				_duel_action()
			else:
				_restart = true
		elif SPIN.has_point(point) and _between_runs() and duel == null:
			_duel_action()
		elif NEXT.has_point(point) and _between_runs() and duel == null:
			_next_course()
		elif _touch and SPIN.has_point(point) and in_play():
			if _spin_finger == -1:
				_spin_finger = id
				queue_redraw()
		elif _finger == -1 and _key == KEY_NONE and _pad_button == -1:
			_origin = point
			_finger = id
			_begin_hold()
	elif id == _spin_finger:
		_spin_finger = -1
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
		var sector := TrickRun.board_sector(screen, player.mirrored_tricks(), player.tricks_left())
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


func _clear_input() -> void:
	line_pad = -1
	_pad_button = -1
	_spin_finger = -1
	_key = KEY_NONE
	_finger = -1
	_held = false
	_selected = TrickRun.NONE
	_release = false


func reset_pending() -> bool:
	return _restart or _switch >= 0 or _go_again or _toggle_duel


func reset_trial(sim: PlayerSim) -> void:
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
	_where = trial.start
	_air = false
	_on_rail = false
	queue_redraw()


func _spin_direction() -> int:
	if _spin_finger != -1:
		return 1
	if line_pad != -1:
		# get_axis merges all connected sticks. Apply the same deadzone to
		# the active stick before comparing with the park threshold.
		var stick := Input.get_joy_axis(line_pad, JOY_AXIS_LEFT_X)
		var threshold := lerpf(InputMap.action_get_deadzone(&"stick_left"), 1.0, 0.25)
		return int(stick > threshold) - int(stick < -threshold)
	var keys := Input.get_axis("move_left", "move_right")
	keys += int(Input.is_physical_key_pressed(KEY_RIGHT)) - int(Input.is_physical_key_pressed(KEY_LEFT))
	return int(keys > 0.25) - int(keys < -0.25)


## Called only by Player on the physics clock. A fresh press after landing
## starts another line using the existing compiled park, camera and audio.
func play_tick(sim: PlayerSim) -> bool:
	if _leaving:
		return false
	if trial == null:
		reset_trial(sim)
	if trial.finished or (not trial.started and not _held):
		_release = false
		if not _held:
			_selected = TrickRun.NONE
		return false
	trial.step(sim, _held, _release, _released_flip if _release else TrickRun.NONE, _spin_direction())
	_release = false
	var state := sim.state
	_air = state.is_airborne()
	_on_rail = state.is_grinding() and trial.caught
	_where = state.position.x
	var live := sim.tricks.combo(state.spin_yaw if _air else 0.0)
	_combo = trial.bank if trial.finished else trial.points(live)
	_multiplier = trial.multiplier(live)
	var moves: Array = trial.names if trial.finished else live.names
	_caption = "  +  ".join(moves).replace("Grind", "50-50")
	if _caption.length() > 74:
		_caption = "%d moves   /   …   +   " % moves.size() + "  +  ".join(moves.slice(-3)).replace("Grind", "50-50")
	if trial.finished:
		_spin_finger = -1
		if not _held:
			line_pad = -1
		if duel != null:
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
