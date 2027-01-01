extends RefCounted
## Exercise the actual scene and input path without writing to the installed profile.

const DT := SimTolerances.FIXED_DT


func run() -> bool:
	var profile := GameSession.progress
	var look := GameSession.skater_look
	var previous := GameSession.pending_level_path
	var timed := GameSession.timed_run
	var active_pad := GameSession._active_pad
	var goals := GameSession.quick_line_goal
	GameSession.quick_line_goal = false
	GameSession.progress = ParkProgress.new("")
	GameSession.skater_look = SkaterLook.new()
	GameSession.pending_level_path = BridgeTrial.COURSE
	GameSession.timed_run = false
	var fixture := PlayerRuntimeFixture.new()
	var ok := fixture.setup(BridgeTrial.COURSE) and _exercise(fixture)
	fixture.teardown()
	ok = ok and _course(BridgeTrial.SPLIT, false, [96, 175], BridgeTrial.STREET | BridgeTrial.MIX)
	ok = ok and _course(BridgeTrial.SPLIT, false, [96, 194], BridgeTrial.BOTH | BridgeTrial.MIX)
	ok = ok and _course(BridgeTrial.RELAY, true, [86, 170, 254], BridgeTrial.PAIR | BridgeTrial.TRIPLE)
	GameSession.quick_line_goal = goals
	GameSession.progress = profile
	GameSession.skater_look = look
	GameSession.pending_level_path = previous
	GameSession.timed_run = timed
	GameSession._active_pad = active_pad
	return ok


# Exercise the compact controls using the physical safe rectangles from both
# landscape device families, plus the default Web canvas. A centered 16:9
# layer on the iPad would put the timing prompt across the skater's feet.
func _screen_edges(hud: BridgeHud) -> bool:
	# Neon Split with a mixed exit. Rounding each glyph at the smaller size
	# can leave the last letter of the handoff outside the recap.
	var caption := "MIX ×7   /   Slappy  +  Kickflip  +  50-50  +  Heelflip  +  50-50  +  Laser flip"
	for text in [caption, caption.replace("  +  ", " + ")]:
		var fitted := hud._label_size(text, 746, 21, hud.BOLD)
		if fitted < 15 or hud.BOLD.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fitted).x > 746:
			return false
	for safe: Rect2 in [Rect2(0, 0, 1280, 720), Rect2(0, 0, 1280, 941), Rect2(111, 0, 1343, 684)]:
		hud._fit(safe)
		var frame := hud.get_transform()
		var clear := Rect2(safe.position + safe.size * Vector2(0.15, 0.15), safe.size * Vector2(0.70, 0.65))
		var buttons: Array[Rect2] = []
		for area: Rect2 in [hud.HOME, hud.RETRY, hud.SOUND, hud.LINE, hud.SCORE, hud.DUEL, hud.NEXT]:
			var hit := frame * hud._button_area(area)
			if not safe.grow(0.1).encloses(hit) or hit.intersects(clear) or hit.size.x < 88 or hit.size.y < 88:
				return false
			for previous in buttons:
				if previous.grow(-0.1).intersects(hit):
					return false
			buttons.append(hit)
		for panel: Rect2 in [hud.GUIDE, hud.RESULT, hud.FLIGHT, hud.HEADER]:
			var at_edge := panel
			at_edge.position.y += -hud._room.y if panel == hud.HEADER else hud._room.y
			var drawn := frame * at_edge
			if not safe.encloses(drawn) or drawn.intersects(clear):
				return false
		# The bottom left belongs to steering once the Duel button disappears.
		hud._touch = true
		hud._pointer(4, true, false, frame.affine_inverse() * safe.get_center())
		var thumb := frame.affine_inverse() * Vector2(safe.position.x + 76, safe.end.y - 64)
		hud._pointer(5, true, false, thumb)
		if hud._steering_finger != 5 or hud._finger != 4 or hud._movement() != Vector2.ZERO:
			return false
		hud.interrupt()
	hud._layout()
	return true


func _push_forward(hud: BridgeHud) -> void:
	var start := Vector2(330, 375)
	hud._pointer(2, true, false, start)
	_steer(hud, Vector2.UP)


