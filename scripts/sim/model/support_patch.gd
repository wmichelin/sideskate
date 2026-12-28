class_name SupportPatch
extends RefCounted
## Flat support (floor / deck / lava) compiled from IDL.


var id: String = ""
var kind: int = 0 ## SimKinds.SurfaceKind
var plaza: PlazaBowl
var height: float = 0.0
var base_height: float = 0.0
var poly: PackedVector2Array = PackedVector2Array() ## (x, z) vertices
## Interior boundaries excluded from this support and its solid volume.
var holes: Array[PackedVector2Array] = []
var x_min: float = 0.0
var x_max: float = 0.0
var z_min: float = 0.0
var z_max: float = 0.0
var lethal: bool = false
## Derived from the coping spans. Each matching endcap extends one exposed side.
var wallride_ends: Array = []


func contains_xz(x: float, z: float) -> bool:
	if plaza != null:
		return Vector2(x, z).distance_to(plaza.center) <= plaza.radius
	if x < x_min - 0.001 or x > x_max + 0.001:
		return false
	if z < z_min - 0.001 or z > z_max + 0.001:
		return false
	for hole in holes:
		if Geometry2D.is_point_in_polygon(Vector2(x, z), hole):
			return false
	if _point_in_poly(x, z):
		return true
	# Even-odd ray cast treats the max-X vertical edge as outside. Hang lock X
	# for a right-edge coping is exactly x_max — must still count as on-pad so
	# air-out depth transfer can land floor/lava instead of falling through.
	var cx := (x_min + x_max) * 0.5
	var cz := (z_min + z_max) * 0.5
	var ix := x + clampf(cx - x, -0.05, 0.05)
	var iz := z + clampf(cz - z, -0.05, 0.05)
	if absf(ix - x) < 0.0001 and absf(iz - z) < 0.0001:
		return false
	return _point_in_poly(ix, iz)


func has_side(x: float, depth: float, side: float) -> bool:
	return contains_xz(x, depth + side) and not contains_xz(x, depth - side)


## Top of this continuous vertical face, including the taper under a connected slope.
func wallride_top(x: float, depth: float, side: float) -> float:
	if has_side(x, depth, side):
		return height
	for cap in wallride_ends:
		if cap.side != side or absf(cap.depth - depth) > 0.001:
			continue
		var theta: float = cap.slope.theta_from_xz(x, depth)
		if not is_nan(theta):
			return cap.slope.height_at_theta(depth, theta)
	return NAN


func height_at(x: float, z: float) -> float:
	return plaza.height_at(x, z) if plaza != null else height


func project(x: float, z: float, h: float) -> Dictionary:
	var on := contains_xz(x, z)
	var s := plaza.sample(Vector2(x, z)) if plaza != null else Vector3(0, 0, height)
	return {
		"ok": on,
		"point": Vector3(x, z, s.z) if on else Vector3(x, z, h),
		"normal": Vector3(-s.x, -s.y, 1).normalized(),
		"tangent_x": Vector3(1, 0, s.x).normalized(),
		"tangent_z": Vector3(0, 1, s.y).normalized(),
		"u": clampf((x - x_min) / maxf(x_max - x_min, 0.001), 0.0, 1.0),
		"v": clampf((z - z_min) / maxf(z_max - z_min, 0.001), 0.0, 1.0),
		"separation": h - s.z,
		"surface_id": id,
	}


## World point as Vector3(logical_x, logical_z, height).
func world_normal() -> Vector3:
	return Vector3(0, 0, 1)


func _point_in_poly(x: float, z: float) -> bool:
	return Geometry2D.is_point_in_polygon(Vector2(x, z), poly)
