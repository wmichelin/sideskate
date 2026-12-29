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
var _grind_pose := Transform3D.IDENTITY
var _previous_grind_pose := Transform3D.IDENTITY
var _was_grinding := false
var _slide_side := 1.0
var _skater: Node3D
var _skater_anim: AnimationPlayer
var _skater_animator: SkaterAnimationController
var _skater_skeleton: Skeleton3D
var _stance: SkaterStance
var _board_pose_bone: int = -1
var _head_bone := -1
var _chest_bone := -1
var _spine_bone := -1
var _switch_lean := 0.0
var _supports_ragdoll := false
var _ragdoll: SkaterRagdoll
var _skater_on_fall: bool = false
var _rider_fall: FallBoxConstraint
var _board_fall: FallBoxConstraint
var _depth: PseudoDepthBody
var _player: Node
var _was_falling: bool = false
var _body_mat: StandardMaterial3D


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

	var deck := MeshInstance3D.new()
	deck.mesh = Skateboard.build(board_size, GameSession.skater_look.choices.Deck)
	_board.add_child(deck)

	_rider_fall = _make_fall_body("RiderFall", body_size, 4.0, _body.mesh, _body_mat)
	if _supports_ragdoll:
		var torso_size := Vector3(0.36, 0.45, 0.24) * _skater_uniform_scale()
		_rider_fall.box_size = torso_size
		var torso_shape := _rider_fall.get_child(0) as CollisionShape3D
		(torso_shape.shape as BoxShape3D).size = torso_size
	_board_fall = _make_fall_body("BoardFall", board_size, 1.0, deck.mesh)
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
		_head_bone = _skater_skeleton.find_bone("head")
		_chest_bone = _skater_skeleton.find_bone("chest")
		_spine_bone = _skater_skeleton.find_bone("spine")
	_supports_ragdoll = SkaterRagdoll.supports(_skater_skeleton)
	if GameSession.skater_look.goofy and _supports_ragdoll:
		_stance = SkaterStance.new(_skater_skeleton)
		_stance.mirror()
	_polish_skater_meshes(_skater)
	GameSession.skater_look.apply(_skater)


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
	_skater_animator.configure(_skater_anim)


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
	p_name: String, size: Vector3, mass_value: float, mesh: Mesh, mat: Material = null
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
	fall_mesh.mesh = mesh
	fall_mesh.material_override = mat
	body.add_child(fall_mesh)
	if mesh == _body.mesh:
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
	var body_yaw := pose.rider_yaw()
	var tilt := pose.surface_tilt
	var face := pose.rider_side()

	if falling and _rider_fall != null and not _rider_fall.freeze:
		_set_pose_meshes_visible(false)
		rotation = Vector3.ZERO
	else:
		_set_pose_meshes_visible(true)
		if pose.bank_up != Vector3.UP:
			basis = Basis(Quaternion(Vector3.UP, pose.bank_up))
		else:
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
			# Start with the authored foot slide and pitch. Compound rotations
			# fit between the flick and catch, while both shoes are clear.
			var local_tilt := Skateboard.marker_rotation(_skater_skeleton, _board_pose_bone)
			local_tilt = _skater_animator.board_rotation(local_tilt)
			# Follow the deck offset through the impossible wrap and the
			# forward kick of the Benihana, including blends back to riding.
			var center := _skater_skeleton.get_bone_global_pose(_board_pose_bone).origin * skater_uniform
			if _stance != null:
				local_tilt = SkaterStance.board(local_tilt)
				center.z = -center.z
			var rider_yaw := Basis(Vector3.UP, skater_yaw)
			var board_tilt := rider_yaw * local_tilt * rider_yaw.inverse()
			_board.basis = board_tilt * _board.basis
			# Pivot at the board top, where the character's authored soles sit.
			_board.position = skater_pos + rider_yaw * center - board_tilt * Vector3(0, board_size.y * 0.5, 0)
		if pose.depth_roll != 0.0 and not _skater_on_fall:
			# Bank about the two wheels on the inside edge. Project onto the
			# deck's length so a switch stance cannot reverse the turn.
			var yaw := pose.depth_turn_yaw if pose.rear else pose.board_yaw + pose.depth_turn_yaw
			var frame := Basis(Vector3.UP, yaw)
			var angle := pose.depth_roll if pose.rear else pose.depth_roll * frame.x.x
			var roll := Basis(frame.x, angle)
			var edge := frame.z * signf(angle) * board_size.z * Skateboard.WHEEL_OFFSET
			edge.y = board_clearance + board_size.y * 0.34
			var bank := Transform3D(roll, edge - roll * edge)
			_board.transform = bank * _board.transform
			var rider := _skater if _skater != null else _body
			rider.transform = bank * rider.transform
		if pose.manual_pitch != 0.0 and not _skater_on_fall:
			# Carry the loaded axle through the full arc, including past 90 degrees.
			var pivot := pose.board_yaw - roundf(pose.board_yaw / PI) * PI
			if pose.manual_turn != 0.0:
				pivot = pose.manual_turn
			var turn := Basis(Vector3.UP, pose.depth_turn_yaw + pivot)
			var pitch := turn * Basis(Vector3.BACK, pose.manual_pitch) * turn.inverse()
			var axle := turn * Vector3(-signf(pose.manual_pitch) * board_size.x * Skateboard.AXLE_OFFSET,
					board_clearance + board_size.y * 0.34, 0)
			var lift := Transform3D(pitch, axle - pitch * axle)
			if pose.manual_turn != 0.0:
				# Sweep the free wheels around the rolling truck. Keep its
				# lateral path straight without moving the simulated rider.
				lift.origin += Basis(Vector3.UP, pose.depth_turn_yaw) * Vector3.BACK * (
						-signf(pose.manual_pitch) * board_size.x * Skateboard.AXLE_OFFSET * sin(pivot))
			_board.transform = lift * _board.transform
			var rider := _skater if _skater != null else _body
			rider.transform = lift * rider.transform
		if not _skater_on_fall and (_grind_pose != Transform3D.IDENTITY or _previous_grind_pose != Transform3D.IDENTITY):
			var lock := _previous_grind_pose.interpolate_with(_grind_pose, Engine.get_physics_interpolation_fraction())
			_board.transform = lock * _board.transform
			var rider := _skater if _skater != null else _body
			rider.transform = lock * rider.transform


