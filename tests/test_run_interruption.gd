extends RefCounted
## Use real scene routing, pausable player and in-memory profiles.

const DT := SimTolerances.FIXED_DT
const DAY := 20754


func cases() -> Array:
	return ["interrupted_match", "backgrounded_daily", "replay_and_results", "controller_disconnect"]


func run() -> bool:
	for test in cases():
		if not call(test):
			return false
	return true


func interrupted_match() -> bool:
	return _exercise(_check_match, false)


func backgrounded_daily() -> bool:
	return _exercise(_check_daily, true)


func replay_and_results() -> bool:
	return _exercise(_check_playback, true)


func controller_disconnect() -> bool:
	return _exercise(_check_disconnect, false)


func _exercise(check: Callable, daily: bool) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var old_size := tree.root.size
	tree.root.size = Vector2i(1280, 720)
	var previous := GameSession.pending_level_path
	var active_pad := GameSession._active_pad
	var timed := GameSession.timed_run
	var day := GameSession.daily_day
	var spot := GameSession.daily_spot
	var replay := GameSession.daily_replay
	var profile := GameSession.daily_progress
	var accumulated := Input.use_accumulated_input
	var mobile: Variant = PlatformCaps.mobile_os_override
	Input.use_accumulated_input = false
	PlatformCaps.mobile_os_override = true
	GameSession.daily_day = DAY if daily else -1
	GameSession.daily_spot = DailySpots.for_day(DAY) if daily else {}
	GameSession.daily_replay = ""
	GameSession.daily_progress = DailyProgress.new("")
	GameSession.pending_level_path = GameSession.daily_spot.path if daily else GameSession.YARD_LEVEL
	GameSession.timed_run = not daily
	var fixture := PlayerRuntimeFixture.new()
	var ok := fixture.setup(GameSession.pending_level_path)
	if ok:
		# This synchronous fixture advances no real-time audio mix frames.
		fixture.player.completed_tick.disconnect(fixture.main.get_node("SkateAudio").observe_tick)
		ok = check.call(fixture)
		fixture.player.cancel_controls()
	fixture.tree.paused = false
	if is_instance_valid(fixture.main):
		fixture.main.free()
	fixture.teardown()
	tree.root.size = old_size
	Input.use_accumulated_input = accumulated
	PlatformCaps.mobile_os_override = mobile
	GameSession.pending_level_path = previous
	GameSession._active_pad = active_pad
	GameSession.timed_run = timed
	GameSession.daily_day = day
	GameSession.daily_spot = spot
	GameSession.daily_replay = replay
	GameSession.daily_progress = profile
	return ok


