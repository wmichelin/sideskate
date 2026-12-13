extends CanvasLayer
## Backdrop behind the 3D park. Distant buildings track camera travel.

# Colors run from horizon to high sky. Other parks keep the title sunset.
const PALETTES := {
	GameSession.HALFPIPE_LEVEL: ["#ffb18b", "#8eead2", "#226494", "#9575a2"],
	GameSession.HARBOR_LEVEL: ["#fff0c3", "#6bd4df", "#3767bb", "#549cbc"],
	GameSession.LAVA_LEVEL: ["#ffce73", "#f55443", "#4f265e", "#ac4154"],
	GameSession.BOWLS_LEVEL: ["#af85ef", "#46448f", "#101b46", "#4e4792"],
}

@onready var level: RampLevel = $"../RampLevel"
@onready var camera: CameraRig3D = $"../World3D/CameraRig3D"
var _drift := 0.0
var _sky := ShaderMaterial.new()


func _ready() -> void:
	layer = -10
	if OS.has_feature("android"):
		# Draw in the park pass so the Android framebuffer does not need
		# to preserve a previous canvas pass through 3D multisampling.
		_sky.shader = preload("res://assets/shaders/park_sky.gdshader")
		var backdrop := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(2, 2)
		backdrop.mesh = quad
		backdrop.material_override = _sky
		backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		backdrop.extra_cull_margin = 10.0
		camera.add_child(backdrop)
	else:
		if GameSession.street:
			_sky.shader = load("res://assets/street/waterfront.gdshader")
			_sky.set_shader_parameter("bay", load("res://assets/street/harbor.jpg"))
		else:
			_sky.shader = preload("res://assets/shaders/sunset.gdshader")
		var canvas := ColorRect.new()
		canvas.material = _sky
		canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(canvas)
		canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	level.rebuilt.connect(_set_palette)
	if level.model != null:
		_set_palette()


func _set_palette() -> void:
	if GameSession.street and not OS.has_feature("android"):
		var grades := {
			GameSession.LAVA_LEVEL: Color("#ffac82"),
			GameSession.BOWLS_LEVEL: Color("#6373a7"),
			GameSession.HALFPIPE_LEVEL: Color("#ffd5bd"),
			GameSession.SUNSET_LEVEL: Color("#ffb18a"),
		}
		_sky.set_shader_parameter("grade", grades.get(level.level_path, Color.WHITE))
		return
	var palette: Array = PALETTES.get(level.level_path, [])
	var keys := ["low_sky", "mid_sky", "high_sky", "distant"]
	for i in keys.size():
		_sky.set_shader_parameter(keys[i], Color(palette[i]) if not palette.is_empty() else null)
	_sky.set_shader_parameter("moonlit", level.level_path == GameSession.BOWLS_LEVEL)


func _process(delta: float) -> void:
	_drift += delta * 0.009
	_sky.set_shader_parameter("cloud_drift", _drift)
	var pos := camera.global_position
	_sky.set_shader_parameter("travel", -pos.x)
	_sky.set_shader_parameter("horizon", clampf(0.244 + pos.y * 0.018, 0.24, 0.40))
