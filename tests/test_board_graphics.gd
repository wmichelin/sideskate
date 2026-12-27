extends RefCounted

const SIZE := Vector3(0.87, 0.092, 0.223)


func cases() -> Array:
	return ["print_regions", "deck_surfaces"]


func run() -> bool:
	return print_regions() and deck_surfaces()


func print_regions() -> bool:
	var panels: Array[Rect2] = []
	var previous: Texture2D
	for design in BoardGraphics.NAMES.size():
		var sheet := BoardGraphics.sheet(design)
		if design in [BoardGraphics.CLASSIC, BoardGraphics.MINT]:
			if sheet != null:
				return false
			continue
		if sheet == null or sheet.get_width() < 1024 or sheet.get_width() != sheet.get_height():
			return false
		if sheet != previous:
			panels.clear()
		previous = sheet
		var rect := BoardGraphics.region(design)
		if rect.position.x <= 0 or rect.end.x >= 1 or rect.size.y != 1.0:
			return false
		for other in panels:
			if other.intersects(rect):
				return false
		panels.append(rect)
	return panels.size() == 4 and BoardGraphics.NAMES.size() == BoardGraphics.STRIPES.size()


func deck_surfaces() -> bool:
	var original := Skateboard.build(SIZE)
	for design in BoardGraphics.NAMES.size():
		var mesh := Skateboard.build(SIZE, design)
		if not mesh.get_aabb().is_equal_approx(original.get_aabb()):
			return false
		var arrays := mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var material := mesh.surface_get_material(0) as ShaderMaterial
		var sheet := BoardGraphics.sheet(design)
		if material.get_shader_parameter("graphic") != sheet or uvs.size() != points.size():
			return false
		var printed := 0
		for i in uvs.size():
			if uvs[i] == Vector2.ZERO:
				continue
			if sheet == null:
				return false
			var rect := BoardGraphics.region(design)
			var uv := (uvs[i] - rect.position) / rect.size
			# The nose is up, artwork is continuous across the center seam
			# and the bottom faces the camera in the title portrait.
			var p := points[i]
			if not uv.is_equal_approx(Vector2(0.5 - p.z / SIZE.z, 0.5 - p.x / SIZE.x)):
				return false
			printed += 1
		if printed != (0 if sheet == null else 2 * 7 * 6):
			return false
	return true
