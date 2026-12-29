extends RefCounted
## Real park, controller actions and the same camera node used during play.

const STEP := SimTolerances.FIXED_DT
var _fixture := PlayerRuntimeFixture.new()


func cases() -> Array:
	return ["mode_scope", "park_picker", "covered_park", "first_medal", "one_push", "carry_line", "carry_jump", "turn_circle", "takeoff_steer",
			"steering_response", "course_correction", "brake_cone", "revert_keeps_steering",
			"brake_and_turn", "stop_and_restart", "ollie_restart", "fence", "board_directions", "shove_directions",
			"switch_flick", "nose_manual", "ollie_and_spin", "chase_turn", "chase_reverse", "chase_jump", "carve_pose", "riding_balance",
			"switch_wallride", "pause_and_switch", "turntable_side_view", "raised_view", "rim_line", "air_out_return"]


func run() -> bool:
	for name in cases():
		if not call(name):
			return false
	return true


func mode_scope() -> bool:
	var preview := GameSession.rear_preview
	var selected := GameSession.rear_selected
	var path := GameSession.pending_level_path
	var day := GameSession.daily_day
	GameSession.rear_preview = true
	GameSession.rear_selected = true
	var ok := true
	for park in GameSession.PARKS + [GameSession.TURNTABLE_LEVEL]:
		GameSession.pending_level_path = park
		ok = ok and GameSession.rear_view
	GameSession.daily_day = 1
	ok = ok and not GameSession.can_change_view
	GameSession.daily_day = -1
	for excluded in [GameSession.RAIL_LEVEL, BridgeTrial.COURSE, ""]:
		GameSession.pending_level_path = excluded
		ok = ok and not GameSession.can_change_view
	GameSession.rear_preview = false
	ok = ok and not GameSession.is_park(GameSession.TURNTABLE_LEVEL)
	GameSession.pending_level_path = GameSession.YARD_LEVEL
	ok = ok and not GameSession.rear_view
	GameSession.pending_level_path = path
	GameSession.rear_preview = preview
	GameSession.rear_selected = selected
	GameSession.daily_day = day
	return ok


func park_picker() -> bool:
	var preview := GameSession.rear_preview
	var selected := GameSession.selected_park
	var ok := true
	for enabled in [false, true]:
		GameSession.rear_preview = enabled
		GameSession.selected_park = GameSession.TURNTABLE_LEVEL
		var picker := ParkPicker.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(picker)
		var first := GameSession.TURNTABLE_LEVEL if enabled else GameSession.ALLEY_LEVEL
		ok = ok and GameSession.selected_park == first and picker._preview.texture != null
		ok = ok and picker._free.visible and picker._skate.text.contains("TRICK MATCH")
		picker._show_grid()
		var tiles := picker._grid.get_children()
		ok = ok and tiles.size() == GameSession.PARKS.size() + int(enabled)
		for i in tiles.size():
			var bounds: Rect2 = tiles[i].get_rect()
			ok = ok and Rect2(Vector2.ZERO, picker.size).encloses(bounds)
			for j in i:
				ok = ok and not bounds.intersects(tiles[j].get_rect())
		picker._pick(int(enabled) + 1)
		ok = ok and GameSession.selected_park == GameSession.YARD_LEVEL
		picker._turn(-1 - int(enabled))
		ok = ok and GameSession.selected_park == first and picker._page.visible
		picker.free()
	GameSession.rear_preview = preview
	GameSession.selected_park = selected
	return ok


func covered_park() -> bool:
	return _play(_covered_park, GameSession.TURNTABLE_LEVEL)


func _covered_park() -> bool:
	var before := _fixture.sim.gameplay_hash()
	GameSession._loading.show()
	Input.action_press("move_up")
	Input.action_press("ollie")
	_step(16)
	var still := _fixture.sim.gameplay_hash() == before
	GameSession._loading.hide()
	_step(1)
	Input.action_release("ollie")
	Input.action_release("move_up")
	return still and _fixture.sim.ollie_charge > 0.0 and _fixture.sim.state.tangent_velocity.length() > 0.0


func first_medal() -> bool:
	return _play(_first_medal, GameSession.TURNTABLE_LEVEL)


