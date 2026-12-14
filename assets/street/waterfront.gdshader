shader_type canvas_item;
render_mode unshaded;

#include "res://assets/shaders/skyline.gdshaderinc"

void fragment() {
	COLOR = vec4(skyline(UV, SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x), 1.0);
}
