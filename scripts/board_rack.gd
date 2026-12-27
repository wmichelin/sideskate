class_name BoardRack
extends Control
## Each button is a detail of the print used on the 3D deck. A locked print
## can be inspected before earning it, but never replaces the current look.

signal picked(design: int)

const BOARD_ORDER := [BoardGraphics.CLASSIC, BoardGraphics.PANTHER, BoardGraphics.KOI,
	BoardGraphics.GHOST, BoardGraphics.SUNSET, BoardGraphics.VIPER, BoardGraphics.MINT,
	BoardGraphics.PANDA, BoardGraphics.ORBIT, BoardGraphics.KRAKEN]
const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
var _available: Array
var _buttons: Array[Button] = []
var _shown := 0


func setup(look: SkaterLook) -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_available = look.available_decks()
	for i in BOARD_ORDER.size():
		var id: int = BOARD_ORDER[i]
		var tile := Button.new()
		tile.name = "Board%d" % id
		tile.accessibility_name = BoardGraphics.NAMES[id]
		if id not in _available:
			tile.accessibility_description = requirement(id)
		tile.position = Vector2(38 + (i % 5) * 113, 226 + floorf(i / 5.0) * 174)
		tile.size = Vector2(104, 162)
		tile.flat = true
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			tile.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		tile.draw.connect(_draw_tile.bind(tile, id))
		tile.pressed.connect(picked.emit.bind(id))
		add_child(tile)
		_buttons.append(tile)


static func requirement(id: int) -> String:
	match id:
		BoardGraphics.MINT:
			return "Land a score in today’s Daily Spot"
		BoardGraphics.PANDA:
			return "Bridge Run   /   %d points or all 3 marks" % ParkProgress.BRIDGE_TARGET
		BoardGraphics.ORBIT:
			return "Neon Split   /   Score both exits or all 3 marks"
		BoardGraphics.KRAKEN:
			return "Pier Relay   /   %d points or all 3 marks" % ParkProgress.RELAY_TARGET
	return ""


func inspect(design: int) -> bool:
	_shown = design
	for tile in _buttons:
		tile.queue_redraw()
	queue_redraw()
	return design in _available


func _draw() -> void:
	var locked := _shown not in _available
	var title: String = BoardGraphics.NAMES[_shown].to_upper()
	var sub := requirement(_shown) if locked else "Selected    /    %d of %d boards collected" % [_available.size(), BOARD_ORDER.size()]
	var rect := Rect2(683, 514, 550, 100)
	var shade := UiChrome.highlight if locked else UiChrome.accent
	# Give detail zoom a clean lower edge behind the turn controls.
	draw_rect(Rect2(656, 514, 624, 206), UiChrome.ink)
	draw_style_box(UiChrome.button_style(Color("#1d173e"), UiChrome.ink), rect)
	draw_rect(Rect2(686, 519, 6, 90), shade)
	draw_string(DISPLAY, Vector2(698, 558), title, HORIZONTAL_ALIGNMENT_CENTER, 520, 36, shade)
	var font_size := 22
	while UiChrome.BOLD.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > 510:
		font_size -= 1
	draw_string(UiChrome.BOLD, Vector2(698, 595), sub, HORIZONTAL_ALIGNMENT_CENTER, 520, font_size, Color.WHITE)


func _draw_tile(tile: Button, design: int) -> void:
	var active := _shown == design
	var locked := design not in _available
	var border := UiChrome.accent if active else Color("#48416e")
	if tile.has_focus() or tile.is_hovered():
		border = UiChrome.highlight
	var box := UiChrome.button_style(UiChrome.panel, border)
	box.set_border_width_all(5 if active or tile.has_focus() else 2)
	tile.draw_style_box(box, Rect2(Vector2.ZERO, tile.size))
	var ink := Rect2(8, 8, 88, 146)
	var sheet := BoardGraphics.sheet(design)
	if sheet != null:
		var panel := BoardGraphics.region(design)
		var width := sheet.get_width() * panel.size.x
		var crop := Rect2(Vector2.ZERO, Vector2(width, width * ink.size.y / ink.size.x))
		crop.position = panel.get_center() * Vector2(sheet.get_size()) - crop.size / 2
		tile.draw_texture_rect_region(sheet, ink, crop)
	else:
		var classic := design == BoardGraphics.CLASSIC
		tile.draw_rect(ink, Color("#b53921") if classic else UiChrome.accent)
		var color := Color("#e9c296") if classic else Color("#ff2479")
		for side in [-1.0, 1.0]:
			tile.draw_colored_polygon(PackedVector2Array([Vector2(8, 81 + 18 * side), Vector2(96, 81 + 18 * side),
					Vector2(96, 81 + 37 * side), Vector2(8, 81 + 73 * side)]), color)
	if locked:
		var center := Vector2(75, 134)
		tile.draw_circle(center, 18, UiChrome.ink, true, -1, true)
		tile.draw_arc(center + Vector2(0, -3), 6, PI, TAU, 14, UiChrome.highlight, 3, true)
		tile.draw_rect(Rect2(center + Vector2(-9, -3), Vector2(18, 13)), UiChrome.highlight)
	elif active:
		tile.draw_circle(Vector2(75, 134), 18, UiChrome.accent, true, -1, true)
		tile.draw_polyline(PackedVector2Array([Vector2(65,134), Vector2(72,141), Vector2(85,127)]), UiChrome.ink, 4, true)
