"""Build SideSkate's original stylized humanoid with Blender 5.0+.

Run from the repository root:
  blender -b --factory-startup --python-exit-code 1 --python tools/art/build_skater.py
The editable source and studio renders live in art/characters; only the GLB is
imported by Godot. No runtime scene is changed by this asset build.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art/characters"
EXPORT = ROOT / "assets/characters/ssk_skater.glb"
SOURCE.mkdir(parents=True, exist_ok=True)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
for action in list(bpy.data.actions):
    bpy.data.actions.remove(action)

scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.render.fps = 60
scene.frame_start = 1
scene.frame_end = 121
parts = []


def material(name, color, roughness=0.8):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    return mat


M = {
    "jacket": material("01 • Burnt orange / windbreaker", (0.75, 0.185, 0.035)),
    "trim": material("02 • Deep rust / cuffs", (0.32, 0.057, 0.025)),
    "pants": material("03 • Midnight / trousers", (0.028, 0.045, 0.062)),
    "seam": material("04 • Slate / pockets", (0.062, 0.09, 0.115)),
    "teal": material("05 • Petrol / beanie", (0.025, 0.22, 0.22)),
    "skin": material("06 • Warm clay / skin", (0.53, 0.29, 0.16)),
    "cream": material("07 • Chalk / canvas and trim", (0.87, 0.83, 0.69)),
    "rubber": material("08 • Gum / soles", (0.26, 0.155, 0.078)),
    "ink": material("09 • Ink / eyes and brows", (0.009, 0.015, 0.024)),
    "eye": material("10 • Warm white / eyes", (0.95, 0.91, 0.79)),
}


def bind_part(obj, mat, weights):
    obj.data.materials.append(mat)
    if isinstance(weights, str):
        weights = [{weights: 1.0} for _ in obj.data.vertices]
    for index, assignments in enumerate(weights):
        total = sum(assignments.values())
        for bone, weight in assignments.items():
            group = obj.vertex_groups.get(bone) or obj.vertex_groups.new(name=bone)
            group.add([index], weight / total, "REPLACE")
    parts.append(obj)
    return obj


def mesh_part(name, verts, faces, mat, weights):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    return bind_part(obj, mat, weights)


def rings(name, rows, mat, segments=12, axis=None):
    """Closed loft; each row supplies center, two radii and explicit skin weights."""
    tangent = Vector(axis or (0, 0, 1)).normalized()
    ref = Vector((1, 0, 0)) if axis is None else Vector((0, 1, 0))
    u = (ref - tangent * ref.dot(tangent)).normalized()
    v = tangent.cross(u)
    verts, weights, faces = [], [], []
    for center, a, b, group_weights in rows:
        center = Vector(center)
        for i in range(segments):
            angle = 2 * math.pi * i / segments
            verts.append(center + a * math.cos(angle) * u + b * math.sin(angle) * v)
            weights.append(group_weights)
    for row in range(len(rows) - 1):
        for i in range(segments):
            j = (i + 1) % segments
            faces.append((row * segments + i, row * segments + j,
                          (row + 1) * segments + j, (row + 1) * segments + i))
    faces.append(tuple(reversed(range(segments))))
    faces.append(tuple((len(rows) - 1) * segments + i for i in range(segments)))
    return mesh_part(name, verts, faces, mat, weights)


def ellipsoid(name, center, scale, mat, bone, segments=16, ring_count=8):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=ring_count, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return bind_part(obj, mat, bone)


def block(name, center, scale, mat, bone, bevel=0.015):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if bevel:
        modifier = obj.modifiers.new("Soft manufactured edges", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    return bind_part(obj, mat, bone)


def between(name, a, b, radius, mat, bone, radius_end=None):
    a, b = Vector(a), Vector(b)
    return rings(name, [(a, radius, radius, {bone: 1}),
                        (b, radius_end or radius, radius_end or radius, {bone: 1})],
                 mat, segments=8, axis=b - a)


# A relaxed A-pose, upright +Z and facing -Y. Feet sit on Z=0.
bone_specs = {}


def bone(name, head, tail, parent=None, deform=True):
    bone_specs[name] = (Vector(head), Vector(tail), parent, deform)


bone("root", (0, 0, 0), (0, 0, 0.18))
# Exported animation marker: the existing game board follows this local rotation.
bone("board_pose", (0, 0, 0), (0, 0, 0.10), "root")
bone("pelvis", (0, 0, 0.89), (0, 0, 1.01), "root")
bone("spine", (0, 0, 1.01), (0, 0, 1.17), "pelvis")
bone("chest", (0, 0, 1.17), (0, 0, 1.34), "spine")
bone("neck", (0, 0, 1.34), (0, 0, 1.43), "chest")
bone("head", (0, 0, 1.43), (0, 0, 1.70), "neck")

rings("Windbreaker / fitted hem to shoulders", [
    ((0, 0, 0.91), .163, .097, {"pelvis": 1}),
    ((0, 0, 0.97), .173, .108, {"pelvis": .6, "spine": .4}),
    ((0, 0, 1.06), .180, .113, {"spine": 1}),
    ((0, 0, 1.18), .203, .121, {"spine": .3, "chest": .7}),
    ((0, 0, 1.28), .223, .112, {"chest": 1}),
    ((0, 0, 1.325), .177, .093, {"chest": 1}),
    ((0, 0, 1.355), .072, .064, {"chest": .8, "neck": .2}),
], M["jacket"], 16)
rings("Ribbed hem", [((0, 0, .90), .163, .099, {"pelvis": 1}),
                    ((0, 0, .934), .169, .104, {"pelvis": 1})], M["trim"], 16)
rings("Trouser seat", [((0, 0, .79), .157, .09, {"pelvis": 1}),
                       ((0, 0, .88), .167, .098, {"pelvis": 1}),
                       ((0, 0, .93), .153, .095, {"pelvis": 1})], M["pants"], 12)
between("Neck", (0, 0, 1.33), (0, 0, 1.46), .055, M["skin"], "neck")
rings("Stand collar", [((0, 0, 1.335), .080, .071, {"chest": 1}),
                       ((0, 0, 1.375), .074, .067, {"neck": .5, "chest": .5})], M["trim"], 12)

# Narrow segmented zipper follows torso deformation rather than bridging joints.
for i in range(9):
    z = .96 + i * .041
    y = -.114 if z < 1.13 else (-.123 if z < 1.28 else -.099)
    group = "pelvis" if z < 1 else ("spine" if z < 1.15 else "chest")
    block(f"Zipper {i:02}", (0, y, z), (.009, .009, .042), M["cream"], group, .001)
block("Zipper pull", (0, -.111, 1.285), (.017, .011, .031), M["ink"], "chest", .004)
block("Chest badge", (.098, -.119, 1.235), (.055, .008, .034), M["cream"], "chest", .004)
block("Badge stripe", (.098, -.125, 1.235), (.034, .006, .008), M["teal"], "chest", .002)

# The face is geometry, so the export has no missing texture dependencies.
ellipsoid("Head", (0, -.004, 1.535), (.123, .109, .158), M["skin"], "head")
ellipsoid("Jaw", (0, -.028, 1.461), (.089, .083, .073), M["skin"], "head", 12, 6)
ellipsoid("Nose", (0, -.112, 1.523), (.022, .030, .030), M["skin"], "head", 8, 4)
block("Mouth", (0, -.108, 1.471), (.037, .007, .006), M["trim"], "head", .002)
for side, sign in (("L", 1), ("R", -1)):
    ellipsoid(f"Ear.{side}", (sign * .119, 0, 1.527), (.024, .030, .041), M["skin"], "head", 10, 6)
    ellipsoid(f"Eye.{side}", (sign * .043, -.101, 1.557), (.025, .012, .017), M["eye"], "head", 12, 6)
    ellipsoid(f"Pupil.{side}", (sign * .043, -.113, 1.557), (.010, .005, .012), M["ink"], "head", 10, 6)
    block(f"Brow.{side}", (sign * .043, -.104, 1.584), (.044, .011, .009), M["ink"], "head", .003)

rings("Beanie / crown", [
    ((0, .003, 1.603), .126, .111, {"head": 1}),
    ((0, .005, 1.651), .122, .108, {"head": 1}),
    ((0, .009, 1.697), .098, .088, {"head": 1}),
    ((0, .010, 1.727), .060, .056, {"head": 1}),
    ((0, .010, 1.738), .012, .012, {"head": 1}),
], M["teal"], 16)
rings("Beanie / folded brim", [((0, .003, 1.601), .129, .114, {"head": 1}),
                              ((0, .003, 1.639), .130, .115, {"head": 1})], M["teal"], 16)
block("Beanie label", (.053, -.105, 1.620), (.029, .008, .026), M["cream"], "head", .003)

for side, s in (("L", 1), ("R", -1)):
    suffix = "." + side
    hip = Vector((s * .103, 0, .90))
    knee = Vector((s * .124, -.036, .51))
    ankle = Vector((s * .14, 0, .13))
    toe = Vector((s * .14, -.13, .066))
    thigh, shin, foot = (n + suffix for n in ("thigh", "shin", "foot"))
    bone(thigh, hip, knee, "pelvis")
    bone(shin, knee, ankle, thigh)
    bone(foot, ankle, toe, shin)
    bone("toe" + suffix, toe, (s * .14, -.216, .060), foot)
    rings("Trouser leg" + suffix, [
        (ankle + Vector((0, 0, .015)), .058, .062, {shin: 1}),
        (ankle.lerp(knee, .22), .066, .072, {shin: 1}),
        (ankle.lerp(knee, .75), .076, .080, {shin: .9, thigh: .1}),
        (knee, .081, .088, {shin: .5, thigh: .5}),
        (knee.lerp(hip, .20), .084, .092, {shin: .1, thigh: .9}),
        (knee.lerp(hip, .75), .095, .104, {thigh: 1}),
        (hip, .097, .10, {thigh: .75, "pelvis": .25}),
    ], M["pants"], 12)
    rings("Trouser cuff" + suffix, [(ankle, .060, .064, {shin: 1}),
                                    (ankle + Vector((0, 0, .042)), .061, .065, {shin: 1})], M["seam"], 12)
    block("Utility pocket" + suffix, (s * .162, -.084, .745), (.068, .023, .115), M["seam"], thigh, .013)
    block("Pocket flap" + suffix, (s * .162, -.100, .782), (.071, .016, .030), M["pants"], thigh, .005)
    block("Sneaker sole" + suffix, (s * .14, -.069, .023), (.141, .295, .046), M["rubber"], foot, .018)
    block("Sneaker canvas" + suffix, (s * .14, -.065, .078), (.132, .279, .108), M["cream"], foot, .036)
    block("Sneaker heel" + suffix, (s * .14, .064, .084), (.101, .014, .066), M["teal"], foot, .005)
    for i in range(3):
        block(f"Lace {i}" + suffix, (s * .14, -.04 - i * .035, .132), (.076, .009, .008), M["ink"], foot, .003)

    shoulder = Vector((s * .219, 0, 1.303))
    # In Blender +Y is heel-side. The elbow sits behind the shoulder–wrist
    # line so flexing brings the forearm toward the front of the body.
    elbow = Vector((s * .391, .025, 1.124))
    wrist = Vector((s * .524, -.025, .965))
    hand_end = Vector((s * .573, -.027, .902))
    clavicle, upper, lower, hand = (n + suffix for n in ("clavicle", "upper_arm", "forearm", "hand"))
    bone(clavicle, (s * .07, 0, 1.31), shoulder, "chest")
    bone(upper, shoulder, elbow, clavicle)
    bone(lower, elbow, wrist, upper)
    bone(hand, wrist, hand_end, lower)
    arm_axis = wrist - shoulder
    ellipsoid("Shoulder seam" + suffix, (s * .210, 0, 1.29),
              (.097, .098, .098), M["jacket"], clavicle, 12, 6)
    rings("Sleeve" + suffix, [
        (shoulder, .084, .083, {upper: .8, "chest": .2}),
        (shoulder.lerp(elbow, .28), .080, .080, {upper: 1}),
        (shoulder.lerp(elbow, .80), .072, .073, {upper: .9, lower: .1}),
        (elbow, .069, .070, {upper: .5, lower: .5}),
        (elbow.lerp(wrist, .22), .065, .066, {upper: .1, lower: .9}),
        (elbow.lerp(wrist, .75), .054, .055, {lower: 1}),
        (elbow.lerp(wrist, .91), .047, .047, {lower: 1}),
    ], M["jacket"], 12, arm_axis)
    between("Wrist cuff" + suffix, elbow.lerp(wrist, .86), wrist, .049, M["trim"], lower, .044)
    between("Wrist" + suffix, wrist, wrist.lerp(hand_end, .32), .029, M["skin"], hand)
    palm = ellipsoid("Palm" + suffix, wrist.lerp(hand_end, .67), (.041, .028, .047), M["skin"], hand, 12, 6)
    # Four fingers and a thumb, each with two deform bones for useful grip posing.
    direction = (hand_end - wrist).normalized()
    across = Vector((s * .79, 0, .61)).normalized()
    for index, finger in enumerate(("index", "middle", "ring", "pinky")):
        base = hand_end + across * ((index - 1.5) * .019)
        length = (.061, .068, .062, .047)[index]
        middle = base + direction * length * .53
        tip = base + direction * length
        first, second = finger + "_01" + suffix, finger + "_02" + suffix
        bone(first, base, middle, hand)
        bone(second, middle, tip, first)
        rings(finger + suffix, [(base, .011, .011, {hand: .2, first: .8}),
                                (base.lerp(middle, .8), .010, .010, {first: 1}),
                                (middle, .010, .010, {first: .5, second: .5}),
                                (middle.lerp(tip, .7), .009, .009, {second: 1}),
                                (tip, .004, .004, {second: 1})], M["skin"], 8, direction)
    thumb_base = wrist.lerp(hand_end, .45) - across * .028 + Vector((0, -.012, 0))
    thumb_mid = thumb_base - across * .027 + direction * .018
    thumb_tip = thumb_mid + direction * .025
    bone("thumb_01" + suffix, thumb_base, thumb_mid, hand)
    bone("thumb_02" + suffix, thumb_mid, thumb_tip, "thumb_01" + suffix)
    between("Thumb base" + suffix, thumb_base, thumb_mid, .014, M["skin"], "thumb_01" + suffix, .012)
    between("Thumb tip" + suffix, thumb_mid, thumb_tip, .012, M["skin"], "thumb_02" + suffix, .007)

    # Controls remain in the .blend, but are excluded from the exported skin.
    bone("CTRL_foot" + suffix, ankle, toe, "board_pose", False)
    bone("CTRL_knee" + suffix, knee + Vector((0, -.5, 0)), knee + Vector((0, -.5, .09)), "root", False)
    bone("CTRL_hand" + suffix, wrist, hand_end, "root", False)
    bone("CTRL_elbow" + suffix, elbow + Vector((0, .4, 0)), elbow + Vector((0, .4, .09)), "root", False)

# One skinned mesh with deliberately assigned weights, no automatic heat binding.
bpy.ops.object.select_all(action="DESELECT")
for obj in parts:
    obj.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
body = bpy.context.object
body.name = "Skater_Mesh"
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.normals_make_consistent(inside=False) if hasattr(bpy.ops.mesh, "normals_make_consistent") else None
bpy.ops.object.mode_set(mode="OBJECT")

armature = bpy.data.armatures.new("Skater_Skeleton")
rig = bpy.data.objects.new("Skater_Rig", armature)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
body.select_set(False)
rig.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
for name, (head, tail, parent, deform) in bone_specs.items():
    edit = armature.edit_bones.new(name)
    edit.head, edit.tail = head, tail
    edit.use_deform = deform
    if parent:
        edit.parent = armature.edit_bones[parent]
bpy.ops.object.mode_set(mode="OBJECT")
rig.show_in_front = True
rig.display_type = "WIRE"
body.parent = rig
modifier = body.modifiers.new("Weighted humanoid deformation", "ARMATURE")
modifier.object = rig
modifier.use_deform_preserve_volume = False  # Match glTF/Godot linear skinning.

deform_collection = armature.collections.new("Deform skeleton")
control_collection = armature.collections.new("IK controls • move hands and feet")
finger_collection = armature.collections.new("Fingers • rotate to curl")
for b in armature.bones:
    target = control_collection if b.name.startswith("CTRL_") else deform_collection
    if any(b.name.startswith(f) for f in ("thumb", "index", "middle", "ring", "pinky")):
        target = finger_collection
    target.assign(b)
    b.color.palette = "THEME04" if b.name.endswith(".L") else ("THEME03" if b.name.endswith(".R") else "THEME02")
    rig.pose.bones[b.name].rotation_mode = "QUATERNION"

rig["arm_ik"] = 1.0
rig["leg_ik"] = 1.0
for prop in ("arm_ik", "leg_ik"):
    rig.id_properties_ui(prop).update(min=0, max=1, description="1: IK controls; 0: rotate deform bones directly (FK)")
rig["instructions"] = "Pose Mode: move CTRL_hand/foot; pole controls steer joints. Rotate finger bones. Pelvis moves body; root moves everything."


def drive_influence(constraint, prop):
    driver = constraint.driver_add("influence").driver
    variable = driver.variables.new()
    variable.name = "amount"
    variable.type = "SINGLE_PROP"
    variable.targets[0].id = rig
    variable.targets[0].data_path = f'["{prop}"]'
    driver.expression = "amount"


ik_constraints = []
for side in ("L", "R"):
    for limb, end, target, pole, prop in (
        ("leg", "shin", "foot", "knee", "leg_ik"),
        ("arm", "forearm", "hand", "elbow", "arm_ik"),
    ):
        suffix = "." + side
        constraint = rig.pose.bones[end + suffix].constraints.new("IK")
        constraint.name = f"{limb.title()} IK • {side}"
        constraint.target = rig
        constraint.subtarget = "CTRL_" + target + suffix
        constraint.pole_target = rig
        constraint.pole_subtarget = "CTRL_" + pole + suffix
        constraint.chain_count = 2
        constraint.use_stretch = False
        drive_influence(constraint, prop)
        # Calibrate pole roll against the authored rest joint, including mirrored limbs.
        expected = bone_specs[end + suffix][0]
        candidates = []
        for step in range(72):
            angle = -math.pi + step * math.tau / 72
            constraint.pole_angle = angle
            bpy.context.view_layer.update()
            actual = rig.pose.bones[end + suffix].head
            candidates.append(((actual - expected).length, angle))
        constraint.pole_angle = min(candidates)[1]
        ik_constraints.append(constraint)
        orient = rig.pose.bones[target + suffix].constraints.new("COPY_ROTATION")
        orient.name = "Follow IK control orientation"
        orient.target = rig
        orient.subtarget = "CTRL_" + target + suffix
        drive_influence(orient, prop)
bpy.context.view_layer.update()

# Simple visible control widgets, stored outside the export selection.
widgets = bpy.data.collections.new("Rig widgets (authoring only)")
scene.collection.children.link(widgets)
for kind, radius in (("hand", .075), ("foot", .10), ("pole", .045), ("root", .30)):
    mesh = bpy.data.meshes.new("WGT_" + kind)
    verts = [(radius * math.cos(i * math.tau / 24), 0, radius * math.sin(i * math.tau / 24)) for i in range(24)]
    mesh.from_pydata(verts, [(i, (i + 1) % 24) for i in range(24)], [])
    shape = bpy.data.objects.new("WGT_" + kind, mesh)
    widgets.objects.link(shape)
    shape.hide_render = True
    shape.hide_set(True)
    for pb in rig.pose.bones:
        match = (kind == "root" and pb.name == "root") or (pb.name.startswith("CTRL_" + kind))
        match = match or (kind == "pole" and (pb.name.startswith("CTRL_knee") or pb.name.startswith("CTRL_elbow")))
        if match:
            pb.custom_shape = shape
            pb.use_custom_shape_bone_size = False


def reset_pose():
    for pb in rig.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.scale = (1, 1, 1)


def offset(name, delta):
    pb = rig.pose.bones[name]
    pb.location = pb.bone.matrix_local.to_3x3().inverted() @ Vector(delta)


def orient_world(name, rotation):
    pb = rig.pose.bones[name]
    rest = pb.bone.matrix_local.to_quaternion()
    pb.rotation_quaternion = rest.inverted() @ rotation @ rest


def rotate_world(name, axis, angle):
    orient_world(name, Quaternion(axis, angle))


def pose_ride(depth=.085, sway=0, pitch=0.0, swing=0.0, twist=0.0, shift=0.0, arm_lift=None,
              front_slide=0.0):
    reset_pose()
    # In the ollie the hips take most of the crouch. The chest opens toward the
    # nose and tips slightly over the lead knee as the rear shoulder comes back.
    loaded = min(1.0, max(0.0, (depth - .085) / .255, abs(swing))) if arm_lift is not None else 0.0
    offset("pelvis", (-pitch * .08 + shift, .025 + depth * .35, -depth))
    rotate_world("pelvis", (0, 0, 1), twist)
    rotate_world("spine", (1, 0, 0), .12 + depth * .95 - loaded * .25)
    orient_world("chest", Quaternion((0, 0, 1), loaded * .28)
                 @ Quaternion((0, 1, 0), loaded * .10 + front_slide)
                 @ Quaternion((1, 0, 0), .06 + depth * .22 - loaded * .05))
    rotate_world("head", (0, 0, 1), 1.05 - twist * .65 - loaded * .10)
    rotate_world("board_pose", (0, 1, 0), -pitch)
    front_lift, rear_lift = arm_lift or (0.0, 0.0)
    for side, s, lift in (("L", 1, front_lift), ("R", -1, rear_lift)):
        lead = side == "L"
        # Foot targets inherit the deck's tilt between keys. The back shoe
        # stays on the tail while the lead sole slides toward the nose.
        slide = front_slide if lead else 0.0
        foot = Vector((s * .32 + slide, 0, .13))
        offset("CTRL_foot." + side, foot - bone_specs["CTRL_foot." + side][0])
        # Bend forward with the knees inside the stance instead of splaying
        # outward. Keep the rear knee following the noseward hip shift.
        knee_x = s * .42 + slide if lead else s * .42 - max(0.0, shift)
        knee = Vector((knee_x, -.62, .48))
        offset("CTRL_knee." + side, knee - bone_specs["CTRL_knee." + side][0])
        target = Vector((s * (.43 - depth * .1 + lift * .11) + swing * .04,
                         -.16 + sway * s - swing * (.08 if lead else .05),
                         .94 - depth * 1.05 + lift * .36 + swing * (.07 if lead else -.035)))
        if arm_lift is not None:
            # Bring the elbows toward the ribs as the hips sink. Keep a little
            # bend in the lead elbow and let the rear wrist hang by the thigh.
            elbow_tuck = Vector((-.12, 0, -.26)) if lead else Vector((.18, 0, -.43))
            offset("CTRL_elbow." + side, elbow_tuck * loaded)
            wrist_tuck = Vector((-.055, .04, 0)) if lead else Vector((.12, 0, -.065))
            target += wrist_tuck * loaded
            target.x += front_slide * (.25 if lead else .9)
            target.z += max(0.0, -swing) * (.065 if lead else .035)
        offset("CTRL_hand." + side, target - bone_specs["CTRL_hand." + side][0])
        for finger in ("index", "middle", "ring", "pinky"):
            for n in ("01", "02"):
                rotate_world(f"{finger}_{n}.{side}", (s * .8, 0, .6), .24)


def insert_pose(frame):
    # Author timing at 30 fps, bake IK at 60 fps to keep soles planted between keys.
    frame = 1 + (frame - 1) * 2
    for pb in rig.pose.bones:
        for prop in ("location", "rotation_quaternion", "scale"):
            pb.keyframe_insert(prop, frame=frame, group=pb.name)


# The whole trick spans one normalized flight: 0 is pop, 30 is apex, 60 is contact.
# Foot values are ankle targets in the pitched, unrolled board frame. X is
# noseward, -Y is the toe edge, and lift is sole clearance above the grip.
#                tick pitch°    lead X, Y, lift, yaw°, toe°       rear X, Y, lift, toe°
KICKFLIP_FEET = (
    ( 0,   0,      .32,   0,    0,   0,   0,                 -.32,   0,    0,   0),
    ( 7,  39,      .40,  -.014, 0,  17,  -4,                 -.32,   0,    0,   0),
    (13,  37,      .49,  -.032,.036,37, -15,                 -.31, .008,.090,  -8),
    (23,  16,      .83,  -.058,.31, 65,  -5,                 -.30, .015,.325,  -8),
    (30,   4,      .72,  -.048,.30, 59,  -2,                 -.30, .014,.305,  -5),
    (34,  -2,      .55,  -.031,.245,43,   0,                 -.31, .010,.185,  -2),
    (42,  -6,      .39,  -.012,.15, 17,   0,                 -.32,   0,    0,   0),
    (50,  -3,      .32,   0,    0,   0,   0,                 -.32,   0,    0,   0),
    (60,   0,      .32,   0,    0,   0,   0,                 -.32,   0,    0,   0),
)


def sample_kickflip_feet(tick):
    # Cubic Hermite interpolation with monotone slopes keeps a planted foot
    # still and avoids little stops at successive points of the same flick.
    keys = KICKFLIP_FEET
    i = next(i for i in range(len(keys) - 1) if tick <= keys[i + 1][0])
    first, last = keys[i:i + 2]
    length = last[0] - first[0]
    t = (tick - first[0]) / length

    def tangent(k, channel):
        if k == 0 or k == len(keys) - 1:
            return 0.0
        a, b, c = keys[k - 1:k + 2]
        before = (b[channel] - a[channel]) / (b[0] - a[0])
        after = (c[channel] - b[channel]) / (c[0] - b[0])
        return 2 * before * after / (before + after) if before * after > 0 else 0.0

    return tuple((1 - t)**2 * ((1 + 2*t) * first[j] + t * length * tangent(i, j))
                 + t*t * ((3 - 2*t) * last[j] + (t - 1) * length * tangent(i + 1, j))
                 for j in range(1, len(first)))


def author_flip(heel=False, scoop=False):
    # Open the hips toward the nose. The front knee leads, then the lower leg
    # unfolds down that line. Bring the knee pole back as the shoe finds grip.
    for tick, depth, arms, swing, hip_turn, shift in (
            ( 0, .34,  (0, 0),      -.75, -.060, -.030),
            ( 7, .26,  (.35, .25),   .35,  .270, -.035),
            (13, .23,  (.55, .38),   .48,  .535, -.045),
            (23, .205, (.59, .43),   .45,  .620, -.039),
            (30, .215, (.59, .43),   .42,  .570, -.017),
            (42, .245, (.49, .37),   .32,  .390,  .014),
            (50, .22,  (.36, .26),   .22,  .245,  .013),
            (60, .20,  (.27, .18),   .15,  .015,  .010)):
        pose_ride(depth, swing=swing, twist=hip_turn, shift=shift, arm_lift=arms)
        insert_pose(1 + tick / 2)

    previous = {}
    for tick in range(61):
        scene.frame_set(1 + tick)
        pitch, fx, fy, fz, yaw, front_toe, rx, ry, rz, rear_toe = sample_kickflip_feet(tick)
        # The flick leaves the grip after the nose rises. Return both ankles
        # to the same catch targets before the back shoe meets the bolts.
        phase = min(1, max(0, (tick - 9) / 13), max(0, (42 - tick) / 13))
        weight = phase * phase * (3 - 2 * phase)
        if heel:
            fy += .205 * weight
            fx -= .065 * weight
            yaw -= 48 * weight
            front_toe += 16 * weight
        if scoop:
            rx += .095 * weight
            ry += (-.19 if heel else .19) * weight
            rz += .10 * weight
            fx -= .155 * weight
            fz += .09 * weight
        nose = Quaternion((0, 1, 0), -math.radians(pitch))
        front_ankle = nose @ Vector((fx, fy, .13 + fz))
        rear_ankle = nose @ Vector((rx, ry, .13 + rz))
        # Bend in the vertical plane through the hip and front shoe so the knee
        # can straighten toward the nose without swinging around the ankle.
        hip = rig.pose.bones["thigh.L"].head
        ahead = Vector((front_ankle.x - hip.x, front_ankle.y - hip.y, 0)).normalized()
        kick_pole = hip + .65 * ahead + Vector((0, 0, .68))
        t = min(1, tick / 9, (60 - tick) / 15)
        knee_pole = Vector((.42, -.62, .48)).lerp(kick_pole, t*t * (3 - 2*t))
        offset("CTRL_knee.L", knee_pole - bone_specs["CTRL_knee.L"][0])
        rig.pose.bones["CTRL_knee.L"].keyframe_insert("location", frame=1 + tick, group="CTRL_knee.L")
        # From the flick to the rear catch the underside turns toward -Y first.
        t = min(1, max(0, (tick - 12) / 29))
        roll = -math.tau * t*t * (3 - 2*t)
        deck = nose @ Quaternion((1, 0, 0), roll)
        orient_world("board_pose", deck)
        for side, ankle, shoe_yaw, toe in (
                ("L", front_ankle, yaw, front_toe), ("R", rear_ankle, 0, rear_toe)):
            name = "CTRL_foot." + side
            shoe = nose @ Quaternion((0, 0, 1), math.radians(shoe_yaw)) @ Quaternion((1, 0, 0), math.radians(toe))
            # Foot controls inherit the deck. Cancel its transform before
            # keying the ankle and shoe in skater space, including upside down.
            offset(name, deck.inverted() @ ankle - bone_specs[name][0])
            orient_world(name, deck.inverted() @ shoe)
            rig.pose.bones[name].keyframe_insert("location", frame=1 + tick, group=name)
        for name in ("board_pose", "CTRL_foot.L", "CTRL_foot.R"):
            ctrl = rig.pose.bones[name]
            quat = ctrl.rotation_quaternion.copy()
            if name in previous:
                quat.make_compatible(previous[name])
            previous[name] = quat
            ctrl.rotation_quaternion = quat
            ctrl.keyframe_insert("rotation_quaternion", frame=1 + tick, group=name)


rig.animation_data_create()
for name in ("ride_idle", "ollie_charge", "ollie_charge_hold", "ollie_pop", "kickflip", "heelflip", "scoop_flip", "scoop_heel", "airborne", "landing", "heavy_landing", "grind", "fall", "crouch_preview", "rig_check"):
    rig.animation_data.action = None
    action = bpy.data.actions.new(name)
    rig.animation_data.action = action
    action.use_fake_user = True
    if name == "ride_idle":
        for frame, depth, sway in ((1, .085, 0), (16, .09, .008), (31, .095, 0), (46, .09, -.008), (61, .085, 0)):
            pose_ride(depth, sway)
            insert_pose(frame)
    elif name == "ollie_charge":
        for frame, depth, swing, twist, shift in (
                (1, .085, 0, 0, 0), (5, .13, -.10, -.015, -.008),
                (10, .25, -.45, -.04, -.022), (16, .34, -.75, -.06, -.03)):
            pose_ride(depth, swing=swing, twist=twist, shift=shift, arm_lift=(0, 0))
            insert_pose(frame)
    elif name == "ollie_charge_hold":
        # Quiet weight shifts keep the loaded stance alive without recharging.
        # First and last keys match the fully charged pose and pop anticipation.
        for frame, depth, sway, swing, twist, shift in (
                (1, .34, 0, -.75, -.06, -.03),
                (10, .35, .006, -.72, -.068, -.034),
                (19, .33, -.006, -.77, -.055, -.027),
                (28, .34, 0, -.75, -.06, -.03)):
            pose_ride(depth, sway=sway, swing=swing, twist=twist, shift=shift, arm_lift=(0, 0))
            insert_pose(frame)
    elif name == "ollie_pop":
        # Keep weight over the planted tail at the snap. Carry the hips
        # toward the front knee as the shoe guides the nose and the arms drop.
        for frame, depth, arms, pitch, swing, twist, shift, slide in (
                (1,  .34,  (0, 0),     0,   -.75, -.06,  -.030, 0),
                (2,  .30,  (.10, .01), .22, -.45, -.04,  -.042, .014),
                (3,  .255, (.36, .09), .51,  .05, -.005, -.050, .052),
                (4,  .28,  (.64, .22), .69,  .62,  .045, -.042, .084),
                (5,  .305, (.73, .36), .68,  .94,  .075, -.012, .107),
                (7,  .37,  (.66, .49), .53,  .83,  .095,  .028, .115),
                (9,  .42,  (.49, .39), .35,  .57,  .085,  .054, .092),
                (11, .43,  (.42, .25), .17,  .40,  .065,  .060, .049),
                (13, .42,  (.46, .22), 0,    .35,  .050,  .045, 0)):
            pose_ride(depth, pitch=pitch, swing=swing, twist=twist, shift=shift, arm_lift=arms,
                      front_slide=slide)
            insert_pose(frame)
    elif name in ("kickflip", "heelflip", "scoop_flip", "scoop_heel"):
        author_flip(heel=name in ("heelflip", "scoop_heel"), scoop=name.startswith("scoop"))
    elif name == "airborne":
        # Catch over the bolts. Extend the knees on the way down while the
        # hands finish their swing, meeting the first landing pose.
        for frame, depth, arms, swing, twist, shift in (
                (1, .42, (.46, .22), .35, .050, .045), (5, .37, (.40, .27), .30, .045, .050),
                (10, .28, (.34, .23), .23, .030, .030), (16, .20, (.27, .18), .15, .015, .010)):
            pose_ride(depth, swing=swing, twist=twist, shift=shift, arm_lift=arms)
            insert_pose(frame)
    elif name in ("landing", "heavy_landing"):
        # Absorb contact over several ticks. The wrists settle after the hips.
        for frame, depth, arms, swing, twist, shift in (
                (1, .20, (.27, .18), .15, .015, .010), (3, .27, (.22, .16), .28, .015, .020),
                (5, .35, (.16, .12), .30, -.015, .022), (6, .36, (.12, .09), .20, -.020, .018),
                (9, .26, (.06, .03), -.12, .010, .005), (13, .085, (0, 0), 0, 0, 0)):
            if name == "heavy_landing":
                depth += .09 * math.sin(math.pi * (frame - 1) / 12)**2
            pose_ride(depth, swing=swing, twist=twist, shift=shift, arm_lift=arms)
            insert_pose(frame)
    elif name == "grind":
        for frame, sway in ((1, -.012), (16, .012), (31, -.012)):
            pose_ride(.14, sway)
            for side, s in (("L", 1), ("R", -1)):
                target = Vector((s * .57, -.045 + sway, 1.125))
                offset("CTRL_hand." + side, target - bone_specs["CTRL_hand." + side][0])
            insert_pose(frame)
    elif name == "fall":
        for frame in (1, 31):
            pose_ride(.26)
            for side, s in (("L", 1), ("R", -1)):
                target = Vector((s * .28, -.28, 1.18))
                offset("CTRL_hand." + side, target - bone_specs["CTRL_hand." + side][0])
            insert_pose(frame)
    elif name == "crouch_preview":
        for frame, depth, swing, twist in ((1, .085, 0, 0), (16, .34, -.75, -.06), (31, .085, 0, 0)):
            pose_ride(depth, swing=swing, twist=twist, shift=twist * .5)
            insert_pose(frame)
    else:
        for frame in (1, 16, 31, 46, 61):
            reset_pose()
            if frame == 16:
                offset("CTRL_foot.L", (0, -.15, .22))
                offset("CTRL_hand.R", (-.03, -.18, .18))
            elif frame == 31:
                offset("CTRL_foot.R", (0, -.15, .22))
                offset("CTRL_hand.L", (.03, -.18, .18))
            elif frame == 46:
                pose_ride(.20)
            insert_pose(frame)

# Validate the actual evaluated rig before writing deliverables.
checks = []


def check(name, ok, **details):
    checks.append({"name": name, "ok": bool(ok), **details})
    if not ok:
        raise RuntimeError(f"Character validation failed: {name}: {details}")


deform_names = {b.name for b in armature.bones if b.use_deform}
check("all_vertices_weighted", all(v.groups for v in body.data.vertices), vertices=len(body.data.vertices))
check("normalized_weights", all(abs(sum(g.weight for g in v.groups) - 1) < 1e-5 for v in body.data.vertices))
check("only_deform_bone_weights", all(g.name in deform_names for g in body.vertex_groups))
check("maximum_four_influences", max(len(v.groups) for v in body.data.vertices) <= 4)
check("humanoid_bones", all(n in deform_names for n in ("pelvis", "head", "hand.L", "hand.R", "foot.L", "foot.R")))
check("feet_at_ground", abs(min(v.co.z for v in body.data.vertices)) < .001)
check("identity_mesh_transform", all(abs(v - 1) < 1e-6 for v in body.scale) and body.location.length < 1e-6)
height = max(v.co.z for v in body.data.vertices)

def evaluated_positions():
    bpy.context.view_layer.update()
    evaluated = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    positions = [v.co.copy() for v in mesh.vertices]
    evaluated.to_mesh_clear()
    return positions

rig.animation_data.action = bpy.data.actions["rig_check"]
scene.frame_set(1)
baseline = evaluated_positions()
scene.frame_set(31)
raised = evaluated_positions()
check("mesh_deforms_with_controls", max((a - b).length for a, b in zip(baseline, raised)) > .15)
for action in bpy.data.actions:
    rig.animation_data.action = action
    for frame in range(1, int(action.frame_range[1]) + 1):
        scene.frame_set(frame)
        evaluated_positions()
        for side in ("L", "R"):
            for end, control in (("shin", "foot"), ("forearm", "hand")):
                error = (rig.pose.bones[end + "." + side].tail - rig.pose.bones["CTRL_" + control + "." + side].head).length
                check(f"{action.name}:{frame}:{end}.{side}:IK", error < .035, error=error)
        check(f"{action.name}:{frame}:finite", all(math.isfinite(x) for p in evaluated_positions() for x in p))

# Measure the evaluated deform skeleton, not the authored IK control keys.
def action_matrices(action, tick):
    rig.animation_data.action = bpy.data.actions[action]
    scene.frame_set(1 + tick)
    return [rig.pose.bones[b].matrix.copy() for b in sorted(deform_names)]


for endpoint, neighbor, neighbor_tick in ((0, "ollie_charge", 30), (60, "airborne", 30)):
    kick = action_matrices("kickflip", endpoint)
    adjacent = action_matrices(neighbor, neighbor_tick)
    difference = max(abs(a[row][col] - b[row][col]) for a, b in zip(kick, adjacent)
                     for row in range(4) for col in range(4))
    check(f"kickflip:join_{neighbor}", difference < .0001, max_matrix_difference=difference)

rig.animation_data.action = bpy.data.actions["kickflip"]
pitch_angles, roll_angles, sole_positions, sole_normals, deck_normals = [], [], [], [], []
max_heading_drift = max_marker_translation = 0.0
for tick in range(61):
    scene.frame_set(1 + tick)
    board = rig.pose.bones["board_pose"]
    rotation = board.matrix.to_quaternion() @ board.bone.matrix_local.to_quaternion().inverted()
    nose = rotation @ Vector((1, 0, 0))
    grip = rotation @ Vector((0, 0, 1))
    max_heading_drift = max(max_heading_drift, abs(nose.y))
    max_marker_translation = max(max_marker_translation, board.head.length)
    pitch_angles.append(math.degrees(math.atan2(nose.z, nose.x)))
    roll_angles.append(math.degrees(math.atan2(-grip.y, grip.dot(nose.cross(Vector((0, 1, 0)))))))
    deck_normals.append(grip)
    positions, normals = [], []
    for side, sign in (("L", 1), ("R", -1)):
        foot = rig.pose.bones["foot." + side]
        deform = foot.matrix @ foot.bone.matrix_local.inverted()
        positions.append(deform @ Vector((sign * .14, -.069, 0)))  # center of actual sole
        normals.append(deform.to_quaternion() @ Vector((0, 0, 1)))
    sole_positions.append(positions)
    sole_normals.append(normals)

steps = [(b - a + 180) % 360 - 180 for a, b in zip(roll_angles, roll_angles[1:])]
check("kickflip:one_continuous_longitudinal_turn", abs(sum(steps) + 360) < .01
      and min(steps) > -20 and max(steps) < .01 and max_heading_drift < .001
      and max_marker_translation < .001, total_degrees=sum(steps), largest_step_deg=-min(steps))
check("kickflip:nose_rises_before_flick", pitch_angles[7] > 35 and abs(roll_angles[7]) < .01)
check("kickflip:underside_faces_camera_then_sky", -deck_normals[23].y < -.8 and -deck_normals[27].z > .95)
# Undo the board's pitch to measure the flick against its nose and toe edge.
def unpitched_front(tick):
    return Quaternion((0, 1, 0), math.radians(pitch_angles[tick])) @ sole_positions[tick][0]


flick = sole_positions[23][0]
check("kickflip:noseward_flick", .66 < flick.x < .80 and -.15 < flick.y < 0
      and unpitched_front(42).x < .44, flick_m=list(flick), return_x_m=unpitched_front(42).x)
front, rear = sole_positions[27]
truck_clearance = min(front.dot(-deck_normals[27]), rear.dot(-deck_normals[27]))
check("kickflip:both_shoes_clear_inverted_deck", truck_clearance > .20
      and min(n.z for n in sole_normals[27]) > .90, height_above_inverted_grip_m=truck_clearance)
front, rear = sole_positions[42]
check("kickflip:rear_catches_first", -9 < pitch_angles[42] < -3
      and front.dot(deck_normals[42]) > .075 and abs(rear.dot(deck_normals[42])) < .003
      and abs(rear.x + .32) < .015, front_gap_m=front.dot(deck_normals[42]))
check("kickflip:both_soles_stay_over_bolts", all(
    abs(pos.dot(deck_normals[tick])) < .003 and abs(pos.x - sign * .32) < .015
    for tick in range(50, 61) for sign, pos in zip((1, -1), sole_positions[tick])))

# Export only the skinned character; constraints are sampled into deform bones.
rig.animation_data.action = bpy.data.actions["ride_idle"]
scene.frame_set(1)
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.export_scene.gltf(filepath=str(EXPORT), export_format="GLB", use_selection=True,
                          export_yup=True, export_animations=True, export_animation_mode="ACTIONS",
                          export_force_sampling=True, export_def_bones=True,
                          export_skins=True, export_influence_nb=4, export_leaf_bone=False,
                          export_rest_position_armature=True, export_cameras=False, export_lights=False)

# A separate studio collection provides a useful, editable presentation scene.
studio = bpy.data.collections.new("Studio (not exported)")
scene.collection.children.link(studio)


def to_studio(obj):
    for collection in list(obj.users_collection):
        collection.objects.unlink(obj)
    studio.objects.link(obj)
    return obj


floor_mat = material("Studio / midnight blue", (.018, .032, .05))
bpy.ops.mesh.primitive_plane_add(size=200)
floor = to_studio(bpy.context.object)
floor.name = "Studio floor"
floor.data.materials.append(floor_mat)
floor.location.z = -.012


def aim(obj, point):
    obj.rotation_euler = (Vector(point) - obj.location).to_track_quat("-Z", "Y").to_euler()


def light(name, location, power, color, size):
    data = bpy.data.lights.new(name, "AREA")
    data.energy, data.color, data.shape, data.size = power, color, "DISK", size
    obj = bpy.data.objects.new(name, data)
    studio.objects.link(obj)
    obj.location = location
    aim(obj, (0, 0, .9))


light("Key / warm softbox", (3, -4, 5), 550, (1, .83, .66), 4)
light("Fill / cool softbox", (-3, -2, 2.5), 350, (.58, .76, 1), 3)
light("Rim / high rear", (1, 3, 4), 750, (.6, 1, .93), 2.5)
scene.world.color = (.12, .12, .12)
camera_data = bpy.data.cameras.new("Character portrait")
camera = bpy.data.objects.new("Character portrait", camera_data)
studio.objects.link(camera)
camera.location = (2.7, -5, 2.3)
aim(camera, (0, 0, .86))
camera_data.type = "ORTHO"
camera_data.ortho_scale = 2.23
scene.camera = camera
scene.render.engine = "CYCLES"
scene.cycles.samples = 32
scene.cycles.use_denoising = True
scene.render.resolution_x = 1000
scene.render.resolution_y = 1000
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "AgX"

# Save in Pose Mode, on a ready-to-edit ride pose. Native drivers need no scripts.
rig.animation_data.action = bpy.data.actions["ride_idle"]
scene.frame_set(1)
bpy.ops.object.select_all(action="DESELECT")
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="POSE")
for pb in rig.pose.bones:
    pb.select = False
rig.pose.bones["CTRL_hand.L"].select = True
armature.bones.active = armature.bones["CTRL_hand.L"]
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == "VIEW_3D":
            area.spaces.active.region_3d.view_distance = 3.1
            area.spaces.active.region_3d.view_location = (0, 0, .88)
            area.spaces.active.region_3d.view_rotation = camera.rotation_euler.to_quaternion()
            area.spaces.active.shading.type = "MATERIAL"
            area.spaces.active.shading.type = "SOLID"
            area.spaces.active.shading.color_type = "MATERIAL"
            area.spaces.active.overlay.show_floor = False

notes = bpy.data.texts.new("START HERE • SideSkate skater")
notes.write("""SIDESKATE / ORIGINAL SKATER

