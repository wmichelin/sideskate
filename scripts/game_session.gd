extends Node
## Holds cross-scene state for level selection and scene routing.

signal controller_disconnected(device: int, was_active: bool)

const GAMEPLAY_SCENE := "res://scenes/main.tscn"
const MENU_SCENE := "res://scenes/start_menu.tscn"
const WARM_UP_LEVEL := "res://levels/tutorial/warm_up.ssk"
const RAIL_LEVEL := "res://levels/first_line.ssk"
const RAILS_LEVEL := "res://levels/tutorial/rails.ssk"
const SPINE_LEVEL := "res://levels/tutorial/spines.ssk"
const AIR_OUT_LEVEL := "res://levels/tutorial/air_out.ssk"

const ALLEY_LEVEL := "res://levels/endless_alley.ssk"
const TURNTABLE_LEVEL := "res://levels/preview/turntable.ssk"
const YARD_LEVEL := "res://levels/school_yard.ssk"
const MALL_LEVEL := "res://levels/shopping_mall.ssk"
const PARK_LEVEL := "res://levels/skate_park.ssk"
const MEXICO_LEVEL := "res://levels/mexico.ssk"
const NYC_LEVEL := "res://levels/new_york.ssk"

const PARKS := [ALLEY_LEVEL, YARD_LEVEL, MALL_LEVEL, PARK_LEVEL, MEXICO_LEVEL, NYC_LEVEL]
var feel_index := SkateFeel.HIGH_POP if OS.has_feature("skate_preview") else -1
# Only dedicated camera playtests opt in. Normal releases never consult this preference.
const VIEW_PATH := "user://park_view.cfg"
var rear_preview := OS.has_feature("rear_preview") or (OS.is_debug_build() and "--rear-preview" in OS.get_cmdline_user_args())
var rear_selected := true
var preview_start := false
var lesson_id := -1
var practising: bool:
	get: return rear_preview and lesson_id >= 0 and daily_day < 0 and pending_level_path == SkateLesson.path_for(lesson_id)
var can_change_view: bool:
	get: return rear_preview and daily_day < 0 and is_park(pending_level_path)
var rear_view: bool:
	get: return practising or (can_change_view and rear_selected)
var selected_park := ALLEY_LEVEL
var quick_course := BridgeTrial.COURSE
var quick_line_goal := false
var timed_run := false
var _loading := preload("res://scripts/park_loading.gd").new()
var _first_park := true
# Reset the checklist on explicit entry only. Switching lessons retains the run.
var training := ParkProgress.new("")

const _WEB_FULLSCREEN_JS := """
(function () {
	var el = document.getElementById('canvas') || document.body || document.documentElement;
	var req = el.requestFullscreen || el.webkitRequestFullscreen || el.msRequestFullscreen;
	if (req) {
		var p = req.call(el);
		if (p && typeof p.catch === 'function') p.catch(function () {});
	}
})()
"""

var audio := AudioMix.new()
var stats := PlayStats.new()
var progress: ParkProgress
var daily_progress: DailyProgress
var daily_ranks := DailyRanks.new()
var daily_day := -1
var daily_spot: Dictionary = {}
var daily_replay := ""
var daily_rivals: Array = []
var daily_return_day := -1
var skater_look: SkaterLook
# TestFlight updates share the installed iOS app's data container.
var _save_prefix := "user://playtest_" if OS.has_feature("ios") and feel_index >= 0 else "user://"
var skater_path := _save_prefix + "street_skater.cfg"
var pending_level_path: String = ALLEY_LEVEL if feel_index >= 0 else ""
var _active_pad := -1
var using_gamepad: bool:
	get: return _active_pad >= 0
# Keep showing swipe directions while the other hand uses WASD.
var using_trackpad := PlatformCaps.has_trackpad_input()
var _web_fullscreen_done: bool = false


