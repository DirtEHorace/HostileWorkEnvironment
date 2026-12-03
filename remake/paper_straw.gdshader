shader_type spatial;
render_mode cull_disabled;

uniform vec4 stripe_color : source_color = vec4(0.74, 0.14, 0.23, 1.0);

void fragment() {
	float phase = fract(UV.x + UV.y * 9.0);
	float stripe = smoothstep(0.06, 0.10, phase) * (1.0 - smoothstep(0.48, 0.52, phase));
	vec3 paper = mix(vec3(0.88, 0.85, 0.79), stripe_color.rgb, stripe);
	ALBEDO = FRONT_FACING ? paper : paper * 0.48;
	ROUGHNESS = 0.82;
}
