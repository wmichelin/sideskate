extends RefCounted
## Route touches through the viewport and physical devices through InputMap.

var _tree: SceneTree
var _host: Node
var _touch: TouchControls
var _pause: CanvasLayer
var _old_size: Vector2i
var _old_accumulated: bool


func cases() -> Array:
	return ["floating_halves", "safe_area_respects_letterboxing", "pause_cancels_and_resumes", "touch_restores_after_gamepad", "cancel_preserves_physical_input", "focus_and_visibility_cancel", "teardown_releases_owned_actions",
		"trick_buttons_accept_independent_holds", "trick_input_cancels_on_focus_loss",
		"swipe_from_ollie", "stance_directions", "slide_ignores_extra_finger", "steering_keeps_first_finger",
		"lift_preserves_charge", "rear_touch_angle", "second_controller_steers_and_ollies"]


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


# Fixed test contacts, independent of the controls being drawn.
func _point(control: String) -> Vector2:
	match control:
		"Steering": return Vector2(270, 290)
		"TrickButton": return Vector2(872, 402)
		"UpperRight": return Vector2(872, 200)
	return _touch.get_node("%PauseButton").get_global_rect().get_center()


func _finger(control: String, down: bool, index: int = 0, offset := Vector2.ZERO) -> void:
	var event := InputEventScreenTouch.new()
	event.position = _point(control) + offset
	event.pressed = down
	event.index = index
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drag(control: String, index: int, offset := Vector2.ZERO) -> void:
	var event := InputEventScreenDrag.new()
	event.position = _point(control) + offset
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
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	var ok := _check(Input.get_action_strength("stick_right") > 0.5, "Real touch must steer right")
	_finger("TrickButton", true, 1)
	ok = _check(Input.is_action_pressed("ollie"), "Second finger must hold ollie while steering") and ok
	# Pause button uses real GUI routing; no manufactured player state.
	_finger("PauseButton", true, 2)
	_finger("PauseButton", false, 2)
	_touch._process(0.0)
	ok = _check(_tree.paused and not _touch.is_overlay_active(), "Touch pause must hide gameplay controls") and ok
	_finger("Steering", false, 0)
	_finger("TrickButton", false, 1)
	ok = _check(not Input.is_action_pressed("stick_right") and not Input.is_action_pressed("ollie"), "Pausing must cancel held virtual actions before resume") and ok
	_pause.close_pause()
	_touch._process(0.0)
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	ok = _check(Input.get_action_strength("stick_right") > 0.5, "Fresh touch must work after resume") and ok
	_finger("Steering", false)
	_teardown()
	return ok


func touch_restores_after_gamepad() -> bool:
	_setup()
	# Advance only the activity guard, retaining real event routing.
	_touch._joypad_hide_armed_msec = 0
	_pad(true)
	var ok := _check(not _touch.is_overlay_active(), "Controller input must hide touch controls")
	_pad(false)
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	ok = _check(_touch.is_overlay_active() and Input.get_action_strength("stick_right") > 0.5, "Deliberate touch must restore controls after gamepad use") and ok
	_finger("Steering", false)
	_teardown()
	return ok


func cancel_preserves_physical_input() -> bool:
	_setup()
	_key(true)
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	_finger("Steering", false)
	var ok := _check(Input.is_action_pressed("move_right"), "Touch release must preserve held keyboard action on the same axis")
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	_finger("TrickButton", true, 1)
	_touch._joypad_hide_armed_msec = 0
	_pad(true)
	ok = _check(Input.is_action_pressed("ollie") and Input.is_action_pressed("move_right"), "Gamepad takeover must retain both physical holds when cancelling touch steering and ollie") and ok
	_key(false)
	_pad(false)
	_finger("Steering", false, 0)
	_finger("TrickButton", false, 1)
	ok = _check(not Input.is_action_pressed("ollie") and not Input.is_action_pressed("move_right"), "Final physical releases must leave actions neutral") and ok
	_teardown()
	return ok


func focus_and_visibility_cancel() -> bool:
	_setup()
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	var ok := _check(not Input.is_action_pressed("stick_right"), "Focus loss must release touch movement")
	_finger("Steering", true, 1, Vector2(100, 0))
	ok = _check(not Input.is_action_pressed("stick_right"), "Unfocused controls must ignore new touches") and ok
	_finger("Steering", false, 1)
	_finger("Steering", false, 0)
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_finger("TrickButton", true)
	_touch.hide()
	ok = _check(not Input.is_action_pressed("ollie"), "Hiding overlay must cancel virtual ollie") and ok
	_finger("TrickButton", false)
	_teardown()
	return ok


