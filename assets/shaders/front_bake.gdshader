// Offline bake of Frontline's terrain and effect sprites (tools/gen_frontline_fx.gd).
// Never used while playing: `kind` picks the picture, `pass_no` its colour or its
// normal + glow map.
shader_type canvas_item;
render_mode blend_disabled, unshaded;

uniform int kind = 0;
uniform int pass_no = 0;
uniform vec2 px = vec2(256.0);
uniform sampler2D crest : repeat_disable, filter_linear; // icon sheet with the Stars' crest
uniform vec4 crest_cell;                                 // its cell: x, y, w, h

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
vec2 h2(vec2 p) { return vec2(h1(p), h1(p + 17.17)); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p, int n) {
	float a = 0.5; float s = 0.0; float t = 0.0;
	for (int i = 0; i < n; i++) { s += a * vn(p); t += a; a *= 0.5; p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 3.7; }
	return s / t;
}
float ridge(vec2 p, int n) {
	float a = 0.5; float s = 0.0; float t = 0.0;
	for (int i = 0; i < n; i++) { float v = 1.0 - abs(vn(p) * 2.0 - 1.0); s += a * v * v; t += a; a *= 0.5; p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 9.1; }
	return s / t;
}
// x: nearest, y: distance to the cell border, z: cell id
vec3 voro(vec2 p) {
	vec2 n = floor(p); vec2 f = fract(p); vec2 mg; vec2 mr; float md = 8.0; float id = 0.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = vec2(float(i), float(j)); vec2 r = g + h2(n + g) * 0.86 + 0.07 - f; float d = dot(r, r);
		if (d < md) { md = d; mr = r; mg = g; id = h1(n + g + 3.3); }
	}
	float b = 8.0;
	for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) {
		vec2 g = mg + vec2(float(i), float(j)); vec2 r = g + h2(n + g) * 0.86 + 0.07 - f;
		if (dot(mr - r, mr - r) > 0.00001) b = min(b, dot(0.5 * (mr + r), normalize(r - mr)));
	}
	return vec3(sqrt(md), b, id);
}

// --- Terrain: height + material, then lit in ground(). ---
float hgt(int k, vec2 p, out vec3 m) {
	vec2 w = p + 0.35 * vec2(fbm(p * 1.3, 4), fbm(p * 1.3 + 8.0, 4));
	m = vec3(0.0);
	if (k == 0) { // Suns: basalt plates over lava
		vec3 v = voro(w * 2.1); vec3 v2 = voro(w * 5.3 + 4.0);
		float crack = smoothstep(0.0, 0.11, v.y) * mix(1.0, smoothstep(0.0, 0.09, v2.y), 0.4);
		m = vec3(crack, v.z, v.y);
		return crack * (0.55 + 0.25 * v.z) + 0.24 * fbm(w * 7.0, 5) + 0.10 * ridge(w * 13.0, 4);
	} else if (k == 1) { // Tides: cracked glacier with drifted snow
		vec3 v = voro(w * 1.7 + 2.0); vec3 v2 = voro(w * 4.4 + 9.0);
		float crack = smoothstep(0.0, 0.05, v.y) * mix(1.0, smoothstep(0.0, 0.03, v2.y), 0.35);
		float snow = smoothstep(0.46, 0.66, fbm(w * 1.6 + 20.0, 5));
		m = vec3(crack, snow, v.y);
		return mix(0.35 * crack + 0.10 * v.z + 0.06 * ridge(w * 6.0, 4), 0.62 + 0.16 * fbm(w * 5.0, 5), snow);
	} else if (k == 2) { // Leaves: mossy flagstones, roots, grass
		vec3 v = voro(w * 2.5 + 5.0);
		float stone = smoothstep(0.03, 0.17, v.y);
		float moss = smoothstep(0.38, 0.60, fbm(w * 2.0 + 3.0, 5));
		float root = smoothstep(0.83, 0.97, ridge(w * 1.25 + 7.0, 2));
		m = vec3(stone, moss, root);
		float tuft = pow(vn(w * vec2(46.0, 30.0)), 2.0);
		return max(stone * 0.42 + 0.12 * fbm(w * 9.0, 4), moss * (0.42 + 0.20 * tuft + 0.18 * fbm(w * 6.0, 4))) + root * 0.38;
	}
	// Stars: worn marble slabs with gold inlay
	vec2 g = p * vec2(2.2, 2.2); g.x += 0.5 * mod(floor(g.y), 2.0);
	vec2 c = abs(fract(g) - 0.5); float e = 0.5 - max(c.x, c.y);
	float chip = 0.035 * fbm(p * 22.0, 3);
	float slab = smoothstep(0.012 + chip, 0.045 + chip, e);
	float inlay = smoothstep(0.012, 0.0, abs(length(fract(g) - 0.5) - 0.205)) * step(0.80, h1(floor(g) + 1.7));
	vec2 q = (fract(g) - 0.5) / 0.40 + 0.5; vec4 cr = vec4(0.0);
	if (min(q.x, q.y) > 0.0 && max(q.x, q.y) < 1.0) cr = textureLod(crest, crest_cell.xy + q * crest_cell.zw, 0.0) * step(0.80, h1(floor(g) + 1.7));
	float star = cr.a; float facet = cr.a * (cr.r - 0.75);
	m = vec3(slab, max(inlay, star), h1(floor(g)));
	return slab * (0.5 + 0.1 * h1(floor(g))) + 0.09 * fbm(p * 12.0, 5) - 0.05 * max(inlay, star) + 0.03 * facet;
}

