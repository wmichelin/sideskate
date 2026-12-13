shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform sampler2D weave : filter_linear_mipmap, repeat_disable;
uniform vec3 pigment : source_color;
uniform bool denim;

void fragment() {
	vec2 uv = vec2((denim ? 0.51 : 0.01) + 0.48 * UV.x, 0.01 + 0.98 * UV.y);
	vec3 threads = texture(weave, uv).rgb;
	float value = dot(threads, vec3(0.27, 0.60, 0.13));
	float relief = value / (denim ? 0.31 : 0.151);
	float wash = mix(1.0, clamp(relief * relief, 0.17, 3.0), 0.72);
	float seam = abs(abs(UV.x - 0.5) - 0.475);
	float wear = denim ? (1.0 - smoothstep(0.0, 0.014, seam)) * 0.42 : 0.0;
	vec3 color = pigment * (wash + wear);
	ALBEDO = color * (OUTPUT_IS_SRGB ? 0.77 : 0.85);
	ROUGHNESS = 1.0;
}
