extends RefCounted
## Route touches through the viewport and physical devices through InputMap.

var _tree: SceneTree
var _host: Node
var _touch: TouchControls
var _pause: CanvasLayer
var _old_size: Vector2i
var _old_accumulated: bool


func cases() -> Array:
	return ["safe_area_respects_letterboxing", "pause_cancels_and_resumes", "touch_restores_after_gamepad", "cancel_preserves_physical_input", "focus_and_visibility_cancel", "teardown_releases_owned_actions",
		"trick_buttons_accept_independent_holds", "trick_input_cancels_on_focus_loss",
		"slide_from_ollie", "slide_respects_lesson_and_other_fingers", "stick_keeps_first_finger",
		"second_controller_steers_and_ollies"]


func run() -> bool:
	var ok := true
	for test in cases():
		ok = bool(call(test)) and ok
	return ok


func _setup() -> void:
	_tree = Engine.get_main_loop() as SceneTree
	_old_size = _tree.root.size
	_old_accumulated = Input.use_accumulated_input
	_tree.root.size = Vector2i(1280, 720)
	Input.use_accumulated_input = false
	PlatformCaps.mobile_os_override = true
	_host = Node.new()
	_tree.root.add_child(_host)
	_pause = load("res://scenes/pause_menu.tscn").instantiate()
	_host.add_child(_pause)
	_touch = load("res://scenes/touch_controls.tscn").instantiate()
	_host.add_child(_touch)


func _teardown() -> void:
	_tree.paused = false
	_host.free()
	_tree.root.size = _old_size
	Input.use_accumulated_input = _old_accumulated
	PlatformCaps.clear_overrides()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error(message)
	return ok


