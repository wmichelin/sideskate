extends RefCounted
## Reach the visible tutorial prompts using the same menu and inputs as a player.

var host
var device: String


func run(driver, input_device: String) -> void:
	host = driver
	device = input_device
	var previous_mobile: Variant = PlatformCaps.mobile_os_override
	if device == "touch":
		PlatformCaps.mobile_os_override = true
	await _ride()
	PlatformCaps.mobile_os_override = previous_mobile


func _ride() -> void:
	await host._release_all()
	host._stop_recording()
	GameSession.return_to_menu()
	if not await host._scene_ready(GameSession.MENU_SCENE):
		return
	var menu := host.get_tree().current_scene as Control
	var first := host.get_viewport().gui_get_focus_owner() as Button
	var choices := menu.get_node("%LevelList").get_children().map(func(row): return row.text)
	if not host._check(device + ":tutorial_menu", first != null and first.text == "Tutorial"
			and choices.count("Tutorial") == 1 and "Rail School" in choices and "Sunset Run" in choices
			and "Layers" not in choices and "Offset Demo" not in choices and "Air Out" not in choices
			and (DebugTools.available or choices == ["Tutorial", "Rail School", "Harbor Yard", "Lava Loop", "Moonlit Bowls", "Sunset Run"]), {"choices": choices}):
		return
	if device == "keyboard":
		await host._capture("tutorial-menu")
	await _select(first, KEY_ENTER, JOY_BUTTON_A)
	if not await _warm_up():
		return
	if not host._check(device + ":tutorial_loaded", await host._until(func(): return host._sim() != null, 120)
			and host._sim().rail_line != null and GameSession.pending_level_path == GameSession.RAIL_LEVEL):
		return
	await host._until(func(): return host._sim() != null and host._sim().state.tick >= 12, 30)
	var sim: PlayerSim = host._sim()
	host._start_recording()
	var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
	if not await _depth(sim, guide):
		return
	var button: String = {"keyboard": "Space", "pad": "Cross", "touch": "the right side"}[device]
	host._check(device + ":first_lesson", guide.visible and "1/4" in guide.get_node("%Title").text
			and button in guide.get_node("%Hint").text and not guide.get_node("%NextPark").visible)
	if device == "touch":
		var controls: Node = host.get_tree().current_scene.get_node("TouchControls")
		host._check("touch:lesson_controls", not controls.get_node("%TrickButton").is_visible_in_tree()
				and not controls.get_node("%Steering").is_visible_in_tree())
	await host._capture(device + "-tutorial-start")

	# A short standing ollie lands before the rail.
	_action("ollie", true)
	await host._ticks(6)
	_action("ollie", false)
	if not await _see_miss(sim, RailLine.MissReason.LANDED_SHORT, "Landed short", button, "short"):
		return
	if not await _retry(sim):
		return
	if device == "keyboard" and not await _miss_catch():
		return
	await _clean_line()


func _depth(sim: PlayerSim, guide: CanvasLayer) -> bool:
	var title := guide.get_node("%Title") as Label
	if not host._check(device + ":depth_lesson", "Depth" in title.text and sim.model.rails.size() == 5):
		return false
	await host._capture(device + "-depth-start")
	for up in [true, false]:
		var axis := -1.0 if up else 1.0
		if device == "keyboard":
			host._key(KEY_W if up else KEY_S, true)
		elif device == "pad":
			host._axis(JOY_AXIS_LEFT_Y, axis)
		else:
			host._touch("Steering", true, 0)
			host._drag_to_button("Steering", 0, Vector2(0, axis * 100))
		var target := sim.model.spawn_z + (3.0 * sim.model.cell_h if up else 0.0)
		await host._until(func(): return absf(sim.state.position.y - target) < 3.0, 35)
		if device == "keyboard":
			host._key(KEY_W if up else KEY_S, false)
		elif device == "pad":
			host._axis(JOY_AXIS_LEFT_Y, 0.0)
		else:
			host._touch("Steering", false, 0)
		await host._ticks(2)
		var dz := sim.state.position.y - sim.model.spawn_z
		if not host._check(device + (":far_lane" if up else ":center_lane"),
				absf(dz - (3.0 * sim.model.cell_h if up else 0.0)) < 3.0
				and (("Return" in title.text) if up else GameSession.depth_practiced), host._snapshot()):
			return false
		if up:
			await host._capture(device + "-depth-far")
	return true


