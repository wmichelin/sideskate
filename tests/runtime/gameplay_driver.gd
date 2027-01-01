extends Node
## InputMap automation of the real game. Events are submitted after the previous
## physics tick, when Godot schedules action edges for the next physics tick.
## Observations follow Player. Presentation state is read only.
const DIAGNOSTICS := preload("res://tests/support/runtime_diagnostics.gd")
const OBSERVER := preload("res://tests/runtime/physics_observer.gd")
const TEARDOWN := preload("res://tests/support/gameplay_teardown.gd")
const STORIES := [
	"air-out", "fly-out", "spine", "acid", "stick-acid", "late-shortcut", "offset-acid", "deck-transfer", "ramp-peak",
	"grind", "grinds", "grabs", "fall", "lava", "animation", "flips", "pipe-flips", "spin-landing", "manual", "reverts", "wall-return", "touch-tricks", "swipes",
	"ramp-ride", "park-load", "halfpipe", "tutorial", "creator", "speed", "trackpad",
]
const SCENARIOS := ["spawn", "gameplay", "all", "practice", "street", "styles", "trick-match"] + STORIES
const FIXTURES := "res://tests/levels/runtime/"

var report: Dictionary = {"schema_version": 1, "completed": false, "checks": [], "errors": [], "screenshots": [], "scenarios": [], "checkpoints": {}, "failure_traces": [], "recordings": []}
var _diagnostics = DIAGNOSTICS.new()
var _observer: Node
var _events: Array[InputEvent] = []
var _held_keys: Dictionary = {}
var _dest := ""
var _report_path := ""
var _wait_frames := 4
var _input_log: Array = []
var _physics_tick := 0
var _level_path := ""
var _verified_ticks := 0
var _invalid_state_reported := false
var _recording_sim: PlayerSim
var _recording_path := ""


func _ready() -> void:
	_diagnostics.start()
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -10000
	Input.use_accumulated_input = false
	_observer = OBSERVER.new()
	_observer.process_mode = Node.PROCESS_MODE_ALWAYS
	_observer.process_physics_priority = 10000
	add_child(_observer)
	# Keep this observer alive while GameSession changes the actual current scene.
	get_tree().current_scene = null
	call_deferred("_run")


func _physics_process(_delta: float) -> void:
	_physics_tick += 1


func observe_completed_tick() -> void:
	var sim := _sim()
	if sim == null:
		return
	_verified_ticks += 1
	var state := sim.state
	if not _invalid_state_reported and (not state.position.is_finite() or not state.velocity.is_finite() or not state.tangent_velocity.is_finite()):
		_invalid_state_reported = true
		_check("finite_state_every_tick", false, _snapshot())


func flush_pending_input() -> void:
	var pending := _events.duplicate()
	_events.clear()
	for event in pending:
		Input.parse_input_event(event)
		_input_log.append({"physics_tick": _physics_tick + 1, "event": event.as_text(), "pressed": event.is_pressed()})


func _run() -> void:
	var args := _parse_args()
	_report_path = str(args.get("report", ""))
	if not report.errors.is_empty():
		_finish()
		return
	var pair: String = args.get("pair", "plaza_default")
	var pose: String = args.get("pose", "spawn")
	var mode: String = args.get("mode", "3d-only")
	var scenario: String = args.get("scenario", "gameplay" if mode == "gameplay" else "spawn")
	_wait_frames = int(args.get("wait_frames", "4"))
	if pose != "spawn":
		report.errors.append("Unsupported pose '%s'; supported: spawn. Use --scenario for input-reached maneuvers." % pose)
	if mode not in ["3d-only", "pair", "gameplay"]:
		report.errors.append("Unsupported mode '%s'; supported: 3d-only, pair, gameplay" % mode)
	if scenario not in SCENARIOS:
		report.errors.append("Unsupported scenario '%s'; supported: %s" % [scenario, SCENARIOS])
	if not str(args.get("wait_frames", "4")).is_valid_int() or _wait_frames < 1 or _wait_frames > 120:
		report.errors.append("--wait-frames must be an integer in [1, 120]")
	_level_path = str(args.get("level", ""))
	if _level_path.is_empty():
		if pair != pair.get_file() or pair.contains(".."):
			report.errors.append("--pair must be a level basename; use --level for an explicit resource path")
		else:
			for directory in ["res://levels/", "res://debug_levels/"]:
				if FileAccess.file_exists(directory + pair + ".ssk"):
					_level_path = directory + pair + ".ssk"
					break
	if not (_level_path.begins_with("res://levels/") or _level_path.begins_with("res://debug_levels/") or _level_path.begins_with("res://tests/levels/")) or _level_path.contains("..") or not _level_path.ends_with(".ssk") or not FileAccess.file_exists(_level_path):
		report.errors.append("Missing or unsupported level path: %s" % _level_path)
	var out: String = args.get("out", "user://render_compare")
	if out.is_empty() or out.begins_with("--"):
		report.errors.append("--out requires a writable directory")
	if report.errors.is_empty():
		pair = _level_path.get_file().get_basename()
		_dest = "%s/%s/%s" % [out.trim_suffix("/"), pair, pose]
		if _report_path.is_empty():
			_report_path = _dest.path_join("report.json")
		var status := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dest))
		if status != OK:
			report.errors.append("Cannot create output directory %s: %s" % [_dest, error_string(status)])
		else:
			var probe := FileAccess.open(_report_path, FileAccess.WRITE)
			if probe == null:
				report.errors.append("Cannot write report %s: %s" % [_report_path, error_string(FileAccess.get_open_error())])
			else:
				var initial_text := JSON.stringify(report)
				probe.store_string(initial_text)
				probe.flush()
				var write_error := probe.get_error()
				var written_bytes := probe.get_length()
				probe.close()
				var expected_bytes := initial_text.to_utf8_buffer().size()
				if write_error != OK or written_bytes != expected_bytes:
					report.errors.append("Cannot flush initial report %s: expected %d bytes, wrote %d (%s)" % [_report_path, expected_bytes, written_bytes, error_string(write_error)])
	report.merge({"pair": pair, "pose": pose, "mode": mode, "scenario": scenario, "path": _level_path,
		"runtime": {"engine": Engine.get_version_info().string, "display": DisplayServer.get_name(), "renderer": RenderingServer.get_current_rendering_method(), "adapter": RenderingServer.get_video_adapter_name(), "window": str(DisplayServer.window_get_size()), "physics_hz": Engine.physics_ticks_per_second, "max_fps": Engine.max_fps, "debug_tools": DebugTools.available}}, true)
	if not report.errors.is_empty():
		_finish()
		return
	if DisplayServer.get_name() == "headless":
		report.errors.append("Screenshots require a rendering display; run with a supervised virtual display")
		_finish()
		return
	if scenario != "offset-acid":
		if not await _load_level(_level_path):
			_finish()
			return
		await _ticks(_wait_frames)
		await _capture("3d")
	if mode == "pair":
		await _pause_cycle()
		report["escape_ok"] = report.errors.is_empty()
	if scenario == "gameplay" or scenario == "all":
		await _gameplay()
	var stories: Array = STORIES if scenario == "all" else [scenario]
	for story in stories:
		if story not in ["spawn", "gameplay"]:
			await _story(story)
	await _release_all()
	await _frames(2)
	_finish()


func _parse_args() -> Dictionary:
	var result := {}
	var argv := OS.get_cmdline_user_args()
	var i := 0
	while i < argv.size():
		var arg := argv[i]
		if arg in ["--no-debug-tools", "--review-trick=kickflip"]:
			i += 1
			continue
		if arg not in ["--pair", "--level", "--pose", "--out", "--mode", "--wait-frames", "--scenario", "--report"]:
			report.errors.append("Unknown argument: %s" % arg)
			i += 1
			continue
		if i + 1 >= argv.size() or argv[i + 1].begins_with("--"):
			report.errors.append("Missing value for %s" % arg)
			i += 1
			continue
		var key := arg.trim_prefix("--").replace("-", "_")
		if result.has(key):
			report.errors.append("Repeated argument: %s" % arg)
		result[key] = argv[i + 1]
		i += 2
	return result


func _sim() -> PlayerSim:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var player := scene.get_node_or_null("Player")
	return player.get_sim() if player != null else null


func _load_level(path: String) -> bool:
	await _release_all()
	_stop_recording()
	var previous := _sim()
	GameSession._load_scene.call_deferred(path) # Fixture launcher. Menu stories use the public gate.
	for _i in range(180):
		await _ticks(1)
		if _sim() != null and _sim() != previous and GameSession.pending_level_path == path:
			var level := get_tree().current_scene.get_node("RampLevel") as RampLevel
			if level.level_path == path:
				var ready := _check_scene("load:" + path)
				_start_recording()
				return ready
	return _check("load:" + path, false, {"reason": "PlayerSim did not become ready within 180 physics ticks"})


func _check_scene(label: String) -> bool:
	var sim := _sim()
	if not _check(label + ":sim", sim != null):
		return false
	var state := sim.state
	_check(label + ":finite", state.position.is_finite() and state.velocity.is_finite() and state.tangent_velocity.is_finite())
	_check(label + ":owner", not state.is_grounded() or (sim.model.patches.has(state.surface_id) or sim.model.pipes.has(state.surface_id) or sim.model.ramps.has(state.surface_id) or sim.model.walls.has(state.surface_id)), _snapshot())
	var scene := get_tree().current_scene
	var visual := scene.get_node_or_null("World3D/LevelVisual3D")
	var meshes := int(visual.get("mesh_count")) if visual != null else 0
	_check(label + ":geometry", meshes > 0, {"mesh_count": meshes})
	report["mesh_count"] = meshes
	if visual != null:
		var bounds: AABB = visual.get("last_aabb")
		report["aabb"] = {"position": _vector(bounds.position), "size": _vector(bounds.size)}
	var rig := scene.get_node_or_null("World3D/CameraRig3D") as CameraRig3D
	var active := get_viewport().get_camera_3d()
	_check(label + ":camera", rig != null and active != null and active == rig._cam and rig._rear != null,
		{"active_camera": str(active.get_path()) if active != null else ""})
	if not DebugTools.available:
		_check(label + ":debug_off", get_tree().get_nodes_in_group("debug_tools").is_empty())
	return true


func _open_parks() -> void:
	await _tap(KEY_DOWN)
	await _tap(KEY_DOWN)
	_check("skate_parks_focused", get_viewport().gui_get_focus_owner() == get_tree().current_scene.get_node("%PlayButton"))
	await _tap(KEY_ENTER)


func _gameplay() -> void:
	report.scenarios.append("gameplay")
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	var first_button := get_viewport().gui_get_focus_owner()
	await _tap(KEY_S)
	_check("keyboard_menu_navigation", get_viewport().gui_get_focus_owner() != first_button)
	await _tap(KEY_W)
	_check("keyboard_menu_navigation_back", get_viewport().gui_get_focus_owner() == first_button)
	await _capture("keyboard-menu")
	await _open_parks()
	_check("keyboard_park_picker", get_tree().current_scene._picker != null)
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	_check("keyboard_menu_confirmation", _sim() != null and _sim().trick_match != null)
	if _sim() == null:
		return
	# Lose focus with a charged jump. Returning to the game must wait for
	# explicit Resume, even if the original button comes up in the meantime.
	_key(KEY_SPACE, true)
	_key(KEY_W, true)
	await _ticks(8)
	var interrupted := _sim().gameplay_hash()
	var scene := get_tree().current_scene
	scene.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_key(KEY_SPACE, false)
	_key(KEY_W, false)
	await _ticks(6)
	scene.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await _ticks(6)
	_check("interruption_freezes_match", get_tree().paused and scene.get_node("PauseMenu").is_open()
			and _sim().gameplay_hash() == interrupted and _sim().ollie_charge > 0.0)
	await _tap(KEY_SPACE)
	_check("resume_cancels_stale_charge", not get_tree().paused and _sim().state.is_grounded()
			and _sim().last_wish == Vector2.ZERO and _sim().ollie_charge == 0.0, _snapshot())
	await _load_level(FIXTURES + "flat.ssk")
	var sim := _sim()
	var start := sim.state.position
	var camera := get_tree().current_scene.get_node("World3D/CameraRig3D") as CameraRig3D
	var spawn_world := WorldSpace.logical_to_world(start.x, start.y, start.z)
	_key(KEY_W, true)
	await _ticks(24)
	_key(KEY_W, false)
	await _ticks(1)
	var speed := sim.state.tangent_velocity.x
	_check("keyboard_movement", sim.state.position.x > start.x + 80.0 and speed > 400.0, _snapshot())
	_key(KEY_S, true)
	await _ticks(12)
	_key(KEY_S, false)
	await _ticks(1)
	_check("opposite_input_brakes", sim.state.tangent_velocity.x > 0.0 and sim.state.tangent_velocity.x < speed - 100.0, _snapshot())
	_checkpoint("movement_brake")
	await _frames(3)
	await _capture("movement")
	# Check the rendered follow target after drawing. A rig's first placement
	# from its default origin is not evidence that it followed player movement.
	var target := get_tree().current_scene.get_node("World3D/PlayerVisual") as Node3D
	var current := sim.state.position
	var logical_target := WorldSpace.logical_to_world(current.x, current.y, current.z)
	var actual_focus := camera._focus_point()
	var follow_error := actual_focus.distance_to(target.global_position)
	var pose_error := target.global_position.distance_to(logical_target)
	var max_pose_lag := sim.max_speed * SimTolerances.FIXED_DT / WorldSpace.LOGIC_PER_METER + 0.02
	_check("camera_follows_movement",
		camera.global_position.is_finite() and target.global_position.is_finite()
		and absf(target.global_position.x - spawn_world.x) > 0.8
		and follow_error < 0.02 and pose_error <= max_pose_lag
		and camera._cam.is_position_in_frustum(logical_target) and -camera._cam.global_basis.z.x < -0.85,
		{"spawn_world": _vector(spawn_world), "logical_target": _vector(logical_target),
		"presented_target": _vector(target.global_position), "actual_focus": _vector(actual_focus),
		"follow_error": follow_error, "pose_error": pose_error, "max_pose_lag": max_pose_lag})
	await _load_level(FIXTURES + "flat.ssk")
	sim = _sim()
	var grounded := sim.state.is_grounded()
	_key(KEY_SPACE, true)
	await _ticks(18)
	var charge := sim.ollie_charge
	_key(KEY_SPACE, false)
	await _ticks(1)
	_checkpoint("ollie_release")
	_check("fully_charged_ollie_release", grounded and charge >= 0.999 and sim.state.is_airborne() and sim.state.velocity.z > 0 and not sim.ollie_available, {"charge": charge, "state": _snapshot()})
	await _capture("ollie")
	await _pause_cycle()
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	first_button = get_viewport().gui_get_focus_owner()
	_pad(JOY_BUTTON_DPAD_DOWN, true)
	await _ticks(1)
	_pad(JOY_BUTTON_DPAD_DOWN, false)
	await _ticks(1)
	_check("pad_menu_navigation", get_viewport().gui_get_focus_owner() != first_button)
	await _capture("pad-menu")
	_pad(JOY_BUTTON_DPAD_DOWN, true)
	await _ticks(1)
	_pad(JOY_BUTTON_DPAD_DOWN, false)
	await _ticks(2)
	_pad(JOY_BUTTON_A, true)
	await _ticks(1)
	_pad(JOY_BUTTON_A, false)
	await _ticks(3)
	_pad(JOY_BUTTON_A, true)
	await _ticks(1)
	_pad(JOY_BUTTON_A, false)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	_check("pad_menu_confirmation", _sim() != null)
	if _sim() != null:
		await _load_level(FIXTURES + "flat.ssk")
		var before := _sim().state.position
		_axis(JOY_AXIS_LEFT_Y, -1.0, 1)
		await _ticks(20)
		_axis(JOY_AXIS_LEFT_Y, 0.0, 1)
		await _ticks(1)
		_checkpoint("pad_movement")
		_check("pad_axis_movement", _sim().state.position.x > before.x + 50, _snapshot())


