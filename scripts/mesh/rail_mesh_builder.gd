class_name RailMeshBuilder
extends RefCounted
## Straight grind bars + vertical posts from LevelSpec.rails.


const _MeshPart := preload("res://scripts/mesh/mesh_part.gd")
const _WorldSpace := preload("res://scripts/world_space.gd")


static func build_parts(spec: LevelSpec) -> Array:
	var out: Array = []
	if spec == null:
		return out
	for item in spec.rails:
		out.append_array(parts_for(RailSurface.from_spec(item)))
	return out


static func _part(rail: RailSurface, role: String, top: float, base: float) -> MeshPart:
	return _MeshPart.make(role, rail.layer, {
		"zone": "rail", "layer": rail.layer, "face_role": role,
		"height": top, "base_height": base,
	})


## Extrude along local X, then rotate all faces about the same logical
## endpoint. World X is mirrored, so positive depth turns toward world +Z.
static func parts_for(rail: RailSurface) -> Array:
	var x0 := rail.x_min
	var x1 := x0 + rail.span()
	var z := rail.z
	var bottom := rail.bottom_height()
	var bar := _part(rail, "rail", rail.top_height, bottom)
	var parts := [bar]
	if rail.curb:
		append_curb(bar, x0, x1, z, rail.base_height)
	else:
		var thickness := rail.top_height - bottom
		var half_z := maxf(thickness * 0.5, 2.0)
		var post_half := maxf(thickness * 0.45, 1.5)
		_append_box(bar, x0, x1, z - half_z, z + half_z, bottom, rail.top_height)
		if bottom > rail.base_height + 0.5:
			for x in [x0 + post_half, x1 - post_half]:
				var post := _part(rail, "rail_post", bottom, rail.base_height)
				_append_box(post, x - post_half, x + post_half, z - post_half, z + post_half, rail.base_height, bottom)
				parts.append(post)
	if rail.depth_span != 0.0:
		var origin := _WorldSpace.logical_to_world(x0, z, 0.0)
		var basis := Basis(Vector3.UP, rail.axis.angle())
		for part in parts:
			part.faces = Transform3D(basis, origin - basis * origin) * part.faces
	return parts


## Extrude the chamfered profile of a painted concrete parking stop.
static func append_curb(part: MeshPart, x0: float, x1: float, z: float, base: float) -> void:
	const W := RailSurface.CURB_HALF_WIDTH
	const H := RailSurface.CURB_HEIGHT
	const PROFILE := [Vector2(-W, 0), Vector2(-W, H - 4), Vector2(3 - W, H),
			Vector2(W - 3, H), Vector2(W, H - 4), Vector2(W, 0)]
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for point in PROFILE:
		left.append(_WorldSpace.logical_to_world(x0, z + point.x, base + point.y))
		right.append(_WorldSpace.logical_to_world(x1, z + point.x, base + point.y))
	for i in PROFILE.size():
		var j := (i + 1) % PROFILE.size()
		part.append_quad(left[i], left[j], right[j], right[i])
		if i > 0 and j != 0:
			part.append_tri(left[0], left[i], left[j])
			part.append_tri(right[0], right[j], right[i])


static func _append_box(
	part,
	x0: float,
	x1: float,
	z0: float,
	z1: float,
	h0: float,
	h1: float,
) -> void:
	var a := _WorldSpace.logical_to_world(x0, z0, h0)
	var b := _WorldSpace.logical_to_world(x1, z0, h0)
	var c := _WorldSpace.logical_to_world(x1, z1, h0)
	var d := _WorldSpace.logical_to_world(x0, z1, h0)
	var e := _WorldSpace.logical_to_world(x0, z0, h1)
	var f := _WorldSpace.logical_to_world(x1, z0, h1)
	var g := _WorldSpace.logical_to_world(x1, z1, h1)
	var h := _WorldSpace.logical_to_world(x0, z1, h1)
	part.append_quad(a, b, c, d) ## bottom
	part.append_quad(e, h, g, f) ## top
	part.append_quad(a, e, f, b) ## -Z
	part.append_quad(d, c, g, h) ## +Z
	part.append_quad(a, d, h, e) ## -X
	part.append_quad(b, f, g, c) ## +X
