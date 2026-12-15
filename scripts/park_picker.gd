class_name ParkPicker
extends Control

signal closed

const PARKS := {
	GameSession.RAIL_LEVEL: [SchoolMissions.PARK, "Endless flat   /   Slappy curb   /   Wallrides", preload("res://assets/street/first_line.jpg")],
	GameSession.SUNSET_LEVEL: [ParkGoals.SUNSET, "Slappy curbs   /   Long wall", preload("res://assets/street/sunset.jpg")],
	GameSession.HARBOR_LEVEL: [ParkGoals.HARBOR, "Street rails   /   Wallrides", preload("res://assets/street/harbor_yard.jpg")],
	GameSession.LAVA_LEVEL: [ParkGoals.LAVA, "Lava gaps   /   Ramp jumps", preload("res://assets/street/lava_loop.jpg")],
	GameSession.BOWLS_LEVEL: [ParkGoals.BOWLS, "Twin spines   /   Transfers", preload("res://assets/street/moonlit_bowls.jpg")],
	GameSession.HALFPIPE_LEVEL: [ParkGoals.HALFPIPE, "Wall to wall   /   Big airs", preload("res://assets/street/dawn_halfpipe.jpg")],
}

var _paths := GameSession.PARKS.duplicate()
var _preview := TextureRect.new()
var _title := Label.new()
var _features := Label.new()
var _record := Label.new()
var _status := Label.new()
var _skate := Button.new()
var _index := 0
var _finger := -1
var _start := Vector2.ZERO
var _input_buttons: Array[Button] = []


func _ready() -> void:
	size = Vector2(1280, 720)
	if DebugTools.available:
		for file in DirAccess.get_files_at("res://debug_levels"):
			if file.ends_with(".ssk") and not file.begins_with("_"):
				_paths.append("res://debug_levels/" + file)
	_index = maxi(0, _paths.find(GameSession.selected_park))
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_preview.position = Vector2(54, 168)
	_preview.size = Vector2(714, 402)
	_preview.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_preview)
	_label(Label.new(), Vector2(58, 45), 48, "CHOOSE A PARK", Color.WHITE)
	_label(_title, Vector2(808, 176), 45, "", UiChrome.highlight)
	_label(_features, Vector2(810, 248), 21)
	_label(_record, Vector2(810, 314), 23)
	_label(_status, Vector2(810, 404), 23, "", UiChrome.accent)
	_button(Button.new(), "Back", Rect2(1034, 36, 190, 94), closed.emit)
	_button(Button.new(), "‹", Rect2(54, 592, 120, 96), _turn.bind(-1), 48)
	_button(Button.new(), "›", Rect2(648, 592, 120, 96), _turn.bind(1), 48)
	_button(_skate, "", Rect2(808, 474, 416, 96), _launch)
	_refresh()


func _draw() -> void:
	draw_rect((get_global_transform().affine_inverse() * get_viewport_rect()).grow(2), UiChrome.ink)
	draw_rect(Rect2(54, 136, 110, 6), UiChrome.accent)
	draw_rect(Rect2(54, 168, 714, 402), UiChrome.panel)
	draw_rect(Rect2(54, 570, 714, 5), UiChrome.highlight)
	if _index < PARKS.size():
		for i in PARKS.size():
			draw_circle(Vector2(411 + 38 * (i - (PARKS.size() - 1) * 0.5), 640), 10 if i == _index else 7,
					UiChrome.highlight if i == _index else Color("#657592"), true, -1, true)
	else:
		draw_string(UiChrome.BOLD, Vector2(235, 650), "DEBUG   /   %d" % (_index - PARKS.size() + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 24)


func _button(button: Button, caption: String, rect: Rect2, action: Callable, font_size := 28) -> void:
	UiChrome.apply_menu_button(button, font_size, rect.size)
	button.text = caption
	button.position = rect.position
	button.size = rect.size
	button.pressed.connect(action)
	add_child(button)
	_input_buttons.append(button)


func _label(label: Label, at: Vector2, font_size: int, text: String = "", color := Color.WHITE) -> void:
	label.position = at
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_font_override("font", UiChrome.BOLD)
	label.modulate = color
	label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(label)


func _turn(step: int) -> void:
	_index = posmod(_index + step, _paths.size())
	_refresh()


func _refresh() -> void:
	var path: String = _paths[_index]
	GameSession.selected_park = path
	var park: Array = PARKS.get(path, [path.get_file().get_basename(), "Debug park"])
	_title.text = park[0]
	_features.text = park[1]
	_preview.texture = park[2] if path in PARKS else null
	var progress := GameSession.progress
	var stats := progress.record(park[0])
	var basics := SchoolMissions.count(progress.completed & SchoolMissions.BASICS)
	_record.text = "BEST  %d     COMBO  %d" % [stats.score, stats.combo]
	if path == GameSession.RAIL_LEVEL:
		_record.text += "\n%d / %d missions" % [SchoolMissions.count(progress.completed), SchoolMissions.NAMES.size()]
		_status.text = "All parks open" if progress.parks_open() else "%d / 4 basics to open all parks" % basics
		if progress.rails_open():
			_status.text = "Lesson 3   /   Endless rails"
		elif progress.spines_open():
			_status.text = "Lesson 2   /   Endless spines"
	elif path in PARKS:
		var medals := PackedStringArray()
		for i in 3:
			medals.append(("● " if stats.medals & (1 << i) else "○ ") + ParkGoals.MEDALS[i])
		_record.text += "\n" + "   ".join(medals)
		_status.text = "Open" if progress.parks_open() else "Locked   ·   %d / 4 basics" % basics
	else:
		_status.text = ""
	_skate.text = "Skate" if GameSession.can_play(path) else "Go to Rail School"
	_skate.grab_focus()
	queue_redraw()


func _launch() -> void:
	var path: String = _paths[_index]
	if path == GameSession.RAIL_LEVEL and GameSession.progress.spines_open():
		path = GameSession.RAILS_LEVEL if GameSession.progress.rails_open() else GameSession.SPINE_LEVEL
	GameSession.play_level(path if GameSession.can_play(path) else GameSession.RAIL_LEVEL)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_back"):
		closed.emit()
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("move_left"):
		_turn(-1)
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("move_right"):
		_turn(1)
	elif event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		var id: int = event.index if event is InputEventScreenTouch else -2
		if event.pressed:
			if _finger != -1:
				return
			for button in _input_buttons:
				if button.get_global_rect().has_point(event.position):
					return
			_finger = id
			_start = event.position
		elif _finger == id:
			_finger = -1
			var distance: Vector2 = event.position - _start
			if not event.canceled and absf(distance.x) > maxf(65, absf(distance.y)):
				_turn(-signi(int(distance.x)))
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_finger = -1