func _first_medal() -> bool:
	var hud := _fixture.main.get_node("TrickHud")
	Input.action_press("move_up")
	_step(10)
	Input.action_release("move_up")
	_fixture.player.medals_earned.emit(3)
	hud._physics_process(STEP)
	var label: Label = hud._score
	if not label.visible or not label.text.contains("Bronze + Silver"):
		return false
	var font := label.get_theme_font("font")
	for glyph in label.text.to_upper():
		if not font.has_char(glyph.unicode_at(0)):
			return false
	var medal := label.text
	Input.action_press("ollie")
	_step(2)
	hud._physics_process(STEP)
	var held: bool = hud._charge.size.x > 0.0 and not hud._caption.text.is_empty() and label.text == medal
	Input.action_release("ollie")
	hud._physics_process(2.5)
	return held and label.text != medal


func one_push() -> bool:
	return _play(_push)


func _push() -> bool:
	_step(15)
	if _fixture.sim.state.tangent_velocity != Vector2.ZERO:
		return false
	Input.action_press("move_up")
	_step(3)
	Input.action_release("move_up")
	_step(36)
	return _fixture.sim.state.tangent_velocity.x > 570.0


func carry_line() -> bool:
	return _play(_carry.bind(false))


func carry_jump() -> bool:
	return _play(_carry.bind(true))


func _carry(jump: bool) -> bool:
	var state := _fixture.sim.state
	Input.action_press("move_up")
	_step(23)
	if jump:
		Input.action_press("ollie")
		_step(14)
	Input.action_press("move_right")
	_step(12)
	var launch := state.tangent_velocity
	Input.action_release("move_up")
	Input.action_release("move_right")
	if jump:
		Input.action_release("ollie")
	_step(18)
	var motion := Vector2(state.velocity.x, state.velocity.y) if jump else state.tangent_velocity
	return state.is_airborne() == jump and not state.falling and launch.y < -65.0 \
			and absf(launch.length() - _fixture.sim.max_speed) < 0.1 \
			and launch.distance_to(motion) < 0.1 and state.spin_yaw == 0.0


func turn_circle() -> bool:
	return _play(_circle)


func _circle() -> bool:
	var sim := _fixture.sim
	if not sim.start_recording():
		return false
	Input.action_press("move_up")
	_step(22)
	Input.action_release("move_up")
	Input.action_press("move_right")
	# Measure the circle once the skater has leaned all the way in.
	_step(35)
	var start := sim.state.position
	var ok := sim.state.tangent_velocity.normalized().dot(Vector2.UP) > 0.995
	for direction in [Vector2.LEFT, Vector2.DOWN, Vector2.RIGHT, Vector2.UP]:
		_step(30 if direction.x != 0 else 29)
		var roll := sim.state.tangent_velocity
		ok = ok and not sim.state.falling and roll.normalized().dot(direction) > 0.995
		ok = ok and roll.length() >= 0.79 * sim.max_speed
	Input.action_release("move_right")
	var recording := sim.stop_recording()
	if not ok or sim.state.position.distance_to(start) > 15.0 or recording.get("error", "") != "":
		return false
	var target := PlayerSim.new()
	if not target.setup_from_model(sim.model):
		return false
	var replay := SimTrace.replay(SimSnapshot.decode(SimSnapshot.encode(recording)), target)
	return replay.ok and replay.final_hash == sim.gameplay_hash()


func takeoff_steer() -> bool:
	return _play(_steer_through_pop)


func _steer_through_pop() -> bool:
	var state := _fixture.sim.state
	Input.action_press("move_up")
	Input.action_press("ollie")
	_step(19)
	Input.action_press("move_left")
	_step(11)
	var launch := state.tangent_velocity
	Input.action_release("ollie")
	_step(10)
	var held := state.spin_yaw
	if not state.is_airborne() or held < 1.0 or launch.y < 55.0:
		return false
	Input.action_release("move_left")
	_step(2)
	if not is_equal_approx(state.spin_yaw, held):
		return false
	Input.action_press("move_right")
	_step(4)
	return state.spin_yaw < held - 0.45 and Vector2(state.velocity.x, state.velocity.y).is_equal_approx(launch)


