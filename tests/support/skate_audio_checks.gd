extends RefCounted
## Exercise the audio players and assets used by the actual gameplay scene.

func run() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = preload("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	var audio := main.get_node("SkateAudio") as SkateAudio
	var contact := audio.get_node("Contact") as AudioStreamPlayer
	var impact := audio.get_node("Impact") as AudioStreamPlayer
	var state := SimState.new()
	state.mode = SimState.Mode.GROUNDED
	audio.observe_tick(state, false)
	var ok := _check(not contact.playing and not impact.playing, "Spawn at rest must be silent")
	state.tangent_velocity = Vector2(100, 0)
	audio.observe_tick(state, false)
	var low_pitch := contact.pitch_scale
	var low_volume := contact.volume_db
	var rolling := contact.get_stream_playback()
	state.tangent_velocity = Vector2(800, 0)
	audio.observe_tick(state, false)
	ok = _check(contact.playing and contact.stream == audio.wheels
		and audio.wheels.loop_mode == AudioStreamWAV.LOOP_FORWARD
		and contact.get_stream_playback() == rolling and contact.pitch_scale > low_pitch
		and contact.volume_db > low_volume, "Wheels must run one speed-sensitive continuous loop") and ok

	state.mode = SimState.Mode.AIRBORNE
	audio.observe_tick(state, true)
	var pop := impact.get_stream_playback()
	audio.observe_tick(state, false)
	ok = _check(not contact.playing and impact.stream == audio.pop and pop != null
		and impact.get_stream_playback() == pop, "A successful pop must sound once and clear the wheels") and ok
	state.mode = SimState.Mode.GROUNDED
	audio.observe_tick(state, false)
	var landing := impact.get_stream_playback()
	audio.observe_tick(state, false)
	ok = _check(impact.stream == audio.landing and landing != null
		and impact.get_stream_playback() == landing, "Landing must sound once") and ok

	var run := TrickRun.new()
	run.active = TrickRun.Kind.HEELFLIP
	run.progress = 0.22
	audio._flip_sound(run)
	var flick := audio._shoe.get_stream_playback()
	audio._flip_sound(run)
	ok = _check(flick != null and audio._shoe.stream == audio.FLICK
			and audio._shoe.get_stream_playback() == flick, "One flick per rotation") and ok
	run.progress = 0.72
	audio._flip_sound(run)
	ok = _check(audio._shoe.stream == audio.CATCH and audio._shoe.playing, "Foot catch has its own cue") and ok
	state.mode = SimState.Mode.AIRBORNE
	state.velocity.z = -1050
	audio.observe_tick(state, false)
	state.mode = SimState.Mode.GROUNDED
	audio.observe_tick(state, false)
	ok = _check(impact.stream == audio.landing and impact.pitch_scale < 0.9, "Heavy landing sounds deeper") and ok
	state.mode = SimState.Mode.GRINDING
	state.grind_along = -125.0
	audio.observe_tick(state, false)
	low_pitch = contact.pitch_scale
	low_volume = contact.volume_db
	var scraping := contact.get_stream_playback()
	state.grind_along = -720.0
	audio.observe_tick(state, false)
	ok = _check(contact.playing and contact.stream == audio.rail
		and audio.rail.loop_mode == AudioStreamWAV.LOOP_FORWARD
		and contact.get_stream_playback() == scraping and contact.pitch_scale > low_pitch
		and contact.volume_db > low_volume, "Rail scrape must follow signed grind speed") and ok
	tree.paused = true
	ok = _check(contact.stream_paused and impact.stream_paused, "Pause must silence both voices") and ok
	tree.paused = false
	state.falling = true
	audio.observe_tick(state, false)
	var fall := impact.get_stream_playback()
	audio.observe_tick(state, false)
	ok = _check(not contact.playing and impact.stream == audio.fall and fall != null
		and impact.get_stream_playback() == fall, "One wipeout must produce one impact") and ok
	state.alive = false
	audio.observe_tick(state, false)
	ok = _check(not contact.playing and not impact.playing, "Death must stop contact and impact voices") and ok
	main.free()
	return ok


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error(message)
	return ok
