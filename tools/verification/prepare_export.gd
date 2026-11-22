extends SceneTree
## Godot follows external scene resources during export. GDScript loads its
## class and preload dependencies when these release entry points are loaded.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var preset := ConfigFile.new()
	if args.size() != 1 or preset.load("res://export/html5_prod.cfg") != OK:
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
	var error := preset.save(args[0])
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
