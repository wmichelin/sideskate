"""Build the slashFM skateboarding character with Blender 5.0+.

Run from the repository root:
  blender -b --factory-startup --python-exit-code 1 --python tools/art/build_skater.py
The editable source and studio live in art/characters; only the GLB is
imported by Godot. No runtime scene is changed by this asset build.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Quaternion, Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art/characters"
EXPORT = ROOT / "assets" / "street/street_skater.glb"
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
    "strand": material("Highlights", (.079, .042, .035)),
    "band": material("HatBand", (.005, .218, .193)),
    "hair": material("Hair", (.046, .020, .017)),
    "freckle": material("Freckle", (.203, .053, .023)),
    "gold": material("Brass", (.98, .51, .035)),
    "shoe": material("Shoes", (.028, .044, .071)),
    "jacket": material("Hoodie", (.96, .149, .033)),
    "trim": material("Ribbing", (0.32, 0.057, 0.025)),
    "pants": material("Cargo", (0.028, 0.045, 0.062)),
    "seam": material("Pocket", (0.062, 0.09, 0.115)),
    "teal": material("Headwear", (.009, .37, .33)),
    "skin": material("Skin", (.67, .303, .148)),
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

# Broad, gathered streetwear silhouette. The panels share ring coordinates and
# weights so the bands stay flush when the rider twists into a trick.
def banded_loft(name, rows, fabrics, segments=16, axis=None):
    obj = rings(name, rows, M[fabrics[0]], segments, axis)
    for i, fabric in enumerate(fabrics):
        mat = M[fabric]
        if mat.name not in obj.data.materials:
            obj.data.materials.append(mat)
        for j in range(segments):
            obj.data.polygons[i * segments + j].material_index = obj.data.materials.find(mat.name)
    obj.data.polygons[len(obj.data.polygons) - 1].material_index = obj.data.materials.find(M[fabrics[-1]].name)
    return obj


pelvis = {"pelvis": 1}
spine = {"spine": 1}
chest = {"chest": 1}
head = {"head": 1}
banded_loft("Pullover", [
    ((0, 0, .855), .191, .130, pelvis),
    ((0, 0, .899), .201, .136, pelvis),
    ((0, 0, .923), .227, .156, pelvis),
    ((0, 0, .955), .226, .158, {"pelvis": .7, "spine": .3}),
    ((0, 0, 1.045), .210, .148, spine),
    ((0, 0, 1.154), .220, .151, {"spine": .35, "chest": .65}),
    ((0, 0, 1.270), .248, .141, chest),
    ((0, 0, 1.324), .218, .117, chest),
    ((0, 0, 1.356), .106, .096, chest),
], ["trim"] + ["jacket"] * 7, 20)
rings("Trouser seat", [((0, 0, .758), .172, .112, pelvis),
                       ((0, 0, .85), .195, .128, pelvis),
                       ((0, 0, .92), .156, .104, pelvis)], M["pants"], 16)
between("Neck", (0, 0, 1.33), (0, 0, 1.465), .065, M["skin"], "neck")
# Folded hood, lining and drawcords.
ellipsoid("Hood", (0, .112, 1.282), (.188, .107, .142), M["jacket"], "chest")
rings("Hood opening", [
    ((0, .025, 1.310), .132, .116, chest),
    ((0, .035, 1.355), .167, .141, chest),
    ((0, .036, 1.398), .143, .119, chest),
    ((0, .036, 1.401), .097, .090, chest),
], M["trim"], 20)
for s in (-1, 1):
    between("Rolled neckline", (s*.127, .036, 1.372), (s*.014, -.119, 1.304),
            .052, M["jacket"], "chest", .033)
    end = (s*.077, -.147, 1.224 + s*.013)
    between("Hood cord", (s*.064, -.127, 1.325), end, .005, M["cream"], "chest")
    between("Cord tip", end, Vector(end) - Vector((0, 0, .018)), .006, M["ink"], "chest")


def flash(name, origin, scale, fabric, bone, rear=False):
    # Skewed S, cut from one continuous lightning bolt.
    outline = [(-5, -5), (0, -1), (-5, -1), (-1, 5), (6, 5),
               (0, 1), (5, 1), (1, -5)]
    sign = -1 if rear else 1
    verts = [Vector(origin) + Vector((x*scale*sign, depth, z*scale))
             for depth in (0, .024*sign if scale > .007 else .009*sign) for x, z in outline]
    faces = [tuple(range(8)), tuple(reversed(range(8, 16)))]
    faces += [(i, i+8, (i+1)%8+8, (i+1)%8) for i in range(8)]
    mesh_part(name, verts, faces, M[fabric], bone)


flash("Chest print", (0, -.154, 1.211), .010, "cream", "chest")
flash("Back print", (0, .156, 1.109), .016, "cream", "spine")

# A continuous cheek-to-jaw contour, with graphic eyes and a crooked smile.
rings("Face", [
    ((0, -.042, 1.395), .049, .054, head),
    ((0, -.029, 1.413), .081, .085, head),
    ((0, -.013, 1.461), .117, .109, head),
    ((0, -.005, 1.515), .134, .119, head),
    ((0, 0, 1.581), .139, .123, head),
    ((0, 0, 1.634), .124, .110, head),
    ((0, 0, 1.673), .072, .071, head),
], M["skin"], 20)
ellipsoid("Nose", (0, -.121, 1.484), (.019, .020, .016), M["skin"], "head", 10, 6)
between("Smile", (-.023, -.118, 1.449), (.015, -.122, 1.446), .0035, M["ink"], "head")
between("Smile corner", (.015, -.122, 1.446), (.034, -.117, 1.455), .0035, M["ink"], "head", .002)
for s in (-1, 1):
    ellipsoid("Ear", (s*.132, -.010, 1.493), (.029, .028, .039), M["skin"], "head", 12, 6)
    ellipsoid("Stud", (s*.152, -.026, 1.473), (.009, .009, .009), M["gold"], "head", 8, 4)
    ellipsoid("Eye", (s*.054, -.113, 1.521), (.014, .009, .022), M["ink"], "head", 12, 6)
    ellipsoid("Catchlight", (s*.054+.003, -.121, 1.529), (.004, .003, .005), M["eye"], "head", 8, 4)
    between("Brow", (s*.029, -.121, 1.556), (s*.072, -.105, 1.567), .007, M["ink"], "head", .008)
    between("Brow tip", (s*.072, -.105, 1.567), (s*.088, -.092, 1.562), .008, M["ink"], "head", .003)
    for x, z in ((.066, 1.484), (.083, 1.491), (.089, 1.478)):
        y = -.010 - .113 * math.sqrt(1 - (x/.126)**2)
        ellipsoid("Freckle", (s*x, y, z), (.0037, .004, .0037), M["freckle"], "head", 8, 4)

# Stitched kangaroo pocket. The lip follows the lower torso through the crouch.
rings("Pouch", [
    ((0, -.134, .935), .149, .035, {"pelvis": .76, "spine": .24}),
    ((0, -.140, .963), .146, .034, {"pelvis": .60, "spine": .40}),
    ((0, -.139, 1.036), .089, .030, spine),
    ((0, -.136, 1.050), .086, .024, spine),
], M["jacket"], 16)
for s in (-1, 1):
    rings("Pocket welt", [
        ((s*.136, -.151, .956), .009, .009, {"pelvis": .65, "spine": .35}),
        ((s*.086, -.151, 1.038), .009, .009, spine),
    ], M["trim"], 8)
    ellipsoid("Ear fold", (s*.145, -.030, 1.497), (.012, .009, .019), M["freckle"], "head", 10, 6)
    between("Hood eyelet", (s*.064, -.126, 1.325), (s*.064, -.136, 1.325), .009, M["gold"], "chest")
block("Hem tag", (-.142, -.102, .881), (.033, .016, .041), M["cream"], "pelvis", .004)

options = {}
base_count = len(parts)


def finish_option(name):
    options[name] = parts[base_count:]
    del parts[base_count:]


rings("Beanie", [
    ((0, .011, 1.598), .158, .146, head),
    ((0, .014, 1.666), .155, .144, head),
    ((0, .021, 1.709), .124, .112, head),
    ((0, .027, 1.732), .075, .071, head),
    ((0, .031, 1.738), .027, .023, head),
], M["teal"], 20)
rings("Folded brim", [
    ((0, .007, 1.589), .154, .140, head),
    ((0, .007, 1.598), .169, .154, head),
    ((0, .007, 1.651), .169, .154, head),
    ((0, .007, 1.662), .156, .143, head),
], M["teal"], 24)
block("Woven label", (0, -.147, 1.625), (.059, .009, .050), M["cream"], "head", .004)
flash("Label logo", (0, -.153, 1.625), .0036, "ink", "head")

for i in range(28):
    a = math.tau * i / 28
    x, y = .169*math.cos(a), .007+.154*math.sin(a)
    if y > -.14 or abs(x) > .032:
        between("Knit", (x, y, 1.602), (x, y, 1.650), .0024, M["band"], "head")
finish_option("Beanie")

for reverse in (False, True):
    rings("Five panel", [
        ((0, .008, 1.586), .165, .149, head),
        ((0, .008, 1.613), .167, .151, head),
        ((0, .015, 1.680), .154, .142, head),
        ((0, .029, 1.718), .102, .103, head),
        ((0, .030, 1.730), .046, .047, head),
    ], M["teal"], 20)
    ellipsoid("Button", (0, .030, 1.730), (.017, .017, .008), M["cream"], "head", 10, 4)
    ellipsoid("Bill", (0, -.142, 1.593), (.147, .104, .012), M["teal"], "head", 20, 6)
    flash("Cap logo", (0, -.144, 1.646), .006, "cream", "head")
    for side in (-1, 1):
        ellipsoid("Vent", (side*.161, .008, 1.644), (.005, .009, .009), M["band"], "head", 8, 4)
    if reverse:
        for obj in parts[base_count:]:
            for v in obj.data.vertices:
                v.co.x *= -1
                v.co.y = .016 - v.co.y
        block("Snap closure", (0, -.143, 1.603), (.106, .016, .025), M["band"], "head", .005)
        for x in (-.034, -.017, 0, .017, .034):
            ellipsoid("Snap", (x, -.152, 1.603), (.004, .003, .004), M["cream"], "head", 8, 4)
    finish_option("Backwards" if reverse else "Cap")

rings("Bucket hat", [
    ((0, .009, 1.574), .217, .199, head),
    ((0, .009, 1.586), .219, .201, head),
    ((0, .009, 1.613), .170, .155, head),
    ((0, .013, 1.709), .153, .143, head),
    ((0, .013, 1.722), .139, .126, head),
], M["teal"], 24)
rings("Ribbon", [((0, .009, 1.615), .171, .156, head),
                 ((0, .010, 1.645), .166, .153, head)], M["band"], 24)
flash("Bucket logo", (0, -.148, 1.632), .003, "cream", "head")
finish_option("Bucket")

# The hairline and nape remain visible under every hat. Bare heads add a
# separate crown, so even the fullest hairstyle fits beneath the cap bill.
def lock(center, radii, accent=False):
    ellipsoid("Lock", center, radii, M["strand" if accent else "hair"], "head", 9, 6)


def hairline(short=False):
    rings("Hairline", [
        ((0, .073, 1.465 if short else 1.429), .094, .059, head),
        ((0, .058, 1.510), .134, .085, head),
        ((0, .034, 1.556), .146, .109, head),
        ((0, .003, 1.595), .146, .134, head),
        ((0, .008, 1.620), .142, .130, head),
    ], M["hair"], 20)


def crown():
    rings("Crown", [
        ((0, .008, 1.601), .146, .134, head),
        ((0, .007, 1.649), .134, .123, head),
        ((0, .007, 1.685), .083, .082, head),
        ((0, .007, 1.694), .038, .037, head),
    ], M["hair"], 20)


hairline(True)
for side in (-1, 1):
    lock((.131*side, -.040, 1.544), (.015, .023, .042))
finish_option("Crop")
crown()
for i in range(7):
    x = (i-3)*.034
    between("Sweep", (x-.021, -.093+x*x*2, 1.584+.018*(i%3)),
            (x+.023, -.017, 1.702-.028*abs(i-4)/4), .017, M["hair"], "head", .038)
finish_option("CropTop")

hairline()
# Staggered clusters break up the outline from the temples to the nape.
for row in range(2):
    for i in range(15):
        a = -2.18 + i*.31 + row*.07
        z = 1.523 - .063*math.cos(a) + row*.049 + .011*math.sin(i*4)
        lock((.132*math.sin(a), .122*math.cos(a)+.011, min(z, 1.552)),
             (.038, .037, .039+.006*(i%2)), (i+row)%5 == 2)
for i in range(6):
    x = (i-2.5)*.038
    lock((x, -.115+x*x*2.9, 1.586+.009*math.sin(i*5)), (.029, .026, .025))
finish_option("Curls")
crown()
for row, count in enumerate((17, 14, 9, 4)):
    for i in range(count):
        a = i*math.tau/count+row*.24
        radius = (.132, .117, .080, .033)[row] + .008*math.cos(7*i+row)
        z = (1.611, 1.655, 1.683, 1.693)[row] + .013*math.sin(4*i+row)
        lock((radius*math.sin(a), radius*math.cos(a)+.009, z),
             (.042+.005*(i%3), .044, .043), (i+row)%6 == 0)
finish_option("CurlsTop")

hairline()
for i in range(17):
    a = -2.20 + i*.275
    x, y = math.sin(a), math.cos(a)
    end = 1.375 + .063*abs(x) + .023*(i%3)
    rings("Layer", [
        ((.181*x, .172*y+.023, end), .008, .012, head),
        ((.142*x, .140*y+.013, end+.075), .038, .032, head),
        ((.121*x, .112*y+.009, 1.601), .035, .032, head),
    ], M["strand" if i%4 == 1 else "hair"], 8)
finish_option("Shag")
crown()
for i in range(8):
    x = (i-3.5)*.031
    between("Bangs", (x-.037, -.131+x*x*3, 1.544+.042*(i%3)/2),
            (x+.023, -.032, 1.680), .006, M["hair"], "head", .054)
finish_option("ShagTop")

hairline()
for i in range(11):
    a = -1.87 + i*.374
    # Two interwoven tapered strands with a small brass cuff at each end.
    for side in (-1, 1):
        braid = []
        for j in range(13):
            x = (.132+j*.0045)*math.sin(a)
            y = .012+(.136+j*.0055)*math.cos(a)
            angle = a + j*math.pi*.62
            r = .0175 - .0005*j
            braid.append(((x+side*.010*math.sin(angle), y+side*.010*math.cos(angle),
                           1.583-j*.020+.012*(i%3)), r, r, head))
        rings("Plait", list(reversed(braid)), M["hair" if side < 0 else "strand"], 7)
    z = 1.352+.012*(i%3)
    between("Braid tie", (x, y, z), (x, y, z+.015), .023, M["gold"], "head")
finish_option("Braids")
crown()
for i in range(7):
    a = (i-3)*.386
    for j in range(10):
        b = .235+j*.295
        lock((.138*math.sin(a)+.005*(-1)**j, -.127*math.cos(b)+.008,
              1.590+.116*math.cos(a)*math.sin(b)), (.026, .033, .024), j%3 == 0)
finish_option("BraidsTop")

hairline()
for side in (-1, 1):
    between("Tendril", (.122*side, -.064, 1.585), (.136*side, -.082, 1.445),
            .021, M["hair"], "head", .005)
lock((0, .145, 1.508), (.066, .054, .054))
between("Hair tie", (0, .166, 1.511), (0, .188, 1.513), .053, M["gold"], "head")
rings("Ponytail", [
    ((.053, .277, 1.247), .012, .022, head),
    ((.014, .258, 1.333), .064, .052, head),
    ((0, .241, 1.446), .073, .059, head),
    ((0, .213, 1.525), .058, .049, head),
    ((0, .196, 1.548), .029, .026, head),
], M["hair"], 12)
finish_option("Ponytail")
crown()
for i in range(5):
    x = (i-2)*.043
    lock((x, -.030, 1.640-x*x*2), (.046, .100, .061), i == 1)
finish_option("PonytailTop")

for s in (-1, 1):
    block("Frame", (s*.064, -.131, 1.520), (.109, .023, .067), M["ink"], "head", .011)
    block("Lens", (s*.064, -.143, 1.520), (.087, .006, .048), M["shoe"], "head", .003)
    between("Glint", (s*.064, -.147, 1.538), (s*.064-.024, -.147, 1.510),
            .004, M["eye"], "head")
    between("Temple", (s*.107, -.129, 1.542), (s*.143, 0, 1.530), .009, M["ink"], "head")
block("Bridge", (0, -.135, 1.534), (.031, .014, .014), M["ink"], "head", .003)
finish_option("Shades")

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
    rings("Cargo leg" + suffix, [
        (ankle + Vector((0, 0, -.005)), .078, .089, {shin: 1}),
        (ankle.lerp(knee, .105), .096, .108, {shin: 1}),
        (ankle.lerp(knee, .17), .081, .094, {shin: 1}),
        (ankle.lerp(knee, .23), .090, .102, {shin: 1}),
        (ankle.lerp(knee, .75), .092, .106, {shin: .9, thigh: .1}),
        (knee, .097, .112, {shin: .5, thigh: .5}),
        (knee.lerp(hip, .20), .098, .113, {shin: .1, thigh: .9}),
        (knee.lerp(hip, .75), .114, .130, {thigh: 1}),
        (hip, .109, .110, {thigh: .75, "pelvis": .25}),
    ], M["pants"], 14)
    block("Cargo pocket", (s*.211, -.021, .694), (.047, .150, .151), M["seam"], thigh, .016)
    block("Pocket flap", (s*.230, -.021, .748), (.021, .156, .042), M["pants"], thigh, .008)
    block("Pocket tab", (s*.243, -.060, .729), (.007, .024, .044), M["gold"], thigh, .003)

    def shoe(y, z, width, length):
        return ((s*.14, y, z), width, length, {foot: 1})

    banded_loft("Skate shoe", [
        shoe(-.069, 0, .072, .141), shoe(-.069, .010, .081, .150),
        shoe(-.069, .020, .081, .150), shoe(-.069, .046, .080, .150),
        shoe(-.069, .052, .078, .148), shoe(-.068, .079, .077, .143),
        shoe(-.054, .098, .073, .124), shoe(-.012, .135, .068, .085),
        shoe(-.004, .154, .067, .073),
    ], ["rubber", "rubber", "cream", "ink", "shoe", "shoe", "shoe", "shoe"], 16)
    block("Heel pull", (s*.14, .068, .110), (.043, .018, .062), M["cream"], foot, .005)
    block("Tongue patch", (s*.14, -.110, .125), (.046, .035, .013), M["gold"], foot, .004)
    for j in (-1, 1):
        between("Shoe stripe", (s*.14+j*.064, .023, .102), (s*.14+j*.077, -.081, .068),
                .012, M["cream"], foot)
    for i in range(3):
        between("Lace", (s*.14-.039, -.092-i*.025, .134-i*.012),
                (s*.14+.039, -.092-i*.025, .134-i*.012), .006, M["cream"], foot)

    # Bring the entire arm chain in with the smaller Street chest, keeping
    # bone lengths, hand proportions and the authored contact targets.
    inset = .035
    shoulder = Vector((s * (.219-inset), 0, 1.303))
    # In Blender +Y is heel-side. The elbow sits behind the shoulder–wrist
    # line so flexing brings the forearm toward the front of the body.
    elbow = Vector((s * (.391-inset), .025, 1.124))
    wrist = Vector((s * (.524-inset), -.025, .965))
    hand_end = Vector((s * (.573-inset), -.027, .902))
    clavicle, upper, lower, hand = (n + suffix for n in ("clavicle", "upper_arm", "forearm", "hand"))
    bone(clavicle, (s * .07, 0, 1.31), shoulder, "chest")
    bone(upper, shoulder, elbow, clavicle)
    bone(lower, elbow, wrist, upper)
    bone(hand, wrist, hand_end, lower)
    arm_axis = wrist - shoulder
    banded_loft("Dropped shoulder" + suffix, [
        (shoulder.lerp(elbow, -.27), .049, .046, {clavicle: 1}),
        (shoulder, .105, .098, {upper: .45, clavicle: .55}),
        (shoulder.lerp(elbow, .26), .111, .106, {upper: 1}),
        (shoulder.lerp(elbow, .40), .103, .100, {upper: 1}),
        (shoulder.lerp(elbow, .54), .098, .095, {upper: 1}),
        (shoulder.lerp(elbow, .62), .096, .093, {upper: 1}),
        (shoulder.lerp(elbow, .79), .090, .087, {upper: .9, lower: .1}),
        (elbow, .084, .083, {upper: .5, lower: .5}),
        (elbow.lerp(wrist, .29), .088, .081, {lower: 1}),
        (elbow.lerp(wrist, .69), .073, .068, {lower: 1}),
        (elbow.lerp(wrist, .80), .064, .062, {lower: 1}),
        (elbow.lerp(wrist, .84), .047, .046, {lower: 1}),
        (wrist, .043, .042, {lower: 1}),
    ], ["jacket"]*3 + ["cream", "jacket", "trim"] + ["jacket"]*5 + ["trim"], 14, arm_axis)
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

# Reuse the rig and its gameplay clips. Recut the silhouette in bind space.
for obj in list(parts):
    if obj.name.startswith(("Hood", "Rolled neckline", "Cord tip", "Pouch", "Pocket",
                            "Cargo pocket", "Chest print", "Back print", "Dropped shoulder",
                            "Smile", "Eye", "Catchlight", "Brow", "Freckle", "Nose", "Hem tag",
                            "Cargo leg", "Trouser seat", "Pullover", "Stud")):
        parts.remove(obj)
        bpy.data.objects.remove(obj, do_unlink=True)
# A dropped hem and low rise, with folds following the animated joints.
segments = 40

def garment(name, rows, mat, axis=None):
    jeans = mat == M["pants"]
    obj = rings(name, rows, mat, segments, axis)
    mesh = obj.data
    coords = mesh.uv_layers.new(name="UVMap")
    for vertex in mesh.vertices:
        row, col = divmod(vertex.index, segments)
        angle = col * math.tau / segments
        t = row / (len(rows) - 1)
        radial = vertex.co - Vector(rows[row][0])
        if jeans:
            wave = math.sin(3 * angle + row * .93)
            vertex.co.z += (.009 + .012 * (1 - t)) * wave
            fold = .045*math.sin(6*angle+t) + .035*math.cos(11*angle-4*t)
            fold += .055*math.cos(angle*3 + 1.5*row)*(1-t)
        else:
            fold = (.055*math.cos(7*angle+3*t) + .045*math.sin(12*angle-4*t))*(1-t)
            if axis is None:
                vertex.co.z += (.019*math.cos(angle) + .011*math.sin(angle*4 + 5*t))*(1-t)
        vertex.co += radial * fold
    for poly in mesh.polygons:
        poly.use_smooth = len(poly.vertices) == 4
        wrap = any(i % segments == segments-1 for i in poly.vertices)
        for loop in poly.loop_indices:
            row, col = divmod(mesh.loops[loop].vertex_index, segments)
            if wrap and col == 0:
                col = segments
            coords.data[loop].uv = (.025 + .95 * col / segments, .02 + .96*row/(len(rows)-1))
    return obj

tee = garment("Oversized tee", [
    ((0, 0, .789), .210, .169, pelvis),
    ((0, 0, .799), .211, .170, pelvis),
    ((0, 0, .843), .208, .169, pelvis),
    ((0, 0, .876), .199, .161, pelvis),
    ((0, 0, .914), .194, .153, {"pelvis": .72, "spine": .28}),
    ((0, 0, .959), .185, .145, {"pelvis": .4, "spine": .6}),
    ((0, 0, .999), .190, .150, spine),
    ((0, 0, 1.076), .183, .138, spine),
    ((0, 0, 1.150), .201, .144, {"spine": .35, "chest": .65}),
    ((0, 0, 1.240), .201, .136, chest),
    ((0, 0, 1.297), .193, .119, chest),
    ((0, 0, 1.339), .159, .094, chest),
    ((0, 0, 1.365), .094, .081, chest),
    ((0, 0, 1.370), .083, .076, chest),
], M["jacket"])
garment("Waist", [((0, 0, .721), .086, .084, pelvis),
                  ((0, 0, .753), .161, .111, pelvis),
                  ((0, 0, .790), .194, .132, pelvis),
                  ((0, 0, .864), .181, .104, pelvis)], M["pants"])
for side, sign in (("L", 1), ("R", -1)):
    shin, thigh = "shin."+side, "thigh."+side
    rows = []
    for z, width in ((.094,.097),(.108,.111),(.137,.115),(.169,.098),(.188,.108),
                     (.21,.117),(.237,.101),(.267,.105),(.31,.114),(.38,.107),
                     (.45,.114),(.49,.116),(.521,.110),(.564,.122),(.62,.117),
                     (.69,.119),(.74,.114),(.78,.108),(.815,.104),
                     (.85,.096),(.88,.085),(.905,.066)):
        weight = max(0, min(1, (z-.43)/.16))
        weight = weight*weight*(3-2*weight)
        weights = {shin:1-weight, thigh:weight} if 0 < weight < 1 else {thigh if weight else shin:1}
        # Let the thigh carry the fabric up to the hip crease. Pinning
        # it at mid-thigh shears the leg away from the seat in a tuck.
        blend = max(0, min(1, (z-.75)/.15))
        blend = blend*blend*(3-2*blend)
        if blend > 0:
            weights = {thigh: 1-blend, "pelvis": blend} if blend < 1 else pelvis
        center = (sign*(.144-.049*z-.016*blend), -.033*math.sin(3.9*(z-.1)), z)
        width *= .797 + .16 * max(0, min(1, (z-.52)/.25))
        rows.append((center, width, width*1.08, weights))
    garment("Jeans", rows, M["pants"])
rings("Nose bridge", [((0, -.128, 1.468), .020, .019, head),
                      ((0, -.138, 1.484), .018, .020, head),
                      ((0, -.117, 1.55), .010, .011, head)], M["skin"], 12)
for side, s in (("L", 1), ("R", -1)):
    upper, lower, clavicle = (n + "." + side for n in ("upper_arm", "forearm", "clavicle"))
    shoulder, elbow = bone_specs[upper][:2]
    wrist = bone_specs[lower][1]
    # Knit the sleeves directly into the tee. The top edge follows the
    # clavicle while the underarm yields to the upper arm as it rises.
    cloth = bmesh.new()
    cloth.from_mesh(tee.data)
    cloth.verts.ensure_lookup_table()
    uv = cloth.loops.layers.uv.active
    deform = cloth.verts.layers.deform.verify()
    groups = {name: (tee.vertex_groups.get(name) or tee.vertex_groups.new(name=name)).index
              for name in ("chest", clavicle, upper, lower)}

    def stitch(row, col):
        return cloth.verts[row * segments + ((0 if s > 0 else segments//2) + col) % segments]

    # Walk around the armhole from the lower corner. Preserve the
    # original vertex indices on the other side until both sleeves fit.
    edge = [stitch(8, j) for j in range(-4, 5)]
    edge += [stitch(i, 4) for i in (9, 10)]
    edge += [stitch(11, j) for j in range(4, -5, -1)]
    edge += [stitch(i, -4) for i in (10, 9)]
    inside = [stitch(i, j) for i in (9, 10) for j in range(-3, 4)]
    for v in inside:
        for face in list(v.link_faces):
            cloth.faces.remove(face)
    n = len(edge)
    # Center, radius front-to-back, radius in the shoulder plane,
    # tilt, and weights (chest, clavicle, upper arm, forearm).
    sections = [
        ((s*.176, 0, 1.248), .092, .086,  5, (.47, .42, .11, 0)),
        ((s*.204, .002, 1.246), .087, .080, 20, (.15, .55, .30, 0)),
        ((s*.231, .005, 1.238), .081, .076, 36, (0, .40, .60, 0)),
        (shoulder.lerp(elbow, .42), .079, .076, 44, (0, .11, .89, 0)),
        (shoulder.lerp(elbow, .62), .078, .075, 44, (0, 0, 1, 0)),
        (shoulder.lerp(elbow, .79), .080, .077, 44, (0, 0, .92, .08)),
        (shoulder.lerp(elbow, .83), .081, .078, 44, (0, 0, .91, .09)),
    ]
    for k, (center, a, b, tilt, weights) in enumerate(sections):
        radial = Vector((s*math.sin(math.radians(tilt)), 0, math.cos(math.radians(tilt))))
        band = []
        for j in range(n):
            angle = (j-4)*math.tau/n - math.pi/2
            fold = .95 * (1 + .027*math.cos(6*angle + k*.5))
            pos = Vector(center) + fold*(Vector((0, s*a*math.cos(angle), 0))
                                         + radial*b*math.sin(angle))
            vert = cloth.verts.new(pos)
            for group, weight in zip(groups.values(), weights):
                if weight:
                    vert[deform][group] = weight
            band.append(vert)
        for j in range(n):
            nxt = (j+1) % n
            face = cloth.faces.new((edge[j], edge[nxt], band[nxt], band[j]))
            face.smooth = True
            for loop, u, v in zip(face.loops, (j, j+1, j+1, j), (k, k, k+1, k+1)):
                loop[uv].uv = (u/n, v/len(sections))
        edge = band
    cloth.faces.new(edge)
    if s < 0:
        for v in list(cloth.verts):
            if not v.link_faces:
                cloth.verts.remove(v)
        assert all(e.is_manifold for e in cloth.edges), "Open seam in Street tee"
    cloth.to_mesh(tee.data)
    cloth.free()
    rings("Arm", [
        (shoulder.lerp(elbow, .51), .059, .054, {upper: 1}),
        (elbow, .048, .047, {upper: .5, lower: .5}),
        (elbow.lerp(wrist, .27), .051, .047, {lower: 1}),
        (elbow.lerp(wrist, .67), .041, .036, {lower: 1}),
        (wrist, .031, .031, {lower: 1}),
    ], M["skin"], 16, wrist-shoulder)
    ellipsoid("Lid", (s*.052, -.114, 1.519), (.021, .005, .006), M["freckle"], "head", 16, 6)
    ellipsoid("Pupil", (s*.052, -.118, 1.521), (.008, .003, .007), M["ink"], "head", 12, 6)
    between("Lash", (s*.034, -.121, 1.522), (s*.073, -.105, 1.527), .003, M["ink"], "head")
    between("Nostril", (s*.010, -.147, 1.475), (s*.017, -.144, 1.473), .003, M["freckle"], "head")
    between("Brow", (s*.023, -.121, 1.546), (s*.084, -.099, 1.554), .008, M["hair"], "head", .005)
    between("Lip", (0, -.134, 1.444), (s*.030, -.127, 1.443), .004, M["freckle"], "head", .002)
for i in range(24):
    def orbit(t):
        x = .039 * math.cos(t)
        return (.079+x, -.142 + x*.22, 1.221 + .015*math.sin(t) + x*.38)
    between("Orbit", orbit(math.tau*i/24), orbit(math.tau*(i+1)/24), .002, M["cream"], "chest")
ellipsoid("Dot", (.079, -.143, 1.221), (.009, .004, .009), M["cream"], "chest", 10, 5)
for obj in parts + [obj for pieces in options.values() for obj in pieces]:
    if "head" in obj.vertex_groups:
        for v in obj.data.vertices:
            v.co.x *= .706
            v.co.y *= .80
            v.co.z = 1.43 + .805 * (v.co.z - 1.43)
    if obj.name.startswith("Face"):
        for v in obj.data.vertices:
            if v.co.z < 1.48:
                v.co.y -= .003
            if 1.49 < v.co.z < 1.51:
                v.co.y += .005
    if obj.name.startswith(("Face", "Ear", "Arm", "Nose", "Sleeve", "Neck", "Pullover", "Cargo leg", "Five panel", "Lock")):
        for poly in obj.data.polygons:
            poly.use_smooth = True

# Keep interchangeable silhouettes on the same skeleton as the body.
def join_parts(name, pieces):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in pieces:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = pieces[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


accessories = [join_parts(name, pieces) for name, pieces in options.items()]
body = join_parts("Skater_Mesh", parts)
meshes = [body, *accessories]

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
for obj in meshes:
    obj.parent = rig
    modifier = obj.modifiers.new("Weighted humanoid deformation", "ARMATURE")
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
    if rig.animation_data.action.name in (
            "ride_idle", "ollie_charge", "ollie_charge_hold", "ollie_pop", "airborne", "landing", "heavy_landing",
            "kickflip", "heelflip", "scoop_flip", "scoop_heel", "fs_shove", "impossible", "bs_shove"):
        street_stance(depth, sway, pitch, swing, twist, shift, arm_lift or (0, 0), front_slide)


def planted_yaw(depth, lead):
    tuck = min(1, max(0, (depth - .115) / .30))
    return .205 - .072*tuck if lead else 0.0


def relax_wrist(side, drop):
    wrist = "CTRL_hand." + side
    forearm = rig.pose.bones["forearm." + side]
    direction = (forearm.tail - forearm.head).normalized()
    relaxed = (direction + Vector((0, -.09, -drop))).normalized()
    rest = (bone_specs[wrist][1] - bone_specs[wrist][0]).normalized()
    orient_world(wrist, rest.rotation_difference(relaxed))


def street_stance(depth, sway, pitch, swing, twist, shift, arms, slide):
    # Roll over the front bolts. Sit behind them to load the tail. Unwind
    # through the shoulders before the feet come back down to the grip.
    loaded = min(1, max(0, -swing / .75))
    tuck = min(1, max(0, (depth - .115) / .30))
    open_chest = .31 - .26 * loaded + .19 * swing
    shift += .036 * (1 - tuck) - .013 * loaded
    # Load through the ankles and hips, keeping some extension under the
    # seat. Preserve the full rear-leg compression during the tail strike.
    flex = max(0, min(1, (depth-.20)/.14))
    clip = rig.animation_data.action.name
    landing = clip in ("landing", "heavy_landing")
    height = depth - (.025 if landing else .052)*flex*(1-min(1, pitch/.55))
    # Hinge at the waist and keep the shoulders over the deck as the knees
    # bend. Carry the same weight into the first key of each pop, then
    # release it with the backswing and settle back in after contact.
    balance = 1 if clip in ("ride_idle", "ollie_charge", "ollie_charge_hold") else loaded
    if landing:
        balance = 1 - min(1, max(0, swing / .15))
    seat = .037 + depth*.37 - balance * (.013 + .045*flex)
    offset("pelvis", (shift - pitch*.08, seat, -height))
    rotate_world("pelvis", (0, 0, 1), twist + .085 * (1 - loaded))
    bend = .19 + .58 * depth - .11 * abs(swing) - .092*tuck
    orient_world("spine", Quaternion((0, 1, 0), .115 * balance)
                 @ Quaternion((1, 0, 0), bend + .062 * balance))
    orient_world("chest", Quaternion((0, 0, 1), open_chest)
                 @ Quaternion((0, 1, 0), .055 - .088*max(0, swing) + slide)
                 @ Quaternion((1, 0, 0), .055 + tuck*.05))
    orient_world("head", Quaternion((0, 0, 1), 1.20 - open_chest - twist)
                 @ Quaternion((1, 0, 0), -.21 + .09*tuck))
    bpy.context.view_layer.update()
    for side, sign, lift in (("L", 1, arms[0]), ("R", -1, arms[1])):
        lead = side == "L"
        # Angle the front shoe towards the nose. The planted ankle remains
        # at its authored bolt position throughout the load, slide and catch.
        rotate_world("CTRL_foot." + side, (0, 0, 1), planted_yaw(depth, lead))
        knee = Vector((.42 + slide if lead else -.372 - .036*tuck, -.62, .48))
        offset("CTRL_knee." + side, knee - bone_specs["CTRL_knee." + side][0])
        shoulder = rig.pose.bones["upper_arm." + side].head.copy()
        # The lead arm opens first. Let the rear arm trail the shoulders,
        # then follow through as the knees compress on impact.
        reach = min(1, lift*1.58)
        pop = rig.animation_data.action.name == "ollie_pop"
        snap = min(1, pitch / .69) if pop else 0
        lateral = (.092 if lead else .16) + (.29 if lead else .225)*reach
        forward = (-.102 if lead else -.029) + sway*sign + .115*loaded - .075*swing
        down = -.405 + .39*reach + (.042 if lead else -.044)*swing
        # During a pop the leading elbow rises first. Delay wrist extension
        # until the board has pitched, then let the rear arm sweep past.
        if pop:
            lateral -= snap * (.047 if lead else .064)
            upstroke = max(0, swing)
            forward += snap * ((.13 - .24 * upstroke) if lead else (.22*upstroke - .09))
            down += snap * ((.225*upstroke - .071) if lead else (.12*upstroke - .083))
        delta = Vector((sign*lateral, forward, down))
        delta *= min(1, .444/delta.length)
        wrist = "CTRL_hand." + side
        offset(wrist, shoulder + delta - bone_specs[wrist][0])
        pole = "CTRL_elbow." + side
        hint = Vector((sign * .20, .38 - reach*.20, -.17 - reach*.28))
        if pop:
            hint.z += snap * (.38 if lead else .25)
            hint.y += snap * .12
        offset(pole, shoulder + hint - bone_specs[pole][0])
        bpy.context.view_layer.update()
        relax_wrist(side, .21 + .11*reach + snap*(.22 if lead else .32))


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


def sample_feet(keys, tick):
    # Cubic Hermite interpolation with monotone slopes keeps a planted foot
    # still and avoids little stops at successive points of the same flick.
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
        # Stay low until the tail leaves the ground. At peak board
        # pitch the rear ankle is furthest from its hip.
        depth = {7: .362, 13: .299, 23: .242, 30: .236}.get(tick, depth)
        pose_ride(depth, swing=swing, twist=hip_turn, shift=shift, arm_lift=arms)
        insert_pose(1 + tick / 2)

    previous = {}
    for tick in range(61):
        scene.frame_set(1 + tick)
        pitch, fx, fy, fz, yaw, front_toe, rx, ry, rz, rear_toe = sample_feet(KICKFLIP_FEET, tick)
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
        # A compact scoop leaves space for the knees to unfold without
        # forcing the heel through the thigh at the top of the flick.
        fx -= (.028 if not scoop else 0) * weight
        if scoop:
            fz -= .070 * weight
            rz -= .065 * weight
            fx += .056 * weight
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
            # Ease from the planted angle into the authored flick and back at contact.
            plant = .34 if tick < 30 else .20
            shoe_yaw += math.degrees(planted_yaw(plant, side == "L")) * (1-weight)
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


# The impossible wraps the grip around the back toe. The board moves
# forward of the shin at inversion, with the leading knee lifted clear.
# tick, pitch, grip centre XYZ, lead ankle XYZ, rear ankle XYZ, rear toe angle
WRAP = (
    ( 0,   0,  .00,  .00, .00,  .32,  .00, .13, -.32,  .00, .13,   0),
    ( 7,  32, -.02, -.04, .04,  .32,  .01, .44, -.32, -.01, .01,   5),
    (13,  82, -.12, -.26, .19,  .42,  .04, .57, -.225,-.04, .14,  18),
    (19, 131, -.22, -.36, .29,  .46,  .03, .60, -.29, -.035,.27,  19),
    (24, 185, -.29, -.38, .36,  .44,  .03, .58, -.30, -.025,.41,  11),
    (30, 252, -.36, -.34, .33,  .38,  .02, .52, -.28, -.02, .44,   5),
    (35, 311, -.28, -.22, .21,  .35,  .00, .42, -.24, -.01, .38,  -4),
    (42, 360,  .00,  .00, .00,  .32,  .00, .21, -.32,  .00, .13,   0),
    (50, 360,  .00,  .00, .00,  .32,  .00, .13, -.32,  .00, .13,   0),
    (60, 360,  .00,  .00, .00,  .32,  .00, .13, -.32,  .00, .13,   0),
)


def author_scoop(name):
    wrap = name == "impossible"
    # Regular stance faces -Y. Frontside pushes the tail toe-side.
    side = 1 if name == "fs_shove" else -1
    for tick in range(61):
        depth, swing, arms, twist, shift = sample_feet((
            (0, .34, -.75, 0, -.06, -.03),
            (8, .30, .50, .45, .08, -.04),
            (20, .215, .65, .74, .24 if wrap else -.23 * side, .015),
            (32, .20, .42, .59, .16 if wrap else -.14 * side, .04),
            (46, .26, .31, .39, .08, .02),
            (60, .20, .15, .27, .015, .01)), tick)
        pose_ride(depth, swing=swing, twist=twist, shift=shift, arm_lift=(arms, arms * .67))
        if wrap:
            pitch, x, y, z, fx, fy, fz, rx, ry, rz, toe = sample_feet(WRAP, tick)
            center = Vector((x, y, z))
            lead, rear = Vector((fx, fy, fz)), Vector((rx, ry, rz))
        else:
            # Stay over the bolts as the back foot scoops and the front
            # catches first. The game adds the matching half-turn in yaw.
            pitch, scoop, lift, back = sample_feet((
                (0, 0, 0, 0, 0), (6, 14, .25, .12, .025),
                (14, 3, 1, .23, .19), (24, 0, .74, .20, .31),
                (32, 0, .36, .10, .21), (40, 0, .12, 0, .09),
                (48, 0, 0, 0, 0), (60, 0, 0, 0, 0)), tick)
            center = Vector((0, 0, 0))
            lead = Vector((.32 + lift * .3, .14 * lift * side, .13 + lift))
            rear = Vector((-.32 + back * .24, -.225 * side * scoop, .13 + back))
            toe = scoop * 14
        deck = Quaternion((0, 1, 0), -math.radians(pitch))
        orient_world("board_pose", deck)
        offset("board_pose", center)
        for foot, ankle, angle in (("L", lead, 0), ("R", rear, toe)):
            ctrl = "CTRL_foot." + foot
            offset(ctrl, deck.inverted() @ (ankle - center) - bone_specs[ctrl][0])
            yaw = 0
            plant = .34 if tick < 30 else .20
            yaw = planted_yaw(plant, foot == "L") * max(0, 1-min(tick, 60-tick)/10)
            orient_world(ctrl, deck.inverted() @ Quaternion((0, 0, 1), yaw)
                         @ Quaternion((1, 0, 0), math.radians(angle)))
        insert_pose(1 + tick / 2)


rig.animation_data_create()
# Contact points in the board marker frame, in rig metres. The grip is
# 1.26 m long and 0.44 m wide at gameplay scale. Feet inherit the marker.
GRABS = {
    "melon": ("L", (.04, .21, .00), -.19, .44, -.05),
    "nosegrab": ("L", (.58, -.04, .035), .51, .10, .13),
    "indy": ("R", (-.08, -.21, 0), .40, -.68, .075),
    "shifty_mute": ("L", (.12, -.205, .015), .18, -.55, .045),
    "tailgrab": ("R", (-.57, -.015, .035), -.36, -.18, -.035),
    "one_foot_tail": ("R", (-.57, -.015, .035), -.36, -.15, -.045),
    "benihana": ("R", (-.57, -.015, .035), -.71, .12, -.04),
    "method": ("L", (.06, .21, .01), -.10, .92, -.06),
    "crossbone": ("L", (.10, .20, .01), .27, .28, -.04),
}


def pose_benihana(extension, breath):
    _, edge, pitch, roll, shift = GRABS["benihana"]
    # Lift the tail between the knees as the front leg drives the nose down.
    pitch += .42 * (1 - extension)
    # Bring the tail out in front of the reaching shoulder. Keep the lead
    # foot on the bolts and let the rear knee lead the hanging foot forward.
    pose_ride(.425 + breath, twist=.16, shift=shift)
    turn = (Quaternion((0, 0, 1), .19) @ Quaternion((0, 1, 0), -pitch)
            @ Quaternion((1, 0, 0), roll))
    center = Vector((.265, -.137, .187 - .062 * extension))
    orient_world("board_pose", turn)
    offset("board_pose", center)
    offset("pelvis", (shift, .13, -.425 - breath))
    rotate_world("spine", (1, 0, 0), .53)
    orient_world("chest", Quaternion((0, 1, 0), -.25) @ Quaternion((1, 0, 0), .14))
    rotate_world("clavicle.R", (0, 1, 0), -.22)
    orient_world("head", Quaternion((1, 0, 0), -.34) @ Quaternion((0, 1, 0), .29)
                 @ Quaternion((0, 0, 1), .9))
    bpy.context.view_layer.update()

    reach = Vector((.41, -.35, -1)).normalized()
    wrist = center + turn @ Vector(edge) - reach * .083
    orient_world("CTRL_hand.R", Vector((-.049, -.002, -.063)).rotation_difference(reach))
    shoe = Vector((-.54 - .13 * extension - breath, -.275, .095 + .04 * extension + breath))
    offset("CTRL_foot.R", turn.inverted() @ (shoe - center) - bone_specs["CTRL_foot.R"][0])
    orient_world("CTRL_foot.R", turn.inverted() @ Quaternion((0, 0, 1), -.78)
                 @ Quaternion((1, 0, 0), -.20))
    for control, target in (
            ("CTRL_knee.R", Vector((-.49, -.71, .53))),
            ("CTRL_knee.L", Vector((.56, -.39, .89))),
            ("CTRL_hand.R", wrist),
            ("CTRL_elbow.R", Vector((-.55, -.53, .46))),
            ("CTRL_hand.L", rig.pose.bones["upper_arm.L"].head + Vector((.417, .06, -.09 + .25 * extension + breath))),
            ("CTRL_elbow.L", Vector((.49, .53, .81)))):
        offset(control, target - bone_specs[control][0])


def pose_grab(name, breath):
    lead, edge, pitch, roll, shift = GRABS[name]
    if name not in ("melon", "nosegrab", "indy"):
        tail = lead == "R"
        heel = name in ("method", "crossbone")
        pose_ride(.49 + breath, twist=.09 if heel else -.05, shift=shift)
        yaw = {"shifty_mute": -.74, "crossbone": 2.47, "method": -.32,
               "tailgrab": -.27, "one_foot_tail": -.19}[name]
        turn = (Quaternion((0, 0, 1), yaw) @ Quaternion((0, 1, 0), -pitch)
                @ Quaternion((1, 0, 0), roll))
        orient_world("board_pose", turn)
        offset("pelvis", (shift, .23 if heel else .08, (-.399 if tail else -.47) - breath))
        lean = -.60 if heel else (.62 if tail else .89)
        fold = -.85 if tail else .88
        rotate_world("spine", (1, 0, 0), lean)
        orient_world("chest", Quaternion((0, 1, 0), fold) @ Quaternion((1, 0, 0), .14))
        rotate_world("clavicle." + lead, (0, 1, 0), fold * .85)
        orient_world("head", Quaternion((1, 0, 0), -.65 * lean)
                     @ Quaternion((0, 1, 0), -.42 * fold) @ Quaternion((0, 0, 1), .86))
        if tail:
            offset("pelvis", (-.088, .18, -.39 - breath))
            rotate_world("spine", (1, 0, 0), .78)
            orient_world("chest", Quaternion((0, 1, 0), -.99) @ Quaternion((1, 0, 0), .16))
            rotate_world("clavicle.R", (0, 1, 0), -.82)
            orient_world("head", Quaternion((1, 0, 0), -.79) @ Quaternion((0, 1, 0), .70)
                         @ Quaternion((0, 0, 1), .91))
        if name == "crossbone":
            offset("pelvis", (-.155, -.15, -.445 - breath))
            rotate_world("pelvis", (0, 0, 1), .70)
        bpy.context.view_layer.update()
        for side, sign in (("L", 1), ("R", -1)):
            if side == lead:
                reach = Vector((-.44 if tail else .18, -.22 if heel else .18, -1)).normalized()
                target = turn @ Vector(edge) - reach * .083
                orient_world("CTRL_hand." + side, Vector((sign * .049, -.002, -.063)).rotation_difference(reach))
                pole = Vector((sign * .64, .52 if heel else -.59, .32))
                offset("CTRL_elbow." + side, pole - bone_specs["CTRL_elbow." + side][0])
            else:
                target = rig.pose.bones["upper_arm." + side].head + Vector((sign * .43, -.10, .19 + breath))
                if tail:
                    target = rig.pose.bones["upper_arm.L"].head + Vector((.415, -.07, .155 + breath))
            offset("CTRL_hand." + side, target - bone_specs["CTRL_hand." + side][0])
            knee = Vector((sign * .42, -.60, .47))
            if tail:
                knee = Vector((.52 if side == "L" else -.22, -.68, .39))
            if name == "crossbone":
                knee = Vector((.44, -.12, .52) if side == "L" else (.33, -.68, .34))
            if name == "one_foot_tail" and side == "L":
                shoe = Vector((.615, -.15, .225))
                offset("CTRL_foot.L", turn.inverted() @ shoe - bone_specs["CTRL_foot.L"][0])
                orient_world("CTRL_foot.L", turn.inverted() @ Quaternion((0, 0, 1), 1.12))
            offset("CTRL_knee." + side, knee - bone_specs["CTRL_knee." + side][0])
        return
    nose = name == "nosegrab"
    melon = name == "melon"
    pose_ride((.52 if nose else .584) + breath, twist=.12 if melon else -.07, shift=shift)
    if name == "indy":
        pitch = .25
    turn = Quaternion((0, 1, 0), -pitch) @ Quaternion((1, 0, 0), roll)
    orient_world("board_pose", turn)
    if nose:
        offset("pelvis", (.084, .197, -.454 - breath))
    elif melon:
        offset("pelvis", (-.032, .211, -.500 - breath))
    # Fold over the grabbing side while the other arm counterbalances.
    lean = -.48 if melon else (.69 if nose else 1.26)
    rotate_world("spine", (1, 0, 0), lean)
    orient_world("chest", Quaternion((0, 1, 0), .62 if nose else (.51 if melon else -.24))
                 @ Quaternion((1, 0, 0), .08))
    orient_world("head", Quaternion((1, 0, 0), -lean * .64) @ Quaternion((0, 0, 1), .80))
    if melon:
        orient_world("chest", Quaternion((0, 1, 0), .83) @ Quaternion((1, 0, 0), .08))
        rotate_world("clavicle.L", (0, 1, 0), .86)
    if name == "indy":
        # Pull the toe edge to the trailing palm, still looking down the line.
        # Drop the rear shoulder instead of folding the head into the knees.
        offset("pelvis", (-.022, .105, -.463 - breath))
        turn = Quaternion((0, 0, 1), -.20) @ turn
        orient_world("board_pose", turn)
        rotate_world("spine", (1, 0, 0), .83)
        orient_world("chest", Quaternion((0, 1, 0), -.72) @ Quaternion((1, 0, 0), .18))
        rotate_world("clavicle.R", (0, 1, 0), -.72)
        orient_world("head", Quaternion((1, 0, 0), -.60) @ Quaternion((0, 1, 0), .45)
                     @ Quaternion((0, 0, 1), 1.10))
    bpy.context.view_layer.update()
    for side, sign in (("L", 1), ("R", -1)):
        if side == lead:
            palm = turn @ Vector(edge)
            direction = Vector((sign * .049, -.002, -.063)).normalized()
            reach = Vector((.5 if nose else 0, -.25 if melon else .25, -1)).normalized()
            target = palm - reach * .083
            orient_world("CTRL_hand." + side, direction.rotation_difference(reach))
            pole = Vector((.55 * sign, .48 if melon else -.62, .28))
            offset("CTRL_elbow." + side, pole - bone_specs["CTRL_elbow." + side][0])
        else:
            extension = (.41, .065, .135 + breath) if name == "indy" else (sign * .38, -.11, .20 + breath)
            target = rig.pose.bones["upper_arm." + side].head + Vector(extension)
        offset("CTRL_hand." + side, target - bone_specs["CTRL_hand." + side][0])
        knee = Vector((sign * .68, -.53, .56))
        # Make room for the reaching arm on the grabbed edge and keep
        # the other knee folded in the direction of the front shoe.
        knee = Vector((sign * (.46 if side == lead else .39), -.62, .54))
        if name == "indy":
            knee = Vector((.40 if sign > 0 else -.47, -.56, .56))
        offset("CTRL_knee." + side, knee - bone_specs["CTRL_knee." + side][0])


for name in ("street_idle", *GRABS, "ride_idle", "ollie_charge", "ollie_charge_hold", "ollie_pop", "kickflip", "heelflip", "scoop_flip", "scoop_heel", "fs_shove", "impossible", "bs_shove", "airborne", "landing", "heavy_landing", "grind", "manual", "nose_manual", "fall", "crouch_preview", "rig_check"):
    rig.animation_data.action = None
    action = bpy.data.actions.new(name)
    rig.animation_data.action = action
    action.use_fake_user = True
    if name == "street_idle":
        for frame, sway in ((1, 0), (46, .008), (91, 0), (136, -.008), (181, 0)):
            pose_ride(.014 + sway*.3, shift=.016+sway)
            orient_world("head", Quaternion((0, 0, 1), .83 + 8*sway) @ Quaternion((1, 0, 0), -.16))
            rotate_world("chest", (0, 1, 0), -.066)
            for side, sign in (("L", 1), ("R", -1)):
                for bone_name, target in (
                        ("foot", (sign*.151, -.044*sign, .13)),
                        ("knee", (sign*.23, -.6, .48)),
                        ("hand", (.334+sway, -.050, .875) if sign > 0 else (-.373, -.131, .92))):
                    control = "CTRL_" + bone_name + "." + side
                    offset(control, Vector(target) - bone_specs[control][0])
                rotate_world("CTRL_foot." + side, (0, 0, 1), .52 if sign > 0 else -.19)
                rotate_world("CTRL_hand." + side, (0, 1, 0), .51 if sign > 0 else -.41)
                for finger in ("index", "middle", "ring", "pinky"):
                    rotate_world(f"{finger}_02.{side}", (sign * .8, 0, .6), .65)
            insert_pose(frame)
    elif name == "ride_idle":
        for frame, depth, sway in ((1, .085, 0), (16, .09, .008), (31, .095, 0), (46, .09, -.008), (61, .085, 0)):
            depth = .109 + (depth - .085) * 2.6
            sway *= 2
            pose_ride(depth, sway, twist=sway, shift=sway*.68)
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
            arms = {2: (.055, .01), 3: (.23, .05), 4: (.51, .12),
                    5: (.69, .27), 7: (.68, .54), 9: (.55, .53), 11: (.46, .31)}.get(frame, arms)
            pose_ride(depth, pitch=pitch, swing=swing, twist=twist, shift=shift, arm_lift=arms,
                      front_slide=slide)
            insert_pose(frame)
    elif name in ("kickflip", "heelflip", "scoop_flip", "scoop_heel"):
        author_flip(heel=name in ("heelflip", "scoop_heel"), scoop=name.startswith("scoop"))
    elif name in ("fs_shove", "impossible", "bs_shove"):
        author_scoop(name)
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
    elif name == "benihana":
        for frame, extension, breath in ((1, 0, 0), (4, .63, 0), (7, 1, .005), (12, 1, .012), (21, 1, 0)):
            pose_benihana(extension, breath)
            insert_pose(frame)
    elif name in GRABS:
        for frame, breath in ((1, 0), (11, .012), (21, 0)):
            pose_grab(name, breath)
            insert_pose(frame)
    elif name == "grind":
        # Balance from the hips, with a low trailing hand and a soft lead elbow.
        # A world-space wrist fixed at shoulder height produced a sharp elbow
        # kink on both sides when the board pitched into a crook.
        for frame, shift, rise, reach in (
                (1, .035, .0, .0), (9, .052, -.024, .029),
                (17, .031, .008, -.017), (25, .021, .014, -.022),
                (33, .035, .0, .0)):
            pose_ride(.26 - rise, shift=shift, twist=.065)
            rotate_world("CTRL_foot.L", (0, 0, 1), planted_yaw(.26 - rise, True))
            rotate_world("CTRL_foot.R", (0, 0, 1), planted_yaw(.26 - rise, False))
            offset("CTRL_knee.R", Vector((-.36, -.61, .48)) - bone_specs["CTRL_knee.R"][0])
            rotate_world("chest", (0, 0, 1), .175 + reach)
            orient_world("head", Quaternion((0, 0, 1), .89) @ Quaternion((1, 0, 0), -.22))
            bpy.context.view_layer.update()
            for side, sign in (("L", 1), ("R", -1)):
                shoulder = rig.pose.bones["upper_arm."+side].head.copy()
                wrist = "CTRL_hand."+side
                pole = "CTRL_elbow."+side
                extension = (Vector((.384, -.115, -.108 + 1.7*reach)) if sign > 0
                             else Vector((-.413, .033, -.059 - 1.8*reach)))
                target = shoulder + extension
                offset(wrist, target - bone_specs[wrist][0])
                offset(pole, shoulder + Vector((sign*.18, .25, -.42)) - bone_specs[pole][0])
                bpy.context.view_layer.update()
                relax_wrist(side, .27)
            insert_pose(frame)
    elif name in ("manual", "nose_manual"):
        # The game tilts the whole rig about the loaded truck. Sit over
        # that axle and counter-rotate the spine to keep the gaze level.
        # Hands trim the balance a few beats behind the knees.
        axle = -1 if name == "manual" else 1
        for frame, load, reach, open_arm in (
                (1, .00, .00, .00), (8, .022, -.035, .03), (16, .010, .066, .07),
                (25, -.021, .026, -.02), (32, -.009, -.053, -.05),
                (40, .013, -.022, -.01), (49, .00, .00, .00)):
            depth = (.154 if axle < 0 else .206) + load
            pose_ride(depth, shift=axle * (.099 + load), twist=.095)
            orient_world("spine", Quaternion((0, 1, 0), -axle * (.19 + 1.2 * load))
                         @ Quaternion((1, 0, 0), .24))
            orient_world("chest", Quaternion((0, 0, 1), .23 + open_arm)
                         @ Quaternion((0, 1, 0), -axle * .145))
            orient_world("head", Quaternion((0, 0, 1), 1.07 - open_arm)
                         @ Quaternion((1, 0, 0), -.22))
            bpy.context.view_layer.update()
            for side, sign in (("L", 1), ("R", -1)):
                rotate_world("CTRL_foot." + side, (0, 0, 1), planted_yaw(depth, sign > 0))
                knee = Vector((sign * .355 + axle * .072, -.61, .46))
                offset("CTRL_knee." + side, knee - bone_specs["CTRL_knee." + side][0])
                shoulder = rig.pose.bones["upper_arm." + side].head.copy()
                lift = (.146 if sign == axle else -.161) + sign * reach
                extension = Vector((sign * (.202 - open_arm), sign * .31 - .052, lift))
                wrist = "CTRL_hand." + side
                offset(wrist, shoulder + extension.normalized() * .426 - bone_specs[wrist][0])
                pole = "CTRL_elbow." + side
                offset(pole, shoulder + Vector((sign * .21, .11, -.42)) - bone_specs[pole][0])
                bpy.context.view_layer.update()
                relax_wrist(side, .40)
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
vertices = [v for obj in meshes for v in obj.data.vertices]
check("all_vertices_weighted", all(v.groups for v in vertices), vertices=len(vertices))
check("normalized_weights", all(abs(sum(g.weight for g in v.groups) - 1) < 1e-5 for v in vertices))
check("only_deform_bone_weights", all(g.name in deform_names for obj in meshes for g in obj.vertex_groups))
check("maximum_four_influences", max(len(v.groups) for v in vertices) <= 4)
check("humanoid_bones", all(n in deform_names for n in ("pelvis", "head", "hand.L", "hand.R", "foot.L", "foot.R")))
check("feet_at_ground", abs(min(v.co.z for v in vertices)) < .001)
check("identity_mesh_transform", all(abs(v - 1) < 1e-6 for v in body.scale) and body.location.length < 1e-6)
height = max(v.co.z for v in vertices)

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
            if action.name in (*GRABS, "manual", "nose_manual", "kickflip", "heelflip", "scoop_flip", "scoop_heel",
                                           "ollie_charge", "ollie_pop", "airborne", "landing", "heavy_landing"):
                hip, knee, ankle = (rig.pose.bones[bone + "." + side].head
                                    for bone in ("thigh", "shin", "foot"))
                angle = math.degrees((hip-knee).angle(ankle-knee))
                check(f"{action.name}:{frame}:knee.{side}", 38 < angle < 160, degrees=angle)
        check(f"{action.name}:{frame}:finite", all(math.isfinite(x) for p in evaluated_positions() for x in p))

# Measure the evaluated deform skeleton, not the authored IK control keys.
def action_matrices(action, tick):
    rig.animation_data.action = bpy.data.actions[action]
    scene.frame_set(1 + tick)
    return [rig.pose.bones[b].matrix.copy() for b in sorted(deform_names)]


for grab, (side, edge, *_) in GRABS.items():
    errors = []
    for tick in range(41):
        action_matrices(grab, tick)
        bones = rig.pose.bones
        deck = bones["board_pose"].matrix @ bones["board_pose"].bone.matrix_local.inverted()
        errors.append((bones["hand." + side].tail - deck @ Vector(edge)).length)
    check(grab + "_contact", max(errors) < .055, error_m=max(errors))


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
for obj in meshes:
    obj.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.export_scene.gltf(filepath=str(EXPORT), export_format="GLB", use_selection=True,
                          export_yup=True, export_animations=True, export_animation_mode="ACTIONS",
                          export_force_sampling=True, export_def_bones=True,
                          export_skins=True, export_influence_nb=4, export_leaf_bone=False,
                          export_rest_position_armature=True, export_cameras=False, export_lights=False)

for obj in accessories:
    obj.hide_render = obj.name not in ("Cap", "Curls")
    obj.hide_set(obj.hide_render)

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

notes = bpy.data.texts.new("START HERE • slashFM skateboarding")
notes.write("""slashFM skateboarding

