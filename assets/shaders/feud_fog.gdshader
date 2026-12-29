shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, cull_disabled;
// Lies over the whole picture and darkens what nobody of yours sees now. Two pictures of what is
// seen, a moment apart, are blended so that the edge glides.

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D was : filter_linear, repeat_disable;
uniform sampler2D is_now : filter_linear, repeat_disable;
uniform float blend = 1.0;
uniform float strength = 1.0;
uniform vec2 size = vec2(224.0, 144.0);
uniform vec2 texel = vec2(0.0179, 0.0278);

float seen(vec2 uv) {
	float sum = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 at = uv + vec2(float(x), float(y)) * texel * 0.8;
			sum += mix(texture(was, at).r, texture(is_now, at).r, blend);
		}
	}
	return sum / 9.0;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	vec3 w = (INV_VIEW_MATRIX * vec4(v.xyz / v.w, 1.0)).xyz;
	float s = seen(w.xz / size);
	ALBEDO = vec3(0.02, 0.03, 0.055);
	ALPHA = strength * (0.90 - 0.26 * smoothstep(0.0, 0.5, s) - 0.64 * smoothstep(0.5, 0.95, s));
}
