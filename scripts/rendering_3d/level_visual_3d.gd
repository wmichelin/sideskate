class_name LevelVisual3D
extends Node3D
## Builds opaque ArrayMeshes from shared MeshPart geometry on `rebuilt`.
## One MeshInstance per MeshPart — frustum cull drops off-screen spine bays.
## Do not merge park-wide: wide AABB forces drawing the whole farm.


const PARK := preload("res://assets/shaders/park.gdshader")
const TURNTABLE := preload("res://assets/shaders/turntable.gdshader")
# Material key → pigment and shader surface type.
const FINISHES := {
	"floor": ["#8795b2", 0],
	"pipe_ride": ["#36b7b7", 1],
	"ramp_ride": ["#ec8560", 1],
	"deck": ["#e3af79", 2],
	"deck_wall": ["#384366", 3],
	"pipe_wall": ["#2a3559", 3],
	"rim_wall": ["#51e1cd", 6],
	"rim_quarter": ["#ff624d", 7],
	"rim_edge": ["#443266", 8],
	"ramp_wall": ["#40436c", 3],
	"lava": ["#fa301a", 4],
	"curb": ["#ffb931", 5],
	"rail": ["#79faff", 5],
	"rail_post": ["#394361", 5],
}
# The shader uses these indices for surface paint in world space.
const PLACES := [ParkGoals.YARD, ParkGoals.MALL, ParkGoals.PARK, ParkGoals.MEXICO, ParkGoals.NYC, ParkGoals.ALLEY]
const PIGMENTS := {
	ParkGoals.TURNTABLE: {"rail": "#75faff", "rail_post": "#1b2246", "curb": "#ffc247"},
	ParkGoals.YARD: {"floor": "#3176a0", "pipe_ride": "#5373bd", "deck": "#ef9c5d", "ramp_ride": "#ef7669"},
	ParkGoals.MALL: {"floor": "#8588b6", "pipe_ride": "#ed5ba6", "ramp_ride": "#29abae", "deck_wall": "#9065af", "ramp_wall": "#62538d", "deck": "#d791ca", "rail": "#ff61d8"},
	ParkGoals.PARK: {"floor": "#55c8c4", "pipe_ride": "#48bbbf", "deck": "#ffbe65"},
	ParkGoals.MEXICO: {"floor": "#e29865", "pipe_ride": "#159cab", "ramp_ride": "#f45569", "deck": "#ffce68"},
	ParkGoals.NYC: {"floor": "#4c5577", "pipe_ride": "#5863ad", "ramp_ride": "#ce495e", "rail": "#a6fdff"},
	ParkGoals.ALLEY: {"floor": "#806fa9"},
}

@export var level_path: NodePath = NodePath("../../RampLevel")

var _level: RampLevel
var _mesh_root: Node3D
## Only compiled triangles belong in Meshes. The quay and intermediate posts are decorative.
var _scenery := Node3D.new()
var _fence := MeshInstance3D.new()
var _near_fence: MeshInstance3D
var _lava_time := 0.0
var mesh_count: int = 0
var last_aabb: AABB = AABB()
var source_model: ParkModel
var _place: String
var _pigments: Dictionary
var _materials: Dictionary[String, ShaderMaterial] = {}
var _pipe_meshes: Dictionary[String, Array] = {}
var _ridden_pipe := ""
@onready var _rider := get_node_or_null("../PlayerVisual") as Node3D


func _ready() -> void:
	process_priority = 5
	var player := get_node_or_null("../../Player")
	if player != null:
		player.completed_tick.connect(_update_pipe_visibility)
	_mesh_root = Node3D.new()
	_mesh_root.name = "Meshes"
	add_child(_mesh_root)
	_scenery.name = "Scenery"
	add_child(_scenery)
	_fence.name = "BackdropFence"
	_fence.mesh = QuadMesh.new()
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://assets/shaders/boundary.gdshader")
	_fence.material_override = finish
	_fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fence)
	_level = get_node_or_null(level_path) as RampLevel
	if _level != null:
		if not _level.rebuilt.is_connected(_on_rebuilt):
			_level.rebuilt.connect(_on_rebuilt)
		if _level.spec != null:
			rebuild()


func _on_rebuilt() -> void:
	rebuild()


