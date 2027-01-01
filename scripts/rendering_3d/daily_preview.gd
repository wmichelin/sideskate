class_name DailyPreview
extends TextureRect
## Render the selected spot once, including its actual rails, banks and skyline.

const SKYLINE := preload("res://scripts/rendering_3d/skyline.gd")
var _view := SubViewport.new()
var _level := RampLevel.new()
var _camera := Camera3D.new()
var _sky := ShaderMaterial.new()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	_view.size = Vector2i(size)
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	texture = _view.get_texture()
	var sky := ColorRect.new()
	sky.show_behind_parent = true
	sky.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(sky)
	sky.size = size
	_sky.shader = preload("res://assets/street/waterfront.gdshader")
	_sky.set_shader_parameter("horizon", 0.65)
	_sky.set_shader_parameter("sun_x", 0.78)
	_sky.set_shader_parameter("sun_scale", 1.6)
	sky.material = _sky
	_level.name = "RampLevel"
	_level.level_path = ""
	_view.add_child(_level)
	var park := LevelVisual3D.new()
	park.level_path = NodePath("../RampLevel")
	_view.add_child(park)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, 33, 0)
	light.light_energy = 1.65
	light.shadow_enabled = true
	_view.add_child(light)
	_camera.environment = Environment.new()
	_camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_camera.environment.ambient_light_color = Color("#e2dbff")
	_camera.environment.ambient_light_energy = 0.76
	_camera.fov = 35
	_view.add_child(_camera)


func show_spot(spot: Dictionary) -> void:
	var style := DailySpots.style_for(spot.name)
	var keys := ["low_sky", "mid_sky", "high_sky", "distant"]
	for i in keys.size():
		_sky.set_shader_parameter(keys[i], Color(style.sky[i]))
	_sky.set_shader_parameter("moonlit", style.get("moonlit", false))
	_sky.set_shader_parameter("venue", SKYLINE.PLACES.get(style.venue))
	_sky.set_shader_parameter("has_venue", SKYLINE.PLACES.has(style.venue))
	_level.load_level(spot.path)
	var model := _level.model
	var start := WorldSpace.logical_to_world(model.spawn_x, model.spawn_z, 0.0)
	var forward := Vector3.RIGHT if model.spawn_facing == "l" else Vector3.LEFT
	_camera.position = start - forward * 1.8 + Vector3.UP * 1.55
	_camera.look_at(start + forward * 4.7 + Vector3.UP * 0.28)
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
