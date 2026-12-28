class_name TurntableScenery
extends RefCounted
## Four distinct landmarks beyond the skateable lip. Everything except the
## station logo shares one static, unlit mesh. No physics or camera targets.

const NIGHT := Color("#252044")
const STEEL := Color("#413267")
const SHADE := Color("#69508c")
const RED := Color("#ff624d")
const GOLD := Color("#ffbc4b")
const MILK := Color("#fff1b9")
const MINT := Color("#51e1cd")
const PINK := Color("#ff6da2")

var _surface := SurfaceTool.new()
var _frame := Transform3D.IDENTITY
var _center: Vector3
var _radius: float


func build(bowl: PlazaBowl) -> Node3D:
	var root := Node3D.new()
	root.name = "Turntable"
	_radius = WorldSpace.logic_to_meters(bowl.radius)
	_center = Vector3(-_radius, WorldSpace.logic_to_meters(bowl.bank_width * PlazaBowl.RIM_RISE), _radius)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface.set_material(mat)
	_apron()
	_face(-0.18, 5.4)
	_stage(root)
	_face(PI * 0.5, 8.2)
	_wheel()
	_face(PI, 5.1)
	_booth()
	_face(-PI * 0.5, 6.0)
	_antenna()
	for sector in 4:
		_face((sector + 0.5) * PI * 0.5, 3.8)
		_lights()
		_palm(Vector3(-3, 0, -1), 5.4, sector)
		_palm(Vector3(2.5, 0, -0.3), 4.1, sector + 1)
	var landmark := MeshInstance3D.new()
	landmark.name = "Skyline"
	landmark.mesh = _surface.commit()
	landmark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(landmark)
	return root


## Draw each elevation in its own local frame. Local +Z faces the skater.
func _face(angle: float, setback: float) -> void:
	var inward := Vector3(cos(angle), 0.0, -sin(angle))
	_frame = Transform3D(Basis(Vector3.UP.cross(inward), Vector3.UP, inward),
			_center - inward * (_radius + setback))


