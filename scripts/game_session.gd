extends Node
## Holds cross-scene state for level selection and scene routing.

const GAMEPLAY_SCENE := "res://scenes/main.tscn"
const MENU_SCENE := "res://scenes/start_menu.tscn"
const WARM_UP_LEVEL := "res://levels/tutorial/warm_up.ssk"
const RAIL_LEVEL := "res://levels/first_line.ssk"
const AIR_OUT_LEVEL := "res://levels/tutorial/air_out.ssk"
const HARBOR_LEVEL := "res://levels/harbor_yard.ssk"
const LAVA_LEVEL := "res://levels/lava_loop.ssk"
const BOWLS_LEVEL := "res://levels/moonlit_bowls.ssk"
const HALFPIPE_LEVEL := "res://levels/dawn_halfpipe.ssk"
const SUNSET_LEVEL := "res://levels/sunset.ssk"

const PARKS := [RAIL_LEVEL, SUNSET_LEVEL, HARBOR_LEVEL, LAVA_LEVEL, BOWLS_LEVEL, HALFPIPE_LEVEL]
var selected_park := RAIL_LEVEL

const _WEB_FULLSCREEN_JS := """
(function () {
	var el = document.getElementById('canvas') || document.body || document.documentElement;
	var req = el.requestFullscreen || el.webkitRequestFullscreen || el.msRequestFullscreen;
	if (req) {
		var p = req.call(el);
		if (p && typeof p.catch === 'function') p.catch(function () {});
	}
})()
"""

var progress: ParkProgress
var street_preview := OS.has_feature("street_preview") or (
		OS.is_debug_build() and OS.get_environment("SLASHFM_STREET_PREVIEW") == "1")
var street := false
var style_path := "user://presentation.cfg"
var skater_look: SkaterLook
var skater_path := "user://skater.cfg"
var pending_level_path: String = ""
var using_gamepad: bool = false
var _web_fullscreen_done: bool = false


func _ready() -> void:
	KeyboardFlips.register_actions()
	var testing := "--report" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless"
	if testing:
		style_path = ""
	var config := ConfigFile.new()
	if street_preview and not style_path.is_empty() and FileAccess.file_exists(style_path):
		config.load(style_path)
	_select_style(street_preview and config.get_value("display", "street", true) == true)
	progress = ParkProgress.new("" if testing else "user://park_records.cfg")
	if OS.has_feature("web"):
		# Best-effort at boot (usually blocked without a gesture).
		call_deferred("_try_web_fullscreen", false)


func _select_style(enabled: bool) -> void:
	street = enabled
	UiChrome.set_street(street)
	skater_path = "user://street_skater.cfg" if street else "user://skater.cfg"
	if style_path.is_empty():
		skater_path = ""
	skater_look = SkaterLook.new(street)
	skater_look.read(skater_path)


func switch_style() -> void:
	if not street_preview:
		return
	_select_style(not street)
	if not style_path.is_empty():
		var config := ConfigFile.new()
		config.set_value("display", "street", street)
		if config.save(style_path) != OK:
			push_warning("Could not save presentation preference")
	get_tree().reload_current_scene.call_deferred()


func _input(event: InputEvent) -> void:
	# Keep the button labels selected in the menu when a park loads or restarts.
	if (event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.3):
		using_gamepad = true
	elif (event is InputEventKey or event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		using_gamepad = false
	if _web_fullscreen_done or not OS.has_feature("web"):
		return
	var gesture := false
	if event is InputEventScreenTouch:
		gesture = (event as InputEventScreenTouch).pressed
	elif event is InputEventMouseButton:
		gesture = (event as InputEventMouseButton).pressed
	if gesture:
		_try_web_fullscreen(true)


func can_play(path: String) -> bool:
	return path == RAIL_LEVEL or path not in PARKS or progress.parks_open()


func play_level(path: String) -> void:
	if not can_play(path):
		return
	if path in PARKS:
		selected_park = path
	_load_scene(path)


func _load_scene(path: String) -> void:
	_try_web_fullscreen(true)
	pending_level_path = path
	_change_scene_deferred(GAMEPLAY_SCENE)


func return_to_menu() -> void:
	pending_level_path = ""
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	_change_scene_deferred(MENU_SCENE)


func _try_web_fullscreen(from_gesture: bool) -> void:
	if not OS.has_feature("web") or _web_fullscreen_done:
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	JavaScriptBridge.eval(_WEB_FULLSCREEN_JS, true)
	# Browsers ignore fullscreen without a gesture; lock only after one.
	if from_gesture:
		_web_fullscreen_done = true


func _change_scene_deferred(scene_path: String) -> void:
	## Never swap scenes mid-input / mid-_ready; Escape and menu buttons both use this.
	var tree := get_tree()
	if tree == null:
		return
	tree.call_deferred("change_scene_to_file", scene_path)
