extends Control
## Screen-print shapes behind the title and rider on the 1280 × 720 canvas.

const INK := Color("#10172e")
const MINT := Color("#63ffcb")
const GOLD := Color("#ffcf57")
const BOLD := preload("res://assets/fonts/DejaVuSans-Bold.ttf")


var editing := false:
	set(value):
		editing = value
		queue_redraw()


func _draw() -> void:
	var center := Vector2(952, 314)
	draw_circle(center, 238, Color("#ffdc82"), true, -1, true)
	draw_arc(center, 251, -1.6, 0.75, 96, Color("#fff8cb"), 3.0, true)
	draw_arc(center, 251, 1.28, 3.55, 96, Color("#fff8cb"), 3.0, true)
	for i in 7:
		var y := 392.0 + 22 * i
		var w := sqrt(238.0 * 238.0 - pow(y - center.y, 2))
		draw_line(Vector2(center.x - w, y), Vector2(center.x + w, y), Color("#ff9062"), 4 + i * 1.2)
	# A ledge and two coping lines beneath the wheels.
	draw_colored_polygon(PackedVector2Array([Vector2(550, 627), Vector2(1280, 627),
		Vector2(1280, 720), Vector2(550, 720)]), INK)
	draw_line(Vector2(550, 627), Vector2(1280, 627), GOLD, 9, true)
	draw_line(Vector2(550, 641), Vector2(1280, 641), Color("#ff685a"), 4, true)
	draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(732, 0),
		Vector2(574, 720), Vector2(0, 720)]), INK)
	for i in 3:
		var a := Vector2(743 + i * 15, 0)
		draw_line(a, a + Vector2(-36, 164), MINT, 8, true)
	if editing:
		return
	draw_set_transform_matrix(Transform2D(Vector2(1.0, 0.0), Vector2(-0.22, 1), Vector2(70, 142)))
	draw_string(BOLD, Vector2(0, 6), "SIDESKATE", HORIZONTAL_ALIGNMENT_LEFT, -1, 88, Color("#ff685a"))
	draw_string(BOLD, Vector2.ZERO, "SIDESKATE", HORIZONTAL_ALIGNMENT_LEFT, -1, 88, Color("#fffaec"))
	draw_rect(Rect2(3, 21, 128, 8), MINT)
