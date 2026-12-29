class_name ThumbGuide
extends Control
## A rehearsal for the two touch zones. Releases here never reach the board.

signal finished

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const INK := UiChrome.ink
const PAPER := Color("#fffaec")
const MINT := UiChrome.accent
const GOLD := UiChrome.highlight

var skip := Button.new()
var _left := -1
var _right := -1
var _paired := false
var _time := 0.0


static func for_touch() -> bool:
	return PlatformCaps.should_show_touch_controls() and not GameSession.using_gamepad


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	accessibility_name = "Use both thumbs"
	accessibility_description = "Hold one thumb on each half, then lift both. Move on the left. Jump and do tricks on the right."
	UiChrome.apply_menu_button(skip, 23, Vector2(136, UiChrome.touch_size(get_viewport())))
	skip.text = "BACK" if get_tree().paused else "SKIP"
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(finished.emit)
	add_child(skip)
	_place_skip()


func _place_skip() -> void:
	var safe := UiChrome.safe_area(get_viewport())
	skip.position = Vector2(safe.end.x - skip.size.x - 18, safe.position.y + 18)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_left = -1
		_right = -1
		_paired = false


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventScreenTouch or GameSession._loading.visible or not is_visible_in_tree():
		return
	accept_event()
	# Match TouchControls. A finger owns the side where it first touched down.
	if event.canceled or not event.pressed:
		if event.index == _left:
			_left = -1
		elif event.index == _right:
			_right = -1
		else:
			return
		if event.canceled:
			_paired = false
		elif _paired and _left < 0 and _right < 0:
			finished.emit()
	elif event.index != _left and event.index != _right:
		if event.position.x < size.x * 0.5:
			if _left < 0:
				_left = event.index
		elif _right < 0:
			_right = event.index
		if _left >= 0 and _right >= 0:
			_paired = true


func _prompt() -> String:
	if _paired:
		if _left < 0:
			return "Lift your right thumb"
		if _right < 0:
			return "Lift your left thumb"
		return "Lift both thumbs to finish" if get_tree().paused else "Lift both thumbs to start"
	if _left >= 0:
		return "Keep holding and add your right thumb"
	if _right >= 0:
		return "Keep holding and add your left thumb"
	return "Hold one thumb on each half of the screen"


func _process(delta: float) -> void:
	_time += delta
	# A change of landscape orientation can swap insets without a resize.
	_place_skip()
	queue_redraw()


func _draw() -> void:
	var safe := UiChrome.safe_area(get_viewport())
	var mid := size.x * 0.5
	var y := safe.position.y + 18
	var w := minf(774, safe.size.x - 352)
	var s := minf(1.0, minf(safe.size.y / 625.0, safe.size.x / 1100.0))
	for left in [true, false]:
		_side(left, safe, s)
	var p := Vector2(mid, y + 125)
	draw_dashed_line(p, Vector2(mid, size.y * 0.47), PAPER, 5, 14)
	draw_dashed_line(Vector2(mid, size.y * 0.94), Vector2(mid, size.y), PAPER, 5, 14)
	for dir in [-1, 1]:
		var arrow := Vector2(mid + 24 * dir, y + 167)
		var tail := Vector2(-14 * dir, 13)
		draw_polyline(PackedVector2Array([arrow + tail, arrow, arrow + Vector2(tail.x, -tail.y)]), PAPER, 5, true)
	var top := Vector2(mid - w / 2, y)
	draw_colored_polygon(PackedVector2Array([top, top + Vector2(w + 14, 0),
			top + Vector2(w, 124), top + Vector2(-14, 124)]), INK)
	draw_line(top + Vector2(-14, 124), Vector2(mid, p.y - 1), MINT, 5)
	draw_line(Vector2(mid, p.y - 1), top + Vector2(w, 124), GOLD, 5)
	draw_string(DISPLAY, top + Vector2(0, 58), "USE BOTH THUMBS", HORIZONTAL_ALIGNMENT_CENTER, w, 48, PAPER)
	var prompt := _prompt()
	var px := 29
	while px > 20 and UiChrome.BOLD.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w - 38:
		px -= 1
	draw_string(UiChrome.BOLD, top + Vector2(0, 102), prompt, HORIZONTAL_ALIGNMENT_CENTER, w, px,
			MINT if _paired or _right >= 0 else (GOLD if _left >= 0 else PAPER))


