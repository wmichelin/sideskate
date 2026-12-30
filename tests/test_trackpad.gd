extends RefCounted
## Inject AppKit's screen-oriented points at the scene boundary. WASD still
## travels through Godot's actual keyboard mappings, including on CI.

const DT := SimTolerances.FIXED_DT
const ORIGIN := Vector2(70, 65) # Over a button if misread as a screen position.
var _f := PlayerRuntimeFixture.new()
var _touch: TouchControls


func cases() -> Array:
	return ["steer_and_spin", "eight_directions", "lift_then_grab", "interruptions",
			"independent_holds", "buffered_retouch", "quick_lines"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _play(check: Callable, quick := false) -> bool:
	var path := GameSession.pending_level_path
	var pad := GameSession._active_pad
	var trackpad := GameSession.using_trackpad
	var look := GameSession.skater_look
	var profile := GameSession.progress
	var accumulated := Input.use_accumulated_input
	var mobile: Variant = PlatformCaps.mobile_os_override
	PlatformCaps.mobile_os_override = false
	GameSession.skater_look = SkaterLook.new()
	GameSession.progress = ParkProgress.new("")
	GameSession.pending_level_path = BridgeTrial.COURSE if quick else GameSession.YARD_LEVEL
	Input.use_accumulated_input = false
	var ok := _f.setup(BridgeTrial.COURSE if quick else "res://tests/levels/runtime/flat.ssk")
	if ok:
		_f.player.completed_tick.disconnect(_f.main.get_node("SkateAudio").observe_tick)
		_touch = _f.main.get_node("TouchControls")
		ok = check.call()
		for code in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE]:
			_key(code, false)
		_f.tree.paused = false
		_f.main.free()
		ok = ok and not Input.is_action_pressed("ollie")
	_f.teardown()
	Input.use_accumulated_input = accumulated
	GameSession.pending_level_path = path
	GameSession._active_pad = pad
	GameSession.using_trackpad = trackpad
	GameSession.skater_look = look
	GameSession.progress = profile
	PlatformCaps.mobile_os_override = mobile
	return ok


func _contact(phase: StringName, offset := Vector2.ZERO) -> void:
	_f.main._trackpad_input(phase, ORIGIN + offset)
	Input.flush_buffered_events()


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _step(ticks := 1) -> void:
	for i in ticks:
		_f.player._physics_process(DT)
		if _f.player.bridge == null:
			_touch._physics_process(DT)


func steer_and_spin() -> bool:
	return _play(_steer_and_spin)


func _steer_and_spin() -> bool:
	var sim := _f.sim
	_contact(&"begin")
	_key(KEY_D, true)
	_key(KEY_W, true)
	_step(6)
	_key(KEY_W, false)
	if sim.last_wish != Vector2.ONE or sim.ollie_charge <= 0 or _touch.visible or not GameSession.using_trackpad:
		return false
	_step(10)
	_contact(&"move", Vector2.UP * 48)
	var hud := _f.main.get_node("TrickHud")
	hud._physics_process(DT)
	if not hud._keys.visible or "↑" not in hud._keys._names[0].text or "Kickflip ready" not in hud._keys._hint.text:
		return false
	_contact(&"end", Vector2.UP * 45)
	_key(KEY_S, true)
	_touch._process(0.0) # A hidden mobile overlay must not erase a queued lift.
	_key(KEY_S, false)
	_step(2)
	if not sim.state.is_airborne() or sim.tricks.active != TrickRun.Kind.KICKFLIP or sim.state.spin_yaw >= 0:
		return false
	_key(KEY_D, false)
	var yaw := sim.state.spin_yaw
	var speed := sim.state.velocity.x
	_step(2)
	if sim.state.spin_yaw != yaw:
		return false
	for key in [KEY_A, KEY_W, KEY_S]:
		yaw = sim.state.spin_yaw
		_key(key, true)
		_step()
		_key(key, false)
		if signf(sim.state.spin_yaw - yaw) != (-1.0 if key == KEY_S else 1.0) or sim.state.velocity.x != speed:
			return false
	return true


func eight_directions() -> bool:
	return _play(_directions)


