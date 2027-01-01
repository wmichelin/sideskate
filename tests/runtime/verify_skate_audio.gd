extends SceneTree
## Native headless audio gate. Capture the game's master mix while InputMap drives
## the unmodified gameplay scene. Physics owns inputs; the mixer supplies the evidence.

const TEARDOWN := preload("res://tests/support/gameplay_teardown.gd")

class AfterPlayer extends Node:
	signal stepped

	func _physics_process(_delta: float) -> void:
		stepped.emit()

var _observer := AfterPlayer.new()
var _capture := AudioEffectCapture.new()
var _recorder := AudioEffectRecord.new()
var _checks: Array = []
var _heard := {}
var _last_impact: AudioStreamPlayback
var _destination := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	_destination = args[0]
	Input.use_accumulated_input = false
	_observer.process_mode = Node.PROCESS_MODE_ALWAYS
	_observer.process_physics_priority = 10000
	root.add_child(_observer)
	_check("cue_edges_and_speed_response", load("res://tests/support/skate_audio_checks.gd").new().run())
	_capture.buffer_length = 1.0
	AudioServer.add_bus_effect(0, _capture)
	AudioServer.add_bus_effect(0, _recorder)
	_recorder.set_recording_active(true)
	var session := root.get_node("GameSession")
	session.return_to_menu()
	await _ticks(15)
	var music := session.get_node("Music") as AudioMix
	music.seek(music.stream.get_length() - 0.1)
	await _ticks(24)
	_check("music_looped", music.playing and music.get_playback_position() < 1.0)
	var voice := music.get_stream_playback()
	await _check_mix("home", true)
	await _flat_story()
	await _rail_story()
	root.get_node("GameSession").return_to_menu()
	await _ticks(24)
	music.music_level = 100
	music.apply_levels()
	await _ticks(8)
	await _check_mix("menu", true)
	_check("one_continuous_soundtrack", voice == music.get_stream_playback())
	voice = null
	_recorder.set_recording_active(false)
	var wav := _recorder.get_recording()
	var audio_path := _destination.path_join("skating.wav")
	_check("saved_native_mix", wav != null and wav.data.size() > 4096 and wav.save_to_wav(audio_path) == OK)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	# Finish while the wheels are still turning, as a real gameplay story can.
	await _load("flat")
	_key(KEY_W, true)
	await _ticks(20)
	_key(KEY_W, false)
	var teardown := await TEARDOWN.return_to_menu(self)
	_check("released_rolling_audio_before_exit", teardown.at_menu and teardown.pending.is_empty()
		and "SkateAudio/Contact (res://assets/audio/wheels.wav)" in teardown.watched
		and "GameSession/Music" in teardown.watched, teardown)
	var failed := _checks.filter(func(c): return not c.ok).size()
	var report := {"completed": true, "check_count": _checks.size(), "checks": _checks,
		"errors": [], "failed": failed, "mix_rate": AudioServer.get_mix_rate(), "wav": audio_path}
	var file := FileAccess.open(_destination.path_join("report.json"), FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	quit(0 if failed == 0 else 1)


func _flat_story() -> void:
	await _load("spin_landing")
	var music := root.get_node("GameSession/Music") as AudioMix
	await _check_mix("music_at_spawn", true)
	# Isolate the wheels so the music cannot hide a missing contact cue.
	music.music_level = 0
	music.apply_levels()
	await _ticks(8)
	await _check_mix("stationary_board", false)
	_key(KEY_W, true)
	await _ticks(20)
	_key(KEY_W, false)
	await _check_mix("wheels", true)
	music.game_level = 0
	music.apply_levels()
	await _ticks(8)
	await _check_mix("game_zero", false)
	music.game_level = 100
	music.music_level = 100
	music.apply_levels()
	await _ticks(8)
	_key(KEY_ESCAPE, true)
	await _ticks(2)
	_key(KEY_ESCAPE, false)
	_check("paused_through_menu", paused and not music.stream_paused and current_scene.get_node("SkateAudio/Contact").stream_paused)
	await _ticks(12)
	await _check_mix("paused", true)
	var controls := current_scene.get_node("PauseMenu/Root/AudioControls")
	controls.mute.pressed.emit()
	await _ticks(8)
	await _check_mix("pause_mute", false)
	controls.settings.pressed.emit()
	controls._game.value = 42
	controls._music.value = 65
	_key(KEY_ESCAPE, true)
	await _ticks(2)
	_key(KEY_ESCAPE, false)
	_check("settings_back_keeps_pause", paused and not controls.is_open() and music.muted)
	controls.mute.pressed.emit()
	_check("restore_mix", music.game_level == 42 and music.music_level == 65
		and is_equal_approx(music.volume_linear, db_to_linear(AudioMix.MUSIC_DB) * 0.65)
		and is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(AudioMix.GAME_BUS)), 0.42))
	await _ticks(8)
	await _check_mix("pause_unmute", true)
	music.game_level = 100
	music.apply_levels()
	_key(KEY_ESCAPE, true)
	await _ticks(2)
	_key(KEY_ESCAPE, false)
	_key(KEY_SPACE, true)
	await _ticks(18)
	var sim: PlayerSim = current_scene.get_node("Player").get_sim()
	_check("charged_after_resume", not paused and sim.ollie_charge > 0.99)
	_check("music_resumed", music.playing and not music.stream_paused)
	_key(KEY_SPACE, false)
	await _ticks(72)
	_check("one_pop_and_one_landing", _heard.get("pop", 0) == 1
		and _heard.get("landing", 0) == 1 and _heard.get("fall", 0) == 0,
		{"pop": _heard.get("pop", 0), "land": _heard.get("landing", 0), "fall": _heard.get("fall", 0)})


