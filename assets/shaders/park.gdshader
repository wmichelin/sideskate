shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

uniform vec3 tint : source_color;
uniform int surface = 0; // concrete, transition, timber, wall, lava, steel
uniform vec3 rider;
uniform float lava_time;
varying vec3 world;
varying vec3 normal_world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal_world = MODEL_NORMAL_MATRIX * NORMAL;
}

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float stripe(float distance_to_line, float width) {
	float aa = clamp(fwidth(distance_to_line), 0.0001, 0.025);
	return 1.0 - smoothstep(width, width + aa, distance_to_line);
}

void fragment() {
	// Screen-door fade only between camera and rider. Keep depth writes
	// and opaque sorting, including through stacked platforms.
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 ray = normalize(eye - rider);
	vec3 rel = world - rider;
	float along = dot(rel, ray);
	vec3 screen_offset = rel - along * ray;
	float radius = length(vec2(screen_offset.x, 1.5 * max(abs(screen_offset.y - 0.235) - 0.12, 0.0)));
	if (world.y > rider.y + 0.035 && world.z < rider.z - 0.08 && radius < 0.31) {
		float coverage = smoothstep(0.22, 0.31, radius);
		if (coverage < hash(floor(FRAGCOORD.xy * 0.5))) { discard; }
	}
	vec3 col = tint;
	vec2 p = vec2(world.x + world.y * sign(normal_world.x), world.z);
	float grain = hash(floor(p * 132.0)) - 0.5;
	if (surface == 0 || surface == 1 || surface == 2) {
		vec2 tile = surface == 0 ? vec2(1.88, 1.88) : vec2(1.41, 0.94);
		if (surface == 2) { tile = vec2(0.235, 1.88); }
		vec2 edge = abs(fract(p / tile + 0.5) - 0.5) * tile;
		float seam = min(edge.x, edge.y);
		float bolt = length(edge - vec2(0.04));
		col *= 0.93 + 0.13 * hash(floor(p / tile)) + grain * 0.075;
		col *= 1.0 - 0.32 * stripe(seam, 0.003) - 0.48 * stripe(bolt, 0.008);
		col += tint * 0.13 * stripe(abs(seam - 0.011), 0.004);
		if (surface == 0) {
			// Stencilled court circles painted into the concrete.
			vec2 court = mod(p, vec2(9.4, 4.7)) - vec2(4.7, 2.35);
			float ring = length(court);
			float arc = stripe(abs(ring - 1.09), 0.014) + stripe(abs(ring - 1.16), 0.006);
			float bars = step(abs(court.x + court.y * 0.44), 0.43) * step(abs(court.y), 0.42)
				* step(0.125, mod(court.x + court.y * 0.44 + 0.145, 0.29));
			col = mix(col, vec3(0.055, 0.12, 0.27), (bars + arc) * (0.41 + grain * 0.2));
			col *= 1.0 - 0.46 * exp(-dot(rel.xz, rel.xz * vec2(20.0, 65.0))) * exp(-abs(rel.y) * 1.8);
			// Worn twin lines and staggered dashes across the plaza.
			float lane = abs(fract(p.y / 4.70) - 0.5) * 4.70;
			float paint = stripe(abs(lane - 0.05), 0.011);
			paint += stripe(lane, 0.017) * step(fract(p.x / 0.47), 0.48);
			col = mix(col, vec3(0.83, 0.84, 0.77), paint * (0.32 + grain * 0.21));
		}
		if (surface == 1) {
			float steep = 1.0 - abs(normal_world.y);
			col *= 1.0 - 0.36 * steep;
			col = mix(col, vec3(0.97, 0.63, 0.19), smoothstep(0.76, 0.78, steep));
			col = mix(col, vec3(0.08, 0.10, 0.21), stripe(abs(steep - 0.65), 0.022));
		}
		if (surface == 2) {
			col *= 1.0 + 0.055 * sin(p.x * 240.0 + sin(p.y * 6.0));
		}
	} else if (surface == 3) {
		float slat = fract((world.x + world.z + world.y * 0.42) / 0.24);
		col *= 0.77 + 0.23 * step(0.09, slat);
		col = mix(col, vec3(0.92, 0.26, 0.13), 0.9 * step(0.82, slat) * step(0.81, fract(world.y / 0.40)));
	} else if (surface == 4) {
		float wave = sin(world.x * 5.0 + lava_time + sin(world.z * 7.0)) + sin(world.z * 9.0 - lava_time);
		col = mix(col, vec3(1.0, 0.49, 0.015), smoothstep(0.65, 1.3, wave + grain * 0.12));
		EMISSION = col * 0.65;
	} else {
		EMISSION = col * 0.28;
	}
	ALBEDO = col * (OUTPUT_IS_SRGB ? 0.62 : 1.0);
	ROUGHNESS = 0.92;
}
