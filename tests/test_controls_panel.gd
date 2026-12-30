extends RefCounted


func cases() -> Array:
	return ["topic_navigation", "board_directions", "trackpad_guide"]


func run() -> bool:
	return topic_navigation() and board_directions() and trackpad_guide()


func topic_navigation() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var previous: Variant = PlatformCaps.mobile_os_override
	var pad := GameSession._active_pad
	PlatformCaps.mobile_os_override = true
	GameSession._active_pad = -1
	var menu := preload("res://scenes/start_menu.tscn").instantiate()
	tree.root.add_child(menu)
	var open := menu.get_node("%ControlsButton") as Button
	open.pressed.emit()
	var panel: Control = menu._controls_panel
	var parks := _text(panel)
	var ok: bool = panel._back.has_focus() and panel._tabs[ControlsCatalog.Topic.PARKS].button_pressed \
			and parks.contains("Left half") and parks.contains("Right half")
	panel._tabs[ControlsCatalog.Topic.QUICK].pressed.emit()
	var quick := _text(panel)
	ok = ok and quick.contains("Drag on the left") and not quick.contains("Hold SPIN") \
			and quick.contains("2P Duel") and quick.contains("different flips")
	for course in BridgeTrial.TITLES:
		ok = ok and quick.contains(course)
	# Picking up a controller changes the hints without losing the open topic.
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = 0.85
	tree.root.push_input(event, true)
	panel._process(0.0)
	ok = ok and _text(panel).contains("left stick") and _text(panel).contains("D-pad")
	panel._next.grab_focus()
	_accept(tree)
	var timed := _text(panel)
	ok = ok and timed.contains("Daily Spot") and timed.contains("Trick Match") and timed.contains("one jump")
	for tab in panel._tabs:
		tab.pressed.emit()
		ok = ok and tab.button_pressed and panel._rows.get_child_count() == 8
		for row in panel._rows.get_children():
			ok = ok and row.get_combined_minimum_size().x <= 1100.0
	panel._next.grab_focus()
	_accept(tree)
	ok = ok and panel._tabs[0].button_pressed and _text(panel).contains("2P Duel")
	panel._back.grab_focus()
	_accept(tree)
	ok = ok and menu._controls_panel == null and open.has_focus()
	menu.free()
	GameSession._active_pad = pad
	PlatformCaps.mobile_os_override = previous
	return ok


func _text(panel: Control) -> String:
	var words := PackedStringArray()
	for row in panel._rows.get_children():
		for label in row.get_children():
			words.append(label.text)
	return " ".join(words)


func _accept(tree: SceneTree) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = JOY_BUTTON_A
		event.pressed = pressed
		tree.root.push_input(event, true)


func board_directions() -> bool:
	for left in [false, true]:
		for mirrored in [false, true]:
			for touch in [false, true]:
				var rows := ControlsCatalog.page(ControlsCatalog.Topic.FLIPS, touch, mirrored, left)
				for key in KeyboardFlips.TRICKS.size():
					var sector: int = KeyboardFlips.SECTORS[key]
					var row: Array = rows[TrickRun.screen_sector(sector, mirrored, left)]
					if not row[1].begins_with(TrickRun.NAMES[KeyboardFlips.TRICKS[key]]) or not row[1].ends_with(
							TrickRun.GRAB_NAMES[TrickRun.AIR_GRABS[sector]]):
						return false
					if not touch and not row[0].ends_with(str(key + 1)):
						return false
	return true


func trackpad_guide() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var pad := GameSession._active_pad
	var trackpad := GameSession.using_trackpad
	GameSession.note_trackpad()
	var panel := preload("res://scenes/controls_panel.tscn").instantiate()
	tree.root.add_child(panel)
	var ok := _text(panel).contains("No click needed")
	for tab in panel._tabs:
		tab.pressed.emit()
		for row in panel._rows.get_children():
			ok = ok and row.get_combined_minimum_size().x <= 1100.0
	panel._tabs[ControlsCatalog.Topic.FLIPS].pressed.emit()
	ok = ok and _text(panel).contains("Swipe up") and _text(panel).contains("/  1")
	var button := InputEventJoypadButton.new()
	button.pressed = true
	GameSession.note_device(button)
	panel._process(0)
	ok = ok and _text(panel).contains("Right stick") and not GameSession.using_trackpad
	panel.free()
	GameSession._active_pad = pad
	GameSession.using_trackpad = trackpad
	return ok
