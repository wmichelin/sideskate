shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

uniform sampler2D paving : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color;
uniform int surface = 0; // concrete, transition, timber, wall, lava, steel
uniform vec3 rider;
uniform bool rear_view = false;
instance uniform bool supporting_rider = false;
uniform int place = -1;
uniform float mid_lane;
const int COURT = 0;
const int MALL = 1;
const int BOWLS = 2;
const int PLAZA = 3;
const int STREET = 4;
const int ALLEY = 5;
const int TURNTABLE = 6;
uniform float lava_time;
uniform float period = 0.0;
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

#include "res://assets/shaders/turntable.gdshaderinc"

// A 24-unit repeat in paint space. Sample the concrete with continuous UVs
// so mip selection is identical on both sides of the simulation seam.
vec3 school_finish(vec3 pos, vec3 rel) {
	float x = -pos.x * (period > 60.0 ? 96.0 : (period > 30.0 ? 48.0 : 24.0)) / period;
	float y = pos.y;
	vec2 uv = vec2(x, surface == 3 || surface == 5 ? y : pos.z);
	float grit = texture(paving, uv * 0.5).r;
	float wash = texture(paving, uv.yx * 0.125).g;
	float worn = smoothstep(0.24, 0.54, grit);
	float joint = abs(mod(x + 1.0, 2.0) - 1.0);
	vec3 col = tint;
	if (surface == 1 || surface == 2) {
		float plank = mod(x + y, 0.25);
		col *= 0.88 + 0.12 * smoothstep(0.0, 0.012, plank);
		col += vec3(0.048) * sin((x + y) * 201.06193 + sin(pos.z * 7.0));
	} else if (surface == 3) {
		// Cast panels, tie holes, faded safety paint and a scuffed kick strip.
		col = mix(vec3(0.085, 0.115, 0.14), vec3(0.19, 0.155, 0.405), smoothstep(0.23, 0.25, y));
		float band = stripe(abs(y - 0.30), 0.017);
		float slash = mod(x - y * 0.52 + 2.0, 6.0);
		float bars = step(slash, 0.87) * step(mod(slash, 0.29), 0.15);
		col = mix(col, mix(vec3(0.08, 0.94, 0.83), vec3(1.0, 0.12, 0.49), bars), max(bars, band) * worn * 0.85);
		if (place == ALLEY) {
			// A continuous painted mountain range. Whole periods meet at the wrap.
			float ridge = abs(fract(x / 6.0) - 0.5) * 1.85 + 0.35;
			float near_ridge = abs(fract(x / 3.0 + 0.33) - 0.5) * 1.16 + 0.22;
			col = mix(vec3(0.62, 0.08, 0.5), vec3(1.0, 0.48, 0.24), smoothstep(0.5, 1.55, y));
			col = mix(col, vec3(0.28, 0.14, 0.56), step(y, ridge));
			col = mix(col, vec3(0.085, 0.07, 0.24), step(y, near_ridge));
			col += vec3(0.12, 0.81, 0.87) * max(band, stripe(abs(y - ridge), 0.012));
			col += vec3(0.38, 0.10, 0.21) * step(ridge, y) * stripe(abs(fract(y*6.0) - 0.5), 0.05);
		}
		float hole = length(vec2(joint - 0.14, abs(y - 0.85) - 0.48));
		col *= 1.0 - 0.63 * stripe(hole, 0.011);
		col *= 0.83 + 0.46 * smoothstep(0.0, 0.34, y);
	} else if (surface == 5) {
		float chip = texture(paving, uv * vec2(1.5, 5.0)).g;
		col = mix(vec3(0.9, 0.45, 0.015), vec3(0.16, 0.13, 0.10), smoothstep(0.52, 0.68, chip));
		col += vec3(0.16) * max(0.0, normal_world.y);
	} else {
		joint = min(joint, abs(mod(pos.z + 0.75, 1.5) - 0.75));
		vec2 mark = mod(uv, vec2(8.0, 6.0)) - vec2(4.0, 3.0);
		col *= 1.0 - 0.17 * stripe(abs(abs(length(mark) - 1.65) - 0.024), 0.009);
		col *= 1.0 - 0.53 * exp(-dot(rel.xz, rel.xz * vec2(20.0, 65.0))) * exp(-abs(rel.y) * 1.8);
	}
	col *= 1.0 - 0.45 * stripe(joint, 0.003);
	return col * clamp(0.32 + grit * 1.25 + wash * 0.5, 0.59, 1.45);
}