func _steer(hud: BridgeHud, direction: Vector2) -> void:
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.position = hud.get_transform() * (Vector2(330, 375) + direction * 140)
	hud._input(drag)


func _exercise(fixture: PlayerRuntimeFixture) -> bool:
	var player: Node = fixture.player
	# This synchronous fixture has no audio thread advances between ticks.
	# The separate native audio story observes playback in real time.
	player.completed_tick.disconnect(fixture.main.get_node("SkateAudio").observe_tick)
	var hud: BridgeHud = player.bridge
	var effects := fixture.main.get_node("TrickEffects")
	if hud == null or fixture.main.get_node("TouchControls").visible:
		return false
	player._physics_process(DT)
	if not _screen_edges(hud):
		return false
	var start := Vector2(900, 460)
	hud._pointer(1, true, false, start)
	hud._aim(start + Vector2.RIGHT * 98)
	hud._aim(start)
	if hud._selected != TrickRun.Kind.HEELFLIP:
		return false
	hud._pointer(1, false, true, start)
	player._physics_process(DT)
	if hud._held or hud._release or hud.trial.started:
		return false
	GameSession.skater_look.choices.Stance = 1
	hud._pointer(1, true, false, start)
	hud._aim(start + Vector2.RIGHT * 98)
	if hud._selected != TrickRun.Kind.KICKFLIP:
		return false
	hud._pointer(1, false, true, start)
	GameSession.skater_look.choices.Stance = 0
	player._physics_process(DT)
	for tick in 273:
		if tick == 0 or tick == 154:
			hud._pointer(1, true, false, start)
		if tick == 96 or tick == 189:
			hud._pointer(1, false, false, start + Vector2(0, -120 if tick == 96 else 120))
		player._physics_process(DT)
		effects._physics_process(DT)
	if not hud.trial.finished or hud.trial.marks != BridgeTrial.ALL or hud.trial.bank <= 0:
		return false
	var best := hud.trial.bank
	if GameSession.progress.bridge_record() != {"best": best, "marks": 0}:
		return false
	if effects._remaining != 0.0 or effects._speed_direction != 0.0:
		return false
	var original := player.get_sim() as PlayerSim
	hud._pointer(1, true, false, start)
	player._physics_process(DT)
	if player.get_sim() == original or player.get_sim().state.tick != 1:
		return false
	hud._touch = true
	_push_forward(hud)
	if not hud._held or hud._finger != 1 or hud._steering_finger != 2:
		return false
	for tick in range(1, 260):
		# Add a real 180 to beat the earlier unspun line. Straight carving
		# and the assisted line can otherwise give identical scores.
		if tick == 97 or tick == 121:
			_steer(hud, Vector2.RIGHT if tick == 97 else Vector2.UP)
		if tick == 96:
			hud._pointer(1, false, false, start + Vector2.UP * 120)
		if tick == 154:
			hud._pointer(1, true, false, start)
		if tick == 189:
			hud._pointer(1, false, false, start + Vector2.DOWN * 120)
		player._physics_process(DT)
	if not hud.trial.finished or hud.trial.bank <= best:
		return false
	hud._pointer(2, false, false, Vector2(350, 440))
	best = hud.trial.bank
	hud._pointer(2, true, false, BridgeHud.LINE.get_center())
	player._physics_process(DT)
	if hud._held or hud.trial.started or not hud._line or hud._show_curb():
		return false
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	for tick in 260:
		if tick == 0 or tick == 96:
			pad.pressed = tick == 0
			hud._pad_input(pad)
		player._physics_process(DT)
	if not hud.trial.finished or GameSession.progress.bridge_record() != {
		"best": best, "marks": BridgeTrial.LINK | BridgeTrial.FLIP_IN,
	}:
		return false
	# Losing focus between jumps must not skate the rest of the line for us.
	hud._pointer(1, true, false, start)
	for tick in 96:
		player._physics_process(DT)
	hud._pointer(1, false, false, start + Vector2.UP * 120)
	player._physics_process(DT)
	if not player.get_sim().state.is_airborne():
		return false
	fixture.main.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	fixture.main.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	player._physics_process(DT)
	if fixture.tree.paused or hud.trial.started or player.get_sim().state.tick != 0:
		return false
	# Bridge consumes button events, so disconnect ownership also has to
	# work when the event never reaches the autoload's _input callback.
	pad.device = 3
	pad.pressed = true
	Input.parse_input_event(pad.duplicate())
	Input.flush_buffered_events()
	player._physics_process(DT)
	var charging := hud._held and hud.trial.started and GameSession.using_gamepad
	# Releasing another controller's X must not spend the jump.
	var other := pad.duplicate() as InputEventJoypadButton
	other.device = 4
	Input.parse_input_event(other.duplicate())
	other.pressed = false
	Input.parse_input_event(other.duplicate())
	Input.flush_buffered_events()
	Input.joy_connection_changed.emit(4, false)
	charging = charging and hud._held and hud.line_pad == 3 and not hud.reset_pending()
	Input.joy_connection_changed.emit(3, false)
	pad.pressed = false
	Input.parse_input_event(pad.duplicate())
	Input.flush_buffered_events()
	player._physics_process(DT)
	if not charging or hud.trial.started or hud._held or hud._pad or GameSession.using_gamepad:
		return false
	# Overshoot the takeoff with the first finger still down.
	hud._pointer(1, true, false, start)
	for tick in 135:
		player._physics_process(DT)
	if not hud.trial.finished or QuickLineTips.miss_detail(hud.trial) != "No jump from the curb":
		return false
	fixture.main.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	fixture.main.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	player._physics_process(DT)
	if not hud.trial.finished or hud._held or hud.reset_pending():
		return false
	hud._pointer(1, true, false, start)
	for tick in 135:
		player._physics_process(DT)
	if not hud.trial.finished or not hud._held:
		return false
	hud._pointer(1, false, false, start)
	hud._pointer(1, true, false, start)
	player._physics_process(DT)
	if fixture.player.get_sim().state.tick != 1 or not hud._held or hud._release:
		return false
	hud._pointer(2, true, false, BridgeHud.RETRY.get_center())
	hud._pointer(1, false, false, start)
	player._physics_process(DT)
	return not hud.trial.started and fixture.player.get_sim().state.tick == 0 \
			and _controller_ownership(player) and _fast_releases(player) and _curb_entry(player) and _curb_recharge(player)


