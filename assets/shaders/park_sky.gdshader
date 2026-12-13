shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

#include "res://assets/shaders/skyline.gdshaderinc"

void vertex() {
	// Reverse Z. Keep the quad just inside the far plane on both backends.
	POSITION = vec4(VERTEX.xy, CLIP_SPACE_FAR + 0.00001, 1.0);
}

void fragment() {
	ALBEDO = skyline(SCREEN_UV, VIEWPORT_SIZE.x / VIEWPORT_SIZE.y);
}
