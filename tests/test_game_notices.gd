extends RefCounted
## Read actual notice text through Settings and back out of a paused run one screen at a time.


func cases() -> Array:
	return ["offline_notices", "paused_gamepad_back"]


func run() -> bool:
	return offline_notices() and paused_gamepad_back()


func offline_notices() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var menu := preload("res://scenes/start_menu.tscn").instantiate()
	tree.root.add_child(menu)
	var settings: AudioControls = menu._audio
	settings.settings.pressed.emit()
	settings._info.pressed.emit()
	var view := settings._notices
	var ok: bool = settings.is_open() and not menu._stage.visible and not settings._panel.visible
	ok = ok and view.is_visible_in_tree() and view._tabs[0].has_focus()
	var privacy := view._body.get_parsed_text()
	for phrase in ["Daily Spot", "View rankings", "Post best", "Remove a score", "90 days", "offline", "Off by default", "GameAnalytics", "stats ID", "Turn off", GameNotices.POLICY_URL]:
		ok = ok and privacy.contains(phrase)
	view._tabs[1].pressed.emit()
	ok = ok and view._body.get_parsed_text().contains(Engine.get_license_text())
	view._tabs[2].pressed.emit()
	var fonts := view._body.get_parsed_text().replace("\r", "")
	for path in ["res://assets/street/OFL.txt", "res://assets/fonts/LICENSE-DejaVu.txt"]:
		var license := FileAccess.get_file_as_string(path).replace("\r", "")
		ok = ok and not license.is_empty() and fonts.contains(license)
	view._tabs[3].pressed.emit()
	var libraries := view._body.get_parsed_text()
	for component in Engine.get_copyright_info():
		ok = ok and libraries.contains(component.name)
	for license in Engine.get_license_info().values():
		ok = ok and libraries.contains(license)
	view.closed.emit()
	ok = ok and settings.is_open() and settings._info.has_focus() and settings._panel.visible
	settings.close_settings()
	ok = ok and settings.settings.has_focus() and menu._stage.visible
	ok = ok and GameSession.daily_ranks._pending.is_empty()
	menu.free()
	return ok


func paused_gamepad_back() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var prior_pad := GameSession._active_pad
	var pause := preload("res://scenes/pause_menu.tscn").instantiate()
	tree.root.add_child(pause)
	pause.open_pause()
	var settings: AudioControls = pause._audio
	settings.open_settings()
	settings._info.grab_focus()
	_press(tree, JOY_BUTTON_A)
	var ok := tree.paused and settings._notices != null
	_press(tree, JOY_BUTTON_B)
	ok = ok and tree.paused and settings.is_open() and settings._info.has_focus()
	_press(tree, JOY_BUTTON_START)
	ok = ok and tree.paused and not settings.is_open() and settings.settings.has_focus()
	pause.close_pause()
	pause.free()
	GameSession._active_pad = prior_pad
	return ok and not tree.paused


func _press(tree: SceneTree, index: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 3
		event.button_index = index
		event.pressed = pressed
		tree.root.push_input(event, true)