func _rail_story() -> void:
	await _load("rail")
	var music := root.get_node("GameSession/Music") as AudioMix
	music.music_level = 0
	music.apply_levels()
	# Carve left toward the rail, pop and hold Ollie to catch it.
	_key(KEY_W, true)
	_key(KEY_SPACE, true)
	await _ticks(12)
	_key(KEY_A, true)
	await _ticks(6)
	_key(KEY_W, false)
	_key(KEY_A, false)
	_key(KEY_SPACE, false)
	await _ticks(3)
	_key(KEY_SPACE, true)
	var contact := current_scene.get_node("SkateAudio/Contact") as AudioStreamPlayer
	var sim: PlayerSim = current_scene.get_node("Player").get_sim()
	for tick in 90:
		await _ticks(1)
		if sim.state.is_grinding():
			break
	_check("rail_scrape_active", sim.state.is_grinding() and contact.playing and contact.stream == (current_scene.get_node("SkateAudio") as SkateAudio).rail,
		{"state": sim.state.mode, "surface": sim.state.surface_id, "time": sim.state.tick, "position": str(sim.state.position)})
	await _check_mix("rail", true)
	_key(KEY_W, true)
	await _ticks(100)
	_key(KEY_W, false)
	_key(KEY_SPACE, false)
	_check("steady_grind", sim.state.is_grinding() and contact.playing and _heard.get("fall", 0) == 0)


func _load(level: String) -> void:
	root.get_node("GameSession").play_level("res://tests/levels/runtime/%s.ssk" % level)
	await _ticks(8)
	_heard.clear()
	_last_impact = null


func _ticks(count: int) -> void:
	for i in count:
		await _observer.stepped
		if current_scene == null:
			continue
		var impact := current_scene.get_node_or_null("SkateAudio/Impact") as AudioStreamPlayer
		if impact != null and impact.playing:
			var voice := impact.get_stream_playback()
			if voice != null and voice != _last_impact:
				var cue := impact.stream.resource_path.get_file().get_basename()
				_heard[cue] = int(_heard.get(cue, 0)) + 1
				_last_impact = voice


func _check_mix(section: String, audible: bool) -> void:
	_capture.clear_buffer()
	await _ticks(14)
	var samples := _capture.get_buffer(_capture.get_frames_available())
	var energy := 0.0
	for frame in samples:
		energy += frame.length_squared() * 0.5
	var rms := sqrt(energy / maxi(samples.size(), 1))
	var correct_volume := rms > 0.001 if audible else rms < 0.0001
	_check("mix_" + section, samples.size() >= 256 and correct_volume,
		{"stereo_frames": samples.size(), "rms": rms})


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _check(label: String, ok: bool, details := {}) -> void:
	_checks.append({"name": label, "ok": ok, "details": details})
	print("AUDIO_CHECK ", JSON.stringify(_checks.back()))
