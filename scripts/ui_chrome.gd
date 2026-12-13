class_name UiChrome
extends RefCounted
## Shared flat button / panel styles for menus and in-park feedback.

const INK := Color("#10172e")
const MINT := Color("#63ffcb")
const GOLD := Color("#ffcf57")
const BOLD := preload("res://assets/fonts/DejaVuSans-Bold.ttf")


static var ink := INK
static var accent := MINT
static var highlight := GOLD
static var panel := Color("#242f4e")


static func set_street(enabled: bool) -> void:
	ink = Color("#171514") if enabled else INK
	accent = Color("#ff7850") if enabled else MINT
	highlight = Color("#ffe4c0") if enabled else GOLD
	panel = Color("#2e2926") if enabled else Color("#242f4e")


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
	btn.add_theme_stylebox_override("normal", button_style(panel, Color("#63584c") if GameSession.street else Color("#394667")))
	btn.add_theme_color_override("font_color", Color("#fffbed"))
	for state in ["hover", "pressed", "focus", "hover_pressed"]:
		var bg := highlight if state in ["pressed", "focus"] else accent
		btn.add_theme_stylebox_override(state, button_style(bg, bg))
		btn.add_theme_color_override("font_" + state + "_color", ink)


static func safe_area(viewport: Viewport) -> Rect2:
	var bounds := viewport.get_visible_rect()
	# Browser safe pixels describe the host window, not the embedded canvas.
	if OS.has_feature("mobile") and not OS.has_feature("web"):
		return safe_rect(bounds, viewport.get_screen_transform(), DisplayServer.get_display_safe_area())
	return bounds


static func touch_size(viewport: Viewport, points := 44.0) -> float:
	if not PlatformCaps.should_show_touch_controls():
		return maxf(52.0, points)
	# Work in logical points even with Retina rendering or a scaled Web canvas.
	var scale := viewport.get_screen_transform().get_scale().y
	var density := DisplayServer.screen_get_scale()
	return ceilf(points * maxf(2.0, density / maxf(scale, 0.01)))


static func safe_rect(bounds: Rect2, to_screen: Transform2D, safe_pixels: Rect2) -> Rect2:
	# Insets are physical pixels. Letterboxing may already protect the entire
	# playfield, so intersect in canvas coordinates before moving the buttons.
	if is_zero_approx(to_screen.determinant()):
		return bounds
	var safe := bounds.intersection(to_screen.affine_inverse() * safe_pixels)
	if safe.size.x < bounds.size.x * 0.5 or safe.size.y < bounds.size.y * 0.5:
		return bounds
	return safe
