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
	var prior := GameSession.training
	var park := GameSession.selected_park
	PlatformCaps.mobile_os_override = device == "touch"
	GameSession.progress = ParkProgress.new("")
	GameSession.selected_park = GameSession.TURNTABLE_LEVEL
	await _ride()
	GameSession.progress = saved
	GameSession.training = prior
	GameSession.selected_park = park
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
		host._key(KEY_S, y > 0)


func _charge(down: bool) -> void:
	if device == "touch":
		host._touch("TrickButton", down, 1)
	elif device == "pad":
		host._pad(JOY_BUTTON_A, down)
	else:
		host._key(KEY_SPACE, down)


func _parks(menu: Control) -> void:
	if device != "touch" and menu.get_viewport().gui_get_focus_owner() != menu.get_node("%PlayButton"):
		for _i in 2:
			await _choose(null, KEY_DOWN, JOY_BUTTON_DPAD_DOWN)
	await _choose(menu.get_node("%PlayButton"))


func _training(menu: Control) -> void:
	if device != "touch" and menu.get_viewport().gui_get_focus_owner() == menu.get_node("%PlayButton"):
		for _i in 2:
			await _choose(null, KEY_UP, JOY_BUTTON_DPAD_UP)
	await _choose(menu.get_node("%TrainingButton"))


func _open_school() -> bool:
	var hud := host.get_tree().current_scene.get_node("LessonHud") as LessonHud
	await _choose(hud.spots, KEY_TAB, JOY_BUTTON_BACK)
	var picker: LessonPicker = hud.pause._spots
	if not host._check(device + ":all_spots", picker != null and picker.choices.size() == SkateLesson.NAMES.size()):
		return false
	if device != "touch":
		# Rail School is above the third card in the first row.
		for i in range(GameSession.lesson_id, SkateLesson.OLLIE):
			await _right()
		await _choose(null, KEY_UP, JOY_BUTTON_DPAD_UP)
		if not host._check(device + ":school_focus", picker.school.has_focus()):
			return false
	await _choose(picker.school)
	return await host._scene_ready(GameSession.GAMEPLAY_SCENE) and GameSession.pending_level_path == GameSession.RAIL_LEVEL


func _first_spot() -> bool:
	var hud := host.get_tree().current_scene.get_node("LessonHud") as LessonHud
	if not host._check(device + ":push_and_brake", GameSession.practising and GameSession.lesson_id == SkateLesson.BRAKE
			and hud != null and (hud.thumbs != null) == (device == "touch")):
		return false
	if device == "touch":
		host._touch("Steering", true, 0)
		await host._ticks(2)
		host._touch("TrickButton", true, 1)
		await host._ticks(2)
		host._check("touch:two_thumbs", hud.thumbs._paired and hud.player.lesson.elapsed == 0)
		host._touch("TrickButton", false, 1)
		host._touch("Steering", false, 0)
		await host._ticks(3)
		host._check("touch:thumbs_clear", hud.thumbs == null and GameSession.progress.thumbs_seen)
	_steer(0, -1)
	var gold: bool = await host._until(func(): return hud.player.lesson.in_gold(), 90)
	_steer(0, 1)
	var landed: bool = await host._until(func(): return hud.next.visible, 60)
	_steer(0)
	if not host._check(device + ":stop_in_gold", gold and landed and GameSession.progress.next_spot() == SkateLesson.CARVE, host._snapshot()):
		return false
	await host._capture(device + "-stopped")
	await _choose(hud.next)
	if not await host._scene_ready(GameSession.GAMEPLAY_SCENE):
		return false
	return host._check(device + ":advance_to_carve", GameSession.lesson_id == SkateLesson.CARVE)


