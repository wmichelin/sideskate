// Painted concrete in metres around the centre of the record.
// Each entry is the centre and footprint of one compiled bank.
uniform vec3 platters[5];
uniform float bank_width;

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
	for (int i = 0; i < 5; i++) {
		vec2 local = p - platters[i].xy;
		float dist = length(local);
		float radius = platters[i].z;
		if (radius > 0.0 && dist < radius + 0.48) {
			float u = dist / radius;
			if (u <= 1.0) { paint = 0.0; }
			bool main_record = radius > 3.0;
			vec3 accent = main_record ? CORAL : (abs(platters[i].x) > 1.0 ? CITRUS : LAGOON);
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
	}
	return mix(col, FOAM, paint * wear);
}
