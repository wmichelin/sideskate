shader_type canvas_item;
render_mode unshaded;

uniform sampler2D bay : source_color, filter_linear, repeat_disable;
uniform float travel;
uniform float horizon;
uniform vec3 grade : source_color = vec3(1.0);

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float width = clamp(0.86 * aspect / 1.78, 0.55, 1.0);
	float x = (UV.x - 0.5) * width + 0.5 + (1.0-width)*0.48*sin(travel*0.06-0.7);
	float y = (UV.y - horizon) * 1.95 + 0.59;
	COLOR = vec4(texture(bay, vec2(x, y)).rgb * grade, 1.0);
}