func _side(left: bool, safe: Rect2, s: float) -> void:
	var color := MINT if left else GOLD
	var held := (_left if left else _right) >= 0
	var mid := size.x * 0.5
	var edge := 0.0 if left else size.x
	var outer := Color(color, 0.55 if held else 0.32)
	var inner := Color(color, 0.09 if held else 0.07)
	var height := size.y
	var half := PackedVector2Array([Vector2(edge, 0), Vector2(mid, 0), Vector2(mid, height), Vector2(edge, height)])
	draw_colored_polygon(half, Color(INK, 0.44))
	draw_polygon(half, PackedColorArray([outer, inner, inner, outer]))
	draw_line(Vector2(mid, height - 5), Vector2(edge, height - 5), color, 10)
	var x := lerpf(safe.position.x if left else safe.end.x, mid, 0.39)
	var target := Vector2(x, safe.position.y + safe.size.y * 0.69)
	var title := Vector2(x, safe.position.y + safe.size.y * 0.36)
	var label := "LEFT THUMB" if left else "RIGHT THUMB"
	var role := "Move & steer" if left else "Jump & do tricks"
	var f := roundi(54 * s)
	var span := DISPLAY.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, f).x + 48 * s
	var a := title - Vector2(span * 0.5 - 6, 53 * s)
	var b := title + Vector2(span * 0.5 - 6, 18 * s)
	draw_colored_polygon(PackedVector2Array([a, Vector2(b.x + 12, a.y), b, Vector2(a.x - 12, b.y)]), color)
	draw_string(DISPLAY, Vector2(x - span / 2, title.y + 5), label, HORIZONTAL_ALIGNMENT_CENTER, span, f, INK)
	var at := title + Vector2(-200, 60 * s)
	draw_string_outline(UiChrome.BOLD, at, role, HORIZONTAL_ALIGNMENT_CENTER, 400, roundi(33 * s), 10, INK)
	draw_string(UiChrome.BOLD, at, role, HORIZONTAL_ALIGNMENT_CENTER, 400, roundi(33 * s), PAPER)
	var phase := fmod(_time * 0.82, 1.0)
	draw_circle(target, 72 * s, Color(INK, 0.8), true, -1, true)
	if held or _paired:
		draw_circle(target, 65 * s, color, true, -1, true)
		draw_polyline(PackedVector2Array([target + Vector2(-32, -4) * s, target + Vector2(-9, 20) * s,
				target + Vector2(33, -23) * s]), INK, 13 * s, true)
	else:
		draw_arc(target, (72 + 31 * phase) * s, 0, TAU, 64, Color(color, 1.0 - phase), 7 * s, true)
		draw_arc(target, 63 * s, 0, TAU, 64, color, 6 * s, true)
		_thumb(target, left, s, color, phase)


func _thumb(target: Vector2, left: bool, s: float, color: Color, phase: float) -> void:
	var reach := smoothstep(0.38, 0.95, phase)
	var scale_x := s if left else -s
	var origin := target + Vector2(-scale_x, s) * (6 + 15 * reach)
	draw_set_transform(origin, 0, Vector2(scale_x, s))
	# Silhouettes extend past the corners. Mirror the same grip on both sides.
	var grip := PackedVector2Array([
		Vector2(-520, 320), Vector2(-520, 34), Vector2(-268, 34), Vector2(-197, 56),
		Vector2(-161, 72), Vector2(-130, 67), Vector2(-95, 38), Vector2(-40, -18),
		Vector2(-21, -35), Vector2(-6, -41), Vector2(11, -40), Vector2(26, -33),
		Vector2(37, -19), Vector2(41, -4), Vector2(39, 14), Vector2(31, 29),
		Vector2(-3, 70), Vector2(-23, 111), Vector2(-45, 140), Vector2(-70, 168),
		Vector2(-96, 233), Vector2(-155, 320)])
	draw_colored_polygon(grip, color)
	draw_polyline(grip, INK, 8, true)
	var nail := PackedVector2Array([Vector2(-33, 0), Vector2(-12, -19), Vector2(1, -21),
			Vector2(14, -14), Vector2(21, -1), Vector2(19, 12), Vector2(0, 33),
			Vector2(-12, 32), Vector2(-25, 23), Vector2(-32, 12), Vector2(-33, 0)])
	draw_colored_polygon(nail, PAPER)
	draw_polyline(nail, INK, 5, true)
	draw_polyline(PackedVector2Array([Vector2(-74, 36), Vector2(-58, 44), Vector2(-41, 63)]), INK, 5, true)
	draw_polyline(PackedVector2Array([Vector2(-161, 72), Vector2(-176, 86), Vector2(-183, 107)]), INK, 6, true)
	draw_set_transform(Vector2.ZERO)
