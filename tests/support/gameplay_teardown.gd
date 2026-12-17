extends RefCounted
## The native mixer retires stopped playbacks on its own clock. Keep the engine
## running after the normal menu transition until the final voices are released.

static func return_to_menu(tree: SceneTree) -> Dictionary:
	var voices := _active_voices(tree.current_scene)
	var session := tree.root.get_node("GameSession")
	session.return_to_menu()
	# In movie mode the mixer only advances when a frame is encoded.
	# A software Vulkan device may produce fewer than ten frames per second.
	var recording := not Engine.get_write_movie_path().is_empty()
	var deadline := Time.get_ticks_msec() + (20000 if recording else 2000)
	var pending := voices.keys()
	var at_menu := false
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		at_menu = tree.current_scene != null and tree.current_scene.scene_file_path == session.MENU_SCENE
		pending = voices.keys().filter(func(path): return voices[path].get_ref() != null)
		if at_menu and session.audio.playing:
			# The soundtrack intentionally survives scene swaps. Retire it for engine exit.
			voices["GameSession/Music"] = weakref(session.audio.get_stream_playback())
			session.audio.stop()
			continue
		if at_menu and pending.is_empty():
			break
	return {"at_menu": at_menu, "watched": voices.keys(), "pending": pending}


static func _active_voices(scene: Node) -> Dictionary:
	var voices := {}
	for node in scene.find_children("*", "AudioStreamPlayer", true, false):
		var player := node as AudioStreamPlayer
		if player.playing:
			var name := "%s (%s)" % [scene.get_path_to(player), player.stream.resource_path]
			voices[name] = weakref(player.get_stream_playback())
	return voices
