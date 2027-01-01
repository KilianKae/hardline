shader_type spatial;
// Dressed stone in courses, for the bridges: laid on from the side it is seen from, weathered by noise.
render_mode cull_disabled;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
varying vec3 at;
varying vec3 way;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	way = NORMAL;
}

void fragment() {
	vec3 w = abs(way);
	vec2 p = w.y > 0.7 ? at.xz : (w.x > w.z ? at.zy : at.xy);
	bool deck = w.y > 0.7;
	vec2 size = deck ? vec2(0.62, 0.5) : vec2(1.15, 0.55);
	p += deck ? (texture(noise, p * 0.13).rg - 0.5) * 0.9 : vec2(0.0);   // cobbles are not laid with a ruler
	float row = floor(p.y / size.y);
	vec2 cell = vec2(p.x / size.x + 0.5 * mod(row, 2.0), p.y / size.y);
	vec2 edge = min(fract(cell), 1.0 - fract(cell)) * size;
	float soft = max(fwidth(p.x) + fwidth(p.y), 0.03);
	float joint = 1.0 - smoothstep(0.03, 0.03 + soft, min(edge.x, edge.y));
	joint *= clamp(0.16 / soft, 0.0, 1.0);
	float each = fract(sin(dot(floor(cell), vec2(12.9, 78.2))) * 43758.5);
	float n = texture(noise, p * 0.09).r;
	float fine = texture(noise, p * 0.7).r;
	vec3 c = pow(COLOR.rgb, vec3(2.2)) * (0.72 + 0.3 * each) * (0.55 + n * 0.5 + fine * 0.45);
	c = mix(c, vec3(0.10, 0.13, 0.05), smoothstep(0.55, 0.75, n) * 0.35);   // moss
	c *= mix(0.55, 1.0, smoothstep(-0.5, 3.5, at.y));                      // damp above the water
	c = deck ? mix(c, vec3(0.25, 0.185, 0.11) * (0.6 + 0.8 * fine), 0.35 + 0.45 * smoothstep(0.4, 0.6, n)) : c;   // trodden earth
	ALBEDO = c * (1.0 - (deck ? 0.3 : 0.5) * joint);
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
	NORMAL = normalize((VIEW_MATRIX * vec4(way + vec3(fine - 0.5, 0.0, n - 0.5) * 0.35, 0.0)).xyz);
}