func steering_response() -> bool:
	return _play(_response)


func _response() -> bool:
	var state := _fixture.sim.state
	Input.action_press("move_up")
	_step(22)
	Input.action_release("move_up")
	Input.action_press("stick_right")
	var last := 0.0
	var rate := 0.0
	for i in 6:
		_step(1)
		var angle := -rad_to_deg(state.tangent_velocity.angle())
		if angle - last <= rate or angle - last > 2.0:
			return false
		rate = angle - last
		last = angle
	Input.action_release("stick_right")
	var carry := state.tangent_velocity
	_step(4)
	return last > 4.0 and last < 10.0 and carry.is_equal_approx(state.tangent_velocity) \
			and carry.length() > 675.0


func course_correction() -> bool:
	return _play(_correction)


func _correction() -> bool:
	var state := _fixture.sim.state
	Input.action_press("move_up")
	_step(22)
	Input.action_release("move_up")
	Input.action_press("stick_right")
	_step(7)
	Input.action_release("stick_right")
	Input.action_press("move_up")
	_step(4)
	Input.action_release("move_up")
	Input.action_press("stick_left")
	_step(11)
	# Three straight strokes used to latch a revert and swallow steering.
	return state.tangent_velocity.y > 40.0 and state.spin_yaw == 0.0 and not state.spin_settling


func brake_cone() -> bool:
	return _play(_slant)


func _slant() -> bool:
	Input.action_press("move_up")
	_step(23)
	Input.action_release("move_up")
	Input.action_press("stick_right", 0.90)
	Input.action_press("move_down", 0.45)
	_step(16)
	var roll := _fixture.sim.state.tangent_velocity
	return roll.y < -200.0 and roll.length() > 535.0


func revert_keeps_steering() -> bool:
	return _play(_revert_and_steer)


func _revert_and_steer() -> bool:
	Input.action_press("move_up")
	_step(22)
	Input.action_release("move_up")
	var turns := 0
	for i in 19:
		var direction := Vector2.RIGHT.rotated(PI * i / 18.0)
		Input.action_press("move_up", direction.y)
		Input.action_press("stick_right" if direction.x > 0 else "stick_left", absf(direction.x))
		if i == 9:
			Input.action_release("stick_right")
		_step(1)
		if _fixture.player._steering.turn != 0:
			turns += 1
	Input.action_release("move_up")
	var before := _fixture.sim.state.tangent_velocity
	_step(8)
	return turns == 1 and before.angle_to(_fixture.sim.state.tangent_velocity) > 0.1


func stop_and_restart() -> bool:
	return _play(_stop)


func ollie_restart() -> bool:
	return _play(_restart.bind("ollie"))


func _stop() -> bool:
	return _restart("move_up")


func _restart(action: String) -> bool:
	Input.action_press("move_up")
	Input.action_press("move_right")
	_step(20)
	Input.action_release("move_up")
	Input.action_release("move_right")
	var state := _fixture.sim.state
	var heading := state.tangent_velocity.normalized()
	Input.action_press("move_down")
	_step(37)
	Input.action_release("move_down")
	_step(8)
	if state.tangent_velocity != Vector2.ZERO:
		return false
	Input.action_press(action)
	_step(6)
	return heading.dot(state.tangent_velocity.normalized()) > 0.999


func fence() -> bool:
	return _play(_fence)


func _fence() -> bool:
	Input.action_press("move_up")
	_step(22)
	Input.action_release("move_up")
	Input.action_press("move_right")
	_step(22)
	Input.action_release("move_right")
	var state := _fixture.sim.state
	for i in 60:
		var before := state.tangent_velocity
		_step(1)
		if absf(before.angle_to(state.tangent_velocity)) > deg_to_rad(4.2):
			return false
	return not state.falling and state.position.y > 0.0 and state.position.y < 40.0 \
			and state.tangent_velocity.x > 650.0 and absf(state.tangent_velocity.y) < 0.5


func brake_and_turn() -> bool:
	return _play(_reverse)


func board_directions() -> bool:
	return _play(_arrows)


