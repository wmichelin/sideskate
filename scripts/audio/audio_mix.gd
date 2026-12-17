class_name AudioMix
extends AudioStreamPlayer
## One soundtrack per session. The game bus keeps each cue's speed/impact dynamics.

const GAME_BUS := &"Game"
const MUSIC_DB := -14.0
var game_level := 100
var music_level := 100
var muted := false
var _path := ""


func setup(path: String) -> void:
	name = "Music"
	process_mode = Node.PROCESS_MODE_ALWAYS
	stream = preload("res://assets/audio/concrete_sunset.ogg")
	if AudioServer.get_bus_index(GAME_BUS) == -1:
		# Append explicitly so the Web Audio sample buses keep the same order.
		AudioServer.add_bus(AudioServer.bus_count)
		AudioServer.set_bus_name(AudioServer.bus_count - 1, GAME_BUS)
	_path = path
	var config := ConfigFile.new()
	if not path.is_empty() and config.load(path) == OK:
		game_level = clampi(int(config.get_value("audio", "game", 100)), 0, 100)
		music_level = clampi(int(config.get_value("audio", "music", 100)), 0, 100)
		muted = config.get_value("audio", "muted", false) == true
	apply_levels()


func apply_levels() -> void:
	var game := AudioServer.get_bus_index(GAME_BUS)
	AudioServer.set_bus_mute(game, muted or game_level == 0)
	AudioServer.set_bus_volume_linear(game, maxf(game_level, 1) / 100.0)
	volume_linear = 0.0 if muted else db_to_linear(MUSIC_DB) * music_level / 100.0


func toggle_mute() -> void:
	muted = not muted
	apply_levels()
	save()


func save() -> void:
	if _path.is_empty():
		return
	var config := ConfigFile.new()
	config.set_value("audio", "game", game_level)
	config.set_value("audio", "music", music_level)
	config.set_value("audio", "muted", muted)
	if config.save(_path) != OK:
		push_warning("Could not save audio settings")
