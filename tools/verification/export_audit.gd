extends SceneTree
## Run from an empty project so loose checkout files cannot conceal omissions.

var checks: Array = []
var files: PackedStringArray = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		print("Expected package path, report path and release level filenames")
		quit(1)
		return
	_check("package_mounted", ProjectSettings.load_resource_pack(args[0]))
	_scan("res://")
	var expected_levels := args.slice(2)
	var packaged_levels: PackedStringArray = []
	for path in files:
		if path.ends_with(".ssk"):
			packaged_levels.append(path.trim_prefix("res://levels/"))
	packaged_levels.sort()
	_check("release_catalog", packaged_levels == expected_levels)
	for level in expected_levels:
		var path := "res://levels/" + level
		_check("packaged:" + path, FileAccess.file_exists(path) and not FileAccess.get_file_as_string(path).is_empty())
	for path in ["res://scenes/start_menu.tscn", "res://scenes/main.tscn", "res://scripts/sim/player_sim.gd", "res://scenes/controls_panel.tscn", "res://assets/fonts/DejaVuSans.ttf", "res://assets/fonts/DejaVuSans-Bold.ttf", "res://assets/street/street_skater.glb", "res://assets/slashfm.svg", "res://assets/shaders/home_wave.gdshader", "res://assets/street/Anton-Regular.ttf"]:
		_check("packaged:" + path, ResourceLoader.exists(path))
	for name in ["endless_alley", "school_yard", "shopping_mall", "skate_park", "mexico", "new_york"]:
		var path := "res://assets/street/%s.jpg" % name
		_check("preview:" + name, ResourceLoader.exists(path))
	for path in ["res://assets/street/OFL.txt", "res://assets/fonts/LICENSE-DejaVu.txt"]:
		_check("font_license:" + path, FileAccess.file_exists(path) and not FileAccess.get_file_as_string(path).is_empty())
	_check("single_presentation", not Array(files).any(func(p): return p.begins_with("res://assets/parks/") or "ssk_skater.glb" in p))
	for cue in ["wheels", "rail", "pop", "landing", "fall"]:
		var path := "res://assets/audio/%s.wav" % cue
		var stream := ResourceLoader.load(path) as AudioStreamWAV
		_check("playable:" + path, stream != null and stream.get_length() > 0.0)
	var music := ResourceLoader.load("res://assets/audio/concrete_sunset.ogg") as AudioStreamOggVorbis
	_check("concrete_sunset_loop", music != null and music.loop and absf(music.get_length() - 146.087) < 0.05)
	var unexpected: Array[String] = []
	for path in files:
		if path in ["res://project.binary", "res://project.godot", "res://icon.svg", "res://icon.svg.import"]:
			continue
		var directory := path.trim_prefix("res://").get_slice("/", 0)
		if directory not in [".godot", "assets", "levels", "scenes", "scripts", "themes"] or "release-package-canary" in path:
			unexpected.append(path)
	_check("release_files_only", unexpected.is_empty())
	if not unexpected.is_empty():
		print("Unexpected package entries: ", unexpected)
	var failed := checks.filter(func(item): return not item.ok).size()
	var report := {"schema_version": 1, "completed": true, "checks": checks, "check_count": checks.size(), "failed": failed, "errors": [], "files": files}
	var output := FileAccess.open(args[1], FileAccess.WRITE)
	if output == null:
		quit(1)
		return
	output.store_string(JSON.stringify(report, "  "))
	output.close()
	print("PACKAGE_COMPLETE ", JSON.stringify({"checks": checks.size(), "failed": failed}))
	quit(0 if failed == 0 else 1)


func _check(label: String, ok: bool) -> void:
	checks.append({"name": label, "ok": ok})
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _scan(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for file in directory.get_files():
		files.append(path.path_join(file))
	for child in directory.get_directories():
		_scan(path.path_join(child))