func teardown_releases_owned_actions() -> bool:
	_setup()
	_key(true)
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	_finger("TrickButton", true, 2)
	var held := Input.is_action_pressed("ollie") and Input.is_action_pressed("stick_right")
	_host.remove_child(_touch)
	_touch.free()
	var ok := _check(held and Input.is_action_pressed("move_right") and not Input.is_action_pressed("ollie")
			and not Input.is_action_pressed("stick_right"), "Exiting clears both thumbs and retains physical input")
	_key(false)
	_teardown()
	return ok


func trick_buttons_accept_independent_holds() -> bool:
	_setup()
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	_finger("TrickButton", true, 2)
	_finger("UpperRight", true, 1)
	var ok := _check(Input.is_action_pressed("stick_right") and not Input.is_action_pressed("transfer")
			and Input.is_action_pressed("ollie"), "An extra finger never triggers transfer")
	_finger("UpperRight", false, 1)
	_finger("TrickButton", false, 2, Vector2.RIGHT * 80)
	ok = _check(_touch.consume_swipe() == TrickRun.Kind.FS_SHOVE and _touch.consume_ollie_release(true)
			and Input.is_action_pressed("stick_right"), "An extra finger cannot cancel a swipe or steering") and ok
	for pair in [[-90, "rotate_left"], [90, "rotate_right"]]:
		_finger("TrickButton", true, 1)
		_drag("TrickButton", 1, Vector2(pair[0], 0))
		ok = _check(not Input.is_action_pressed(pair[1]) and Input.is_action_pressed("stick_right")
			and Input.is_action_pressed("ollie"), "Horizontal drag must preserve charge and steering") and ok
		_finger("TrickButton", false, 1)
		ok = _check(not Input.is_action_pressed("ollie"), "Lift releases charge") and ok
	_finger("Steering", false)
	_teardown()
	return ok


func trick_input_cancels_on_focus_loss() -> bool:
	_setup()
	_finger("TrickButton", true, 0)
	_drag("TrickButton", 0, Vector2(90, 0))
	_finger("Steering", true, 1)
	_drag("Steering", 1, Vector2.RIGHT * 100)
	var ok := _check(Input.is_action_pressed("ollie") and Input.is_action_pressed("stick_right"),
		"Both thumbs must engage before focus loss")
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	ok = _check(not Input.is_action_pressed("ollie") and not Input.is_action_pressed("stick_right")
			and not _touch.consume_ollie_release(true), "Focus loss cancels both holds without a pop") and ok
	_finger("TrickButton", false, 0)
	_finger("Steering", false, 1)
	_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_finger("TrickButton", true, 0)
	ok = _check(Input.is_action_pressed("ollie"), "A fresh touch must work after focus returns") and ok
	_finger("TrickButton", false, 0)
	_teardown()
	return ok


func swipe_from_ollie() -> bool:
	_setup()
	_finger("Steering", true, 0)
	_drag("Steering", 0, Vector2(100, 0))
	_finger("TrickButton", true, 1)
	_drag("TrickButton", 1, Vector2(45, 10))
	_drag("UpperRight", 1, Vector2(0, 50))
	var ok := _check(Input.is_action_pressed("ollie") and not Input.is_action_pressed("transfer"),
			"Grazing the rim must preserve the charge")
	_drag("UpperRight", 1)
	ok = _check(Input.is_action_pressed("ollie") and not Input.is_action_pressed("transfer")
			and Input.is_action_pressed("stick_right"), "A long swipe keeps the Ollie touch") and ok
	_finger("UpperRight", false, 1)
	ok = _check(not Input.is_action_pressed("ollie") and _touch.consume_swipe() == TrickRun.Kind.KICKFLIP,
			"Swiping up from a charge selects a kickflip") and ok
	_finger("TrickButton", true, 1)
	_finger("TrickButton", false, 1, Vector2(23, 23))
	ok = _check(_touch.consume_swipe() == TrickRun.NONE, "Drift stays a plain ollie") and ok
	var expected := [TrickRun.Kind.FS_SHOVE, TrickRun.Kind.INWARD_HEEL, TrickRun.Kind.HEELFLIP,
		TrickRun.Kind.LASER_FLIP, TrickRun.Kind.POP_SHUV, TrickRun.Kind.TRE_FLIP,
		TrickRun.Kind.KICKFLIP, TrickRun.Kind.HARDFLIP]
	for i in 8:
		var origin := Vector2(28, 19)
		_finger("TrickButton", true, 1, origin)
		var axis := Vector2.UP.rotated(i * TAU / 8.0 + 0.2)
		_finger("TrickButton", false, 1, origin + axis * 65)
		ok = _check(_touch.consume_swipe() == expected[(i + 6) % 8], "Swipe sector %d" % i) and ok
	_finger("Steering", false)
	_teardown()
	return ok


