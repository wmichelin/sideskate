extends RefCounted
## Exercise a fresh profile through real menu, skating and unlock inputs.

const M = preload("res://scripts/sim/school_missions.gd")
var host
var device: String


func run(driver, input_device: String) -> void:
	host = driver
	device = input_device
	var previous_mobile: Variant = PlatformCaps.mobile_os_override
	var saved := GameSession.progress
	PlatformCaps.mobile_os_override = device == "touch"
	GameSession.progress = ParkProgress.new("")
	GameSession.selected_park = GameSession.RAIL_LEVEL
	await _ride()
	GameSession.progress = saved
	GameSession.selected_park = GameSession.RAIL_LEVEL
	PlatformCaps.mobile_os_override = previous_mobile


func _choose(button: Button, key := KEY_ENTER, pad := JOY_BUTTON_A) -> void:
	for down in [true, false]:
		if device == "touch":
			var event := InputEventScreenTouch.new()
			event.position = host.get_viewport().get_final_transform() * button.get_global_rect().get_center()
			event.pressed = down
			host._events.append(event)
		elif device == "pad":
			host._pad(pad, down)
		else:
			host._key(key, down)
		await host._ticks(2)
	await host._frames(2)


func _right() -> void:
	if device == "touch":
		host._touch("Steering", true, 0)
		host._drag_to_button("Steering", 0, Vector2(-120, 0))
		host._touch("Steering", false, 0, Vector2(-180, 0))
		await host._ticks(3)
	else:
		await _choose(null, KEY_RIGHT, JOY_BUTTON_DPAD_RIGHT)


func _steer(x: int, y := 0) -> void:
	if device == "touch":
		host._touch("Steering", false, 0)
		if x or y:
			host._touch("Steering", true, 0)
			host._drag_to_button("Steering", 0, Vector2(x, y) * 100)
	elif device == "pad":
		host._axis(JOY_AXIS_LEFT_X, x)
		host._axis(JOY_AXIS_LEFT_Y, y)
	else:
		host._key(KEY_D, x > 0)
		host._key(KEY_A, x < 0)
		host._key(KEY_W, y < 0)


func _charge(down: bool) -> void:
	if device == "touch":
		host._touch("TrickButton", down, 1)
	elif device == "pad":
		host._pad(JOY_BUTTON_A, down)
	else:
		host._key(KEY_SPACE, down)


func _ride() -> void:
	await host._release_all()
	host._stop_recording()
	GameSession.return_to_menu()
	if not await host._scene_ready(GameSession.MENU_SCENE):
		return
	var menu := host.get_tree().current_scene as Control
	await _choose(menu.get_node("%PlayButton"))
	if not host._check(device + ":picker", menu._picker != null and menu._picker._index == 0):
		return
	await _right()
	host._check(device + ":locked_preview", menu._picker._index == 1 and not GameSession.can_play(GameSession.SUNSET_LEVEL))
	await host._capture(device + "-locked")
	await _choose(menu._picker._skate)
	if not await host._scene_ready(GameSession.GAMEPLAY_SCENE):
		return
	var sim: PlayerSim = host._sim()
	var progress := GameSession.progress
	var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
	if not host._check(device + ":first_mission", sim.school != null and guide.visible and guide._active == [M.ROLL]):
		return
	host._start_recording()
	await host._capture(device + "-rolling")
	_steer(1)
	await host._ticks(28)
	_steer(-1)
	var stopped: bool = await host._until(func(): return progress.completed == M.ROLL, 48)
	_steer(0)
	await host._ticks(2)
	if not host._check(device + ":brake_opens_two", stopped and guide._active == [M.LANES, M.OLLIE], host._snapshot()):
		return
	_charge(true)
	await host._ticks(18)
	host._check(device + ":meter", guide.get_node("%Charge").value == 1)
	_charge(false)
	await host._until(func(): return progress.completed & M.OLLIE, 80)
	host._check(device + ":ollie_before_lanes", guide._active == [M.LANES, M.FLIP])
	_charge(true)
	await host._ticks(18)
	if device == "touch":
		host._touch("TrickButton", false, 1, Vector2.UP * 80)
	elif device == "keyboard":
		await host._tap(KEY_1)
		_charge(false)
	else:
		_charge(false)
		await host._ticks(3)
		await _choose(null, KEY_F, JOY_BUTTON_X)
	await host._until(func(): return progress.completed & M.FLIP, 80)
	host._check(device + ":three_basics", guide._active == [M.LANES, M.GRIND, M.GRAB] and not progress.parks_open())
	_steer(-1, -1)
	var open: bool = await host._until(func(): return progress.parks_open(), 65)
	_steer(0)
	if not host._check(device + ":all_parks_open", open and "4 Parks Unlocked!" in guide.get_node("%Title").text
			and not host.get_tree().paused and guide._active.size() == 3, host._snapshot()):
		return
	await host._capture(device + "-unlocked")
	await _extras()
	host._stop_recording()
	GameSession.return_to_menu()
	await host._scene_ready(GameSession.MENU_SCENE)
	menu = host.get_tree().current_scene
	await _choose(menu.get_node("%PlayButton"))
	await _right()
	await _choose(menu._picker._skate)
	await host._scene_ready(GameSession.GAMEPLAY_SCENE)
	host._check(device + ":sunset", GameSession.pending_level_path == GameSession.SUNSET_LEVEL)


