extends RefCounted
## Complete the release park through the same menu, device events and retry as a player.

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
	await host._scene_ready(GameSession.MENU_SCENE)
	var first := host.get_viewport().gui_get_focus_owner() as Button
	if not host._check(device + ":first_menu_choice", first != null and first.text == "First Line"):
		return
	if device == "touch":
		_finger(first, true, 1)
		await host._ticks(1)
		_finger(first, false, 1)
	elif device == "pad":
		host._pad(JOY_BUTTON_A, true)
		await host._ticks(1)
		host._pad(JOY_BUTTON_A, false)
	else:
		host._key(KEY_ENTER, true)
		await host._ticks(1)
		host._key(KEY_ENTER, false)
	if not await host._until(func(): return host._sim() != null, 120):
		host._check(device + ":menu_start", false)
		return
	var sim: PlayerSim = host._sim()
	if not host._check(device + ":practice_loaded", sim.rail_line != null):
		return
	host._start_recording()
	# A short standing jump falls short. The player must be able to retry it.
	await host._until(func(): return sim.state.tick >= 12, 30)
	var hint: Label = host.get_tree().current_scene.get_node("LineGuide/%Hint")
	var button: String = {"keyboard": "Space", "pad": "Cross", "touch": "Ollie"}[device]
	host._check(device + ":initial_ollie_prompt", button in hint.text, {"hint": hint.text})
	_action("ollie", true)
	await host._ticks(6)
	_action("ollie", false)
	if not host._check(device + ":missed_rail", await host._until(
			func(): return sim.rail_line.phase == RailLine.Phase.MISSED, 140)):
		return
	host._stop_recording()
	if device == "touch":
		var retry := host.get_tree().current_scene.get_node("LineGuide/%Retry") as Button
		_finger(retry, true, 0)
		await host._ticks(1)
		_finger(retry, false, 0)
	elif device == "pad":
		host._pad(JOY_BUTTON_BACK, true)
	else:
		host._key(KEY_BACKSPACE, true)
	var reset: bool = await host._until(func(): return host._sim() != null and host._sim() != sim, 120)
	if device == "pad":
		host._pad(JOY_BUTTON_BACK, false)
	elif device == "keyboard":
		host._key(KEY_BACKSPACE, false)
	if not host._check(device + ":one_action_retry", reset):
		return
	sim = host._sim()
	if not host._check(device + ":reset_at_start", sim.rail_line.phase == RailLine.Phase.APPROACH
			and absf(sim.state.position.x - sim.model.spawn_x) < 0.1):
		return
	host._start_recording()
	await host._until(func(): return sim.state.tick >= 12, 30)
	_action("right", true)
	_action("ollie", true)
	var rail := sim.rail_line.rail
	var stripe := RailLine.takeoff_x(rail, sim.model.cell_w)
	await host._until(func(): return sim.state.position.x >= stripe, 120)
	if not host._check(device + ":charged_at_stripe", sim.ollie_charge >= 0.99):
		return
	_action("right", false)
	_action("ollie", false)
	_action("grind", true)
	await host._ticks(1)
	if not host._check(device + ":takeoff", sim.rail_line.phase == RailLine.Phase.POPPED and sim.state.velocity.z > 0):
		return
	var mounted: bool = await host._until(func(): return sim.state.is_grinding(), 90)
	_action("grind", false)
	if not host._check(device + ":target_rail", mounted and sim.state.grind_rail_id == rail.id):
		return
	await host._ticks(8)
	host._checkpoint(device + "_practice_grind")
	await host._capture(device + "-practice-grind")
	if not host._check(device + ":controlled_exit", await host._until(func(): return sim.state.is_airborne() and sim.state.air_launch_surface_id == rail.id and not sim.state.falling, 160)):
		return
	if not host._check(device + ":clean_rollaway", await host._until(func(): return sim.rail_line.phase == RailLine.Phase.COMPLETE and sim.state.is_grounded() and sim.state.tangent_velocity.x > 0, 90)):
		return
	host._checkpoint(device + "_practice_complete")
	await host._capture(device + "-practice-rollaway")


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