func _finger(control: String, down: bool, index: int = 0, offset := Vector2.ZERO) -> void:
	var node := _touch.get_node("%" + control) as Control
	var event := InputEventScreenTouch.new()
	event.position = node.get_global_rect().get_center() + offset
	event.pressed = down
	event.index = index
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drag(control: String, index: int, offset := Vector2.ZERO) -> void:
	var node := _touch.get_node("%" + control) as Control
	var event := InputEventScreenDrag.new()
	event.position = node.get_global_rect().get_center() + offset
	event.index = index
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _key(down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_D
	event.keycode = KEY_D
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _pad(down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_A
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func pause_cancels_and_resumes() -> bool:
	_setup()
	_finger("StickBase", true, 0, Vector2(100, 0))
	var ok := _check(Input.get_action_strength("move_right") > 0.5, "Real touch must engage the stick")
	_finger("OllieButton", true, 1)
	ok = _check(Input.is_action_pressed("ollie"), "Second finger must hold ollie alongside the stick") and ok
	# Pause button uses real GUI routing; no manufactured player state.
	_finger("PauseButton", true, 2)
	_finger("PauseButton", false, 2)
	_touch._process(0.0)
	ok = _check(_tree.paused and not _touch.is_overlay_active(), "Touch pause must hide gameplay controls") and ok
	_finger("StickBase", false, 0)
	_finger("OllieButton", false, 1)
	ok = _check(not Input.is_action_pressed("move_right") and not Input.is_action_pressed("ollie"), "Pausing must cancel held virtual actions before resume") and ok
	_pause.close_pause()
	_touch._process(0.0)
	_finger("StickBase", true, 0, Vector2(100, 0))
	ok = _check(Input.get_action_strength("move_right") > 0.5, "Fresh touch must work after resume") and ok
	_finger("StickBase", false)
	_teardown()
	return ok


func touch_restores_after_gamepad() -> bool:
	_setup()
	# Advance only the activity guard, retaining real event routing.
	_touch._joypad_hide_armed_msec = 0
	_pad(true)
	var ok := _check(not _touch.is_overlay_active(), "Controller input must hide touch controls")
	_pad(false)
	_finger("StickBase", true, 0, Vector2(100, 0))
	ok = _check(_touch.is_overlay_active() and Input.get_action_strength("move_right") > 0.5, "Deliberate touch must restore controls after gamepad use") and ok
	_finger("StickBase", false)
	_teardown()
	return ok


func cancel_preserves_physical_input() -> bool:
	_setup()
	_key(true)
	_finger("StickBase", true, 0, Vector2(100, 0))
	_finger("StickBase", false)
	var ok := _check(Input.is_action_pressed("move_right"), "Touch release must preserve held keyboard action on the same axis")
	_finger("StickBase", true, 0, Vector2(100, 0))
	_finger("OllieButton", true, 1)
	_touch._joypad_hide_armed_msec = 0
	_pad(true)
	ok = _check(Input.is_action_pressed("ollie") and Input.is_action_pressed("move_right"), "Gamepad takeover must retain both physical holds when cancelling virtual stick and ollie") and ok
	_key(false)
	_pad(false)
	_finger("StickBase", false, 0)
	_finger("OllieButton", false, 1)
	ok = _check(not Input.is_action_pressed("ollie") and not Input.is_action_pressed("move_right"), "Final physical releases must leave actions neutral") and ok
	_teardown()
	return ok


func focus_and_visibility_cancel() -> bool:
	_setup()
	_finger("StickBase", true, 0, Vector2(100, 0))
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	var ok := _check(not Input.is_action_pressed("move_right"), "Focus loss must release touch movement")
	_finger("StickBase", true, 1, Vector2(100, 0))
	ok = _check(not Input.is_action_pressed("move_right"), "Unfocused controls must ignore new touches") and ok
	_finger("StickBase", false, 1)
	_finger("StickBase", false, 0)
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_finger("OllieButton", true)
	_touch.hide()
	ok = _check(not Input.is_action_pressed("ollie"), "Hiding overlay must cancel virtual ollie") and ok
	_finger("OllieButton", false)
	_teardown()
	return ok


func teardown_releases_owned_actions() -> bool:
	_setup()
	_key(true)
	_finger("StickBase", true, 0, Vector2(100, 0))
	_finger("TransferButton", true, 1)
	var held := Input.is_action_pressed("transfer")
	_host.remove_child(_touch)
	_touch.free()
	var ok := _check(held and Input.is_action_pressed("move_right") and not Input.is_action_pressed("transfer"), "Exiting overlay must clear owned input and retain held physical input")
	_key(false)
	_teardown()
	return ok

func trick_buttons_accept_independent_holds() -> bool:
	_setup()
	_finger("StickBase", true, 0, Vector2(100, 0))
	_finger("GrindButton", true, 1)
	_finger("OllieButton", true, 2)
	var ok := _check(Input.get_axis("move_left", "move_right") > 0.5
		and Input.is_action_pressed("grind") and Input.is_action_pressed("ollie"),
		"Independent fingers must steer, charge an ollie and hold grind")
	_finger("OllieButton", false, 2)
	ok = _check(Input.is_action_pressed("grind") and not Input.is_action_pressed("ollie"),
		"Releasing ollie must keep the grind hold") and ok
	_finger("GrindButton", false, 1)
	for pair in [["SpinLeftButton", "rotate_left"], ["SpinRightButton", "rotate_right"]]:
		_finger(pair[0], true, 1)
		ok = _check(Input.is_action_pressed(pair[1]) and Input.is_action_pressed("move_right"),
			"%s must work with the stick held" % pair[0]) and ok
		_finger(pair[0], false, 1)
		ok = _check(not Input.is_action_pressed(pair[1]), "%s must release its action" % pair[0]) and ok
	_finger("StickBase", false)
	_teardown()
	return ok


func trick_input_cancels_on_focus_loss() -> bool:
	_setup()
	_finger("SpinRightButton", true, 0)
	_finger("GrindButton", true, 1)
	var ok := _check(Input.is_action_pressed("rotate_right") and Input.is_action_pressed("grind"),
		"Both trick buttons must engage before focus loss")
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	ok = _check(not Input.is_action_pressed("rotate_right") and not Input.is_action_pressed("grind"),
		"Focus loss must clear all touch-owned trick holds") and ok
	_finger("SpinRightButton", false, 0)
	_finger("GrindButton", false, 1)
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_finger("GrindButton", true, 1)
	ok = _check(Input.is_action_pressed("grind"), "A fresh grind touch must work after focus returns") and ok
	_finger("GrindButton", false, 1)
	_teardown()
	return ok


func slide_from_ollie() -> bool:
	_setup()
	_finger("StickBase", true, 0, Vector2(100, 0))
	var ok := true
	for pair in [["FlipButton", "flip"], ["GrindButton", "grind"]]:
		_finger("OllieButton", true, 1)
		var target: Control = _touch.get_node("%" + pair[0])
		_drag(pair[0], 1, Vector2(target.size.x / 2 - 3, 0))
		ok = _check(Input.is_action_pressed("ollie") and not Input.is_action_pressed(pair[1]),
				"Grazing the rim must preserve the charge") and ok
		_drag(pair[0], 1)
		ok = _check(not Input.is_action_pressed("ollie") and Input.is_action_pressed(pair[1])
				and Input.is_action_pressed("move_right"), "Sliding into %s must pop and keep steering" % pair[1]) and ok
		_drag("OllieButton", 1)
		ok = _check(Input.is_action_pressed(pair[1]) and not Input.is_action_pressed("ollie"),
				"The new hold must survive drift") and ok
		_finger("OllieButton", false, 1)
		ok = _check(not Input.is_action_pressed(pair[1]), "Lifting must release the new hold") and ok
	_finger("StickBase", false)
	_teardown()
	return ok


func slide_respects_lesson_and_other_fingers() -> bool:
	_setup()
	_touch.show_lesson(TouchControls.Lesson.RAIL)
	_finger("OllieButton", true, 1)
	_drag("FlipButton", 1)
	var ok := _check(Input.is_action_pressed("ollie") and not Input.is_action_pressed("flip"),
			"A hidden button must not take an ollie")
	_finger("GrindButton", true, 2)
	_drag("GrindButton", 1)
	_finger("GrindButton", false, 1)
	ok = _check(Input.is_action_pressed("grind") and not Input.is_action_pressed("ollie"),
			"Another finger still owns grind") and ok
	_finger("GrindButton", false, 2)
	_teardown()
	return ok


func stick_keeps_first_finger() -> bool:
	_setup()
	_finger("StickBase", true, 0, Vector2(100, -10))
	_finger("StickBase", true, 1, Vector2(-100, 0))
	_finger("StickBase", false, 1)
	var ok := _check(Input.get_action_strength("move_right") > 0.5 and not Input.is_action_pressed("move_up"),
			"Keep a straight line despite slight drift or another finger")
	_drag("StickBase", 0, Vector2(90, -90))
	ok = _check(Input.is_action_pressed("move_right") and Input.is_action_pressed("move_up"),
			"Deliberate diagonal steering must still work") and ok
	_finger("StickBase", false, 0)
	_teardown()
	return ok


func second_controller_steers_and_ollies() -> bool:
	_setup()
	var ok := true
	for pair in [[JOY_AXIS_LEFT_X, -1.0, "move_left"], [JOY_AXIS_LEFT_X, 1.0, "move_right"],
			[JOY_AXIS_LEFT_Y, -1.0, "move_up"], [JOY_AXIS_LEFT_Y, 1.0, "move_down"]]:
		for strength: float in [pair[1], 0.0]:
			var event := InputEventJoypadMotion.new()
			event.device = 1
			event.axis = pair[0]
			event.axis_value = strength
			Input.parse_input_event(event)
			Input.flush_buffered_events()
			ok = _check(is_equal_approx(Input.get_action_strength(pair[2]), absf(strength)),
				"Controller 1 must own its %s press and release" % pair[2]) and ok
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 1
		event.button_index = JOY_BUTTON_A
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		ok = _check(Input.is_action_pressed("ollie") == down,
			"The same controller must engage and release ollie") and ok
	_teardown()
	return ok


func safe_area_respects_letterboxing() -> bool:
	var canvas := Rect2(0, 0, 1280, 720)
	var screen := Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(280, 0))
	var inside := TouchControls._safe_rect(canvas, screen, Rect2(180, 0, 2760, 1400))
	var notch := TouchControls._safe_rect(canvas, screen, Rect2(320, 0, 2480, 1440))
	var unavailable := TouchControls._safe_rect(canvas, screen, Rect2())
	return _check(inside == Rect2(0, 0, 1280, 700) and notch == Rect2(20, 0, 1240, 720)
			and unavailable == canvas, "Only insets overlapping the game move touch controls")
