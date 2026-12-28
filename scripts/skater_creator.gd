class_name SkaterCreator
extends Control
## One temporary look. Save commits it to the session and device together.

signal closed

var _look := SkaterLook.new()
var _rider: TitleRider
var _tabs: Array[Button] = []
var _style: Array[Control] = []
var _cuts: Button
var _hats: Button
var _stances: Array[Button] = []
var _shades: Button
var _boards := BoardRack.new()
var _save_button: Button
var _swatches := {}
var _error: Label
var _labels := {}


func open(rider: TitleRider) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_rider = rider
	_rider.edit_look(true)
	_look = SkaterLook.new(GameSession.skater_look.reward_days, GameSession.progress)
	_look.choices = GameSession.skater_look.choices.duplicate()
	_button("Reset", Rect2(452, 14, 142, 92), _reset, 24)
	for i in 4:
		_tabs.append(_button(["Style", "Face", "Outfit", "Boards"][i], Rect2(38 + i * 141, 118, 133, 92), _tab.bind(i), 23))
	_cuts = _picker("Cut", 244)
	_hats = _picker("Hat", 354)
	for i in SkaterLook.STANCES.size():
		_stances.append(_button(SkaterLook.STANCES[i], Rect2(38 + i * 188, 464, 180, 92),
				_select.bind("Stance", i), 24))
		_style.append(_stances.back())
	_shades = _button("Shades", Rect2(414, 464, 180, 92), _toggle_shades, 24)
	_style.append(_shades)
	add_child(_boards)
	_boards.setup(_look)
	_boards.picked.connect(_choose_board)
	var index := 0
	for part in SkaterLook.PALETTES:
		_add_palette(part, 239 + (index % 3) * 118)
		index += 1
	_button("Cancel", Rect2(38, 603, 155, 96), closed.emit, 24)
	_button("Shuffle", Rect2(201, 603, 159, 96), _shuffle, 24)
	_save_button = _button("Save look", Rect2(368, 603, 226, 96), _save, 24)
	_highlight(_save_button, true)
	_save_button.add_theme_stylebox_override("disabled", UiChrome.button_style(UiChrome.panel, Color("#645598")))
	_save_button.add_theme_color_override("font_disabled_color", Color("#bcb5da"))
	_button("↶", Rect2(700, 624, 94, 94), _rider.turn.bind(-30.0), 35)
	_button("Zoom", Rect2(800, 624, 128, 94), _toggle_zoom, 23)
	_button("Reset view", Rect2(934, 624, 182, 94), _rider.reset_view, 22)
	_button("↷", Rect2(1122, 624, 94, 94), _rider.turn.bind(30.0), 35)
	_error = Label.new()
	_error.position = Vector2(42, 562)
	_error.add_theme_color_override("font_color", UiChrome.highlight)
	add_child(_error)
	_refresh()
	_tab(0)
	_cuts.grab_focus()


func _tab(page: int) -> void:
	_boards.visible = page == 3
	_rider.inspect_board(_boards.visible)
	_choose_board(_look.choices.Deck)
	if page == 2:
		_rider.show_outfit()
	for i in _tabs.size():
		_highlight(_tabs[i], i == page)
	for item in _style:
		item.visible = page == 0
	var idx := 0
	for part in _swatches:
		var show_row := page == (1 if idx < 3 else 2)
		_labels[part].visible = show_row
		for swatch in _swatches[part]:
			swatch.visible = show_row
		idx += 1


func _draw() -> void:
	draw_set_transform_matrix(Transform2D(Vector2.RIGHT, Vector2(-0.22, 1), Vector2(42, 81)))
	draw_string(UiChrome.BOLD, Vector2(0, 5), "MY SKATER", HORIZONTAL_ALIGNMENT_LEFT, -1, 54, Color("#ff685a"))
	draw_string(UiChrome.BOLD, Vector2.ZERO, "MY SKATER", HORIZONTAL_ALIGNMENT_LEFT, -1, 54, Color("#fffaec"))