func _warm_up() -> bool:
	if not host._check(device + ":warm_up", await host._until(func(): return host._sim() != null, 120)
			and GameSession.pending_level_path == GameSession.WARM_UP_LEVEL):
		return false
	await host._ticks(12)
	var sim: PlayerSim = host._sim()
	var guide: Node = host.get_tree().current_scene.get_node("LineGuide")
	var next := guide.get_node("%NextPark") as Button
	var title := guide.get_node("%Title") as Label
	await host._capture(device + "-warm-up")
	_action("ollie", true)
	await host._ticks(4)
	_action("ollie", false)
	await host._ticks(40)
	if not host._check(device + ":short_ollie_coaching", not next.visible and "longer" in title.text):
		return false
	_action("ollie", true)
	await host._ticks(18)
	_action("ollie", false)
	await host._ticks(3)
	if not host._check(device + ":wait_for_landing", sim.state.is_airborne() and not next.visible):
		return false
	if not host._check(device + ":ollie_landed", await host._until(func(): return sim.tricks.award > 0, 75)
			and sim.state.is_grounded() and not next.visible and "Ollie landed" in title.text):
		return false
	await host._capture(device + "-ollie-finish")
	for count in [1, 2]:
		_action("ollie", true)
		await host._ticks(19)
		if device == "touch":
			host._touch("TrickButton", false, 1, Vector2.RIGHT * 75)
		elif device == "keyboard":
			await _select(next, KEY_1, JOY_BUTTON_X)
			_action("ollie", false)
		else:
			_action("ollie", false)
			await host._ticks(3)
			await _select(next, KEY_F, JOY_BUTTON_X)
		await host._ticks(6)
		if count == 2:
			if device == "touch":
				_action("ollie", true)
				await host._ticks(2)
				host._touch("TrickButton", false, 1, Vector2.DOWN * 75)
			else:
				await _select(next, KEY_2, JOY_BUTTON_X)
		if not host._check(device + ":lesson_flips_" + str(count),
				await host._until(func(): return sim.tricks.award > 0, 70)
				and sim.tricks.parts.size() == count and not next.visible, host._snapshot()):
			return false
		await host._capture(device + "-lesson-" + str(count))
	if not host._check(device + ":grab_prompt", "Grab" in title.text):
		return false
	_action("ollie", true)
	await host._ticks(20)
	_action("ollie", false)
	await host._ticks(6)
	if device == "keyboard":
		host._key(KEY_K, true)
	elif device == "pad":
		host._axis(JOY_AXIS_RIGHT_Y, -1.0)
	else:
		host._touch("TrickButton", true, 1)
		host._drag_to_button("TrickButton", 1, Vector2.UP * 80)
	await host._ticks(17)
	await host._capture(device + "-lesson-grab", func(): return sim.tricks.grab == TrickRun.Grab.NOSEGRAB)
	if device == "keyboard":
		host._key(KEY_K, false)
	elif device == "pad":
		host._axis(JOY_AXIS_RIGHT_Y, 0.0)
	else:
		host._touch("TrickButton", false, 1, Vector2.UP * 80)
	if not host._check(device + ":grab_landed", await host._until(func(): return next.visible, 65)
			and "Grab landed" in title.text, host._snapshot()):
		return false
	await host._ticks(12)
	var tick := sim.state.tick
	await host._ticks(24)
	if not host._check(device + ":hold_clean_finish", sim.state.tick == tick and "Next · Depth" in next.text):
		return false
	if device == "keyboard":
		await host._tap(KEY_ESCAPE)
		var pause: Node = host.get_tree().current_scene.get_node("PauseMenu")
		host._check("finish_pause", pause.is_open())
		await host._tap(KEY_ESCAPE)
		host._check("finish_resume", not pause.is_open() and sim.state.tick == tick)
	await _select(next, KEY_ENTER, JOY_BUTTON_X)
	return await host._until(func(): return host._sim() != null and host._sim() != sim, 120)


func _see_miss(sim: PlayerSim, reason: RailLine.MissReason, title: String, instruction: String, label: String) -> bool:
	var missed: bool = await host._until(func(): return sim.rail_line.phase == RailLine.Phase.MISSED, 140)
	var guide: CanvasLayer = host.get_tree().current_scene.get_node("LineGuide")
	if not host._check(device + ":feedback_" + label, missed and sim.rail_line.miss_reason == reason
			and guide.visible and guide.get_node("%Title").text == title and instruction in guide.get_node("%Hint").text,
			{"reason": RailLine.MissReason.find_key(sim.rail_line.miss_reason), "hint": guide.get_node("%Hint").text}):
		return false
	await host._capture(device + "-tutorial-" + label)
	await host._ticks(48)
	return host._check(device + ":feedback_persists_" + label, guide.get_node("%Title").text == title)


func _miss_catch() -> bool:
	var sim: PlayerSim = host._sim()
	var stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w)
	_action("ollie", true)
	_action("right", true)
	if not host._check("keyboard:approach_without_grind", await host._until(func(): return sim.state.position.x >= stripe, 120)):
		return false
	_action("ollie", false)
	_action("right", false)
	if not await _see_miss(sim, RailLine.MissReason.GRIND_NOT_HELD, "Missed the rail catch", "Hold Space", "unheld"):
		return false
	return await _retry(sim)


