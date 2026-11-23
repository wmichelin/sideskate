class_name LogicalPosePresenter3D
extends Node3D
## Drives the rider and board from LogicalPose / PseudoDepthBody.
## Simulation stays on physics ticks; visible pose interpolates on render frames.
## Fall: presentation RigidBodies bounded by sim support/impact planes.

const SkaterRagdoll := preload("res://scripts/rendering_3d/skater_ragdoll.gd")
const CollisionLayersScript := preload("res://scripts/physics/collision_layers.gd")

@export var depth_path: NodePath = NodePath("../Player/PseudoDepthBody")
@export var player_path: NodePath = NodePath("../Player")
## Capsule bounds in meters. Root origin is the feet / ground contact.
@export var body_size: Vector3 = Vector3(0.18, 0.40, 0.14)
@export var board_size: Vector3 = Vector3(0.40, 0.05, 0.14)
## Keep the board bottom this far above the feet/support plane (avoids floor Z-fight).
@export_range(0.0, 0.05, 0.001) var board_clearance: float = 0.012
## Optional skinned skater (GLB). When set, replaces the orange capsule while riding.
@export var skater_mesh: PackedScene
@export_group("Skater Look")
## Authored standing height of `skater_mesh` in meters (bind/export scale).
@export_range(0.1, 3.0, 0.01) var skater_height_m: float = 1.7
## Visual scale (1 = ~0.55 m on the board). Crash joints follow the scaled skeleton.
@export_range(0.25, 3.0, 0.01) var skater_scale: float = 1.0
## Extra yaw so mesh forward matches board nose (+X).
@export_range(-PI, PI, 0.01) var skater_yaw_offset: float = -PI * 0.5

const _SKATER_BASE_DISPLAY_HEIGHT_M := 0.55

var _body: MeshInstance3D
var _facing_mark: MeshInstance3D
var _board: Node3D
var _skater: Node3D
var _skater_anim: AnimationPlayer
var _skater_animator: SkaterAnimationController
var _skater_skeleton: Skeleton3D
var _board_pose_bone: int = -1
var _supports_ragdoll := false
var _ragdoll: SkaterRagdoll
var _skater_on_fall: bool = false
var _rider_fall: FallBoxConstraint
var _board_fall: FallBoxConstraint
var _depth: PseudoDepthBody
var _player: Node
var _was_falling: bool = false
var _body_mat: StandardMaterial3D
var _board_fall_mat: StandardMaterial3D


func _ready() -> void:
	# Observe Player after it has published the completed physics tick.
	process_physics_priority = 10
	_build_meshes()
	_resolve_refs()
	call_deferred("_reparent_fall_bodies")


func _reparent_fall_bodies() -> void:
	if not is_inside_tree():
		return
	var world := get_parent()
	if world == null:
		return
	for body in _fall_bodies():
		if body.get_parent() != self:
			continue
		var keep: Transform3D = body.global_transform
		remove_child(body)
		world.add_child(body)
		body.global_transform = keep


func _fall_bodies() -> Array:
	var bodies: Array = []
	if _rider_fall != null:
		bodies.append(_rider_fall)
	if _board_fall != null:
		bodies.append(_board_fall)
	return bodies


