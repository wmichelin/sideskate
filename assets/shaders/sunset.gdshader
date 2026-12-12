shader_type canvas_item;
render_mode unshaded;

// Pan the three silhouettes independently as the follow camera moves.
uniform float cloud_drift = 0.0;
uniform float travel = 0.0;
uniform float horizon = 0.32;
uniform float sun_x = 0.72;

float hash(float x) {
	return fract(sin(mod(x, 173.0) * 23.13) * 4375.426);
}

vec3 rooftops(vec3 sky, vec2 p, float scale, vec3 lit, vec3 shade) {
	p *= scale;
	float block = floor(p.x);
	float x = fract(p.x);
	float height = 0.25 + 1.75 * hash(block);
	float roof = height + 0.23 * step(0.52, x) * step(x, 0.87) * step(0.57, hash(block + 9.0));
	if (p.y > roof) {
		if (abs(x - 0.65) < 0.009 && p.y < height + 0.54 && hash(block + 4.0) > 0.65) {
			return shade;
		}
		return sky;
	}
	float face = step(0.71, x);
	vec3 col = mix(lit, shade, face);
	// Deep window rows, with a few catching the setting sun.
	vec2 panes = vec2(x * 6.0, (height - p.y) * 9.0);
	if (p.y < height - 0.1 && x > 0.05 && x < 0.67 && p.y > -1.3
			&& fract(panes.x) < 0.60 && fract(panes.y) < 0.36) {
		float light = hash(dot(floor(panes), vec2(1.13, 6.37)) + block);
		col = mix(col, light > 0.82 ? vec3(1.0, 0.77, 0.48) : shade, 0.49);
	}
	return col;
}

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = vec2(UV.x * aspect, horizon - UV.y);
	float high = max(0.0, p.y / horizon);
	vec3 col = mix(vec3(1.0, 0.73, 0.49), vec3(1.0, 0.46, 0.47), smoothstep(0.08, 0.68, high));
	col = mix(col, vec3(0.43, 0.32, 0.67), smoothstep(0.52, 1.19, high));
	float d = length(p - vec2(aspect * sun_x, horizon * 0.46));
	col += vec3(0.14, 0.20, 0.04) * exp(-7.0 * d);
	col = mix(col, vec3(1.0, 0.95, 0.68), 1.0 - smoothstep(0.085, 0.087, d));
	// Long, irregular streaks of cloud.
	vec2 cloud = vec2(p.x * 2.6 + travel * 0.006 + cloud_drift, p.y * 44.0);
	cloud.x += hash(floor(cloud.y));
	float band = hash(floor(cloud.x) + 13.4 * floor(cloud.y));
	float streak = abs(fract(cloud.x) - 0.5) + abs(fract(cloud.y) - 0.5) * 1.65;
	col = mix(col, vec3(1.0, 0.84, 0.66), 0.42 * step(streak, 0.43 * band) * step(0.68, band));
	col = rooftops(col, p + vec2(travel * 0.003, -0.026), 15.0, vec3(0.86, 0.46, 0.50), vec3(0.76, 0.39, 0.49));
	col = rooftops(col, p + vec2(travel * 0.009 + 3.1, 0.073), 9.5, vec3(0.51, 0.34, 0.55), vec3(0.41, 0.29, 0.50));
	col = rooftops(col, p + vec2(travel * 0.021 + 6.7, 0.20), 7.5, vec3(0.24, 0.23, 0.40), vec3(0.18, 0.18, 0.32));
	col = mix(col, vec3(0.07, 0.10, 0.22), smoothstep(0.0, 0.40, -p.y));
	COLOR = vec4(col, 1.0);
}
