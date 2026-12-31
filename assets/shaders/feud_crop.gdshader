shader_type spatial;
// Wheat: blades that lean in the same gusts as the grass, lit as one soft field. INSTANCE colour: how ripe.
render_mode cull_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
varying float up;
void vertex() {
	up = UV.y;
	vec2 o = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	float gust = texture(noise, o * 0.012 + vec2(TIME * 0.03, 0.0)).r + 0.4 * texture(noise, o * 0.05 + vec2(TIME * 0.06, 0.0)).r;
	VERTEX += (inverse(mat3(MODEL_MATRIX)) * vec3(0.45, 0.0, 0.2)) * up * up * (gust - 0.6) * length(MODEL_MATRIX[1].xyz);
}
void fragment() {
	// At the rim of a thin blade smoothing reads a little past its ends: never below nothing.
	float h = clamp(up, 0.0, 1.0);
	vec3 c = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	ALBEDO = c * mix(0.35, 1.35, h);
	BACKLIGHT = c * 0.4 * h;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
