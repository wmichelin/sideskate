class_name ParkPicker
extends Control

signal closed

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const PINK := Color("#ff388a")
const WIDTH := 714
const PARKS := {
	GameSession.TURNTABLE_LEVEL: [ParkGoals.TURNTABLE, "Circular banks   /   Angled rails", preload("res://assets/street/turntable.jpg")],
	GameSession.ALLEY_LEVEL: [ParkGoals.ALLEY, "Endless curb   /   Wallrides", preload("res://assets/street/endless_alley.jpg")],
	GameSession.YARD_LEVEL: [ParkGoals.YARD, "Court rails   /   Split banks", preload("res://assets/street/school_yard.jpg")],
	GameSession.MALL_LEVEL: [ParkGoals.MALL, "Curb to rail   /   Twin banks", preload("res://assets/street/shopping_mall.jpg")],
	GameSession.PARK_LEVEL: [ParkGoals.PARK, "Three bowls   /   Transfers", preload("res://assets/street/skate_park.jpg")],
	GameSession.MEXICO_LEVEL: [ParkGoals.MEXICO, "Triple jump   /   Side spines", preload("res://assets/street/mexico.jpg")],
	GameSession.NYC_LEVEL: [ParkGoals.NYC, "Triple rail   /   Wallrides", preload("res://assets/street/new_york.jpg")],
}

var _paths := GameSession.PARKS.duplicate()
var _park_count := 0
var _page := Control.new()
var _grid := Control.new()
var _preview := TextureRect.new()
var _slides := [TextureRect.new(), _preview, TextureRect.new()]
var _strip := Control.new()
var _title := Label.new()
var _features := Label.new()
var _record := Label.new()
var _status := Label.new()
var _skate := Button.new()
var _free := Button.new()
var _back := Button.new()
var _index := 0
var _finger := -1
var _start := Vector2.ZERO
var _input_buttons: Array[Button] = []
var _slide: Tween


func _ready() -> void:
	size = Vector2(1280, 720)
	if GameSession.rear_preview:
		_paths.push_front(GameSession.TURNTABLE_LEVEL)
	_park_count = _paths.size()
	if DebugTools.available:
		for file in DirAccess.get_files_at("res://debug_levels"):
			if file.ends_with(".ssk") and not file.begins_with("_"):
				_paths.append("res://debug_levels/" + file)
	_index = maxi(0, _paths.find(GameSession.selected_park))
	for panel in [_page, _grid]:
		panel.size = size
		panel.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(panel)
	_grid.hide()
	var window := Control.new()
	window.position = Vector2(54, 168)
	window.size = Vector2(WIDTH, 402)
	window.clip_contents = true
	window.mouse_filter = MOUSE_FILTER_IGNORE
	_page.add_child(window)
	window.add_child(_strip)
	for i in _slides.size():
		_image(_strip, _slides[i], Rect2(Vector2((i-1)*WIDTH, 0), window.size))
	_label(_title, Vector2(808, 162), 55, Color.WHITE, DISPLAY)
	_label(_features, Vector2(810, 250), 22, UiChrome.accent)
	_label(_record, Vector2(810, 320), 20)
	_label(_status, Vector2(810, 395), 23, UiChrome.highlight)
	_button(self, _back, "Back", Rect2(1034, 36, 190, 94), _return)
	_button(_page, Button.new(), "All parks", Rect2(808, 36, 206, 94), _show_grid)
	_button(_page, Button.new(), "‹", Rect2(54, 592, 120, 96), _turn.bind(-1), 48)
	_button(_page, Button.new(), "›", Rect2(648, 592, 120, 96), _turn.bind(1), 48)
	_button(_page, _skate, "SKATE", Rect2(808, 474, 416, 96), _launch, 40)
	_button(_page, _free, "Free Skate", Rect2(808, 592, 416, 96), _launch.bind(false))
	_skate.add_theme_font_override("font", DISPLAY)
	_refresh()


func _image(parent: Control, image: TextureRect, rect: Rect2) -> void:
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.position = rect.position
	image.size = rect.size
	image.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(image)