func _tick_grind_pose(state: SimState) -> void:
	_previous_grind_pose = _grind_pose
	var target := Transform3D.IDENTITY
	if state.is_wallriding() and _player.get_sim().model.plaza == null:
		# Bank around the bottom of the wheels. The wall normal is independent of stance.
		var t := state.wall_time / WallrideSolver.DURATION
		var roll := -state.wall_side * deg_to_rad(48.0) * (1.0 - smoothstep(0.76, 1.0, t))
		var incline := -signf(state.tangent_velocity.x) * (1.0 - 2.0 * t) * deg_to_rad(20.0)
		var bank := Basis(Vector3.BACK, incline) * Basis(Vector3.RIGHT, roll)
		var pivot := Vector3(0, 0, state.wall_side * board_size.z * Skateboard.WHEEL_OFFSET)
		target = Transform3D(bank, pivot - bank * pivot)
	elif state.is_grinding():
		var face := 1.0 if state.facing == "r" else -1.0
		target = Skateboard.grind_pose(state.grind_kind, face, _slide_side, board_size, board_clearance)
	else:
		_slide_side = -1.0 if sin(state.spin_yaw) < 0.0 else 1.0
	# Catch a diagonal or spun landing at its incoming angle. Only the
	# visual lock eases onto the rail. PlayerSim owns the actual contact.
	if GameSession.rear_view and (state.is_grinding() or state.is_wallriding()):
		var pose: LogicalPose = _player._pose_curr
		var before: LogicalPose = _player._pose_prev
		if pose != null and pose.yaw_rebase and before != null and before.rear:
			var incoming := before.board_yaw + before.depth_turn_yaw
			var offset := angle_difference(pose.board_yaw + pose.depth_turn_yaw, incoming)
			_previous_grind_pose.basis *= Basis(Vector3.UP, offset)
		var arc := _previous_grind_pose.basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion())
		var rate := minf(0.38, deg_to_rad(14.0) / maxf(arc, 0.001))
		_grind_pose = _previous_grind_pose.interpolate_with(target, rate)
	elif state.is_grinding() and not _was_grinding:
		_previous_grind_pose = target
		_grind_pose = target
	elif state.falling or _grind_pose.is_equal_approx(target):
		_grind_pose = target
	else:
		_grind_pose = _grind_pose.interpolate_with(target, 0.38)
	_was_grinding = state.is_grinding()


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
	var body_yaw := pose.rider_yaw()
	var face := pose.rider_side()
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
	if _player != null and _player.has_method("get_sim") and _player.get_sim() != null:
		var state: SimState = _player.get_sim().state
		if state.tick == 0:
			_switch_lean = 0.0
			_grind_pose = Transform3D.IDENTITY
			_previous_grind_pose = Transform3D.IDENTITY
			_was_grinding = false
			if _skater_animator != null:
				_skater_animator.reset()
		_tick_grind_pose(state)
	if falling:
		if not _was_falling:
			_switch_lean = 0.0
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
		var sim: PlayerSim = _player.call("get_sim")
		if sim != null:
			if _stance != null and not _skater_on_fall:
				_stance.restore()
			_skater_animator.tick(delta, sim.state.is_airborne(), falling, sim.ollie_charge,
				popped, sim.state.is_grinding() or sim.state.is_wallriding(), sim.state.velocity.z, sim.tricks,
				sim.tricks.grab != TrickRun.NONE and sim.manual_landing_distance() <= -sim.state.velocity.z * 0.10,
				sim.carving, _player._riding_switch)
			if _head_bone >= 0 and not _skater_on_fall and _player.switch_look > 0.0:
				# Reflect the sampled neck-relative turn before the goofy
				# stance pass. Keep the clip's nod and the rest of the rig.
				var head := _skater_skeleton.get_bone_pose_rotation(_head_bone)
				var opposite := Quaternion(head.x, -head.y, -head.z, head.w)
				# The Street chest opens toward the original lead shoulder.
				# Cancel that bias for switch, with a limit for tilted grabs.
				var neck := _skater_skeleton.get_bone_parent(_head_bone)
				var forward := Skateboard.marker_rotation(_skater_skeleton, neck) * Vector3.BACK
				var yaw := clampf(atan2(forward.x, forward.z), -deg_to_rad(22), deg_to_rad(22))
				var neck_basis := _skater_skeleton.get_bone_global_pose(neck).basis.orthonormalized()
				opposite = Quaternion(neck_basis.inverse() * Vector3.UP, -yaw) * opposite
				_skater_skeleton.set_bone_pose_rotation(_head_bone,
						head.slerp(opposite, smoothstep(0.0, 1.0, _player.switch_look)))
			if not _skater_on_fall and _spine_bone >= 0 and (_player.switch_look > 0.0 or _switch_lean > 0.0):
				_lean_into_switch(delta, _player.switch_look)
			if _stance != null and not _skater_on_fall:
				_stance.mirror()
			if GameSession.rear_view and not _skater_on_fall and _player._pose_curr != null:
				_look_into_carve(_player._pose_curr)


