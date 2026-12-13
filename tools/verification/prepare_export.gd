extends SceneTree
## Godot follows external scene resources during export. GDScript loads its
## class and preload dependencies when these release entry points are loaded.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var preset := ConfigFile.new()
	if args.size() not in [1, 3, 5] or preset.load("res://export/html5_prod.cfg") != OK:
		push_error("Expected a release preset and a destination for the resolved preset")
		quit(1)
		return
	var selected: PackedStringArray = preset.get_value("preset.0", "export_files")
	# Keep roots alive so their dependencies stay cached during the scan.
	var roots: Array[Resource] = []
	for path in selected:
		var resource := ResourceLoader.load(path)
		if resource == null:
			push_error("Cannot resolve release entry point " + path)
			quit(1)
			return
		roots.append(resource)
	for directory in ["res://scripts", "res://scenes", "res://assets", "res://themes"]:
		_collect_loaded(directory, selected)
	selected.sort()
	preset.set_value("preset.0", "export_files", selected)
	if args.size() == 3:
		if args[0] not in ["apk", "aab"] or not args[1].is_valid_int() or int(args[1]) <= 0:
			push_error("Expected apk or aab and a positive Android version code")
			quit(1)
			return
		_android_preset(preset, args[0] == "aab", int(args[1]))
	elif args.size() == 5:
		var ios := _ios_preset(preset, args)
		if ios == null:
			push_error("Failed to prepare iOS release assets")
			quit(1)
			return
		preset = ios
	# The exploration is opt-in. Ordinary exports contain only Classic assets.
	if OS.get_environment("SLASHFM_STREET_PREVIEW") == "1":
		var features: String = preset.get_value("preset.0", "custom_features", "")
		preset.set_value("preset.0", "custom_features", (features + ",street_preview").trim_prefix(","))
		for item in ResourceLoader.list_directory("res://assets/street"):
			selected.append("res://assets/street/" + item)
		preset.set_value("preset.0", "export_files", selected)
		preset.set_value("preset.0", "include_filter", preset.get_value("preset.0", "include_filter") + ",assets/street/OFL.txt")
	var error := preset.save(args[-1])
	if error != OK:
		push_error("Cannot write resolved release preset: " + error_string(error))
	quit(0 if error == OK else 1)


func _collect_loaded(directory: String, selected: PackedStringArray) -> void:
	for name in ResourceLoader.list_directory(directory):
		var path := directory.path_join(name)
		if name.ends_with("/"):
			_collect_loaded(path, selected)
		elif ResourceLoader.has_cached(path) and path not in selected:
			selected.append(path)


# Direct installs must be able to coexist with a Google Play signed install.
func _android_preset(preset: ConfigFile, play: bool, code: int) -> void:
	preset.set_value("preset.0", "name", "Android")
	preset.set_value("preset.0", "platform", "Android")
	preset.erase_section_key("preset.0", "export_path")
	var section := "preset.0.options"
	preset.erase_section(section)
	preset.set_value(section, "gradle_build/use_gradle_build", play)
	preset.set_value(section, "gradle_build/export_format", 1 if play else 0)
	preset.set_value(section, "version/code", code)
	preset.set_value(section, "version/name", "1.0.%d" % code)
	preset.set_value(section, "package/unique_name", "com.wmichelin.sideskate" + ("" if play else ".direct"))
	preset.set_value(section, "package/name", "SideSkate" if play else "SideSkate Direct")
	# Sign after export so Godot and Gradle never need access to the credentials.
	preset.set_value(section, "package/signed", false)
	preset.set_value(section, "launcher_icons/main_192x192", "res://icon.svg")


func _ios_preset(base: ConfigFile, args: PackedStringArray) -> ConfigFile:
	var preset := ConfigFile.new()
	if preset.load("res://export/ios_prod.cfg") != OK:
		return null
	for key in base.get_section_keys("preset.0"):
		if not preset.has_section_key("preset.0", key):
			preset.set_value("preset.0", key, base.get_value("preset.0", key))
	if args[3] == "simulator":
		preset.set_value("preset.0", "custom_features", "ios_simulator")
	var section := "preset.0.options"
	preset.set_value(section, "application/app_store_team_id", args[0])
	preset.set_value(section, "application/bundle_identifier", args[1])
	preset.set_value(section, "application/version", args[2])
	var icon := Image.new()
	if icon.load_svg_from_string(FileAccess.get_file_as_string("res://icon.svg")) != OK:
		return null
	icon.convert(Image.FORMAT_RGB8)
	var sizes := {"icons/icon_1024x1024": 1024, "storyboard/custom_image@2x": 256, "storyboard/custom_image@3x": 384}
	for key in sizes:
		var path := args[-1].get_base_dir().path_join("icon-%d.png" % sizes[key])
		var image := icon.duplicate() as Image
		image.resize(sizes[key], sizes[key], Image.INTERPOLATE_LANCZOS)
		if image.save_png(path) != OK:
			return null
		preset.set_value(section, key, path)
	return preset
