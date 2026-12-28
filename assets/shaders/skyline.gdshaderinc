// Pan the three silhouettes independently as the follow camera moves.
uniform float cloud_drift = 0.0;
uniform float travel = 0.0;
uniform float horizon = 0.32;
uniform float sun_scale = 1.0;
uniform float sun_x = 0.72;
uniform vec4 low_sky : source_color = vec4(1.0, 0.73, 0.49, 1.0);
uniform vec4 mid_sky : source_color = vec4(1.0, 0.46, 0.47, 1.0);
uniform vec4 high_sky : source_color = vec4(0.43, 0.32, 0.67, 1.0);
uniform vec4 distant : source_color = vec4(0.86, 0.46, 0.50, 1.0);
uniform sampler2D venue : source_color, repeat_enable, filter_linear;
uniform bool has_venue = false;
uniform bool rear_view = false;
uniform bool moonlit = false;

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

// Looking across the coping reveals the bottom edge of the distant
// facade. Continue it with shaded terraces, receding toward the horizon.
vec3 perimeter(vec3 base, vec2 p) {
	float depth = max(-p.y - 0.11, 0.0);
	float row = log(1.0 + depth * 12.0) * 5.0;
	float x = p.x / (0.33 + depth) + travel * 0.062;
	float tread = fract(row);
	float seam = abs(fract(x) - 0.5);
	float gap = smoothstep(0.475, 0.495, seam);
	float light = 1.0 - smoothstep(0.12, 0.17, tread);
	float shade = smoothstep(0.58, 0.63, tread);
	vec3 concrete = mix(base * 0.70, vec3(0.065, 0.080, 0.17), smoothstep(0.0, 0.56, depth));
	concrete *= 1.0 - 0.16 * gap - 0.32 * shade;
	concrete += light * (1.0 - gap) * mix(vec3(0.035, 0.04, 0.09), distant.rgb * 0.19, 0.44);
	return mix(base, concrete, smoothstep(0.0, 0.052, depth));
}

vec3 skyline(vec2 uv, float aspect) {
	vec2 p = vec2(uv.x * aspect, horizon - uv.y);
	float high = max(0.0, p.y / horizon);
	vec3 col = mix(low_sky.rgb, mid_sky.rgb, smoothstep(0.08, 0.68, high));
	col = mix(col, high_sky.rgb, smoothstep(0.52, 1.19, high));
	vec2 offset = (p - vec2(aspect * sun_x, horizon * 0.56)) / sun_scale;
	float d = length(offset);
	float disk = 1.0 - smoothstep(0.085, 0.087, d);
	if (moonlit) {
		vec2 grid = p * 29.0;
		float seed = hash(dot(floor(grid), vec2(1.0, 67.0)));
		vec2 star = fract(grid) - vec2(seed, fract(seed * 11.0));
		col += 0.65 * step(0.68, seed) * (1.0 - smoothstep(0.01, 0.055, length(star)));
		col += vec3(0.18, 0.24, 0.37) * exp(-10.0 * d);
		disk *= smoothstep(0.080, 0.082, length(offset - vec2(0.041, 0.026)));
		col = mix(col, vec3(0.91, 0.98, 1.0), disk);
	} else {
		col += vec3(0.14, 0.20, 0.04) * exp(-7.0 * d);
		// Echo the horizontal cuts in the title illustration.
		float cut = step(offset.y, -0.016) * step(fract(-offset.y * 60.0), 0.22);
		col = mix(col, vec3(1.0, 0.95, 0.68), disk * (1.0 - 0.80 * cut));
	}
	// Long, irregular streaks of cloud.
	vec2 cloud = vec2(p.x * 2.6 + travel * 0.006 + cloud_drift, p.y * 44.0);
	cloud.x += hash(floor(cloud.y));
	float band = hash(floor(cloud.x) + 13.4 * floor(cloud.y));
	float streak = abs(fract(cloud.x) - 0.5) + abs(fract(cloud.y) - 0.5) * 1.65;
	col = mix(col, moonlit ? vec3(0.57, 0.55, 0.87) : vec3(1.0, 0.84, 0.66), 0.42 * step(streak, 0.43 * band) * step(0.68, band));
	col = rooftops(col, p + vec2(travel * 0.003, 0.026), 15.0, distant.rgb, distant.rgb * vec3(0.88, 0.85, 0.98));
	col = rooftops(col, p + vec2(travel * 0.009 + 3.1, 0.114), 9.5, mix(distant.rgb, vec3(0.32, 0.28, 0.58), 0.65), mix(distant.rgb, vec3(0.22, 0.22, 0.50), 0.7));
	col = rooftops(col, p + vec2(travel * 0.021 + 6.7, 0.20), 7.5, vec3(0.24, 0.23, 0.40), vec3(0.18, 0.18, 0.32));
	col = mix(col, vec3(0.07, 0.10, 0.22), smoothstep(0.0, 0.40, -p.y));
	if (has_venue) {
		vec2 st = vec2((uv.x - 0.5) * aspect / 2.1 + 0.5 + travel * 0.012, 0.67 - p.y * 2.18);
		vec4 art = texture(venue, vec2(st.x, clamp(st.y, 0.005, 0.995)));
		col = mix(col, art.rgb, art.a);
		if (rear_view && p.y < -0.11) {
			col = perimeter(col, vec2(p.x - 0.5 * aspect, p.y));
		}
	}
	return col;
}
