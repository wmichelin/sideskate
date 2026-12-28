class_name LessonMarkings
extends RefCounted
## Pavement stencils and course cones. Positions are relative to the authored
## spawn. Draw the same windows and finish lines that SkateLesson measures.

const L = preload("res://scripts/sim/skate_lesson.gd")
const GOLD := Color("#ffc339")
const MINT := Color("#54ffcb")
const CHALK := Color("#fffae4")
const INK := Color("#28233e")

var _tool: SurfaceTool
var _park: ParkModel
var _start: Vector3


func build(tool: SurfaceTool, park: ParkModel, id: int) -> void:
	_tool = tool
	_park = park
	_start = Vector3(park.spawn_x, park.spawn_z, park.spawn_height + 0.62)
	var spot := L.new(id, park)
	if id == L.CARVE:
		_carve()
		return
	# Short stencils on the run-up leave the obstacle itself unobscured.
	var end := 655.0
	if spot.window != Vector2.ZERO:
		end = spot.window.x - 34.0
	elif spot.target > 0.0:
		end = spot.target - (150.0 if id == L.CHANGE else 65.0)
	for side: float in [-1.0, 1.0]:
		for i in range(32, int(end), 68):
			_line(Vector2(i, side * L.LANE_HALF), Vector2(i + 32, side * L.LANE_HALF), 5, CHALK)
		if id not in [L.WALL, L.QUARTER, L.REVERT]:
			_cone(Vector2(end, side * (L.LANE_HALF + 26.0)), GOLD if spot.window != Vector2.ZERO else MINT)
	if spot.window != Vector2.ZERO:
		_zone(spot.window, id == L.BRAKE)
		if spot.second_window != Vector2.ZERO:
			_zone(spot.second_window, false)
	else:
		_arrow(Vector2(end * 0.41, 0), Vector2.RIGHT, MINT)
		_arrow(Vector2(end * 0.41 + 57, 0), Vector2.RIGHT, MINT)
	if spot.stairs:
		for step: SupportPatch in park.patches.values():
			if step.height > 0:
				_start.z = step.height + 0.7
				var edge := step.x_max - park.spawn_x - 5.0
				_line(Vector2(edge, -300), Vector2(edge, 300), 10, CHALK)
				if step.height == park.spawn_height:
					for side: float in [-1.0, 1.0]:
						_cone(Vector2(edge - 18, side * 201), MINT)
		_start.z = 0.7
		if id == L.SWITCH_FLIP:
			_arrow(Vector2(1490, 0), Vector2.RIGHT, MINT)
	if spot.pad != null:
		_start.z = spot.pad.height + 0.7
		var start := spot.target + 6
		_line(Vector2(start, -255), Vector2(start, 255), 11, MINT)
		for side: float in [-1.0, 1.0]:
			var y := side * L.LANE_HALF
			_line(Vector2(start, y), Vector2(L.MANUAL_END, y), 9, MINT)
			_cone(Vector2(L.MANUAL_END, y + side * 26.0), MINT)
		_finish(L.MANUAL_END, 0, MINT)
	elif id == L.WALL:
		_arrow(Vector2(885, 0), Vector2(0.65, -0.76), GOLD)
	elif id in [L.QUARTER, L.REVERT]:
		_arrow(Vector2(816, 0), Vector2.RIGHT, GOLD)


func _carve() -> void:
	var gate := L.GATE
	for side: float in [-1.0, 1.0]:
		_cone(gate + Vector2(0, side * (L.GATE_HALF + 26)), MINT)
	_finish(gate.x, gate.y, MINT)
	for i in 2:
		_arrow(Vector2(246 + i * 56, -23 - i * 22), Vector2(0.91, -0.41), MINT)


func _zone(zone: Vector2, stop: bool) -> void:
	var span := L.LANE_HALF
	for x in [zone.x, zone.y]:
		_line(Vector2(x, -span), Vector2(x, span), 16, INK)
		_line(Vector2(x, -span), Vector2(x, span), 9, GOLD, 0.25)
	for side: float in [-1.0, 1.0]:
		var y := span * side
		_line(Vector2(zone.x, y), Vector2(zone.y, y), 13, GOLD)
		for i in range(17, int(zone.y - zone.x) - 25, 37):
			var p := Vector2(zone.x + i, y - side * 13)
			_line(p, p + Vector2(19, -side * 35), 12, GOLD)
	var middle := (zone.x + zone.y) * 0.5
	if stop:
		# Three broad braking bars recede toward the back of the stop box.
		for i in 3:
			var x := middle + 40 + i * 70
			_line(Vector2(x, -79), Vector2(x, 79), 28 - i * 7, GOLD)
	else:
		_arrow(Vector2(middle - 6, 0), Vector2.RIGHT, GOLD)
		_arrow(Vector2(middle + 38, 0), Vector2.RIGHT, GOLD)


func _finish(x: float, y: float, color: Color) -> void:
	var start := Vector2(x, y - 145)
	for i in 2:
		for j in 10:
			var a := start + Vector2(i * 29, j * 29)
			_line(a, a + Vector2(0, 29), 29, color if (i + j) % 2 == 0 else INK)


func _arrow(tip: Vector2, axis: Vector2, color: Color) -> void:
	for side: float in [-1.0, 1.0]:
		var start := tip - 32.0 * axis + axis.orthogonal() * (56.0 * side)
		_line(start, tip, 23, INK)
		_line(start, tip, 14, color, 0.35)


func _line(a: Vector2, b: Vector2, width: float, color: Color, lift := 0.0) -> void:
	var side := (b - a).normalized().orthogonal() * (width * 0.5)
	_quad(_point(a - side, lift), _point(a + side, lift),
			_point(b + side, lift), _point(b - side, lift), color)


func _point(p: Vector2, lift: float) -> Vector3:
	var q := _start + Vector3(p.x, p.y, lift)
	if _park.plaza != null:
		q.z += _park.plaza.height_at(q.x, q.y) - _park.spawn_height
	return WorldSpace.logical_to_world(q.x, q.y, q.z)


func _cone(center: Vector2, color: Color) -> void:
	var rings := [Vector2(20, 0), Vector2(20, 5), Vector2(16, 5), Vector2(11, 26),
			Vector2(8, 39), Vector2(4, 56), Vector2(0, 56)]
	var bands := [INK, INK, color, CHALK, color, CHALK]
	for i in 8:
		var a := Vector2.from_angle(TAU * i / 8)
		var b := Vector2.from_angle(TAU * (i + 1) / 8)
		for j in bands.size():
			var low: Vector2 = rings[j]
			var high: Vector2 = rings[j + 1]
			var shade: Color = bands[j].darkened(0.19 + a.dot(Vector2(0.13, -0.09)))
			_quad(_point(center + a * low.x, low.y), _point(center + b * low.x, low.y),
					_point(center + b * high.x, high.y), _point(center + a * high.x, high.y), shade)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	for vertex: Vector3 in [a, b, c, a, c, d]:
		_tool.set_color(color)
		_tool.add_vertex(vertex)