func _build_meshes() -> void:
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(1.0, 0.45, 0.08, 1.0)

	_body = MeshInstance3D.new()
	_body.name = "SkaterBody"
	_body.mesh = _make_rider_mesh(body_size)
	# Stand on the board top (board floats board_clearance above support).
	_body.position = Vector3(0.0, board_clearance + board_size.y + body_size.y * 0.5, 0.0)
	_body.material_override = _body_mat
	add_child(_body)

	# Small triangle on the body +X side; body scale flip maps that to facing.
	_facing_mark = MeshInstance3D.new()
	_facing_mark.name = "FacingMark"
	_facing_mark.mesh = _make_facing_triangle(0.07, 0.09, 0.04)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.98, 0.85, 0.2, 1.0)
	fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_facing_mark.material_override = fmat
	_facing_mark.position = Vector3(minf(body_size.x, body_size.z) * 0.5 + 0.01, 0.0, 0.0)
	_body.add_child(_facing_mark)

	_mount_skater_mesh()

	_board = Node3D.new()
	_board.name = "Board"
	# Board bottom stays board_clearance above the feet/support plane.
	_board.position = Vector3(0.0, board_clearance + board_size.y * 0.5, 0.0)
	add_child(_board)

	var board_half_size := Vector3(board_size.x * 0.5, board_size.y, board_size.z)
	var nose := MeshInstance3D.new()
	nose.name = "BoardNose"
	var nose_mesh := BoxMesh.new()
	nose_mesh.size = board_half_size
	nose.mesh = nose_mesh
	nose.position = Vector3(board_size.x * 0.25, 0.0, 0.0)
	var nose_mat := StandardMaterial3D.new()
	nose_mat.albedo_color = Color(0.9, 0.12, 0.12, 1.0)
	nose.material_override = nose_mat
	_board.add_child(nose)

	var tail := MeshInstance3D.new()
	tail.name = "BoardTail"
	var tail_mesh := BoxMesh.new()
	tail_mesh.size = board_half_size
	tail.mesh = tail_mesh
	tail.position = Vector3(-board_size.x * 0.25, 0.0, 0.0)
	var tail_mat := StandardMaterial3D.new()
	tail_mat.albedo_color = Color(0.15, 0.35, 0.95, 1.0)
	tail.material_override = tail_mat
	_board.add_child(tail)

	# Two silver marks at the trucks make the underside readable during a flip.
	var truck_mark := PlaneMesh.new()
	truck_mark.size = Vector2(board_size.x * 0.055, board_size.z * 0.76)
	var silver := StandardMaterial3D.new()
	silver.albedo_color = Color(0.83, 0.85, 0.82)
	truck_mark.material = silver
	for truck_x: float in [-0.29, 0.29]:
		var mark := MeshInstance3D.new()
		mark.mesh = truck_mark
		mark.rotation.x = PI
		mark.position = Vector3(truck_x * board_size.x, -board_size.y * 0.5 - 0.0002, 0.0)
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_board.add_child(mark)

	_board_fall_mat = StandardMaterial3D.new()
	_board_fall_mat.albedo_color = Color(0.09, 0.10, 0.12, 1.0)

	_rider_fall = _make_fall_body("RiderFall", body_size, 4.0, _body_mat, true)
	if _supports_ragdoll:
		var torso_size := Vector3(0.36, 0.45, 0.24) * _skater_uniform_scale()
		_rider_fall.box_size = torso_size
		var torso_shape := _rider_fall.get_child(0) as CollisionShape3D
		(torso_shape.shape as BoxShape3D).size = torso_size
	_board_fall = _make_fall_body("BoardFall", board_size, 1.0, _board_fall_mat, false)
	_board_fall.linear_damp = 0.8
	_board_fall.angular_damp = 0.4
	# World-space siblings so the moving pose root doesn't drag the rigid bodies.
	add_child(_rider_fall)
	add_child(_board_fall)


func _mount_skater_mesh() -> void:
	_skater = null
	_skater_skeleton = null
	_board_pose_bone = -1
	if skater_mesh == null:
		return
	var inst := skater_mesh.instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return
	_skater = inst as Node3D
	_skater.name = "SkaterCharacter"
	# Feet at origin in the GLB — stand on the board top.
	_skater.position = Vector3(0.0, board_clearance + board_size.y, 0.0)
	var s := _skater_uniform_scale()
	_skater.scale = Vector3(s, s, s)
	_skater.rotation = Vector3(0.0, skater_yaw_offset, 0.0)
	add_child(_skater)
	_body.visible = false
	if _facing_mark != null:
		_facing_mark.visible = false
	_configure_skater_animation(_skater)
	var skeletons := _skater.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		_skater_skeleton = skeletons[0] as Skeleton3D
		_board_pose_bone = _skater_skeleton.find_bone("board_pose")
	_supports_ragdoll = SkaterRagdoll.supports(_skater_skeleton)
	_polish_skater_meshes(_skater)


func _skater_uniform_scale() -> float:
	return (_SKATER_BASE_DISPLAY_HEIGHT_M * skater_scale) / maxf(skater_height_m, 0.01)


func _polish_skater_meshes(root: Node) -> void:
	## Ensure imported surfaces cast shadows and read a bit cleaner in Forward+.
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		for child in n.get_children():
			stack.append(child)


func _configure_skater_animation(root: Node) -> void:
	var players: Array[AnimationPlayer] = []
	_collect_animation_players(root, players)
	if players.is_empty():
		push_error("Skinned rider has no AnimationPlayer")
		return
	_skater_anim = players[0]
	_skater_animator = SkaterAnimationController.new()
	_skater_animator.configure(_skater_anim, DebugTools.review_kickflip)


