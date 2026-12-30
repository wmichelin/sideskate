extends RefCounted
## Use actual touch ownership, park assets and the normal follow rig for retries.

const L = preload("res://scripts/sim/skate_lesson.gd")
const STEP := SimTolerances.FIXED_DT
var f := PlayerRuntimeFixture.new()


func cases() -> Array:
	return ["thumbs", "skip", "change_device", "guide", "picker", "stencils", "resume_spot", "retry_touch",
			"again_after_landing", "retry_mid_turn", "trackpad_flip"]


func run() -> bool:
	for test in cases():
		if not call(test):
			return false
	return true


func thumbs() -> bool:
	return _play(L.BRAKE, _thumbs, true)


func _finger(id: int, down: bool, point: Vector2, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = id
	e.pressed = down
	e.position = point
	e.canceled = canceled
	f.tree.root.push_input(e, true)


func _thumbs() -> bool:
	var hud := f.main.get_node("LessonHud") as LessonHud
	var pad := f.main.get_node("TouchControls") as TouchControls
	var pause := f.main.get_node("PauseMenu")
	var mid := f.tree.root.get_visible_rect().get_center()
	var left := mid - Vector2(18, 0)
	var right := mid + Vector2(210, 100)
	hud._process(STEP)
	if hud.thumbs == null or not hud.blocks_touch(left) or not hud.blocks_touch(right) or hud.spots.visible:
		return false
	# Two taps on one side, or a single finger crossing, can't count as a pair.
	_finger(1, true, left)
	_finger(2, true, left)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = right
	f.tree.root.push_input(drag, true)
	_finger(2, false, left)
	_finger(1, false, right)
	_finger(2, true, right)
	_finger(1, true, left)
	_finger(2, false, right, true)
	_finger(1, false, left)
	if hud.thumbs == null or GameSession.progress.thumbs_seen:
		return false
	# A paused finger may never act as the missing hand after Resume.
	_finger(2, true, right)
	pause.open_pause()
	pause.close_pause()
	_finger(1, true, left)
	_finger(1, false, left)
	_finger(2, false, right)
	if hud.thumbs == null:
		return false
	_finger(2, true, mid)
	_finger(1, true, left)
	_step(12)
	if pad.steering_held() or pad.trick_held() or f.player.lesson.elapsed != 0:
		return false
	_finger(1, false, right)
	if hud.thumbs == null or GameSession.progress.thumbs_seen:
		return false
	_finger(2, false, mid)
	_step(3)
	hud._process(STEP)
	if hud.thumbs != null or not GameSession.progress.thumbs_seen or not hud.spots.visible or hud.blocks_touch(right):
		return false
	if f.player.lesson.elapsed != 0 or Input.is_action_pressed("ollie") or f.sim.state.is_airborne():
		return false
	_finger(2, true, right)
	_step(3)
	return pad.trick_held() and f.player.lesson.elapsed > 0 and f.sim.ollie_pressed


func skip() -> bool:
	return _play(L.MANUAL, _skip, true)


func _skip() -> bool:
	var hud := f.main.get_node("LessonHud") as LessonHud
	if hud.thumbs == null:
		return false
	var button := hud.thumbs.skip.get_global_rect()
	if not UiChrome.safe_area(f.tree.root).encloses(button):
		return false
	_finger(4, true, button.get_center())
	_finger(4, false, button.get_center())
	_step(2)
	return hud.thumbs == null and GameSession.progress.thumbs_seen and f.player.lesson.elapsed == 0


func change_device() -> bool:
	return _play(L.OLLIE, _take_over, true)


func _take_over() -> bool:
	var hud := f.main.get_node("LessonHud") as LessonHud
	var event := InputEventJoypadButton.new()
	event.pressed = true
	event.device = 1
	GameSession.note_device(event)
	hud._process(STEP)
	if hud.thumbs != null or not hud.spots.visible or GameSession.progress.thumbs_seen:
		return false
	var pause := f.main.get_node("PauseMenu")
	pause.open_spots()
	var ok: bool = not pause._spots.guide.visible
	pause.close_pause()
	return ok and not f.tree.paused


func guide() -> bool:
	return _play(L.MANUAL, _guide)


func _guide() -> bool:
	var hud := f.main.get_node("LessonHud") as LessonHud
	var t := f.main.get_node("TouchControls") as TouchControls
	hud._process(STEP)
	if not hud.blocks_touch(hud.spots.get_global_rect().get_center()) or not hud.blocks_touch(hud.retry.position):
		return false
	if hud.blocks_touch(Vector2(850, 410)) or hud.next.visible or f.main.get_node("TrickHud").visible:
		return false
	for device: LessonCoach.Device in LessonCoach.Device.values():
		for i in L.NAMES.size():
			var coach := LessonCoach.new(i, device)
			var text := "   ›   ".join(coach.recipe)
			var rows := hud._wrap(text, 495, 23)
			if text.is_empty() or rows.size() > 2:
				return false
			for row in rows:
				if hud._text_width(row, 23) > 495:
					print("Instruction overflow ", i, " ", device, " ", row)
					return false
	if t._pointer(2, hud.retry.get_global_rect().get_center(), true, false):
		return false
	var original := f.sim
	hud.retry.pressed.emit()
	_step(1)
	return f.player.get_sim() != original and f.player.lesson.elapsed == 0


func picker() -> bool:
	return _play(L.MANUAL, _pick)


func _pick() -> bool:
	var pause := f.main.get_node("PauseMenu")
	pause.open_spots()
	var sheet: LessonPicker = pause._spots
	var ok: bool = f.tree.paused and pause.is_open() and not pause._pause_box.visible
	ok = ok and sheet.choices.size() == 24 and sheet.choices[L.MANUAL].has_focus()
	for safe in [Rect2(0, 0, 960, 720), Rect2(98, 14, 1362, 665), Rect2(0, 0, 1280, 680)]:
		sheet.arrange(safe)
		var boxes: Array[Rect2] = []
		for button in sheet.choices + [sheet.back, sheet.guide, sheet.school, sheet.skate]:
			var rect: Rect2 = button.get_global_rect()
			if not safe.grow(0.1).encloses(rect) or button.disabled:
				ok = false
			for prev in boxes:
				if prev.intersects(rect):
					ok = false
			boxes.append(rect)
	ok = ok and sheet.guide.visible
	sheet.guide.pressed.emit()
	ok = ok and pause._thumbs != null and not sheet.visible and f.tree.paused
	pause.toggle_pause()
	ok = ok and pause._thumbs == null and sheet.visible and sheet.guide.has_focus() and f.tree.paused
	pause.toggle_pause()
	ok = ok and not f.tree.paused and not pause.is_open()
	pause.open_pause()
	pause._missions.pressed.emit()
	ok = ok and pause._spots != null and f.tree.paused
	pause.toggle_pause()
	ok = ok and pause._spots == null and pause.is_open()
	pause.close_pause()
	return ok and not f.tree.paused


func stencils() -> bool:
	for id in L.NAMES.size():
		var model := IdlCompiler.compile_text(FileAccess.get_file_as_string(L.path_for(id)))
		if model == null:
			return false
		var paint := SurfaceTool.new()
		paint.begin(Mesh.PRIMITIVE_TRIANGLES)
		LessonMarkings.new().build(paint, model, id)
		var mesh := paint.commit()
		if mesh == null or mesh.get_surface_count() != 1 or not mesh.get_aabb().size.is_finite():
			return false
	return true


func resume_spot() -> bool:
	var path := "user://test_spots_%d.cfg" % Time.get_ticks_usec()
	var p := ParkProgress.new(path)
	p.complete(SchoolMissions.ROLL)
	p.finish_match("park", 14)
	p.learn_spot(L.MANUAL)
	p.learn_spot(L.BRAKE)
	p.learn_spot(-1)
	p.learn_spot(L.NAMES.size())
	p = ParkProgress.new(path)
	var ok := not p.thumbs_seen
	p.learn_thumbs()
	p = ParkProgress.new(path)
	ok = ok and p.thumbs_seen and p.completed == SchoolMissions.ROLL and p.match_best("park") == 14
	ok = ok and p.spots == (1 | 1 << L.MANUAL) and p.next_spot() == L.CARVE
	for i in L.NAMES.size():
		p.learn_spot(i)
	ok = ok and p.next_spot() == L.BRAKE and not p.save_failed
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	return ok


func _play(id: int, check: Callable, first_visit := false, mobile_input := true) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var size := tree.root.size
	var mobile: Variant = PlatformCaps.mobile_os_override
	var saved_pad := GameSession._active_pad
	var trackpad := GameSession.using_trackpad
	GameSession._active_pad = -1
	GameSession.using_trackpad = false
	var path := GameSession.pending_level_path
	var preview := GameSession.rear_preview
	var selected := GameSession.rear_selected
	var old := GameSession.lesson_id
	var profile := GameSession.progress
	GameSession.progress = ParkProgress.new("")
	if not first_visit:
		GameSession.progress.learn_thumbs()
	GameSession.rear_preview = true
	GameSession.rear_selected = false
	GameSession.lesson_id = id
	GameSession.pending_level_path = L.path_for(id)
	PlatformCaps.mobile_os_override = mobile_input
	tree.root.size = Vector2i(1280, 720)
	var ok := f.setup(GameSession.pending_level_path)
	if ok:
		f.player.completed_tick.disconnect(f.main.get_node("SkateAudio").observe_tick)
		ok = GameSession.rear_view and not GameSession.can_change_view and check.call()
		f.player.cancel_controls()
		Input.flush_buffered_events()
	f.teardown()
	ok = ok and not GameSession.rear_selected and not GameSession.practising
	GameSession.progress = profile
	GameSession.lesson_id = old
	GameSession.rear_selected = selected
	GameSession.rear_preview = preview
	GameSession.pending_level_path = path
	tree.root.size = size
	PlatformCaps.mobile_os_override = mobile
	GameSession._active_pad = saved_pad
	GameSession.using_trackpad = trackpad
	return ok


func _step(count: int) -> void:
	for i in count:
		Input.flush_buffered_events()
		f.player._physics_process(STEP)
		f.main.get_node("TouchControls")._physics_process(STEP)


func trackpad_flip() -> bool:
	return _play(L.FLIP, _trackpad_flip, false, false)


func _trackpad_flip() -> bool:
	var hud := f.main.get_node("LessonHud") as LessonHud
	var point := Vector2(90, 95)
	f.main._trackpad_input(&"begin", point)
	hud._process(STEP)
	if "trackpad" not in hud._coach.line or "Flick →" not in hud._coach.line:
		return false
	_step(56)
	f.main._trackpad_input(&"end", point + Vector2.RIGHT * 48)
	for i in 75:
		_step(1)
		if f.player.lesson.result != L.Result.RIDING:
			break
	return f.player.lesson.result == L.Result.LANDED and GameSession.progress.spots == 1 << L.FLIP


func retry_touch() -> bool:
	return _play(L.OLLIE, _ollie)


func _ollie() -> bool:
	var t := f.main.get_node("TouchControls") as TouchControls
	var right := t.get_viewport().get_visible_rect().size * Vector2(0.8, 0.7)
	var initial := f.sim.gameplay_hash()
	t._pointer(9, right, true, false)
	for i in 120:
		_step(1)
		if f.player.lesson.result == L.Result.MISSED:
			break
	_step(1)
	if not _pose_held():
		return false
	_step(L.RETRY_TICKS - 2)
	if f.player.lesson.result != L.Result.MISSED or f.player.get_sim() != f.sim:
		return false
	_step(1)
	var fresh: PlayerSim = f.player.get_sim()
	if fresh == f.sim or fresh.model != f.sim.model or fresh.gameplay_hash() != initial:
		return false
	# The old thumb must not lift the new board, even after a delayed drag.
	t._drag(9, right + Vector2.LEFT * 108.0)
	t._pointer(9, right, false, false)
	_step(24)
	return f.player.lesson.elapsed == 0 and not f.player.last_tip.is_empty() and not GameSession.progress.spots


func again_after_landing() -> bool:
	return _play(L.OLLIE, _land)


func _land() -> bool:
	var fresh := f.sim
	var initial := fresh.gameplay_hash()
	var t := f.main.get_node("TouchControls") as TouchControls
	var right := t.get_viewport().get_visible_rect().size * Vector2(0.8, 0.7)
	t._pointer(9, right, true, false)
	_step(56)
	t._pointer(9, right, false, false)
	for i in 75:
		_step(1)
		if f.player.lesson.result != L.Result.RIDING:
			break
	if f.player.lesson.result != L.Result.LANDED or GameSession.progress.spots != 1 << L.OLLIE:
		return false
	# Still interpolate the last descent once, then stay on the ground.
	if not f.player._pose_prev.airborne or f.player._pose_curr.airborne:
		return false
	var tick := fresh.state.tick
	_step(1)
	if not _pose_held():
		return false
	_step(74)
	if fresh.state.tick != tick or not _pose_held():
		return false
	f.player.retry_lesson()
	_step(1)
	return f.player.get_sim().gameplay_hash() == initial and f.player.last_tip.is_empty()


# A stopped result must give the follow rig one position at every display phase.
func _pose_held() -> bool:
	var end: LogicalPose = f.player._pose_curr
	for phase: float in [0.0, 0.25, 0.5, 0.95]:
		var sample := LogicalPose.lerp_poses(f.player._pose_prev, end, phase)
		var position := Vector3(sample.logical_x, sample.logical_z, sample.feet_height)
		if sample.airborne != end.airborne or not position.is_equal_approx(f.sim.state.position):
			print("Result moved at ", phase, ": ", position, " expected ", f.sim.state.position)
			return false
	return true


func retry_mid_turn() -> bool:
	return _play(L.CARVE, _turn)


func _turn() -> bool:
	var t := f.main.get_node("TouchControls") as TouchControls
	var left := t.get_viewport().get_visible_rect().size * Vector2(0.2, 0.7)
	var rig := f.main.get_node("World3D/CameraRig3D") as CameraRig3D
	var rider := f.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	rider._process(STEP)
	rig._process(STEP)
	var view := rig.global_transform
	t._pointer(0, left, true, false)
	t._drag(0, left + Vector2.UP * 92)
	_step(17)
	t._drag(0, left + Vector2.RIGHT * 92)
	_step(17)
	rider._process(STEP)
	rig._process(STEP)
	if f.player.travel_direction.is_equal_approx(Vector2.RIGHT) or view.is_equal_approx(rig.global_transform):
		return false
	f.player.retry_lesson()
	_step(1)
	rider._process(STEP)
	rig._process(STEP)
	_step(60)
	return view.is_equal_approx(rig.global_transform) and f.player.travel_direction == Vector2.RIGHT \
			and f.player.lesson.elapsed == 0
