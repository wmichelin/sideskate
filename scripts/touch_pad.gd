extends Control
## Draw only when the thumb position, available moves or charge change.

const PAPER := Color("#fffbed")
var DARK := Color(UiChrome.ink, 0.82)
const EDGE := Color(PAPER, 0.48)
var INK := UiChrome.ink
var GOLD := UiChrome.highlight
var MINT := UiChrome.accent

@onready var steering: Control = %Steering
@onready var trick: Control = %TrickButton
@onready var pause: Button = %PauseButton

var direction := Vector2.ZERO
var primary := &"ollie"
var charge := 0.0
var primary_down := false
var sector := -1
var airborne := false


func _ready() -> void:
	steering.draw.connect(_draw_steering)
	trick.draw.connect(_draw_trick)
	pause.draw.connect(_draw_pause)
	for state in ["normal", "pressed", "hover", "hover_pressed"]:
		pause.add_theme_stylebox_override(state, StyleBoxEmpty.new())


## Only the feedback moves. Gesture ownership uses the original screen contact.
func show_at(control: Control, point: Vector2) -> void:
	control.global_position = (point - control.size * 0.5).clamp(global_position, get_global_rect().end - control.size)
	control.show()
	control.queue_redraw()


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
	trick.modulate.a = 1.0 if down or action == &"grab" else 0.8
	charge = amount
	trick.queue_redraw()


func _arrow(node: Control, point: Vector2, axis: Vector2, length: float, color: Color) -> void:
	var base := point - axis * length
	var side := axis.orthogonal() * length
	node.draw_polyline([base + side, point, base - side], color, length * 0.38, true)


func _draw_pause() -> void:
	var c := pause.size / 2
	var down := pause.button_pressed
	# Leave the whole button available for touch, including its transparent rim.
	pause.draw_circle(c, 34, MINT if down else DARK, true, -1, true)
	for x in [-11, 4]:
		pause.draw_rect(Rect2(c + Vector2(x, -12), Vector2(7, 24)), INK if down else PAPER)


func _ring(node: Control, center: Vector2, radius: float, tint: Color) -> void:
	node.draw_circle(center, radius, Color(INK, 0.18), true, -1, true)
	node.draw_circle(center, radius, Color(INK, 0.35), false, 5, true)
	node.draw_circle(center, radius, Color(tint, 0.65), false, 2, true)


func _draw_steering() -> void:
	draw_steering_hint(steering, steering.size * 0.5, direction, MINT if airborne else PAPER)


# A small anchor and a single open arc leave the park visible under the thumb.
static func draw_steering_hint(node: Control, c: Vector2, axis: Vector2, tint: Color) -> void:
	var offset := axis.limit_length() * 50.0
	node.draw_circle(c, 3.0, Color(tint, 0.30), true, -1, true)
	if offset.length() < 5.0:
		return
	var angle := offset.angle()
	var point := c + offset
	node.draw_line(c, point, Color(tint, 0.17), 1.5, true)
	node.draw_arc(c, 55, angle - 0.47, angle + 0.47, 20, Color(tint, 0.28), 1.5, true)
	node.draw_circle(point, 7, Color(tint, 0.40), false, 2, true)


func _draw_trick() -> void:
	var c := trick.size * 0.5
	var tint := MINT if primary == &"grab" else GOLD
	_ring(trick, c, 60, tint)
	if charge > 0.0:
		trick.draw_arc(c, 60, -PI / 2, TAU * charge - PI / 2, 80, GOLD, 5, true)
	for i in TrickRun.TOUCH_FLIPS.size():
		var axis := Vector2.UP.rotated(i * TAU / 8.0)
		if i == sector:
			_arrow(trick, c + axis * 80, axis, 12, MINT)
		else:
			trick.draw_circle(c + axis * 69, 2.5, EDGE, true, -1, true)
