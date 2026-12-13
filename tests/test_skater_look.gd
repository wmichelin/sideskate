extends RefCounted

const MODEL := preload("res://assets/characters/ssk_skater.glb")
const MENU := preload("res://scenes/start_menu.tscn")


func cases() -> Array:
	return ["local_profile", "independent_instances", "preview_cancel_and_save"]


func run() -> bool:
	return local_profile() and independent_instances() and preview_cancel_and_save()


func local_profile() -> bool:
	var path := "user://test-skater-%d.cfg" % Time.get_ticks_usec()
	var outfit := SkaterLook.new()
	for part in outfit.choices:
		outfit.choices[part] = outfit.option_count(part) - 1
	var ok := outfit.save(path) == OK
	var restored := SkaterLook.new()
	restored.read(path)
	ok = ok and restored.choices == outfit.choices
	var file := ConfigFile.new()
	file.set_value("skater", "Style", -1)
	file.set_value("skater", "Headwear", 6)
	file.set_value("skater", "Shades", "true")
	file.set_value("skater", "Cargo", 2)
	ok = ok and file.save(path) == OK
	var partial := SkaterLook.new()
	partial.read(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok and partial.choices.Style == 0 and partial.choices.Headwear == 0 \
		and partial.choices.Shades == 0 and partial.choices.Cargo == 2


func _color(rider: Node, part: String) -> Color:
	var body := rider.find_child("Skater_Mesh", true, false) as MeshInstance3D
	for i in body.mesh.get_surface_count():
		if body.mesh.surface_get_material(i).resource_name == part:
			return body.get_active_material(i).albedo_color
	return Color.TRANSPARENT


func independent_instances() -> bool:
	var a := MODEL.instantiate()
	var b := MODEL.instantiate()
	var look := SkaterLook.new()
	look.choices.Style = 2
	for part in SkaterLook.PALETTES:
		look.choices[part] = 3
	look.apply(b)
	var ok: bool = b.find_child("Curls", true, false).visible and not b.find_child("Beanie", true, false).visible
	for part in ["Hoodie", "Hair", "Skin", "Cargo", "Shoes"]:
		ok = ok and _color(a, part).to_html(false) == SkaterLook.PALETTES[part][0]
		ok = ok and _color(b, part) == Color(SkaterLook.PALETTES[part][3])
	a.free()
	b.free()
	return ok


func preview_cancel_and_save() -> bool:
	var menu = MENU.instantiate()
	var original := GameSession.skater_look
	var path := GameSession.skater_path
	GameSession.skater_look = SkaterLook.new()
	GameSession.skater_path = ""
	(Engine.get_main_loop() as SceneTree).root.add_child(menu)
	menu.get_node("%SkaterButton").pressed.emit()
	var creator: SkaterCreator = menu._creator
	creator._styles[2].pressed.emit()
	creator.get_node("Hoodie4").pressed.emit()
	var ok: bool = creator.get_node("Headwear1").disabled and GameSession.skater_look.choices.Hoodie == 0
	ok = ok and _color(menu._rider, "Hoodie") == Color(SkaterLook.PALETTES.Hoodie[4])
	creator.closed.emit()
	ok = ok and _color(menu._rider, "Hoodie") == Color(SkaterLook.PALETTES.Hoodie[0])
	menu.get_node("%SkaterButton").pressed.emit()
	creator = menu._creator
	creator._styles[1].pressed.emit()
	creator._shades.pressed.emit()
	creator.get_node("Hoodie3").pressed.emit()
	creator._save()
	var presenter := LogicalPosePresenter3D.new()
	presenter.skater_mesh = MODEL
	menu.add_child(presenter)
	ok = ok and presenter.find_child("Cap", true, false).visible and presenter.find_child("Shades", true, false).visible
	ok = ok and not presenter.find_child("Beanie", true, false).visible
	ok = ok and _color(presenter, "Hoodie") == Color(SkaterLook.PALETTES.Hoodie[3])
	menu.free()
	GameSession.skater_look = original
	GameSession.skater_path = path
	return ok
