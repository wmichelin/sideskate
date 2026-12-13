class_name SkaterLook
extends RefCounted
## Appearance belongs to this device. Never change shared imported materials.

const CUTS := ["Curls", "Crop", "Shag", "Braids", "Ponytail", "Bald"]
const HATS := ["Beanie", "Cap", "None", "Backwards", "Bucket"]
const STANCES := ["Regular", "Goofy"]
# The first swatch in each row matches the Blender model.
const PALETTES := {
	"Skin": ["d6966b", "f9d7b9", "edb089", "b67350", "895038", "5e3429"],
	"Hair": ["3d2723", "171827", "aa512a", "efbc62", "d85c91", "bdaafa"],
	"Headwear": ["18a49b", "f64254", "ffbf37", "7650d9", "fff3db", "20233b"],
	"Hoodie": ["fa6c33", "eb3762", "ffbc28", "26b68f", "386dea", "9855eb"],
	"Cargo": ["2f3c46", "405e91", "61714b", "bb865b", "793a5d", "201c30"],
	"Shoes": ["2f3b4b", "df3848", "fca52d", "1b9589", "8158d8", "f6ebd3"],
}
var choices := {"Cut": 0, "Hat": 0, "Stance": 0, "Shades": 0}
var goofy: bool:
	get: return choices.Stance == 1


func _init() -> void:
	for part in PALETTES:
		choices[part] = 0


func apply(rider: Node) -> void:
	var colors := {}
	for part in PALETTES:
		colors[part] = Color(PALETTES[part][choices[part]])
	colors.Highlights = colors.Hair.lightened(0.12)
	colors.HatBand = colors.Headwear.darkened(0.27)
	colors.Ribbing = colors.Hoodie.darkened(0.39)
	colors.Pocket = colors.Cargo.lightened(0.12)
	colors.Freckle = colors.Skin.darkened(0.50)
	for mesh: MeshInstance3D in rider.find_children("*", "MeshInstance3D", true, false):
		var name := String(mesh.name)
		if name in HATS:
			mesh.visible = name == HATS[choices.Hat]
		elif name.trim_suffix("Top") in CUTS:
			mesh.visible = name.trim_suffix("Top") == CUTS[choices.Cut] and (
					not name.ends_with("Top") or HATS[choices.Hat] == "None")
		elif mesh.name == &"Shades":
			mesh.visible = choices.Shades == 1
			continue
		elif mesh.name != &"Skater_Mesh":
			continue
		for index in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(index) as StandardMaterial3D
			if source == null or not colors.has(source.resource_name):
				continue
			var local := mesh.get_surface_override_material(index) as StandardMaterial3D
			if local == null:
				local = source.duplicate()
				mesh.set_surface_override_material(index, local)
			local.albedo_color = colors[source.resource_name]


func option_count(part: String) -> int:
	if part == "Cut":
		return CUTS.size()
	if part == "Hat":
		return HATS.size()
	if part == "Stance":
		return STANCES.size()
	if part == "Shades":
		return 2
	return PALETTES[part].size()


func read(path: String) -> void:
	var file := ConfigFile.new()
	if path.is_empty() or not FileAccess.file_exists(path) or file.load(path) != OK:
		return
	# Legacy Style 0/1/2 meant beanie, cap or bare curls.
	var legacy: Variant = file.get_value("skater", "Style", 0)
	if not legacy is int or legacy not in [0, 1, 2]:
		legacy = 0
	for part in choices:
		var index: Variant = file.get_value("skater", part, legacy if part == "Hat" else 0)
		if index is int and index >= 0 and index < option_count(part):
			choices[part] = index


func save(path: String) -> Error:
	if path.is_empty():
		return OK
	var file := ConfigFile.new()
	for part in choices:
		file.set_value("skater", part, choices[part])
	return file.save(path)
