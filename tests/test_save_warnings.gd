extends RefCounted
## Block only the test profiles' staging paths, then let each save recover.


func expected_errors() -> Dictionary:
	return {
		"Could not save park records on this device.": 1,
		"Could not save audio settings": 1,
	}


func run() -> bool:
	var base := "user://test-save-notice-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var park := base + "-park.cfg"
	var sound := base + "-sound.cfg"
	var original_progress := GameSession.progress
	var original_audio := GameSession.audio
	var selected := GameSession.selected_park
	GameSession.progress = ParkProgress.new(park)
	GameSession.audio = AudioMix.new()
	GameSession.audio.setup(sound)
	var pause := preload("res://scenes/pause_menu.tscn").instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(pause)
	var ok := _exercise(pause, park, sound)
	pause.close_pause()
	pause.free()
	GameSession.audio.free()
	GameSession.audio = original_audio
	GameSession.audio.apply_levels()
	GameSession.progress = original_progress
	GameSession.selected_park = selected
	for path in [park, sound]:
		for suffix in ["", ".bak", ".tmp"]:
			DirAccess.remove_absolute(path + suffix)
	return ok


func _exercise(pause: Node, park: String, sound: String) -> bool:
	var controls: AudioControls = pause._audio
	var warning := controls._warning
	pause.open_pause()
	var ok := not warning.is_visible_in_tree()
	pause.close_pause()
	if DirAccess.make_dir_absolute(park + ".tmp") != OK or DirAccess.make_dir_absolute(sound + ".tmp") != OK:
		return false
	GameSession.progress.finish_bridge(475, 0)
	GameSession.selected_park = GameSession.ALLEY_LEVEL
	GameSession.progress.finish_match(ParkGoals.ALLEY, 1)
	pause.open_pause()
	ok = ok and warning.is_visible_in_tree() and warning.text.contains("progress")
	pause._select.pressed.emit()
	ok = ok and not warning.is_visible_in_tree() and pause._picker._status.text.contains("progress")
	ok = ok and pause._picker._record.text.begins_with("BEST   1 MATCH\n")
	pause._picker.closed.emit()
	controls.mute.pressed.emit()
	ok = ok and GameSession.audio.muted and warning.text.contains("progress") and warning.text.contains("sound")
	ok = ok and warning.size.x <= 184 and not warning.get_rect().intersects(controls.shortcuts.get_rect())
	controls.open_settings()
	ok = ok and warning.is_visible_in_tree() and warning.text.contains("sound") and not warning.text.contains("progress")
	ok = ok and controls._safe.encloses(warning.get_global_rect())
	controls._info.pressed.emit()
	ok = ok and not warning.is_visible_in_tree()
	controls._notices.closed.emit()
	ok = ok and warning.is_visible_in_tree()
	DirAccess.remove_absolute(sound + ".tmp")
	controls._music.value = 33
	controls._music.drag_ended.emit(true)
	ok = ok and not warning.is_visible_in_tree() and not GameSession.audio.save_failed
	controls.close_settings()
	ok = ok and warning.is_visible_in_tree() and warning.text.contains("progress") and not warning.text.contains("sound")
	pause.close_pause()
	DirAccess.remove_absolute(park + ".tmp")
	GameSession.progress.finish_bridge(875, 0)
	pause.open_pause()
	return ok and not warning.is_visible_in_tree() and ParkProgress.new(park).bridge_record().best == 875
