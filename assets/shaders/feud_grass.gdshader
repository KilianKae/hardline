shader_type spatial;
// Tufts of grass. They take the ground's own colour, bend in gusts, and shrink away on ploughed,
// built or trodden soil (`bare`, one texel per metre), so nothing has to be planted anew.
render_mode cull_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D land : filter_linear, repeat_disable;
uniform sampler2D soil : filter_linear, repeat_disable;
uniform sampler2D bare : filter_nearest, repeat_disable;
uniform vec2 size = vec2(224.0, 144.0);
uniform float seen = 95.0;
varying vec3 tint;
varying float up;

vec2 bent(vec2 p) {
	return p + (texture(noise, p * 0.011).rg - 0.5) * 5.0 + (texture(noise, p * 0.05).gr - 0.5) * 2.5;
}

void vertex() {
	up = UV.y;
	vec2 o = MODEL_MATRIX[3].xz;
	vec2 uv = bent(o) / size;
	vec4 l = texture(land, uv);
	vec4 s = texture(soil, uv);
	float n = texture(noise, o * 0.035).r;
	float keep = 1.0 - smoothstep(0.05, 0.3, l.r + l.b);
	keep *= 1.0 - smoothstep(0.2, 0.5, l.a);
	keep *= 1.0 - smoothstep(0.3, 0.7, s.b);
	keep *= 1.0 - 0.75 * smoothstep(0.4, 0.75, s.g);
	keep *= 1.0 - 0.6 * smoothstep(0.3, 0.7, l.g);
	keep *= 1.0 - texture(bare, o / size).r;
	keep *= 1.0 - smoothstep(seen * 0.6, seen, length(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz));
	float gust = texture(noise, o * 0.012 + vec2(TIME * 0.03, 0.0)).r;
	VERTEX.xz += up * up * vec2(0.35, 0.15) * (gust - 0.35);
	VERTEX *= keep;
	vec3 grass = mix(vec3(0.15, 0.23, 0.06), vec3(0.27, 0.33, 0.10), n);
	vec3 rich = mix(vec3(0.075, 0.20, 0.045), vec3(0.13, 0.29, 0.07), n);
	vec3 dry = mix(vec3(0.33, 0.29, 0.15), vec3(0.42, 0.36, 0.20), n);
	tint = mix(mix(grass, rich, smoothstep(0.35, 0.65, s.r)), dry, smoothstep(0.4, 0.75, s.g) * 0.8);
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// At the rim of a thin blade smoothing reads a little past its ends: never below nothing.
	ALBEDO = max(tint, vec3(0.0)) * mix(0.6, 1.55, clamp(up, 0.0, 1.0));
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
