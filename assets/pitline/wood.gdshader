shader_type spatial;
// Procedural lacquered wood for Pitline (board, walls, frame, table): flat-
// sawn grain running along `grain_dir` in object space, growth rings warped
// by noise, fine streaks and pores, under a clear coat. The board's floor
// also cuts its holes (discard inside each hole's radius) and lays the
// burnt-ink markings (`ink`, alpha = ink) over the wood.

uniform vec3 early_color : source_color = vec3(0.86, 0.68, 0.45);
uniform vec3 late_color : source_color = vec3(0.68, 0.45, 0.24);
uniform float ring_freq = 140.0;
uniform float warp = 1.6;
uniform float streak = 0.08;
uniform float seed = 0.0;
// 0: grain along x, 1: along z.
uniform float grain_dir = 0.0;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.42;
uniform float coat : hint_range(0.0, 1.0) = 0.6;
// Floor only: holes (xy = centre, object xz), their radius, and the ink.
uniform int hole_count = 0;
uniform vec2 holes[40];
uniform float hole_r = 0.008;
uniform bool use_ink = false;
uniform sampler2D ink : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 ink_size = vec2(0.35, 0.275);

varying vec3 obj;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21) + seed * 0.618);
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		v += a * vnoise(p);
		p = p * 2.03 + 17.1;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	obj = VERTEX;
}

void fragment() {
	if (hole_count > 0) {
		for (int i = 0; i < hole_count; i++) {
			if (distance(obj.xz, holes[i]) < hole_r) {
				discard;
			}
		}
	}
	// Along / across the grain; across also takes height (end grain on sides).
	vec2 g = grain_dir < 0.5 ? vec2(obj.x, obj.z + obj.y * 0.6) : vec2(obj.z, obj.x + obj.y * 0.6);
	g += vec2(seed * 3.1, seed * 1.7);
	// Growth rings (ring_freq per metre across the grain), bent by slow waves.
	float w = (fbm(vec2(g.x * 2.5, g.y * 6.0)) - 0.5) * warp + 0.25 * sin(g.x * 7.0 + seed);
	float r = fract(g.y * ring_freq + w * 2.0);
	float band = smoothstep(0.0, 0.12, r) * (1.0 - smoothstep(0.45, 0.95, r));
	vec3 col = mix(late_color, early_color, 0.3 + 0.7 * band * (0.75 + 0.5 * fbm(g * vec2(1.5, 40.0))));
	// Fine streaks along the grain and pores.
	float fine = vnoise(vec2(g.x * 12.0, g.y * 800.0));
	col *= 1.0 - streak * fine;
	float pore = step(0.94, vnoise(vec2(g.x * 160.0, g.y * 1300.0)));
	col *= 1.0 - 0.12 * pore;
	// Gentle colour drift across the piece.
	col *= 0.95 + 0.1 * fbm(g * vec2(3.0, 9.0));
	float ink_a = 0.0;
	if (use_ink) {
		vec2 uv = obj.xz / ink_size + 0.5;
		vec4 k = texture(ink, uv);
		ink_a = k.a;
		col = mix(col, k.rgb, k.a);
	}
	ALBEDO = col;
	ROUGHNESS = roughness_base + 0.12 * fine + 0.2 * pore - 0.1 * ink_a;
	SPECULAR = 0.45;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = 0.25;
}