func _arrows() -> bool:
	_step(1)
	var sim := _fixture.sim
	sim.trick_match = TrickMatch.new(sim.model, 17)
	for left in [true, false]:
		for mirror in [true, false]:
			var wheel := ControlsCatalog.page(ControlsCatalog.Topic.FLIPS, true, mirror, left, true)
			var rails := ControlsCatalog.page(ControlsCatalog.Topic.RAILS, true, mirror, left, true)
			if not rails[2][0].contains("↑ / ↓"):
				return false
			for i in 8:
				var slot := posmod(-i if mirror else i, 8)
				if TrickRun.board_sector(i, mirror, left, true) != slot \
						or TrickRun.screen_sector(slot, mirror, left, true) != i:
					return false
				var name: String = TrickRun.NAMES[TrickRun.TOUCH_FLIPS[slot]]
				sim.trick_match.calls[0] = name
				if not wheel[i][1].begins_with(name + "  /  ") \
						or TrickHints.current(sim, mirror, left, false, true) != "Swipe " + TrickRun.DIRECTIONS[i]:
					return false
	var player = _fixture.player
	var touch := _fixture.main.get_node("TouchControls") as TouchControls
	touch._root.set_sector(0)
	if touch.aimed_grab() != TrickRun.Grab.NOSEGRAB or player.trick_axis(0) != Vector2.UP:
		return false
	Input.action_press("move_up")
	_step(12)
	Input.action_press("ollie")
	_step(18)
	Input.action_press("flip_right" if player.mirrored_tricks() else "flip_left")
	Input.action_release("ollie")
	_step(1)
	return sim.tricks.active == TrickRun.Kind.KICKFLIP


func shove_directions() -> bool:
	return _play(_shove.bind("flip_up", TrickRun.Kind.FS_SHOVE)) \
			and _play(_shove.bind("flip_down", TrickRun.Kind.POP_SHUV))


func _shove(action: String, kind: int) -> bool:
	var sim := _fixture.sim
	Input.action_press("ollie")
	_step(16)
	Input.action_press(action)
	Input.action_release("ollie")
	_step(1)
	Input.action_release(action)
	if sim.tricks.active != kind or not sim.state.is_airborne():
		return false
	for i in 75:
		_step(1)
		if sim.state.is_grounded():
			return sim.tricks.landed == kind and sim.tricks.score == 150
	return false


func switch_flick() -> bool:
	var original: int = GameSession.skater_look.choices.Stance
	var ok := true
	for foot in 2:
		GameSession.skater_look.choices.Stance = foot
		ok = _play(_flick_after_spin, GameSession.TURNTABLE_LEVEL) and ok
	GameSession.skater_look.choices.Stance = original
	return ok


func _flick_after_spin() -> bool:
	var player = _fixture.player
	var sim := _fixture.sim
	var touch := _fixture.main.get_node("TouchControls") as TouchControls
	var slots := []
	for i in 8:
		slots.append(player.trick_sector(i))
	Input.action_press("move_up")
	_step(24)
	Input.action_release("move_up")
	Input.action_press("flip_left")
	_step(1)
	Input.action_release("flip_left")
	Input.action_press("move_right")
	_step(20)
	Input.action_release("move_right")
	_step(21)
	if not player._riding_switch or not sim.state.is_grinding():
		return false
	for i in 8:
		touch._root.set_sector(i)
		if i == 0 and touch.aimed_trick() != TrickRun.Kind.FS_SHOVE:
			return false
		if touch.aimed_trick() != TrickRun.TOUCH_FLIPS[slots[i]] or touch.aimed_grab() != TrickRun.AIR_GRABS[slots[i]] \
				or not player.trick_axis(slots[i]).is_equal_approx(Vector2.UP.rotated(i * PI / 4)):
			return false
	touch._root.set_sector(TrickRun.NONE)
	Input.action_press("flip_right")
	_step(1)
	return sim.tricks.active == TrickRun.TOUCH_FLIPS[slots[2]]


func nose_manual() -> bool:
	return _play(_manual)


