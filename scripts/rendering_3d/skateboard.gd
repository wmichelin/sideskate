class_name Skateboard
extends RefCounted
## Model space is centered on the crash box. +X is the nose, the grip
## plane is at half height and the axles sit directly under the stance.

const AXLE_OFFSET := 0.26
const WHEEL_OFFSET := 0.36
const GRIP := Color("#18213c")
const MAPLE := Color("#ffcb82")
const CREAM := Color("#fff6cc")
const STEEL := Color("#889bba")


## Positive for nose, negative for tail, zero for both trucks or deck.
static func locked_truck(kind: int) -> float:
	match kind:
		SimState.Grind.NOSEGRIND, SimState.Grind.CROOK, SimState.Grind.OVERCROOK:
			return 1.0
		SimState.Grind.FIVE_O, SimState.Grind.SMITH, SimState.Grind.FEEBLE:
			return -1.0
	return 0.0


static func grind_pose(kind: int, face: float, slide_side: float, size: Vector3, clearance: float) -> Transform3D:
	if kind == SimState.Grind.BOARDSLIDE:
		return Transform3D(Basis(Vector3.UP, slide_side * PI / 2.0), Vector3.DOWN * (clearance + size.y * 0.76))
	var yaw := 0.0
	match kind:
		SimState.Grind.CROOK, SimState.Grind.OVERCROOK:
			yaw = deg_to_rad(38.0 if kind == SimState.Grind.CROOK else -38.0)
		SimState.Grind.SMITH, SimState.Grind.FEEBLE:
			yaw = deg_to_rad(-46.0 if kind == SimState.Grind.SMITH else 46.0)
	var truck := locked_truck(kind)
	# A Smith or feeble dips the nose past the rail. A 5-0 lifts it.
	var pitch := deg_to_rad(-14.0 if kind == SimState.Grind.FIVE_O else 14.0)
	if truck == 0.0:
		pitch = 0.0
	var axle := Vector3(-face * truck * size.x * AXLE_OFFSET, clearance + size.y * 0.34, 0)
	var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, pitch * face)
	# Sink to the underside of the hanger, keeping the locked axle on the rail.
	return Transform3D(turn, axle - turn * axle - Vector3.UP * (clearance + size.y * 0.18))


static func build(size: Vector3, design := 0) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_uv(Vector2.ZERO)
	var worn := ShaderMaterial.new()
	worn.shader = preload("res://assets/street/deck.gdshader")
	worn.set_shader_parameter("abrasion", preload("res://assets/street/concrete.jpg"))
	var art := BoardGraphics.sheet(design)
	if art != null:
		worn.set_shader_parameter("graphic", art)
	surface.set_material(worn)
	for side: float in [-1.0, 1.0]:
		_deck_half(surface, size, side, design)
		var axle := Vector3(side * size.x * AXLE_OFFSET, -size.y * 0.16, 0)
		_cylinder(surface, axle + Vector3.UP * size.y * 0.28, size.y * 0.19, size.z * 0.42, STEEL)
		_cylinder(surface, axle, size.y * 0.16, size.z * 0.85, STEEL)
		for edge: float in [-1.0, 1.0]:
			var wheel := axle + Vector3.BACK * edge * size.z * WHEEL_OFFSET
			_cylinder(surface, wheel, size.y * 0.34, size.z * 0.17, CREAM)
			_cylinder(surface, wheel, size.y * 0.14, size.z * 0.18, GRIP)
	return surface.commit()


static func _deck_half(st: SurfaceTool, size: Vector3, side: float, design: int) -> void:
	# Longitudinal stations (distance, half-width, kick height).
	var stations := [Vector3(0, 1, 0), Vector3(0.1, 1, 0), Vector3(0.59, 1, 0),
		Vector3(0.65, 1, 0), Vector3(0.73, 1, 0), Vector3(0.86, 0.92, 0.16),
		Vector3(0.95, 0.68, 0.27), Vector3(1, 0.34, 0.32)]
	var printed := BoardGraphics.sheet(design) != null
	var color := Color("#b53921") if design == BoardGraphics.CLASSIC else UiChrome.accent
	var ply := Vector3.DOWN * size.y * 0.24
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	for i in stations.size():
		var station: Vector3 = stations[i]
		var c := Vector3(side * station.x * 0.5, 0.5 + station.z, station.y * 0.5) * size
		var d := Vector3(c.x, c.y, -c.z)
		if i > 0:
			var grip := Color("#222124")
			if printed and i == 4 and side > 0:
				grip = BoardGraphics.STRIPES[design]
			elif design == BoardGraphics.MINT:
				grip = UiChrome.accent if i == 4 else Color("#271c51")
			_quad(st, a, b, d, c, grip)
			if printed:
				_print_panel(st, size, BoardGraphics.region(design), a + ply, b + ply, d + ply, c + ply)
			elif i == 2:
				var edge := b.lerp(d, 0.20)
				_quad(st, a + ply, b + ply, edge + ply, c + ply, Color("#e9c296") if design == 0 else Color("#ff2479"))
				_triangle(st, edge + ply, d + ply, c + ply, color)
			else:
				_quad(st, a + ply, b + ply, d + ply, c + ply, color)
			_quad(st, a, c, c + ply, a + ply, MAPLE)
			_quad(st, b, d, d + ply, b + ply, MAPLE)
		a = c
		b = d
	_quad(st, a, b, b + ply, a + ply, MAPLE)


## Project across the full length including the curved ends. UV zero is
## reserved for the unprinted grip, maple edges, trucks and wheels.
static func _print_panel(st: SurfaceTool, size: Vector3, rect: Rect2,
		a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_color(Color.WHITE)
	st.set_normal((c - a).cross(b - a).normalized())
	for point: Vector3 in [a, b, c, a, c, d]:
		var uv := Vector2(0.5 - point.z / size.z, 0.5 - point.x / size.x)
		st.set_uv(rect.position + uv * rect.size)
		st.add_vertex(point)
	st.set_uv(Vector2.ZERO)


static func _cylinder(st: SurfaceTool, center: Vector3, radius: float, width: float, color: Color) -> void:
	var front := center + Vector3.FORWARD * width * 0.5
	var back := center - Vector3.FORWARD * width * 0.5
	for i in 12:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / 12.0) * radius
		var b := Vector3.RIGHT.rotated(Vector3.BACK, TAU * (i + 1) / 12.0) * radius
		_quad(st, front + a, front + b, back + b, back + a, color)
		_triangle(st, front, front + b, front + a, color)
		_triangle(st, back, back + a, back + b, color)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_triangle(st, a, b, c, color)
	_triangle(st, a, c, d, color)


static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	st.set_color(color)
	st.set_normal((c - a).cross(b - a).normalized())
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func marker_rotation(skeleton: Skeleton3D, bone: int) -> Basis:
	var marker := skeleton.get_bone_global_pose(bone)
	var rest := skeleton.get_bone_global_rest(bone)
	return (marker * rest.affine_inverse()).basis.orthonormalized()
