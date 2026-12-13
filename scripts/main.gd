extends Node
## Gameplay root: environment setup + Escape → pause menu.


@onready var _pause_menu: CanvasLayer = $PauseMenu


func _ready() -> void:
	_setup_environment()
	if _pause_menu != null:
		_pause_menu.quit_to_menu.connect(_on_quit_to_menu)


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
		env.ambient_light_color = Color("#c2caef")
		env.ambient_light_energy = 0.68
		if GameSession.street:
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
	if event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		if _pause_menu != null and _pause_menu.has_method("toggle_pause"):
			_pause_menu.toggle_pause()
			get_viewport().set_input_as_handled()


func _on_quit_to_menu() -> void:
	GameSession.return_to_menu()