func _manual() -> bool:
	Input.action_press("move_down")
	_step(20)
	Input.action_release("move_down")
	Input.action_press("flip_left")
	_step(1)
	Input.action_release("flip_left")
	_step(5)
	if not _fixture.sim.state.is_airborne() or _fixture.sim.state.velocity.x >= 0:
		return false
	Input.action_press("ollie")
	Input.action_press("flip_up")
	for i in 90:
		_step(1)
		if _fixture.sim.state.is_grounded():
			return _fixture.sim.tricks.nose_manual
	return false


func ollie_and_spin() -> bool:
	return _play(_jump)


func pause_and_switch() -> bool:
	return _play(_switch)


func turntable_side_view() -> bool:
	return _play(_near_bank, GameSession.TURNTABLE_LEVEL)


func _play(check: Callable, level := GameSession.YARD_LEVEL) -> bool:
	var preview := GameSession.rear_preview
	var selected := GameSession.rear_selected
	var path := GameSession.pending_level_path
	GameSession.rear_preview = true
	GameSession.rear_selected = true
	GameSession.pending_level_path = level
	var ok := _fixture.setup(level)
	if ok:
		_fixture.player.completed_tick.disconnect(_fixture.main.get_node("SkateAudio").observe_tick)
		ok = check.call()
		_fixture.player.cancel_controls()
	_fixture.teardown()
	GameSession.pending_level_path = path
	GameSession.rear_preview = preview
	GameSession.rear_selected = selected
	return ok


func _step(count: int) -> void:
	for i in count:
		_fixture.player._physics_process(STEP)


func _reverse() -> bool:
	var state := _fixture.sim.state
	var origin := state.position
	Input.action_press("move_up")
	Input.action_press("move_right")
	_step(27)
	Input.action_release("move_right")
	Input.action_release("move_up")
	if state.position.x <= origin.x or state.position.y >= origin.y:
		return false
	var before: Vector2 = _fixture.player.travel_direction
	Input.action_press("move_down")
	_step(72)
	Input.action_release("move_down")
	var z := state.position.y
	if state.tangent_velocity.x >= -500 or _fixture.player.travel_direction.dot(before) > -0.999:
		return false
	# Up now accelerates in the return direction. Screen right is +depth.
	Input.action_press("move_up")
	Input.action_press("move_right")
	_step(4)
	return state.position.y > z and state.tangent_velocity.x < -500


func _jump() -> bool:
	var state := _fixture.sim.state
	Input.action_press("move_up")
	_step(10)
	Input.action_press("ollie")
	_step(18)
	Input.action_release("ollie")
	_step(7)
	if not state.is_airborne() or state.spin_yaw != 0.0:
		return false
	Input.action_press("move_left")
	_step(25)
	return state.spin_yaw > PI and state.velocity.x > 0.0 and _fixture.player.travel_direction.x == 1.0


func _switch() -> bool:
	var pause := _fixture.main.get_node("PauseMenu")
	var rig := _fixture.main.get_node("World3D/CameraRig3D") as CameraRig3D
	var camera := rig.get_node("Camera3D") as Camera3D
	Input.action_press("move_up")
	_step(9)
	var checkpoint := _fixture.sim.gameplay_hash()
	rig._process(STEP)
	if not camera.current or -camera.global_basis.z.x > -0.85:
		return false
	pause.open_pause()
	pause._view.pressed.emit()
	rig._process(STEP)
	if GameSession.rear_view or not GameSession.can_change_view or pause.is_open() or -camera.global_basis.z.z < 0.85:
		return false
	if checkpoint != _fixture.sim.gameplay_hash() or Input.is_action_pressed("move_up"):
		return false
	Input.action_press("move_right")
	_step(1)
	if _fixture.sim.last_wish != Vector2.RIGHT:
		return false
	pause.open_pause()
	pause._view.pressed.emit()
	rig._process(STEP)
	return GameSession.rear_view and -camera.global_basis.z.x < -0.85 and is_zero_approx(camera.h_offset)


