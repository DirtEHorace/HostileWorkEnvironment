shader_type spatial;

uniform bool animate_tiles = true;

varying vec2 tile_position;
varying vec3 part_origin;

void vertex() {
	// The arena batches unit boxes at different sizes. Size the grid in metres
	// and fit whole tiles to each face so the rows end cleanly at tread edges.
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 point = VERTEX + vec3(0.5);
	vec2 face_size;
	vec2 face_position;
	if (abs(NORMAL.y) > 0.5) {
		face_size = size.xz;
		face_position = point.xz;
	} else if (abs(NORMAL.z) > 0.5) {
		face_size = size.xy;
		face_position = point.xy;
	} else {
		face_size = size.zy;
		face_position = point.zy;
	}
	tile_position = face_position * max(vec2(1.0), floor(face_size / 0.42 + vec2(0.5)));
	part_origin = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec2 tile = floor(tile_position);
	vec2 inside = fract(tile_position);
	vec2 edge = min(inside, 1.0 - inside);
	float border = min(edge.x, edge.y);
	float aa = min(fwidth(border), 0.07);
	float inset = smoothstep(0.045 - aa, 0.045 + aa + 0.001, border);

	float phase = dot(tile, vec2(0.19, 0.13)) + dot(floor(part_origin * 2.0), vec3(0.07, 0.17, 0.11));
	float cycle = phase + (animate_tiles ? TIME * 0.24 : 0.0);
	vec3 wave = 0.5 + 0.5 * cos(TAU * (cycle + vec3(0.0, 0.333333, 0.666667)));
	vec3 color = vec3(0.035) + wave * wave * vec3(0.94, 0.80, 0.98);
	ALBEDO = mix(vec3(0.035, 0.030, 0.055), color, inset);
	EMISSION = color * inset * (animate_tiles ? 0.9 : 0.32);
	ROUGHNESS = 0.45;
}
