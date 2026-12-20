shader_type spatial;
// Timberline blocks: pale pine with flat-sawn grain along the block (object
// x), growth rings on the end grain, softly rounded edges (a normal bevel,
// no extra geometry), a player's brand burned in near both ends once they
// have set the block on top, and a warm glow for the selected block.

uniform vec3 early_color : source_color = vec3(0.94, 0.82, 0.62);
uniform vec3 late_color : source_color = vec3(0.78, 0.58, 0.36);
uniform float bevel = 0.07;

instance uniform float seed = 0.0;
instance uniform vec3 size = vec3(5.0, 1.0, 1.65);
// rgb: the player's colour; a: how much (0 none).
instance uniform vec4 brand : source_color = vec4(0.0);
// 0..1 selection / hover highlight; 0..1 for blocks that may not be pulled.
instance uniform float glow = 0.0;
instance uniform float dim = 0.0;

varying vec3 obj;
varying vec3 onorm;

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
		p = p * 2.07 + 13.3;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	obj = VERTEX;
	onorm = NORMAL;
}

void fragment() {
	vec3 h = size * 0.5;
	// The tree's heart sits off the block, so rings arc across it.
	vec2 pith = vec2(-1.6 - fract(seed * 0.37) * 2.5, 2.2 + fract(seed * 0.71) * 3.0);
	vec2 yz = obj.yz;
	float warp = (fbm(vec2(obj.x * 0.35, yz.y * 0.8) + seed) - 0.5) * 0.9;
	float r = length(yz - pith) + warp * 0.35 + 0.04 * sin(obj.x * 1.3 + seed);
	float ring = fract(r * 7.5);
	float band = smoothstep(0.0, 0.18, ring) * (1.0 - smoothstep(0.55, 0.98, ring));
	vec3 col = mix(late_color, early_color, 0.25 + 0.75 * band);
	// Fine streaks along the grain.
	float fine = vnoise(vec2(obj.x * 1.2, (yz.x + yz.y) * 60.0));
	col *= 1.0 - 0.07 * fine;
	// End grain: darker, the rings plain to see.
	float endf = smoothstep(0.6, 0.9, abs(onorm.x));
	col = mix(col, col * vec3(0.84, 0.78, 0.72) * (0.85 + 0.25 * band), endf);
	// Per-block shade, a knot now and then.
	col *= 0.93 + 0.12 * fract(seed * 7.13);
	vec2 knot = vec2(fract(seed * 3.7) * size.x - h.x, fract(seed * 5.3) * 0.6 - 0.3);
	float kd = length((vec2(obj.x, yz.y) - knot) * vec2(0.7, 2.2));
	col = mix(col, late_color * 0.62, (1.0 - smoothstep(0.05, 0.16, kd)) * step(0.55, fract(seed * 1.91)) * (1.0 - endf));
	// The brand: a burnt band near each end, in the player's colour.
	float ax = abs(obj.x);
	float stripe = smoothstep(h.x - 0.95, h.x - 0.88, ax) * (1.0 - smoothstep(h.x - 0.62, h.x - 0.55, ax));
	col = mix(col, brand.rgb * 0.82, stripe * brand.a * (1.0 - endf) * (0.85 + 0.15 * fine));
	col *= 1.0 - 0.32 * dim;
	// Rounded edges: tip the normal toward the nearest edges.
	vec3 n = onorm;
	vec3 e = h - abs(obj);
	vec3 bend = vec3(0.0);
	float edge = 0.0;
	for (int k = 0; k < 3; k++) {
		if (abs(onorm[k]) < 0.5) {
			float t = 1.0 - clamp(e[k] / bevel, 0.0, 1.0);
			bend[k] = sign(obj[k]) * t * t * 0.9;
			edge = max(edge, t);
		}
	}
	n = normalize(n + bend);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	col *= 1.0 - 0.18 * edge * edge;
	ALBEDO = col;
	ROUGHNESS = 0.62 - 0.1 * band + 0.08 * fine;
	SPECULAR = 0.35;
	// The selected block: a bright cyan rim round every face (wood is warm,
	// so a warm glow vanished on it) and a pulsing tint over the face.
	float face_e = 10.0;
	for (int k = 0; k < 3; k++) {
		if (abs(onorm[k]) < 0.5) {
			face_e = min(face_e, e[k]);
		}
	}
	float rim = 1.0 - smoothstep(0.045, 0.1, face_e);
	float pulse = 0.5 + 0.5 * sin(TIME * 5.0);
	vec3 sel_col = vec3(0.3, 0.92, 1.0);
	float on = clamp(glow, 0.0, 1.0);
	ALBEDO = mix(col, mix(col, sel_col, 0.25 + 0.15 * pulse), on * (1.0 - rim));
	ALBEDO = mix(ALBEDO, sel_col, on * rim);
	EMISSION = sel_col * on * (rim * 2.2 + (0.10 + 0.12 * pulse) * (1.0 - rim));
}