func stance_directions() -> bool:
	_setup()
	var player = load("res://scripts/player.gd").new()
	player._sim = PlayerSim.new()
	player._sim.state = SimState.new()
	_touch._player = player
	var saved: bool = GameSession.skater_look.goofy
	var ok := true
	var flips := ["Frontside shove-it", "Inward heel", "Heelflip", "Laser flip", "Pop shuv-it", "360 flip", "Kickflip", "Hardflip"]
	var grabs := ["Nosegrab", "Shifty mute", "Indy", "One-foot tailgrab", "Tailgrab", "Crossbone", "Method", "Benihana"]
	for goofy in [false, true]:
		GameSession.skater_look.choices.Stance = int(goofy)
		for riding_switch in [false, true]:
			player._riding_switch = riding_switch
			for left in [false, true]:
				player._sim.state.mode = SimState.Mode.GROUNDED
				player._sim.state.spin_takeoff_facing = "l" if left else "r"
				player._sim.state.facing = player._sim.state.spin_takeoff_facing
				for i in 8:
					player._sim.state.mode = SimState.Mode.GROUNDED
					player._sim.state.facing = player._sim.state.spin_takeoff_facing
					var direction := Vector2.UP.rotated(i * PI / 4)
					var index := (i + (2 if left else 6)) % 8
					if goofy != riding_switch:
						index = (8 - index) % 8
					ok = _check(player.trick_axis(index).is_equal_approx(direction), "Hint direction %d" % i) and ok
					for air in [false, true]:
						player._sim.state.mode = SimState.Mode.AIRBORNE if air else SimState.Mode.GROUNDED
						player._sim.state.facing = ("l" if left else "r") if not air else ("r" if left else "l")
						_finger("TrickButton", true, 1)
						_finger("TrickButton", false, 1, direction * 75)
						var flip := _touch.consume_swipe()
						var grab := _touch.consume_grab()
						if air:
							ok = _check(flip == TrickRun.NONE and grab >= 0 and TrickRun.GRAB_NAMES[grab] == grabs[index], "Air direction %d" % i) and ok
						else:
							ok = _check(grab == TrickRun.NONE and flip >= 0 and TrickRun.NAMES[flip] == flips[index], "Launch direction %d" % i) and ok
	GameSession.skater_look.choices.Stance = int(saved)
	_touch._player = null
	player.free()
	_teardown()
	return ok


func slide_ignores_extra_finger() -> bool:
	_setup()
	_finger("TrickButton", true, 1)
	_drag("TrickButton", 1, Vector2(-90, 0))
	var ok := _check(Input.is_action_pressed("ollie") and not Input.is_action_pressed("rotate_left"),
			"A swipe must not spin the skater")
	_finger("UpperRight", true, 2)
	_drag("UpperRight", 1)
	_finger("UpperRight", false, 1)
	ok = _check(not Input.is_action_pressed("transfer") and not Input.is_action_pressed("ollie")
			and _touch.consume_swipe() == TrickRun.Kind.KICKFLIP,
			"The first finger still controls the swipe") and ok
	_finger("UpperRight", false, 2)
	_teardown()
	return ok


func steering_keeps_first_finger() -> bool:
	_setup()
	_finger("Steering", true, 0, Vector2(0, 55))
	_drag("Steering", 0, Vector2(100, 55))
	_finger("Steering", true, 1, Vector2(-100, 0))
	_finger("Steering", false, 1)
	var ok := _check(Input.get_action_strength("stick_right") > 0.5 and not Input.is_action_pressed("move_up"),
			"Keep a straight line despite slight drift or another finger")
	_drag("Steering", 0, Vector2(90, -90))
	ok = _check(Input.is_action_pressed("stick_right") and Input.is_action_pressed("move_up"),
			"Deliberate diagonal steering must still work") and ok
	_drag("Steering", 0)
	ok = _check(Input.get_axis("stick_left", "stick_right") == 0 and Input.is_action_pressed("move_up"),
			"A centered drag retains depth relative to the initial contact") and ok
	_drag("Steering", 0, Vector2(-100, 55))
	ok = _check(Input.is_action_pressed("stick_left") and not Input.is_action_pressed("move_up"),
			"Crossing the origin reverses steering without lifting") and ok
	_finger("Steering", false, 0)
	_teardown()
	return ok


