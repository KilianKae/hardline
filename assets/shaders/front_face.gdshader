// Paints the metal, parchment and gem parts of Frontline's cards. FrontFaces renders each
// face once into a texture; nothing here runs during play.
shader_type canvas_item;

uniform int kind = 0; // 0 hand card, 1 board token, 2 card back, 3 power gem
uniform vec2 px = vec2(142.0, 196.0);
uniform vec4 col : source_color = vec4(0.8, 0.3, 0.2, 1.0);
uniform vec4 dark : source_color = vec4(0.3, 0.1, 0.05, 1.0);
uniform float ace = 0.0;
uniform float special = 0.0;
uniform float has_power = 1.0;
uniform int sort = 0; // the top right socket: 0 unit (shield), 1 spell (cut gem), 2 weather (hexagon)
uniform vec4 sock : source_color = vec4(0.2, 0.2, 0.2, 1.0);
uniform vec4 seal : source_color = vec4(0.5, 0.1, 0.1, 1.0); // the keyword's ribbon
uniform float ribbon = 0.0; // width of the ribbon, 0 without a keyword
uniform int faction = 0;
uniform sampler2D art : source_color, filter_linear_mipmap;

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { float s = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { s += a * vn(p); p = p * 2.03 + 7.1; a *= 0.5; } return s; }
float rr(vec2 p, vec4 r, float c) { vec2 q = abs(p - r.xy - r.zw * 0.5) - r.zw * 0.5 + c; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - c; }
vec2 rrg(vec2 p, vec4 r, float c) { float e = 0.25; return normalize(vec2(rr(p + vec2(e, 0), r, c) - rr(p - vec2(e, 0), r, c), rr(p + vec2(0, e), r, c) - rr(p - vec2(0, e), r, c)) + 0.0001); }
float aa(float d) { return clamp(0.5 - d / max(fwidth(d), 0.0001), 0.0, 1.0); }
vec4 over(vec4 a, vec3 c, float k) { return vec4(mix(a.rgb, c, k), max(a.a, k)); }
const vec3 L = vec3(-0.50, -0.68, 0.54);
// A rounded metal band of width w whose outer edge is d = 0.
vec3 metal(vec2 p, float d, vec2 g, float w, vec3 tint) {
	float u = clamp((d + w) / w * 2.0 - 1.0, -1.0, 1.0);
	vec3 n = normalize(vec3(g * u * 1.25, 1.0 - 0.45 * abs(u)));
	float l = max(0.0, dot(n, L)); float s = pow(max(0.0, dot(n, normalize(L + vec3(0, 0, 1)))), 18.0);
	float wear = 0.82 + 0.36 * fbm(p * 0.35) * vn(p * vec2(0.6, 3.0));
	return tint * (0.20 + 1.15 * l) * wear + (tint * 0.6 + 0.4) * s * 0.85;
}
vec4 plate(vec4 o, vec2 p, vec4 r, float c, float w, vec3 fill, vec3 rim) {
	float d = rr(p, r, c); o = over(o, vec3(0.0), 0.55 * smoothstep(4.0, -1.0, rr(p - vec2(0.8, 2.0), r, c)));
	vec3 f = fill * (1.22 - 0.55 * (p.y - r.y) / r.w) * (0.88 + 0.24 * fbm(p * 0.5));
	o = over(o, f, aa(d)); float b = aa(d) * (1.0 - aa(d + w)); return over(o, metal(p, d, rrg(p, r, c), w, rim), b);
}
vec4 gem(vec4 o, vec2 p, vec2 c, float r, vec3 tint, vec3 rim) {
	vec2 q = p - c; float d = length(q) - r; float a = atan(q.y, q.x);
	o = over(o, vec3(0.0), 0.6 * smoothstep(r * 0.35, -1.0, length(q - vec2(0.8, 2.4)) - r));
	o = over(o, metal(p, d, normalize(q + 0.001), r * 0.24, rim), aa(d));
	float rg = r * 0.79; float dg = length(q) - rg; float k = floor(a / 0.7854 + 0.5) * 0.7854;
	vec3 n = normalize(vec3(cos(k), sin(k), 0.0) * smoothstep(rg * 0.45, rg * 0.62, length(q)) * 0.9 + vec3(q / rg * 0.25, 0.9));
	float l = max(0.0, dot(n, L)); vec3 g = tint * (0.30 + 0.95 * l) + tint * 0.35 * smoothstep(-rg, rg, q.y) + 0.35 * pow(l, 9.0);
	g += 0.32 * smoothstep(rg * 0.42, 0.0, length((q - vec2(-rg * 0.28, -rg * 0.62)) * vec2(0.6, 1.4)));
	return over(o, mix(g, g * 0.72, smoothstep(rg * 0.6, 0.0, length(q))), aa(dg));
}
// The outline of a type socket around the origin.
float sock_d(vec2 q, float r, int s) {
	vec2 a = abs(q);
	if (s == 1) return (a.x + a.y) * 0.7071 - r * 0.76;
	if (s == 2) return max(a.x * 0.866 + a.y * 0.5, a.y) - r * 0.90;
	float side = q.y < -0.2 * r ? a.x - 0.88 * r : length(vec2(a.x + 0.62 * r, q.y + 0.2 * r)) - 1.50 * r;
	return max(side, -q.y - r * (0.96 - 0.12 * abs(sin(a.x / r * 3.4))));
}
vec4 socket(vec4 o, vec2 p, vec2 c, float r, int s, vec3 tint, vec3 rim) {
	vec2 q = p - c; float d = sock_d(q, r, s); float e = 0.3; float w = r * 0.19;
	vec2 g = normalize(vec2(sock_d(q + vec2(e, 0), r, s) - sock_d(q - vec2(e, 0), r, s), sock_d(q + vec2(0, e), r, s) - sock_d(q - vec2(0, e), r, s)) + 0.0001);
	o = over(o, vec3(0.0), 0.65 * smoothstep(5.0, -1.0, sock_d(q - vec2(0.6, 2.2), r, s)));
	if (s == 2) for (int i = 0; i < 6; i++) { float k = float(i) * 1.0472; vec2 v = q - vec2(cos(k), sin(k)) * r * 1.00; float ds = length(v) - 2.4; o = over(o, metal(p, ds, normalize(v + 0.01), 2.5, rim * 1.1), aa(ds)); }
	o = over(o, metal(p, d, g, w, rim), aa(d));
	float di = d + w; float edge = smoothstep(-r * 0.27, -r * 0.20, di);
	vec3 n = normalize(vec3(g * edge * 0.95 + q / r * 0.28, 0.9)); float l = max(0.0, dot(n, L));
	vec3 f = tint * (0.28 + 1.05 * l) + 0.30 * pow(l, 9.0) * edge;
	f *= mix(0.62, 1.0, edge); f += tint * 0.30 * smoothstep(0.2 * r, r, q.y);
	o = over(o, f, aa(di));
	return over(o, vec3(0.02, 0.01, 0.01), 0.8 * smoothstep(1.0, 0.1, abs(di)));
}
// A small cut stone, for rare cards.
vec4 stone(vec4 o, vec2 p, vec2 c, vec2 r, vec3 tint, vec3 rim) {
	vec2 q = (p - c) / r; float d = (abs(q.x) + abs(q.y) - 1.0) * min(r.x, r.y) * 0.75;
	o = over(o, vec3(0.0), 0.6 * smoothstep(3.0, -1.0, d)); o = over(o, metal(p, d, normalize(sign(q + 0.0001) + 0.001), 1.7, rim), aa(d));
	float l = 0.55 + 0.35 * step(q.y, 0.0) + 0.25 * step(q.x, 0.0);
	return over(o, tint * l + 0.5 * smoothstep(0.35, 0.0, length(q - vec2(-0.2, -0.25))), aa(d + 1.7));
}
// Scrollwork growing out of a corner; q counts inwards from it.
float curl(vec2 q) {
	if (q.y > q.x) q = q.yx;
	float s = smoothstep(1.0, 0.3, abs(length(q - vec2(11.0, 5.6)) - 4.4)) * step(-0.3, max(q.x - 11.0, 4.8 - q.y));
	s = max(s, smoothstep(0.9, 0.3, abs(length(q - vec2(20.5, 3.8)) - 2.8)) * step(-0.2, max(q.x - 20.5, 3.4 - q.y)));
	s = max(s, smoothstep(0.9, 0.3, abs(q.y - 1.1)) * step(q.x, 30.0) * step(2.0, q.x));
	return max(s, aa(length(q - vec2(11.0, 5.6)) - 1.3));
}
vec3 cover(vec2 p, vec4 r) { float a = r.z / r.w; vec2 u = (p - r.xy) / r.zw - 0.5; u *= a > 1.0 ? vec2(1.0, 1.0 / a) : vec2(a, 1.0); return texture(art, u + 0.5 - vec2(0.0, 0.04 * step(1.0, a))).rgb; }