## Mirror the bend at the waist before applying goofy stance. Ease out
## for tricks and manuals, which already load the correct foot.
func _lean_into_switch(delta: float, look: float) -> void:
	var clip := _skater_animator.pose_name
	var rolling := clip in [SkaterAnimationController.RIDE, SkaterAnimationController.CHARGE,
			SkaterAnimationController.CHARGE_HOLD, SkaterAnimationController.LAND, SkaterAnimationController.HEAVY_LAND]
	_switch_lean = move_toward(_switch_lean, look if rolling else 0.0, delta / 0.10)
	if _switch_lean > 0.0:
		var spine := _skater_skeleton.get_bone_pose_rotation(_spine_bone)
		# Open the shoulders toward the new lead knee so the neck need not
		# do the entire turn. Both feet keep their authored positions.
		var opposite := Quaternion(Vector3.UP, -deg_to_rad(11.0)) * Quaternion(spine.x, -spine.y, -spine.z, spine.w)
		_skater_skeleton.set_bone_pose_rotation(_spine_bone,
				spine.slerp(opposite, smoothstep(0.0, 1.0, _switch_lean)))


## Lead the turn with the shoulders and gaze. Adjust the sampled clip
## above the hips, after stance mirroring, so the feet stay planted.
func _look_into_carve(pose: LogicalPose) -> void:
	if not pose.rear or is_zero_approx(pose.depth_roll) or _chest_bone < 0 or _head_bone < 0:
		return
	var turn := pose.depth_roll / RearPose.BANK
	for bone in [_chest_bone, _head_bone]:
		var parent := _skater_skeleton.get_bone_parent(bone)
		var frame := _skater_skeleton.get_bone_global_pose(parent).basis.orthonormalized()
		var angle := deg_to_rad(11.0 if bone == _chest_bone else 7.0) * turn
		var look := Quaternion(frame.inverse() * Vector3.UP, angle)
		_skater_skeleton.set_bone_pose_rotation(bone, look * _skater_skeleton.get_bone_pose_rotation(bone))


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