func lift_preserves_charge() -> bool:
	_setup()
	var ok := true
	for same_tick in [false, true]:
		_finger("TrickButton", true)
		_finger("TrickButton", false)
		ok = _check(_touch.consume_ollie_release(same_tick), "Lift must pop on the first sample") and ok
		ok = _check(not _touch.consume_ollie_release(not same_tick), "One contact must pop once") and ok
		_finger("TrickButton", true)
		_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		ok = _check(not _touch.consume_ollie_release(same_tick), "Canceled charge must not pop") and ok
		ok = _check(not _touch.consume_ollie_release(not same_tick), "Canceled lift must stay canceled") and ok
		_touch.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	ok = _check(_touch.consume_ollie_release(true), "Physical button still releases normally") and ok
	_teardown()
	return ok


func rear_touch_angle() -> bool:
	var preview := GameSession.rear_preview
	var selected := GameSession.rear_selected
	var path := GameSession.pending_level_path
	GameSession.rear_preview = true
	GameSession.rear_selected = true
	GameSession.pending_level_path = GameSession.YARD_LEVEL
	_setup()
	_finger("Steering", true, 0)
	var ok := true
	for drag in [Vector2(30, 0), Vector2(82, -156), Vector2(-144, 52), Vector2.ZERO]:
		_drag("Steering", 0, drag)
		var axis := Vector2(Input.get_axis("stick_left", "stick_right"), Input.get_axis("move_up", "move_down"))
		var expected: Vector2 = (drag / UiChrome.touch_size(_tree.root, 54)).limit_length()
		ok = _check(axis.is_equal_approx(expected), "Rear stick must retain angle and analog strength") and ok
	_finger("Steering", false, 0)
	_teardown()
	GameSession.pending_level_path = path
	GameSession.rear_preview = preview
	GameSession.rear_selected = selected
	return ok


func second_controller_steers_and_ollies() -> bool:
	_setup()
	var ok := true
	for pair in [[JOY_AXIS_LEFT_X, -1.0, "stick_left"], [JOY_AXIS_LEFT_X, 1.0, "stick_right"],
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
	var inside := UiChrome.safe_rect(canvas, screen, Rect2(180, 0, 2760, 1400))
	var notch := UiChrome.safe_rect(canvas, screen, Rect2(320, 0, 2480, 1440))
	var unavailable := UiChrome.safe_rect(canvas, screen, Rect2())
	return _check(inside == Rect2(0, 0, 1280, 700) and notch == Rect2(20, 0, 1240, 720)
			and unavailable == canvas, "Only insets overlapping the game move touch controls")


func floating_halves() -> bool:
	_setup()
	var pad := _touch._root
	var ok := _check(not pad.trick.visible and not pad.steering.visible,
			"Idle gameplay has no thumb markers")
	for point in [Vector2(2, 333), Vector2(625, 53), Vector2(400, 707)]:
		var other: Vector2 = Vector2(1280, 720) - point
		_finger("Steering", true, 0, point - _point("Steering"))
		_finger("TrickButton", true, 1, other - _point("TrickButton"))
		ok = _check(pad.steering.visible and pad.trick.visible and pad.direction == Vector2.ZERO
			and pad.get_global_rect().encloses(pad.steering.get_global_rect())
			and pad.get_global_rect().encloses(pad.trick.get_global_rect()) and Input.is_action_pressed("ollie"),
			"Edge contacts start neutral with both markers inside the safe area") and ok
		_drag("Steering", 0, Vector2(900, point.y) - _point("Steering"))
		_drag("TrickButton", 1, Vector2(200, other.y) - _point("TrickButton"))
		ok = _check(Input.is_action_pressed("stick_right") and _touch.aimed_trick() == TrickRun.Kind.POP_SHUV,
			"Crossing halves must retain independent ownership") and ok
		_finger("TrickButton", false, 1, Vector2(200, other.y) - _point("TrickButton"))
		_finger("Steering", false)
		ok = _check(not pad.trick.visible and not pad.steering.visible and pad.direction == Vector2.ZERO
			and _touch.consume_swipe() == TrickRun.Kind.POP_SHUV, "Lifts clear only the active contacts") and ok
	_teardown()
	return ok
