class_name SkaterLook
extends RefCounted
## Appearance belongs to this device. Never change shared imported materials.

const CUTS := ["Curls", "Crop", "Shag", "Braids", "Ponytail", "Bald"]
const HATS := ["Beanie", "Cap", "None", "Backwards", "Bucket"]
const STANCES := ["Regular", "Goofy"]
const PALETTES := {
	"Skin": ["bc815d", "f9d7b9", "edb089", "b67350", "895038", "5e3429"],
	"Hair": ["241b16", "101014", "834e31", "cbaa72", "ab5767", "a7a19d"],
	"Headwear": ["242222", "742d21", "ab7e43", "333952", "d6cbb4", "424b39", "ffbd29"],
	"Hoodie": ["292626", "80302e", "b39b72", "394737", "354357", "e3dac8", "ff397b"],
	"Cargo": ["485873", "29374c", "404b36", "aa855a", "78635b", "252429"],
	"Shoes": ["201e1c", "952d24", "a07d54", "2c4837", "363f56", "e3dac8"],
}
var reward_days: int
var _records: ParkProgress
var choices := {"Deck": 0, "Cut": 0, "Hat": 1, "Stance": 0, "Shades": 0}
var goofy: bool:
	get: return choices.Stance == 1


func _init(days := 0, records: ParkProgress = null) -> void:
	reward_days = days
	_records = records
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
			if source.resource_name in ["Hoodie", "Ribbing", "Cargo", "Headwear"]:
				var fabric := mesh.get_surface_override_material(index) as ShaderMaterial
				if fabric == null:
					fabric = ShaderMaterial.new()
					fabric.shader = preload("res://assets/street/cloth.gdshader")
					fabric.set_shader_parameter("weave", preload("res://assets/street/fabric.jpg"))
					fabric.set_shader_parameter("denim", source.resource_name == "Cargo")
					mesh.set_surface_override_material(index, fabric)
				fabric.set_shader_parameter("pigment", colors[source.resource_name])
				continue
			var local := mesh.get_surface_override_material(index) as StandardMaterial3D
			if local == null:
				local = source.duplicate()
				mesh.set_surface_override_material(index, local)
			local.albedo_color = colors[source.resource_name]


## Saved board IDs are sparse. The original Daily Spot prize always stays ID 1.
func available_decks() -> Array:
	var decks := BoardGraphics.STARTERS.duplicate()
	if reward_days >= DailyProgress.DECK_DAY:
		decks.append(BoardGraphics.MINT)
	if _records != null:
		for course in BoardGraphics.PRIZES:
			if _records.mastered(course):
				decks.append(BoardGraphics.PRIZES[course])
	return decks


func option_count(part: String) -> int:
	if part == "Deck":
		return available_decks().size()
	if part == "Hoodie" and reward_days < DailyProgress.TEE_DAY:
		return PALETTES[part].size() - 1
	if part == "Headwear" and reward_days < DailyProgress.HAT_DAY:
		return PALETTES[part].size() - 1
	if part == "Cut":
		return CUTS.size()
	if part == "Hat":
		return HATS.size()
	if part == "Stance":
		return STANCES.size()
	if part == "Shades":
		return 2
	return PALETTES[part].size()


func read(path: String, legacy_path := "") -> void:
	# Keep the newer outfit when both profiles exist. Older saves use the
	# same option indices and keep their own file until the player saves.
	var file := ProfileFile.read(path)
	if (file == null or not file.has_section("skater")) and not legacy_path.is_empty():
		file = ProfileFile.read(legacy_path)
	if file == null or not file.has_section("skater"):
		return
	# Legacy Style 0/1/2 meant beanie, cap or bare curls.
	var legacy: Variant = file.get_value("skater", "Style", 0)
	if not legacy is int or legacy not in [0, 1, 2]:
		legacy = 0
	for part in choices:
		var index: Variant = file.get_value("skater", part, legacy if part == "Hat" else 0)
		if not index is int:
			continue
		if part == "Deck":
			if index in available_decks():
				choices.Deck = index
		elif index >= 0 and index < option_count(part):
			choices[part] = index


func save(path: String) -> Error:
	if choices.Deck not in available_decks():
		return ERR_INVALID_DATA
	if path.is_empty():
		return OK
	var file := ConfigFile.new()
	for part in choices:
		file.set_value("skater", part, choices[part])
	return ProfileFile.save(path, file)