func _check_match(f: PlayerRuntimeFixture) -> bool:
	var pause := f.main.get_node("PauseMenu")
	GameSession._loading.show()
	f.main.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	f.main.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	GameSession._loading.hide()
	if f.tree.paused:
		return false
	Input.action_press("move_right")
	Input.action_press("ollie")
	for i in 8:
		f.player._physics_process(DT)
	if f.sim.ollie_charge <= 0.0 or f.sim.last_wish.x == 0.0:
		return false
	# Ordinary Escape intentionally keeps a held keyboard charge.
	pause.open_pause()
	pause.close_pause()
	if not Input.is_action_pressed("ollie"):
		return false
	var before := f.sim.gameplay_hash()
	var ticks := f.sim.trick_match.ticks_left
	for event in [Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT, Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
			Node.NOTIFICATION_APPLICATION_PAUSED, Node.NOTIFICATION_APPLICATION_RESUMED,
			Node.NOTIFICATION_APPLICATION_FOCUS_IN, Node.NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		f.main.propagate_notification(event)
		if not pause.is_open() or f.player.can_process() or f.sim.gameplay_hash() != before:
			return false
	if Input.is_action_pressed("ollie") or Input.is_action_pressed("move_right"):
		return false
	Input.action_press("move_left")
	Input.action_press("ollie")
	pause.close_pause()
	f.player._physics_process(DT)
	return not f.tree.paused and f.sim.trick_match.ticks_left == ticks - 1 and f.sim.state.is_grounded() \
			and f.sim.ollie_charge == 0.0 and f.sim.last_wish == Vector2.ZERO


func _check_daily(f: PlayerRuntimeFixture) -> bool:
	var pause := f.main.get_node("PauseMenu")
	var touch := f.main.get_node("TouchControls") as TouchControls
	var size := f.tree.root.get_visible_rect().size
	var steering := size * Vector2(0.2, 0.55)
	var trick := size * Vector2(0.75, 0.6)
	touch._pointer(0, steering, true, false)
	touch._drag(0, steering + 100 * Vector2.RIGHT)
	touch._pointer(1, trick, true, false)
	touch._drag(1, trick + 80 * Vector2.UP)
	Input.flush_buffered_events()
	f.player._physics_process(DT)
	if f.sim.daily_elapsed != 1 or f.sim.ollie_charge <= 0.0 or f.sim.last_wish.x == 0.0:
		return false
	f.main.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	if f.player.can_process() or not pause.is_open() or touch.is_overlay_active() \
			or Input.is_action_pressed("ollie") or Input.is_action_pressed("stick_right"):
		return false
	f.main.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	if not f.tree.paused or f.sim.daily_elapsed != 1:
		return false
	pause.close_pause()
	touch._process(0.0)
	if not touch.is_overlay_active():
		return false
	# Delayed lifts from the OS must not pay out a pre-interruption swipe.
	touch._pointer(0, steering, false, false)
	touch._pointer(1, trick + 80 * Vector2.UP, false, false)
	f.player._physics_process(DT)
	if f.sim.daily_elapsed != 2 or not f.sim.state.is_grounded() or f.sim.ollie_charge != 0.0 \
			or f.sim.last_wish != Vector2.ZERO:
		return false
	touch._pointer(0, trick, true, false)
	touch._pointer(0, trick + 80 * Vector2.UP, false, false)
	f.player._physics_process(DT)
	return f.sim.daily_elapsed == 3 and f.sim.state.is_airborne()


func _check_playback(f: PlayerRuntimeFixture) -> bool:
	# Record a real jump and replay through an interruption on the way up.
	var run: DailyRun = f.player.daily
	for i in 90:
		f.sim.set_input(Vector2.ZERO, false, false, i < 15, i == 15)
		run.step(f.sim)
		if f.sim.tricks.award > 0:
			break
	var tape := run.bank_replay(f.sim)
	if tape.is_empty():
		return false
	GameSession.daily_replay = tape
	f.player._boot_sim()
	var sim: PlayerSim = f.player.get_sim()
	var pause := f.main.get_node("PauseMenu")
	var hud := f.main.get_node("DailySpotHud")
	for i in 90:
		f.player._physics_process(DT)
		if i == 17:
			f.main.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
			f.main.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
			if not f.tree.paused or sim.daily_elapsed != 18:
				return false
			pause.close_pause()
		if f.player.daily.finished(sim):
			break
	hud._physics_process(DT)
	var focus := f.tree.root.gui_get_focus_owner()
	if f.player.daily.invalid or not f.tree.paused or focus == null:
		return false
	f.main.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	f.main.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	return f.tree.paused and not pause.is_open() and f.tree.root.gui_get_focus_owner() == focus


func _check_disconnect(f: PlayerRuntimeFixture) -> bool:
	var pause := f.main.get_node("PauseMenu")
	var hold := InputEventJoypadButton.new()
	hold.device = 3
	hold.button_index = JOY_BUTTON_A
	hold.pressed = true
	Input.parse_input_event(hold.duplicate())
	Input.flush_buffered_events()
	f.player._physics_process(DT)
	Input.joy_connection_changed.emit(2, false)
	var kept := not f.tree.paused and GameSession.using_gamepad and f.sim.ollie_charge > 0.0
	Input.joy_connection_changed.emit(3, false)
	Input.joy_connection_changed.emit(3, true)
	hold.pressed = false
	Input.parse_input_event(hold.duplicate())
	Input.flush_buffered_events()
	if not kept or not pause.is_open() or GameSession.using_gamepad:
		return false
	pause.close_pause()
	f.player._physics_process(DT)
	if not f.sim.state.is_grounded() or f.sim.ollie_charge > 0.0:
		return false
	# A touch consumed by the overlay changes the active device as well.
	var axis := InputEventJoypadMotion.new()
	axis.device = 3
	axis.axis = JOY_AXIS_LEFT_X
	axis.axis_value = 0.8
	Input.parse_input_event(axis.duplicate())
	Input.flush_buffered_events()
	var steering := GameSession.using_gamepad
	axis.axis_value = 0.0
	Input.parse_input_event(axis.duplicate())
	var finger := InputEventScreenTouch.new()
	finger.position = Vector2(900, 360)
	finger.pressed = true
	Input.parse_input_event(finger.duplicate())
	Input.flush_buffered_events()
	Input.joy_connection_changed.emit(3, false)
	var uninterrupted := not f.tree.paused and not GameSession.using_gamepad and Input.is_action_pressed("ollie")
	finger.pressed = false
	Input.parse_input_event(finger.duplicate())
	Input.flush_buffered_events()
	return steering and uninterrupted