func _near_bank() -> bool:
	# Follow the outside line from spawn, then switch at the part of the
	# bank where the near lip sits between the side camera and the wheels.
	var bowl := _fixture.sim.model.plaza
	var pause := _fixture.main.get_node("PauseMenu")
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as Node3D
	Input.action_press("ollie")
	for i in 1500:
		_step(1)
		if _fixture.sim.state.position.y > CarveControl.EDGE_MARGIN + 1.0:
			continue
		pause.open_pause()
		pause._view.pressed.emit()
		var eye := _frame().get_camera_transform().origin
		var feet := rider.global_position
		if GameSession.rear_view or eye.z >= 0.0 or feet.z <= 0.0:
			return false
		var at_lip := feet.lerp(eye, feet.z / (feet.z - eye.z))
		return at_lip.y > WorldSpace.logic_to_meters(bowl.bank_width * PlazaBowl.RIM_RISE)
	return false


func rim_line() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var size := tree.root.size
	tree.root.size = Vector2i(1280, 720)
	var previous: Variant = PlatformCaps.mobile_os_override
	PlatformCaps.mobile_os_override = true
	var ok := _play(_rim_line, GameSession.TURNTABLE_LEVEL)
	PlatformCaps.mobile_os_override = previous
	tree.root.size = size
	return ok


func _rim_line() -> bool:
	# Two taps of right steering on the opening lap, then a flick just
	# after the lip. Exercise actual touch ownership and the chase camera.
	var touch := _fixture.main.get_node("TouchControls") as TouchControls
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var screen := touch.get_viewport().get_visible_rect().size
	var right := screen * Vector2(0.79, 0.72)
	var left := screen * Vector2(0.21, 0.72)
	var sim := _fixture.sim
	var wall := false
	var released := false
	var flip := false
	var returned := false
	touch._pointer(2, right, true, false)
	for tick in 655:
		match tick:
			360, 520:
				touch._pointer(1, left, true, false)
				touch._drag(1, left + Vector2.RIGHT * 140.0)
			380, 545:
				touch._pointer(1, left, false, false)
		if sim.quarter_release() and not released and sim.state.velocity.z < 410.0:
			var target := right + Vector2.LEFT * 96.0
			touch._drag(2, target)
			touch._pointer(2, target, false, false)
			released = true
		Input.flush_buffered_events()
		var camera := _frame()
		touch._physics_process(STEP)
		wall = wall or sim.state.is_wallriding()
		flip = flip or sim.tricks.active == TrickRun.Kind.KICKFLIP
		returned = returned or (flip and sim.state.is_grounded() and sim.model.plaza.on_quarter(sim.state.position))
		if sim.state.falling or not sim.state.alive:
			return false
		if sim.state.quarter_speed > 0.0 or sim.model.plaza.on_quarter(sim.state.position) or sim.state.is_wallriding():
			var deck := camera.unproject_position(rider._board.global_position) / screen
			if deck.y < 0.12 or deck.y > 0.94 or absf(deck.x - 0.5) > 0.2:
				return false
	return wall and released and flip and returned and sim.tricks.best_combo > 18000


func raised_view() -> bool:
	return _play(_board_in_frame, GameSession.TURNTABLE_LEVEL)


func _board_in_frame() -> bool:
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	Input.action_press("ollie")
	for i in 48:
		var camera := _frame()
		var screen := camera.get_viewport().get_visible_rect().size
		var half := Vector3.RIGHT * rider.board_size.x * 0.5
		var nose := camera.unproject_position(rider._board.to_global(half)) / screen
		var tail := camera.unproject_position(rider._board.to_global(-half)) / screen
		# Keep room for the landing while the first bar lines up with the deck.
		if absf(nose.x - 0.5) > 0.01 or absf(tail.x - 0.5) > 0.01:
			return false
		if minf(nose.y, tail.y) < 0.60 or maxf(nose.y, tail.y) > 0.93:
			return false
		if absf(tail.y - nose.y) < 0.11:
			return false
	return true


func chase_turn() -> bool:
	return _play(_orbit)


func chase_reverse() -> bool:
	return _play(_reverse_view)