func _retry(previous: PlayerSim) -> bool:
	host._stop_recording()
	var retry := host.get_tree().current_scene.get_node("LineGuide/%Retry") as Button
	await _select(retry, KEY_BACKSPACE, JOY_BUTTON_BACK)
	var reset: bool = await host._until(func(): return host._sim() != null and host._sim() != previous, 120)
	if not host._check(device + ":one_action_retry", reset):
		return false
	var sim: PlayerSim = host._sim()
	host._start_recording()
	return host._check(device + ":reset_at_start", sim.rail_line.phase == RailLine.Phase.APPROACH
			and absf(sim.state.position.x - sim.model.spawn_x) < 0.1 and sim.ollie_charge == 0.0)


func _clean_line() -> void:
	var sim: PlayerSim = host._sim()
	var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
	var meter := guide.get_node("%Charge") as ProgressBar
	var title := guide.get_node("%Title") as Label
	await host._until(func(): return sim.state.tick >= 12, 30)
	_action("ollie", true)
	await host._ticks(3)
	host._check(device + ":meter_tracks_charge", meter.is_visible_in_tree() and meter.value > 0.0
			and meter.value < 1.0 and absf(meter.value - sim.ollie_charge) < 0.001)
	var ready: bool = await host._until(func(): return sim.ollie_charge == 1.0, 90)
	if not host._check(device + ":charged_and_rolling", ready and "2/4" in title.text and sim.state.tangent_velocity.x > 0.0):
		return
	await host._capture(device + "-tutorial-charged")
	var rail := sim.rail_line.rail
	var stripe := RailLine.takeoff_x(rail, sim.model.cell_w)
	if not host._check(device + ":charged_at_stripe", await host._until(func(): return sim.state.position.x >= stripe, 120)
			and sim.ollie_charge == 1.0 and "Jump now" in title.text):
		return
	_action("ollie", false)
	await host._ticks(1)
	if not host._check(device + ":takeoff", sim.rail_line.phase == RailLine.Phase.POPPED and sim.state.velocity.z > 0
			and "3/4" in title.text and not meter.visible):
		return
	_action("ollie", true)
	var mounted: bool = await host._until(func(): return sim.state.is_grinding(), 90)
	if not host._check(device + ":target_rail", mounted and sim.state.grind_rail_id == rail.id and "Grind" in title.text, {"title": title.text, "state": host._snapshot()}):
		return
	await host._ticks(8)
	host._checkpoint(device + "_practice_grind")
	await host._capture(device + "-practice-grind", func(): return sim.state.is_grinding())
	if not host._check(device + ":controlled_exit", await host._until(func(): return (sim.state.is_airborne()
			and sim.state.air_launch_surface_id == rail.id and not sim.state.falling), 160) and "4/4" in title.text):
		return
	_action("ollie", false)
	if not host._check(device + ":clean_rollaway", await host._until(func(): return (sim.rail_line.phase == RailLine.Phase.COMPLETE
			and sim.state.is_grounded() and sim.state.tangent_velocity.x > 0), 90)):
		return
	var next := guide.get_node("%NextPark") as Button
	host._check(device + ":rail_finished", "Rail complete" == title.text and next.is_visible_in_tree() and "Next · Transfer" in next.text)
	if device == "touch":
		host._check("touch:free_skate_controls", host.get_tree().current_scene.get_node("TouchControls")._lesson == TouchControls.Lesson.NONE)
	host._checkpoint(device + "_practice_complete")
	await host._ticks(14)
	await host._capture(device + "-practice-rollaway")
	host._stop_recording()
	await _select(next, KEY_ENTER, JOY_BUTTON_X)
	if not host._check(device + ":continue_to_air_out", await host._until(func(): return host._sim() != null and host._sim() != sim, 120)
			and host.get_tree().current_scene.get_node("RampLevel").level_path == GameSession.AIR_OUT_LEVEL):
		return
	await _air_out()


