class_name ParkMarkings
extends MeshInstance3D
## Paint follows compiled geometry. All markings share one visual-only mesh.

const GOLD := Color("#ffc660")
const MINT := Color("#6ee6ba")
const CHALK := Color("#dae3dd")

@onready var level: RampLevel = $"../../RampLevel"
var crossing_target: PipeSurface


func _ready() -> void:
	level.rebuilt.connect(_rebuild)
	if level.model != null:
		_rebuild()


func _rebuild() -> void:
	var model := level.model
	var paint := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.set_material(material)
	var targets: Array = []
	if level.level_path == "res://levels/offset_demo.ssk":
		targets = SurfaceQuery.new(model).copings_in_direction(
			model.spawn_x, model.spawn_z, model.spawn_height, 1.0, model.grid_w)
	crossing_target = model.pipes.get(targets[1].coping.pipe_id) if targets.size() >= 2 else null
	for id in model.all_pipe_ids():
		var pipe: PipeSurface = model.pipes[id]
		var color := CHALK.darkened(0.24)
		for index in mini(2, targets.size()):
			if targets[index].coping_id == pipe.coping_id:
				color = GOLD if index == 0 else MINT
		var depths := [pipe.z_min]
		for sample in pipe.samples:
			if sample.z > pipe.z_min and sample.z < pipe.z_max:
				depths.append(sample.z)
		depths.append(pipe.z_max)
		for i in range(1, depths.size()):
			var a := Vector3(pipe.coping_x_at(depths[i - 1]), depths[i - 1],
				pipe.height_at_theta(depths[i - 1], PI * 0.5) + 0.6)
			var b := Vector3(pipe.coping_x_at(depths[i]), depths[i],
				pipe.height_at_theta(depths[i], PI * 0.5) + 0.6)
			_strip(paint, a, b, Vector3(2.2, 0, 0), color)
	if not model.wall_return_wall_id.is_empty():
		_wall_return_paint(paint, model)
	if not model.practice_rail_id.is_empty():
		_practice_paint(paint, model, model.rails[model.practice_rail_id])
	if model.pipes.is_empty() and model.practice_rail_id.is_empty():
		mesh = null
	else:
		mesh = paint.commit()


func _practice_paint(paint: SurfaceTool, model: ParkModel, rail: RailSurface) -> void:
	var height := rail.base_height + 0.55
	var cw := model.cell_w
	var cz := model.cell_h
	# Two dashed lane edges lead into the takeoff stripe, then frame the runout.
	for offset in [-1.15, 1.15]:
		var z: float = rail.z + offset * cz
		var x := model.spawn_x - cw
		while x < rail.x_max + 8.0 * cw:
			var color := MINT if x > rail.x_max else CHALK
			_strip(paint, Vector3(x, z, height), Vector3(x + 0.58 * cw, z, height),
					Vector3(0, 1.6, 0), color)
			x += 1.15 * cw
	var takeoff := RailLine.takeoff_x(rail, cw)
	for x: float in [takeoff - 8.0, takeoff]:
		_strip(paint, Vector3(x, rail.z - cz, height), Vector3(x, rail.z + cz, height),
				Vector3(2.4, 0, 0), GOLD)
	# A pair of open chevrons points down the safe runout.
	for i in 2:
		var x := rail.x_max + (2.5 + i * 0.75) * cw
		var tip := Vector3(x + 0.55 * cw, rail.z, height)
		for side in [-1.0, 1.0]:
			_strip(paint, Vector3(x, rail.z + side * cz * 0.75, height), tip,
					Vector3(3.0, 0, 0), MINT)


func _strip(paint: SurfaceTool, a: Vector3, b: Vector3, half_width: Vector3, color: Color) -> void:
	for point: Vector3 in [a - half_width, a + half_width, b + half_width,
			a - half_width, b + half_width, b - half_width]:
		paint.set_color(color)
		paint.add_vertex(WorldSpace.logical_to_world(point.x, point.y, point.z))

func _wall_return_paint(paint: SurfaceTool, model: ParkModel) -> void:
	var line := WallReturnLine.new(model)
	var pipe := line.pipe
	var wall := line.wall
	var sign_x := pipe.outward_sign()
	var cw := model.cell_w
	var cz := model.cell_h
	var middle := (wall.z_min + wall.z_max) * 0.5
	var start := Vector2(model.spawn_x, model.spawn_z)
	var exit := (Vector2(pipe.x_at_theta(middle, 0.0), middle) - start).sign().normalized()
	for step in [1.0, 2.4, 3.8]:
		_floor_arrow(paint, start + exit * cw * step, exit, model.spawn_height, cw, GOLD)
	var foot := pipe.x_at_theta(middle, 0.0)
	var base := pipe.height_at_theta(middle, 0.0)
	for step in [1.2, 3.5, 5.8, 8.1]:
		_floor_arrow(paint, Vector2(foot - sign_x * step * cw, middle + 0.65 * cz),
				Vector2(sign_x, 0), base, cw, GOLD)
	for step in [0.0, 1.15]:
		_floor_arrow(paint, Vector2(line.finish_x(middle) + sign_x * step * cw, middle - 0.85 * cz),
				Vector2(-sign_x, 0), base, cw, MINT)
	# The finish on the floor spans the lane so either approach depth can cross it.
	for row in range(ceili(wall.z_min / cz), floori(wall.z_max / cz)):
		var z := (row + 0.15) * cz
		_strip(paint, Vector3(line.finish_x(z), z, base + 0.7),
				Vector3(line.finish_x(z), z + 0.6 * cz, base + 0.7), Vector3(2.5, 0, 0), MINT)
	# Two bands follow the curved approach and continue up the actual vertical face.
	for depth in [-2.0, 2.0]:
		var z: float = middle + depth * cz
		var previous := Vector3(foot, z, base + 0.8)
		for i in range(1, 25):
			var theta := PI * 0.5 * i / 24.0
			var point := Vector3(pipe.x_at_theta(z, theta) - sign_x * sin(theta) * 0.8,
					z, pipe.height_at_theta(z, theta) + cos(theta) * 0.8)
			_strip(paint, previous, point, Vector3(0, 3.2, 0), GOLD)
			previous = point
		var top := wall.position_at(z, 1.0) - Vector3(sign_x * 0.8, 0, 0)
		_strip(paint, previous, top, Vector3(0, 3.2, 0), GOLD)
	var lip_a := wall.position_at(wall.z_min, 1.0) + Vector3(0, 0, 0.8)
	var lip_b := wall.position_at(wall.z_max, 1.0) + Vector3(0, 0, 0.8)
	_strip(paint, lip_a, lip_b, Vector3(3.2, 0, 0), GOLD)


func _floor_arrow(paint: SurfaceTool, center: Vector2, direction: Vector2,
		height: float, size: float, color: Color) -> void:
	var across := direction.orthogonal()
	var tip := center + direction * size * 0.34
	for side in [-1.0, 1.0]:
		var tail: Vector2 = center + (across * side * 0.46 - direction * 0.32) * size
		var width := (tip - tail).normalized().orthogonal() * 3.0
		_strip(paint, Vector3(tail.x, tail.y, height + 0.7), Vector3(tip.x, tip.y, height + 0.7),
				Vector3(width.x, width.y, 0), color)