func _collect_animation_players(node: Node, out: Array[AnimationPlayer]) -> void:
	if node is AnimationPlayer:
		out.append(node as AnimationPlayer)
	for child in node.get_children():
		_collect_animation_players(child, out)


func _make_rider_mesh(size: Vector3) -> CapsuleMesh:
	var capsule := CapsuleMesh.new()
	capsule.radius = minf(size.x, size.z) * 0.5
	capsule.height = size.y
	return capsule


func _make_fall_body(
	p_name: String, size: Vector3, mass_value: float, mat: Material, with_mark: bool
) -> FallBoxConstraint:
	var body := FallBoxConstraint.new()
	body.name = p_name
	body.box_size = size
	body.mass = mass_value
	body.linear_damp = 0.6
	body.angular_damp = 0.25
	body.continuous_cd = true
	body.collision_layer = CollisionLayersScript.bit(CollisionLayersScript.RAGDOLL)
	body.collision_mask = (
		CollisionLayersScript.bit(CollisionLayersScript.WORLD_RIDE)
		| CollisionLayersScript.bit(CollisionLayersScript.WORLD_WALL)
		| CollisionLayersScript.bit(CollisionLayersScript.PLAYABLE_BOUNDS)
	)
	body.freeze = true
	body.visible = false
	var fall_cs := CollisionShape3D.new()
	var fall_shape := BoxShape3D.new()
	fall_shape.size = size
	fall_cs.shape = fall_shape
	body.add_child(fall_cs)
	var fall_mesh := MeshInstance3D.new()
	fall_mesh.name = "FallMesh"
	if with_mark:
		fall_mesh.mesh = _make_rider_mesh(size)
	else:
		var fall_box_mesh := BoxMesh.new()
		fall_box_mesh.size = size
		fall_mesh.mesh = fall_box_mesh
	fall_mesh.material_override = mat
	body.add_child(fall_mesh)
	if with_mark:
		var fall_mark := MeshInstance3D.new()
		fall_mark.name = "FallFacingMark"
		fall_mark.mesh = _make_facing_triangle(0.07, 0.09, 0.04)
		var fall_fmat := StandardMaterial3D.new()
		fall_fmat.albedo_color = Color(0.98, 0.85, 0.2, 1.0)
		fall_fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		fall_mark.material_override = fall_fmat
		fall_mark.position = Vector3(minf(size.x, size.z) * 0.5 + 0.01, 0.0, 0.0)
		body.add_child(fall_mark)
	return body


## Flat triangle in the XZ plane pointing +X (tip), extruded slightly in Y.
func _make_facing_triangle(length: float, width: float, thickness: float) -> ArrayMesh:
	var tip := Vector3(length, 0.0, 0.0)
	var a := Vector3(0.0, 0.0, -width * 0.5)
	var b := Vector3(0.0, 0.0, width * 0.5)
	var y0 := -thickness * 0.5
	var y1 := thickness * 0.5
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	_tri(verts, norms, tip + Vector3(0, y1, 0), a + Vector3(0, y1, 0), b + Vector3(0, y1, 0), Vector3.UP)
	_tri(verts, norms, tip + Vector3(0, y0, 0), b + Vector3(0, y0, 0), a + Vector3(0, y0, 0), Vector3.DOWN)
	_tri(verts, norms, tip + Vector3(0, y1, 0), tip + Vector3(0, y0, 0), a + Vector3(0, y0, 0), Vector3(0, 0, -1))
	_tri(verts, norms, tip + Vector3(0, y1, 0), a + Vector3(0, y0, 0), a + Vector3(0, y1, 0), Vector3(0, 0, -1))
	_tri(verts, norms, tip + Vector3(0, y1, 0), b + Vector3(0, y1, 0), tip + Vector3(0, y0, 0), Vector3(0, 0, 1))
	_tri(verts, norms, tip + Vector3(0, y1, 0), b + Vector3(0, y0, 0), tip + Vector3(0, y0, 0), Vector3(0, 0, 1))
	_tri(verts, norms, a + Vector3(0, y1, 0), a + Vector3(0, y0, 0), b + Vector3(0, y0, 0), Vector3(-1, 0, 0))
	_tri(verts, norms, a + Vector3(0, y1, 0), b + Vector3(0, y0, 0), b + Vector3(0, y1, 0), Vector3(-1, 0, 0))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _tri(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	n: Vector3,
) -> void:
	verts.append(p0)
	verts.append(p1)
	verts.append(p2)
	norms.append(n)
	norms.append(n)
	norms.append(n)


