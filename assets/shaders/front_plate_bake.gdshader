// Paints the forged plates, rims and medals of Frontline's menus. tools/gen_frontline_plates.gd
// saves each one as a texture; nothing here runs during play.
shader_type canvas_item;
render_mode blend_disabled, unshaded;

uniform int kind = 0; // 0 leather plate, 1 iron rim, 2 gold rim, 3 halo, 4 medal ring, 5 medal enamel, 6 gold rim with studs
uniform vec2 px = vec2(320.0, 96.0); // in drawing units, with the empty edge
const float PAD = 12.0;
const float C = 8.0;

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { float s = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { s += a * vn(p); p = p * 2.03 + 7.1; a *= 0.5; } return s; }
float rr(vec2 p, vec4 r, float c) { vec2 q = abs(p - r.xy - r.zw * 0.5) - r.zw * 0.5 + c; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - c; }
vec2 rrg(vec2 p, vec4 r, float c) { float e = 0.25; return normalize(vec2(rr(p + vec2(e, 0), r, c) - rr(p - vec2(e, 0), r, c), rr(p + vec2(0, e), r, c) - rr(p - vec2(0, e), r, c)) + 0.0001); }
float aa(float d) { return clamp(0.5 - d * 2.0, 0.0, 1.0); }
vec4 over(vec4 a, vec3 c, float k) { float o = k + a.a * (1.0 - k); return vec4(o > 0.0 ? (c * k + a.rgb * a.a * (1.0 - k)) / o : vec3(0.0), o); }
const vec3 L = vec3(-0.50, -0.68, 0.54);
// A rounded metal band of width w whose outer edge is d = 0.
vec3 metal(vec2 p, float d, vec2 g, float w, vec3 tint) {
	float u = clamp((d + w) / w * 2.0 - 1.0, -1.0, 1.0);
	vec3 n = normalize(vec3(g * u * 1.25, 1.0 - 0.45 * abs(u)));
	float l = max(0.0, dot(n, L)); float s = pow(max(0.0, dot(n, normalize(L + vec3(0, 0, 1)))), 18.0);
	float wear = 0.82 + 0.36 * fbm(p * 0.35) * vn(p * vec2(0.6, 3.0));
	return tint * (0.20 + 1.15 * l) * wear + (tint * 0.6 + 0.4) * s * 0.85;
}

void fragment() {
	vec2 p = UV * px;
	vec4 o = vec4(0.0);
	vec4 r = vec4(vec2(PAD), px - 2.0 * PAD);
	float d = rr(p, r, C);
	vec3 gold = vec3(0.95, 0.66, 0.22);
	if (kind == 0) {
		o = over(o, vec3(0.0), 0.62 * smoothstep(8.0, -3.0, rr(p - vec2(0.0, 3.5), r, C)));
		float v = clamp((p.y - r.y) / r.w, 0.0, 1.0);
		float hide = 0.86 + 0.30 * fbm(p * vec2(0.13, 0.16)) * vn(p * 0.9) + 0.10 * (vn(p * 0.055) - 0.5);
		float f = mix(1.0, 0.60, v) * hide;
		f *= mix(0.42, 1.0, smoothstep(0.0, 11.0, -d - 2.5));
		f += 0.10 * smoothstep(1.3, 0.0, abs(d + 4.4)) * smoothstep(0.3, -0.9, rrg(p, r, C).y);
		o = over(o, vec3(f), aa(d));
	} else if (kind == 1 || kind == 2 || kind == 6) {
		float w = kind == 1 ? 2.4 : 3.2;
		vec3 tint = kind == 1 ? vec3(0.78) : gold;
		o = over(o, vec3(0.02, 0.01, 0.01), 0.85 * smoothstep(1.5, 0.3, d) * (1.0 - smoothstep(-w - 0.4, -w - 1.8, d)));
		o = over(o, metal(p, d, rrg(p, r, C), w, tint), aa(d) * (1.0 - aa(d + w)));
		if (kind == 6) {
			// A fine inlay inside the band, and a stud in each corner.
			o = over(o, gold * 0.75, 0.55 * smoothstep(0.75, 0.15, abs(d + 6.4)));
			vec2 q = abs(p - px * 0.5) - (r.zw * 0.5 - 5.2);
			vec2 g = q * sign(p - px * 0.5);
			float s = length(q) - 3.9;
			o = over(o, vec3(0.02, 0.01, 0.01), 0.8 * smoothstep(1.4, 0.0, s));
			o = over(o, metal(p, s, normalize(g + 0.001), 3.9, gold * 1.08), aa(s));
		}
	} else if (kind == 3) {
		float out_d = max(d, 0.0);
		o = vec4(1.0, 1.0, 1.0, (0.75 * exp(-out_d * 0.42) * smoothstep(PAD, PAD - 5.0, out_d)) * smoothstep(-4.0, -0.5, d));
	} else {
		vec2 q = p - px * 0.5;
		float R = px.x * 0.5 - 6.0; // the last units hold the shadow
		float l = length(q);
		if (kind == 4) {
			float w = R * 0.17;
			float e = l - R;
			o = over(o, vec3(0.0), 0.6 * smoothstep(5.0, -2.0, length(q - vec2(0.6, 2.6)) - R) * smoothstep(R - w - 2.5, R - w, l));
			o = over(o, metal(p, e, normalize(q + 0.001), w, gold), aa(e) * (1.0 - aa(e + w)));
			o = over(o, vec3(0.02, 0.01, 0.01), 0.85 * smoothstep(1.5, 0.2, abs(e + w + 0.6)));
			// Notches, so the ring looks struck and not drawn.
			float a = atan(q.y, q.x) / 6.28318 * 24.0;
			o.rgb *= 1.0 - 0.45 * smoothstep(0.16, 0.05, abs(fract(a) - 0.5)) * smoothstep(1.2, 0.2, abs(e + w * 0.5) - w * 0.16);
		} else {
			float ri = R * 0.90;
			float f = mix(1.05, 0.50, smoothstep(-ri, ri, q.y)) * (0.92 + 0.16 * fbm(p * 0.2));
			f *= mix(0.35, 1.0, smoothstep(0.0, R * 0.30, ri - l));
			f += 0.16 * smoothstep(ri * 0.75, 0.0, length((q - vec2(-ri * 0.2, -ri * 0.55)) * vec2(0.8, 1.7)));
			o = over(o, vec3(f), aa(l - ri));
		}
	}
	COLOR = o;
}
