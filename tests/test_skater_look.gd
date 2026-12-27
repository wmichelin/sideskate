extends RefCounted

const MODEL := preload("res://assets/street/street_skater.glb")
const MENU := preload("res://scenes/start_menu.tscn")


func cases() -> Array:
	return ["local_profile", "damaged_outfit", "wardrobe", "stance", "independent_instances", "preview_cancel_and_save"]


func run() -> bool:
	return local_profile() and damaged_outfit() and wardrobe() and stance() and independent_instances() and preview_cancel_and_save()


func local_profile() -> bool:
	var path := "user://test-skater-%d.cfg" % Time.get_ticks_usec()
	var outfit := SkaterLook.new()
	for part in outfit.choices:
		outfit.choices[part] = outfit.option_count(part) - 1
	var ok := outfit.save(path) == OK
	var restored := SkaterLook.new()
	restored.read(path)
	ok = ok and restored.choices == outfit.choices
	var current := path + ".street"
	var migrated := SkaterLook.new()
	migrated.read(current, path)
	ok = ok and migrated.choices == outfit.choices
	var newer := SkaterLook.new()
	ok = ok and newer.save(current) == OK
	migrated.read(current, path)
	ok = ok and migrated.choices == newer.choices
	DirAccess.remove_absolute(ProjectSettings.globalize_path(current))
	var file := ConfigFile.new()
	file.set_value("skater", "Style", -1)
	file.set_value("skater", "Headwear", 6)
	file.set_value("skater", "Shades", "true")
	file.set_value("skater", "Cargo", 2)
	ok = ok and file.save(path) == OK
	var partial := SkaterLook.new()
	partial.read(path)
	file.set_value("skater", "Style", 2)
	ok = ok and file.save(path) == OK
	var legacy := SkaterLook.new()
	legacy.read(path)
	ok = ok and legacy.choices.Hat == 2 and legacy.choices.Cut == 0 and not legacy.goofy
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok and partial.choices.Hat == 0 and partial.choices.Headwear == 0 \
		and partial.choices.Shades == 0 and partial.choices.Cargo == 2


func damaged_outfit() -> bool:
	var path := "user://test-skater-%d.cfg" % Time.get_ticks_usec()
	var legacy := path + ".legacy"
	var look := SkaterLook.new(7)
	var ok := look.save(legacy) == OK
	look.choices.Stance = 1
	look.choices.Deck = 1
	look.choices.Headwear = 6
	ok = ok and look.save(path) == OK
	look.choices.Cut = 1
	ok = ok and look.save(path) == OK and ProfileFile.replace_text(path, "damaged") == OK
	var restored := SkaterLook.new(7)
	restored.read(path, legacy)
	ok = ok and restored.goofy and restored.choices.Headwear == 6 and restored.choices.Deck == 1
	DirAccess.remove_absolute(path + ".bak")
	restored.read(path, legacy)
	ok = ok and not restored.goofy and restored.choices.Headwear == 0 \
			and restored.save(path) == ERR_FILE_CORRUPT and FileAccess.get_file_as_string(path) == "damaged"
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(legacy)
	return ok


func _color(rider: Node, part: String) -> Color:
	var body := rider.find_child("Curls" if part == "Hair" else "Skater_Mesh", true, false) as MeshInstance3D
	for i in body.mesh.get_surface_count():
		if body.mesh.surface_get_material(i).resource_name == part:
			var material := body.get_active_material(i)
			if material is ShaderMaterial:
				return material.get_shader_parameter("pigment")
			return material.albedo_color
	return Color.TRANSPARENT


