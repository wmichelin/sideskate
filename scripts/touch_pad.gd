extends Control
## Draw only when the thumb position, available moves or charge change.

const PAPER := Color("#fffbed")
const DARK := Color(UiChrome.INK, 0.82)
const EDGE := Color(PAPER, 0.48)
const INK := UiChrome.INK
const GOLD := UiChrome.GOLD
const MINT := UiChrome.MINT

@onready var steering: Control = %Steering
@onready var trick: Control = %TrickButton
@onready var catch_button: Control = %CatchButton
@onready var pause: Button = %PauseButton

var direction := Vector2.ZERO
var primary := &"ollie"
var secondary := &"grind"
var charge := 0.0
var primary_down := false
var swipes_enabled := true
var sector := -1
var airborne := false
var secondary_down := false


func _ready() -> void:
	steering.draw.connect(_draw_steering)
	trick.draw.connect(_draw_trick)
	catch_button.draw.connect(_draw_catch)
	pause.draw.connect(_draw_pause)
	for state in ["normal", "pressed", "hover", "hover_pressed"]:
		pause.add_theme_stylebox_override(state, StyleBoxEmpty.new())


func steer(value: Vector2) -> void:
	if value != direction:
		direction = value
		steering.queue_redraw()


func set_airborne(value: bool) -> void:
	if airborne != value:
		airborne = value
		steering.queue_redraw()


func set_sector(value: int) -> void:
	if sector != value:
		sector = value
		trick.queue_redraw()


func set_primary(action: StringName, down: bool, amount: float) -> void:
	if primary == action and primary_down == down and charge == amount:
		return
	primary = action
	primary_down = down
	charge = amount
	trick.queue_redraw()


func set_secondary(action: StringName, down: bool) -> void:
	if secondary == action and secondary_down == down:
		return
	secondary = action
	secondary_down = down
	catch_button.queue_redraw()


func _pill(node: Control, rect: Rect2, fill: Color, edge: Color) -> void:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(int(rect.size.y / 2))
	style.bg_color = fill
	style.set_border_width_all(3)
	style.border_color = edge
	node.draw_style_box(style, rect)


func _text(node: Control, value: String, y: float, size_px: int, color: Color) -> void:
	node.draw_string(UiChrome.BOLD, Vector2(0, y), value, HORIZONTAL_ALIGNMENT_CENTER,
			node.size.x, size_px, color)


func _arrow(node: Control, point: Vector2, axis: Vector2, length: float, color: Color) -> void:
	var base := point - axis * length
	var side := axis.orthogonal() * length
	node.draw_polyline([base + side, point, base - side], color, length * 0.38, true)


func _draw_pause() -> void:
	var c := pause.size / 2
	var down := pause.button_pressed
	pause.draw_circle(c, c.x, MINT if down else DARK, true, -1, true)
	for x in [-14, 5]:
		pause.draw_rect(Rect2(c + Vector2(x, -16), Vector2(9, 32)), INK if down else PAPER)


func _draw_steering() -> void:
	var c := steering.size / 2
	_pill(steering, Rect2(Vector2.ZERO, steering.size), DARK, EDGE)
	for sign_x: int in [-1, 1]:
		var active := sign_x * direction.x > 0
		var center := c + Vector2(sign_x * 107, 0)
		if active:
			steering.draw_circle(center, 59, GOLD, true, -1, true)
		var axis := Vector2(sign_x, 0)
		var color := INK if active else PAPER
		steering.draw_line(center - axis * 24, center + axis * 24, color, 9, true)
		_arrow(steering, center + axis * 23, axis, 24, color)
	for sign_y: int in [-1, 1]:
		var axis := Vector2(0, sign_y)
		_arrow(steering, c + axis * 48, axis, 14, MINT if sign_y * direction.y > 0 else EDGE)
	if airborne:
		_text(steering, "SPIN", c.y + 7, 20, MINT)
	else:
		steering.draw_circle(c + Vector2(0, direction.y * 27), 10, MINT if direction.y else PAPER, true, -1, true)


func _draw_catch() -> void:
	_pill(catch_button, Rect2(Vector2.ZERO, catch_button.size), MINT if secondary_down else DARK, EDGE)
	var label := "Grind" if secondary == &"grind" else "Transfer"
	var color := INK if secondary_down else PAPER
	_text(catch_button, label, 52, 29, color)
	_text(catch_button, "HOLD", 80, 19, color if secondary_down else MINT)


func _draw_trick() -> void:
	var c := trick.size / 2
	var r := c.x
	var fill := GOLD if primary == &"ollie" else MINT
	var color := fill if primary_down else INK
	trick.draw_circle(c, r, DARK, true, -1, true)
	trick.draw_circle(c, r - 10, INK if primary_down else fill, true, -1, true)
	if charge > 0.0:
		trick.draw_arc(c, r - 5, -PI / 2, TAU * charge - PI / 2, 100, GOLD, 9, true)
	var title := "Ollie"
	var hint := "%d%%" % roundi(charge * 100) if charge > 0.0 else "HOLD"
	if primary == &"flip":
		title = "Flip"
		hint = "SWIPE"
	if swipes_enabled:
		for i in TrickRun.SWIPES.size():
			var axis := Vector2.UP.rotated(i * TAU / 8.0)
			var selected := i == sector
			var tint := MINT if selected else Color(color, 0.62)
			_arrow(trick, c + axis * 81, axis, 13 if selected else 9, tint)
	_text(trick, title, c.y + 5, 36, color)
	_text(trick, hint, c.y + 34, 18, color)