func rebuild() -> void:
	if _level == null:
		_level = get_node_or_null(level_path) as RampLevel
	if _level == null or _level.spec == null:
		return
	_clear_meshes()
	mesh_count = 0
	last_aabb = AABB()
	source_model = _level.model
	_materials.clear()
	_pipe_meshes.clear()
	_ridden_pipe = ""
	var style := DailySpots.style_for(source_model.name)
	_place = ParkGoals.TURNTABLE if source_model.plaza != null else style.get("venue", source_model.name)
	if GameSession.practising and GameSession.lesson_id in [SkateLesson.GRAB, SkateLesson.SPIN,
			SkateLesson.SWITCH_FLIP, SkateLesson.FLIP_GRAB]:
		_place = ParkGoals.NYC
	_pigments = style.get("paint", PIGMENTS.get(_place, {}))
	if GameSession.practising and GameSession.lesson_id in [SkateLesson.MANUAL, SkateLesson.NOSE,
			SkateLesson.PIVOT, SkateLesson.LINK]:
		_pigments = {"floor": "#56577c", "deck": "#d17fa4", "deck_wall": "#814880"}
	_fence.visible = source_model.plaza == null and source_model.wrap_x == 0.0 and _place not in [ParkGoals.MALL, ParkGoals.MEXICO, ParkGoals.PARK]
	var fence := _fence.mesh as QuadMesh
	fence.size = Vector2(WorldSpace.logic_to_meters(source_model.width), 0.88)
	fence.subdivide_width = maxi(0, ceili(source_model.grid_w / float(CompiledParkMeshBuilder.SLAB_CELLS)) - 1)
	_fence.position = WorldSpace.logical_to_world(source_model.width * 0.5, source_model.depth + 1.0, 41.0)
	if (GameSession.can_change_view or GameSession.practising) and _fence.visible:
		if _near_fence == null:
			_near_fence = MeshInstance3D.new()
			_near_fence.name = "NearFence"
			_near_fence.mesh = fence
			_near_fence.material_override = _fence.material_override
			_near_fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_near_fence)
		_near_fence.position = WorldSpace.logical_to_world(source_model.width * 0.5, -1.0, 41.0)
		_near_fence.hide()
	if source_model.plaza != null:
		_scenery.add_child(TurntableScenery.new().build(source_model.plaza))
	else:
		_build_quay()
	set_meta("sim_model_hash", source_model.model_hash)
	var first_post := {}
	var parts: Array = _level.geometry_parts
	for part in parts:
		if part == null or not part.has_method("is_empty") or part.is_empty():
			continue
		var mesh: ArrayMesh = part.to_array_mesh()
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "%s_L%s" % [str(part.material_key), str(part.layer)]
		mi.mesh = mesh
		mi.set_meta("mesh_part_meta", part.meta.duplicate(true))
		var finish := str(part.material_key)
		if finish == "rail" and source_model.rails[part.meta.surface_id].curb:
			finish = "curb"
		mi.material_override = _material_for(finish)
		if finish in ["pipe_ride", "pipe_wall"]:
			var owner: String = part.meta.surface_id
			if source_model.walls.has(owner):
				owner = source_model.walls[owner].source_pipe_id
			_pipe_meshes.get_or_add(owner, []).append(mi)
		# Shadows over a 100m park are pure fill cost; analytical play needs none.
		if (source_model.wrap_x > 0 and part.material_key == "deck_wall") or part.material_key not in ["rail", "rail_post", "ramp_wall", "deck_wall"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh_root.add_child(mi)
		mesh_count += 1
		var ab: AABB = mesh.get_aabb()
		if part.material_key == "rail_post":
			# Extra supports are visual copies between the two compiled end posts.
			var id: String = part.meta.surface_id
			if first_post.has(id):
				var span: Vector3 = first_post[id] - ab.get_center()
				var bays := ceili(span.length() / 1.55)
				for i in range(1, bays):
					var support := mi.duplicate() as MeshInstance3D
					support.position = span * (float(i) / bays)
					_scenery.add_child(support)
			else:
				first_post[id] = ab.get_center()
		if last_aabb.size == Vector3.ZERO:
			last_aabb = ab
		else:
			last_aabb = last_aabb.merge(ab)


# High airs reveal the sides of the park. Give the slab a solid edge
# below the riding surface, without adding any collision or playable area.
func _build_quay() -> void:
	var width := WorldSpace.logic_to_meters(source_model.width)
	var depth := WorldSpace.logic_to_meters(source_model.depth)
	var base := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width, 1.25, depth)
	base.name = "Quay"
	base.mesh = box
	base.position = Vector3(-width * 0.5, -0.627, depth * 0.5)
	base.material_override = _material_for("deck_wall")
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scenery.add_child(base)


