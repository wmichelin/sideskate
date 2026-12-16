shader_type canvas_item;
render_mode unshaded;

#include "res://assets/shaders/skyline.gdshaderinc"

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec3 col = skyline(UV, aspect);
	float depth = UV.y - horizon;
	if (depth > 0.0) {
		vec2 uv = vec2((UV.x - sun_x) * aspect, 1.0) / (0.1 + depth);
		vec2 line = abs(fract(uv * 1.15 + 0.5) - 0.5);
		float grid = min(line.x, line.y);
		vec3 glow = mix(vec3(1.0, 0.18, 0.52), vec3(0.19, 0.92, 1.0), depth * 3.0);
		col = vec3(0.09, 0.06, 0.23) + vec3(0.27, 0.06, 0.25) * exp(-10.0 * depth);
		col += glow * (0.43 * exp(-grid * 74.0) + 0.18 * exp(-grid * 17.0));
		col += glow * 0.65 * exp(-depth * 125.0);
	}
	COLOR = vec4(col, 1.0);
}
