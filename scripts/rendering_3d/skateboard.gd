class_name Skateboard
extends RefCounted
## Model space is centered on the crash box. +X is the red nose, the grip
## plane is at half height and the axles sit directly under the stance.

const AXLE_OFFSET := 0.26
const WHEEL_OFFSET := 0.36
const NOSE := Color("#ff463c")
const TAIL := Color("#356fff")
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


static func build(size: Vector3) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.65
	if GameSession.street:
		var worn := ShaderMaterial.new()
		worn.shader = load("res://assets/street/deck.gdshader")
		worn.set_shader_parameter("abrasion", load("res://assets/street/concrete.jpg"))
		surface.set_material(worn)
	else:
		surface.set_material(material)
	for side: float in [-1.0, 1.0]:
		_deck_half(surface, size, side)
		var axle := Vector3(side * size.x * AXLE_OFFSET, -size.y * 0.16, 0)
		_cylinder(surface, axle + Vector3.UP * size.y * 0.28, size.y * 0.19, size.z * 0.42, STEEL)
		_cylinder(surface, axle, size.y * 0.16, size.z * 0.85, STEEL)
		for edge: float in [-1.0, 1.0]:
			var wheel := axle + Vector3.BACK * edge * size.z * WHEEL_OFFSET
			_cylinder(surface, wheel, size.y * 0.34, size.z * 0.17, CREAM)
			_cylinder(surface, wheel, size.y * 0.14, size.z * 0.18, GRIP)
	return surface.commit()


static func _deck_half(st: SurfaceTool, size: Vector3, side: float) -> void:
	# Longitudinal stations (distance, half-width, kick height).
	var stations := [Vector3(0, 1, 0), Vector3(0.1, 1, 0), Vector3(0.59, 1, 0),
		Vector3(0.65, 1, 0), Vector3(0.73, 1, 0), Vector3(0.86, 0.92, 0.16),
		Vector3(0.95, 0.68, 0.27), Vector3(1, 0.34, 0.32)]
	var color := NOSE if side > 0 else TAIL
	if GameSession.street:
		color = Color("#b53921")
	var ply := Vector3.DOWN * size.y * 0.24
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	for i in stations.size():
		var station: Vector3 = stations[i]
		var c := Vector3(side * station.x * 0.5, 0.5 + station.z, station.y * 0.5) * size
		var d := Vector3(c.x, c.y, -c.z)
		if i > 0:
			var grip := (CREAM if i == 3 else GRIP) if i <= 4 else color
			if GameSession.street:
				grip = Color("#222124")
			_quad(st, a, b, d, c, grip)
			if GameSession.street and i == 2:
				var edge := b.lerp(d, 0.20)
				_quad(st, a + ply, b + ply, edge + ply, c + ply, Color("#e9c296"))
				_triangle(st, edge + ply, d + ply, c + ply, color)
			else:
				_quad(st, a + ply, b + ply, d + ply, c + ply, CREAM if i in [1, 3] and not GameSession.street else color)
			_quad(st, a, c, c + ply, a + ply, MAPLE)
			_quad(st, b, d, d + ply, b + ply, MAPLE)
		a = c
		b = d
	_quad(st, a, b, b + ply, a + ply, MAPLE)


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
