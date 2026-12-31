extends Node
## Gameplay root: environment setup + Escape → pause menu.


@onready var _pause_menu: CanvasLayer = $PauseMenu
var _trackpad: RefCounted
var _captured_pointer := false


func _ready() -> void:
	GameSession.controller_disconnected.connect(_controller_disconnected)
	_setup_environment()
	if PlatformCaps.has_trackpad_input():
		_trackpad = ClassDB.instantiate(&"SkateTrackpad")
		if not _trackpad.start(_trackpad_input):
			_trackpad = null
			push_warning("Could not attach trackpad controls to the game window")
	set_physics_process(_trackpad != null)
	if GameSession.pending_level_path in BridgeTrial.COURSES:
		for old in [$TouchControls, $TrickHud, $PauseMenu, $LineGuide]:
			old.hide()
			old.process_mode = Node.PROCESS_MODE_DISABLED
		var layer := CanvasLayer.new()
		layer.layer = 95
		add_child(layer)
		var bridge := BridgeHud.new()
		bridge.name = "BridgeHud"
		bridge.player = $Player
		layer.add_child(bridge)
		$Player.bridge = bridge
		return
	if GameSession.practising:
		for old in [$TrickHud, $LineGuide]:
			old.hide()
			old.process_mode = Node.PROCESS_MODE_DISABLED
		var lesson_hud := LessonHud.new()
		lesson_hud.name = "LessonHud"
		add_child(lesson_hud)
	elif GameSession.daily_day >= 0:
		var daily_hud := DailySpotHud.new()
		daily_hud.name = "DailySpotHud"
		add_child(daily_hud)
	elif GameSession.feel_index >= 0:
		var profile: Dictionary = SkateFeel.PROFILES[GameSession.feel_index]
		$SkateAudio.set_board_pitch(profile.pitch)
		if profile.has("fov_deg"):
			$World3D/CameraRig3D.fov_deg = profile.fov_deg
		_show_feel()
	if GameSession.daily_day < 0 and GameSession.timed_run:
		var hud := TrickMatchHud.new()
		hud.name = "TrickMatchHud"
		add_child(hud)
	elif GameSession.daily_day < 0:
		if GameSession.practising:
			GameSession.stats.play.start_spots(GameSession.progress.knows_basics())
		elif GameSession.is_park(GameSession.pending_level_path):
			GameSession.stats.play.start("FreeSkate")
		elif GameSession.pending_level_path == GameSession.RAIL_LEVEL and not GameSession.training.tutorial_complete():
			GameSession.stats.play.start("Tutorial")
		else:
			GameSession.stats.play.start("Lessons")
	if _pause_menu != null:
		_pause_menu.quit_to_menu.connect(_on_quit_to_menu)


func _exit_tree() -> void:
	_release_pointer()
	if _trackpad != null:
		_trackpad.stop()


func _physics_process(_delta: float) -> void:
	# AppKit routes the next touch to the view under the pointer. Capture
	# keeps it centered even after repeated swipes in the same direction.
	var player := $Player
	if not get_window().has_focus() or GameSession._loading.visible \
			or (player.daily != null and player.daily.watching) \
			or (player.lesson != null and player.lesson.result == SkateLesson.Result.LANDED) \
			or (player.bridge != null and player.bridge.trial != null and player.bridge.trial.finished):
		_release_pointer()
	elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_captured_pointer = true


func _release_pointer() -> void:
	if _captured_pointer and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_captured_pointer = false


func _trackpad_input(phase: StringName, point: Vector2) -> void:
	if not can_process() or GameSession._loading.visible:
		return
	if $Player.bridge != null:
		$Player.bridge.trackpad_input(phase, point)
	elif $Player.daily == null or not $Player.daily.watching:
		$TouchControls.trackpad_input(phase, point)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and is_node_ready():
		_release_pointer()
		$TouchControls.cancel_trackpad()
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_release_pointer()
		_interrupt_run()


func _controller_disconnected(device: int, was_active: bool) -> void:
	# A second finger or controller can change the displayed input hints
	# without taking ownership of a Quick Lines run.
	var bridge: BridgeHud = $Player.bridge
	if bridge != null and (bridge.line_pad != -1 or bridge.in_play()):
		was_active = device == bridge.line_pad
	if was_active:
		_interrupt_run()