func _pause_cycle() -> void:
	var sim := _sim()
	if sim == null:
		_check("pause_sim_available", false)
		return
	await _tap(KEY_ESCAPE)
	var pause := get_tree().current_scene.get_node_or_null("PauseMenu")
	if not _check("escape_pauses", get_tree().paused and pause != null and pause.is_open()):
		return
	var before := _snapshot()
	var hash_before := sim.gameplay_hash()
	await _ticks(12)
	_check("pause_freezes_tick_and_state", _snapshot() == before and sim.gameplay_hash() == hash_before, {"before": before, "after": _snapshot()})
	await _capture("paused")
	await _tap(KEY_ESCAPE)
	_check("escape_resumes", not get_tree().paused and not pause.is_open())
	var tick := sim.state.tick
	await _ticks(3)
	_check("resume_advances_sim", sim.state.tick >= tick + 3)
	await _tap(KEY_ESCAPE)
	pause.get_node("%ControlsButton").grab_focus()
	await _tap(KEY_ENTER)
	_check("pause_controls_open", pause._controls_panel != null and pause._controls_panel.visible)
	await _capture("controls")
	await _tap(KEY_ESCAPE)
	_check("controls_back_stays_paused", get_tree().paused and (pause._controls_panel == null or not pause._controls_panel.visible))
	pause.get_node("%LevelSelectButton").grab_focus()
	await _tap(KEY_ENTER)
	_check("pause_picker_open", get_tree().paused and pause._picker != null)
	await _tap(KEY_RIGHT)
	await _tap(KEY_ESCAPE)
	_check("picker_back_stays_paused", get_tree().paused and pause._picker == null and _sim() == sim)
	pause.get_node("%QuitButton").grab_focus()
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.MENU_SCENE)
	_check("quit_returns_to_menu", not get_tree().paused and get_tree().current_scene.scene_file_path == GameSession.MENU_SCENE)
	await _capture("returned-menu")
	await _open_parks()
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	_check("menu_reload", _sim() != null)
	var loaded := _sim()
	await _tap(KEY_ESCAPE)
	get_tree().current_scene.get_node("PauseMenu/%LevelSelectButton").grab_focus()
	await _tap(KEY_ENTER)
	await _tap(KEY_RIGHT)
	var target := GameSession.selected_park
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	_check("pause_launches_park", _sim() != loaded and _sim() != null and not get_tree().paused
			and GameSession.pending_level_path == target)


func _story(story: String) -> void:
	report.scenarios.append(story)
	match story:
		"trick-match":
			await _match_story()
		"speed":
			await _speed_story()
		"air-out", "fly-out", "spine":
			await _pipe_story(story)
		"acid", "stick-acid", "late-shortcut", "deck-transfer":
			await _deck_transfer_story(story)
		"offset-acid":
			await _offset_acid_story()
		"ramp-peak":
			await _ramp_story()
		"ramp-ride":
			await _ramp_ride_story()
		"halfpipe":
			await _halfpipe_story()
		"park-load":
			await _park_load_story()
		"grabs":
			await _grabs_story()
			PlatformCaps.clear_overrides()
		"grinds":
			await _grinds_story()
			PlatformCaps.clear_overrides()
		"grind":
			await _grind_story()
		"fall":
			await _fall_story()
		"lava":
			await _lava_story()
		"flips":
			await _flip_story()
		"pipe-flips":
			await _pipe_flip_story()
		"animation":
			await _animation_story()
		"styles":
			await _style_story()
		"street":
			await _street_story()
		"creator":
			await _creator_story()
		"manual":
			await _manual_story()
		"reverts":
			await _revert_story()
			for touch in [false, true]:
				await _charged_revert_story(touch)
			PlatformCaps.clear_overrides()
		"spin-landing":
			await _spin_landing_story()
		"tutorial", "practice":
			for device in ["keyboard", "pad", "touch"]:
				await preload("res://tests/runtime/first_line_story.gd").new().run(self, device)
		"wall-return":
			await _wall_return_story()
		"trackpad":
			await _trackpad_story()
		"swipes", "touch-tricks":
			# Exercise the phone UI with real indexed screen touches on the desktop runner.
			PlatformCaps.mobile_os_override = true
			if story == "swipes":
				await _swipe_story()
			else:
				await _touch_tricks_story()
			PlatformCaps.clear_overrides()


## Play the seeded single shown by the HUD, including grabs that need an ollie first.
func _match_single(device: String, choice := 0) -> void:
	var game := _sim().trick_match
	var shown := game.calls.duplicate()
	var target := game.prompt(choice)
	var before := game.cleared
	var flip := TrickRun.TOUCH_FLIPS.find(TrickRun.NAMES.find(target))
	var grab := TrickRun.AIR_GRABS.find(TrickRun.GRAB_NAMES.find(target))
	var slot := maxi(flip, grab)
	var axis: Vector2 = get_tree().current_scene.get_node("Player").trick_axis(slot) if slot >= 0 else Vector2.ZERO
	match device:
		"pad": _pad(JOY_BUTTON_A, true)
		"touch": _touch("TrickButton", true, 1)
		"keyboard": _key(KEY_SPACE, true)
	await _ticks(16)
	match device:
		"pad":
			_pad(JOY_BUTTON_A, false)
			if grab >= 0:
				await _ticks(3)
			_axis(JOY_AXIS_RIGHT_X, axis.x)
			_axis(JOY_AXIS_RIGHT_Y, axis.y)
			await _ticks(2)
			_axis(JOY_AXIS_RIGHT_X, 0.0)
			_axis(JOY_AXIS_RIGHT_Y, 0.0)
		"touch":
			if grab >= 0:
				_touch("TrickButton", false, 1)
				await _ticks(3)
				_touch("TrickButton", true, 1)
			_touch("TrickButton", false, 1, axis * 90)
		"keyboard":
			if flip >= 0:
				await _tap(KEY_1 + KeyboardFlips.SECTORS.find(flip))
			_key(KEY_SPACE, false)
			if grab >= 0:
				await _ticks(3)
				await _tap(KEY_1 + KeyboardFlips.SECTORS.find(grab))
	_check("match:" + device, await _until(func(): return game.cleared == before + 1, 65), {"target": target})
	var after := game.calls.duplicate()
	for card in TrickMatch.SLOTS:
		_check("match:%s:refill_%d" % [device, card], (after[card] != shown[card]) == (card == choice),
				{"calls": shown, "chosen": choice, "after": after})


func _match_story() -> void:
	await _release_all()
	_stop_recording()
	GameSession.selected_park = GameSession.ALLEY_LEVEL
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	await _open_parks()
	await _capture("match-picker")
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	var sim := _sim()
	if not _check("match:default", sim != null and sim.trick_match != null):
		return
	var game := sim.trick_match
	_start_recording()
	await _ticks(6)
	_check("match:clock_before_input", game.ticks_left == 3600 - sim.state.tick and game.ticks_left < 3600)
	await _capture("match-start")
	await _tap(KEY_ESCAPE)
	var remaining := game.ticks_left
	await _ticks(12)
	_check("match:pause", get_tree().paused and game.ticks_left == remaining)
	await _tap(KEY_ESCAPE)
	var canvas := RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS
	var before := RenderingServer.get_rendering_info(canvas)
	# Choose the second call first. The touch player can still take the first.
	await _match_single("pad", 1)
	await _ticks(4)
	await _capture("match-pad")
	if RenderingServer.get_rendering_device() != null:
		var after := RenderingServer.get_rendering_info(canvas)
		_check("match:first_trick_no_canvas_compilation", after == before,
				{"before": before, "after": after})
	PlatformCaps.mobile_os_override = true
	await _ticks(3)
	await _match_single("touch")
	await _ticks(2)
	await _capture("match-touch")
	PlatformCaps.clear_overrides()
	_check("match:park_prompt", game.cleared == 2 and game.prompt(2) in game.obstacles)
	await _capture("match-obstacle")
	await _ticks(game.ticks_left + 2)
	_check("match:results", get_tree().paused and game.ticks_left == 0 and sim.state.tick == 3600
			and GameSession.progress.match_best(sim.model.name) == 2)
	await _capture("match-results")
	_stop_recording()
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	_check("match:retry", not get_tree().paused and _sim() != sim and _sim().trick_match.cleared == 0)
	await _match_single("keyboard")
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	await _open_parks()
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	_check("match:free_skate", _sim() != null and _sim().trick_match == null)


func _speed_story() -> void:
	if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
		return
	var sim := _sim()
	var effects := get_tree().current_scene.get_node("TrickEffects")
	_key(KEY_SPACE, true)
	await _ticks(6)
	_check("speed:gentle_push", sim.ollie_charge > 0.0 and sim.state.tangent_velocity.x > 0.0
			and sim.state.tangent_velocity.x < sim.max_speed * 0.5 and effects._speed_direction == 0.0)
	var reached := await _until(func(): return sim.state.tangent_velocity.x >= sim.max_speed, 140)
	_check("speed:cap", reached and effects._speed_direction == 1.0, _snapshot())
	await _ticks(30)
	await _capture("top-speed", func(): return sim.state.tangent_velocity.x == sim.max_speed)
	_key(KEY_S, true)
	await _ticks(2)
	_check("speed:braking", sim.state.tangent_velocity.x < sim.max_speed and effects._speed_direction == 0.0)
	await _ticks(80)
	_check("speed:reverse", sim.state.tangent_velocity.x < 0.0 and effects._speed_direction != 0.0)
	await _ticks(20)
	_key(KEY_S, false)
	_key(KEY_SPACE, false)


func _wall_return_story() -> void:
	if not await _load_level("res://debug_levels/layered_demo.ssk"):
		return
	var sim := _sim()
	# Carve toward the near end, ollie over the upper pipe and turn back
	# across the lower bowl to hit the middle deck span squarely.
	_key(KEY_SPACE, true)
	_key(KEY_A, true)
	await _ticks(16)
	_key(KEY_A, false)
	await _ticks(15)
	_key(KEY_SPACE, false)
	var reached := await _until(func(): return sim.state.is_grounded() and sim.state.position.z < 0.01, 100)
	if not _check("wall_return:lower_bowl", reached and sim.state.alive and not sim.state.falling, _snapshot()):
		return
	_key(KEY_A, true)
	await _ticks(54)
	_key(KEY_A, false)
	reached = await _until(func(): return sim.state.is_hanging() and sim.model.walls.has(sim.model.edges[sim.state.hang_edge_id].from_surface_id), 180)
	_check("wall_return:deck_backed_air_out", reached and not sim.state.falling, _snapshot())
	if not reached:
		return
	var wall_id: String = sim.model.edges[sim.state.hang_edge_id].from_surface_id
	_check("wall_return:middle_span", sim.state.position.y > 799.0 and sim.state.position.y < 1316.0,
		_snapshot())
	await _capture("wall-return-air")
	reached = await _until(func(): return sim.state.is_grounded(), 120)
	_check("wall_return:source_wall_without_fall", reached and sim.state.surface_id == wall_id
		and not sim.state.falling and sim.state.tangent_velocity.x < -100.0, _snapshot())
	_checkpoint("wall_return_remount")
	await _capture("wall-return-contact")
	var safe := true
	var floor_reached := false
	for tick in 90:
		await _ticks(1)
		safe = safe and sim.state.alive and not sim.state.falling
		if sim.state.is_grounded() and sim.state.position.z < 0.01:
			floor_reached = true
			break
	_check("wall_return:roll_away_without_fall", safe and floor_reached, _snapshot())
	_checkpoint("wall_return_floor")
	await _capture("wall-return-floor")


func _landing_yaws() -> Vector2:
	var player := get_tree().current_scene.get_node("Player")
	var pose: LogicalPose = player._pose_curr
	return Vector2(pose.facing_yaw + (PI if pose.facing_h < 0 else 0.0), pose.board_yaw)


func _check_roll_away_gaze(label: String) -> void:
	var presenter := get_tree().current_scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var rig := presenter._skater_skeleton
	# The face points down +Z in the bind pose. Check the rendered head,
	# including mirrored stance, against actual roll on these flat exits.
	var head := Skateboard.marker_rotation(rig, rig.find_bone("head"))
	var gaze := (rig.global_basis * head * Vector3.BACK).normalized()
	var speed := _sim().state.tangent_velocity.x
	var travel := WorldSpace.logical_velocity_to_world(speed, 0.0, 0.0).normalized()
	_check(label + ":gaze", gaze.dot(travel) > 0.55, {"gaze": str(gaze), "travel": str(travel)})


