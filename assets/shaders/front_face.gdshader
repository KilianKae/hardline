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
vec3 cover(vec2 p, vec4 r) { float a = r.z / r.w; vec2 u = (p - r.xy) / r.zw - 0.5; u *= a > 1.0 ? vec2(1.0, 1.0 / a) : vec2(a, 1.0); return texture(art, u + 0.5 - vec2(0.0, 0.04 * step(1.0, a))).rgb; }

void fragment() {
	vec2 p = UV * px; vec4 o = vec4(0.0);
	vec3 gold = vec3(0.86, 0.57, 0.17); vec3 iron = mix(vec3(0.42, 0.38, 0.36), col.rgb, 0.30);
	vec3 rim = mix(mix(iron, gold, ace), vec3(0.58, 0.42, 0.98), special);
	vec3 trim = mix(gold, vec3(0.78, 0.68, 1.0), special);
	vec4 full = vec4(0.5, 0.5, px - 1.0);
	if (kind == 0) {
		float d = rr(p, full, 11.0); float in_card = aa(d);
		o = over(o, dark.rgb * 0.35, in_card);
		vec4 pr = vec4(6.0, 6.0, px - 12.0); float dp = rr(p, pr, 7.0);
		vec3 parch = mix(vec3(0.70, 0.56, 0.37), vec3(0.90, 0.81, 0.62), fbm(p * 0.07) * 0.9 + 0.25) * (0.90 + 0.16 * vn(p * 1.4));
		parch *= 1.0 - 0.50 * smoothstep(-16.0, 0.0, dp); parch = mix(parch, parch * mix(vec3(1.0), col.rgb * 1.6 + 0.35, 0.35), smoothstep(0.55, 1.0, UV.y));
		o = over(o, parch, aa(dp));
		vec4 ar = vec4(6.0, 6.0, px.x - 12.0, 112.0); float da = rr(p, ar, 7.0);
		vec3 pic = cover(p, ar) * 1.06; pic *= 1.0 - 0.62 * smoothstep(-9.0, 1.0, da); pic *= 1.0 - 0.35 * smoothstep(80.0, 118.0, p.y);
		o = over(o, pic, aa(da));
		o = over(o, metal(p, abs(p.y - 119.0) - 1.6, vec2(0.0, sign(p.y - 119.0)), 1.6, rim), aa(abs(p.y - 119.0) - 1.6) * aa(dp));
		o = over(o, metal(p, d, rrg(p, full, 11.0), 6.6, rim), in_card * (1.0 - aa(d + 6.6)));
		o = over(o, vec3(0.03, 0.02, 0.02), 0.75 * smoothstep(1.1, 0.2, abs(d + 7.0)));
		for (int i = 0; i < 4; i++) { vec2 c = vec2(i % 2 == 0 ? 7.5 : px.x - 7.5, i < 2 ? 7.5 : px.y - 7.5); float dc = length(p - c) - 4.6; o = over(o, metal(p, dc, normalize(p - c + 0.01), 4.6, mix(trim * 0.8, trim, ace)), aa(dc)); float ds = length(p - c) - 1.7; o = over(o, col.rgb * 1.25, aa(ds)); }
		o = plate(o, p, vec4(3.0, 107.0, px.x - 6.0, 23.0), 6.0, 2.2, dark.rgb * mix(0.55, 0.38, ace), mix(trim * 0.85, trim * 1.1, ace));
		if (has_power > 0.5) o = gem(o, p, vec2(21.0, 21.5), 19.5, col.rgb, mix(trim * 0.9, trim * 1.15, ace));
	} else if (kind == 1) {
		float d = rr(p, full, 10.0); float in_card = aa(d); vec4 ar = vec4(4.5, 4.5, px - 9.0); float da = rr(p, ar, 7.0);
		o = over(o, dark.rgb * 0.3, in_card);
		vec3 pic = cover(p, ar) * 1.08; pic *= 1.0 - 0.60 * smoothstep(-8.0, 1.0, da); pic *= 1.0 - 0.80 * smoothstep(px.y - 32.0, px.y - 14.0, p.y);
		o = over(o, pic, aa(da)); o = over(o, metal(p, d, rrg(p, full, 10.0), 5.2, mix(rim, trim, 0.25)), in_card * (1.0 - aa(d + 5.2)));
		o = over(o, vec3(0.02), 0.8 * smoothstep(1.0, 0.2, abs(d + 5.5)));
	} else if (kind == 2) {
		float d = rr(p, full, 11.0); float in_card = aa(d); vec2 c = px * 0.5; vec2 q = p - c; float r = length(q); float a = atan(q.y, q.x);
		vec3 f = dark.rgb * (0.40 + 0.55 * fbm(p * 0.08)); f += col.rgb * 0.16 * step(0.5, fract((p.x + p.y) / 12.0)) * step(0.5, fract((p.x - p.y) / 12.0));
		o = over(o, f, in_card);
		float s = smoothstep(1.4, 0.4, abs(r - 44.0)) + smoothstep(1.2, 0.4, abs(r - 36.0)) + smoothstep(1.6, 0.4, abs(rr(p, vec4(13.0, 13.0, px - 26.0), 8.0)));
		float st = 13.0 + 16.0 * pow(abs(cos(a * 2.0)), 7.0) + 6.0 * pow(abs(sin(a * 2.0)), 9.0); s += aa(r - st);
		o = over(o, gold * (0.7 + 0.6 * max(0.0, -q.y / 60.0 + 0.4)), clamp(s, 0.0, 1.0) * in_card); o = over(o, col.rgb * 1.3, aa(r - 7.0));
		o = over(o, metal(p, d, rrg(p, full, 11.0), 6.6, gold), in_card * (1.0 - aa(d + 6.6)));
	} else {
		o = gem(o, p, px * 0.5 - vec2(0.0, 1.0), px.x * 0.5 - 4.0, col.rgb, gold * 1.1);
	}
	COLOR = o;
}