# Earning Pit Crew shows an optional early band in Score. The opening
# flip lands on the curb, then a different flip on the rail earns Mix.
func _curb_entry(player: Node) -> bool:
	var hud: BridgeHud = player.bridge
	hud._pointer(8, true, false, BridgeHud.SCORE.get_center())
	player._physics_process(DT)
	if not hud._show_curb() or hud._line:
		return false
	var hand := Vector2(900, 460)
	for tick in 300:
		if tick in [0, 51, 151]:
			hud._pointer(1, true, false, hand)
		if tick == 6:
			_push_forward(hud)
		if tick in [50, 145]:
			_steer(hud, Vector2.UP)
		if tick in [23, 97, 205]:
			_steer(hud, Vector2.RIGHT)
		if tick in [22, 96, 204]:
			if tick == 22:
				var dx := hud._where - hud.trial.start
				if dx < QuickLineView.CURB_FROM or dx > QuickLineView.CURB_TO:
					return false
			var direction := Vector2.RIGHT if tick == 96 else Vector2.LEFT
			hud._pointer(1, false, false, hand + direction * 100)
		player._physics_process(DT)
		if tick == 80 and (hud.trial.first_flip != TrickRun.Kind.KICKFLIP or hud.trial.mixed):
			return false
		if tick == 160 and (not hud.trial.mixed or not hud.trial.caught):
			return false
		if hud.trial.finished:
			break
	hud._pointer(2, false, false, Vector2(470, 375))
	return hud.trial.bank > 20000 and not hud.trial.repeated_grind() and hud.trial.marks == BridgeTrial.ALL \
			and GameSession.progress.bridge_record().best == hud.trial.bank


