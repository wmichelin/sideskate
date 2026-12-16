extends Control
## Screen-printed wordmark and the rider's grounded shadow.

const WORDMARK := preload("res://assets/slashfm.svg")

var editing := false:
	set(value):
		editing = value
		queue_redraw()


func _draw() -> void:
	var view := (get_global_transform().affine_inverse() * get_viewport_rect()).grow(2)
	if editing:
		draw_rect(Rect2(view.position, Vector2(656 - view.position.x, view.size.y)),
				Color(UiChrome.ink, 0.96))
		return
	draw_colored_polygon(PackedVector2Array([Vector2(980, 681), Vector2(767, 661),
			Vector2(325, 717), Vector2(350, 737)]), Color(0.045, 0.027, 0.018, 0.47))
	for i in 12:
		draw_set_transform(Vector2(918, 672), 0.03, Vector2(1.0, 0.105))
		draw_circle(Vector2.ZERO, 114 + i * 8, Color(0.04, 0.02, 0.01, 0.067))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	# Anchor the title wedge to the safe stage even on ultrawide screens.
	var top := Vector2(682 - view.position.y * 0.31, view.position.y)
	var bottom := Vector2(682 - view.end.y * 0.31, view.end.y)
	draw_colored_polygon(PackedVector2Array([view.position, top, bottom,
			Vector2(view.position.x, view.end.y)]), Color(UiChrome.ink, 0.95))
	draw_line(top, bottom, Color("#ff398d"), 8, true)
	draw_line(top + Vector2(15, 0), bottom + Vector2(15, 0), UiChrome.accent, 3, true)
	draw_texture_rect(WORDMARK, Rect2(49, 23, 566, 181.12), false)