func _ride() -> void:
	await host._release_all()
	host._stop_recording()
	GameSession.return_to_menu()
	if not await host._scene_ready(GameSession.MENU_SCENE):
		return
	var menu := host.get_tree().current_scene as Control
	var tutorial := menu.get_node("%TrainingButton") as Button
	host._check(device + ":tutorial_first", tutorial.text == "TUTORIAL" and tutorial.has_focus() and tutorial.get_index() == 0)
	if device == "touch":
		await host._capture("touch-tutorial-home")
	await _parks(menu)
	if not host._check(device + ":picker", menu._picker != null and menu._picker._index == 0):
		return
	await _right()
	await _right()
	host._check(device + ":free_play", menu._picker._index == 2 and GameSession.PARKS.all(GameSession.can_play))
	await host._ticks(20)
	await host._capture(device + "-picker")
	await _choose(menu._picker._back, KEY_ESCAPE, JOY_BUTTON_B)
	var cover_seen := [false]
	var on_swap := func(): cover_seen[0] = GameSession._loading.visible
	host.get_tree().scene_changed.connect(on_swap, CONNECT_ONE_SHOT)
	await _training(menu)
	if not await host._scene_ready(GameSession.GAMEPLAY_SCENE):
		return
	host._check(device + ":covered_scene_swap", cover_seen[0] and not GameSession._loading.visible)
	if not await _first_spot() or not await _open_school():
		return
	var sim: PlayerSim = host._sim()
	var progress := GameSession.training
	var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
	if not host._check(device + ":first_mission", sim.school != null and guide.visible and guide._active == M.ROLL):
		return
	host._check(device + ":roll_step", "1/3" in guide._title.text and guide._direction == Vector2.UP
			and guide._gesture.visible == (device == "touch"))
	if device == "touch":
		host._check("touch:steering_demo_left", guide._gesture.position.x < host.get_viewport().get_visible_rect().get_center().x)
	host._start_recording()
	await host._capture(device + "-rolling")
	_steer(0, -1)
	await host._ticks(28)
	host._check(device + ":brake_direction", guide._direction == Vector2.DOWN and "brake" in guide._hint.text
			and not guide._gesture.visible)
	_steer(0, 1)
	var stopped: bool = await host._until(func(): return progress.completed == M.ROLL, 48)
	_steer(0)
	await host._ticks(2)
	if not host._check(device + ":brake_suggests_ollie", stopped and guide._active == M.OLLIE, host._snapshot()):
		return
	host._check(device + ":ollie_step", "2/3" in guide._title.text and "Hold" in guide._hint.text)
	if device == "touch":
		host._check("touch:jump_demo_right", guide._gesture.visible
				and guide._gesture.position.x > host.get_viewport().get_visible_rect().get_center().x)
		await host._capture("touch-ollie-hint")
	_charge(true)
	await host._ticks(3)
	host._check(device + ":hold_until_charged", sim.ollie_charge > 0 and sim.ollie_charge < 1 and "Hold" in guide._hint.text)
	await host._ticks(15)
	host._check(device + ":meter", guide.get_node("%Charge").value == 1 and "jump" in guide._hint.text and not guide._gesture.visible)
	_charge(false)
	await host._until(func(): return progress.completed & M.OLLIE, 80)
	host._check(device + ":ollie_before_wall", guide._active == M.FLIP and progress.completed & M.OLLIE
			and "3/3" in guide._title.text and not progress.tutorial_complete())
	if device == "touch":
		host._check("touch:flip_direction", guide._gesture.visible and "Swipe" in guide._hint.text
				and guide._direction.is_equal_approx(host.get_tree().current_scene.get_node("Player").trick_axis(6)))
		await host._capture("touch-flip-hint")
	_charge(true)
	await host._ticks(18)
	if device == "touch":
		host._touch("TrickButton", false, 1, Vector2.LEFT * 80)
	elif device == "keyboard":
		await host._tap(KEY_1)
		_charge(false)
	else:
		_charge(false)
		await _choose(null, KEY_F, JOY_BUTTON_X)
	await host._ticks(4)
	host._check(device + ":clear_swipe_on_takeoff", sim.state.is_airborne() and not guide._preview.visible
			and not guide._gesture.visible and guide._direction == Vector2.ZERO)
	await host._until(func(): return progress.completed & M.FLIP, 80)
	host._check(device + ":tutorial_complete", progress.tutorial_complete() and GameSession.progress.tutorial_complete()
			and not guide._gesture.visible and guide._message.text == "Tutorial complete!")
	if device == "touch":
		await host._ticks(17)
		await host._capture("touch-tutorial-complete")
	host._check(device + ":three_basics", guide._active == M.WALL and progress.completed & M.FLIP and not progress.basics_complete())
	_steer(-1)
	await host._ticks(13)
	_steer(0, -1)
	var open: bool = await host._until(func(): return progress.basics_complete(), 130)
	_steer(0)
	if not host._check(device + ":basics_celebration", open and ("Basics complete!" in guide._queue or guide._message.text == "Basics complete!")
			and not host.get_tree().paused and guide._active == M.GRIND, host._snapshot()):
		return
	await host._capture(device + "-unlocked")
	await _extras()
	if device == "touch":
		await _spines()
	host._stop_recording()
	GameSession.return_to_menu()
	await host._scene_ready(GameSession.MENU_SCENE)
	menu = host.get_tree().current_scene
	host._check(device + ":graduate_starts_on_parks", menu.get_node("%PlayButton").has_focus())
	await _training(menu)
	if not await host._scene_ready(GameSession.GAMEPLAY_SCENE):
		return
	if not host._check(device + ":resume_spot", GameSession.lesson_id == SkateLesson.CARVE) or not await _open_school():
		return
	host._check(device + ":fresh_training", GameSession.training.completed == 0 and GameSession.progress.spines_open()
			and GameSession.can_play(GameSession.SPINE_LEVEL) and GameSession.pending_level_path == GameSession.RAIL_LEVEL)
	GameSession.return_to_menu()
	await host._scene_ready(GameSession.MENU_SCENE)
	menu = host.get_tree().current_scene
	await _parks(menu)
	host._check(device + ":remember_park", menu._picker._index == 2)
	await _choose(menu._picker._skate)
	await host._scene_ready(GameSession.GAMEPLAY_SCENE)
	host._check(device + ":school_yard", GameSession.pending_level_path == GameSession.YARD_LEVEL)


