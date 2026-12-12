class_name UiChrome
extends RefCounted
## Shared flat button / panel styles for menus and in-park feedback.

const INK := Color("#10172e")
const MINT := Color("#63ffcb")
const GOLD := Color("#ffcf57")
const BOLD := preload("res://assets/fonts/DejaVuSans-Bold.ttf")


static func button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(5)
	s.content_margin_left = 18
	s.content_margin_top = 10
	s.content_margin_right = 18
	s.content_margin_bottom = 10
	return s


static func apply_menu_button(
	btn: Button, font_size: int = 20, min_size: Vector2 = Vector2(420, 48)
) -> void:
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_override("font", BOLD)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_stylebox_override("normal", button_style(Color("#242f4e"), Color("#394667")))
	btn.add_theme_color_override("font_color", Color("#fffbed"))
	for state in ["hover", "pressed", "focus", "hover_pressed"]:
		var bg := GOLD if state in ["pressed", "focus"] else MINT
		btn.add_theme_stylebox_override(state, button_style(bg, bg))
		btn.add_theme_color_override("font_" + state + "_color", INK)
