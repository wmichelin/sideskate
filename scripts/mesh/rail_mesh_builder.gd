class_name RailMeshBuilder
extends RefCounted
## Along-X grind bars + vertical posts from LevelSpec.rails.


const _MeshPart := preload("res://scripts/mesh/mesh_part.gd")
const _WorldSpace := preload("res://scripts/world_space.gd")


static func build_parts(spec: LevelSpec) -> Array:
	var out: Array = []
	if spec == null:
		return out
	var thickness := maxf(SimTolerances.RAIL_THICKNESS, 1.0)
	var half_z := maxf(thickness * 0.5, 2.0)
	var post_half := maxf(thickness * 0.45, 1.5)
	for rail in spec.rails:
		var x0 := float(rail.get("x_min", 0.0))
		var x1 := float(rail.get("x_max", 0.0))
		var z := float(rail.get("z", 0.0))
		var base := float(rail.get("base_height", 0.0))
		var curb: bool = rail.get("curb", false)
		var top := base + (RailSurface.CURB_HEIGHT if curb else SimTolerances.RAIL_OFFSET)
		var bottom := base if curb else top - thickness
		var layer := int(rail.get("layer", 0))
		var bar = _MeshPart.make(
			"rail",
			layer,
			{
				"zone": "rail",
				"layer": layer,
				"face_role": "rail",
				"height": top,
				"base_height": bottom,
			},
		)
		if curb:
			append_curb(bar, x0, x1, z, base)
			out.append(bar)
			continue
		_append_box(bar, x0, x1, z - half_z, z + half_z, bottom, top)
		if not bar.is_empty():
			out.append(bar)
		# End posts from floor up to the underside of the bar.
		if bottom > base + 0.5:
			for px in [x0 + post_half, x1 - post_half]:
				var post = _MeshPart.make(
					"rail_post",
					layer,
					{
						"zone": "rail",
						"layer": layer,
						"face_role": "rail_post",
						"height": bottom,
						"base_height": base,
					},
				)
				_append_box(
					post,
					px - post_half,
					px + post_half,
					z - post_half,
					z + post_half,
					base,
					bottom,
				)
				if not post.is_empty():
					out.append(post)
	return out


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
			part.append_tri(left[0], left[j], left[i])
			part.append_tri(right[0], right[i], right[j])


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