func _triangle(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	_surface.set_color(color)
	_surface.add_vertex(_frame * a)
	_surface.add_vertex(_frame * b)
	_surface.add_vertex(_frame * c)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_triangle(a, b, c, color)
	_triangle(a, c, d, color)


func _box(p: Vector3, size: Vector3, color: Color) -> void:
	_prism(p, Vector3.RIGHT * size.x * 0.5, Vector3.UP * size.y * 0.5,
			Vector3.BACK * size.z * 0.5, color)


func _beam(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var axis := a.direction_to(b)
	var right := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	_prism((a + b) * 0.5, right * width * 0.5, axis.cross(right) * width * 0.5,
			(b - a) * 0.5, color)


func _prism(p: Vector3, x: Vector3, y: Vector3, z: Vector3, color: Color) -> void:
	for s: float in [-1.0, 1.0]:
		var end := p + x * s
		_quad(end - y - z, end + y - z, end + y + z, end - y + z, color.darkened(0.28))
		end = p + z * s
		_quad(end - x - y, end + x - y, end + x + y, end - x + y, color)
		end = p + y * s
		_quad(end - x - z, end + x - z, end + x + z, end - x + z,
				color.lightened(0.14) if s > 0 else color.darkened(0.48))


func _circle(angle: float) -> Vector3:
	return Vector3(cos(angle), sin(angle), 0.0)


func _disc(p: Vector3, radius: float, color: Color) -> void:
	for i in 24:
		_triangle(p, p + _circle(i * TAU / 24) * radius, p + _circle((i + 1) * TAU / 24) * radius, color)


func _apron() -> void:
	_frame = Transform3D(Basis.IDENTITY, _center)
	# The apron and bowl use different angular steps. Overlap the inner
	# edge by 5 mm to cover the gap between their chords.
	var lip := _radius - 0.005
	var back := _radius + 2.65
	# Keep the apron triangles short in the Simulator GLES rasterizer.
	var strips := 8 if OS.has_feature("ios_simulator") else 1
	for i in 160:
		var a := Vector3(cos(i * TAU / 160), 0, sin(i * TAU / 160))
		var b := Vector3(cos((i + 1) * TAU / 160), 0, sin((i + 1) * TAU / 160))
		var c := a * back
		var d := b * back
		var up := Vector3.UP
		var inner := lip
		for j in strips:
			var outer := lerpf(lip, back, float(j + 1) / strips)
			_quad(a * inner, b * inner, b * outer, a * outer, STEEL if i % 4 else SHADE)
			inner = outer
		_quad(a * lip, b * lip, b * (_radius + 0.09) + up * 0.02,
				a * (_radius + 0.09) + up * 0.02, MILK)
		_quad(c - up * 0.02, d - up * 0.02, d + up * 0.68, c + up * 0.68, NIGHT)
		var accent := MINT if (i % 80) >= 40 else RED
		_quad(c + up * 0.68, d + up * 0.68, d + up * 0.76, c + up * 0.76, accent)
		_quad(c + up * 0.10 - a * 0.02, d + up * 0.10 - b * 0.02,
				d + up * 0.17 - b * 0.02, c + up * 0.17 - a * 0.02, SHADE)
		if i % 10 in [0, 1, 2, 3, 4, 5]:
			# Slanted signal bars visible in the gaps between landmarks.
			var edge := (d - c).normalized()
			var start := c - a * 0.025 + edge * 0.11 + up * 0.25
			var rise := up * (0.12 + 0.051 * (i * 5 % 4))
			_quad(start, start + edge * 0.51, start + edge * 0.68 + rise,
					start + edge * 0.17 + rise, accent)


func _stage(root: Node3D) -> void:
	_box(Vector3(0, 0, 0), Vector3(15, 2.3, 3.5), NIGHT)
	_box(Vector3(0, 3.9, 0), Vector3(9.7, 4.0, 0.55), STEEL)
	_box(Vector3(0, 3.9, 0.30), Vector3(9.39, 3.71, 0.07), NIGHT)
	_box(Vector3(0, 5.92, 0), Vector3(10.2, 0.14, 0.72), GOLD)
	var logo := MeshInstance3D.new()
	var board := QuadMesh.new()
	board.size = Vector2(8.35, 2.67)
	var neon := StandardMaterial3D.new()
	neon.albedo_texture = preload("res://assets/slashfm.svg")
	neon.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	neon.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	neon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	board.material = neon
	logo.mesh = board
	logo.name = "Station"
	logo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	logo.transform = _frame.translated_local(Vector3(0, 3.90, 0.38))
	root.add_child(logo)
	for side: float in [-1.0, 1.0]:
		var stack := Vector3(5.97 * side, 3.38, 0.5)
		_box(stack, Vector3(2.08, 4.66, 1.20), STEEL)
		_box(stack + Vector3.UP * 2.36, Vector3(2.13, 0.12, 1.30), MINT)
		for offset: float in [-1.1, 1.1]:
			var cone := stack + Vector3(0, offset, 0.61)
			_disc(cone, 0.89, NIGHT)
			_disc(cone + Vector3.BACK * 0.02, 0.73, RED if offset > 0 else GOLD)
			_disc(cone + Vector3.BACK * 0.04, 0.62, NIGHT)
			_disc(cone + Vector3.BACK * 0.06, 0.25, SHADE)
		_beam(Vector3(4.3 * side, 1, 0), Vector3(4.3 * side, 2, 0), 0.22, SHADE)
	for i in 23:
		var height := 0.39 + 0.38 * sin(i * 12.0) + 0.16 * (i % 4)
		_box(Vector3((i - 11) * 0.385, 1.15 + height * 0.5, 0.85),
				Vector3(0.25, height, 0.12), PINK if i % 3 else MINT)


func _wheel() -> void:
	var hub := Vector3(0, 6.4, 0)
	for side: float in [-1.0, 1.0]:
		_beam(hub, Vector3(3.3 * side, -2, 0), 0.32, NIGHT)
	for i in 16:
		var a := _circle(i * TAU / 16)
		var b := _circle((i + 1) * TAU / 16)
		var spoke := hub + a * 5.65
		_beam(hub, spoke, 0.072, SHADE)
		_beam(spoke, hub + b * 5.65, 0.17, PINK)
		_beam(hub + a * 4.99, hub + b * 4.99, 0.075, MILK)
		var car := spoke + Vector3(0, -0.26, 0.32)
		var paint: Color = [RED, GOLD, MINT, PINK][i % 4]
		_box(car, Vector3(0.86, 0.55, 0.55), paint)
		_box(car + Vector3(0, 0.08, 0.28), Vector3(0.67, 0.22, 0.04), NIGHT)
		_box(car + Vector3(0, 0.31, 0), Vector3(0.95, 0.10, 0.66), MILK)
	_disc(hub + Vector3.BACK * 0.14, 0.92, NIGHT)
	_disc(hub + Vector3.BACK * 0.17, 0.68, GOLD)
	_disc(hub + Vector3.BACK * 0.20, 0.22, RED)


func _booth() -> void:
	_box(Vector3(0, 0.75, -1), Vector3(12.7, 4.3, 3.3), STEEL)
	_box(Vector3(0, 2.86, 0), Vector3(13.1, 0.27, 2.55), MINT)
	for i in 16:
		_box(Vector3((i - 7.5) * 0.76, 1.84, 0.67), Vector3(0.68, 1.33, 0.05),
				MILK if i % 3 else RED)
	var hub := Vector3(0, 4.75, 0)
	_disc(hub, 3.14, NIGHT)
	_disc(hub + Vector3.BACK * 0.02, 2.60, SHADE)
	_disc(hub + Vector3.BACK * 0.04, 2.48, NIGHT)
	_disc(hub + Vector3.BACK * 0.06, 1.08, PINK)
	_disc(hub + Vector3.BACK * 0.08, 0.26, MILK)
	_beam(hub + Vector3(3.6, 1.9, 0.19), hub + Vector3(3.6, -0.1, 0.19), 0.16, MILK)
	_beam(hub + Vector3(3.6, -0.1, 0.19), hub + Vector3(1.72, -1.57, 0.19), 0.16, MILK)


func _antenna() -> void:
	var last := 1.88
	for i in 7:
		var next := last - 0.225
		var foot := Vector3(0, 1.34 * i, 0)
		var top := foot + Vector3.UP * 1.34
		var pigment := MILK if i % 2 else RED
		for s: float in [-1.0, 1.0]:
			var a := foot + Vector3.RIGHT * last * s
			var b := top + Vector3.RIGHT * next * s
			_beam(a, b, 0.18, pigment)
			_beam(a, top - Vector3.RIGHT * next * s, 0.10, pigment)
		last = next
	_beam(Vector3.UP * 9.0, Vector3.UP * 12.0, 0.17, NIGHT)
	_box(Vector3.UP * 9.28, Vector3(1.8, 0.32, 1.2), MINT)
	_disc(Vector3(0, 12.1, 0.15), 0.35, RED)
	for s: float in [-1.0, 1.0]:
		_beam(Vector3(0, 7.7, -0.45), Vector3(7.4 * s, 0, -0.45), 0.045, STEEL)
		for i in 8:
			var t := (i + 1.0) / 9.0
			var p := Vector3(7.4 * s * t, 7.7 * (1.0 - t), -0.4)
			_triangle(p, p + Vector3(0.45 * s, -0.47, 0), p + Vector3(0.08 * s, -0.78, 0),
					MINT if i % 2 else GOLD)


func _lights() -> void:
	_box(Vector3(0, 2.45, 0), Vector3(0.14, 5.1, 0.14), NIGHT)
	_box(Vector3(0, 5.0, 0), Vector3(2.2, 1.1, 0.22), STEEL)
	for i in 8:
		_box(Vector3((i % 4 - 1.5) * 0.49, 4.77 + floori(i / 4.0) * 0.47, 0.12),
				Vector3(0.40, 0.36, 0.10), MILK)


func _palm(p: Vector3, height: float, index: int) -> void:
	var crown := p + Vector3(0.53 * cos(index * 4.0), height, -0.2)
	_beam(p - Vector3.UP, crown, 0.22, STEEL)
	for i in 8:
		var angle := i * TAU / 8.0 + index
		var dir := Vector3(cos(angle), 0, sin(angle))
		var side := dir.cross(Vector3.UP) * 0.31
		var mid := crown + dir * 1.07 + Vector3.UP * (0.64 + 0.25 * sin(i))
		var tip := crown + dir * 2.18 - Vector3.UP * (0.41 + 0.28 * cos(i * 4.0))
		var color := Color("#247687") if i % 2 else Color("#26436a")
		_triangle(crown, mid - side, mid, color)
		_triangle(crown, mid, mid + side, color.darkened(0.24))
		_triangle(mid - side, tip, mid, color)
		_triangle(mid, tip, mid + side, color.darkened(0.24))