func _reverse_view() -> bool:
	Input.action_press("move_up")
	for i in 23:
		_frame()
	Input.action_release("move_up")
	Input.action_press("move_down")
	var prior := Vector2.RIGHT
	var last_step := 0.0
	var arc := 0.0
	for i in 112:
		var front := -_frame().global_basis.z
		var heading := Vector2(-front.x, front.z).normalized()
		var step := prior.angle_to(heading)
		if absf(step - last_step) > deg_to_rad(1.0) or absf(step) > deg_to_rad(5.2):
			return false
		arc += absf(step)
		last_step = step
		prior = heading
	return absf(arc - PI) < 0.02 and prior.dot(Vector2.LEFT) > 0.999


func chase_jump() -> bool:
	return _play(_float_ollie)


func _frame() -> Camera3D:
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var rig := _fixture.main.get_node("World3D/CameraRig3D") as CameraRig3D
	_step(1)
	rider._process(STEP)
	rig._process(STEP)
	return rig.get_node("Camera3D") as Camera3D


func _orbit() -> bool:
	Input.action_press("move_up")
	_step(23)
	Input.action_release("move_up")
	var last := -_frame().global_basis.z
	var effects := _fixture.main.get_node("TrickEffects")
	Input.action_press("move_right")
	for i in 128:
		var forward := -_frame().global_basis.z
		var chase := Vector2(-forward.x, forward.z).normalized()
		var travel: Vector2 = _fixture.player.travel_direction
		effects._physics_process(STEP)
		var roll := _fixture.sim.state.tangent_velocity
		if (effects._speed_direction != 0.0) != (roll.length() >= _fixture.sim.max_speed - 0.01):
			return false
		if chase.dot(travel) < 0.94 or forward.angle_to(last) > 0.11:
			return false
		last = forward
	Input.action_release("move_right")
	for i in 22:
		_frame()
	var view := -_frame().global_basis.z
	return Vector2(-view.x, view.z).normalized().dot(_fixture.player.travel_direction) > 0.999


func _float_ollie() -> bool:
	var sim := _fixture.sim
	Input.action_press("move_up")
	_step(13)
	Input.action_press("ollie")
	for i in 20:
		_frame()
	var camera := _frame()
	var height := camera.global_position.y
	var launch := sim.state.position.z
	var arc := 0.0
	var lift := 0.0
	Input.action_release("move_up")
	Input.action_release("ollie")
	for i in 80:
		if i == 5:
			Input.action_press("move_right")
		_frame()
		arc = maxf(arc, WorldSpace.logic_to_meters(sim.state.position.z - launch))
		lift = maxf(lift, camera.global_position.y - height)
		if camera.global_basis.z.x < 0.90 or absf(camera.global_basis.z.z) > 0.01:
			return false
		if sim.state.has_support():
			return arc > 0.9 and lift > 0.1 and lift < 0.75 * arc
	return false


func riding_balance() -> bool:
	var original: int = GameSession.skater_look.choices.Stance
	var ok := true
	for foot in 2:
		GameSession.skater_look.choices.Stance = foot
		ok = _play(_roll_after_spin, GameSession.ALLEY_LEVEL) and ok
	GameSession.skater_look.choices.Stance = original
	return ok


func _roll_after_spin() -> bool:
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var rig := rider._skater_skeleton
	var head := rig.find_bone("head")
	var hips := rig.find_bone("pelvis")
	var left := rig.find_bone("upper_arm.L")
	var right := rig.find_bone("upper_arm.R")
	for tick in 145:
		match tick:
			0: Input.action_press("move_up")
			12: Input.action_release("move_up")
			36: Input.action_press("flip_left")
			37: Input.action_release("flip_left")
			40: Input.action_press("move_right")
			60: Input.action_release("move_right")
		_step(1)
		rider._physics_process(STEP)
		# Check the settled ride on both sides of the 180, outside the pop
		# and landing clips. The stance changes which end leads.
		if tick < 20 or (tick >= 36 and tick < 120):
			continue
		var switched := tick >= 120
		if _fixture.player._riding_switch != switched or rider._skater_animator.pose_name != SkaterAnimationController.RIDE:
			return false
		var shoulders := rig.get_bone_global_pose(left).origin.lerp(rig.get_bone_global_pose(right).origin, 0.5)
		var gaze := Skateboard.marker_rotation(rig, head) * Vector3.BACK
		var along := Vector3.LEFT if switched else Vector3.RIGHT
		var reach := (shoulders - rig.get_bone_global_pose(hips).origin).dot(along)
		# In the imported rig +X runs along the deck and Z crosses the grip.
		if absf(shoulders.z) > 0.045 or reach < 0.02 or reach > 0.08 or gaze.dot(along) < 0.8 or gaze.y > 0.12:
			print("Unbalanced rider at tick ", tick, " shoulders ", shoulders, " reach ", reach, " gaze ", gaze)
			return false
	return true