# Start the second hold after landing instead of buffering it in the air.
# The skater reaches gold two ticks before the next jump is fully charged.
func _curb_recharge(player: Node) -> bool:
	var hud: BridgeHud = player.bridge
	var hand := Vector2(900, 460)
	for lift in [89, 91]:
		for tick in 300:
			if tick in [0, 76, 150]:
				hud._pointer(1, true, false, hand)
			if tick in [21, lift, 199]:
				if tick == lift:
					var gap := hud.trial.edge - hud._where
					if gap > BridgeTrial.WINDOW or gap <= 0 or hud._gold_ready(true) != (lift == 91):
						return false
				var direction := Vector2.DOWN if tick == lift else Vector2.UP
				hud._pointer(1, false, false, hand + direction * 100)
			player._physics_process(DT)
			if tick == 72 and (hud.trial.takeoff >= 0 or hud._held or hud._gold_ready(true)):
				return false
			if hud.trial.finished:
				break
		if not hud.trial.finished:
			return false
		if lift == 89:
			var hint := QuickLineTips.hint(hud.trial, true, false, false, 0)
			if hud.trial.bank or not hint.contains("Hold again before landing"):
				return false
			if QuickLineTips.miss_detail(hud.trial) != "Gold timing   /   87% charge":
				return false
		elif not hud.trial.caught or not hud.trial.mixed or hud.trial.bank <= 0:
			return false
	return true


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event.duplicate())
	Input.flush_buffered_events()


# A second controller must not spin the skater or take over between jumps.
func _controller_ownership(player: Node) -> bool:
	var hud: BridgeHud = player.bridge
	var button := InputEventJoypadButton.new()
	button.device = 2
	button.button_index = JOY_BUTTON_X
	var other := InputEventJoypadMotion.new()
	other.device = 3
	other.axis = JOY_AXIS_LEFT_X
	hud._pointer(1, true, false, Vector2(900, 460))
	player._physics_process(DT)
	other.axis_value = 1.0
	_send(other)
	Input.joy_connection_changed.emit(3, false)
	other.axis_value = 0.0
	_send(other)
	player._physics_process(DT)
	if not hud._held or player.get_sim().state.tick != 2:
		return false
	hud._pointer(1, false, true, Vector2(900, 460))
	player._physics_process(DT)
	for attempt in 2:
		for tick in 265:
			if tick in [0, 96]:
				button.pressed = tick == 0
				_send(button)
			if tick == 101:
				other.axis_value = 1.0
				_send(other)
			if attempt == 0 and tick == 112:
				Input.joy_connection_changed.emit(2, false)
			player._physics_process(DT)
			if attempt == 0 and tick == 112:
				break
		other.axis_value = 0.0
		_send(other)
		if attempt == 0 and (hud.trial.started or player.get_sim().state.tick != 0):
			print("Lost the active controller between jumps")
			return false
	return hud.trial.finished and hud.trial.names == ["Slappy", "Kickflip", "Grind"]


# Both releases and the exact second flip must survive a new press between
# physics ticks. Holding a modifier while lifting must still release that key.
func _fast_releases(player: Node) -> bool:
	var hud: BridgeHud = player.bridge
	for pad in [false, true]:
		var first: InputEvent
		var second: InputEvent
		if pad:
			first = InputEventJoypadButton.new()
			first.button_index = JOY_BUTTON_X
			second = InputEventJoypadButton.new()
			second.button_index = JOY_BUTTON_Y
		else:
			first = InputEventKey.new()
			first.physical_keycode = KEY_1
			second = InputEventKey.new()
			second.physical_keycode = KEY_2
		for tick in 270:
			if tick in [0, 96]:
				first.pressed = tick == 0
				hud._input(first)
			if tick in [96, 189]:
				second.pressed = tick == 96
				if not pad:
					second.alt_pressed = tick == 189
				hud._input(second)
			player._physics_process(DT)
		if hud._held or hud.trial.names != ["Slappy", "Kickflip", "Grind", "Heelflip"]:
			print("Lost a quick release ", pad, " ", hud.trial.names)
			return false
	# On a rematch the second thumb can arrive before the first physics tick.
	hud._touch = true
	var hand := Vector2(900, 460)
	hud._pointer(1, true, false, hand)
	_push_forward(hud)
	for tick in 270:
		if tick == 96:
			hud._pointer(1, false, false, hand + Vector2.LEFT * 100)
			hud._pointer(1, true, false, hand)
			hud._aim(hand + Vector2.RIGHT * 100)
		if tick == 97:
			_steer(hud, Vector2.RIGHT)
		if tick == 189:
			hud._pointer(1, false, false, hand)
		player._physics_process(DT)
	return hud.trial.finished and hud.trial.names == ["Slappy", "Kickflip", "180°", "Boardslide", "Heelflip", "360°"]