func _click_at(point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = get_viewport().get_final_transform() * point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		_events.append(event)
		await _ticks(2)


func _style_story() -> void:
	await _release_all()
	_stop_recording()
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	_check("styles:home_actions", get_tree().current_scene._home.size() == 6)
	GameSession.selected_park = GameSession.PARKS[0]
	await _click_at(Vector2(148, 425))
	await _ticks(4)
	var menu := get_tree().current_scene
	for path: String in GameSession.PARKS:
		if not _check("styles:picker", menu._picker != null):
			return
		var texture: Texture2D = menu._picker._preview.texture
		_check("styles:preview:" + path, texture != null and texture.resource_path == "res://assets/street/" + path.get_file().get_basename() + ".jpg")
		if path == GameSession.NYC_LEVEL:
			await _ticks(24)
			await _capture("picker-street")
		await _click_at(Vector2(707, 645))
		await _frames(2)
	await _click_at(Vector2(904, 80))
	_check("styles:grid", menu._picker._grid.visible and menu._picker._grid.get_child_count() == GameSession.PARKS.size())
	await _click_at(Vector2(1024, 490))
	_check("styles:jump", GameSession.selected_park == GameSession.NYC_LEVEL and menu._picker._page.visible)
	await _click_at(Vector2(1120, 72))
	await _creator_story()


func _street_story() -> void:
	await _release_all()
	_stop_recording()
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	await _ticks(55)
	await _capture("home-street")
	var menu := get_tree().current_scene
	_check("street:idle", menu._rider._player.current_animation == &"street_idle")
	_touch("TrickButton", true, 0)
	await _ticks(1)
	for i in range(1, 91):
		_drag_to_button("TrickButton", 0, Vector2(128.0 * sin(TAU * i / 90.0), 0))
		await _ticks(1)
		if i == 22:
			_check("street:turn", menu._rider._yaw > 50)
	_touch("TrickButton", false, 0)
	await _ticks(6)
	_check("street:rotate_returns", menu._creator == null and absf(menu._rider._yaw) < 0.01, {"yaw": menu._rider._yaw})
	await _click_at(Vector2(955, 670))
	await _ticks(20)
	if not await _load_level("res://tests/levels/legacy/harbor_yard.ssk"):
		return
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	_pad(JOY_BUTTON_A, true)
	await _ticks(20)
	await _capture("harbor")
	var sim := _sim()
	await _ticks(2)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	_pad(JOY_BUTTON_A, false)
	await _ticks(3)
	_pad(JOY_BUTTON_A, true)
	var mounted := await _until(func(): return sim.state.is_grinding(), 100)
	if _check("street:grind", mounted, _snapshot()):
		_hold_tweak(false, Vector2(-1, -1).normalized())
		await _ticks(12)
		await _capture("harbor-grind")
		await _ticks(36)
		_hold_tweak(false, Vector2.ZERO)
	_pad(JOY_BUTTON_A, false)
	await _ticks(50)


func _creator_story() -> void:
	await _release_all()
	_stop_recording()
	var saved := GameSession.skater_look
	var path := GameSession.skater_path
	GameSession.skater_path = ""
	GameSession.return_to_menu()
	await _scene_ready(GameSession.MENU_SCENE)
	var menu := get_tree().current_scene
	_touch("TrickButton", true, 0)
	_drag_to_button("TrickButton", 0, Vector2(75, 0))
	_touch("TrickButton", false, 0)
	await _ticks(2)
	_check("creator:drag_on_home", menu._creator == null and menu._rider._yaw > 10)
	_touch("UpperRight", true, 0)
	_touch("TrickButton", true, 1)
	_drag_to_button("TrickButton", 1, Vector2(0, 136))
	_touch("TrickButton", false, 1)
	_touch("UpperRight", false, 0)
	await _ticks(3)
	_check("creator:pinch_does_not_open", menu._creator == null and menu._rider.zoom > 1.5)
	await _click_at(Vector2(956, 310))
	await _ticks(22)
	_check("creator:tap_keeps_view", menu._creator != null and menu._rider.zoom > 1.5 and menu._rider._yaw > 10)
	var yaw: float = menu._rider._yaw
	await _click_at(Vector2(300, 155))
	await _click_at(Vector2(180, 280))
	await _ticks(16)
	_check("creator:face_stays_close", menu._rider.zoom > 1.5)
	await _click_at(Vector2(390, 155))
	await _ticks(16)
	_check("creator:outfit_framed", menu._rider.zoom == 1.0 and menu._rider._yaw == yaw)
	for y in [280, 401, 516]:
		await _click_at(Vector2(860, 665))
		_check("creator:zoom_again_%d" % y, menu._rider.zoom > 2.0)
		await _click_at(Vector2(180, y))
		await _ticks(16)
		_check("creator:wide_%d" % y, menu._rider.zoom == 1.0 and menu._rider._yaw == yaw)
	await _capture("creator-outfit")
	await _click_at(Vector2(130, 155))
	await _click_at(Vector2(1008, 668))
	await _click_at(Vector2(510, 69))
	await _capture("creator")
	await _click_at(Vector2(860, 675))
	for i in 2:
		await _click_at(Vector2(540, 390))
	await _capture("creator-curls")
	await _click_at(Vector2(540, 390))
	for i in 3:
		await _click_at(Vector2(540, 280))
	await _click_at(Vector2(301, 155))
	await _click_at(Vector2(358, 405))
	await _capture("creator-braids")
	await _click_at(Vector2(130, 155))
	await _click_at(Vector2(540, 390))
	await _click_at(Vector2(540, 280))
	await _click_at(Vector2(300, 510))
	await _capture("creator-goofy")
	await _click_at(Vector2(523, 155))
	await _click_at(Vector2(306, 300))
	_check("creator:board_closeup", menu._rider._design == BoardGraphics.KOI and not menu._rider._rider.visible)
	await _capture("creator-board")
	await _click_at(Vector2(860, 675))
	await _click_at(Vector2(750, 670))
	_check("creator:board_rotate_zoom", menu._rider.zoom > 2 and menu._rider._yaw < 0)
	await _click_at(Vector2(1008, 668))
	await _click_at(Vector2(440, 653))
	var look := GameSession.skater_look
	_check("creator:saved", look.goofy and look.choices.Cut == 4 and look.choices.Hat == 0
			and look.choices.Deck == BoardGraphics.KOI and menu._rider._rider.visible, look.choices)
	if await _load_level("res://tests/levels/legacy/sunset.ssk"):
		var visual := get_tree().current_scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
		var deck := visual._board.get_child(0) as MeshInstance3D
		var print_material := deck.get_active_material(0) as ShaderMaterial
		_check("creator:graphic_in_park", print_material.get_shader_parameter("graphic") == BoardGraphics.sheet(look.choices.Deck))
		_key(KEY_SPACE, true)
		await _ticks(18)
		_key(KEY_SPACE, false)
		_key(KEY_F, true)
		await _ticks(2)
		_key(KEY_F, false)
		await _ticks(10)
		await _capture("goofy-flip", func(): return _sim().tricks.active == TrickRun.Kind.KICKFLIP)
		_key(KEY_SPACE, true)
		await _ticks(55)
		await _capture("goofy-manual", func(): return _sim().tricks.stance == TrickRun.Stance.MANUAL)
		_key(KEY_SPACE, false)
		await _ticks(52)
	GameSession.skater_path = path
	GameSession.skater_look = saved


func _manual_story() -> void:
	if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
		return
	var sim := _sim()
	_key(KEY_SPACE, true)
	await _ticks(18)
	var effects := get_tree().current_scene.get_node("TrickEffects")
	_check("manual:charge_only", sim.tricks.stance == TrickRun.Stance.RIDE and not effects._manual)
	_key(KEY_SPACE, false)
	_key(KEY_F, true)
	await _ticks(3)
	_key(KEY_F, false)
	_key(KEY_SPACE, true)
	var reached := await _until(func(): return sim.state.is_grounded(), 80)
	_check("manual:flat", reached and sim.tricks.parts == ["Kickflip", "Manual"]
			and sim.tricks.award == 0 and sim.tricks.stance == TrickRun.Stance.MANUAL, _snapshot())
	_check("manual:tracks", effects._manual)
	_check("manual:no_scuff", not get_tree().current_scene.get_node("SkateAudio/Scuff").playing)
	var player := get_tree().current_scene.get_node("Player")
	_check("manual:two_wheel_contact", player._pose_prev.airborne
			and player._pose_prev.manual_pitch < deg_to_rad(-8.0)
			and player._pose_curr.manual_pitch < deg_to_rad(-13.0))
	var start_z := sim.state.position.y
	_key(KEY_A, true)
	await _ticks(7)
	_check("manual:steer_left", sim.state.position.y > start_z and player._pose_curr.depth_roll > deg_to_rad(2.0)
			and sim.tricks.stance == TrickRun.Stance.MANUAL, _snapshot())
	_key(KEY_A, false)
	_key(KEY_D, true)
	await _ticks(14)
	_check("manual:steer_right", sim.state.tangent_velocity.y < 0.0 and player._pose_curr.depth_roll < deg_to_rad(-3.0)
			and sim.tricks.stance == TrickRun.Stance.MANUAL, _snapshot())
	_key(KEY_D, false)
	await _ticks(14)
	_check("manual:level", absf(player._pose_curr.depth_roll) < deg_to_rad(0.5))
	_skater_pose("tail_balance", SkaterAnimationController.MANUAL)
	await _capture("manual", func(): return sim.tricks.stance == TrickRun.Stance.MANUAL)
	_key(KEY_SPACE, false)
	await _ticks(3)
	_check("manual:release", sim.state.is_airborne() and sim.tricks.stance == TrickRun.Stance.RIDE
			and not effects._manual, _snapshot())
	_key(KEY_SPACE, true)
	reached = await _until(func(): return sim.state.velocity.z < 0.0 and player._pose_curr.manual_pitch < deg_to_rad(-8.0), 60)
	_check("manual:prepare_again", reached)
	_key(KEY_SPACE, false)
	reached = await _until(func(): return sim.state.is_grounded(), 90)
	_check("manual:bank", reached and sim.tricks.parts == ["Kickflip", "Manual", "Ollie"]
			and sim.tricks.award == 300, _snapshot())
	_check("manual:unheld_lands_level", is_zero_approx(player._pose_curr.manual_pitch))
	await _ticks(20)

	if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
		return
	sim = _sim()
	_key(KEY_S, true)
	reached = await _until(func(): return sim.model.pipes.has(sim.state.surface_id) and sim.state.u > 0.70, 120)
	_key(KEY_S, false)
	if not _check("revert:climb", reached, _snapshot()):
		return
	reached = await _until(func(): return sim.state.is_hanging(), 60)
	if not _check("revert:air_out", reached, _snapshot()):
		return
	await _ticks(4)
	_key(KEY_F, true)
	await _ticks(3)
	_key(KEY_F, false)
	_key(KEY_SPACE, true)
	reached = await _until(func(): return sim.state.is_grounded(), 95)
	if not _check("revert:contact", reached and sim.tricks.parts == ["Indy", "Revert"]
			and sim.tricks.stance == TrickRun.Stance.REVERT and sim.tricks.half_turns == 0, _snapshot()):
		return
	_check("revert:level_pivot", is_zero_approx(get_tree().current_scene.get_node("Player")._pose_curr.manual_pitch))
	var audio := get_tree().current_scene.get_node("SkateAudio") as SkateAudio
	var scuff := audio.get_node("Scuff") as AudioStreamPlayer
	var impact := audio.get_node("Impact") as AudioStreamPlayer
	_check("revert:scuff_over_landing", scuff.playing and impact.playing
			and impact.stream == audio.landing and scuff.volume_db < impact.volume_db)
	var start := _landing_yaws()
	var previous := start
	var step := 0.0
	for i in 32:
		await _ticks(1)
		var yaw := _landing_yaws()
		step = maxf(step, maxf(absf(angle_difference(yaw.x, previous.x)), absf(angle_difference(yaw.y, previous.y))))
		previous = yaw
	_check("revert:continuous", step < 0.3 and absf(angle_difference(previous.x, start.x + PI)) < 0.01
			and absf(angle_difference(previous.y, start.y + PI)) < 0.01, {"step": step, "from": start, "to": previous})
	_check("revert:manual", sim.tricks.stance == TrickRun.Stance.MANUAL and sim.state.facing == "r"
			and sim.tricks.parts == ["Indy", "Revert", "Manual"] and sim.ollie_charge == 1.0, _snapshot())
	_check("revert:scuff_finished", not scuff.playing)
	await _capture("revert-manual", func(): return sim.tricks.stance == TrickRun.Stance.MANUAL)
	_check_roll_away_gaze("revert")
	await _ticks(14)
	_key(KEY_SPACE, false)
	await _ticks(5)
	_check("revert:pop", sim.state.is_airborne() and sim.state.velocity.x > 0.0, _snapshot())
	await _ticks(52)


func _revert_story() -> void:
	for key in [KEY_LEFT, KEY_RIGHT]:
		if not await _load_level(FIXTURES + "spine.ssk"):
			return
		var sim := _sim()
		var direction := 1.0 if key == KEY_LEFT else -1.0
		var label := "revert_ccw" if direction > 0 else "revert_cw"
		_key(KEY_W, true)
		_key(KEY_SPACE, true)
		var climbed := await _until(func(): return sim.model.pipes.has(sim.state.surface_id) and sim.state.u > 0.65, 110)
		_key(KEY_W, false)
		if not _check(label + ":climb", climbed and await _until(func(): return sim.state.is_hanging(), 30), _snapshot()):
			return
		_key(key, true)
		await _ticks(25)
		_key(key, false)
		_check(label + ":release", sim.state.is_airborne() and sim.state.spin_yaw * direction > PI, _snapshot())
		var landed := await _until(func(): return sim.state.is_grounded(), 100)
		if not _check(label + ":contact", landed and sim.tricks.stance == TrickRun.Stance.REVERT, _snapshot()):
			return
		var previous := _landing_yaws()
		var total := Vector2.ZERO
		var backwards := 0.0
		for i in 32:
			await _ticks(1)
			var current := _landing_yaws()
			var delta := direction * Vector2(angle_difference(previous.x, current.x), angle_difference(previous.y, current.y))
			backwards = minf(backwards, minf(delta.x, delta.y))
			total += delta
			previous = current
		_check(label + ":rider_and_board", backwards > -0.001 and total.x > PI * 0.85 and total.y > PI * 0.85
				and sim.tricks.stance == TrickRun.Stance.MANUAL, {"backwards": backwards, "turn": total})
		await _capture(label)
		_key(KEY_SPACE, false)


func _charged_revert_story(touch: bool) -> void:
	PlatformCaps.mobile_os_override = touch
	if not await _load_level(FIXTURES + "flat.ssk"):
		return
	var sim := _sim()
	var label := "charged_revert_touch" if touch else "charged_revert_pad"
	if touch:
		_touch("TrickButton", true, 1)
	else:
		_pad(JOY_BUTTON_A, true)
	await _ticks(22)
	await _ground_sweep(touch, 1 if touch else -1)
	_check(label + ":turn", sim.tricks.turn == TrickRun.Turn.FLAT_REVERT and sim.state.is_grounded(), _snapshot())
	_skater_pose(label, SkaterAnimationController.CHARGE_HOLD)
	await _ticks(26)
	_check(label + ":held", sim.tricks.score == 100 and sim.ollie_charge == 1.0
			and sim.tricks.stance == TrickRun.Stance.RIDE and sim.state.is_grounded(), _snapshot())
	if touch:
		_touch("TrickButton", false, 1)
	else:
		_pad(JOY_BUTTON_A, false)
	await _ticks(3)
	_check(label + ":pop", sim.state.is_airborne() and sim.tricks.active == TrickRun.Kind.OLLIE, _snapshot())


func _arrow_spin_story() -> void:
	for key in [KEY_LEFT, KEY_RIGHT, KEY_A, KEY_D]:
		if not await _load_level(FIXTURES + "spin_landing.ssk"):
			return
		var sim := _sim()
		var side := -1.0 if key in [KEY_LEFT, KEY_A] else 1.0
		var label := "arrow:" + OS.get_keycode_string(key)
		_key(KEY_SPACE, true)
		await _ticks(15)
		_key(key, true)
		await _ticks(3)
		_check(label + ":ground", sim.last_wish.y * side < 0.0 and sim.state.tangent_velocity.y * side < 0.0, _snapshot())
		_key(KEY_SPACE, false)
		await _ticks(3)
		var speed := sim.state.velocity.x
		var reached := await _until(func(): return absf(sim.state.spin_yaw) >= PI, 35)
		_check(label + ":spin_only", reached and sim.state.is_airborne() and sim.last_wish.x == 0.0
				and sim.state.spin_yaw * side < 0.0 and is_equal_approx(speed, sim.state.velocity.x), _snapshot())
		_key(key, false)
		var yaw := sim.state.spin_yaw
		await _ticks(3)
		_check(label + ":stop", sim.state.spin_yaw == yaw and sim.state.is_airborne(), _snapshot())
		var landed := await _until(func(): return sim.state.is_grounded(), 65)
		_check(label + ":land", landed and not sim.state.falling and sim.tricks.half_turns == 1, _snapshot())


func _ollie_axes_story() -> void:
	for axis in [-1.0, 1.0]:
		if not await _load_level(FIXTURES + "spin_landing.ssk"):
			return
		var sim := _sim()
		var label := "ollie_axes:forward" if axis < 0 else "ollie_axes:reverse"
		_axis(JOY_AXIS_LEFT_Y, axis)
		await _ticks(24)
		_pad(JOY_BUTTON_A, true)
		await _ticks(18)
		_check(label + ":steer", sim.state.is_grounded() and sim.last_wish.x == -axis
				and sim.state.spin_yaw == 0.0, _snapshot())
		var speed := sim.state.tangent_velocity.x
		_pad(JOY_BUTTON_A, false)
		await _ticks(3)
		_check(label + ":no_vertical_spin", sim.state.is_airborne() and is_zero_approx(sim.state.spin_yaw)
				and sim.last_wish == Vector2.ZERO and sim.state.velocity.x == speed, _snapshot())
		var forward := sim.state.velocity.x
		await _ticks(5)
		_check(label + ":carry", sim.state.velocity.x == speed and speed * axis < 0.0, _snapshot())
		_axis(JOY_AXIS_LEFT_Y, 0.0)
		var yaw := sim.state.spin_yaw
		var depth := sim.state.position.y
		await _ticks(2)
		_check(label + ":center", sim.state.is_airborne() and sim.state.spin_yaw == yaw
				and sim.state.position.y == depth and sim.state.velocity.y == 0.0, _snapshot())
		_axis(JOY_AXIS_LEFT_X, axis)
		var reached := await _until(func(): return absf(sim.state.spin_yaw) >= PI, 35)
		_check(label + ":spin_only", reached and sim.state.spin_yaw * axis < 0.0 and sim.state.position.y == depth
				and sim.state.velocity.x == forward, _snapshot())
		_axis(JOY_AXIS_LEFT_X, 0.0)
		var landed := await _until(func(): return sim.state.is_grounded(), 65)
		_check(label + ":land", landed and sim.tricks.half_turns == 1 and not sim.state.falling, _snapshot())


func _spin_landing_story() -> void:
	await _ollie_axes_story()
	await _arrow_spin_story()
	for side in ["r", "l"]:
		if not await _load_level(FIXTURES + "spin_landing.ssk"):
			return
		var sim := _sim()
		var move_key := KEY_W if side == "r" else KEY_S
		var spin_key := KEY_LEFT if side == "r" else KEY_RIGHT
		var turns := 1 if side == "r" else 2
		_key(move_key, true)
		await _ticks(12 if side == "r" else SteeringInput.REVERSE_TICKS + 12)
		_key(move_key, false)
		_key(KEY_SPACE, true)
		await _ticks(30)
		_key(KEY_SPACE, false)
		# Start late and hold into contact, about 70 degrees short of the turn.
		await _ticks(33 if turns == 1 else 9)
		_key(spin_key, true)
		var start := _landing_yaws()
		var previous := start
		var max_step := Vector2.ZERO
		var released := false
		var saw_air := false
		var coast_ticks := 0
		for tick in 150:
			await _ticks(1)
			var current := _landing_yaws()
			max_step.x = maxf(max_step.x, absf(angle_difference(previous.x, current.x)))
			max_step.y = maxf(max_step.y, absf(angle_difference(previous.y, current.y)))
			previous = current
			saw_air = saw_air or sim.state.is_airborne()
			if not released and saw_air and sim.state.is_grounded():
				_check("spin-landing:%s:off_axis" % side, sim.state.spin_settling
						and absf(sim.state.spin_settle_to - sim.state.spin_yaw) > PI / 4.0,
						{"contact": rad_to_deg(sim.state.spin_yaw), "target": rad_to_deg(sim.state.spin_settle_to)})
				_key(spin_key, false)
				released = true
			if saw_air and sim.state.is_grounded():
				coast_ticks += 1
				if coast_ticks >= 45:
					break
		_key(spin_key, false)
		_check("spin-landing:%s:momentum_coast" % side, released and coast_ticks == 45
			and not sim.state.falling and sim.state.facing == side and sim.tricks.half_turns == turns
			and absf(angle_difference(start.x + PI * turns, previous.x)) < 0.01
			and absf(angle_difference(start.y + PI * turns, previous.y)) < 0.01
			and sim.state.tangent_velocity.x * (1.0 if side == "r" else -1.0) > 50.0, _snapshot())
		_check("spin-landing:%s:continuous_orientation" % side, max_step.x < 0.2 and max_step.y < 0.2,
			{"max_rider_step": max_step.x, "max_board_step": max_step.y})
		_checkpoint("spin_landing_" + side)
		await _capture("spin-landing-" + side)
		_check_roll_away_gaze("spin-landing-" + side)
		var start_angle := get_tree().current_scene.get_node("Player")._pose_curr.depth_turn_yaw as float
		_key(KEY_A, true)
		await _ticks(9)
		var pose: LogicalPose = get_tree().current_scene.get_node("Player")._pose_curr
		_check("spin-landing:%s:turn_with_travel" % side, angle_difference(start_angle, pose.depth_turn_yaw) > 0.2
				and pose.depth_roll > deg_to_rad(3.0), _snapshot())
		_key(KEY_A, false)
	await _pipe_story("pipe-spin")


func _skater_pose(label: String, expected: StringName) -> bool:
	var presenter := get_tree().current_scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var actual := presenter._skater_animator.pose_name if presenter._skater_animator != null else &""
	return _check("skater:" + label, actual == expected and presenter._skater != null
		and presenter._skater.visible and not presenter._body.visible,
		{"expected": expected, "actual": actual, "state": _snapshot()})


func _flip_story() -> void:
	if not await _load_level(FIXTURES + "spin_landing.ssk"):
		return
	var sim := _sim()
	var score := 0
	for device in ["plain", "keyboard", "pad"]:
		_key(KEY_SPACE, true)
		await _ticks(16)
		_key(KEY_SPACE, false)
		if device == "pad":
			_pad(JOY_BUTTON_X, true)
		elif device == "keyboard":
			_key(KEY_F, true)
		await _ticks(8)
		_key(KEY_F, false)
		_pad(JOY_BUTTON_X, false)
		var plain: bool = device == "plain"
		var kind := TrickRun.Kind.OLLIE if plain else TrickRun.Kind.KICKFLIP
		_check(device + ":launch", sim.tricks.active == kind and sim.tricks.pending_grab == TrickRun.NONE, _snapshot())
		_skater_pose(device, SkaterAnimationController.OLLIE if plain else SkaterAnimationController.KICKFLIP)
		await _capture("air-" + device, func(): return sim.state.is_airborne())
		var landed := await _until(func(): return sim.state.is_grounded(), 65)
		score += TrickRun.POINTS[kind]
		_check(device + ":clean_landing", landed and sim.tricks.score == score and not sim.state.falling, _snapshot())
		await _ticks(24)

	await _keyboard_flips_story()
	await _stick_tricks_story()


func _keyboard_flips_story() -> void:
	if not await _load_level(FIXTURES + "spin_landing.ssk"):
		return
	var sim := _sim()
	var expected := ["Kickflip", "Heelflip", "Frontside shove-it", "Pop shuv-it",
			"360 flip", "Laser flip", "Hardflip", "Inward heel"]
	for i in expected.size():
		# Leave enough runway for every landing, even with a slow render loop.
		if i == 4:
			if not await _load_level(FIXTURES + "spin_landing.ssk"):
				return
			sim = _sim()
		var key := KEY_1 + i
		_key(KEY_SPACE, true)
		await _ticks(6)
		_key(key, true)
		await _ticks(2)
		if i != 0:
			_key(key, false)
		await _ticks(10)
		if i == 0:
			await _capture("keyboard-ready")
		_key(KEY_SPACE, false)
		await _ticks(3)
		_check("keyboard:takeoff_" + expected[i], sim.tricks.active > TrickRun.Kind.OLLIE
				and TrickRun.NAMES[sim.tricks.active] == expected[i], _snapshot())
		if i == 0:
			await _capture("keyboard-air", func(): return sim.state.is_airborne())
		var landed := await _until(func(): return sim.state.is_grounded(), 65)
		_key(key, false)
		_check("keyboard:one_" + expected[i], landed and sim.tricks.parts == [expected[i]], _snapshot())
		await _ticks(4)

	# Start the two grab chains on a clear runway. Keep the trick key edges
	# in physics time so rendering extra frames cannot extend the charge.
	if not await _load_level(FIXTURES + "spin_landing.ssk"):
		return
	sim = _sim()
	for follow in [KEY_1, KEY_KP_2]:
		_key(KEY_SPACE, true)
		await _ticks(15)
		_key(KEY_1, true)
		await _ticks(1)
		_key(KEY_1, false)
		await _ticks(1)
		_key(KEY_SPACE, false)
		await _ticks(3)
		_key(follow, true)
		await _ticks(2)
		_key(follow, false)
		var second := "Method" if follow == KEY_1 else "Indy"
		_check("keyboard:chain_" + second, await _until(func(): return sim.state.is_grounded(), 65)
				and sim.tricks.parts == ["Kickflip", second] and sim.tricks.award == 472, _snapshot())
		await _ticks(4)


func _stick_tricks_story() -> void:
	if not await _load_level(FIXTURES + "spin_landing.ssk"):
		return
	var sim := _sim()
	# Each 180 changes stance. The same flick keeps its grab even when
	# we brake to a stop and roll back before the last takeoff.
	var expected := {Vector2.RIGHT: TrickRun.Grab.INDY, Vector2.DOWN: TrickRun.Grab.TAILGRAB,
			Vector2.UP: TrickRun.Grab.NOSEGRAB, Vector2.LEFT: TrickRun.Grab.METHOD}
	for flick: Vector2 in expected:
		var label := "sticks:" + str(flick)
		var reverse := flick == Vector2.LEFT
		var side := flick.x + flick.y
		_axis(JOY_AXIS_LEFT_Y, 1.0 if reverse else -1.0)
		if reverse:
			await _until(func(): return sim.state.tangent_velocity.x < 0, 90)
		_pad(JOY_BUTTON_A, true)
		await _ticks(20)
		_check(label + ":steer", (sim.last_wish.x < 0.0) == reverse and (sim.state.tangent_velocity.x < 0) == reverse, _snapshot())
		_pad(JOY_BUTTON_A, false)
		_axis(JOY_AXIS_LEFT_Y, 0.0)
		await _ticks(3)
		_axis(JOY_AXIS_LEFT_X, side)
		var kind: int = expected[flick]
		_axis(JOY_AXIS_RIGHT_X, flick.x)
		_axis(JOY_AXIS_RIGHT_Y, flick.y)
		await _ticks(2)
		_check(label + ":grab_and_spin", sim.tricks.grab == kind and sim.last_wish == Vector2.ZERO
				and sim.state.spin_yaw * side < 0.0, _snapshot())
		_axis(JOY_AXIS_RIGHT_X, 0.0)
		_axis(JOY_AXIS_RIGHT_Y, 0.0)
		var reached := await _until(func(): return absf(sim.state.spin_yaw) >= PI, 45)
		_axis(JOY_AXIS_LEFT_X, 0.0)
		var yaw := sim.state.spin_yaw
		await _ticks(2)
		_check(label + ":stop", reached and sim.state.is_airborne() and sim.state.spin_yaw == yaw, _snapshot())
		var landed := await _until(func(): return sim.state.is_grounded(), 65)
		_check(label + ":land", landed and TrickRun.GRAB_NAMES[kind] in sim.tricks.parts and sim.tricks.half_turns == 1, _snapshot())
		await _ticks(12)


func _pipe_flip_story() -> void:
	for fly_out in [false, true]:
		if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
			return
		var sim := _sim()
		var label := "fly-out-indy" if fly_out else "air-out-indy"
		var climb_u := 0.70
		_key(KEY_S, true)
		var reached := await _until(func(): return (sim.model.pipes.has(sim.state.surface_id)
				and sim.state.u > climb_u), 120)
		_key(KEY_S, false)
		if fly_out:
			_key(KEY_W, true)
		if not _check(label + ":climb", reached, _snapshot()):
			return
		var pipe_id := sim.state.surface_id
		reached = await _until(func(): return sim.state.is_airborne() and sim.state.free_air_upright if fly_out else sim.state.is_hanging(), 45)
		if not _check(label + ":launch", reached and sim.tricks.active == TrickRun.NONE
				and sim.tricks.can_flip(sim.state.velocity.z), _snapshot()):
			return
		if fly_out:
			_key(KEY_W, false)
			_key(KEY_A, true)
			await _ticks(4)
			_check("fly-out:spin", sim.state.spin_yaw > 0.1 and sim.state.velocity.x < 0.0, _snapshot())
			_key(KEY_A, false)
		else:
			# Repress immediately after the lip while still in the fly-out window.
			_key(KEY_A, true)
			await _ticks(4)
			_key(KEY_A, false)
			_check("air-out:late_spin", sim.state.is_hanging() and sim.state.spin_yaw > 0.1
					and sim.state.velocity.x == 0.0, _snapshot())
		await _ticks(4)
		_key(KEY_F, true)
		await _ticks(1)
		_key(KEY_F, false)
		_check(label + ":flick", sim.tricks.grab == TrickRun.Grab.INDY
				and sim.state.is_hanging() != fly_out, _snapshot())
		_skater_pose(label, SkaterAnimationController.GRABS[TrickRun.Grab.INDY])
		# Indy lasts 12 ticks. Leave room for up to eight physics steps
		# before a slow renderer presents the next frame.
		await _ticks(3)
		await _capture(label, func(): return (sim.state.is_airborne()
				and sim.tricks.grab == TrickRun.Grab.INDY))
		reached = await _until(func(): return sim.state.is_grounded(), 70)
		var patch: SupportPatch = sim.model.patches.get(sim.state.surface_id)
		var deck := patch != null and patch.kind == SimKinds.SurfaceKind.DECK
		_check(label + ":land", reached and not sim.state.falling and sim.tricks.score == 136
				and "Indy" in sim.tricks.parts
				and (deck if fly_out else sim.state.surface_id == pipe_id and sim.state.facing == "r"), _snapshot())
		_checkpoint(label)
		await _ticks(18)


func _animation_story() -> void:
	if not await _load_level(FIXTURES + "flat.ssk"):
		return
	var sim := _sim()
	var presenter := get_tree().current_scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	_skater_pose("ride", SkaterAnimationController.RIDE)
	await _capture("skater-ride")
	_key(KEY_SPACE, true)
	await _ticks(18)
	_skater_pose("charge", SkaterAnimationController.CHARGE_HOLD)
	await _capture("skater-charge")
	var skeleton := presenter._skater_skeleton
	var pelvis := skeleton.find_bone("pelvis")
	var low := INF
	var high := -INF
	for tick in 60:
		await _ticks(1)
		var height := skeleton.get_bone_global_pose(pelvis).origin.y
		low = minf(low, height)
		high = maxf(high, height)
	_check("skater:held_crouch_balance", high - low > 0.008 and high - low < 0.04,
		{"height_range": high - low, "charge": sim.ollie_charge})
	await _tap(KEY_ESCAPE)
	var held_time := presenter._skater_anim.current_animation_position
	await _ticks(12)
	_check("skater:pause_freezes_held_crouch", get_tree().paused
		and is_equal_approx(held_time, presenter._skater_anim.current_animation_position))
	await _tap(KEY_ESCAPE)
	_skater_pose("resumed_charge", SkaterAnimationController.CHARGE_HOLD)
	await _capture("skater-held-charge")
	# A software renderer can batch eight ticks between draws and miss the
	# entire inverted pose. Sample the flip at least once per two physics ticks.
	var catch_up := Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 2
	await _tap(KEY_1)
	_key(KEY_SPACE, false)
	await _ticks(5)
	_skater_pose("flip", SkaterAnimationController.KICKFLIP)
	await _capture("skater-pop")
	var inverted := await _until(func(): return sim.state.is_airborne() and presenter._board.global_basis.y.y < -0.5, 25)
	Engine.max_physics_steps_per_frame = catch_up
	_check("skater:ollie_turns_visible_deck_over", inverted, _snapshot())
	var reached := await _until(func(): return sim.state.is_airborne() and sim.state.velocity.z <= 0, 120)
	_check("skater:reached_apex", reached, _snapshot())
	_skater_pose("air", SkaterAnimationController.KICKFLIP)
	await _capture("skater-air")
	reached = await _until(func(): return sim.state.is_grounded(), 120)
	_check("skater:real_landing", reached, _snapshot())
	await _ticks(3)
	_skater_pose("land", SkaterAnimationController.LAND)
	_check("skater:caught_deck_upright", presenter._board.global_basis.y.y > 0.98)
	await _capture("skater-land")
	await _ticks(24)
	_skater_pose("settled", SkaterAnimationController.RIDE)
	await _tap(KEY_ESCAPE)
	var paused_time := presenter._skater_anim.current_animation_position
	await _ticks(12)
	_check("skater:pause_freezes_animation", get_tree().paused
		and is_equal_approx(paused_time, presenter._skater_anim.current_animation_position))
	await _tap(KEY_ESCAPE)
	_key(KEY_W, true)
	reached = await _until(func(): return sim.state.falling, 60)
	_key(KEY_W, false)
	if not _check("skater:wall_starts_fall", reached and sim.state.alive, _snapshot()):
		return
	await _ticks(6)
	var ragdoll = presenter._ragdoll
	if not _check("skater:articulated_crash", ragdoll != null and ragdoll.bodies.size() == 9):
		return
	var knee := skeleton.find_bone("shin.L")
	var elbow := skeleton.find_bone("forearm.R")
	var knee_before := skeleton.get_bone_pose_rotation(knee)
	var elbow_before := skeleton.get_bone_pose_rotation(elbow)
	await _ticks(12)
	_check("skater:joints_move_in_crash", knee_before.angle_to(skeleton.get_bone_pose_rotation(knee)) > 0.02
		or elbow_before.angle_to(skeleton.get_bone_pose_rotation(elbow)) > 0.02)
	_check("skater:separate_fall_bodies", presenter._skater.get_parent() == presenter._rider_fall
		and presenter._board_fall.visible and not presenter._board.visible)
	await _capture("skater-fall")
	reached = await _until(func(): return not sim.state.falling, 180)
	_check("skater:recovered", reached, _snapshot())
	_skater_pose("recovery_pose", SkaterAnimationController.RIDE)
	_check("skater:reattached_after_fall", presenter._skater.get_parent() == presenter and presenter._board.visible
		and presenter._ragdoll == null)


func _pipe_story(story: String) -> void:
	if not await _load_level(FIXTURES + ("spine.ssk" if story == "spine" else "pipe.ssk")):
		return
	var sim := _sim()
	_key(KEY_W, true)
	if story == "pipe-spin":
		_key(KEY_SPACE, true)
	var climb_u := 0.89 if story == "pipe-spin" else 0.65
	var reached := await _until(func(): return sim.state.is_grounded() and sim.model.pipes.has(sim.state.surface_id) and sim.state.u > climb_u, 180)
	if story == "pipe-spin":
		_key(KEY_SPACE, false)
	if story != "fly-out":
		_key(KEY_W, false)
	if story == "spine":
		_key(KEY_T, true)
	_check(story + ":climbed_pipe", reached, _snapshot())
	if not reached:
		return
	if story == "air-out":
		_check("pipe:opaque_on_climb", _pipe_visibility_matches(sim.state.surface_id))
		await _capture("pipe-ride", func(): return sim.model.pipes.has(sim.state.surface_id))
	if story == "fly-out":
		reached = await _until(func(): return sim.state.free_air_upright, 90)
		_key(KEY_D, true)
		await _ticks(6)
		_key(KEY_D, false)
		_key(KEY_W, false)
		_checkpoint("fly_out")
		_check("fly_out:outward_free_air", reached and sim.state.is_airborne() and not sim.state.is_hanging()
				and sim.state.velocity.x > 0 and sim.state.spin_yaw < -0.5, _snapshot())
		await _capture("fly-out")
		return
	reached = await _until(func(): return sim.state.is_hanging(), 90)
	_check(story + ":air_out", reached, _snapshot())
	if not reached:
		return
	_checkpoint(story + ":air_out")
	var source_edge := sim.state.hang_edge_id
	var source_pipe := str(sim.model.edges[source_edge].from_surface_id)
	var anchor_x := sim.state.position.x
	if story == "pipe-spin":
		var takeoff := _landing_yaws()
		_key(KEY_Q, true)
		reached = await _until(func(): return sim.state.spin_yaw >= TAU, 60)
		_key(KEY_Q, false)
		_check("pipe-spin:360", reached and sim.state.is_hanging(), _snapshot())
		var spun := _landing_yaws()
		_check("pipe-spin:manual_yaw_only", sim.state.velocity.z < 0.0
			and absf(angle_difference(takeoff.x + sim.state.spin_yaw, spun.x)) < 0.01
			and absf(angle_difference(takeoff.y + sim.state.spin_yaw, spun.y)) < 0.01, _snapshot())
		reached = await _until(func(): return sim.state.is_grounded(), 90)
		_check("pipe-spin:downhill", reached and sim.state.surface_id == source_pipe
			and sim.state.facing == "l" and sim.state.tangent_velocity.x < 0.0 and not sim.state.falling
			and absf(angle_difference(spun.y, _landing_yaws().y)) < 0.15, _snapshot())
		reached = await _until(func(): return sim.model.patches.has(sim.state.surface_id), 30)
		_check("pipe-spin:roll_away", reached and sim.state.tangent_velocity.x < 0.0
			and absf(angle_difference(_landing_yaws().x, takeoff.x)) < 0.01 and not sim.state.falling, _snapshot())
		await _ticks(14)
	elif story == "spine":
		reached = await _until(func(): return sim.state.has_maneuver(), 45)
		_key(KEY_T, false)
		_check("spine:accepted_transfer", reached, _snapshot())
		if reached:
			var target: String = sim.state.maneuver.dest_pipe_id
			_check("spine:opposite_facing_target", sim.model.pipes.has(target) and sim.model.pipes[target].side != sim.model.pipes[source_pipe].side, {"source": source_pipe, "target": target})
			reached = await _until(func(): return sim.state.is_grounded() and sim.state.surface_id == target, 150)
			_checkpoint("spine_remount")
			_check("spine:target_remount", reached and not sim.state.falling, _snapshot())
	else:
		await _ticks(5)
		_check("air_out:x_locked", sim.state.is_hanging() and absf(sim.state.position.x - anchor_x) < 0.001, _snapshot())
		reached = await _until(func(): return sim.state.is_hanging() and sim.state.velocity.z <= 0.0, 90)
		if not _check("air_out:apex_over_lip", reached and sim.state.position.z > sim.model.pipes[source_pipe].height_at_theta(sim.state.position.y, PI * 0.5) + 20.0, _snapshot()):
			return
		await _capture("air-out", func(): return sim.state.is_hanging() and sim.state.hang_edge_id == source_edge)
		reached = await _until(func(): return sim.state.is_grounded(), 150)
		_checkpoint("air_out_remount")
		_check("air_out:source_remount", reached and sim.state.surface_id == source_pipe and not sim.state.falling, _snapshot())
		_check("pipe:opaque_on_return", _pipe_visibility_matches(source_pipe))
	await _capture("air-out-remount" if story == "air-out" else story)
	if story == "air-out":
		reached = await _until(func(): return sim.model.patches.has(sim.state.surface_id), 45)
		_check("pipe:restore_occlusion", reached and _pipe_visibility_matches(""))


func _pipe_visibility_matches(owner: String) -> bool:
	var meshes := get_tree().current_scene.get_node("World3D/LevelVisual3D/Meshes")
	var pipes := {}
	for mesh: MeshInstance3D in meshes.get_children():
		var id: String = mesh.get_meta("mesh_part_meta").surface_id
		if _sim().model.pipes.has(id):
			pipes[id] = true
			if bool(mesh.get_instance_shader_parameter(&"supporting_rider")) != (id == owner):
				return false
	return pipes.size() >= 2 and (owner.is_empty() or pipes.has(owner))


func _deck_transfer_story(story: String) -> void:
	var rising := story == "deck-transfer"
	var fixture := "acid.ssk" if rising else "acid_targets.ssk"
	if not await _load_level(FIXTURES + fixture):
		return
	var sim := _sim()
	if rising:
		_key(KEY_W, true)
	_key(KEY_SPACE, true)
	await _ticks(18 if rising else 8)
	if story in ["deck-transfer", "acid"]:
		_key(KEY_T, true)
		await _ticks(1)
	_key(KEY_SPACE, false)
	await _ticks(1)
	_key(KEY_W, false)
	if not rising:
		var descending := await _until(func(): return sim.state.is_airborne() and sim.state.velocity.z < 0.0, 90)
		if not _check(story + ":descending_approach", descending
				and not sim.query.transfer_candidates(sim.state, sim.max_speed).is_empty(), _snapshot()):
			return
	if story in ["stick-acid", "late-shortcut"]:
		# A reachable pipe can't turn an airborne spin or a late T into an acid.
		if story == "stick-acid":
			_axis(JOY_AXIS_LEFT_X, 1.0)
		else:
			_key(KEY_T, true)
		await _ticks(9)
		_axis(JOY_AXIS_LEFT_X, 0.0)
		_key(KEY_T, false)
		_check(story + ":no_airborne_transfer", sim.state.is_airborne() and not sim.action_held
				and not sim.state.has_maneuver() and sim.transfer_hold_eligible == 0.0
				and (story != "stick-acid" or sim.state.spin_yaw < -0.5), _snapshot())
		await _capture(story)
		return
	await _complete_transfer_story(story, rising)


func _offset_acid_story() -> void:
	if not await _load_level("res://debug_levels/offset_demo.ssk"):
		return
	var sim := _sim()
	if report.scenario == "offset-acid":
		await _capture("3d")
	# Begin on a fixed physics tick regardless of capture timing.
	await _until(func(): return sim.state.tick >= 30, 30)
	if not _check("offset-acid:start_tick", sim.state.tick == 30, _snapshot()):
		return
	_key(KEY_W, true)
	# Charge on the approach to clear the four-cell gap at the lower speed cap.
	_key(KEY_SPACE, true)
	var climbing := await _until(func(): return sim.model.pipes.has(sim.state.surface_id) and sim.state.u > 0.65, 120)
	_key(KEY_W, false)
	_key(KEY_SPACE, false)
	if not _check("offset-acid:climbed_source", climbing, _snapshot()):
		return
	_key(KEY_T, true)
	var descending := await _until(func(): return sim.state.is_hanging() and sim.state.velocity.z < 0.0, 100)
	if not _check("offset-acid:descending_air_out", descending, _snapshot()):
		return
	await _complete_transfer_story("offset-acid", false)


func _complete_transfer_story(story: String, rising: bool) -> void:
	var sim := _sim()
	# On descent the acid cast extends beyond spine range. The player
	# keeps coasting during the hold delay before the transfer starts.
	var eligible_x := sim.state.position.x
	var reached := await _until(func(): return sim.state.has_maneuver(), 45)
	_key(KEY_T, false)
	if not _check(story + ":accepted_transfer", reached, _snapshot()):
		return
	var plan: ManeuverPlan = sim.state.maneuver
	var target := plan.dest_pipe_id
	var start_x := plan.start_position.x if rising else eligible_x
	var distance_cells := absf(plan.land_x - start_x) / sim.model.cell_w
	if not _check(story + ":phase_and_range", sim.model.pipes.has(target)
			and (plan.start_velocity.z > 0.0 if rising else plan.start_velocity.z < 0.0)
			and (distance_cells <= SimTolerances.FACING_COPING_CELLS + 0.05 if rising
				else distance_cells > SimTolerances.FACING_COPING_CELLS and distance_cells <= SimTolerances.ACID_COPING_CELLS + 0.05),
			{"distance_cells": distance_cells, "vertical_speed": plan.start_velocity.z, "target": target}):
		return
	if story == "acid":
		_check("acid:coast_until_accept", plan.start_position.x > eligible_x)
		var ramp: RampSurface = sim.model.ramps[sim.model.all_ramp_ids()[0]]
		var ramp_x := ramp.coping_x_at(plan.start_position.y)
		_check(story + ":passed_nearer_ramp", start_x < ramp_x and ramp_x < plan.land_x)
	_checkpoint(story + "_accept")
	reached = await _until(func(): return sim.state.is_hanging(), 120)
	if not _check(story + ":target_anchor", reached and sim.model.edges[sim.state.hang_edge_id].from_surface_id == target, _snapshot()):
		return
	reached = await _until(func(): return sim.state.is_grounded(), 60)
	_checkpoint(story + "_remount")
	_check(story + ":target_remount", reached and sim.state.surface_id == target and not sim.state.falling, _snapshot())
	await _capture(story)
	if story == "offset-acid":
		reached = await _until(func():
			var patch: SupportPatch = sim.model.patches.get(sim.state.surface_id)
			return sim.state.is_grounded() and patch != null and patch.kind == SimKinds.SurfaceKind.FLOOR, 120)
		if not _check("offset-acid:reached_bowl_floor", reached and not sim.state.falling, _snapshot()):
			return
		var floor_owner := sim.state.surface_id
		var floor_x := sim.state.position.x
		await _ticks(5)
		_check("offset-acid:roll_away", sim.state.alive and not sim.state.falling and sim.state.surface_id == floor_owner
			and sim.state.position.x > floor_x + 5.0, _snapshot())
		_checkpoint("offset-acid_roll_away")
		await _capture("offset-acid-roll-away")


func _halfpipe_story() -> void:
	if not await _load_level("res://tests/levels/legacy/dawn_halfpipe.ssk"):
		return
	var sim := _sim()
	_check("halfpipe:unbroken", sim.model.pipes.size() == 2 and sim.model.rails.is_empty()
		and sim.model.ramps.is_empty() and sim.model.walls.is_empty())
	await _ticks(12)
	await _capture("halfpipe")
	# One push, then coast up both walls before charging the third air.
	_key(KEY_W, true)
	await _ticks(20)
	_key(KEY_W, false)
	for pass_index in 3:
		if pass_index == 2:
			_key(KEY_SPACE, true)
		var high := await _until(func(): return sim.state.is_grounded() and sim.model.pipes.has(sim.state.surface_id) \
				and sim.state.tangent_velocity.x > 0 and sim.state.u >= 0.7, 90)
		if not _check("halfpipe:climb_%d" % pass_index, high, _snapshot()):
			return
		# The flip must be requested before the wall releases the board.
		if pass_index == 2:
			_key(KEY_SPACE, false)
		_key(KEY_F, true)
		var launch := await _until(func(): return sim.state.is_hanging() or sim.state.falling, 90)
		var right := pass_index != 1
		if not _check("halfpipe:air_%d" % pass_index, launch and sim.state.is_hanging()
				and (sim.state.position.x > sim.model.width * 0.5) == right, _snapshot()):
			return
		var wall: String = sim.model.edges[sim.state.hang_edge_id].from_surface_id
		if pass_index == 2:
			_key(KEY_Q, true)
		_key(KEY_F, false)
		await _tap(KEY_2 if pass_index == 1 else KEY_1)
		if pass_index == 2:
			await _until(func(): return sim.state.velocity.z <= 0, 45)
			await _capture("halfpipe-spin", func(): return sim.state.is_hanging())
		var landed := await _until(func(): return sim.state.is_grounded() or sim.state.falling, 90)
		_key(KEY_Q, false)
		if not _check("halfpipe:land_%d" % pass_index, landed and not sim.state.falling
				and sim.state.surface_id == wall and sim.state.tangent_velocity.x < 0.0
				and sim.goals.medals == [1, 3, 7][pass_index], _snapshot()):
			return
	await _ticks(25)


func _park_load_story() -> void:
	# Count the real geometry objects entering the tree, including transient
	# duplicates freed by the time the first complete frame is captured.
	var created := {"meshes": 0, "bodies": 0}
	var count_geometry := func(node: Node):
		if node.has_meta("mesh_part_meta"):
			if node is MeshInstance3D:
				created.meshes += 1
			elif node is StaticBody3D:
				created.bodies += 1
	get_tree().node_added.connect(count_geometry)
	if await _load_level("res://debug_levels/offset_demo.ssk"):
		var main := get_tree().current_scene
		var level := main.get_node("RampLevel") as RampLevel
		var visual := main.get_node("World3D/LevelVisual3D") as LevelVisual3D
		var collision := main.get_node("World3D/LevelCollision3D") as LevelCollision3D
		for phase in ["load", "reload"]:
			if phase == "reload":
				created.meshes = 0
				created.bodies = 0
				_stop_recording()
				var previous := level.model
				if not _check("park:reload", level.reload() and level.model != previous):
					break
				_start_recording()
			await _frames(2)
			_check("park:" + phase + ":one_geometry_build",
				visual.source_model == level.model and collision.source_model == level.model
				and _sim().model == level.model and visual.mesh_count > 0 and collision.part_count > 0
				and created.meshes == visual.mesh_count and created.bodies == collision.part_count,
				{"meshes_created": created.meshes, "meshes_in_model": visual.mesh_count,
				"bodies_created": created.bodies, "bodies_in_model": collision.part_count})
	get_tree().node_added.disconnect(count_geometry)


func _ramp_story() -> void:
	if not await _load_level(FIXTURES + "ramp.ssk"):
		return
	var sim := _sim()
	_key(KEY_W, true)
	var reached := await _until(func(): return sim.state.is_airborne(), 180)
	_key(KEY_W, false)
	_checkpoint("ramp_peak")
	_check("ramp_peak:free_air", reached and sim.state.velocity.x > 0 and sim.state.velocity.z > 0 and not sim.state.is_hanging() and sim.state.free_air_upright, _snapshot())
	_skater_pose("ramp_ride_off", SkaterAnimationController.AIR)
	await _capture("ramp-peak")


func _ramp_ride_story() -> void:
	if not await _load_level(FIXTURES + "ramp.ssk"):
		return
	var sim := _sim()
	var presenter := get_tree().current_scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var board := presenter.get_node("Board") as Node3D
	_axis(JOY_AXIS_LEFT_Y, -0.5, 1)
	var reached := await _until(func(): return (sim.state.is_grounded()
		and sim.model.ramps.has(sim.state.surface_id) and sim.state.u > 0.2), 150)
	if not _check("ramp_ride:reached_uphill", reached and sim.state.tangent_velocity.x > 0.0, _snapshot()):
		_axis(JOY_AXIS_LEFT_Y, 0.0, 1)
		return
	var ramp_id := sim.state.surface_id
	# Start braking on the same physics tick at every frame rate. Waiting for
	# the uphill screenshot first would add a variable number of coasting ticks.
	_axis(JOY_AXIS_LEFT_Y, 1.0, 1)
	for pass_name in ["uphill", "downhill"]:
		if pass_name == "downhill":
			reached = await _until(func(): return (sim.state.surface_id == ramp_id
				and sim.state.tangent_velocity.x < -60.0), 120)
			_axis(JOY_AXIS_LEFT_Y, 0.0, 1)
			if not _check("ramp_ride:rolled_downhill", reached, _snapshot()):
				return
		_checkpoint("ramp_ride_" + pass_name)
		# Read the board angle on the captured frame, before the ramp turnaround.
		await _capture("ramp-ride-" + pass_name, func(): return (sim.state.surface_id == ramp_id
			and (sim.state.tangent_velocity.x > 0.0 if pass_name == "uphill" else sim.state.tangent_velocity.x < 0.0)))
		var at := sim.state.position
		var contact := sim.query.project_to_surface(ramp_id, at.x, at.y, at.z)
		var normal: Vector3 = contact.normal
		var world_normal := Vector3(-normal.x, normal.z, normal.y)
		# Reversing briefly loads the inside wheels. Compare the actual deck
		# with the ramp normal banked around the rolling axis for this frame.
		var pose := presenter._interpolated_pose()
		var rolling_axis := Basis(Quaternion(Vector3.UP, world_normal)) * Basis(Vector3.UP, pose.depth_turn_yaw).x
		var expected_up := world_normal.rotated(rolling_axis, pose.depth_roll)
		var angle_error := rad_to_deg(board.global_basis.y.angle_to(expected_up))
		var support_error := rad_to_deg(presenter.global_basis.y.angle_to(world_normal))
		var surface_angle := rad_to_deg(world_normal.angle_to(Vector3.UP))
		_check("ramp_ride:" + pass_name + "_board_on_plane", sim.state.surface_id == ramp_id
			and support_error < 1.0 and absf(pose.depth_roll) <= RearPose.BANK
			and absf(surface_angle - rad_to_deg(atan2(40.0, 47.0))) < 0.01 and angle_error < 1.0,
			{"ground_degrees": surface_angle, "board_error_degrees": angle_error,
				"support_error_degrees": support_error, "bank_degrees": rad_to_deg(pose.depth_roll), "state": _snapshot()})
	reached = await _until(func(): return sim.state.is_grounded() and sim.model.patches.has(sim.state.surface_id), 120)
	_check("ramp_ride:roll_away", reached and not sim.state.falling, _snapshot())


func _hold_tweak(touch: bool, axis: Vector2) -> void:
	if touch:
		_drag_to_button("TrickButton", 1, axis * 85.0)
	else:
		_axis(JOY_AXIS_RIGHT_X, axis.x)
		_axis(JOY_AXIS_RIGHT_Y, axis.y)


func _ground_sweep(touch: bool, direction: int) -> void:
	if touch:
		_touch("Steering", true, 0)
		await _ticks(1)
	for step in 13:
		var axis := Vector2.RIGHT.rotated(direction * step * PI / 12.0)
		if touch:
			_drag_to_button("Steering", 0, axis * 90)
		else:
			_axis(JOY_AXIS_LEFT_X, axis.x)
			_axis(JOY_AXIS_LEFT_Y, axis.y)
		await _ticks(1)
	if touch:
		_touch("Steering", false, 0)
	else:
		_axis(JOY_AXIS_LEFT_X, 0.0)
		_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _ticks(1)


func _grabs_story() -> void:
	for sector in 8:
		var kind: int = TrickRun.AIR_GRABS[sector]
		var touch := sector % 2 == 0
		PlatformCaps.mobile_os_override = touch
		if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
			return
		var sim := _sim()
		var label: String = TrickRun.GRAB_NAMES[kind]
		var axis := Vector2.UP.rotated(sector * PI / 4)
		if touch:
			_touch("TrickButton", true, 1)
		else:
			_pad(JOY_BUTTON_A, true)
		await _ticks(38)
		if touch:
			_touch("TrickButton", false, 1)
		else:
			_pad(JOY_BUTTON_A, false)
		await _ticks(6)
		if touch:
			_touch("TrickButton", true, 1)
		_hold_tweak(touch, axis)
		await _ticks(18)
		_check(label + ":hold", sim.tricks.grab == kind and sim.tricks.grab_ticks == 18
				and sim.tricks.active == TrickRun.Kind.OLLIE, _snapshot())
		_skater_pose(label, SkaterAnimationController.GRABS[kind])
		await _capture(label, func(): return sim.tricks.grab == kind and sim.state.is_airborne())
		await _ticks(8)
		var release := kind == TrickRun.Grab.SHIFTY_MUTE
		if release:
			_hold_tweak(false, Vector2.ZERO)
		var landed := await _until(func(): return sim.state.is_grounded(), 60)
		_check(label + ":contact", landed and not sim.state.falling and label in sim.tricks.parts
				and sim.tricks.stance == (TrickRun.Stance.RIDE if release else TrickRun.Stance.MANUAL)
				and "Revert" not in sim.tricks.parts, {"parts": sim.tricks.parts})
		var nose := not release and axis.y < -0.15
		_check(label + ":truck", sim.tricks.nose_manual == nose, _snapshot())
		if nose:
			var rider := get_tree().current_scene.get_node("Player")
			var effects := get_tree().current_scene.get_node("TrickEffects")
			_check(label + ":nose_contact", rider._pose_curr.manual_pitch > deg_to_rad(13.0)
					and effects._manual)
			await _ground_sweep(touch, 1)
			_check(label + ":pivot", sim.tricks.turn == TrickRun.Turn.PIVOT and sim.state.spin_settle_to < 0.0)
			await _ticks(25)
			_check(label + ":pivot_exit", not sim.tricks.nose_manual and rider._pose_curr.manual_pitch < deg_to_rad(-13.0)
					and effects._manual and sim.tricks.parts.count("Pivot to Manual") == 1, _snapshot())
		else:
			await _ticks(24)
		if not release:
			_check(label + ":coast", sim.tricks.stance == TrickRun.Stance.MANUAL and sim.state.is_grounded())
		if touch:
			_touch("TrickButton", false, 1, axis * 85)
		else:
			_hold_tweak(false, Vector2.ZERO)
		await _ticks(12)
		if touch:
			_check("grab:manual_lift_no_swipe", sim.tricks.active == TrickRun.Kind.OLLIE, _snapshot())
		if nose:
			await _until(func(): return sim.state.is_grounded(), 80)
			await _ground_sweep(touch, -1)
			_check(label + ":flat_revert", sim.tricks.turn == TrickRun.Turn.FLAT_REVERT and sim.state.spin_settle_to > 0.0)
			await _ticks(26)
			_check(label + ":flat_exit", sim.tricks.turn == TrickRun.Turn.NONE and sim.tricks.stance == TrickRun.Stance.RIDE)


func _grinds_story() -> void:
	const Grind := SimState.Grind
	var directions := [Vector2.ZERO, Vector2.UP, Vector2.DOWN, Vector2(-1, -1),
			Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
	for mode: String in ["pad", "touch", "slide"]:
		PlatformCaps.mobile_os_override = mode == "touch"
		if not await _load_level(FIXTURES + "rail.ssk"):
			return
		var sim := _sim()
		var touch := mode == "touch"
		var slide := mode == "slide"
		var sequence := [Grind.NOSEGRIND, Grind.CROOK, Grind.OVERCROOK, Grind.FIFTY_FIFTY]
		if touch:
			sequence = [Grind.FIVE_O, Grind.SMITH, Grind.FEEBLE, Grind.FIFTY_FIFTY]
		elif slide:
			sequence = [Grind.BOARDSLIDE]
		if touch:
			_touch("Steering", true, 0)
			_drag_to_button("Steering", 0, Vector2.UP * 85)
			_touch("TrickButton", true, 1)
		else:
			_axis(JOY_AXIS_LEFT_Y, -1.0)
			_pad(JOY_BUTTON_A, true)
		await _ticks(12 if slide else 6)
		# Carve one lane left, then center at takeoff to keep the line.
		if touch:
			_drag_to_button("Steering", 0, Vector2(-85, -85))
		else:
			_axis(JOY_AXIS_LEFT_X, -1.0)
		await _ticks(6 if slide else 12)
		if touch:
			_drag_to_button("Steering", 0)
			_touch("TrickButton", false, 1)
		else:
			_axis(JOY_AXIS_LEFT_Y, 0.0)
			_axis(JOY_AXIS_LEFT_X, 0.0)
			_pad(JOY_BUTTON_A, false)
			if slide:
				# Complete the quarter-turn before asking for a rail catch.
				await _ticks(2)
				_axis(JOY_AXIS_LEFT_X, 1.0)
				await _ticks(12)
				_axis(JOY_AXIS_LEFT_X, 0.0)
		await _ticks(3)
		if touch:
			_touch("TrickButton", true, 1)
		else:
			_pad(JOY_BUTTON_A, true)
		_hold_tweak(touch, Vector2.UP if slide else directions[sequence[0]])
		await _ticks(9)
		if touch:
			_touch("Steering", false, 0)
		var reached := await _until(func(): return sim.state.is_grinding(), 100)
		if not _check(mode + ":held_on_mount", reached and sim.state.grind_kind == sequence[0], _snapshot()):
			return
		for kind: int in sequence:
			var label := mode + "-" + str(SimState.Grind.keys()[kind]).to_lower()
			var axis: Vector2 = Vector2.DOWN if slide else directions[kind]
			_hold_tweak(touch, axis.normalized())
			await _ticks(26)
			_check(label + ":locked", sim.state.is_grinding() and sim.state.grind_kind == kind
					and sim.tricks.parts == (["Ollie", "Boardslide"] if slide else [TrickRun.GRIND_NAMES[kind]])
					and sim.tricks.combo().multiplier == 1, {"parts": sim.tricks.parts, "kind": sim.state.grind_kind})
			_skater_pose(label, SkaterAnimationController.GRIND)
			await _capture(label, func(): return sim.state.is_grinding())
			await _ticks(12)
		if touch:
			_touch("TrickButton", false, 1)
		else:
			_pad(JOY_BUTTON_A, false)
			_hold_tweak(false, Vector2.ZERO)
		await _ticks(8)
		_check(mode + ":clean_pop", sim.state.is_airborne() and sim.tricks.active == TrickRun.Kind.OLLIE, _snapshot())
		await _ticks(26)


func _grind_story() -> void:
	for hold_direction in [false, true]:
		var path := FIXTURES + "rail.ssk" if hold_direction else "res://tests/levels/legacy/sunset.ssk"
		if not await _load_level(path):
			return
		var sim := _sim()
		_key(KEY_W, true)
		_key(KEY_SPACE, true)
		# Sunset Run's rail is two rows behind the spawn lane.
		await _ticks(12)
		_key(KEY_A, true)
		await _ticks(6 if hold_direction else 14)
		_key(KEY_W, false)
		_key(KEY_A, false)
		_key(KEY_SPACE, false)
		await _ticks(3)
		_key(KEY_SPACE, true)
		await _ticks(9)
		var reached := await _until(func(): return sim.state.is_grinding(), 100)
		if not _check("grind:input_mount", reached, _snapshot()):
			return
		_check("grind:priority", sim.tricks.stance == TrickRun.Stance.RIDE)
		_skater_pose("grind_mount", SkaterAnimationController.GRIND)
		var effects := get_tree().current_scene.get_node("TrickEffects")
		_check("grind:sparks_on_contact", effects._grind_time > 0.0 and not effects._sparks.is_empty())
		_check("grind:no_meter", not get_tree().current_scene.has_node("GrindBalanceHud"))
		if hold_direction:
			_key(KEY_W, true)
			await _ticks(70)
			_key(KEY_W, false)
			_check("grind:steering_keeps_lock", sim.state.is_grinding() and not sim.state.falling
					and sim.tricks.grind_distance > 0.0, _snapshot())
			_skater_pose("charged_grind", SkaterAnimationController.GRIND)
			_check("grind:trucks_aligned", is_zero_approx(get_tree().current_scene.get_node("Player")._pose_curr.depth_turn_yaw))
			await _capture("grind-hold", func(): return sim.state.is_grinding())
			_key(KEY_SPACE, false)
			await _ticks(2)
			_check("grind:release_pops", sim.state.is_airborne() and sim.state.velocity.z > 0, _snapshot())
			_check("grind:pop_stops_sparks", effects._grind_time == 0.0 and not effects._sparks.is_empty())
			await _ticks(10)
			_check("grind:residual_sparks_fade", effects._sparks.is_empty())
			return
		_checkpoint("grind_mount")
		var mount_tick := sim.state.tick
		var mount_x := sim.state.position.x
		var rail: RailSurface = sim.model.rails[sim.state.grind_rail_id]
		var along := sim.state.grind_along
		await _capture("grind-mount", func(): return sim.state.is_grinding() and sim.state.grind_rail_id == rail.id)
		await _until(func(): return sim.state.tick >= mount_tick + 18, 18)
		if not _check("grind:stable_travel", sim.state.is_grinding() and sim.state.grind_rail_id == rail.id
				and sim.state.position.x > mount_x + 50.0
				and is_equal_approx(sim.state.position.y, rail.z) and is_equal_approx(sim.state.position.z, rail.top_height), _snapshot()):
			return
		_checkpoint("grind_stable")
		await _capture("grind", func(): return sim.state.is_grinding() and sim.state.grind_rail_id == rail.id)
		reached = await _until(func(): return not sim.state.is_grinding(), 240)
		if not _check("grind:clean_end_exit", reached and sim.state.is_airborne() and not sim.state.falling
				and sim.state.position.x > rail.x_max and is_equal_approx(sim.state.velocity.x, along), _snapshot()):
			return
		_key(KEY_SPACE, false)
		await _ticks(1)
		_check("grind:release_after_end", sim.ollie_charge == 0.0 and sim.state.velocity.z <= 0.0, _snapshot())
		_check("grind:end_stops_sparks", effects._grind_time == 0.0)
		_checkpoint("grind_exit")
		await _capture("grind-exit", func(): return sim.state.is_airborne() and not sim.state.falling)
		reached = await _until(func(): return sim.state.is_grounded(), 90)
		_check("grind:roll_away", reached and sim.state.alive and not sim.state.falling
			and sim.state.tangent_velocity.x > 0.0, _snapshot())


func _trackpad_story() -> void:
	if not await _load_level(FIXTURES + "flat.ssk"):
		return
	var scene := get_tree().current_scene
	var sim := _sim()
	var previous := GameSession.using_trackpad
	var point := Vector2(95, 120)
	# Exercise the Mac cursor lifecycle in the runner's isolated X11 window.
	# The headless display always returns MOUSE_MODE_VISIBLE.
	var virtual_pad := DisplayServer.get_name() == "X11"
	if virtual_pad:
		_check("trackpad:ordinary_desktop", not scene.is_physics_processing() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
		scene.set_physics_process(true)
	await _ticks(4)
	if virtual_pad or PlatformCaps.has_trackpad_input():
		_check("trackpad:capture", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	scene._trackpad_input(&"begin", point)
	await _ticks(4)
	_key(KEY_W, true)
	await _ticks(14)
	_check("trackpad:steer_charged", sim.ollie_charge == 1.0 and sim.last_wish.x == 1.0
			and not scene.get_node("TouchControls").visible, _snapshot())
	scene._trackpad_input(&"move", point + Vector2.LEFT * 48)
	await _ticks(2)
	scene._trackpad_input(&"end", point + Vector2.LEFT * 50)
	_key(KEY_W, false)
	_key(KEY_D, true)
	await _ticks(7)
	_check("trackpad:flip_spin", sim.tricks.active == TrickRun.Kind.KICKFLIP
			and sim.state.is_airborne() and sim.state.spin_yaw < 0, _snapshot())
	_checkpoint("trackpad_flip")
	_key(KEY_D, false)
	await _ticks(1)
	var yaw := sim.state.spin_yaw
	await _capture("trackpad-kickflip", func(): return sim.state.is_airborne())
	_check("trackpad:stop_spin", is_equal_approx(yaw, sim.state.spin_yaw), _snapshot())
	var landed := await _until(func(): return sim.state.is_grounded(), 70)
	_check("trackpad:bank", landed and sim.tricks.landed == TrickRun.Kind.KICKFLIP
			and sim.tricks.score == 100, _snapshot())
	await _ticks(10)
	scene._trackpad_input(&"begin", point)
	await _ticks(16)
	scene._trackpad_input(&"end", point + Vector2.ONE)
	await _ticks(3)
	_check("trackpad:ollie", sim.tricks.active == TrickRun.Kind.OLLIE and sim.state.is_airborne(), _snapshot())
	await _until(func(): return sim.state.is_grounded(), 70)
	_check("trackpad:clean_landing", sim.tricks.score == 150 and not sim.state.falling, _snapshot())
	scene._trackpad_input(&"begin", point)
	scene._trackpad_input(&"move", point + Vector2.LEFT * 50)
	await _ticks(16)
	await _capture("trackpad-charged", func(): return sim.ollie_charge == 1.0)
	await _tap(KEY_ESCAPE)
	_check("trackpad:pause_pointer", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var pause := scene.get_node("PauseMenu")
	pause.get_node("%ControlsButton").grab_focus()
	await _tap(KEY_ENTER)
	_check("trackpad:controls", get_tree().paused and pause._controls_panel != null and pause._controls_panel._trackpad)
	await _capture("trackpad-controls")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	scene._trackpad_input(&"end", point + Vector2.LEFT * 50)
	await _ticks(3)
	_check("trackpad:paused_charge_cancelled", not get_tree().paused and sim.state.is_grounded()
			and sim.ollie_charge == 0.0 and sim.tricks.score == 150, _snapshot())
	if virtual_pad or PlatformCaps.has_trackpad_input():
		_check("trackpad:resume_pointer", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
		scene.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		_check("trackpad:focus_loss", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and get_tree().paused)
		scene.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
		await _ticks(2)
		_check("trackpad:stay_paused", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
		await _tap(KEY_ESCAPE)
		await _ticks(2)
		_check("trackpad:focus_resume", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	await _rear_trackpad()
	GameSession.using_trackpad = previous


func _rear_trackpad() -> void:
	# Also exercise cross-process replay with the oriented rails on Turntable.
	if not await _load_level(GameSession.TURNTABLE_LEVEL):
		return
	if DisplayServer.get_name() == "X11":
		_check("trackpad:release_on_exit", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var scene := get_tree().current_scene
	var sim := _sim()
	var point := Vector2(160, 108)
	await _ticks(4)
	_key(KEY_W, true)
	await _ticks(6)
	_key(KEY_W, false)
	await _ticks(3)
	_check("trackpad:rear_coast", sim.carving and sim.state.tangent_velocity.length() > 0.0, _snapshot())
	scene._trackpad_input(&"begin", point)
	await _ticks(16)
	scene._trackpad_input(&"move", point + Vector2.LEFT * 48)
	await _ticks(2)
	_check("trackpad:rear_aim", scene.get_node("TouchControls").aimed_trick() == TrickRun.Kind.KICKFLIP)
	scene._trackpad_input(&"end", point + Vector2.LEFT * 50)
	await _ticks(3)
	_key(KEY_A, true)
	await _ticks(5)
	_key(KEY_A, false)
	await _ticks(1)
	_check("trackpad:rear_spin", sim.tricks.active == TrickRun.Kind.KICKFLIP and sim.state.spin_yaw > 0.0, _snapshot())
	_checkpoint("trackpad_rear")
	await _capture("trackpad-turntable", func(): return sim.state.is_airborne())
	var landed := await _until(func(): return sim.state.is_grounded(), 80)
	_check("trackpad:rear_landing", landed and not sim.state.falling and sim.tricks.score > 0, _snapshot())


func _swipe_story() -> void:
	if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
		return
	var sim := _sim()
	await _ticks(12)
	# Both touch edges can arrive between two physics ticks.
	_touch("TrickButton", true, 1)
	_touch("TrickButton", false, 1, Vector2.LEFT * 36)
	await _ticks(1)
	_check("swipe:instant_left", sim.state.is_airborne() and sim.tricks.active == TrickRun.Kind.KICKFLIP, _snapshot())
	await _until(func(): return sim.state.is_grounded(), 65)
	_check("swipe:instant_caught", sim.tricks.landed == TrickRun.Kind.KICKFLIP)
	for sector in 8:
		if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
			return
		sim = _sim()
		var kind: int = TrickRun.TOUCH_FLIPS[sector]
		var axis := Vector2.UP.rotated(sector * TAU / 8)
		var label: String = "flat:" + TrickRun.NAMES[kind]
		var before := sim.tricks.score
		_touch("TrickButton", true, 1)
		await _ticks(23)
		_drag_to_button("TrickButton", 1, axis * 72)
		await _ticks(6)
		_touch("TrickButton", false, 1, axis * 90)
		await _ticks(7)
		_check(label + ":launch", sim.tricks.active == kind and sim.tricks.grab == TrickRun.NONE, _snapshot())
		await _capture("flat-" + str(sector), func(): return sim.state.is_airborne())
		var landed := await _until(func(): return sim.state.is_grounded(), 70)
		_check(label + ":score", landed and sim.tricks.landed == kind
				and sim.tricks.score == before + TrickRun.POINTS[kind], _snapshot())
		await _ticks(19)
	for sector in 8:
		if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
			return
		sim = _sim()
		var kind: int = TrickRun.AIR_GRABS[sector]
		var label: String = "swipe:" + TrickRun.GRAB_NAMES[kind]
		_touch("TrickButton", true, 1)
		await _ticks(21)
		_drag_to_button("TrickButton", 1, Vector2.LEFT * 65)
		await _ticks(4)
		_drag_to_button("TrickButton", 1, Vector2.LEFT * 170)
		await _ticks(2)
		_check(label + ":still_charging", sim.ollie_charge == 1.0 and not sim.grind_held and not sim.action_held)
		_touch("TrickButton", false, 1, Vector2.LEFT * 170)
		await _ticks(5)
		_check(label + ":launch", sim.tricks.active == TrickRun.Kind.KICKFLIP, _snapshot())
		var axis := Vector2.UP.rotated(sector * TAU / 8)
		_touch("TrickButton", true, 1)
		_touch("TrickButton", false, 1, axis * 90)
		await _ticks(1)
		_check(label + ":buffer", sim.tricks.pending_grab == kind, _snapshot())
		var reached := await _until(func(): return sim.tricks.grab == kind, 40)
		_check(label + ":catch", reached and sim.tricks.active == TrickRun.Kind.KICKFLIP, _snapshot())
		await _ticks(12)
		_check(label + ":release", sim.tricks.grab == TrickRun.NONE and sim.tricks.queued == TrickRun.NONE)
		var landed := await _until(func(): return sim.state.is_grounded(), 65)
		_check(label + ":score", landed and sim.tricks.parts == ["Kickflip", TrickRun.GRAB_NAMES[kind]]
				and sim.tricks.award == 472 and sim.tricks.stance == TrickRun.Stance.RIDE, _snapshot())
	for sector in range(-1, 8):
		await _rail_swipe(sector)


func _rail_swipe(sector: int) -> void:
	if not await _load_level(FIXTURES + "rail.ssk"):
		return
	var sim := _sim()
	_touch("Steering", true, 0)
	_drag_to_button("Steering", 0, Vector2.UP * 85)
	_touch("TrickButton", true, 1)
	await _ticks(6)
	_drag_to_button("Steering", 0, Vector2(-85, -85))
	await _ticks(12)
	_drag_to_button("Steering", 0)
	_touch("TrickButton", false, 1)
	await _ticks(3)
	_touch("TrickButton", true, 1)
	var rest := Vector2.UP * 85 if sector <= 1 else Vector2.ZERO
	_drag_to_button("TrickButton", 1, rest)
	await _ticks(9)
	_touch("Steering", false, 0)
	var reached := await _until(func(): return sim.state.is_grinding(), 100)
	var label := "rail_swipe:%d" % sector
	if not _check(label + ":mount", reached, _snapshot()):
		return
	await _ticks(25)
	var kind := SimState.Grind.NOSEGRIND if sector <= 1 else SimState.Grind.FIFTY_FIFTY
	_check(label + ":hold", sim.state.grind_kind == kind and sim.ollie_charge == 1.0, _snapshot())
	var axis := Vector2.UP.rotated(sector * TAU / 8) if sector >= 0 else Vector2.ZERO
	_drag_to_button("TrickButton", 1, rest + axis * 64)
	await _ticks(3)
	_touch("TrickButton", false, 1, rest + axis * 80)
	# Choose the exit side on takeoff and center after clearing the rail.
	_touch("Steering", true, 0)
	_drag_to_button("Steering", 0, Vector2.RIGHT * 85)
	await _ticks(14)
	_touch("Steering", false, 0)
	var expected: int = TrickRun.TOUCH_FLIPS[sector] if sector >= 0 else TrickRun.Kind.OLLIE
	_check(label + ":pop", sim.state.is_airborne() and sim.tricks.active == expected
			and sim.tricks.grab == TrickRun.NONE and sim.tricks.rails.size() == 1
			and sim.tricks.parts[0] == TrickRun.GRIND_NAMES[kind], _snapshot())
	if sector == 0:
		await _capture("rail-frontside-shove", func(): return sim.state.is_airborne())
	var landed := await _until(func(): return sim.state.is_grounded(), 90)
	_check(label + ":land", landed and sim.tricks.landed == expected and sim.tricks.award > TrickRun.POINTS[expected]
			and TrickRun.NAMES[expected] in sim.tricks.parts, _snapshot())


func _touch_tricks_story() -> void:
	if not await _load_level(FIXTURES + "spine.ssk"):
		return
	var spine := _sim()
	_touch("Steering", true, 0)
	_drag_to_button("Steering", 0, Vector2.UP * 84)
	var approach := await _until(func(): return spine.model.pipes.has(spine.state.surface_id) and spine.state.u > 0.65, 120)
	_drag_to_button("Steering", 0)
	var launch := await _until(func(): return spine.state.is_hanging(), 50)
	var source := spine.state.hang_edge_id
	_drag_to_button("Steering", 0, Vector2.RIGHT * 84)
	await _ticks(9)
	_touch("Steering", false, 0)
	_check("touch:spin_beside_spine", approach and launch and spine.state.spin_yaw < -0.5
			and not spine.query.transfer_candidates(spine.state, spine.max_speed).is_empty()
			and spine.state.hang_edge_id == source and not spine.state.has_maneuver(), _snapshot())
	for carry in [true, false]:
		if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
			return
		var pipe_sim := _sim()
		_touch("Steering", true, 0)
		_drag_to_button("Steering", 0, Vector2.DOWN * 100)
		var climbed := await _until(func(): return (pipe_sim.model.pipes.has(pipe_sim.state.surface_id)
				and pipe_sim.state.u >= 0.68), 110)
		_drag_to_button("Steering", 0, Vector2.UP * 95 if carry else Vector2.ZERO)
		var rising := await _until(func(): return pipe_sim.state.is_airborne() and (not carry or pipe_sim.state.free_air_upright), 50)
		_drag_to_button("Steering", 0, Vector2.LEFT * 84)
		await _ticks(8)
		_touch("Steering", false, 0)
		_check("touch:deck_out" if carry else "touch:vertical_spin", climbed and rising
				and pipe_sim.state.spin_yaw > 0.5 and pipe_sim.state.free_air_upright == carry
				and pipe_sim.state.is_hanging() != carry, _snapshot())
	if not await _load_level("res://tests/levels/legacy/sunset.ssk"):
		return
	var sim := _sim()
	await _ticks(10)
	await _capture("touch-controls")
	_check("touch:no_idle_markers", not get_tree().current_scene.get_node("TouchControls")._root.trick.visible)
	_touch("TrickButton", true, 1)
	await _ticks(18)
	_touch("TrickButton", false, 1)
	await _ticks(4)
	await _capture("touch-flip-ready", func(): return sim.state.is_airborne())
	_touch("TrickButton", true, 1)
	await _ticks(3)
	_touch("TrickButton", false, 1)
	await _ticks(1)
	_check("touch:tap_keeps_ollie", sim.tricks.active == TrickRun.Kind.OLLIE, _snapshot())
	_touch("TrickButton", true, 1)
	_touch("TrickButton", false, 1, Vector2.RIGHT * 80)
	await _ticks(1)
	_check("touch:swipe_to_grab", sim.state.is_airborne() and sim.tricks.grab == TrickRun.Grab.INDY, _snapshot())
	var touch := get_tree().current_scene.get_node("TouchControls") as TouchControls
	var pad := touch._root
	_check("touch:can_repeat", not pad.trick.visible and pad.primary == &"grab", _snapshot())
	_touch("TrickButton", true, 1)
	var landed := await _until(func(): return sim.state.is_grounded(), 90)
	_check("touch:grab_lands", landed and "Indy" in sim.tricks.parts, _snapshot())
	_check("touch:manual", sim.tricks.stance == TrickRun.Stance.MANUAL and sim.tricks.parts == ["Ollie", "Indy", "Manual"])
	_check("touch:charge_at_contact", pad.primary_down and pad.charge > 0.0
			and is_equal_approx(pad.charge, sim.ollie_charge), _snapshot())
	await _ticks(16)
	_touch("TrickButton", false, 1)
	await _ticks(4)
	_check("touch:next_ollie", sim.state.is_airborne() and pad.primary == &"grab", _snapshot())
	# Hold on the right while a flip is available. A hold through landing must
	# become the next charge without a new press or a kickflip on release.
	_touch("TrickButton", true, 1)
	landed = await _until(func(): return sim.state.is_grounded(), 90)
	_check("touch:flip_hold_to_ollie", landed and sim.tricks.landed == TrickRun.Kind.OLLIE
			and pad.primary == &"ollie" and pad.primary_down and sim.ollie_charge > 0.0, _snapshot())
	await _ticks(6)
	await _capture("touch-landing-charge", func(): return sim.state.is_grounded() and pad.charge > 0.0)
	await _ticks(1) # Resume on a physics tick to dispatch the release.
	_touch("TrickButton", false, 1)
	await _ticks(1)
	_check("touch:release_after_landing", sim.state.is_airborne()
			and sim.tricks.active == TrickRun.Kind.OLLIE, _snapshot())

	if not await _load_level(FIXTURES + "rail.ssk"):
		return
	sim = _sim()
	_touch("TrickButton", true, 1)
	await _ticks(12)
	_touch("Steering", true, 0)
	_drag_to_button("Steering", 0, Vector2(-85, -85))
	await _ticks(6)
	_check("touch:charged", sim.ollie_charge > 0.99, _snapshot())
	_drag_to_button("Steering", 0)
	_touch("TrickButton", false, 1)
	await _ticks(3)
	_touch("TrickButton", true, 1)
	var reached := await _until(func(): return sim.state.is_grinding(), 90)
	_touch("Steering", false, 0)
	if not _check("touch:rail_mount", reached, _snapshot()):
		return
	_check("touch:charge_on_mount", is_equal_approx(sim.ollie_charge,
			SimTolerances.FIXED_DT * 1000.0 / sim.ollie_charge_ms), {"charge": sim.ollie_charge})
	await _ticks(20)
	_checkpoint("touch_grind")
	await _capture("touch-grind", func(): return sim.state.is_grinding() and sim.ollie_charge == 1.0)
	await _ticks(1)
	_touch("TrickButton", false, 1)
	await _ticks(1)
	_check("touch:ollie_off_rail", sim.state.is_airborne() and sim.state.velocity.z > 0.0, _snapshot())
	_skater_pose("touch_rail_ollie", SkaterAnimationController.OLLIE)
	await _ticks(6)
	_touch("TrickButton", true, 3)
	await _ticks(2)
	_touch("TrickButton", false, 3, Vector2.RIGHT * 75)
	await _ticks(2)
	_skater_pose("touch_rail_grab", SkaterAnimationController.GRABS[TrickRun.Grab.INDY])

	for button: String in ["spin-left", "spin-right"]:
		if not await _load_level(FIXTURES + "spin_landing.ssk"):
			return
		sim = _sim()
		_touch("TrickButton", true, 1)
		await _ticks(25)
		var direction := 1.0 if button == "spin-left" else -1.0
		_touch("TrickButton", false, 1)
		await _ticks(3)
		_touch("Steering", true, 0)
		_drag_to_button("Steering", 0, Vector2(-direction * 105, 0))
		_touch("TrickButton", true, 1)
		var axis := Vector2.RIGHT if direction > 0 else Vector2.DOWN
		_drag_to_button("TrickButton", 1, axis * 70)
		_touch("TrickButton", false, 1, axis * 80)
		await _ticks(2)
		var kind := TrickRun.Grab.INDY if direction > 0 else TrickRun.Grab.TAILGRAB
		await _capture("touch-" + button + "-steer")
		_check("touch:" + button + ":grab", sim.tricks.grab == kind and sim.last_wish == Vector2.ZERO, _snapshot())
		reached = await _until(func(): return sim.state.is_airborne() and direction * sim.state.spin_yaw >= PI, 60)
		_touch("Steering", false, 0)
		if not _check("touch:" + button + ":half_turn", reached, _snapshot()):
			return
		await _capture("touch-" + button)
		reached = await _until(func(): return sim.state.is_grounded(), 90)
		_check("touch:" + button + ":land", reached and not sim.state.falling
				and TrickRun.GRAB_NAMES[kind] in sim.tricks.parts and sim.tricks.half_turns == 1, _snapshot())
		_checkpoint("touch_land_" + button)
		await _ticks(20)


# Deliberately away from the old fixed controls.
const CONTACTS := {"Steering": Vector2(374, 365), "TrickButton": Vector2(867, 392),
		"UpperRight": Vector2(867, 222)}


func _drag_to_button(button: String, index: int, offset := Vector2.ZERO) -> void:
	var event := InputEventScreenDrag.new()
	event.position = get_viewport().get_final_transform() * (CONTACTS[button] + offset)
	event.index = index
	_events.append(event)


func _touch(button: String, down: bool, index: int, offset := Vector2.ZERO) -> void:
	var event := InputEventScreenTouch.new()
	# Input.parse_input_event takes window pixels, including stretch and letterboxing.
	event.position = get_viewport().get_final_transform() * (CONTACTS[button] + offset)
	event.pressed = down
	event.index = index
	_events.append(event)


func _fall_story() -> void:
	if not await _load_level(FIXTURES + "diagonal_fall.ssk"):
		return
	var sim := _sim()
	if not DebugTools.available:
		_key(KEY_Y, true)
		await _ticks(1)
		_key(KEY_Y, false)
		if not _check("fall:release_ignores_dev_shortcut", not sim.state.falling, _snapshot()):
			return
	_key(KEY_A, true)
	_key(KEY_W, true)
	await _ticks(8)
	_check("fall:diagonal_approach", sim.state.tangent_velocity.x > 0.0 and sim.state.tangent_velocity.y > 0.0, _snapshot())
	await _ticks(5)
	_key(KEY_A, false)
	var reached := await _until(func(): return sim.state.falling, 90)
	_key(KEY_W, false)
	if not _check("fall:wall_starts_bout", reached and sim.state.alive and sim.state.is_grounded(), _snapshot()):
		return
	var impact := sim.state.position
	var entry_depth := sim.state.tangent_velocity.y
	_check("fall:wall_stops_normal", absf(impact.x - sim.model.width) < 0.1
		and is_zero_approx(sim.state.tangent_velocity.x) and entry_depth > 0.0, _snapshot())
	_checkpoint("diagonal_fall_impact")
	await _ticks(30)
	_check("fall:depth_slows_along_wall", is_equal_approx(sim.state.position.x, impact.x)
		and sim.state.position.y > impact.y + 20.0 and absf(sim.state.tangent_velocity.y - entry_depth * 0.5) < 0.1, _snapshot())
	await _capture("fall-diagonal-slide")
	reached = await _until(func(): return not sim.state.falling, 150)
	_checkpoint("fall_recovery")
	_check("fall:checkpoint_recovery", reached and sim.state.alive and sim.state.is_grounded() and sim.state.position.distance_to(sim.checkpoint_position) < 1.0, _snapshot())
	await _capture("fall")
	await _pipe_fall_story()


func _pipe_fall_story() -> void:
	if not await _load_level(FIXTURES + "pipe.ssk"):
		return
	var sim := _sim()
	_key(KEY_S, true)
	await _ticks(27)
	_key(KEY_S, false)
	_key(KEY_D, true)
	_key(KEY_SPACE, true)
	# Approach the depth boundary before the climb. Launch below the air-out band.
	await _ticks(12)
	_key(KEY_D, false)
	var reached := await _until(func(): return sim.model.pipes.has(sim.state.surface_id), 120)
	if not _check("fall:entered_left_pipe", reached, _snapshot()):
		return
	reached = await _until(func(): return sim.model.pipes.has(sim.state.surface_id) and sim.state.u > 0.2, 45)
	var player := get_tree().current_scene.get_node("Player")
	var climb_velocity: Vector3 = player.motion_world(MotionVectors.Kind.ACTUAL)
	if not _check("fall:climbed_left_pipe", reached and climb_velocity.x > 0.5 and climb_velocity.y > 0.5, _snapshot()):
		return
	_key(KEY_SPACE, false)
	reached = await _until(func(): return sim.state.falling, 60)
	if not _check("fall:airborne_depth_wall", reached and sim.state.is_airborne()
			and sim.state.position.y > sim.model.depth - 0.1, _snapshot()):
		return
	var presenter := get_tree().current_scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var rider_velocity := presenter._rider_fall.linear_velocity
	var board_velocity := presenter._board_fall.linear_velocity
	_check("fall:left_pipe_world_launch", rider_velocity.x > 0.5 and rider_velocity.y > 0.5
		and board_velocity.x > 0.5 and board_velocity.y > 0.5,
		{"rider_velocity": _vector(rider_velocity), "board_velocity": _vector(board_velocity), "state": _snapshot()})
	await _capture("fall-left-pipe")


func _lava_story() -> void:
	if not await _load_level(FIXTURES + "lava.ssk"):
		return
	var sim := _sim()
	_key(KEY_W, true)
	var reached := await _until(func(): return not sim.state.alive, 150)
	_key(KEY_W, false)
	_check("lava:input_reaches_hazard", reached, _snapshot())
	if not reached:
		return
	var overlay := get_tree().get_first_node_in_group("death_overlay")
	var recovery := {"count": 0, "physics": false, "alive": false, "tick": 0}
	overlay.finished.connect(func():
		recovery.count += 1
		recovery.physics = Engine.is_in_physics_frame()
		recovery.alive = sim.state.alive
		recovery.tick = _physics_tick)
	await _tap(KEY_ESCAPE)
	var pause := get_tree().current_scene.get_node("PauseMenu")
	var dead_hash := sim.gameplay_hash()
	var hold_ticks := ceili(float(overlay.hold_seconds) / SimTolerances.FIXED_DT)
	await _ticks(hold_ticks + 12)
	_check("lava:pause_freezes_death", get_tree().paused and pause.is_open()
		and not sim.state.alive and sim.gameplay_hash() == dead_hash and recovery.count == 0)
	await _capture("lava-paused")
	# Queue Escape through real input. The remaining hold must still elapse.
	var resume_tick := _physics_tick
	_key(KEY_ESCAPE, true)
	await _ticks(1)
	_key(KEY_ESCAPE, false)
	reached = await _until(func(): return sim.state.alive, hold_ticks + 12)
	_checkpoint("lava_respawn")
	_check("lava:automatic_respawn", reached and sim.state.is_grounded()
		and sim.state.position.distance_to(sim.checkpoint_position) < 1.0, _snapshot())
	_check("lava:physics_recovery_after_resume", recovery.count == 1 and recovery.physics
		and recovery.alive and recovery.tick - resume_tick >= hold_ticks - 2, recovery)
	await _ticks(hold_ticks + 12)
	_check("lava:recovers_once", recovery.count == 1 and sim.state.alive)
	await _capture("lava")
	await _lava_exit_story()


func _lava_exit_story() -> void:
	if not await _load_level(FIXTURES + "lava.ssk"):
		return
	var sim := _sim()
	_key(KEY_W, true)
	var reached := await _until(func(): return not sim.state.alive, 150)
	_key(KEY_W, false)
	if not _check("lava:exit_reaches_hazard", reached, _snapshot()):
		return
	var overlay := get_tree().get_first_node_in_group("death_overlay")
	var recovery := {"count": 0}
	overlay.finished.connect(func(): recovery.count += 1)
	var hold_ticks := ceili(float(overlay.hold_seconds) / SimTolerances.FIXED_DT)
	await _tap(KEY_ESCAPE)
	var dead_hash := sim.gameplay_hash()
	_stop_recording()
	var pause := get_tree().current_scene.get_node("PauseMenu")
	pause.get_node("%QuitButton").grab_focus()
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.MENU_SCENE)
	await _open_parks()
	await _tap(KEY_ENTER)
	await _scene_ready(GameSession.GAMEPLAY_SCENE)
	var replacement := _sim()
	await _ticks(hold_ticks + 12)
	_check("lava:exit_cancels_recovery", not is_instance_valid(overlay)
		and recovery.count == 0 and sim.gameplay_hash() == dead_hash
		and replacement != null and replacement != sim and replacement.state.alive)


func _until(predicate: Callable, limit: int) -> bool:
	for _i in range(limit):
		await _ticks(1)
		if predicate.call():
			return true
	return false


func _scene_ready(path: String) -> bool:
	for _i in range(180):
		await _ticks(1)
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path == path and not GameSession._loading.visible \
				and (path != GameSession.GAMEPLAY_SCENE or _sim() != null):
			await _frames(2)
			return true
	return _check("scene_ready:" + path, false)


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	_events.append(event)
	_held_keys[code] = down


func _pad(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = down
	_events.append(event)


func _axis(axis: JoyAxis, value: float, device: int = 0) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = axis
	event.axis_value = value
	_events.append(event)


func _tap(code: Key) -> void:
	_key(code, true)
	await _ticks(1)
	_key(code, false)
	await _ticks(1)
	await _frames(3)


func _release_all() -> void:
	for code in _held_keys:
		if _held_keys[code]:
			_key(code, false)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _ticks(1)


func _ticks(count: int) -> void:
	for _i in range(count):
		await _observer.stepped


func _frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _check(label: String, passed: bool, details: Dictionary = {}) -> bool:
	var result := {"check": label, "ok": passed, "physics_tick": _physics_tick, "details": details}
	report.checks.append(result)
	if not passed:
		report.errors.append(label)
		_save_trace(label)
	print("RUNTIME_CHECK ", JSON.stringify(result))
	return passed


func _snapshot() -> Dictionary:
	var sim := _sim()
	if sim == null:
		return {}
	var state := sim.state
	return {"tick": state.tick, "hash": state.state_hash(), "position": _vector(state.position), "velocity": _vector(state.velocity), "tangent_velocity": [state.tangent_velocity.x, state.tangent_velocity.y], "surface_id": state.surface_id, "mode": state.mode, "hang_edge": state.hang_edge_id, "falling": state.falling, "alive": state.alive}


func _vector(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _capture(label: String, expected_pose: Callable = Callable()) -> bool:
	var requested_state := _snapshot()
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if expected_pose.is_valid():
		_check("drawn_pose:" + label, expected_pose.call(), _snapshot())
	if img != null and not img.is_empty() and _sim() != null and _sim().state.alive and not get_tree().paused:
		_verify_gameplay_view(label, img)
	var path := _dest.path_join(label + ".png")
	var success := img != null and not img.is_empty() and img.save_png(ProjectSettings.globalize_path(path)) == OK
	if success:
		var loaded := Image.load_from_file(ProjectSettings.globalize_path(path))
		success = loaded != null and not loaded.is_empty() and loaded.get_width() > 0 and loaded.get_height() > 0
	_check("capture:" + label, success, {"path": path, "state": _snapshot()})
	if success:
		report.screenshots.append({"path": path, "width": img.get_width(), "height": img.get_height(), "requested_state": requested_state, "state": _snapshot()})
		if label == "3d":
			report["shot_3d"] = path
	return success


## Sample the drawn rider area, away from the menu and HUD. The follow rig must
## own the active viewport camera and project the visible rider into the image.
func _verify_gameplay_view(label: String, img: Image) -> void:
	var scene := get_tree().current_scene
	var rig := scene.get_node_or_null("World3D/CameraRig3D") as CameraRig3D
	var active := get_viewport().get_camera_3d()
	if not _check("view_camera:" + label, rig != null and active != null and active == rig._cam and rig._rear != null):
		return
	var presenter := scene.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var rider: Node3D = presenter._skater
	if rider == null:
		rider = presenter._rider_fall if presenter._was_falling else presenter._body
	if not _check("view_rider_visible:" + label, rider != null and rider.is_visible_in_tree()):
		return
	var center := rider.global_position
	if presenter._skater_skeleton != null:
		var skeleton := presenter._skater_skeleton
		var pelvis := skeleton.find_bone("pelvis")
		if pelvis >= 0:
			center = skeleton.to_global(skeleton.get_bone_global_pose(pelvis).origin)
	var screen := active.unproject_position(center)
	if not _check("view_rider:" + label, active.is_position_in_frustum(center)
			and get_viewport().get_visible_rect().has_point(screen), {"screen": [screen.x, screen.y]}):
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var image_point := Vector2i(screen / viewport_size * Vector2(img.get_size()))
	var visible_primitives := RenderingServer.viewport_get_render_info(get_viewport().get_viewport_rid(),
		RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	var radius := maxi(12, img.get_height() / 16)
	var low := Color.WHITE
	var high := Color.BLACK
	for y in range(maxi(0, image_point.y - radius), mini(img.get_height(), image_point.y + radius), 2):
		for x in range(maxi(0, image_point.x - radius), mini(img.get_width(), image_point.x + radius), 2):
			var color := img.get_pixel(x, y)
			low = Color(minf(low.r, color.r), minf(low.g, color.g), minf(low.b, color.b))
			high = Color(maxf(high.r, color.r), maxf(high.g, color.g), maxf(high.b, color.b))
	var contrast := maxf(high.r - low.r, maxf(high.g - low.g, high.b - low.b))
	_check("view_pixels:" + label, visible_primitives > 0 and contrast > 0.08, {"local_rgb_span": contrast, "sample_radius_px": radius, "visible_primitives": visible_primitives})


func _save_trace(label: String) -> void:
	if _dest.is_empty():
		return
	var sim := _sim()
	var frames: Array = []
	if sim != null and sim.trace != null:
		frames = sim.trace.frames.slice(maxi(0, sim.trace.frames.size() - 180))
	var path := _dest.path_join("failure-trace-%d.json" % report.failure_traces.size())
	var file := FileAccess.open(path, FileAccess.WRITE)
	report.failure_traces.append(path)
	if file != null:
		file.store_string(JSON.stringify({"check": label, "state": _snapshot(), "input_events": _input_log, "recent_trace": JSON.parse_string(SimSnapshot.encode({"frames": frames})), "recording": _recording_path}, "  "))
		file.close()


func _checkpoint(label: String) -> void:
	var sim := _sim()
	if sim != null:
		report.checkpoints[label] = {"hash": sim.gameplay_hash(), "state": _snapshot(), "snapshot": JSON.parse_string(SimSnapshot.encode(sim.gameplay_snapshot()))}


func _start_recording() -> void:
	_recording_sim = _sim()
	_recording_path = _dest.path_join("recording-%d.jsonl" % report.recordings.size())
	if _check("start_recording", _recording_sim.start_recording(_recording_path), {"path": _recording_path}):
		report.recordings.append({"path": _recording_path, "level": get_tree().current_scene.get_node("RampLevel").level_path})


func _stop_recording() -> void:
	if _recording_sim == null:
		return
	var summary := _recording_sim.stop_recording()
	_check("finish_recording", str(summary.get("error", "")).is_empty(), {"path": _recording_path, "events": summary.get("event_count", 0)})
	_recording_sim = null


func _finish() -> void:
	_stop_recording()
	report["final_state"] = _snapshot()
	_events.clear()
	get_tree().paused = false
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == GameSession.GAMEPLAY_SCENE:
		var teardown := await TEARDOWN.return_to_menu(get_tree())
		_check("unloaded_gameplay_and_released_audio", teardown.at_menu and teardown.pending.is_empty(), teardown)
	if _diagnostics.unexpected_count() > 0:
		report.errors.append("Unexpected runtime diagnostics: %d" % _diagnostics.unexpected_count())
	report["diagnostics"] = _diagnostics.entries
	_diagnostics.stop()
	report["completed"] = true
	report["verified_physics_ticks"] = _verified_ticks
	report["check_count"] = report.checks.size()
	report["failed"] = report.checks.filter(func(item): return not item.ok).size()
	report["input_events"] = _input_log
	var code := 0 if report.errors.is_empty() and report.check_count > 0 else 1
	if not _report_path.is_empty():
		var file := FileAccess.open(_report_path, FileAccess.WRITE)
		if file == null:
			report.errors.append("Failed writing final report: " + error_string(FileAccess.get_open_error()))
			code = 1
		else:
			var final_text := JSON.stringify(report, "  ")
			file.store_string(final_text)
			file.flush()
			var write_error := file.get_error()
			var written_bytes := file.get_length()
			file.close()
			var expected_bytes := final_text.to_utf8_buffer().size()
			if write_error != OK or written_bytes != expected_bytes:
				report.errors.append("Cannot flush final report %s: expected %d bytes, wrote %d (%s)" % [_report_path, expected_bytes, written_bytes, error_string(write_error)])
				code = 1
	print("RUNTIME_COMPLETE ", JSON.stringify({"completed": true, "check_count": report.check_count, "failed": report.failed, "errors": report.errors, "report": _report_path}))
	get_tree().paused = false
	get_tree().quit(code)