func carve_pose() -> bool:
	return _play(_lean)


func _lean() -> bool:
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	Input.action_press("move_up")
	_step(23)
	Input.action_release("move_up")
	Input.action_press("move_right")
	var last := Vector3.LEFT
	for i in 92:
		_step(1)
		rider._physics_process(STEP)
		rider._process(STEP)
		var pose: LogicalPose = _fixture.player._pose_curr
		var line: Vector2 = _fixture.player.travel_direction
		var board := rider._board.global_basis.x.normalized()
		var body := rider._skater.global_basis.x.normalized()
		if board.angle_to(last) > 0.11 or board.dot(body) < 0.995:
			return false
		if board.dot(Vector3(-line.x, 0.0, line.y)) < 0.98:
			return false
		if i >= 20 and pose.depth_roll > -deg_to_rad(8.0):
			return false
		last = board
	Input.action_release("move_right")
	var line: Vector2 = _fixture.player.travel_direction
	_step(26)
	var pose: LogicalPose = _fixture.player._pose_curr
	return absf(pose.depth_roll) < 0.001 and absf(angle_difference(pose.depth_turn_yaw, line.angle())) < 0.001


func switch_wallride() -> bool:
	return _play(_spin_to_wall)


func _spin_to_wall() -> bool:
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var prior := Vector3.LEFT
	var on_wall := false
	for tick in 115:
		match tick:
			8: Input.action_press("move_up")
			16: Input.action_release("move_up")
			18: Input.action_press("ollie")
			23: Input.action_press("move_left", 0.40)
			38:
				Input.action_press("flip_left")
				Input.action_release("ollie")
			39: Input.action_release("flip_left")
			62: Input.action_release("move_left")
		_step(1)
		rider._physics_process(STEP)
		rider._process(STEP)
		var axis := rider._skater.global_basis.x.normalized()
		if _fixture.sim.state.is_wallriding():
			if axis.angle_to(prior) > deg_to_rad(17.0) or not _fixture.player._riding_switch:
				return false
			on_wall = true
		prior = axis
	return on_wall


func air_out_return() -> bool:
	return _play(_return_line)


func _return_line() -> bool:
	var rig := _fixture.main.get_node("World3D/CameraRig3D") as CameraRig3D
	var camera := rig.get_node("Camera3D") as Camera3D
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var prior := Vector3.ZERO
	var high := false
	var lip := 0.0
	var clear_air := false
	var previous_yaw := 0.0
	var returning := false
	Input.action_press("move_up")
	for i in 600:
		_step(1)
		rider._process(STEP)
		rig._process(STEP)
		var forward := -camera.global_basis.z
		if not forward.is_finite() or (prior != Vector3.ZERO and prior.angle_to(forward) > 0.20):
			return false
		prior = forward
		var state := _fixture.sim.state
		if state.is_hanging() or high:
			var pose: LogicalPose = _fixture.player._pose_curr
			var yaw := pose.board_yaw + pose.depth_turn_yaw
			if high and absf(angle_difference(previous_yaw, yaw)) > deg_to_rad(15.0):
				return false
			previous_yaw = yaw
		if state.is_hanging():
			if not high:
				lip = WorldSpace.logic_to_meters(state.position.z)
			high = true
			var rise := rider.global_position.y - lip
			if rise > 0.55 and camera.global_position.y < rider.global_position.y + 0.45:
				clear_air = true
		elif high and state.is_grounded() and _fixture.player.travel_direction.x < 0.0 and forward.x > 0.9:
			returning = true
			break
	return returning and clear_air and _fixture.sim.last_wish.x < 0.0
