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
			and choices.count("Tutorial") == 1 and "First Line" not in choices and "layers" in choices, {"choices": choices}):
		return
	if device == "keyboard":
		await host._capture("tutorial-menu")
	await _select(first, KEY_ENTER, JOY_BUTTON_A)
	if not host._check(device + ":tutorial_loaded", await host._until(func(): return host._sim() != null, 120)
			and host._sim().rail_line != null and GameSession.pending_level_path == GameSession.TUTORIAL_LEVEL):
		return
	var sim: PlayerSim = host._sim()
	host._start_recording()
	await host._until(func(): return sim.state.tick >= 12, 30)
	var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
	var button: String = {"keyboard": "Space", "pad": "Cross", "touch": "Ollie"}[device]
	host._check(device + ":first_lesson", guide.visible and "1/4" in guide.get_node("%Title").text
			and button in guide.get_node("%Hint").text and not guide.get_node("%NextPark").visible)
	if device == "touch":
		var controls: Node = host.get_tree().current_scene.get_node("TouchControls")
		host._check("touch:lesson_controls", controls.get_node("%OllieButton").is_visible_in_tree()
				and controls.get_node("%GrindButton").is_visible_in_tree()
				and not controls.get_node("%SpinRightButton").is_visible_in_tree())
	await host._capture(device + "-tutorial-start")

	# A short standing ollie lands before the rail.
	_action("ollie", true)
	await host._ticks(6)
	_action("ollie", false)
	if not await _see_miss(sim, RailLine.MissReason.LANDED_SHORT, "Landed short", button, "short"):
		return
	if not await _retry(sim):
		return
	if device == "keyboard" and not await _miss_catch_and_balance():
		return
	await _clean_line()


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


func _miss_catch_and_balance() -> bool:
	var sim: PlayerSim = host._sim()
	var stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w)
	_action("ollie", true)
	_action("right", true)
	if not host._check("keyboard:approach_without_grind", await host._until(func(): return sim.state.position.x >= stripe, 120)):
		return false
	_action("ollie", false)
	_action("right", false)
	if not await _see_miss(sim, RailLine.MissReason.GRIND_NOT_HELD, "Missed the rail catch", "Hold R", "unheld"):
		return false
	if not await _retry(sim):
		return false
	sim = host._sim()
	_action("ollie", true)
	_action("right", true)
	# Pop early at a lower speed to get enough rail length for sustained steering to tip the board.
	if not host._check("keyboard:slower_approach", await host._until(func(): return sim.state.tangent_velocity.x >= 700.0, 30)):
		return false
	_action("ollie", false)
	_action("right", false)
	_action("grind", true)
	var mounted: bool = await host._until(func(): return sim.state.is_grinding(), 90)
	_action("grind", false)
	if not host._check("keyboard:mounted_before_balance_loss", mounted, host._snapshot()):
		return false
	_action("right", true)
	var tipped := await _see_miss(sim, RailLine.MissReason.LOST_BALANCE, "Lost balance", "Release the direction keys", "balance")
	_action("right", false)
	return tipped and await _retry(sim)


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
	_action("grind", true)
	await host._ticks(1)
	if not host._check(device + ":takeoff", sim.rail_line.phase == RailLine.Phase.POPPED and sim.state.velocity.z > 0
			and "3/4" in title.text and not meter.visible):
		return
	var mounted: bool = await host._until(func(): return sim.state.is_grinding(), 90)
	_action("grind", false)
	if not host._check(device + ":target_rail", mounted and sim.state.grind_rail_id == rail.id and "Balance" in title.text):
		return
	await host._ticks(8)
	host._checkpoint(device + "_practice_grind")
	await host._capture(device + "-practice-grind", func(): return sim.state.is_grinding())
	if not host._check(device + ":controlled_exit", await host._until(func(): return (sim.state.is_airborne()
			and sim.state.air_launch_surface_id == rail.id and not sim.state.falling), 160) and "4/4" in title.text):
		return
	if not host._check(device + ":clean_rollaway", await host._until(func(): return (sim.rail_line.phase == RailLine.Phase.COMPLETE
			and sim.state.is_grounded() and sim.state.tangent_velocity.x > 0), 90)):
		return
	var next := guide.get_node("%NextPark") as Button
	host._check(device + ":tutorial_finished", "Tutorial complete" == title.text and next.is_visible_in_tree())
	if device == "touch":
		host._check("touch:free_skate_controls", host.get_tree().current_scene.get_node("TouchControls/%SpinRightButton").is_visible_in_tree())
	host._checkpoint(device + "_practice_complete")
	await host._capture(device + "-practice-rollaway")
	host._stop_recording()
	await _select(next, KEY_ENTER, JOY_BUTTON_X)
	host._check(device + ":continue_to_layers", await host._until(func(): return host._sim() != null and host._sim() != sim, 120)
			and host.get_tree().current_scene.get_node("RampLevel").level_path == GameSession.LAYERS_LEVEL
			and host._sim().wall_return != null and host.get_tree().current_scene.get_node("LineGuide").visible)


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
		host._key({"right": KEY_D, "ollie": KEY_SPACE, "grind": KEY_R}[action], down)
	elif device == "pad":
		if action == "right":
			host._axis(JOY_AXIS_LEFT_X, 1.0 if down else 0.0)
		else:
			host._pad(JOY_BUTTON_A if action == "ollie" else JOY_BUTTON_Y, down)
	else:
		var controls: Node = host.get_tree().current_scene.get_node("TouchControls")
		var target: Control = controls.get_node({"right": "%StickBase", "ollie": "%OllieButton",
				"grind": "%GrindButton"}[action])
		_finger(target, down, {"right": 0, "ollie": 1, "grind": 2}[action],
				Vector2(target.size.x * 0.48, 0) if action == "right" else Vector2.ZERO)


func _finger(control: Control, down: bool, index: int, offset := Vector2.ZERO) -> void:
	var event := InputEventScreenTouch.new()
	event.position = host.get_viewport().get_final_transform() * (control.get_global_rect().get_center() + offset)
	event.index = index
	event.pressed = down
	host._events.append(event)
