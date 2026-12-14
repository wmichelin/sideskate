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
	// Keep the dock silhouettes at their painted scale. Ease the upper sky
	// and open water into the panorama instead of sampling beyond its edges.
	float y = (UV.y - horizon) * 1.95 + 0.59;
	if (y < 0.22) {
		y = 0.22 * exp((y - 0.22) / 0.22);
	}
	float water = max(0.0, y - 0.686);
	float near_water = 1.0 - exp(-water * 3.8);
	y = min(y, 0.686) + 0.137 * near_water;
	vec3 color = texture(bay, vec2(x, y)).rgb;
	if (water > 0.0) {
		// Broad broken reflections pick up the warm light below the bridge.
		float band = log(1.0 + 5.0 * water) * 24.0;
		float phase = x * 87.0 + sin(band * 1.9) * 3.0;
		float wave = sin(band * 4.0 + sin(phase * 0.43)) * cos(phase);
		float glint = smoothstep(0.69, 0.97, wave);
		color = mix(color, vec3(0.065, 0.086, 0.115), near_water * 0.65);
		color *= 1.0 + 0.075 * wave * near_water;
		color += vec3(0.16, 0.096, 0.045) * glint * near_water *
				(0.2 + 0.8 * exp(-95.0 * (x-0.88) * (x-0.88)));
	}
	COLOR = vec4(color * grade, 1.0);
}
