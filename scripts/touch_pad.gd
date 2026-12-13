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
@onready var transfer_button: Control = %TransferButton
@onready var pause: Button = %PauseButton

var direction := Vector2.ZERO
var primary := &"ollie"
var rail_hint := false
var charge := 0.0
var primary_down := false
var swipes_enabled := true
var sector := -1
var airborne := false
var transfer_down := false
var _demo := &""
var _clock := 0.0


func _ready() -> void:
	set_process(false)
	for control in [steering, trick, transfer_button]:
		control.modulate.a = 0.76
	steering.draw.connect(_draw_steering)
	trick.draw.connect(_draw_trick)
	transfer_button.draw.connect(_draw_transfer)
	pause.draw.connect(_draw_pause)
	for state in ["normal", "pressed", "hover", "hover_pressed"]:
		pause.add_theme_stylebox_override(state, StyleBoxEmpty.new())


func demonstrate(gesture: StringName) -> void:
	if gesture == _demo:
		return
	_demo = gesture
	_clock = 0.0
	set_process(gesture != &"")
	_redraw_demo()


func _process(delta: float) -> void:
	_clock = fmod(_clock + delta, 1.65)
	_redraw_demo()


func _redraw_demo() -> void:
	for node in [steering, trick, transfer_button]:
		node.queue_redraw()


func _finger(node: Control, start: Vector2, travel := Vector2.ZERO, delay := 0.0) -> void:
	var t := _clock - delay
	var end := 1.2 if travel.is_zero_approx() else 0.75
	if t < 0.0 or t > end:
		return
	var alpha := smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(end - 0.14, end, t))
	var point := start + travel * smoothstep(0.2, end - 0.14, t)
	if not travel.is_zero_approx():
		node.draw_line(start, point, Color(INK, alpha * 0.6), 10, true)
	node.draw_circle(point, 20, Color(INK, alpha * 0.78), true, -1, true)
	node.draw_circle(point, 15, Color(PAPER, alpha * 0.9), true, -1, true)
	node.draw_circle(point, 20 + t * 14, Color(PAPER, alpha * 0.8), false, 3, true)


func steer(value: Vector2) -> void:
	if value != direction:
		direction = value
		steering.modulate.a = 0.76 if value.is_zero_approx() else 1.0
		steering.queue_redraw()


func set_airborne(value: bool, has_rails: bool) -> void:
	var show_rail := value and has_rails
	if rail_hint != show_rail:
		rail_hint = show_rail
		trick.queue_redraw()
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
	trick.modulate.a = 1.0 if down or action == &"flip" else 0.8
	charge = amount
	trick.queue_redraw()


func set_transfer(down: bool) -> void:
	if transfer_down == down:
		return
	transfer_down = down
	transfer_button.modulate.a = 1.0 if down else 0.76
	transfer_button.queue_redraw()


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
	if _demo == &"transfer" and direction.is_zero_approx():
		_finger(steering, c + Vector2(107, 0))


func _draw_transfer() -> void:
	_pill(transfer_button, Rect2(Vector2.ZERO, transfer_button.size), MINT if transfer_down else DARK, EDGE)
	var color := INK if transfer_down else PAPER
	_text(transfer_button, "Transfer", 52, 29, color)
	_text(transfer_button, "HOLD", 80, 19, color if transfer_down else MINT)
	if _demo in [&"catch", &"transfer"] and not transfer_down:
		_finger(transfer_button, transfer_button.size * 0.5 + Vector2(76, 0))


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
	if rail_hint and swipes_enabled and sector < 0:
		_text(trick, "HOLD TO GRIND", c.y + 30, 14, color)
	else:
		_text(trick, hint, c.y + 34, 18, color)
	if _demo in [&"up", &"pair", &"down"] and sector < 0:
		var start := c + Vector2(54, 4)
		if _demo != &"down":
			_finger(trick, start, Vector2.UP * 115)
		if _demo != &"up":
			_finger(trick, start, Vector2.DOWN * 110, 0.80 if _demo == &"pair" else 0.0)
	elif _demo == &"hold" and not primary_down:
		_finger(trick, c + Vector2(0, 60))