func _air_out() -> void:
	await host._ticks(3)
	var sim: PlayerSim = host._sim()
	host._start_recording()
	if device == "keyboard":
		# Letting go before the hold completes keeps the original pipe.
		_action("right", true)
		var launched: bool = await host._until(func(): return sim.state.is_hanging(), 120)
		await host._ticks(2)
		_action("right", false)
		await host._ticks(1)
		_action("right", true)
		await host._ticks(8)
		_action("right", false)
		host._check("keyboard:repress_spins", sim.state.is_hanging() and not sim.state.has_maneuver()
				and sim.state.spin_yaw < -0.5, host._snapshot())
		var missed: bool = await host._until(func(): return sim.state.is_grounded(), 100)
		var scene: Node = host.get_tree().current_scene
		if not host._check("keyboard:early_release_feedback", launched and missed and "Missed" in scene.get_node("LineGuide/%Title").text
				and not scene.get_node("LineGuide/%NextPark").visible, host._snapshot()):
			return
		host._stop_recording()
		await _select(scene.get_node("LineGuide/%Retry"), KEY_BACKSPACE, JOY_BUTTON_BACK)
		if not host._check("keyboard:retry_part_two", await host._until(func(): return host._sim() != null and host._sim() != sim, 120)
				and GameSession.pending_level_path == GameSession.AIR_OUT_LEVEL):
			return
		sim = host._sim()
		host._start_recording()
		await host._ticks(3)
	var guide: CanvasLayer = host.get_tree().current_scene.get_node("LineGuide")
	var hint := guide.get_node("%Hint") as Label
	var next := guide.get_node("%NextPark") as Button
	var steer: String = {"keyboard": "Hold D", "pad": "Hold right", "touch": "Drag right"}[device]
	if not host._check(device + ":air_out_instructions", guide.visible and steer in hint.text
			and "gold stripes" in hint.text and not next.visible, {"hint": hint.text}):
		return
	if device == "touch":
		var controls: Node = host.get_tree().current_scene.get_node("TouchControls")
		host._check("touch:transfer_controls", not controls.get_node("%Steering").is_visible_in_tree()
				and not controls.get_node("%TrickButton").is_visible_in_tree())
	await host._capture(device + "-air-out-start")
	_action("right", true)
	var markings: ParkMarkings = host.get_tree().current_scene.get_node("World3D/ParkMarkings")
	var stripe: bool = await host._until(func(): return sim.state.position.x >= markings.release_x, 100)
	if not host._check(device + ":hold_at_gold", stripe and "holding right" in hint.text
			and not Input.is_action_pressed("transfer") and not sim.ollie_pressed, {"hint": hint.text}):
		return
	var rising: bool = await host._until(func(): return sim.state.is_hanging(), 60)
	if not host._check(device + ":air_out", rising and sim.state.velocity.z > 0.0 and "green pipe" in hint.text, host._snapshot()):
		return
	var crossing: bool = await host._until(func(): return sim.state.has_maneuver(), 60)
	_action("right", false)
	if not host._check(device + ":held_transfer", crossing and sim.state.maneuver.kind == ManeuverPlan.Kind.TRANSFER
			and is_zero_approx(sim.state.spin_yaw) and sim.state.maneuver.start_velocity.z > 0.0
			and sim.state.maneuver.dest_pipe_id == markings.crossing_target.id and not next.visible, host._snapshot()):
		return
	await host._ticks(8)
	await host._capture(device + "-air-out", func(): return sim.state.has_maneuver())
	var landed: bool = await host._until(func(): return sim.state.is_grounded(), 60)
	if not host._check(device + ":tutorial_finished", landed and sim.state.surface_id == markings.crossing_target.id
			and not sim.state.falling and next.is_visible_in_tree() and "Sunset Run" in next.text
			and guide.get_node("%Title").text == "Tutorial complete", host._snapshot()):
		return
	await host._ticks(14)
	await host._capture(device + "-tutorial-complete")
	host._stop_recording()
	await _select(next, KEY_ENTER, JOY_BUTTON_X)
	host._check(device + ":continue_to_sunset", await host._until(func(): return host._sim() != null and host._sim() != sim, 120)
			and host.get_tree().current_scene.get_node("RampLevel").level_path == GameSession.SUNSET_LEVEL
			and not host.get_tree().current_scene.get_node("LineGuide").visible)


func _select(button: Button, key: Key, pad: JoyButton) -> void:
	for down in [true, false]:
		if device == "touch":
			_finger(button, down, 0)
		elif device == "pad":
			host._pad(pad, down)
		else:
			host._key(key, down)
		if down:
			await host._ticks(1)


func _action(action: String, down: bool) -> void:
	if device == "keyboard":
		host._key({"right": KEY_D, "ollie": KEY_SPACE}[action], down)
	elif device == "pad":
		if action == "right":
			host._axis(JOY_AXIS_LEFT_X, 1.0 if down else 0.0)
		else:
			host._pad(JOY_BUTTON_A, down)
	else:
		if action == "right":
			host._touch("Steering", down, 0)
			if down:
				host._drag_to_button("Steering", 0, Vector2.RIGHT * 100)
		else:
			host._touch("TrickButton", down, 1)


func _finger(control: Control, down: bool, index: int, offset := Vector2.ZERO) -> void:
	var event := InputEventScreenTouch.new()
	event.position = host.get_viewport().get_final_transform() * (control.get_global_rect().get_center() + offset)
	event.index = index
	event.pressed = down
	host._events.append(event)