// Paint the playable floor in metres, following the length of each run.
vec3 floor_paint(vec3 base, vec2 at, float wear) {
	if (place == TURNTABLE) { return turntable_paint(at, world.y, wear); }
	float x = -at.x;
	float z = abs(at.y - mid_lane);
	vec3 cream = vec3(1.0, 0.92, 0.73);
	if (place == COURT) {
		vec2 half_court = vec2(abs(mod(x, 12.0) - 6.0), z);
		float key = max(abs(half_court.x - 4.28) - 1.22, z - 1.02);
		float circle = length(half_court - vec2(3.06, 0.0));
		float edge = max(half_court.x - 5.5, z - 3.0);
		float line = min(abs(edge), min(abs(key), abs(circle - 1.02)));
		line = min(line, min(abs(length(half_court) - 0.78), half_court.x));
		vec3 court = mix(base, vec3(0.9, 0.28, 0.19), 0.86 * max(step(key, 0.0), step(edge, 0.0) * step(length(half_court), 0.78)));
		return mix(court, cream, stripe(line, 0.023) * wear);
	}
	if (place == MALL) {
		vec2 tile = floor(at / 0.62);
		vec3 marble = base * mix(0.41, 1.13, mod(tile.x + tile.y, 2.0));
		float shine = abs(fract(x * 0.34 + z * 0.21) - 0.5);
		marble += vec3(0.21, 0.32, 0.46) * (1.0 - smoothstep(0.0, 0.19, shine));
		float trim = stripe(abs(abs(z - 1.08) - 0.083), 0.022);
		return mix(marble, at.y > mid_lane ? vec3(0.14, 1.0, 0.94) : vec3(1.0, 0.23, 0.61), trim);
	}
	if (place == BOWLS) {
		float contour = abs(z - 1.65 - 0.36 * sin(1.2*x));
		vec3 paint = contour < 0.13 ? vec3(1.0, 0.21, 0.25) : cream;
		return mix(base, paint, 0.88 * stripe(abs(contour - 0.13), 0.10));
	}
	if (place == PLAZA) {
		float diamond = abs(fract(x * 1.6) - 0.5) + abs(z - 1.85) * 1.6;
		vec3 inlay = mix(vec3(0.03, 0.27, 0.49), cream, stripe(abs(diamond - 0.41), 0.055));
		inlay = mix(inlay, vec3(0.08, 0.83, 0.74), step(diamond, 0.25));
		return mix(base, inlay, stripe(abs(z - 1.85), 0.31) * wear);
	}
	if (place == STREET) {
		float crossing = abs(mod(x + 2.5, 14.8) - 7.4);
		float yellow = stripe(abs(abs(z - 2.50) - 0.085), 0.035);
		vec3 asphalt = mix(base, vec3(1.0, 0.63, 0.05), wear * yellow);
		float zebra = step(mod(z, 0.52), 0.29) * step(z, 2.94);
		return mix(asphalt, cream, stripe(crossing, 0.82) * zebra * wear * 0.69);
	}
	return base;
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
		if (coverage < hash(floor(FRAGCOORD.xy * 0.5))) { discard; }
	}
	vec3 col = tint;
	vec2 p = vec2(world.x + world.y * sign(normal_world.x), world.z);
	if (place == TURNTABLE && surface == 0) { p = world.xz; }
	float grain = hash(floor(p * 132.0)) - 0.5;
	if (period > 0.0) {
		col = school_finish(world, rel);
	} else if (surface != 4) {
		// Project onto the compiled geometry, including vertical faces.
		vec2 face = surface == 3 || surface == 5 ? vec2(world.x + world.z, world.y) : p;
		if (surface == 1) { face = vec2(world.x + world.y, world.z); }
		float grit = texture(paving, face * 0.38).r;
		float wash = texture(paving, face.yx * 0.16).g;
		float abrasion = clamp(grit * 2.2 + wash - 0.64, 0.37, 1.58);
		col *= mix(1.0, abrasion, 0.68);
		if (surface <= 2) {
			vec2 slab = surface == 0 ? vec2(1.65, 1.48) : vec2(0.78, 0.65);
			if (surface == 2) { slab.x = 0.235; }
			if (surface == 0 && place == MALL) { slab = vec2(0.62); }
			if (surface == 0 && place == PLAZA) { slab = vec2(0.625, 0.34); }
			vec2 edge = abs(fract(p / slab + 0.5) - 0.5) * slab;
			float seam = min(edge.x, edge.y);
			if (surface == 0 && place >= 0) {
				col = floor_paint(col, p, clamp(0.59 + grit * 0.8, 0.0, 1.0));
				if (place == TURNTABLE) {
					col *= mix(1.0, abrasion, 0.57);
					col += grain * 0.023;
				}
			}
			col *= 0.92 + hash(floor(p / slab + 0.5)) * 0.16;
			col *= 1.0 - (0.58 - 0.26*grit)*stripe(seam, 0.002);
			col *= 1.0 + 0.19*stripe(abs(seam-0.008), 0.003);
			if (surface == 0) {
				if (place < 0) {
					vec2 mark = mod(p, vec2(10.9, 5.9)) - vec2(5.45, 2.95);
					float arc = stripe(abs(abs(length(mark)-1.65)-0.024), 0.009);
					col *= 1.0 - (0.25 + grain*0.2)*arc;
					float paint = stripe(abs(abs(abs(mark.y)-2.29)-0.013), 0.006);
					col = mix(col, vec3(0.81, 0.77, 0.66), paint*smoothstep(0.47, 0.76, grit)*0.4);
				}
				col *= 1.0 - 0.53 * exp(-dot(rel.xz, rel.xz * vec2(20.0, 65.0))) * exp(-abs(rel.y) * 1.8);
			} else {
				col *= 1.0 - 0.51 * stripe(length(edge-vec2(0.035)), 0.006);
				col *= 1.0 + 0.073 * sin(p.x*250.0 + sin(p.y*7.0));
			}
		} else if (surface == 3) {
			if (place == STREET) {
				vec2 brick = vec2(face.x * 2.9 + floor(face.y * 6.0) * 0.5, face.y * 6.0);
				vec2 joint = abs(fract(brick) - 0.5);
				col = mix(vec3(0.43, 0.19, 0.31), vec3(0.72, 0.33, 0.32), hash(floor(brick)));
				col *= 1.0 - 0.48 * stripe(min(0.5 - joint.x, 0.5 - joint.y), 0.025);
			} else {
				float plank = fract((face.x + face.y * 0.42) / 0.24);
				col *= 0.63 + 0.37 * step(0.04, plank);
				float band = step(0.85, plank) * step(0.82, fract(world.y / 0.40));
				col = mix(col, vec3(0.96, 0.11, 0.42), band * smoothstep(0.37, 0.66, grit));
			}
		} else {
			float chip = texture(paving, face * 3.5).g;
			col = mix(col, vec3(0.13, 0.105, 0.09), smoothstep(0.58, 0.7, chip));
			col += vec3(0.14) * max(0.0, normal_world.y);
		}
	} else {
		float wave = sin(world.x * 5.0 + lava_time + sin(world.z * 7.0)) + sin(world.z * 9.0 - lava_time);
		col = mix(col, vec3(1.0, 0.49, 0.015), smoothstep(0.65, 1.3, wave + grain * 0.12));
		EMISSION = col * 0.65;
	}
	ALBEDO = col * (OUTPUT_IS_SRGB ? 0.62 : 1.0);
	ROUGHNESS = 0.92;
}