void fragment() {
	vec2 p = UV * px; vec4 o = vec4(0.0);
	vec3 gold = vec3(0.86, 0.57, 0.17); vec3 iron = mix(vec3(0.42, 0.38, 0.36), col.rgb, 0.30);
	vec3 rim = mix(mix(iron, gold, ace), vec3(0.58, 0.42, 0.98), special);
	vec3 trim = mix(gold, vec3(0.78, 0.68, 1.0), special);
	float rare = max(ace, special);
	// Rare cards wear a braided frame.
	float along = abs(p.x - px.x * 0.5) / px.x > abs(p.y - px.y * 0.5) / px.y ? p.y - p.x : p.x - p.y;
	rim *= 1.0 + rare * 0.20 * sin(along * 1.25);
	vec4 full = vec4(0.5, 0.5, px - 1.0);
	if (kind == 0) {
		float d = rr(p, full, 11.0); float in_card = aa(d);
		o = over(o, dark.rgb * 0.35, in_card);
		vec4 pr = vec4(6.0, 6.0, px - 12.0); float dp = rr(p, pr, 7.0);
		vec3 parch = mix(vec3(0.70, 0.56, 0.37), vec3(0.90, 0.81, 0.62), fbm(p * 0.07) * 0.9 + 0.25) * (0.90 + 0.16 * vn(p * 1.4));
		parch *= 1.0 - 0.50 * smoothstep(-16.0, 0.0, dp); parch = mix(parch, parch * mix(vec3(1.0), col.rgb * 1.6 + 0.35, 0.35), smoothstep(0.55, 1.0, UV.y));
		o = over(o, parch, aa(dp));
		vec4 ar = vec4(6.0, 6.0, px.x - 12.0, 112.0); float da = rr(p, ar, 7.0);
		vec3 pic = cover(p, ar) * 1.06; pic *= 1.0 - 0.62 * smoothstep(-9.0, 1.0, da); pic *= 1.0 - 0.35 * smoothstep(76.0, 112.0, p.y);
		o = over(o, pic, aa(da));
		o = over(o, metal(p, abs(p.y - 115.0) - 1.6, vec2(0.0, sign(p.y - 115.0)), 1.6, rim), aa(abs(p.y - 115.0) - 1.6) * aa(dp));
		o = over(o, metal(p, d, rrg(p, full, 11.0), 6.6, rim), in_card * (1.0 - aa(d + 6.6)));
		o = over(o, vec3(0.03, 0.02, 0.02), 0.75 * smoothstep(1.1, 0.2, abs(d + 7.0)));
		if (rare > 0.5) {
			float m = min(p.x, px.x - p.x) - 7.5; vec3 fil = trim * (0.75 + 0.5 * vn(p * 0.4));
			float pic_c = curl(vec2(m, 102.5 - p.y)) * step(p.y, 103.0);
			o = over(o, vec3(0.03, 0.02, 0.03), 0.7 * max(curl(vec2(m, 101.5 - p.y)) * step(p.y, 103.0), 0.0));
			o = over(o, fil, pic_c);
			o = over(o, trim, 0.9 * smoothstep(1.0, 0.3, abs(d + 8.3)));
		}
		for (int i = 0; i < 4; i++) { vec2 c = vec2(i % 2 == 0 ? 7.5 : px.x - 7.5, i < 2 ? 7.5 : px.y - 7.5); float dc = length(p - c) - 4.6; o = over(o, metal(p, dc, normalize(p - c + 0.01), 4.6, mix(trim * 0.8, trim, ace)), aa(dc)); float ds = length(p - c) - 1.7; o = over(o, col.rgb * 1.25, aa(ds)); }
		o = plate(o, p, vec4(3.0, 103.0, px.x - 6.0, 23.0), 6.0, 2.2, dark.rgb * mix(0.55, 0.38, ace), mix(trim * 0.85, trim * 1.1, rare));
		if (rare > 0.5) o = stone(o, p, vec2(px.x * 0.5, 103.5), vec2(9.0, 6.0), mix(vec3(0.95, 0.18, 0.10), vec3(0.62, 0.30, 1.0), special), trim * 1.1);
		if (ribbon > 0.0) {
			vec2 q = p - vec2(px.x * 0.5, 136.0); float half_w = ribbon * 0.5;
			// Swallow-tailed ends, a fold of light along the top and a stitched edge.
			float dr = max(abs(q.x) - half_w - 1.0 + (6.0 - abs(q.y)) * 0.75, abs(q.y) - 7.6);
			float ds = max(abs(q.x - 0.6) - half_w - 1.0 + (6.0 - abs(q.y - 1.6)) * 0.75, abs(q.y - 1.6) - 7.6);
			o = over(o, vec3(0.08, 0.04, 0.02), 0.55 * smoothstep(2.0, -1.5, ds));
			vec3 cloth = seal.rgb * (1.12 - 0.05 * q.y) * (0.90 + 0.2 * vn(p * vec2(0.5, 2.2)));
			o = over(o, cloth * 0.42, aa(dr)); o = over(o, cloth, aa(dr + 0.9));
			o = over(o, cloth * 1.5 + 0.10, 0.6 * smoothstep(0.7, 0.2, abs(abs(q.y) - 6.2)) * aa(dr + 1.2));
			// The wax seal that carries its icon.
			vec2 w = q + vec2(half_w - 6.0, 0.0); float a = atan(w.y, w.x); float rs = 10.2 + 0.4 * sin(a * 5.0 + 1.0) + 0.25 * sin(a * 9.0);
			float dw = length(w) - rs; vec2 g = normalize(w + 0.001);
			o = over(o, vec3(0.08, 0.04, 0.02), 0.6 * smoothstep(2.0, -1.5, length(w - vec2(0.6, 1.5)) - rs));
			vec3 n = normalize(vec3(g * (smoothstep(-1.8, 0.0, dw) - 0.9 * smoothstep(-3.6, -2.7, dw) * step(dw, -1.8)), 0.9));
			float l = max(0.0, dot(n, L)); o = over(o, seal.rgb * (0.30 + 1.05 * l) * mix(0.72, 1.0, smoothstep(-3.2, -1.6, dw)) + 0.30 * pow(l, 10.0) * smoothstep(-3.6, -1.8, dw), aa(dw));
		}
		o = socket(o, p, vec2(px.x - 21.5, 21.5), 19.0, sort, sock.rgb, mix(trim * 0.9, trim * 1.15, rare));
		if (has_power > 0.5) o = gem(o, p, vec2(21.0, 21.5), 19.5, col.rgb, mix(trim * 0.9, trim * 1.15, ace));
	} else if (kind == 1) {
		float d = rr(p, full, 10.0); float in_card = aa(d); vec4 ar = vec4(4.5, 4.5, px - 9.0); float da = rr(p, ar, 7.0);
		o = over(o, dark.rgb * 0.3, in_card);
		vec3 pic = cover(p, ar) * 1.08; pic *= 1.0 - 0.60 * smoothstep(-8.0, 1.0, da); pic *= 1.0 - 0.80 * smoothstep(px.y - 32.0, px.y - 14.0, p.y);
		// Common units stand in dark iron, rare ones in a wider, brighter frame with studs and a stone.
		float w = mix(4.8, 6.4, rare);
		o = over(o, pic, aa(da)); o = over(o, trim * 0.13, rare * 0.80 * smoothstep(px.y - 25.0, px.y - 12.0, p.y) * aa(da));
		o = over(o, metal(p, d, rrg(p, full, 10.0), w, mix(rim * 0.82, rim * 1.22, rare)), in_card * (1.0 - aa(d + w)));
		o = over(o, vec3(0.02), 0.85 * smoothstep(1.2, 0.3, abs(d + w + 0.4)));
		o = over(o, vec3(0.02), 0.75 * smoothstep(1.3, 0.2, abs(d + 0.3)) * in_card);
		if (rare > 0.5) {
			o = over(o, trim * 1.15, 0.95 * smoothstep(0.95, 0.35, abs(d + w + 1.7)));
			for (int i = 1; i < 4; i++) { vec2 c = vec2(i % 2 == 0 ? 7.0 : px.x - 7.0, i < 2 ? 7.0 : px.y - 7.0); float dc = length(p - c) - 5.0; o = over(o, vec3(0.02), 0.7 * smoothstep(1.4, 0.0, dc)); o = over(o, metal(p, dc, normalize(p - c + 0.01), 5.0, trim * 1.1), aa(dc)); }
			o = stone(o, p, vec2(px.x * 0.5, 6.6), vec2(10.5, 6.4), mix(vec3(0.95, 0.18, 0.10), vec3(0.62, 0.30, 1.0), special), trim * 1.15);
		}
	} else if (kind == 2) {
		float d = rr(p, full, 11.0); float in_card = aa(d); vec2 c = px * 0.5; vec2 q = p - c; float r = length(q); float a = atan(q.y, q.x);
		vec3 f = dark.rgb * (0.40 + 0.55 * fbm(p * 0.08)); f += col.rgb * 0.16 * step(0.5, fract((p.x + p.y) / 12.0)) * step(0.5, fract((p.x - p.y) / 12.0));
		o = over(o, f, in_card);
		o = over(o, dark.rgb * 0.22, aa(r - 47.0) * 0.85); o = over(o, col.rgb * 0.75, 0.55 * smoothstep(40.0, 4.0, r));
		// The ring around the crest is the faction's own: rays, ripples, leaves or star points.
		float s = smoothstep(1.7, 0.5, abs(rr(p, vec4(12.5, 12.5, px - 25.0), 8.0))) + smoothstep(1.5, 0.4, abs(r - 47.0));
		float bend = 0.0;
		if (faction == 0) { float k = fract(a / TAU * 16.0) - 0.5; s += aa(max(abs(k) * r * 0.785 - (45.0 - r) * 0.42, 33.0 - r)); }
		else if (faction == 1) { for (int i = 0; i < 3; i++) { bend = 1.7 * sin(a * 12.0 + float(i) * 2.1); s += smoothstep(1.3, 0.3, abs(r - 33.5 - float(i) * 4.6 - bend)); } }
		else if (faction == 2) { float k = (fract(a / TAU * 14.0) - 0.5) * r * 0.449; float t = clamp((r - 33.0) / 12.0, 0.0, 1.0); float wd = 4.6 * sin(pow(t, 0.8) * PI); s += aa(abs(k - 2.5 * (t - 0.5)) - wd) * step(0.01, t) * (1.0 - 0.75 * smoothstep(1.0, 0.3, abs(k - 2.5 * (t - 0.5)))) + smoothstep(1.3, 0.3, abs(r - 32.5)); }
		else { for (int i = 0; i < 2; i++) { float seg = TAU / 8.0; float b = mod(a + float(i) * seg * 0.5, seg) - seg * 0.5; float dq = r * cos(b) + abs(r * sin(b)) * 1.55 - 46.0; s += (i == 0 ? 1.0 : 0.55) * smoothstep(1.5, 0.4, abs(dq)); } }
		// The same crest, small, in the four corners.
		vec2 cq = abs(q) - vec2(47.0, 74.0); s += aa(abs(cq.x) + abs(cq.y) - 5.0) - aa(abs(cq.x) + abs(cq.y) - 2.0);
		o = over(o, gold * (0.75 + 0.6 * max(0.0, -q.y / 60.0 + 0.4)), clamp(s, 0.0, 1.0) * in_card);
		o = over(o, metal(p, d, rrg(p, full, 11.0), 6.6, gold), in_card * (1.0 - aa(d + 6.6)));
	} else {
		o = gem(o, p, px * 0.5 - vec2(0.0, 1.0), px.x * 0.5 - 4.0, col.rgb, gold * 1.1);
	}
	COLOR = o;
}
