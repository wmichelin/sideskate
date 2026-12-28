uniform sampler2D paving : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color;
uniform int surface = 0; // concrete, transition, timber, wall, lava, steel
uniform vec3 rider;
uniform bool rear_view = false;
instance uniform bool supporting_rider = false;
uniform float mid_lane;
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

bool obscures_rider(vec3 eye, vec3 rel, vec2 pixel) {
	// Screen-door fade only between camera and rider. Keep depth writes
	// and opaque sorting, including through stacked platforms.
	vec3 ray = normalize(eye - rider);
	float along = dot(rel, ray);
	vec3 screen_offset = rel - along * ray;
	float radius = length(vec2(screen_offset.x, 1.5 * max(abs(screen_offset.y - 0.235) - 0.12, 0.0)));
	bool in_front = !supporting_rider && world.z < rider.z - 0.08;
	if (rear_view) {
		// Project the sight line in the current view through the whole turn.
		// Dissolve only geometry between the board and the lens.
		vec3 right = normalize(cross(ray, vec3(0.0, 1.0, 0.0)));
		vec2 projected = vec2(dot(rel, right), dot(rel, cross(right, ray)));
		radius = length(vec2(projected.x, max(abs(projected.y - 0.18) - 0.18, 0.0)));
		in_front = !supporting_rider && dot(rel.xz, normalize(ray.xz)) > 0.12 && along < length(eye - rider);
	}
	if (in_front && world.y > rider.y + 0.035 && radius < 0.31) {
		float coverage = smoothstep(0.22, 0.31, radius);
		return coverage < hash(floor(pixel * 0.5));
	}
	return false;
}

vec3 chipped_steel(vec3 col, vec2 face) {
	float chip = texture(paving, face * 3.5).g;
	col = mix(col, vec3(0.13, 0.105, 0.09), smoothstep(0.58, 0.7, chip));
	col += vec3(0.14) * max(0.0, normal_world.y);
	return col;
}

vec3 concrete_seams(vec3 col, vec2 p, vec2 slab, float seam, float grit) {
	col *= 0.92 + hash(floor(p / slab + 0.5)) * 0.16;
	col *= 1.0 - (0.58 - 0.26*grit)*stripe(seam, 0.002);
	col *= 1.0 + 0.19*stripe(abs(seam-0.008), 0.003);
	return col;
}

float board_shadow(vec3 rel) {
	return 1.0 - 0.53 * exp(-dot(rel.xz, rel.xz * vec2(20.0, 65.0))) * exp(-abs(rel.y) * 1.8);
}
