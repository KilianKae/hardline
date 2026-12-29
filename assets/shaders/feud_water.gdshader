shader_type spatial;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
varying vec2 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }
void fragment() {
	float a = texture(noise, at * 0.03 + vec2(0.0, TIME * 0.03)).r;
	float b = texture(noise, at * 0.06 + vec2(TIME * 0.015, TIME * 0.05)).r;
	float w = a * b * 2.0;
	ALBEDO = mix(vec3(0.03, 0.12, 0.16), vec3(0.10, 0.30, 0.34), w) + smoothstep(0.78, 0.86, w) * 0.10;
	ALPHA = 0.82;
	ROUGHNESS = 0.42;
	SPECULAR = 0.35;
	METALLIC = 0.0;
	NORMAL = normalize(NORMAL + vec3(a - 0.5, 0.0, b - 0.5) * 0.5);
}
