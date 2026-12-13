extends Control
## Screen-print shapes behind the title and rider on the 1280 × 720 canvas.

const INK := Color("#10172e")
const MINT := Color("#63ffcb")
const GOLD := Color("#ffcf57")
const WORDMARK := preload("res://assets/slashfm.svg")
const BOLD := preload("res://assets/fonts/DejaVuSans-Bold.ttf")


var editing := false:
	set(value):
		editing = value
		queue_redraw()


func _draw() -> void:
	if GameSession.street:
		_street()
		return
	var center := Vector2(952, 314)
	draw_circle(center, 238, Color("#ffdc82"), true, -1, true)
	draw_arc(center, 251, -1.6, 0.75, 96, Color("#fff8cb"), 3.0, true)
	draw_arc(center, 251, 1.28, 3.55, 96, Color("#fff8cb"), 3.0, true)
	for i in 7:
		var y := 392.0 + 22 * i
		var w := sqrt(238.0 * 238.0 - pow(y - center.y, 2))
		draw_line(Vector2(center.x - w, y), Vector2(center.x + w, y), Color("#ff9062"), 4 + i * 1.2)
	# Limit the artwork to the visible canvas. Very large offscreen triangles
	# can lose one half of the panel on the iPad simulator.
	var view := (get_global_transform().affine_inverse() * get_viewport_rect()).grow(2)
	draw_rect(Rect2(view.position.x, 627, view.size.x, view.end.y - 627), INK)
	draw_line(Vector2(520, 627), Vector2(view.end.x, 627), GOLD, 9, true)
	draw_line(Vector2(520, 641), Vector2(view.end.x, 641), Color("#ff685a"), 4, true)
	var slope := Vector2(-158.0 / 720.0, 1)
	draw_set_transform_matrix(Transform2D(Vector2.RIGHT, slope, Vector2(732, 0)))
	draw_rect(Rect2(-view.size.x, view.position.y, view.size.x, view.size.y), INK)
	for i in 3:
		var x := 11 + i * 15
		draw_line(Vector2(x, view.position.y), Vector2(x, 164), MINT, 8, true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if editing:
		return
	draw_texture_rect(WORDMARK, Rect2(74, 27, 548, 130), false)
	draw_set_transform_matrix(Transform2D(Vector2.RIGHT, Vector2(-0.22, 1), Vector2(76, 182)))
	draw_rect(Rect2(0, -12, 65, 5), MINT)
	draw_string(BOLD, Vector2(85, 0), "ARCADE SKATEBOARDING", HORIZONTAL_ALIGNMENT_LEFT, -1, 25, Color("#fffaec"))
	draw_rect(Rect2(466, -12, 65, 5), MINT)


func _street() -> void:
	var view := (get_global_transform().affine_inverse() * get_viewport_rect()).grow(2)
	var end := 656 if editing else 590
	draw_rect(Rect2(view.position, Vector2(end - view.position.x, view.size.y)),
			Color(0.06, 0.05, 0.045, 0.87 if editing else 0.26))
	if editing:
		return
	draw_colored_polygon(PackedVector2Array([Vector2(980, 681), Vector2(767, 661),
			Vector2(325, 717), Vector2(350, 737)]), Color(0.045, 0.027, 0.018, 0.47))
	for i in 12:
		draw_set_transform(Vector2(918, 672), 0.03, Vector2(1.0, 0.105))
		draw_circle(Vector2.ZERO, 114 + i * 8, Color(0.04, 0.02, 0.01, 0.067))
	var font: Font = load("res://assets/street/Anton-Regular.ttf")
	var word := "SLASHFM"
	var scale_x := 516.0 / font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 163).x
	draw_set_transform_matrix(Transform2D(Vector2(scale_x, 0), Vector2(-0.31, 1), Vector2(51, 181)))
	for offset in [Vector2(-5, 7), Vector2.ZERO]:
		draw_string(font, offset, word, HORIZONTAL_ALIGNMENT_LEFT, -1, 163,
				Color("#e73d20") if offset != Vector2.ZERO else Color("#ffe7ca"))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_string(BOLD, Vector2(80, 232), "S K A T E B O A R D I N G", HORIZONTAL_ALIGNMENT_LEFT, -1, 25, Color("#ffe7ca"))