func _draw() -> void:
	var view := (get_global_transform().affine_inverse() * get_viewport_rect()).grow(2)
	draw_rect(view, UiChrome.ink)
	for x in range(int(view.position.x), int(view.end.x + view.size.y), 44):
		draw_line(Vector2(x, view.position.y), Vector2(x - view.size.y * 0.48, view.end.y), Color("#1a163b"), 2)
	for i in 3:
		var at := Vector2(68 + 22*i, 55)
		draw_line(at, at + Vector2(-21, 61), [PINK, UiChrome.highlight, UiChrome.accent][i], 14, true)
	draw_string(DISPLAY, Vector2(138, 114), "SELECT PARK", HORIZONTAL_ALIGNMENT_LEFT, -1, 65)
	if _grid.visible:
		return
	draw_rect(Rect2(54, 168, WIDTH, 402), UiChrome.panel)
	draw_rect(Rect2(54, 163, WIDTH, 5), PINK)
	draw_rect(Rect2(54, 570, WIDTH, 5), UiChrome.accent)
	draw_line(Vector2(810, 297), Vector2(1224, 297), Color("#474275"), 2)
	if _index < _park_count:
		draw_string(UiChrome.BOLD, Vector2(539, 100), "%02d  /  %02d" % [_index + 1, _park_count], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, UiChrome.accent)
		for i in _park_count:
			draw_circle(Vector2(411 + 38 * (i - (_park_count - 1) * 0.5), 640), 10 if i == _index else 7,
					UiChrome.highlight if i == _index else Color("#7364a4"), true, -1, true)
	else:
		draw_string(UiChrome.BOLD, Vector2(235, 650), "DEBUG   /   %d" % (_index - _park_count + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 24)


func _button(parent: Control, button: Button, caption: String, rect: Rect2, action: Callable, font_size := 28) -> void:
	UiChrome.apply_menu_button(button, font_size, rect.size)
	button.text = caption
	button.position = rect.position
	button.size = rect.size
	button.pressed.connect(action)
	parent.add_child(button)
	_input_buttons.append(button)


func _label(label: Label, at: Vector2, font_size: int, color := Color.WHITE, font := UiChrome.BOLD) -> void:
	label.position = at
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_font_override("font", font)
	label.modulate = color
	label.mouse_filter = MOUSE_FILTER_IGNORE
	_page.add_child(label)


func _photo(path: String) -> Texture2D:
	if path not in PARKS:
		return null
	return PARKS[path][2]


func _show_grid() -> void:
	_finger = -1
	_page.hide()
	if not _grid.get_child_count():
		# Keep the original six tiles in regular builds. In the rear preview
		# the new park gets a wide photo across the first two columns.
		var featured: bool = _paths[0] == GameSession.TURNTABLE_LEVEL
		var columns := 4 if featured else 3
		var pitch := 1188.0 / columns
		for i in _park_count:
			var tile := Button.new()
			var path: String = _paths[i]
			var slot := i + 1 if featured and i > 0 else i
			var width := pitch * (2 if featured and i == 0 else 1) - 18
			var point := Vector2(54 + (slot % columns) * pitch, 148 + floori(float(slot) / columns) * 275)
			_button(_grid, tile, PARKS[path][0], Rect2(point, Vector2(width, 257)), _pick.bind(i), 26)
			for state in ["normal", "focus", "hover", "pressed", "hover_pressed"]:
				tile.get_theme_stylebox(state).content_margin_top = 205
			var photo := TextureRect.new()
			photo.texture = _photo(path)
			_image(tile, photo, Rect2(5, 5, width - 10, 200))
	_grid.show()
	(_grid.get_child(_index if _index < _park_count else 0) as Button).grab_focus()
	queue_redraw()


func _pick(index: int) -> void:
	_grid.hide()
	_page.show()
	# A grid jump can skip several parks. Reveal only the selected thumbnail.
	_index = index
	_strip.position.x = 0
	_turn(0)
	_page.modulate.a = 0.4
	_slide.parallel().tween_property(_page, "modulate:a", 1.0, 0.18)


func _return() -> void:
	if _grid.visible:
		_pick(_index)
	else:
		closed.emit()


func _turn(step: int) -> void:
	if _slide:
		_slide.kill()
	_page.modulate.a = 1.0
	_index = posmod(_index + step, _paths.size())
	_refresh()
	if step:
		_strip.position.x = signi(step) * WIDTH + clampf(_strip.position.x, -WIDTH, WIDTH)
		if absf(_strip.position.x) > WIDTH:
			_strip.position.x = signi(step) * WIDTH
	_slide = create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_slide.tween_property(_strip, "position:x", 0.0, 0.29)


func _refresh() -> void:
	var path: String = _paths[_index]
	GameSession.selected_park = path
	var park: Array = PARKS.get(path, [path.get_file().get_basename(), "Debug park"])
	_title.text = park[0].to_upper()
	_features.text = park[1]
	for i in _slides.size():
		_slides[i].texture = _photo(_paths[posmod(_index + i - 1, _paths.size())])
	var stats := GameSession.progress.record(park[0])
	_free.visible = path in PARKS
	_skate.text = "TRICK MATCH   /   60s" if path in PARKS else "SKATE"
	_record.text = ""
	if path in PARKS:
		var best := GameSession.progress.match_best(park[0])
		_record.text = "BEST   1 MATCH" if best == 1 else "BEST   %d MATCHES" % best
		_record.text += "\nScore  %d     Combo  %d" % [stats.score, stats.combo]
	var medals := PackedStringArray()
	for i in 3:
		medals.append(("● " if stats.medals & (1 << i) else "○ ") + ParkGoals.MEDALS[i])
	_status.text = "   ".join(medals) if path in PARKS else ""
	if path in PARKS and GameSession.progress.save_failed:
		_status.text += "\n" + UiChrome.save_warning(true, false)
	_skate.grab_focus()
	queue_redraw()


func _launch(timed := true) -> void:
	GameSession.play_level(_paths[_index], timed)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_back"):
		_return()
	elif _grid.visible:
		return
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("move_left"):
		_turn(-1)
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("move_right"):
		_turn(1)
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		if _finger != (event.index if event is InputEventScreenDrag else -2):
			return
		_strip.position.x = clampf((make_canvas_position_local(event.position) - _start).x, -WIDTH, WIDTH)
	elif event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		var id: int = event.index if event is InputEventScreenTouch else -2
		var point := make_canvas_position_local(event.position)
		if event.pressed:
			if _finger != -1:
				return
			for button in _input_buttons:
				if button.is_visible_in_tree() and button.get_global_rect().has_point(event.position):
					return
			if _slide:
				_slide.kill()
			_page.modulate.a = 1.0
			_finger = id
			_start = point
		elif _finger == id:
			_finger = -1
			var distance := point - _start
			var swipe: bool = not event.canceled and absf(distance.x) > maxf(65, absf(distance.y))
			_turn(-signi(int(distance.x)) if swipe else 0)
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _finger != -1:
		_finger = -1
		_turn(0)
