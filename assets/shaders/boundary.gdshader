shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

varying vec2 point;
uniform vec3 steel : source_color = vec3(0.095, 0.12, 0.23);
uniform vec3 paint : source_color = vec3(0.18, 0.23, 0.36);
uniform vec3 mint : source_color = vec3(0.25, 0.94, 0.82);
uniform vec3 amber : source_color = vec3(1.0, 0.64, 0.27);

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	point = vec2(-world.x, world.y);
}

void fragment() {
	float x = point.x;
	float y = point.y;
	float bay = mod(x, 2.35);
	vec3 col = steel;
	if (y > 0.19) {
		// Diamond mesh stretched between uprights with a top cap.
		vec2 wires = abs(fract(vec2(x + y, x - y) * 9.0) - 0.5);
		float wire = min(wires.x, wires.y);
		float aa = min(0.13, fwidth(x) * 6.0);
		if (abs(y - 0.80) < 0.016 || bay < 0.033 || abs(y - 0.21) < 0.013) {
			col = steel;
		} else if (y < 0.80 && wire < 0.032 + aa) {
			col = mix(steel, paint, 0.74);
		} else { discard; }
		if (bay < 0.033 && y > 0.82) { col = amber; }
	} else {
		// Repeating painted chevrons and bolts on the kick plate.
		float slash = mod(x - abs(y - 0.10) * 0.78, 0.135);
		if (y > 0.025 && y < 0.175) {
			col = paint;
			if (bay > 0.16 && bay < 0.65 && slash < 0.06) {
				col = mod(x, 4.70) > 2.35 ? amber : mint;
			}
			if (bay > 0.83 && bay < 2.17 && abs(y - 0.10) < 0.012) { col = steel; }
		}
		if (bay < 0.04) { col = steel; }
	}
	ALBEDO = col;
}
