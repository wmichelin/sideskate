extends Node3D
## World-space crash bodies. The existing RiderFall body carries the torso.
## Bone rotations are copied back into the skinned character on physics ticks.

var skeleton: Skeleton3D
var torso: RigidBody3D
var bodies: Dictionary[int, RigidBody3D] = {}
var bone_offsets: Dictionary[int, Basis] = {}


static func supports(rig: Skeleton3D) -> bool:
	if rig == null:
		return false
	for bone in ["pelvis", "neck", "head"]:
		if rig.find_bone(bone) < 0:
			return false
	for side in [".L", ".R"]:
		for bone in ["upper_arm", "forearm", "hand", "thigh", "shin", "foot"]:
			if rig.find_bone(bone + side) < 0:
				return false
	return true


func start(rig: Skeleton3D, rider: RigidBody3D) -> void:
	skeleton = rig
	torso = rider
	var neck := _joint_position("neck")
	var head := _joint_position("head")
	_add_segment("head", head + (head - neck) * 2.5, torso, 0.4, 30.0)
	for side in [".L", ".R"]:
		var arm := _add_segment("upper_arm" + side, _joint_position("forearm" + side), torso, 0.35, 80.0)
		_add_segment("forearm" + side, _joint_position("hand" + side), arm, 0.25, 0.0)
		var thigh := _add_segment("thigh" + side, _joint_position("shin" + side), torso, 0.9, 60.0)
		_add_segment("shin" + side, _joint_position("foot" + side), thigh, 0.55, 0.0)


func _joint_position(bone: String) -> Vector3:
	return skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin)


func _add_segment(bone: String, tip: Vector3, parent_body: RigidBody3D, weight: float, swing: float) -> RigidBody3D:
	var index := skeleton.find_bone(bone)
	var bone_world := skeleton.global_transform * skeleton.get_bone_global_pose(index)
	var anchor := bone_world.origin
	var axis := (tip - anchor).normalized()
	var length := anchor.distance_to(tip)
	var body := RigidBody3D.new()
	body.name = bone.replace(".", "_")
	body.mass = weight
	body.collision_layer = torso.collision_layer
	body.collision_mask = torso.collision_mask
	body.angular_damp = 1.8
	body.continuous_cd = true
	var capsule := CapsuleShape3D.new()
	capsule.radius = length * (0.44 if bone == "head" else 0.19)
	capsule.height = length
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	body.add_child(shape)
	add_child(body)
	body.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)), anchor.lerp(tip, 0.5))
	body.linear_velocity = torso.linear_velocity + torso.angular_velocity.cross(body.global_position - torso.global_position)
	body.angular_velocity = torso.angular_velocity
	bodies[index] = body
	bone_offsets[index] = body.global_basis.inverse() * bone_world.basis.orthonormalized()

	var joint: Joint3D
	if swing > 0.0:
		var socket := ConeTwistJoint3D.new()
		socket.swing_span = deg_to_rad(swing)
		socket.twist_span = deg_to_rad(25.0)
		joint = socket
		add_child(joint)
		joint.global_transform = Transform3D(Basis(Quaternion(Vector3.RIGHT, axis)), anchor)
	else:
		# Use the bend plane of the impact pose for elbows and knees.
		var incoming := (anchor - parent_body.global_position).normalized()
		var hinge_axis := incoming.cross(axis)
		if hinge_axis.length_squared() < 0.0001:
			hinge_axis = bone_world.basis.x
		var hinge := HingeJoint3D.new()
		var bend := incoming.angle_to(axis)
		hinge.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -bend)
		hinge.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(150.0) - bend)
		hinge.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		joint = hinge
		add_child(joint)
		joint.global_transform = Transform3D(Basis(Quaternion(Vector3.BACK, hinge_axis.normalized())), anchor)
	joint.node_a = joint.get_path_to(parent_body)
	joint.node_b = joint.get_path_to(body)
	return body


func apply_to_skeleton() -> void:
	# Bodies were inserted parent first, so children see the updated bone pose.
	for index in bodies:
		var parent := skeleton.get_bone_parent(index)
		var parent_basis := skeleton.global_basis * skeleton.get_bone_global_pose(parent).basis
		var world_basis := bodies[index].global_basis * bone_offsets[index]
		skeleton.set_bone_pose_rotation(index, (parent_basis.orthonormalized().inverse() * world_basis).get_rotation_quaternion())