func _ready() -> void:
	PlatformCaps.configure_mobile_3d(get_window())
	add_child(_loading)
	add_child(daily_ranks)
	KeyboardFlips.register_actions()
	Input.joy_connection_changed.connect(_joy_connection_changed)
	var testing := "--report" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless"
	if rear_preview:
		if not testing and FileAccess.file_exists(VIEW_PATH):
			rear_selected = FileAccess.get_file_as_string(VIEW_PATH) != "side"
		preview_start = rear_selected
	audio.setup("" if testing else _save_prefix + "audio.cfg")
	add_child(audio)
	add_child(stats)
	stats.setup("" if testing else _save_prefix + "play_stats.json")
	get_tree().scene_changed.connect(_start_music)
	_start_music.call_deferred()
	if testing:
		skater_path = ""
	daily_progress = DailyProgress.new("" if testing else _save_prefix + "daily_")
	progress = ParkProgress.new("" if testing else _save_prefix + "park_records.cfg")
	skater_look = SkaterLook.new(daily_progress.longest, progress)
	if not testing:
		skater_look.read(skater_path, _save_prefix + "skater.cfg")
	if OS.has_feature("web"):
		# Best-effort at boot (usually blocked without a gesture).
		call_deferred("_try_web_fullscreen", false)


func is_park(path: String) -> bool:
	return path in PARKS or (rear_preview and path == TURNTABLE_LEVEL)


