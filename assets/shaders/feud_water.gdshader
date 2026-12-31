shader_type spatial;
// The river: clear over the shallow bank, deep in the middle, foam where it meets the shore. `land`.r is
// the same picture the river bed is cut from.
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D land : filter_linear, repeat_disable;
uniform vec2 size = vec2(224.0, 144.0);
varying vec2 at;

vec2 bent(vec2 p) {
	return p + (texture(noise, p * 0.011).rg - 0.5) * 5.0 + (texture(noise, p * 0.05).gr - 0.5) * 2.5;
}

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }

void fragment() {
	float deep = smoothstep(0.42, 0.95, texture(land, bent(at) / size).r);
	float a = texture(noise, at * 0.05 + vec2(0.0, TIME * 0.03)).r;
	float b = texture(noise, at * 0.11 + vec2(TIME * 0.015, TIME * 0.05)).r;
	float c = texture(noise, at * 0.27 + vec2(-TIME * 0.02, TIME * 0.08)).r;
	float edge = 1.0 - smoothstep(0.0, 0.26, deep);
	float foam = smoothstep(0.60, 0.74, c * 0.62 + a * 0.38 + edge * 0.2) * edge;
	vec3 tone = mix(vec3(0.10, 0.22, 0.20), vec3(0.015, 0.075, 0.11), deep);
	tone += smoothstep(0.62, 0.8, a * 0.5 + b * 0.5) * 0.035;
	ALBEDO = mix(tone, vec3(0.75, 0.82, 0.82), foam * 0.55);
	ALPHA = mix(mix(0.45, 0.93, deep), 0.9, foam);
	ROUGHNESS = mix(0.12, 0.7, foam);
	SPECULAR = 0.5;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4((a - 0.5) + (c - 0.5) * 0.6, 0.0, (b - 0.5) + (c - 0.5) * 0.6, 0.0)).xyz * 0.35);
}
