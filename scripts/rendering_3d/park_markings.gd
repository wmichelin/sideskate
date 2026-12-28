class_name ParkMarkings
extends MeshInstance3D
## Paint follows compiled geometry. All markings share one visual-only mesh.

const GOLD := Color("#ffc660")
const MINT := Color("#6ee6ba")
const CHALK := Color("#dae3dd")

@onready var level: RampLevel = $"../../RampLevel"
var crossing_source: PipeSurface
var crossing_target: PipeSurface
var release_x: float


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
	if GameSession.practising:
		LessonMarkings.new().build(paint, model, GameSession.lesson_id)
		mesh = paint.commit()
		return
	var targets: Array = []
	var crossing_z := model.spawn_z
	if level.level_path == GameSession.AIR_OUT_LEVEL:
		targets = SurfaceQuery.new(model).copings_in_direction(
			model.spawn_x, crossing_z, model.spawn_height, 1.0, model.grid_w)
	crossing_source = model.pipes.get(targets[0].coping.pipe_id) if targets.size() >= 2 else null
	crossing_target = model.pipes.get(targets[1].coping.pipe_id) if targets.size() >= 2 else null
	if crossing_source != null:
		release_x = crossing_source.x_at_theta(crossing_z, 0.0) - 4.0 * model.cell_w
		_takeoff(paint, Vector3(release_x, crossing_z, model.spawn_height + 0.55), 2.5 * model.cell_h)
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
	var endless_rails: bool = model.wrap_x > 0 and not model.rails.is_empty() and not model.rails.values()[0].curb
	if model.plaza != null:
		for rail: RailSurface in model.rails.values():
			_plaza_approach(paint, model, rail)
	elif level.level_path in BridgeTrial.COURSES:
		var approach := BridgeTrial.new(model)
		var z := model.spawn_z
		for side in [-1.0, 1.0]:
			var a := Vector3(approach.edge - BridgeTrial.WINDOW, z + side * 39.0, 0.55)
			_strip(paint, a, a + Vector3(BridgeTrial.WINDOW, 0, 0), Vector3(0, 5, 0), GOLD)
			for i in 6:
				var start := a + Vector3(i * 45, side * 15, 0)
				_strip(paint, start, start + Vector3(21, side * 29, 0), Vector3(6, 0, 0), GOLD)
		_takeoff(paint, Vector3(approach.edge - 210, z, 0.6), 56)
		for rail: RailSurface in approach.rails:
			_takeoff(paint, Vector3(rail.x_max - 88, z, 0.6), 56)
			if rail == approach.rails[0] and approach.course == BridgeTrial.SPLIT:
				for side in [-1.0, 1.0]:
					var a := Vector3(rail.x_max - BridgeTrial.STREET_FAR, z + side * 40.0, 0.6)
					var gap := BridgeTrial.STREET_FAR - BridgeTrial.STREET_NEAR
					_strip(paint, a, a + Vector3(gap, 0, 0), Vector3(0, 7, 0), MINT)
	elif endless_rails:
		for rail: RailSurface in model.rails.values():
			_rail_approach(paint, model, rail)
	elif model.name in DailySpots.SPOTS:
		# Reuse the school's takeoff cue on raised rails. Curbs are ride-on.
		for rail: RailSurface in model.rails.values():
			if not rail.curb:
				var x := RailLine.takeoff_x(rail, model.cell_w)
				_takeoff(paint, Vector3(x, rail.z, rail.base_height + 0.55), SimTolerances.RAIL_SNAP_RADIUS)
	elif not model.practice_rail_id.is_empty():
		for rail: RailSurface in model.rails.values():
			_practice_paint(paint, model, rail)
	if model.pipes.is_empty() and model.practice_rail_id.is_empty() and not endless_rails \
			and (model.plaza == null or model.rails.is_empty()):
		mesh = null
	else:
		mesh = paint.commit()


func _plaza_approach(paint: SurfaceTool, model: ParkModel, rail: RailSurface) -> void:
	var axis := Vector3(rail.axis.x, rail.axis.y, 0)
	var side := Vector3(-rail.axis.y, rail.axis.x, 0)
	for end: float in [-1.0, 1.0]:
		var start := rail.at(0.0 if end < 0 else rail.span())
		start.z = rail.base_height + 0.7
		var out := axis * end
		for sign_side: float in [-1.0, 1.0]:
			var edge := start + side * sign_side * 25.0
			_strip(paint, edge - out * 60, edge, side * 2.7, CHALK)
			_strip(paint, edge, edge - side * sign_side * 11, out * 2.7, CHALK)
		if rail.curb:
			continue
		# Both approaches use the same takeoff distance. Marks outside
		# the flat would be hidden by the bank.
		var gate := start + out * (6.8 * model.cell_w)
		gate.z = 0.7
		if model.plaza.height_at(gate.x, gate.y) > 0.0:
			continue
		for offset: float in [0.0, 28.0]:
			var tip := gate + out * offset
			for s: float in [-1.0, 1.0]:
				_strip(paint, tip, tip + out * 18.0 + side * s * 36.0, out * 5.0, GOLD)