Pose Mode is already active. Move (G) CTRL_hand.L/R and CTRL_foot.L/R.
Move CTRL_elbow/knee to steer the bend. Rotate (R) hand/foot controls.
Move pelvis to crouch; root moves the entire character.
Finger bones have two joints each. No facial animation rig is included.
Object custom properties arm_ik and leg_ik: 1 = IK; 0 = FK.
Home: street_idle. Gameplay clips: ride_idle, ollie_charge, ollie_charge_hold, ollie_pop, kickflip, heelflip, scoop_flip, scoop_heel, fs_shove, impossible, bs_shove, airborne, landing, heavy_landing, grind, manual, nose_manual, melon, nosegrab, indy, shifty_mute, tailgrab, one_foot_tail, benihana, method, crossbone, fall.
Authoring previews: crouch_preview and rig_check.
Height: approximately 1.68 m; feet at origin; Blender -Y forward / +Z up.
GLB contains the mesh, materials, deform skeleton and baked preview clips.
The source studio and control widgets are excluded from that export.
Gameplay position and board motion remain owned by the game simulation.
Rebuild recipe: tools/art/build_skater.py. Rebuilding replaces generated files;
save a separate .blend for hand edits you want to retain.
""")
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "ssk_skater.blend"))

for obj in meshes:
    obj.data.calc_loop_triangles()
report = {"completed": True, "blender": bpy.app.version_string,
          "blend": str((SOURCE / "ssk_skater.blend").relative_to(ROOT)), "glb": str(EXPORT.relative_to(ROOT)),
          "vertices": len(vertices), "triangles": sum(len(obj.data.loop_triangles) for obj in meshes),
          "materials": len(M), "deform_bones": len(deform_names),
          "control_bones": len(armature.bones) - len(deform_names), "height_m": height,
          "actions": [a.name for a in bpy.data.actions], "checks": checks,
          "failed": sum(not c["ok"] for c in checks)}
(SOURCE / "validation.json").write_text(json.dumps(report, indent=2) + "\n")
print("CHARACTER_BUILD_COMPLETE", json.dumps({k: v for k, v in report.items() if k != "checks"}))