func switch_park_view() -> void:
	if not can_change_view:
		return
	rear_selected = not rear_selected
	if OS.has_feature("rear_preview"):
		var file := FileAccess.open(VIEW_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string("rear" if rear_selected else "side")


func _start_music() -> void:
	# An unattended release has no audio output or time to retire a looping
	# voice on exit. The headless mixer tests run in debug builds.
	if not OS.is_debug_build() and DisplayServer.get_name() == "headless":
		return
	var scene := get_tree().current_scene
	if scene != null and not audio.playing:
		audio.play()


func _joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		return
	var active := device == _active_pad
	if active:
		_active_pad = -1
	controller_disconnected.emit(device, active)


## Retain the active controller across scenes. Children that consume input
## before this autoload receives it also report their device here.
func note_device(event: InputEvent) -> void:
	if (event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.3):
		_active_pad = event.device
		using_trackpad = false
	elif (event is InputEventKey or event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		_active_pad = -1
		if event is InputEventScreenTouch or (using_trackpad and event is InputEventKey and (event.is_action("ollie")
				or event.is_action("flip") or (event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_8))):
			using_trackpad = false


func note_trackpad() -> void:
	_active_pad = -1
	using_trackpad = true


func _input(event: InputEvent) -> void:
	note_device(event)
	if _web_fullscreen_done or not OS.has_feature("web"):
		return
	var gesture := false
	if event is InputEventScreenTouch:
		gesture = (event as InputEventScreenTouch).pressed
	elif event is InputEventMouseButton:
		gesture = (event as InputEventMouseButton).pressed
	if gesture:
		_try_web_fullscreen(true)


func can_play(path: String) -> bool:
	if path == RAILS_LEVEL:
		return training.rails_open() or progress.rails_open()
	if path == SPINE_LEVEL:
		return training.spines_open() or progress.spines_open()
	return true


func restart_with_feel(index: int) -> void:
	if _loading.visible:
		return
	feel_index = index
	play_level(pending_level_path, timed_run)


func start_training() -> void:
	if rear_preview:
		play_lesson(progress.next_spot())
	else:
		start_school()


func start_school() -> void:
	if not _loading.visible:
		training = ParkProgress.new("")
		play_level(RAIL_LEVEL)


func learned_basics() -> bool:
	return progress.tutorial_complete() or (rear_preview and progress.knows_basics())


func play_lesson(id: int) -> void:
	var path := SkateLesson.path_for(id)
	if rear_preview and not path.is_empty() and daily_day < 0:
		play_level(path, false, id)


func play_level(path: String, timed := true, spot := -1) -> void:
	if _loading.visible or not can_play(path):
		return
	if path in [RAIL_LEVEL, SPINE_LEVEL, RAILS_LEVEL]:
		if path != pending_level_path:
			training.pinned = 0
	elif is_park(path):
		selected_park = path
	_try_web_fullscreen(true)
	# A headless scene has no rendered frames to wait for.
	if DisplayServer.get_name() != "headless":
		_loading.show()
		# Present the cover before synchronous resource loading can block rendering.
		await RenderingServer.frame_post_draw
	_load_scene.call_deferred(path, timed, spot)


func _load_scene(path: String, timed := false, spot := -1) -> void:
	var tree := get_tree()
	if timed_run and timed and path == pending_level_path:
		stats.play.reset()
	elif not (practising and spot >= 0):
		# A different obstacle continues the same tutorial visit.
		stats.play.leave()
	timed_run = timed and is_park(path)
	lesson_id = spot
	pending_level_path = path
	var err := tree.change_scene_to_file(GAMEPLAY_SCENE)
	if err != OK:
		_loading.hide()
		push_error("Could not open park %s (%s)" % [path, error_string(err)])
		return
	# Level Select can launch from a paused run. Resume only after removing it.
	tree.paused = false
	if not _loading.visible:
		return
	await tree.scene_changed
	# CameraRig3D follows the interpolated rider in _process. Scene readiness
	# alone can expose an unpositioned camera for one frame.
	await tree.process_frame
	await RenderingServer.frame_post_draw
	# A cold mobile renderer can still be submitting its first few park
	# frames after the first draw signal. Cover those submissions once. A
	# restart or a second park should never have to pay for them again.
	if _first_park and PlatformCaps.is_mobile_os() and not OS.has_feature("web"):
		for i in 3:
			await RenderingServer.frame_post_draw
	_first_park = false
	_loading.hide()


func can_play_daily(day: int) -> bool:
	var today := DailySpots.day_now()
	return day <= today and day > today - 90


func play_daily(day: int, replay := "", score := 0, rivals: Array = []) -> void:
	if _loading.visible or not can_play_daily(day):
		return
	if not replay.is_empty() and not DailyRun.valid_replay(replay, day, score):
		return
	daily_day = day
	daily_spot = DailySpots.for_day(day)
	daily_replay = replay
	daily_rivals = rivals
	play_level(daily_spot.path, false)


func daily_best() -> int:
	return daily_progress.record(daily_day).score if daily_day >= 0 else 0


func daily_bank(score: int, replay: String) -> void:
	if daily_day < 0 or not daily_replay.is_empty() or score <= daily_best():
		return
	if DailyRun.valid_replay(replay, daily_day, score):
		daily_progress.bank(daily_day, DailySpots.day_now(), score, replay)
		skater_look.reward_days = daily_progress.longest


func daily_back() -> void:
	return_to_menu()


func return_to_menu() -> void:
	stats.play.leave()
	if daily_day >= 0:
		daily_return_day = daily_day
		daily_day = -1
		daily_spot = {}
		daily_replay = ""
		daily_rivals = []
	timed_run = false
	lesson_id = -1
	pending_level_path = ""
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	_change_scene_deferred(MENU_SCENE)


func _try_web_fullscreen(from_gesture: bool) -> void:
	if not OS.has_feature("web") or _web_fullscreen_done:
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	JavaScriptBridge.eval(_WEB_FULLSCREEN_JS, true)
	# Browsers ignore fullscreen without a gesture; lock only after one.
	if from_gesture:
		_web_fullscreen_done = true


func _change_scene_deferred(scene_path: String) -> void:
	## Never swap scenes mid-input / mid-_ready; Escape and menu buttons both use this.
	var tree := get_tree()
	if tree == null:
		return
	tree.call_deferred("change_scene_to_file", scene_path)