func independent_instances() -> bool:
	var a := MODEL.instantiate()
	var b := MODEL.instantiate()
	SkaterLook.new().apply(a)
	var look := SkaterLook.new()
	look.choices.Hat = 2
	for part in SkaterLook.PALETTES:
		look.choices[part] = 3
	look.apply(b)
	var ok: bool = b.find_child("Curls", true, false).visible and not b.find_child("Beanie", true, false).visible
	for part in ["Hoodie", "Hair", "Skin", "Cargo", "Shoes"]:
		ok = ok and _color(a, part).to_html(false) == SkaterLook.PALETTES[part][0]
		ok = ok and _color(b, part) == Color(SkaterLook.PALETTES[part][3])
	_free_rider(a)
	_free_rider(b)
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
	creator._hats.pressed.emit()
	creator.get_node("Hoodie4").pressed.emit()
	var ok: bool = creator.get_node("Headwear1").disabled and GameSession.skater_look.choices.Hoodie == 0
	ok = ok and _color(menu._rider, "Hoodie") == Color(SkaterLook.PALETTES.Hoodie[4])
	creator.closed.emit()
	ok = ok and _color(menu._rider, "Hoodie") == Color(SkaterLook.PALETTES.Hoodie[0])
	menu.get_node("%SkaterButton").pressed.emit()
	creator = menu._creator
	creator._cuts.pressed.emit()
	creator._stances[1].pressed.emit()
	creator._shades.pressed.emit()
	creator.get_node("Hoodie3").pressed.emit()
	creator._save()
	var presenter := LogicalPosePresenter3D.new()
	presenter.skater_mesh = MODEL
	menu.add_child(presenter)
	ok = ok and presenter.find_child("Cap", true, false).visible and presenter.find_child("Shades", true, false).visible
	ok = ok and not presenter.find_child("Beanie", true, false).visible and presenter.find_child("Crop", true, false).visible and GameSession.skater_look.goofy
	ok = ok and _color(presenter, "Hoodie") == Color(SkaterLook.PALETTES.Hoodie[3])
	menu.free()
	GameSession.skater_look = original
	GameSession.skater_path = path
	return ok


func wardrobe() -> bool:
	var rider := MODEL.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(rider)
	var look := SkaterLook.new()
	var ok := true
	for cut in SkaterLook.CUTS.size():
		for hat in SkaterLook.HATS.size():
			look.choices.Cut = cut
			look.choices.Hat = hat
			look.apply(rider)
			for style in SkaterLook.CUTS:
				if style != "Bald":
					var visible: bool = style == SkaterLook.CUTS[cut]
					ok = ok and rider.find_child(style, true, false).visible == visible
					ok = ok and rider.find_child(style + "Top", true, false).visible == (visible and SkaterLook.HATS[hat] == "None")
			for cap in SkaterLook.HATS:
				if cap != "None":
					ok = ok and rider.find_child(cap, true, false).visible == (cap == SkaterLook.HATS[hat])
	_free_rider(rider)
	return ok


func _free_rider(rider: Node) -> void:
	# Keep the overrides alive through mesh destruction on the dummy renderer.
	var overrides: Array[Material] = []
	for mesh: MeshInstance3D in rider.find_children("*", "MeshInstance3D", true, false):
		for index in mesh.mesh.get_surface_count():
			overrides.append(mesh.get_surface_override_material(index))
	rider.free()


func stance() -> bool:
	var rider := MODEL.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(rider)
	var rig: Skeleton3D = rider.find_children("*", "Skeleton3D", true, false)[0]
	var animator: AnimationPlayer = rider.find_children("*", "AnimationPlayer", true, false)[0]
	var stance := SkaterStance.new(rig)
	var ok := true
	var left := rig.find_bone("foot.L")
	var right := rig.find_bone("foot.R")
	for clip in ["ride_idle", "ollie_pop", "kickflip", "grind", "landing"]:
		animator.play(clip)
		animator.seek(animator.current_animation_length * 0.4, true)
		animator.advance(0.0)
		var lead := rig.get_bone_global_pose(left).origin
		var trail := rig.get_bone_global_pose(right).origin
		stance.mirror()
		ok = ok and lead.x > trail.x and rig.get_bone_global_pose(right).origin.distance_to(Basis.FLIP_Z * lead) < 0.001
		ok = ok and rig.get_bone_global_pose(left).origin.distance_to(Basis.FLIP_Z * trail) < 0.001
		for i in rig.get_bone_count():
			ok = ok and rig.get_bone_global_pose(i).basis.determinant() > 0.0
		stance.restore()
		ok = ok and rig.get_bone_global_pose(left).origin.distance_to(lead) < 0.001
	rider.free()
	return ok
