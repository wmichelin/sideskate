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
var charge := 0.0
var primary_down := false
var swipes_enabled := true
var sector := -1
var airborne := false


func _ready() -> void:
	steering.draw.connect(_draw_steering)
	trick.draw.connect(_draw_trick)
	transfer_button.draw.connect(_draw_transfer)
	pause.draw.connect(_draw_pause)
	for state in ["normal", "pressed", "hover", "hover_pressed"]:
		pause.add_theme_stylebox_override(state, StyleBoxEmpty.new())


## Only the feedback moves. Gesture ownership uses the original screen contact.
func show_at(control: Control, point: Vector2) -> void:
	control.global_position = point - control.size * 0.5
	control.show()
	control.queue_redraw()


func steer(value: Vector2) -> void:
	if value != direction:
		direction = value
		steering.modulate.a = 0.76 if value.is_zero_approx() else 1.0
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
	trick.modulate.a = 1.0 if down or action == &"flip" else 0.8
	charge = amount
	trick.queue_redraw()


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


func _ring(node: Control, center: Vector2, radius: float, tint: Color) -> void:
	node.draw_circle(center, radius, Color(INK, 0.18), true, -1, true)
	node.draw_circle(center, radius, Color(INK, 0.35), false, 5, true)
	node.draw_circle(center, radius, Color(tint, 0.65), false, 2, true)


func _draw_steering() -> void:
	var c := steering.size * 0.5
	var point := c + direction.limit_length() * 56.0
	var tint := MINT if airborne else PAPER
	_ring(steering, c, 64, tint)
	steering.draw_line(c, point, Color(tint, 0.5), 4, true)
	steering.draw_circle(point, 15, Color(tint, 0.7), true, -1, true)


func _draw_transfer() -> void:
	var c := transfer_button.size * 0.5
	_ring(transfer_button, c, 46, MINT)
	_arrow(transfer_button, c + Vector2.UP * 52, Vector2.UP, 10, MINT)


func _draw_trick() -> void:
	var c := trick.size * 0.5
	var tint := MINT if primary == &"flip" else GOLD
	_ring(trick, c, 60, tint)
	if charge > 0.0:
		trick.draw_arc(c, 60, -PI / 2, TAU * charge - PI / 2, 80, GOLD, 5, true)
	if swipes_enabled:
		for i in TrickRun.SWIPES.size():
			var axis := Vector2.UP.rotated(i * TAU / 8.0)
			if i == sector:
				_arrow(trick, c + axis * 80, axis, 12, MINT)
			else:
				trick.draw_circle(c + axis * 69, 2.5, EDGE, true, -1, true)