func _interrupt_run() -> void:
	# Fullscreen transitions can move focus while the loading cover is up.
	# Results own their own paused tree and must retain focus on Retry.
	if not is_node_ready() or GameSession._loading.visible or $Player.get_sim() == null:
		return
	if get_tree().paused and not _pause_menu.is_open():
		return
	$Player.cancel_controls()
	if $Player.bridge != null:
		$Player.bridge.interrupt()
		return
	# A controller or keyboard can still send events to menus during a pause.
	# Ignore those holds on Resume. An ordinary Escape keeps physical holds.
	if not _pause_menu.resumed.is_connected($Player.cancel_controls):
		_pause_menu.resumed.connect($Player.cancel_controls, CONNECT_ONE_SHOT)
	_pause_menu.open_pause()


func _show_feel() -> void:
	var badge := VBoxContainer.new()
	badge.position = UiChrome.safe_area(get_viewport()).position + Vector2(20, 22)
	badge.add_theme_constant_override("separation", 0)
	var title := Label.new()
	title.text = SkateFeel.PROFILES[GameSession.feel_index].name.to_upper()
	title.add_theme_font_override("font", preload("res://assets/street/Anton-Regular.ttf"))
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", UiChrome.ink)
	var band := UiChrome.button_style(UiChrome.accent, UiChrome.accent)
	band.set_corner_radius_all(0)
	band.content_margin_left = 10
	band.content_margin_right = 10
	band.content_margin_top = 1
	band.content_margin_bottom = 1
	title.add_theme_stylebox_override("normal", band)
	badge.add_child(title)
	var hint := Button.new()
	hint.focus_mode = Control.FOCUS_NONE
	hint.pressed.connect(_next_feel)
	hint.text = "V   Swap & restart"
	hint.add_theme_font_override("font", UiChrome.BOLD)
	hint.add_theme_font_size_override("font_size", 15)
	var strip := band.duplicate() as StyleBoxFlat
	strip.bg_color = UiChrome.ink
	strip.border_color = UiChrome.ink
	strip.content_margin_top = 5
	strip.content_margin_bottom = 5
	for state in ["normal", "hover", "pressed"]:
		hint.add_theme_stylebox_override(state, strip)
	hint.add_theme_color_override("font_hover_color", UiChrome.accent)
	badge.add_child(hint)
	$TrickHud.add_child(badge)
	# Leave the mobile pause target clear. The same choices are in Pause.
	$TouchControls.visibility_changed.connect(func(): badge.visible = not $TouchControls.visible)
	badge.visible = not $TouchControls.visible


func _next_feel(step := 1) -> void:
	GameSession.restart_with_feel(posmod(GameSession.feel_index + step, SkateFeel.PROFILES.size()))


func _input(event: InputEvent) -> void:
	if GameSession.daily_day >= 0 or GameSession.feel_index < 0 or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_V and not event.is_command_or_control_pressed() and not event.alt_pressed:
		_next_feel(-1 if event.shift_pressed else 1)
		get_viewport().set_input_as_handled()


func _setup_environment() -> void:
	var we := get_node_or_null("World3D/WorldEnvironment") as WorldEnvironment
	if we == null:
		return
	if we.environment == null:
		var env := Environment.new()
		if not OS.has_feature("android"):
			env.background_mode = Environment.BG_CANVAS
			env.background_canvas_max_layer = -10
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("#c3bccc")
		env.ambient_light_energy = 0.49
		$World3D/FillLight.light_energy = 0.36
		$World3D/KeyLight.rotation_degrees = Vector3(-34, -29, 0)
		$World3D/KeyLight.light_color = Color("#ffe4be")
		$World3D/KeyLight.light_energy = 1.45
		we.environment = env
	# Keep soft key shadows — deck wood vs floor blue-grey needs the contrast.
	# Cap distance so spine_demo's 100m farm does not cascade the whole park.
	var key := get_node_or_null("World3D/KeyLight") as DirectionalLight3D
	if key != null:
		key.shadow_enabled = true
		key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		key.directional_shadow_max_distance = 28.0
		key.shadow_blur = 0.8


func _unhandled_input(event: InputEvent) -> void:
	if GameSession.pending_level_path in BridgeTrial.COURSES:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		if _pause_menu != null and _pause_menu.has_method("toggle_pause"):
			_pause_menu.toggle_pause()
			get_viewport().set_input_as_handled()


func _on_quit_to_menu() -> void:
	if GameSession.daily_day >= 0:
		GameSession.daily_back()
	else:
		GameSession.return_to_menu()