func _picker(part: String, y: int) -> Button:
	_style.append(_button("‹", Rect2(38, y, 96, 92), _cycle.bind(part, -1), 42))
	var choice := _button("", Rect2(142, y, 348, 92), _cycle.bind(part, 1), 25)
	_style.append(choice)
	_style.append(_button("›", Rect2(498, y, 96, 92), _cycle.bind(part, 1), 42))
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
	var bg := UiChrome.accent if selected else UiChrome.panel
	button.add_theme_stylebox_override("normal", UiChrome.button_style(bg, bg))
	var focus := UiChrome.button_style(Color.TRANSPARENT, UiChrome.highlight)
	focus.set_border_width_all(3)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_stylebox_override("hover", UiChrome.button_style(bg, UiChrome.highlight))
	for state in ["font_color", "font_focus_color", "font_hover_color"]:
		button.add_theme_color_override(state, UiChrome.ink if selected else Color.WHITE)


func _add_palette(part: String, y: int) -> void:
	var label := Label.new()
	_labels[part] = label
	label.text = {"Cargo": "Pants", "Hoodie": "T-shirt"}.get(part, part)
	label.position = Vector2(38, y - 26)
	label.size = Vector2(300, 26)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", UiChrome.BOLD)
	label.add_theme_font_size_override("font_size", 20)
	add_child(label)
	var row: Array[Button] = []
	var step := 558.0 / _look.option_count(part)
	for i in _look.option_count(part):
		var swatch := Button.new()
		swatch.name = part + str(i)
		swatch.flat = true
		swatch.size = Vector2(step - 1, 88)
		swatch.position = Vector2(38 + i * step, y)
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
		outline = UiChrome.accent
	if button.has_focus() or button.is_hovered():
		outline = UiChrome.highlight
	button.draw_circle(center, 34, outline, false, 3, true)
	button.draw_circle(center, 28, color, true, -1, true)
	if selected:
		var ink := UiChrome.ink if color.get_luminance() > 0.48 else Color.WHITE
		button.draw_polyline(PackedVector2Array([center + Vector2(-10, 0),
				center + Vector2(-3, 7), center + Vector2(10, -7)]), ink, 4, true)


func _select(part: String, index: int) -> void:
	if part in ["Hoodie", "Cargo", "Shoes", "Stance"]:
		_rider.show_outfit()
	_look.choices[part] = index
	_refresh()


func _choose_board(design: int) -> void:
	var available := _boards.inspect(design)
	if available:
		_look.choices.Deck = design
	_rider.show_design(design)
	_save_button.disabled = not available
	_save_button.text = "Save look" if available else "Locked"


func _toggle_shades() -> void:
	_select("Shades", 1 - _look.choices.Shades)


func _toggle_zoom() -> void:
	_rider.set_zoom(1.0 if _rider.zoom > 1.1 else 2.2)


func _refresh() -> void:
	_rider.preview(_look)
	_cuts.text = "Hair   /   " + SkaterLook.CUTS[_look.choices.Cut]
	_hats.text = "Hat   /   " + SkaterLook.HATS[_look.choices.Hat]
	for i in _stances.size():
		_highlight(_stances[i], i == _look.choices.Stance)
	_highlight(_shades, _look.choices.Shades == 1)
	_choose_board(_look.choices.Deck)
	for part in _swatches:
		var disabled: bool = (_hats.text.ends_with("None") and part == "Headwear") or (_cuts.text.ends_with("Bald") and part == "Hair")
		_labels[part].modulate.a = 0.35 if disabled else 1.0
		for swatch: Button in _swatches[part]:
			swatch.disabled = disabled
			swatch.focus_mode = FOCUS_NONE if swatch.disabled else FOCUS_ALL
			swatch.modulate.a = 0.35 if swatch.disabled else 1.0
			swatch.queue_redraw()


func _shuffle() -> void:
	_rider.show_outfit()
	for part in _look.choices:
		if part == "Deck":
			_look.choices.Deck = _look.available_decks().pick_random()
		else:
			_look.choices[part] = randi_range(0, _look.option_count(part) - 1)
	_refresh()


func _reset() -> void:
	_rider.show_outfit()
	_look = SkaterLook.new(_look.reward_days, GameSession.progress)
	_refresh()


func _save() -> void:
	if _save_button.disabled:
		return
	if _look.save(GameSession.skater_path) != OK:
		_error.text = "Couldn’t save on this device. Try again."
		return
	GameSession.stats.play.board(GameSession.skater_look.choices.Deck, _look.choices.Deck)
	GameSession.skater_look = _look
	closed.emit()


func _input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_back")):
		get_viewport().set_input_as_handled()
		closed.emit()