func _resolve_refs() -> void:
	_depth = get_node_or_null(depth_path) as PseudoDepthBody
	_player = get_node_or_null(player_path)


func apply_pose(pose: LogicalPose) -> void:
	var world_position := WorldSpace.logical_to_world(
		pose.logical_x, pose.logical_z, pose.feet_height
	)
	var falling := (
		_player != null and _player.has_method("is_falling") and bool(_player.call("is_falling"))
	)
	var body_yaw := pose.facing_yaw + pose.depth_turn_yaw
	var tilt := pose.surface_tilt
	var face := signf(pose.facing_h) if pose.facing_h != 0.0 else 1.0

	if falling and _rider_fall != null and not _rider_fall.freeze:
		_set_pose_meshes_visible(false)
		rotation = Vector3.ZERO
	else:
		_set_pose_meshes_visible(true)
		rotation = Vector3(0.0, 0.0, tilt)

	if is_inside_tree():
		global_position = world_position
	else:
		position = world_position
	scale = Vector3.ONE

	# Board above support plane; rider stands on the board top.
	var board_pos := Vector3(0.0, board_clearance + board_size.y * 0.5, 0.0)
	var body_pos := Vector3(0.0, board_clearance + board_size.y + body_size.y * 0.5, 0.0)
	var skater_pos := Vector3(0.0, board_clearance + board_size.y, 0.0)
	var body_basis_yaw := Vector3(0.0, body_yaw, 0.0)
	var body_scl := Vector3(-face, 1.0, 1.0)
	# Skinned mesh: yaw-turn to face (no X-mirror — that inverted the character).
	var skater_yaw := body_yaw + skater_yaw_offset + (PI if face < 0.0 else 0.0)
	var skater_uniform := _skater_uniform_scale()
	# While ragdolling, skater is parented to RiderFall — don't overwrite its transform.
	if _skater != null and _skater.visible and not _skater_on_fall:
		_skater.scale = Vector3(skater_uniform, skater_uniform, skater_uniform)
		_skater.position = skater_pos
		_skater.rotation = Vector3(0.0, skater_yaw, 0.0)
	elif _body and _body.visible and not _skater_on_fall:
		_body.scale = body_scl
		_body.position = body_pos
		_body.rotation = body_basis_yaw
		_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if _facing_mark != null:
			_facing_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _board and _board.visible:
		_board.scale = Vector3.ONE
		_board.position = board_pos
		_board.rotation = Vector3(0.0, pose.board_yaw + pose.depth_turn_yaw, 0.0)
		if _skater_skeleton != null and _board_pose_bone >= 0 and not _skater_on_fall:
			# The same baked pose drives soles and board: no second timing curve,
			# gameplay jump offset, or change to the analytical support plane.
			var marker := _skater_skeleton.get_bone_global_pose(_board_pose_bone)
			var rest := _skater_skeleton.get_bone_global_rest(_board_pose_bone)
			var local_tilt := (marker * rest.affine_inverse()).basis.orthonormalized()
			var rider_yaw := Basis(Vector3.UP, skater_yaw)
			var board_tilt := rider_yaw * local_tilt * rider_yaw.inverse()
			_board.basis = board_tilt * _board.basis
			# Pivot at the board top, where the character's authored soles sit.
			_board.position = skater_pos - board_tilt * Vector3(0, board_size.y * 0.5, 0)


func _set_pose_meshes_visible(is_visible: bool) -> void:
	# Skater stays visible on RiderFall during crash; only the ride pose root hides.
	if _skater != null and not _skater_on_fall:
		_skater.visible = is_visible
		if _body:
			_body.visible = false
	elif _body and not _skater_on_fall:
		_body.visible = is_visible
	if _board:
		_board.visible = is_visible


func _set_rider_fall_proxy_visible(is_visible: bool) -> void:
	if _rider_fall == null:
		return
	var fall_mesh := _rider_fall.get_node_or_null("FallMesh") as Node3D
	if fall_mesh != null:
		fall_mesh.visible = is_visible
	var fall_mark := _rider_fall.get_node_or_null("FallFacingMark") as Node3D
	if fall_mark != null:
		fall_mark.visible = is_visible


