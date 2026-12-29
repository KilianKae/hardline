shader_type spatial;
// Smoke, dust, flames and sparks: soft discs facing the camera. INSTANCE_CUSTOM.x: glow.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
varying flat float glow;
void vertex() {
	glow = INSTANCE_CUSTOM.x;
	float k = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(INV_VIEW_MATRIX[0].xyz * k, 0.0), vec4(INV_VIEW_MATRIX[1].xyz * k, 0.0), vec4(INV_VIEW_MATRIX[2].xyz * k, 0.0), MODEL_MATRIX[3]);
}
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	ALBEDO = COLOR.rgb * (1.0 + glow * 2.0);
	ALPHA = COLOR.a * smoothstep(1.0, 0.25, d);
}