func _extras() -> void:
	var progress := GameSession.training
	for lesson in [M.GRIND, M.CHANGE]:
		if not await host._load_level(GameSession.RAIL_LEVEL):
			return
		var sim: PlayerSim = host._sim()
		var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer

		await host._ticks(3)
		host._check(device + ":single_hint", guide.visible and guide._active != 0)
		if device == "touch" and lesson == M.CHANGE:
			var pause := host.get_tree().current_scene.get_node("PauseMenu") as CanvasLayer
			await _choose(guide.missions)
			var grid := pause._sheet.get_child(1) as GridContainer
			host._check("touch:checklist_hides_guide", not guide.visible)
			host._check("touch:all_missions_fit", grid.get_child_count() == M.count(M.STREET) + 3
					and UiChrome.safe_area(host.get_viewport()).encloses(pause._sheet.get_global_rect()))
			await host._capture("extra-missions")
			await _choose(grid.get_child(M.NAMES.keys().find(M.CHANGE)))
			host._check("touch:pin_switch", progress.pinned == M.CHANGE and not host.get_tree().paused)
		_steer(0, -1)
		_charge(true)
		await host._ticks(62)
		_steer(1)
		var mounted: bool = await host._until(func(): return sim.state.is_grinding(), 65)
		_steer(0)
		host._check(device + ":curb_cue", guide._active == lesson)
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
			var wrap: bool = await host._until(func(): return sim.wrap_shift_x != 0, 240)
			host._check(device + ":unbroken_curb", wrap and sim.state.is_grinding() and sim.tricks.parts == ["Slappy"])
		_steer(-1)
		_charge(false)
		await host._ticks(3)
		_steer(0)
		var landed: bool = await host._until(func(): return sim.state.is_grounded(), 95)
		host._check(device + ":land_" + M.NAMES[lesson], landed and progress.completed & lesson and progress.pinned == 0, host._snapshot())


