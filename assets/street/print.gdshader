shader_type canvas_item;

// Screen-printed ink, fixed to the paper as the menu moves.
varying vec2 paper;

void vertex() {
	paper = VERTEX;
}

float fleck(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

void fragment() {
	float rough = fleck(floor(paper * vec2(0.58, 0.31)));
	float grain = fleck(floor(paper * 1.3));
	COLOR.rgb *= 0.89 + grain * 0.14;
	COLOR.a *= smoothstep(0.09, 0.25, grain + rough * 0.68);
}
