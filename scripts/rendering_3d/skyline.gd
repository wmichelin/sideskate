extends CanvasLayer
## Canvas backdrop behind the 3D park. Distant buildings track camera travel.

# Colors run from horizon to high sky. Other parks keep the title sunset.
const PALETTES := {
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
	var canvas := ColorRect.new()
	_sky.shader = preload("res://assets/shaders/sunset.gdshader")
	level.rebuilt.connect(_set_palette)
	if level.model != null:
		_set_palette()
	canvas.material = _sky
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _set_palette() -> void:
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