func _extras() -> void:
	var progress := GameSession.progress
	for lesson in [M.GRIND, M.CHANGE]:
		if not await host._load_level(GameSession.RAIL_LEVEL):
			return
		var sim: PlayerSim = host._sim()
		var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
		var title := guide.get_node("%Title") as Label
		await host._ticks(3)
		host._check(device + ":live_targets", "Combo 0/2000" in title.text and "Score 0/5000" in title.text)
		if device == "touch" and lesson == M.CHANGE:
			var pause := host.get_tree().current_scene.get_node("PauseMenu") as CanvasLayer
			await _choose(host.get_tree().current_scene.get_node("TouchControls")._root.pause)
			await _choose(pause._missions)
			var grid := pause._sheet.get_child(1) as GridContainer
			host._check("touch:checklist_hides_guide", not guide.visible)
			host._check("touch:all_missions_fit", grid.get_child_count() == M.NAMES.size() + 1
					and UiChrome.safe_area(host.get_viewport()).encloses(pause._sheet.get_global_rect()))
			await host._capture("extra-missions")
			await _choose(grid.get_child(M.NAMES.keys().find(M.CHANGE)))
			host._check("touch:pin_switch", progress.pinned == M.CHANGE and not host.get_tree().paused)
		_steer(1)
		_charge(true)
		var stripe := RailLine.takeoff_x(sim.rail_line.rail, sim.model.cell_w)
		await host._until(func(): return sim.state.position.x >= stripe, 150)
		host._check(device + ":rail_cue", guide._active.front() == lesson)
		_steer(0)
		_charge(false)
		await host._ticks(5)
		_charge(true)
		var mounted: bool = await host._until(func(): return sim.state.is_grinding(), 65)
		if not host._check(device + ":mount", mounted and sim.state.grind_kind == SimState.Grind.FIFTY_FIFTY, host._snapshot()):
			_charge(false)
			return
		if lesson == M.CHANGE:
			if device == "keyboard":
				host._key(KEY_K, true)
			else:
				host._hold_tweak(device == "touch", Vector2.UP)
			await host._ticks(17)
			host._check(device + ":switch_pending", sim.school.changed_grind and sim.state.grind_kind == SimState.Grind.NOSEGRIND
					and not progress.completed & M.CHANGE and "switched" in guide.get_node("%Hint").text, host._snapshot())
			await host._capture(device + "-switch", func(): return sim.state.is_grinding())
			if device == "keyboard":
				host._key(KEY_K, false)
			elif device == "pad":
				host._hold_tweak(false, Vector2.ZERO)
		else:
			await host._until(func(): return not sim.state.is_grinding(), 70)
		_charge(false)
		var landed: bool = await host._until(func(): return sim.state.is_grounded(), 95)
		host._check(device + ":land_" + M.NAMES[lesson], landed and progress.completed & lesson and progress.pinned == 0, host._snapshot())
