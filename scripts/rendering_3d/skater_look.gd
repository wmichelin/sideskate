class_name SkaterLook
extends RefCounted
## Appearance belongs to this device. Never change shared imported materials.

const STYLES := ["Beanie", "Cap", "Curls"]
# The first swatch in each row matches the Blender model.
const PALETTES := {
	"Skin": ["d6966b", "f9d7b9", "edb089", "b67350", "895038", "5e3429"],
	"Hair": ["3d2723", "171827", "aa512a", "efbc62", "d85c91", "bdaafa"],
	"Headwear": ["18a49b", "f64254", "ffbf37", "7650d9", "fff3db", "20233b"],
	"Hoodie": ["fa6c33", "eb3762", "ffbc28", "26b68f", "386dea", "9855eb"],
	"Cargo": ["2f3c46", "405e91", "61714b", "bb865b", "793a5d", "201c30"],
	"Shoes": ["2f3b4b", "df3848", "fca52d", "1b9589", "8158d8", "f6ebd3"],
}
var choices := {"Style": 0, "Shades": 0}


func _init() -> void:
	for part in PALETTES:
		choices[part] = 0


func apply(rider: Node) -> void:
	var colors := {}
	for part in PALETTES:
		colors[part] = Color(PALETTES[part][choices[part]])
	colors.Ribbing = colors.Hoodie.darkened(0.39)
	colors.Pocket = colors.Cargo.lightened(0.12)
	colors.Freckle = colors.Skin.darkened(0.50)
	for mesh: MeshInstance3D in rider.find_children("*", "MeshInstance3D", true, false):
		if String(mesh.name) in STYLES:
			mesh.visible = mesh.name == STYLES[choices.Style]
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
	if part == "Style":
		return STYLES.size()
	if part == "Shades":
		return 2
	return PALETTES[part].size()


func read(path: String) -> void:
	var file := ConfigFile.new()
	if path.is_empty() or not FileAccess.file_exists(path) or file.load(path) != OK:
		return
	for part in choices:
		var index: Variant = file.get_value("skater", part, 0)
		if index is int and index >= 0 and index < option_count(part):
			choices[part] = index


func save(path: String) -> Error:
	if path.is_empty():
		return OK
	var file := ConfigFile.new()
	for part in choices:
		file.set_value("skater", part, choices[part])
	return file.save(path)