vec4 ground(int k, vec2 uv) {
	vec2 asp = vec2(px.x / px.y, 1.0); vec2 p = uv * asp * 1.6 + float(k) * 13.0;
	vec3 m; vec3 t; float e = 1.6 / px.y;
	float h = hgt(k, p, m);
	float hx = hgt(k, p + vec2(e * 1.6, 0), t); float hy = hgt(k, p + vec2(0, e * 1.6), t);
	vec3 n = normalize(vec3((h - hx) * 0.16 / e, (h - hy) * 0.16 / e, 1.0));
	// soft occlusion from the surrounding height
	float occ = 0.0;
	for (int i = 0; i < 10; i++) { float a = float(i) * 0.628; float r = 0.018 + 0.03 * h1(vec2(float(i), 3.0)); occ += max(0.0, hgt(k, p + vec2(cos(a), sin(a)) * r, t) - h); }
	float ao = clamp(1.0 - occ * 0.42, 0.25, 1.0);
	vec3 col; float glow = 0.0; float gloss = 0.1;
	float f = fbm(p * 4.0, 5); float f2 = fbm(p * 17.0, 4);
	if (k == 0) {
		col = mix(vec3(0.105, 0.080, 0.078), vec3(0.27, 0.185, 0.155), f * 0.75 + 0.3 * m.y) * (0.75 + 0.5 * f2);
		col = mix(col, vec3(0.42, 0.24, 0.14), smoothstep(0.6, 0.8, fbm(p * 2.3 + 40.0, 4)) * 0.4);
		glow = pow(1.0 - m.x, 1.6) * smoothstep(0.36, 0.62, fbm(p * 1.1 + 60.0, 3)); gloss = 0.22;
	} else if (k == 1) {
		col = mix(vec3(0.06, 0.18, 0.30), vec3(0.19, 0.42, 0.56), f) * (0.8 + 0.35 * f2);
		col = mix(vec3(0.02, 0.10, 0.22), col, m.x);
		col = mix(col, vec3(0.52, 0.64, 0.76) * (0.86 + 0.22 * f2), m.y); gloss = mix(0.75, 0.12, m.y);
		glow = (1.0 - m.x) * (1.0 - m.y) * 0.45;
	} else if (k == 2) {
		col = mix(vec3(0.10, 0.085, 0.06), vec3(0.28, 0.27, 0.22) * (0.7 + 0.6 * f), m.x) * (0.8 + 0.4 * f2);
		col = mix(col, mix(vec3(0.055, 0.13, 0.045), vec3(0.20, 0.33, 0.09), f2 * 0.8 + f * 0.3), m.y);
		col = mix(col, vec3(0.20, 0.13, 0.075) * (0.7 + 0.7 * f2), m.z); gloss = 0.08;
		float fl = smoothstep(0.985, 0.995, h1(floor(p * 34.0))) * m.y; glow = fl * smoothstep(0.35, 0.05, length(fract(p * 34.0) - 0.5));
	} else {
		float vein = pow(ridge(p * 2.0 + 0.6 * f, 4), 5.0);
		col = mix(vec3(0.40, 0.36, 0.31), vec3(0.58, 0.53, 0.45), f) * (0.82 + 0.14 * m.z + 0.14 * f2);
		col = mix(col, vec3(0.30, 0.25, 0.20), vein * 0.55); col = mix(vec3(0.11, 0.085, 0.06), col, m.x);
		col = mix(col, vec3(0.80, 0.55, 0.17), m.y); gloss = mix(0.35, 0.95, m.y); glow = m.y * 0.35;
	}
	if (pass_no == 1) return vec4(n.xy * 0.5 + 0.5, glow, gloss);
	vec3 L = normalize(vec3(-0.45, -0.6, 0.72));
	float d = max(0.0, dot(n, L)); float sp = pow(max(0.0, dot(n, normalize(L + vec3(0, 0, 1)))), 40.0) * gloss;
	return vec4(clamp(col * (0.34 + 0.95 * d) * ao + sp * 0.32, 0.0, 1.0), 1.0);
}

