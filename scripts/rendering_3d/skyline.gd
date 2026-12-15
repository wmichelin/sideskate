extends CanvasLayer
## Backdrop behind the 3D park. Distant buildings track camera travel.

@onready var level: RampLevel = $"../RampLevel"
@onready var camera: CameraRig3D = $"../World3D/CameraRig3D"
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
		_sky.shader = preload("res://assets/street/waterfront.gdshader")
		var canvas := ColorRect.new()
		canvas.material = _sky
		canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(canvas)
		canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sky.set_shader_parameter("bay", preload("res://assets/street/harbor.jpg"))
	level.rebuilt.connect(_set_palette)
	if level.model != null:
		_set_palette()


func _set_palette() -> void:
	var grades := {
		GameSession.SPINE_LEVEL: Color("#99a6cb"),
		GameSession.LAVA_LEVEL: Color("#ffac82"),
		GameSession.BOWLS_LEVEL: Color("#6373a7"),
		GameSession.HALFPIPE_LEVEL: Color("#ffd5bd"),
		GameSession.SUNSET_LEVEL: Color("#ffb18a"),
	}
	_sky.set_shader_parameter("grade", grades.get(level.level_path, Color.WHITE))


func _process(_delta: float) -> void:
	var pos := camera.global_position
	_sky.set_shader_parameter("travel", 0.0 if level.model != null and level.model.wrap_x > 0.0 else -pos.x)
	_sky.set_shader_parameter("horizon", clampf(0.244 + pos.y * 0.018, 0.24, 0.40))
