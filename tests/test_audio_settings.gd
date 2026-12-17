extends RefCounted
## Exercise the same config file format used on desktop and phones.


func run() -> bool:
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
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	GameSession.audio.apply_levels()
	return ok