func _course(path: String, goals: bool, releases: Array, expected_marks: int) -> bool:
	GameSession.quick_line_goal = goals
	GameSession.pending_level_path = path
	var fixture := PlayerRuntimeFixture.new()
	var ok := fixture.setup(path)
	if ok:
		ok = _skate(fixture, path, goals, releases, expected_marks)
	if ok and goals and path == BridgeTrial.RELAY:
		ok = _relay_spins(fixture.player)
	fixture.teardown()
	return ok


func _skate(fixture: PlayerRuntimeFixture, path: String, goals: bool, releases: Array, expected: int) -> bool:
	var player: Node = fixture.player
	player.completed_tick.disconnect(fixture.main.get_node("SkateAudio").observe_tick)
	var hud: BridgeHud = player.bridge
	if hud == null or hud._line != goals or fixture.main.get_node("TouchControls").visible:
		return false
	player._physics_process(DT)
	var point := Vector2(860, 405)
	hud._touch = true
	var jump := 0
	for frame in 480:
		if frame == 0 or (jump > 0 and frame == releases[jump - 1] + 28 and jump < releases.size()):
			hud._pointer(2, true, false, point)
		if jump < releases.size() and frame == releases[jump]:
			hud._pointer(2, false, false, point + (Vector2.UP if jump % 2 == 0 else Vector2.DOWN) * 100)
			jump += 1
		player._physics_process(DT)
		if hud.trial.finished:
			break
	var line := hud.trial
	if line.course != path or line.marks != expected or line.bank <= 0 or not hud._between_runs():
		print("Incorrect course result ", path, line.names, line.marks)
		return false
	var saved := GameSession.progress.bridge_record(path)
	if goals:
		return saved.marks == expected and saved.best == 0
	var street := bool(expected & BridgeTrial.STREET)
	# The second exit earns Orbit even if it scores below the other exit.
	return saved.marks == 0 and GameSession.progress.split_best(street) == line.bank and hud._new_board == (not street)


# Use physical inputs here because stick_left/right and move_left/right
# are separate actions. The last relay mark must work on every device.
func _relay_spins(player: Node) -> bool:
	var hud: BridgeHud = player.bridge
	for direction in [JOY_AXIS_LEFT_X, KEY_RIGHT, KEY_A]:
		var spin: InputEvent
		var jump: InputEvent
		if direction == JOY_AXIS_LEFT_X:
			spin = InputEventJoypadMotion.new()
			spin.axis = JOY_AXIS_LEFT_X
			spin.axis_value = -1.0
			jump = InputEventJoypadButton.new()
			jump.button_index = JOY_BUTTON_X
		else:
			spin = InputEventKey.new()
			spin.physical_keycode = direction
			spin.pressed = true
			jump = InputEventKey.new()
			jump.physical_keycode = KEY_1
		var started := false
		for frame in 380:
			# Left steers on flat ground. Begin the spin after takeoff.
			if frame in [87, 111]:
				if spin is InputEventJoypadMotion:
					spin.axis_value = -1.0 if frame == 87 else 0.0
				else:
					spin.pressed = frame == 87
				_send(spin)
			if frame in [0, 86, 118, 170, 202, 254]:
				jump.pressed = frame in [0, 118, 202]
				Input.parse_input_event(jump.duplicate())
				Input.flush_buffered_events()
			player._physics_process(DT)
			if frame == 0:
				started = hud.trial.started and not hud.trial.finished
		if spin is InputEventJoypadMotion:
			spin.axis_value = 0.0
		else:
			spin.pressed = false
		Input.parse_input_event(spin)
		Input.flush_buffered_events()
		if hud._new_board != (direction == JOY_AXIS_LEFT_X):
			return false
		if not started or not hud.trial.finished or hud.trial.marks != BridgeTrial.ALL:
			print("Missing relay spin ", direction, " ", hud.trial.names)
			return false
	return GameSession.progress.bridge_record(BridgeTrial.RELAY).marks == BridgeTrial.ALL
