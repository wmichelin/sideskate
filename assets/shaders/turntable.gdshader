shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;

#include "res://assets/shaders/park_surface.gdshaderinc"

// Painted concrete in metres around the centre of the record.
// Each entry is the centre and footprint of one compiled bank.
uniform vec3 platters[5];
uniform float bank_width;
uniform float wall_base;
uniform float wall_height;

const vec3 INK = vec3(0.197, 0.213, 0.369);
const vec3 FOAM = vec3(1.0, 0.92, 0.72);
const vec3 LAGOON = vec3(0.145, 0.73, 0.737);
const vec3 CORAL = vec3(1.0, 0.33, 0.255);
const vec3 CITRUS = vec3(1.0, 0.725, 0.14);

vec3 turntable_paint(vec2 at, float elevation, float wear) {
	vec2 p = vec2(-at.x, at.y) - vec2(mid_lane);
	float r = length(p);
	float angle = atan(p.y, p.x + 0.00001);
	float edge = mid_lane - r;
	float sector = floor(angle * 2.0 / PI + 0.5);
	vec3 panel = mix(LAGOON, CORAL, mod(sector, 2.0));
	// The outer groove is continuous, with a contrasting lip above the bank.
	vec3 col = vec3(0.34, 0.57, 0.68);
	col = mix(col, vec3(0.23, 0.38, 0.55), smoothstep(9.18, 9.23, r));
	col = mix(col, panel * 0.84, smoothstep(12.41, 12.46, r));
	col = mix(col, INK, smoothstep(14.69, 14.76, r));
	float paint = max(stripe(abs(r - 9.22), 0.055), stripe(abs(r - 12.45), 0.055));
	paint = max(paint, stripe(abs(r - 14.73), 0.07));
	paint = max(paint, stripe(abs(edge - bank_width), 0.045));
	float dashes = stripe(abs(r - 15.1), 0.055) * step(0.42, fract(angle * 36.0 / PI));
	col = mix(col, CITRUS, dashes);
	col = mix(col, panel, 1.0 - smoothstep(0.0, 0.08, edge - bank_width * 0.88));
	col = mix(col, INK, 1.0 - smoothstep(0.0, 0.03, edge - 0.52));
	float keys = mod(floor(angle * 88.0 / PI), 2.0);
	paint = max(paint, (1.0 - step(0.5, edge)) * keys);
	paint = max(paint, stripe(abs(edge - 0.61), 0.028));
	// The raised bars sit on smooth concrete boxes. A dark top and a
	// pale edge make their landing width visible at a shallow angle.
	if (elevation > 0.003 && edge > bank_width) {
		vec3 body = mix(vec3(0.55, 0.40, 0.67), vec3(0.265, 0.22, 0.46),
				smoothstep(0.36, 0.43, elevation));
		col = mix(col, body, smoothstep(0.003, 0.055, elevation));
		paint = max(paint, stripe(abs(elevation - 0.38), 0.018));
	}
	// A vinyl centre with a warm label, four smaller contrasting speaker cones.
	// Find the closest edge first. Paint the grooves only once per
	// pixel, even on mobile drivers that unroll this loop.
	vec3 plate = vec3(0.0);
	float dist = 0.0;
	float margin = 0.48;
	for (int i = 0; i < 5; i++) {
		float d = length(p - platters[i].xy);
		float gap = d - platters[i].z;
		if (platters[i].z > 0.0 && gap < margin) {
			plate = platters[i];
			dist = d;
			margin = gap;
		}
	}
	if (plate.z > 0.0) {
		float radius = plate.z;
		float u = dist / radius;
		if (u <= 1.0) { paint = 0.0; }
		bool main_record = radius > 3.0;
		vec3 accent = main_record ? CORAL : (abs(plate.x) > 1.0 ? CITRUS : LAGOON);
		float bands = stripe(abs(fract(dist * 3.65) - 0.5), 0.065);
		vec3 disk = mix(INK, vec3(0.25, 0.26, 0.44), bands);
		if (!main_record) { disk = mix(disk, accent, 0.54); }
		col = mix(disk, col, smoothstep(radius, radius + 0.02, dist));
		col = mix(accent, col, smoothstep(0.33, 0.34, u));
		col = mix(INK, col, smoothstep(0.067, 0.074, u));
		paint = max(paint, stripe(abs(dist - radius), 0.045));
		paint = max(paint, stripe(abs(dist - radius * 0.34), 0.041));
		paint = max(paint, stripe(abs(dist - radius * 0.07), 0.032));
		paint = max(paint, stripe(abs(dist - radius - 0.21), 0.026));
	}
	return mix(col, FOAM, paint * wear);
}

