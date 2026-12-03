shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform bool animate = true;
varying float phase;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	phase = dot(origin, vec3(0.31, 0.17, 0.23));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	float height = 1.0 - UV.y;
	float time = animate ? TIME * 4.0 : 0.0;
	float sway = sin(height * 9.0 - time + phase) * height * 0.13;
	float width = (0.37 + 0.08 * sin(height * 7.0 + time + phase)) * (1.0 - height);
	float edge = abs(UV.x - 0.5 - sway);
	float silhouette = 1.0 - smoothstep(width * 0.7, width + 0.06, edge);
	float tip = 1.0 - smoothstep(0.71, 0.94, height + 0.1 * sin(time + phase));
	float core = 1.0 - smoothstep(0.0, 0.26, edge + height * 0.25);
	ALBEDO = mix(vec3(0.92, 0.13, 0.02), vec3(1.0, 0.78, 0.23), core);
	ALPHA = silhouette * tip * smoothstep(0.0, 0.07, height) * (animate ? 0.88 : 0.65);
}
