class_name SkaterCreator
extends Control
## One temporary look. Save commits it to the session and device together.

signal closed

var _look := SkaterLook.new()
var _rider: TitleRider
var _zoomed := false
var _zoom: Button
var _cuts: Button
var _hats: Button
var _stances: Array[Button] = []
var _shades: Button
var _swatches := {}
var _error: Label
var _labels := {}


func open(rider: TitleRider) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_rider = rider
	_rider.edit_look(true)
	_look.choices = GameSession.skater_look.choices.duplicate()
	_button("Reset", Rect2(454, 42, 122, 50), _reset)
	_cuts = _picker("Cut", 56)
	_hats = _picker("Hat", 320)
	for i in SkaterLook.STANCES.size():
		_stances.append(_button(SkaterLook.STANCES[i], Rect2(56 + i * 174, 193, 164, 52),
				_select.bind("Stance", i)))
	_shades = _button("Shades", Rect2(404, 193, 172, 52), _toggle_shades)
	var y := 256
	for part in SkaterLook.PALETTES:
		_add_palette(part, y)
		y += 56
	_button("Cancel", Rect2(56, 623, 135, 60), closed.emit)
	_button("Shuffle", Rect2(202, 623, 146, 60), _shuffle)
	var save := _button("Save look", Rect2(359, 623, 217, 60), _save)
	_highlight(save, true)
	_button("↶", Rect2(783, 648, 78, 60), _rider.turn.bind(-30.0), 30)
	_zoom = _button("Close-up", Rect2(871, 648, 162, 60), _toggle_zoom)
	_button("↷", Rect2(1043, 648, 78, 60), _rider.turn.bind(30.0), 30)
	_error = Label.new()
	_error.position = Vector2(56, 593)
	_error.add_theme_color_override("font_color", UiChrome.GOLD)
	add_child(_error)
	_refresh()
	_cuts.grab_focus()


func _draw() -> void:
	draw_set_transform_matrix(Transform2D(Vector2.RIGHT, Vector2(-0.22, 1), Vector2(55, 87)))
	draw_string(UiChrome.BOLD, Vector2(0, 5), "MY SKATER", HORIZONTAL_ALIGNMENT_LEFT, -1, 57, Color("#ff685a"))
	draw_string(UiChrome.BOLD, Vector2.ZERO, "MY SKATER", HORIZONTAL_ALIGNMENT_LEFT, -1, 57, Color("#fffaec"))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_line(Vector2(56, 107), Vector2(162, 107), UiChrome.MINT, 5)
	for x in [56, 320]:
		draw_string(UiChrome.BOLD, Vector2(x, 129), "HAIRSTYLE" if x == 56 else "HAT",
				HORIZONTAL_ALIGNMENT_CENTER, 256, 16, UiChrome.MINT)


func _picker(part: String, x: int) -> Button:
	_button("‹", Rect2(x, 135, 52, 52), _cycle.bind(part, -1), 24)
	var choice := _button("", Rect2(x + 56, 135, 144, 52), _cycle.bind(part, 1), 17)
	_button("›", Rect2(x + 204, 135, 52, 52), _cycle.bind(part, 1), 24)
	return choice


func _cycle(part: String, step: int) -> void:
	_select(part, posmod(_look.choices[part] + step, _look.option_count(part)))


func _button(caption: String, rect: Rect2, action: Callable, font_size := 19) -> Button:
	var button := Button.new()
	button.text = caption
	UiChrome.apply_menu_button(button, font_size, rect.size)
	button.position = rect.position
	button.size = rect.size
	button.pressed.connect(action)
	add_child(button)
	return button


func _highlight(button: Button, selected: bool) -> void:
	var bg := UiChrome.MINT if selected else Color("#242f4e")
	button.add_theme_stylebox_override("normal", UiChrome.button_style(bg, bg))
	var focus := UiChrome.button_style(Color.TRANSPARENT, UiChrome.GOLD)
	focus.set_border_width_all(3)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_stylebox_override("hover", UiChrome.button_style(bg, UiChrome.GOLD))
	for state in ["font_color", "font_focus_color", "font_hover_color"]:
		button.add_theme_color_override(state, UiChrome.INK if selected else Color.WHITE)


func _add_palette(part: String, y: int) -> void:
	var label := Label.new()
	_labels[part] = label
	label.text = "Pants" if part == "Cargo" else part
	label.position = Vector2(56, y)
	label.size = Vector2(128, 54)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", UiChrome.BOLD)
	label.add_theme_font_size_override("font_size", 20)
	add_child(label)
	var row: Array[Button] = []
	for i in _look.option_count(part):
		var swatch := Button.new()
		swatch.name = part + str(i)
		swatch.flat = true
		swatch.size = Vector2(61, 54)
		swatch.position = Vector2(190 + i * 65, y)
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			swatch.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		swatch.draw.connect(_draw_swatch.bind(swatch, part, i))
		swatch.pressed.connect(_select.bind(part, i))
		add_child(swatch)
		row.append(swatch)
	_swatches[part] = row


func _draw_swatch(button: Button, part: String, index: int) -> void:
	var center := button.size * 0.5
	var color := Color(SkaterLook.PALETTES[part][index])
	var selected: bool = index == _look.choices[part]
	var outline := Color("#4a5774")
	if selected:
		outline = UiChrome.MINT
	if button.has_focus() or button.is_hovered():
		outline = UiChrome.GOLD
	button.draw_circle(center, 23, outline, false, 3, true)
	button.draw_circle(center, 18, color, true, -1, true)
	if selected:
		var ink := UiChrome.INK if color.get_luminance() > 0.48 else Color.WHITE
		button.draw_polyline(PackedVector2Array([center + Vector2(-10, 0),
				center + Vector2(-3, 7), center + Vector2(10, -7)]), ink, 4, true)


func _select(part: String, index: int) -> void:
	_look.choices[part] = index
	_refresh()


func _toggle_shades() -> void:
	_select("Shades", 1 - _look.choices.Shades)


func _toggle_zoom() -> void:
	_zoomed = not _zoomed
	_zoom.text = "Full view" if _zoomed else "Close-up"
	_rider.close_up(_zoomed)


func _refresh() -> void:
	_rider.preview(_look)
	_cuts.text = SkaterLook.CUTS[_look.choices.Cut]
	_hats.text = SkaterLook.HATS[_look.choices.Hat]
	for i in _stances.size():
		_highlight(_stances[i], i == _look.choices.Stance)
	_highlight(_shades, _look.choices.Shades == 1)
	for part in _swatches:
		var disabled: bool = (_hats.text == "None" and part == "Headwear") or (_cuts.text == "Bald" and part == "Hair")
		_labels[part].modulate.a = 0.35 if disabled else 1.0
		for swatch: Button in _swatches[part]:
			swatch.disabled = disabled
			swatch.focus_mode = FOCUS_NONE if swatch.disabled else FOCUS_ALL
			swatch.modulate.a = 0.35 if swatch.disabled else 1.0
			swatch.queue_redraw()


func _shuffle() -> void:
	for part in _look.choices:
		_look.choices[part] = randi_range(0, _look.option_count(part) - 1)
	_refresh()


func _reset() -> void:
	_look = SkaterLook.new()
	_refresh()


func _save() -> void:
	if _look.save(GameSession.skater_path) != OK:
		_error.text = "Couldn’t save on this device. Try again."
		return
	GameSession.skater_look = _look
	closed.emit()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_back"):
		get_viewport().set_input_as_handled()
		closed.emit()
