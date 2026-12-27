extends RefCounted
## Exercise the same config file format used on desktop and phones.


func cases() -> Array:
	return ["round_trip", "damaged_settings"]


func run() -> bool:
	return round_trip() and damaged_settings()


func round_trip() -> bool:
	var path := "user://test_audio_%d.cfg" % Time.get_ticks_usec()
	var mixer := AudioMix.new()
	mixer.setup(path)
	mixer.game_level = 0
	mixer.music_level = 37
	mixer.toggle_mute()
	mixer.free()
	var restored := AudioMix.new()
	restored.setup(path)
	var ok := restored.game_level == 0 and restored.music_level == 37 and restored.muted
	restored.toggle_mute()
	ok = ok and is_equal_approx(restored.volume_linear, db_to_linear(AudioMix.MUSIC_DB) * 0.37)
	ok = ok and AudioServer.is_bus_mute(AudioServer.get_bus_index(AudioMix.GAME_BUS))
	restored.free()
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(path + suffix)
	GameSession.audio.apply_levels()
	return ok


func damaged_settings() -> bool:
	var path := "user://test_audio_%d.cfg" % Time.get_ticks_usec()
	var file := ConfigFile.new()
	file.set_value("audio", "game", [])
	file.set_value("audio", "music", -5)
	file.set_value("audio", "muted", "true")
	if file.save(path) != OK:
		return false
	var mixer := AudioMix.new()
	mixer.setup(path)
	var ok := not mixer.muted and mixer.game_level == 100 and mixer.music_level == 0
	mixer.music_level = 40
	mixer.toggle_mute()
	mixer.toggle_mute()
	ok = ok and not mixer.save_failed and ProfileFile.replace_text(path, "damaged") == OK
	mixer.free()
	var restored := AudioMix.new()
	restored.setup(path)
	ok = ok and not restored.save_failed and restored.muted and restored.music_level == 40
	restored.free()
	DirAccess.remove_absolute(path + ".bak")
	restored = AudioMix.new()
	restored.setup(path)
	restored.save()
	ok = ok and restored.save_failed and FileAccess.get_file_as_string(path) == "damaged"
	restored.free()
	DirAccess.remove_absolute(path)
	GameSession.audio.apply_levels()
	return ok