// Broken equalizer bars frame a continuous mint band on the rideable wall.
vec3 wall_paint(vec2 p, float h, float wear) {
	float a = atan(p.y, p.x) / (2.0 * PI);
	float slot = fract(a * 144.0);
	float wave = sin(a * 28.0 * PI);
	float signal = 0.18 + 0.40 * wave * wave;
	float bar = step(abs(slot - 0.5), 0.39) * step(h, signal);
	vec3 col = mix(INK * 0.63, LAGOON * 0.74, bar);
	col = mix(col, vec3(0.42, 1.0, 0.87), step(abs(h - 0.66), 0.064));
	float slash = step(0.45, fract(2.0 * slot + h * 4.25));
	col = mix(col, LAGOON, slash * step(abs(h - 0.83), 0.052));
	col = mix(col, FOAM, step(abs(h - 0.72), 0.017) + step(abs(h - 0.09), 0.017));
	col = mix(col, vec3(0.42, 1.0, 0.87), step(0.93, h));
	return col * mix(1.0, wear, 0.25);
}

// Warm vertical panels, rising arrows and a gold lip distinguish a
// launch from the horizontal stripe on the wallride.
vec3 quarter_paint(vec2 p, float h, float wear) {
	float a = atan(p.y, p.x) / (2.0 * PI);
	float seam = abs(fract(a * 80.0) - 0.5);
	vec3 col = mix(CORAL * 0.76, vec3(1.0, 0.48, 0.18), h);
	col *= 1.0 - 0.34 * stripe(seam, 0.004);
	float v = abs(fract(a * 40.0 + 0.5) - 0.5);
	float mark = h + 0.66 * v;
	float arrows = (stripe(abs(mark - 0.40), 0.036) + stripe(abs(mark - 0.57), 0.036)) * step(v, 0.25);
	col = mix(col, FOAM, arrows * 0.83);
	col = mix(col, INK, step(0.77, h));
	col = mix(col, CITRUS, step(0.86, h));
	col = mix(col, FOAM, stripe(abs(h - 0.97), 0.021));
	return col * mix(1.0, wear, 0.35);
}

void fragment() {
	vec3 rel = world - rider;
	// The rider is always inside the rim. Only the backs of its walls
	// can occlude the board, including in side view.
	if (surface == 5 && obscures_rider(CAMERA_POSITION_WORLD, rel, FRAGCOORD.xy)) { discard; }
	vec2 p = world.xz;
	vec2 face = surface == 0 ? p : vec2(world.x + world.z, world.y);
	float grit = texture(paving, face * 0.38).r;
	float wash = texture(paving, face.yx * 0.16).g;
	float abrasion = clamp(grit * 2.2 + wash - 0.64, 0.37, 1.58);
	vec3 col;
	if (surface >= 6) {
		vec2 radial = world.xz - vec2(-mid_lane, mid_lane);
		// An eye above the lip can still see the slope at the toe.
		vec3 facing = surface == 7 ? normal_world : vec3(-radial.x, 0.0, -radial.y);
		if (dot(CAMERA_POSITION_WORLD - world, facing) < 0.0) { discard; }
		float h = clamp((world.y - wall_base) / wall_height, 0.0, 1.0);
		if (surface == 6) {
			col = wall_paint(radial, h, abrasion);
		} else if (surface == 7) {
			col = quarter_paint(radial, h, abrasion);
		} else {
			col = mix(INK, CITRUS, step(0.92, h));
		}
		EMISSION = col * (OUTPUT_IS_SRGB ? 0.48 : 0.34);
	} else if (surface == 0) {
		col = turntable_paint(p, world.y, clamp(0.59 + grit * 0.8, 0.0, 1.0));
		col *= mix(1.0, abrasion, 0.57);
		col += (hash(floor(p * 132.0)) - 0.5) * 0.023;
		vec2 slab = vec2(1.65, 1.48);
		vec2 edge = abs(fract(p / slab + 0.5) - 0.5) * slab;
		col = concrete_seams(col, p, slab, min(edge.x, edge.y), grit);
		col *= board_shadow(rel);
	} else {
		col = chipped_steel(tint * mix(1.0, abrasion, 0.68), face);
	}
	ALBEDO = col * (OUTPUT_IS_SRGB ? 0.62 : 1.0);
	ROUGHNESS = 0.92;
}