func _spines() -> void:
	var progress := GameSession.training
	await host._ticks(3)
	var guide := host.get_tree().current_scene.get_node("LineGuide") as CanvasLayer
	host._check("touch:next_lesson", guide._next_lesson == GameSession.SPINE_LEVEL and GameSession.can_play(GameSession.SPINE_LEVEL))
	host._stop_recording()
	await _choose(guide.missions)
	await host._until(func(): return host._sim() != null and host._sim().school.lesson == M.AIR, 90)
	# The new sim can exist while the loading cover still consumes touches.
	if not await host._scene_ready(GameSession.GAMEPLAY_SCENE):
		return
	if not host._check("touch:spines", host._sim() != null and host._sim().school.lesson == M.AIR):
		return
	host._start_recording()
	_steer(0, -1)
	await host._until(func(): return host._sim().state.is_airborne(), 150)
	await host._capture("touch-spine", func(): return host._sim().state.is_airborne())
	await host._until(func(): return progress.completed & M.TRANSFER, 80)
	_steer(0)
	host._check("touch:transfer", progress.completed & M.TRANSFER != 0)
	host._check("touch:rails_locked", not GameSession.can_play(GameSession.RAILS_LEVEL))
	progress.complete(M.AIR, 14)
	await host._ticks(3)
	guide = host.get_tree().current_scene.get_node("LineGuide")
	host._stop_recording()
	await _choose(guide.missions)
	await host._until(func(): return host._sim() != null and host._sim().school.lesson == M.RAILS, 90)
	# The new sim can exist while the loading cover still consumes touches.
	if not await host._scene_ready(GameSession.GAMEPLAY_SCENE):
		return
	if not host._check("touch:rails", host._sim() != null and host._sim().school.lesson == M.RAILS):
		return
	host._start_recording()
	guide = host.get_tree().current_scene.get_node("LineGuide")
	progress.pinned = M.CHAIN
	_steer(0, -1)
	_charge(true)
	await host._ticks(54)
	_steer(0)
	var sim: PlayerSim = host._sim()
	_charge(false)
	await host._ticks(4)
	_charge(true)
	await host._until(func(): return sim.state.is_grinding(), 60)
	var first := sim.state.tick
	await host._until(func(): return sim.tricks.stance == TrickRun.Stance.MANUAL, 300)
	host._check("touch:long_grind", sim.state.tick - first >= 225 and sim.tricks.stance == TrickRun.Stance.MANUAL)
	await host._ticks(32)
	host._check("touch:other_mission_toast", guide._active == M.CHAIN and guide._toast.visible
			and guide._message.text == M.NAMES[M.FIFTY] and guide._toast.position.y > guide._card.position.y)
	await host._capture("manual-across-gap")
	await host._until(func():
		for rail: RailSurface in sim.model.rails.values():
			if rail.x_min > sim.state.position.x and sim.state.position.x >= RailLine.takeoff_x(rail, sim.model.cell_w):
				return true
		return false, 120)
	_charge(false)
	await host._ticks(4)
	_charge(true)
	await host._until(func(): return sim.state.is_grinding(), 60)
	await host._until(func():
		return sim.state.is_grinding() and sim.model.get_rail(sim.state.grind_rail_id).x_max - sim.state.position.x < 240, 320)
	_charge(false)
	await host._until(func(): return progress.completed & M.CHAIN, 85)
	host._check("touch:linked_rails", progress.completed & M.CHAIN != 0 and not progress.pinned)