func _rail_approach(paint: SurfaceTool, model: ParkModel, rail: RailSurface) -> void:
	var cw := model.cell_w
	for direction in [-1.0, 1.0]:
		var start := rail.x_min if direction > 0 else rail.x_max
		var gate := Vector3(start - direction * 3.6 * cw, rail.z, rail.base_height + 0.55)
		_takeoff(paint, gate, SimTolerances.RAIL_SNAP_RADIUS, direction)
		for i in 11:
			for side in [-1, 1]:
				var dash := Vector3(start - direction * (i + 4.2) * cw,
						rail.z + side * SimTolerances.RAIL_SNAP_RADIUS, gate.z)
				_strip(paint, dash, dash - Vector3(direction * 0.56 * cw, 0, 0),
						Vector3(0, 2.3, 0), CHALK)


func _practice_paint(paint: SurfaceTool, model: ParkModel, rail: RailSurface) -> void:
	var height := rail.base_height + 0.55
	var cw := model.cell_w
	var cz := model.cell_h
	# Two colored pads let the depth lesson use the same lane spacing as the rails.
	if model.rails.size() > 1:
		var center := Vector3(model.spawn_x, rail.z, height)
		var color := MINT if rail.id == model.practice_rail_id else CHALK
		if is_equal_approx(rail.z, RailLine.depth_target(model)):
			color = GOLD
		for side in [-1.0, 1.0]:
			var corner := center + Vector3(side * .92 * cw, side * .72 * cz, 0)
			_strip(paint, corner, corner - Vector3(side * .7 * cw, 0, 0), Vector3(0, 2, 0), color)
			_strip(paint, corner, corner - Vector3(0, side * .54 * cz, 0), Vector3(2, 0, 0), color)
	# Two dashed lane edges lead into the takeoff stripe, then frame the runout.
	for offset in [-1.15, 1.15]:
		var z: float = rail.z + offset * cz
		var x := 4.0 * cw
		while x < model.width - 4.0 * cw:
			var color := MINT if x > rail.x_max else CHALK
			_strip(paint, Vector3(x, z, height), Vector3(x + 0.58 * cw, z, height),
					Vector3(0, 1.6, 0), color)
			x += 1.15 * cw
	var takeoff := RailLine.takeoff_x(rail, cw)
	_takeoff(paint, Vector3(takeoff, rail.z, height), cz)
	# A pair of open chevrons points down the safe runout.
	for i in 2:
		var x := rail.x_max + (2.5 + i * 0.75) * cw
		var tip := Vector3(x + 0.55 * cw, rail.z, height)
		for side in [-1.0, 1.0]:
			_strip(paint, Vector3(x, rail.z + side * cz * 0.75, height), tip,
					Vector3(3.0, 0, 0), MINT)


func _takeoff(paint: SurfaceTool, center: Vector3, half_lane: float, direction := 1.0) -> void:
	# High-contrast gate, with two arrows visible before the stripes reach the rider.
	var span := Vector3(0, half_lane, 0)
	for offset in [0.0, -11.0]:
		var line := center + Vector3(offset * direction, 0, 0)
		_strip(paint, line - span, line + span, Vector3(3.8, 0, 0), GOLD)
	for offset in [-82.0, -51.0]:
		var start := center + Vector3(offset * direction, 0, 0)
		for side in [-1.0, 1.0]:
			_strip(paint, start + Vector3(0, side * 27.0, 0), start + Vector3(17 * direction, 0, 0),
					Vector3(4, 0, 0), GOLD)


func _strip(paint: SurfaceTool, a: Vector3, b: Vector3, half_width: Vector3, color: Color) -> void:
	for point: Vector3 in [a - half_width, a + half_width, b + half_width,
			a - half_width, b + half_width, b - half_width]:
		paint.set_color(color)
		paint.add_vertex(WorldSpace.logical_to_world(point.x, point.y, point.z))
