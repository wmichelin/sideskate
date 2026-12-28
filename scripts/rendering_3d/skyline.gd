extends CanvasLayer
## Backdrop behind the 3D park. Distant buildings track camera travel.

const PLACES := {
	ParkGoals.YARD: preload("res://assets/places/school.svg"),
	ParkGoals.MALL: preload("res://assets/places/mall.svg"),
	ParkGoals.PARK: preload("res://assets/places/park.svg"),
	ParkGoals.MEXICO: preload("res://assets/places/mexico.svg"),
	ParkGoals.NYC: preload("res://assets/places/new_york.svg"),
}
# Horizon, middle, zenith and distant towers.
const PALETTES := {
	ParkGoals.TURNTABLE: ["#ffd66e", "#ff846c", "#5936b5", "#cf6994"],
	ParkGoals.HALFPIPE: ["#ffb18b", "#8eead2", "#226494", "#9575a2"],
	ParkGoals.HARBOR: ["#fff0c3", "#6bd4df", "#3767bb", "#549cbc"],
	ParkGoals.LAVA: ["#ffce73", "#f55443", "#4f265e", "#ac4154"],
	ParkGoals.BOWLS: ["#af85ef", "#46448f", "#101b46", "#4e4792"],
	ParkGoals.YARD: ["#fff898", "#ffad77", "#488ce4", "#e68483"],
	ParkGoals.MALL: ["#ff92cf", "#9343bf", "#23245f", "#83439e"],
	ParkGoals.PARK: ["#ffee93", "#ff6583", "#7549ba", "#b95699"],
	ParkGoals.MEXICO: ["#ffffa2", "#4eebe2", "#2376cb", "#41b1bd"],
	ParkGoals.NYC: ["#93dcff", "#3251b3", "#0b1042", "#274a95"],
	ParkGoals.ALLEY: ["#ffc563", "#ff408b", "#442b9f", "#ae4887"],
}
var _drift := 0.0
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
	level.rebuilt.connect(_set_palette)
	if level.model != null:
		_set_palette()


func _set_palette() -> void:
	var style := DailySpots.style_for(level.model.name)
	var place: String = style.get("venue", level.model.name)
	var palette: Array = style.get("sky", PALETTES.get(place, []))
	var keys := ["low_sky", "mid_sky", "high_sky", "distant"]
	for i in keys.size():
		_sky.set_shader_parameter(keys[i], Color(palette[i]) if not palette.is_empty() else null)
	_sky.set_shader_parameter("moonlit", style.get("moonlit", level.model.name in [ParkGoals.BOWLS, ParkGoals.NYC]))
	_sky.set_shader_parameter("sun_x", 0.57 if place == ParkGoals.NYC else 0.72)
	_sky.set_shader_parameter("sun_scale", 1.52 if place == ParkGoals.PARK else 1.0)
	_sky.set_shader_parameter("has_venue", PLACES.has(place))
	_sky.set_shader_parameter("venue", PLACES.get(place))


func _process(delta: float) -> void:
	_drift += delta * 0.009
	_sky.set_shader_parameter("cloud_drift", _drift)
	var pos := camera.global_position
	var travel := 0.0 if level.model != null and level.model.wrap_x > 0.0 else -pos.x
	_sky.set_shader_parameter("travel", camera.panorama_travel(travel))
	if GameSession.can_change_view or GameSession.practising:
		_sky.set_shader_parameter("rear_view", GameSession.rear_view)
	_sky.set_shader_parameter("horizon", clampf(0.244 + pos.y * 0.018, 0.24, 0.40))
