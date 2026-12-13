class_name SkaterStance
extends RefCounted
## The artist's clips lead with the left foot (+X down the board). For goofy,
## exchange paired limbs and reflect their movement across the board's length.
## Converting through each bone's rest frame keeps the mesh right-handed.

const ACROSS := Transform3D(Basis.FLIP_Z, Vector3.ZERO)
const SIDES := Transform3D(Basis.FLIP_X, Vector3.ZERO)

var _rig: Skeleton3D
var _bones: Array[int] = []
var _source: Array[int] = []
var _correction: Array[Transform3D] = []
var _original: Array[Transform3D] = []
var _mirrored := false


func _init(rig: Skeleton3D) -> void:
	_rig = rig
	# Leave root and board_pose alone. The board is reflected after adding
	# any extra rotations for double flips and scoop tricks.
	_bones.append(rig.find_bone("pelvis"))
	var i := 0
	while i < _bones.size():
		var bone := _bones[i]
		var name := rig.get_bone_name(bone)
		var other := name.trim_suffix(".L") + ".R" if name.ends_with(".L") else name
		if name.ends_with(".R"):
			other = name.trim_suffix(".R") + ".L"
		var source := rig.find_bone(other)
		_source.append(source)
		_correction.append(rig.get_bone_global_rest(source).affine_inverse() * SIDES * rig.get_bone_global_rest(bone))
		for child in rig.get_bone_children(bone):
			_bones.append(child)
		i += 1
	_original.resize(_bones.size())


## Restore the input pose before AnimationPlayer blends or samples the next clip.
func restore() -> void:
	if _mirrored:
		for i in _bones.size():
			_rig.set_bone_pose(_bones[i], _original[i])
		_mirrored = false


func mirror() -> void:
	var targets: Array[Transform3D] = []
	for i in _bones.size():
		_original[i] = _rig.get_bone_pose(_bones[i])
		targets.append(ACROSS * _rig.get_bone_global_pose(_source[i]) * _correction[i])
	for i in _bones.size():
		_rig.set_bone_global_pose(_bones[i], targets[i])
	_mirrored = true


static func board(rotation: Basis) -> Basis:
	return Basis.FLIP_Z * rotation * Basis.FLIP_Z