func _attach_skater_to_fall() -> void:
	if _skater == null or _rider_fall == null or _skater_on_fall:
		return
	_skater.reparent(_rider_fall, true)
	if _supports_ragdoll:
		_ragdoll = SkaterRagdoll.new()
		_rider_fall.get_parent().add_child(_ragdoll)
		_ragdoll.start(_skater_skeleton, _rider_fall)
	_skater.visible = true
	_skater_on_fall = true
	_set_rider_fall_proxy_visible(false)


func _detach_skater_from_fall() -> void:
	if _skater == null or not _skater_on_fall:
		return
	if _ragdoll != null:
		_ragdoll.queue_free()
		_ragdoll = null
		_skater_skeleton.reset_bone_poses()
	var parent := _skater.get_parent()
	if parent != null:
		parent.remove_child(_skater)
	add_child(_skater)
	_skater_on_fall = false
	_skater.visible = true
	if _skater_animator != null:
		_skater_animator.reset()
	_set_rider_fall_proxy_visible(true)


func _start_fall_bodies(pose: LogicalPose, feet_world: Vector3) -> void:
	if (
		_rider_fall == null
		or _board_fall == null
		or not _rider_fall.is_inside_tree()
		or not _board_fall.is_inside_tree()
	):
		return
	var lean := 1.0
	if _player != null and _player.has_method("fall_lean_sign"):
		lean = float(_player.call("fall_lean_sign"))
	if absf(lean) < 0.001:
		lean = 1.0
	var support: Dictionary = {"point": feet_world, "normal": Vector3.UP}
	var impact: Dictionary = {}
	if _player != null and _player.has_method("fall_support_plane_world"):
		support = _player.call("fall_support_plane_world")
	if _player != null and _player.has_method("fall_impact_plane_world"):
		impact = _player.call("fall_impact_plane_world")
	for body in _fall_bodies():
		body.configure_planes(support, impact)
	var body_yaw := pose.facing_yaw + pose.depth_turn_yaw
	var face := signf(pose.facing_h) if pose.facing_h != 0.0 else 1.0
	var tilt := pose.surface_tilt
	var yaw := body_yaw + (PI if face < 0.0 else 0.0)
	var tip := tilt + lean * deg_to_rad(55.0)
	var basis := Basis.from_euler(Vector3(0.0, yaw, tip))
	var support_point: Vector3 = support.get("point", feet_world)
	var support_normal: Vector3 = support.get("normal", Vector3.UP)
	var impact_point: Vector3 = impact.get("point", Vector3.ZERO)
	var impact_normal: Vector3 = impact.get("normal", Vector3.ZERO)
	# Rider stood on the board top while riding — start tumble from that contact.
	var rider_feet := feet_world + basis * Vector3(0.0, board_clearance + board_size.y, 0.0)
	_rider_fall.global_transform = _rider_fall.transform_for_planes(
		rider_feet, basis, support_point, support_normal, impact_point, impact_normal
	)
	if _supports_ragdoll:
		var pelvis := _skater_skeleton.get_bone_global_pose(_skater_skeleton.find_bone("pelvis")).origin
		var neck := _skater_skeleton.get_bone_global_pose(_skater_skeleton.find_bone("neck")).origin
		_rider_fall.global_transform = Transform3D(_skater.global_basis.orthonormalized(),
			_skater_skeleton.to_global(pelvis.lerp(neck, 0.5)))
	var vel := Vector3.ZERO
	if _player != null and _player.has_method("motion_world"):
		vel = (_player.call("motion_world", MotionVectors.Kind.ACTUAL) as Vector3).limit_length(8.0)
	_rider_fall.linear_velocity = vel
	_rider_fall.angular_velocity = basis * Vector3(0.0, 0.0, -lean * 8.0)
	_rider_fall.freeze = false
	_rider_fall.sleeping = false
	_rider_fall.visible = true
	_rider_fall.apply_impulse(
		basis * Vector3(lean * 1.4, 0.0, 0.0),
		basis * Vector3(0.0, body_size.y * 0.35, 0.0)
	)

	var board_yaw := pose.board_yaw + pose.depth_turn_yaw
	var board_basis := Basis.from_euler(Vector3(0.0, board_yaw, tilt + lean * deg_to_rad(25.0)))
	# Board bottom above the support/feet plane (same clearance as riding).
	var board_feet := feet_world + board_basis * Vector3(0.0, board_clearance, 0.0)
	_board_fall.global_transform = _board_fall.transform_for_planes(
		board_feet, board_basis, support_point, support_normal, impact_point, impact_normal
	)
	_board_fall.linear_velocity = vel * 0.85
	_board_fall.angular_velocity = board_basis * Vector3(0.0, lean * 3.0, -lean * 2.0)
	_board_fall.freeze = false
	_board_fall.sleeping = false
	_board_fall.visible = true
	_board_fall.apply_impulse(board_basis * Vector3(-lean * 0.6, 0.25, 0.0), Vector3.ZERO)
	_attach_skater_to_fall()
	_set_pose_meshes_visible(false)
	# RiderFall stays visible so the skinned mesh (child) renders while tumbling.
	_rider_fall.visible = true


