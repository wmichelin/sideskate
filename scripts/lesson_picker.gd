class_name LessonPicker
extends Control
## Every practice spot is available from the start, including unfinished groups.

signal closed
signal guide_requested

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const L = preload("res://scripts/sim/skate_lesson.gd")
const GROUPS := ["Basics", "Air", "Balance", "Grinds", "Lines", "Transfers"]
const PAPER := Color("#fff9e8")
const MUTED := Color("#b6b1da")
const PINK := Color("#ff788f")
const ROW := 96.0

var choices: Array[Button] = []
var back := Button.new()
var guide := Button.new()
var school := Button.new()
var skate := Button.new()


func _ready() -> void:
	_action(back, "‹  BACK", closed.emit)
	_action(guide, "THUMB GUIDE", guide_requested.emit)
	guide.visible = ThumbGuide.for_touch() and GameSession.progress.thumbs_seen
	_action(school, "RAIL SCHOOL", GameSession.start_school)
	_action(skate, "FREE SKATE", _skate)
	for id in L.NAMES.size():
		var button := Button.new()
		button.name = "Spot%d" % (id + 1)
		button.accessibility_name = L.NAMES[id]
		button.flat = true
		for state in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		button.draw.connect(_card.bind(button, id))
		button.focus_entered.connect(button.queue_redraw)
		button.focus_exited.connect(button.queue_redraw)
		button.pressed.connect(GameSession.play_lesson.bind(id))
		add_child(button)
		choices.append(button)
	arrange(UiChrome.safe_area(get_viewport()))
	choices[GameSession.lesson_id].grab_focus()


func _skate() -> void:
	GameSession.play_level(GameSession.selected_park, false)


func _action(button: Button, caption: String, action: Callable) -> void:
	UiChrome.apply_menu_button(button, 23, Vector2(0, 80))
	button.add_theme_font_override("font", DISPLAY)
	button.text = caption
	button.pressed.connect(action)
	add_child(button)


func arrange(safe: Rect2) -> void:
	var factor := minf(safe.size.y / 686.0, safe.size.x / 1010.0)
	scale = Vector2.ONE * factor
	size = Vector2(minf(1320, safe.size.x / factor - 24.0), 672)
	position = safe.get_center() - scale * size * 0.5
	back.position = Vector2(0, 0)
	back.size = Vector2(120, 84)
	guide.position = Vector2(size.x - 534, 0)
	guide.size = Vector2(170, 84)
	school.position = Vector2(size.x - 352, 0)
	school.size = Vector2(170, 84)
	skate.position = Vector2(size.x - 170, 0)
	skate.size = Vector2(170, 84)
	var width := (size.x - 146) / 4
	for i in choices.size():
		choices[i].position = Vector2(146 + (i % 4) * width, 99 + floorf(i / 4.0) * ROW)
		choices[i].size = Vector2(width - 6.0, ROW - 6.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-size, size * 3), Color("#11102bf9"))
	var compact := guide.visible and size.x < 1110
	draw_string(DISPLAY, Vector2(146, 58), "PICK A SPOT", HORIZONTAL_ALIGNMENT_LEFT, -1, 37 if compact else 45, PAPER)
	var count := 0
	for i in choices.size():
		if GameSession.progress.spots & (1 << i):
			count += 1
	draw_string(UiChrome.BOLD, Vector2(340 if compact else 390, 53), "%02d / %d" % [count, choices.size()],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24, UiChrome.accent)
	for g in GROUPS.size():
		var y := 99 + ROW * g
		draw_string(DISPLAY, Vector2(4, y + 47), GROUPS[g].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, PAPER)
		for i in 4:
			var done := GameSession.progress.spots & (1 << (g * 4 + i))
			var p := Vector2(5 + i * 29, y + 62)
			draw_line(p, p + Vector2(22, 0), UiChrome.accent if done else Color("#504872"), 5)


func _card(button: Button, id: int) -> void:
	var done := GameSession.progress.spots & (1 << id)
	var current := id == GameSession.lesson_id
	var focus := button.has_focus() or button.is_hovered()
	var tint := UiChrome.highlight if current else (UiChrome.accent if done else MUTED)
	var text := UiChrome.ink if focus else PAPER
	var bg := UiChrome.highlight if focus else (Color("#203c4f") if done else UiChrome.panel)
	if button.button_pressed:
		bg = PINK
	var w := button.size.x
	var h := button.size.y
	button.draw_colored_polygon(PackedVector2Array([Vector2(8, 0), Vector2(w, 0),
			Vector2(w-8, h), Vector2(0, h)]), bg)
	if current:
		button.draw_line(Vector2(10, 0), Vector2(2, h), PINK, 5, true)
	var label := "%02d" % (id + 1)
	if done:
		label += "  ✓"
	if current:
		label += "   HERE"
	button.draw_string(UiChrome.BOLD, Vector2(21, 29), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18,
			UiChrome.ink if focus else tint)
	var title: String = L.NAMES[id].to_upper()
	var px := 32
	while px > 18 and DISPLAY.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w - 38:
		px -= 1
	button.draw_string(DISPLAY, Vector2(19, 70), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, text)