func _directions() -> bool:
	for rear in [false, true]:
		var preview := GameSession.rear_preview
		var selected := GameSession.rear_selected
		GameSession.rear_preview = rear
		GameSession.rear_selected = rear
		var ok := true
		for goofy in [false, true]:
			GameSession.skater_look.choices.Stance = int(goofy)
			for i in 8:
				_contact(&"begin")
				_contact(&"end", Vector2.UP.rotated(i * PI / 4) * 48)
				var sector := TrickRun.board_sector(i, goofy, false, rear)
				ok = ok and _touch.consume_swipe() == TrickRun.TOUCH_FLIPS[sector] \
						and _touch.consume_swipe() == TrickRun.NONE and _touch.consume_ollie_release(true)
		GameSession.rear_preview = preview
		GameSession.rear_selected = selected
		if not ok:
			return false
	return true


func lift_then_grab() -> bool:
	return _play(_lift_then_grab)


func _lift_then_grab() -> bool:
	_contact(&"begin")
	_step(16)
	_contact(&"end", Vector2(4, -3))
	_step()
	if not _f.sim.state.is_airborne() or _f.sim.tricks.active != TrickRun.Kind.OLLIE:
		return false
	_contact(&"begin")
	_contact(&"end", Vector2.DOWN * 50)
	_step()
	return _f.sim.tricks.grab == TrickRun.Grab.INDY and not _touch.trick_held()


func interruptions() -> bool:
	return _play(_interruptions)


func _interruptions() -> bool:
	var pause := _f.main.get_node("PauseMenu")
	for reason in ["cancel", "pause", "focus", "queued"]:
		_contact(&"begin")
		_step(8)
		if _f.sim.ollie_charge <= 0.0:
			return false
		_contact(&"move", Vector2.RIGHT * 70)
		if reason == "cancel":
			_contact(&"cancel")
		else:
			if reason == "queued":
				_contact(&"end", Vector2.RIGHT * 70)
			if reason == "focus":
				_f.main.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
				_f.main.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
			else:
				pause.open_pause()
			_contact(&"begin")
			pause.close_pause()
		_contact(&"end", Vector2.RIGHT * 70)
		_step()
		if not _f.sim.state.is_grounded() or _f.sim.ollie_charge != 0.0 or _touch.trick_held():
			return false
	_contact(&"begin") # Scene teardown must release this hold.
	return Input.is_action_pressed("ollie")


func independent_holds() -> bool:
	return _play(_independent_holds)


func _independent_holds() -> bool:
	GameSession.note_trackpad()
	_key(KEY_SPACE, true)
	_step(8)
	_contact(&"begin")
	_contact(&"end", Vector2.LEFT * 70)
	_step()
	return _f.sim.state.is_grounded() and _f.sim.ollie_charge > 0.5 and Input.is_action_pressed("ollie") \
			and not GameSession.using_trackpad


func buffered_retouch() -> bool:
	return _play(_buffered_retouch)


func _buffered_retouch() -> bool:
	Input.use_accumulated_input = true
	_contact(&"begin")
	_step(16)
	# Both callbacks arrive in one batch. The first must retain its flip
	# and the second must own the next gesture, even before the catch.
	_f.main._trackpad_input(&"end", ORIGIN + Vector2.UP * 48)
	_f.main._trackpad_input(&"begin", ORIGIN)
	Input.flush_buffered_events()
	_step()
	var run := _f.sim.tricks
	var held := _touch.trick_held() and run.active == TrickRun.Kind.KICKFLIP
	_contact(&"end", Vector2.DOWN * 48)
	_step()
	if not held or _touch.trick_held() or run.pending_grab != TrickRun.Grab.INDY:
		return false
	_step(25)
	return run.last_grab == TrickRun.Grab.INDY


func quick_lines() -> bool:
	return _play(_quick_lines, true)


func _quick_lines() -> bool:
	var hud: BridgeHud = _f.player.bridge
	_step()
	for tick in 273:
		if tick in [0, 154]:
			_contact(&"begin")
		if tick in [96, 189]:
			_contact(&"end", Vector2.UP * (52 if tick == 96 else -52))
		_step()
	return hud.trial.finished and hud.trial.marks == BridgeTrial.ALL and hud.trial.mixed and hud.trial.bank > 0