// --- Effect sprites: white, coverage in alpha ---
vec4 sprite(int k, vec2 uv) {
	vec2 p = uv * 2.0 - 1.0; float r = length(p); float a = atan(p.y, p.x);
	float e = smoothstep(1.0, 0.82, r);
	if (k == 10) return vec4(vec3(1.0), pow(max(0.0, 1.0 - r), 2.4));                       // glow
	if (k == 11) { float x = abs(p.x); return vec4(vec3(1.0), pow(max(0.0, 1.0 - x), 1.4) * exp(-p.y * p.y * 46.0 / max(0.04, 1.0 - x))); } // streak
	if (k == 12) { float n = fbm(p * 2.3 + 5.0, 6); float d = smoothstep(0.95, 0.12, r + (n - 0.5) * 1.25); float s = 0.80 + 1.3 * (fbm(p * 2.3 + vec2(5.12, 5.2), 6) - n) - p.y * 0.15; return vec4(vec3(clamp(s, 0.45, 1.0)), d * e); } // smoke
	if (k == 13) { // flame tongue
		vec2 q = p; q.x += (fbm(vec2(p.x * 1.5, p.y * 1.6 + 4.0), 4) - 0.5) * 0.9 * smoothstep(0.9, -0.8, p.y);
		float w = mix(0.05, 0.62, smoothstep(-0.95, 0.45, q.y)) * smoothstep(1.0, 0.35, q.y);
		float d = smoothstep(w, w * 0.15, abs(q.x)) * smoothstep(-0.98, -0.35, q.y); return vec4(vec3(1.0), clamp(d * (0.55 + 0.8 * fbm(q * 4.0, 4)), 0.0, 1.0) * e); }
	if (k == 14) { float b = 0.016 + 0.05 * (1.0 - r); float s = max(exp(-abs(p.x) / b) * (1.0 - abs(p.y)), exp(-abs(p.y) / b) * (1.0 - abs(p.x))); return vec4(vec3(1.0), clamp(s + pow(max(0.0, 1.0 - r * 2.2), 2.0), 0.0, 1.0) * e); } // glint
	if (k == 15) { float d = abs(r - 0.80); return vec4(vec3(1.0), (exp(-d * d * 900.0) + 0.45 * smoothstep(0.25, 0.80, r) * step(r, 0.80) * pow(r, 3.0)) * smoothstep(1.0, 0.9, r)); } // ring
	if (k == 16) { // slash crescent
		vec2 q = p - vec2(0.0, 0.62); float rr = length(q); float aa = atan(q.x, -q.y); float w = 0.17 * pow(max(0.0, cos(aa * 1.45)), 1.3);
		float d = rr - 1.05; float s = smoothstep(w, 0.0, d + w * 0.4) * smoothstep(-w, -w * 0.1, d) * step(abs(aa), 1.08); return vec4(vec3(1.0), clamp(s * (0.45 + 0.75 * vn(vec2(aa * 5.0, rr * 40.0))) * 1.25, 0.0, 1.0) * e); }
	if (k == 17) { float s = 0.30 * smoothstep(0.9, -0.9, p.y) + 0.0; float w = min(0.34 * (1.0 + p.y), 0.55 * (1.0 - p.y) * 0.5 + 0.02); float d = smoothstep(w, w - 0.05, abs(p.x)); float f = p.x > 0.05 * sin(p.y * 6.0) ? 0.62 : 1.0; return vec4(vec3(f), d * step(abs(p.y), 0.97)); } // shard
	if (k == 18) { float s = 0.0; for (int i = 0; i < 6; i++) { float an = float(i) * 1.0472; vec2 d = vec2(cos(an), sin(an)); float t = dot(p, d); float o = abs(dot(p, vec2(-d.y, d.x))); if (t > 0.0) { s = max(s, smoothstep(0.055, 0.02, o) * step(t, 0.9)); s = max(s, smoothstep(0.05, 0.015, abs(o - (t - 0.45) * 0.8)) * step(0.45, t) * step(t, 0.72)); s = max(s, smoothstep(0.05, 0.015, abs(o - (t - 0.2) * 0.8)) * step(0.2, t) * step(t, 0.42)); } } return vec4(vec3(1.0), s); } // snowflake
	if (k == 19) { float y = p.y * 0.95; float w = 0.42 * (1.0 - y * y) * (1.0 + 0.35 * y); float d = smoothstep(w, w - 0.05, abs(p.x)); float v = smoothstep(0.045, 0.01, abs(p.x)) + 0.5 * smoothstep(0.05, 0.0, abs(fract((y + abs(p.x) * 0.9) * 4.0) - 0.5) - 0.02) ; return vec4(vec3(clamp(0.82 + 0.25 * p.x - 0.3 * v, 0.0, 1.0)), d * step(abs(y), 0.96)); } // leaf
	if (k == 20) { float y = p.y; float cv = p.x - 0.18 * y * y; float w = 0.26 * smoothstep(1.0, 0.2, y) * smoothstep(-1.0, -0.6, y); float br = 0.06 * vn(vec2(y * 26.0 + abs(cv) * 20.0, 2.0)); float d = smoothstep(w, w - 0.07, abs(cv) + br); d = max(d, smoothstep(0.03, 0.0, abs(cv)) * step(abs(y), 0.96)); return vec4(vec3(0.8 + 0.2 * smoothstep(0.0, 0.05, abs(cv))), d); } // feather
	if (k == 21) { // scorch / impact decal
		float ray = fbm(vec2(a * 3.2, 1.0) + vec2(cos(a), sin(a)) * 2.0, 5); float d = smoothstep(0.55 + 0.75 * ray - 0.15, 0.1, r); return vec4(vec3(1.0), clamp(d * (0.65 + 0.6 * fbm(p * 6.0, 4)), 0.0, 1.0) * e); }
	if (k == 22) { // radial cracks
		float s = 0.0; for (int i = 0; i < 9; i++) { float an = float(i) * 0.698 + h1(vec2(float(i), 1.0)) * 0.5; float ln = 0.55 + 0.4 * h1(vec2(float(i), 7.0)); float da = a - an; da = da - 6.28318 * floor(da / 6.28318 + 0.5); float o = sin(da) * r + 10.0 * step(1.2, abs(da)); o += (vn(vec2(r * 9.0, float(i) * 5.0)) - 0.5) * 0.11 * smoothstep(0.0, 0.3, r); s = max(s, smoothstep(0.045 * max(0.0, 1.0 - r / ln) + 0.008, 0.0, abs(o)) * step(r, ln)); } return vec4(vec3(1.0), s); }
	if (k == 23) { // rune circle
		float s = smoothstep(0.014, 0.004, abs(r - 0.92)) + smoothstep(0.012, 0.003, abs(r - 0.74)) + smoothstep(0.012, 0.003, abs(r - 0.42));
		float seg = floor(a / 6.28318 * 16.0); vec2 c = vec2((fract(a / 6.28318 * 16.0) - 0.5) * 0.36, r - 0.83); float id = h1(vec2(seg, 5.0));
		s += smoothstep(0.016, 0.004, abs(c.x)) * step(abs(c.y), 0.05); s += smoothstep(0.016, 0.004, abs(c.y - 0.03 + 0.6 * c.x * sign(id - 0.5))) * step(abs(c.x), 0.06); s += smoothstep(0.016, 0.004, abs(c.y + 0.03 * id + abs(c.x) * 0.5)) * step(abs(c.x), 0.05) * step(0.4, id);
		for (int i = 0; i < 2; i++) { float an = float(i) * 1.0472; for (int j = 0; j < 3; j++) { float b = an + float(j) * 2.0944; vec2 d = vec2(cos(b), sin(b)); s += smoothstep(0.010, 0.002, abs(dot(p, d) - 0.37)) * step(r, 0.74); } }
		return vec4(vec3(1.0), clamp(s, 0.0, 1.0)); }
	if (k == 24) { float n = pow(ridge(vec2(p.x * 1.3, p.y * 0.35) + 3.0, 4), 3.0); float m2 = exp(-pow(p.y * 2.6 + 0.8 * (fbm(vec2(p.x * 2.2, 2.0), 3) - 0.5), 2.0) * 3.0); return vec4(vec3(1.0), clamp(m2 * (0.25 + 1.5 * n), 0.0, 1.0) * smoothstep(1.0, 0.7, abs(p.x))); } // wisp
	return vec4(1.0);
}

void fragment() {
	vec4 c = kind < 10 ? ground(kind, UV) : sprite(kind, UV);
	if (kind >= 10) c.a = clamp(c.a, 0.0, 1.0);
	COLOR = c;
}