func _stop_fall_bodies() -> void:
	_detach_skater_from_fall()
	for body in _fall_bodies():
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.freeze = true
		body.sleeping = true
		body.visible = false
		body.configure_planes({})
	_set_pose_meshes_visible(true)


func _build_live_pose() -> LogicalPose:
	var pose := LogicalPose.new()
	var facing := 1.0
	var yaw := 0.0
	if _player != null:
		var fh = _player.get("visual_facing_h")
		if typeof(fh) == TYPE_STRING:
			facing = 1.0 if str(fh) == "r" else -1.0
		elif typeof(fh) == TYPE_FLOAT or typeof(fh) == TYPE_INT:
			facing = float(fh)
		var fy = _player.get("facing_yaw")
		if typeof(fy) == TYPE_FLOAT or typeof(fy) == TYPE_INT:
			yaw = float(fy)
	if _depth != null:
		pose.copy_from_depth(_depth, facing, 0)
	pose.facing_yaw = yaw
	return pose


func _interpolated_pose() -> LogicalPose:
	if _player != null and bool(_player.get("_pose_snap_ready")):
		var prev = _player.get("_pose_prev")
		var curr = _player.get("_pose_curr")
		if prev != null and curr != null:
			var frac := Engine.get_physics_interpolation_fraction()
			return LogicalPose.lerp_poses(prev, curr, frac)
	return _build_live_pose()


func _process(_delta: float) -> void:
	if _depth == null or _player == null:
		_resolve_refs()
	apply_pose(_interpolated_pose())


func _physics_process(delta: float) -> void:
	if _depth == null or _player == null:
		_resolve_refs()
	var popped := (
		_player != null and _player.has_method("consume_ollie_pop")
		and bool(_player.call("consume_ollie_pop"))
	)
	var falling := (
		_player != null and _player.has_method("is_falling") and bool(_player.call("is_falling"))
	)
	if falling:
		if not _was_falling:
			var pose := _interpolated_pose()
			var feet := WorldSpace.logical_to_world(
				pose.logical_x, pose.logical_z, pose.feet_height
			)
			_start_fall_bodies(pose, feet)
		else:
			_refresh_fall_body_planes()
	elif _was_falling:
		_stop_fall_bodies()
	_was_falling = falling
	if _ragdoll != null:
		_ragdoll.apply_to_skeleton()
	elif _skater_animator != null and _player != null:
		var review_air := false
		if DebugTools.review_kickflip and (popped or _skater_animator.pose_name == SkaterAnimationController.KICKFLIP):
			review_air = _flat_review_air(_player.call("get_sim"))
		_skater_animator.tick(delta, bool(_player.call("is_airborne")), falling,
			float(_player.call("ollie_charge_frac")), popped,
			bool(_player.call("is_grinding")), float(_player.call("air_vertical_velocity")), review_air)


static func _flat_review_air(sim: PlayerSim) -> bool:
	if sim == null or sim.state == null or not sim.state.is_airborne():
		return false
	if sim.state.is_hanging() or sim.state.has_maneuver():
		return false
	var patch: SupportPatch = sim.model.patches.get(sim.state.air_launch_surface_id)
	return patch != null and patch.kind in [SimKinds.SurfaceKind.FLOOR, SimKinds.SurfaceKind.DECK]


func _refresh_fall_body_planes() -> void:
	if _player == null:
		return
	var support: Dictionary = {"point": Vector3.ZERO, "normal": Vector3.UP}
	var impact: Dictionary = {}
	if _player.has_method("fall_support_plane_world"):
		support = _player.call("fall_support_plane_world")
	if _player.has_method("fall_impact_plane_world"):
		impact = _player.call("fall_impact_plane_world")
	for body in _fall_bodies():
		if not body.freeze:
			body.configure_planes(support, impact)