Pose Mode is already active. Move (G) CTRL_hand.L/R and CTRL_foot.L/R.
Move CTRL_elbow/knee to steer the bend. Rotate (R) hand/foot controls.
Move pelvis to crouch; root moves the entire character.
Finger bones have two joints each. No facial animation rig is included.
Object custom properties arm_ik and leg_ik: 1 = IK; 0 = FK.
Gameplay clips: ride_idle, ollie_charge, ollie_charge_hold, ollie_pop, kickflip, heelflip, scoop_flip, scoop_heel, airborne, landing, heavy_landing, grind, fall.
Authoring previews: crouch_preview and rig_check.
Height: approximately 1.74 m; feet at origin; Blender -Y forward / +Z up.
GLB contains the mesh, materials, deform skeleton and baked preview clips.
The source studio and control widgets are excluded from that export.
Gameplay position and board motion remain owned by the game simulation.
Rebuild recipe: tools/art/build_skater.py. Rebuilding replaces generated files;
save a separate .blend for hand edits you want to retain.
""")
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "ssk_skater.blend"))

for label, action_name, frame in (("preview", "ride_idle", 1), ("crouch", "crouch_preview", 31), ("rig_check", "rig_check", 31)):
    rig.animation_data.action = bpy.data.actions[action_name]
    scene.frame_set(frame)
    scene.render.filepath = str(SOURCE / f"ssk_skater_{label}.png")
    bpy.ops.render.render(write_still=True)

body.data.calc_loop_triangles()
report = {"completed": True, "blender": bpy.app.version_string,
          "blend": str((SOURCE / "ssk_skater.blend").relative_to(ROOT)), "glb": str(EXPORT.relative_to(ROOT)),
          "vertices": len(body.data.vertices), "triangles": len(body.data.loop_triangles),
          "materials": len(body.data.materials), "deform_bones": len(deform_names),
          "control_bones": len(armature.bones) - len(deform_names), "height_m": height,
          "actions": [a.name for a in bpy.data.actions], "checks": checks,
          "failed": sum(not c["ok"] for c in checks)}
(SOURCE / "validation.json").write_text(json.dumps(report, indent=2) + "\n")
print("CHARACTER_BUILD_COMPLETE", json.dumps({k: v for k, v in report.items() if k != "checks"}))
