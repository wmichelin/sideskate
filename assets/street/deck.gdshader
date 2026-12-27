shader_type spatial;
render_mode cull_disabled;
uniform sampler2D abrasion : filter_linear_mipmap, repeat_enable;
uniform sampler2D graphic : filter_linear_mipmap, repeat_disable;
varying vec3 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	vec3 grain = texture(abrasion, point.xz * vec2(1.2, 2.4)).rgb;
	float wear = smoothstep(0.62, 0.79, grain.r + abs(point.x)*0.18);
	bool printed = UV.x > 0.0;
	vec3 ink = printed ? texture(graphic, UV).rgb : COLOR.rgb;
	vec3 paint = mix(ink, vec3(0.51,0.39,0.26), printed ? wear * 0.24 : wear);
	float grain_light = clamp(2.0 * grain.g, 0.2, 1.22);
	paint *= printed ? mix(1.0, grain_light, 0.32) : grain_light;
	ALBEDO = OUTPUT_IS_SRGB ? paint : pow(paint, vec3(2.2));
	ROUGHNESS = 0.85;
}
