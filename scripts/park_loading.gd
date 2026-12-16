extends CanvasLayer
## Lives in GameSession so the cover survives both sides of the scene swap.

const LOGO := preload("res://assets/slashfm.svg")
const FONT := preload("res://assets/street/Anton-Regular.ttf")
var _cover := ColorRect.new()


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cover.color = UiChrome.ink
	add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.draw.connect(_draw_title)
	hide()


func _draw_title() -> void:
	var safe := UiChrome.safe_area(get_viewport())
	var scale := minf(safe.size.x / 1280.0, safe.size.y / 720.0)
	_cover.draw_set_transform(safe.get_center(), 0, Vector2.ONE * scale)
	_cover.draw_texture_rect(LOGO, Rect2(-250, -118, 500, 160), false)
	_cover.draw_string(FONT, Vector2(-250, 106), "LOADING", HORIZONTAL_ALIGNMENT_CENTER, 500, 30, UiChrome.accent)
	_cover.draw_set_transform_matrix(Transform2D.IDENTITY)


func _input(_event: InputEvent) -> void:
	if visible:
		get_viewport().set_input_as_handled()