func _clear_meshes() -> void:
	if _mesh_root == null:
		return
	for child in _mesh_root.get_children() + _scenery.get_children():
		child.queue_free()


func _material_for(key: String) -> ShaderMaterial:
	if source_model.name == ParkGoals.HALFPIPE and key == "floor":
		key = "deck"
	if not _materials.has(key):
		var mat := ShaderMaterial.new()
		var turntable := _place == ParkGoals.TURNTABLE and source_model.plaza != null
		mat.shader = TURNTABLE if turntable else PARK
		if not turntable:
			mat.set_shader_parameter("place", PLACES.find(_place))
		elif key in ["rim_quarter", "rim_edge"]:
			var bowl := source_model.plaza
			var base := bowl.quarter_point(PlazaBowl.TOE).y
			mat.set_shader_parameter("wall_base", WorldSpace.logic_to_meters(base))
			mat.set_shader_parameter("wall_height", WorldSpace.logic_to_meters(bowl.quarter_point(PlazaBowl.LIP).y - base))
		elif key == "rim_wall":
			mat.set_shader_parameter("wall_base", WorldSpace.logic_to_meters(source_model.plaza.wall_base()))
			mat.set_shader_parameter("wall_height", WorldSpace.logic_to_meters(PlazaBowl.WALL_HEIGHT))
		elif key == "floor":
			var bowl := source_model.plaza
			var circles := PackedVector3Array()
			for hip in bowl.hips:
				circles.append((hip - Vector3(bowl.center.x, bowl.center.y, 0)) / WorldSpace.LOGIC_PER_METER)
			mat.set_shader_parameter("platters", circles)
			mat.set_shader_parameter("bank_width", WorldSpace.logic_to_meters(bowl.bank_width))
		mat.set_shader_parameter("mid_lane", WorldSpace.logic_to_meters(source_model.depth) * 0.5)
		if source_model.wrap_x > 0.0:
			mat.set_shader_parameter("period", WorldSpace.logic_to_meters(source_model.wrap_x))
		var finish: Array = FINISHES[key]
		mat.set_shader_parameter("paving", preload("res://assets/street/concrete.jpg"))
		mat.set_shader_parameter("tint", Color(_pigments.get(key, finish[0])))
		mat.set_shader_parameter("surface", finish[1])
		_materials[key] = mat
	return _materials[key]


# The curved face, back and endcaps share a pipe. They can overlap the
# camera ray even while the rider is on top. Other pipes must still fade.
func _update_pipe_visibility(state: SimState, _popped: bool) -> void:
	var owner := state.surface_id if state.is_grounded() else ""
	if state.is_hanging() and source_model.edges.has(state.hang_edge_id):
		owner = source_model.edges[state.hang_edge_id].from_surface_id
	if source_model.walls.has(owner):
		owner = source_model.walls[owner].source_pipe_id
	if state.falling or not _pipe_meshes.has(owner):
		owner = ""
	if owner == _ridden_pipe:
		return
	for mesh: MeshInstance3D in _pipe_meshes.get(_ridden_pipe, []):
		mesh.set_instance_shader_parameter(&"supporting_rider", false)
	for mesh: MeshInstance3D in _pipe_meshes.get(owner, []):
		mesh.set_instance_shader_parameter(&"supporting_rider", true)
	_ridden_pipe = owner


func _process(delta: float) -> void:
	if _near_fence != null:
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			# Open the fence nearest the lens during an outside turn.
			_near_fence.visible = GameSession.rear_view and camera.global_position.z > 0.0
			_fence.visible = not GameSession.rear_view or camera.global_position.z < _fence.position.z
	if _materials.has("lava"):
		_lava_time += delta
		_materials["lava"].set_shader_parameter("lava_time", _lava_time)
	if _rider != null:
		for material: ShaderMaterial in _materials.values():
			material.set_shader_parameter("rider", _rider.global_position)
			if GameSession.can_change_view or GameSession.practising:
				material.set_shader_parameter("rear_view", GameSession.rear_view)
