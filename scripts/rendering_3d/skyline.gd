extends CanvasLayer
## Canvas backdrop behind the 3D park. Distant buildings track camera travel.

@onready var camera: CameraRig3D = $"../World3D/CameraRig3D"
var _drift := 0.0
var _sky := ShaderMaterial.new()


func _ready() -> void:
	layer = -10
	var canvas := ColorRect.new()
	_sky.shader = preload("res://assets/shaders/sunset.gdshader")
	canvas.material = _sky
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	_drift += delta * 0.009
	_sky.set_shader_parameter("cloud_drift", _drift)
	var pos := camera.global_position
	_sky.set_shader_parameter("travel", -pos.x)
	_sky.set_shader_parameter("horizon", clampf(0.244 + pos.y * 0.018, 0.24, 0.40))
