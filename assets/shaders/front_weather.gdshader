// Weather on one Frontline lane. Drawn twice: on the ground behind the units, and as a
// thin veil in front of them.
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

uniform int kind = 0;    // FrontCards.Hex: 1 wildfire, 2 blizzard, 3 bloom, 4 sanctuary
uniform float amount = 0.0;
uniform float front = 0.0;
uniform vec2 px = vec2(900.0, 150.0);
uniform float pad = 26.0;

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { return 0.52 * vn(p) + 0.27 * vn(p * 2.1 + 3.0) + 0.14 * vn(p * 4.3 + 7.0) + 0.07 * vn(p * 8.7); }
float rr(vec2 p, float c) { vec2 q = abs(p - px * 0.5) - px * 0.5 + pad + c; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - c; }

void fragment() {
	vec2 p = UV * px; float d = rr(p, 13.0); float ins = smoothstep(1.0, -3.0, d); float t = TIME; vec4 o = vec4(0.0);
	float y = (p.y - pad) / (px.y - 2.0 * pad); // 0 top of the lane, 1 bottom
	float sweep = smoothstep(0.0, 0.25, amount * 1.25 - abs(UV.x - 0.5) * 2.0 * 0.999 + 0.0);
	if (kind == 1) {
		float base = 1.02 - y; vec2 f = vec2(p.x * 0.022, p.y * 0.017 + t * 1.55); float n = fbm(f + vec2(fbm(f * 1.4 + 5.0), 0.0) * 0.9);
		float hi = mix(0.80, 0.20, front) * (0.55 + 0.75 * vn(vec2(p.x * 0.011, t * 0.5)));
		float k = smoothstep(0.0, 0.34, n * 1.25 - base / hi * 0.80 + 0.06) * smoothstep(-0.32, 0.05, 1.12 - y) * smoothstep(-0.25, 0.10, y + 0.18);
		k *= smoothstep(6.0, -14.0, abs(p.x - px.x * 0.5) - px.x * 0.5 + pad + 4.0) * smoothstep(0.0, 0.05, 1.10 - y);
		vec3 c = mix(vec3(0.70, 0.05, 0.01), vec3(1.30, 0.28, 0.03), smoothstep(0.10, 0.62, k)); c = mix(c, vec3(1.75, 0.66, 0.10), smoothstep(0.86, 1.10, k)); c *= 0.22 + 1.45 * smoothstep(0.22, 0.80, fbm(f * vec2(2.4, 1.5) + vec2(9.0, t * 0.5)));
		float a = k * mix(0.55, 0.24, front); // in front of the units only a thin lick: their names stay readable
	 o = vec4(c * a, a * 0.50);
		if (front < 0.5) { float s = ins * (0.55 + 0.3 * fbm(p * 0.03)); o += vec4(vec3(0.40, 0.07, 0.01) * s * (0.6 + 0.4 * y), s * 0.42) * (1.0 - o.a); }
	} else if (kind == 2) {
		if (front < 0.5) {
			float n = fbm(p * 0.028) * 0.65 + 0.35 * fbm(p * 0.09); float edge = smoothstep(-46.0, 0.0, d); float ice = smoothstep(0.36, 0.72, n * 0.75 + edge * 0.45) * ins;
			vec2 q = p * 0.11; float vein = pow(1.0 - abs(vn(q + 2.0 * fbm(q * 0.6)) * 2.0 - 1.0), 7.0);
			vec3 c = mix(vec3(0.05, 0.16, 0.30), vec3(0.34, 0.56, 0.78), ice) + vein * vec3(0.25, 0.5, 0.75) * 0.7; float a = ins * mix(0.50, 0.66, ice); o = vec4(c * a, a);
			float spark = step(0.992, h1(floor(p * 0.35))) * pow(0.5 + 0.5 * sin(t * 2.2 + 50.0 * h1(floor(p * 0.35) + 2.0)), 10.0); o.rgb += ins * spark * vec3(1.4, 1.9, 2.4);
		} else {
			float mist = smoothstep(0.42, 0.85, fbm(vec2(p.x * 0.010 - t * 0.55, p.y * 0.024 + t * 0.06))) * 0.20 * ins; o = vec4(vec3(0.62, 0.80, 0.98) * mist, mist);
			for (int i = 0; i < 3; i++) { float z = 1.0 + float(i) * 0.55; vec2 q = (p + vec2(-t * 210.0 / z, 0.0)) * z * 0.034; q.y = p.y * z * 0.034 - t * 1.9 - p.x * 0.004; q.x += 0.25 * sin(t * 1.3 + q.y); vec2 id = floor(q); vec2 f = fract(q) - 0.5 - (vec2(h1(id), h1(id + 9.0)) - 0.5) * 0.7;
				float s = smoothstep(0.11, 0.02, length(f * vec2(0.55, 1.0) + vec2(0.0, f.x * 0.25))) * step(0.66, h1(id + 4.0)) * smoothstep(6.0, -8.0, d) * 0.95 / sqrt(z); o += vec4(vec3(1.05, 1.18, 1.3) * s, s) * (1.0 - o.a); }
		}
	} else if (kind == 3) {
		if (front < 0.5) {
			float g = fbm(p * 0.02 + vec2(0.0, t * 0.05)); float a = ins * (0.40 + 0.22 * smoothstep(-40.0, 0.0, d)); o = vec4(mix(vec3(0.02, 0.10, 0.03), vec3(0.08, 0.34, 0.08), g) * a, a);
			for (int i = 0; i < 2; i++) { float yb = i == 0 ? 0.10 : 0.92; float w = yb + 0.055 * sin(p.x * 0.035 + float(i) * 2.0) + 0.03 * sin(p.x * 0.011 + t * 0.3); float v = smoothstep(0.030, 0.012, abs(y - w)); o = mix(o, vec4(vec3(0.10, 0.30, 0.07) * (0.8 + 0.8 * step(y, w)), 1.0), v * ins);
				vec2 q = vec2(p.x / 27.0 + float(i) * 0.5, 0.0); float id = floor(q.x); vec2 f = vec2((fract(q.x) - 0.5) * 27.0, (y - yb - 0.055 * sin((id - float(i) * 0.5 + 0.5) * 27.0 * 0.035 + float(i) * 2.0)) * (px.y - 2.0 * pad) + 9.0 * (h1(vec2(id, 3.0)) - 0.5));
				float an = atan(f.y, f.x) + h1(vec2(id, 1.0)) * 6.0 + 0.1 * sin(t + id); float r = length(f); float R = (4.0 + 4.0 * h1(vec2(id, 7.0))) * smoothstep(h1(vec2(id, 5.0)) * 0.6, 1.0, amount); float pet = R * (0.62 + 0.38 * abs(cos(an * 2.5))); float fl = smoothstep(pet, pet - 1.2, r) * step(0.25, h1(vec2(id, 11.0)));
				vec3 fc = mix(vec3(1.0, 0.62, 0.80), vec3(1.0, 0.90, 0.55), step(0.6, h1(vec2(id, 13.0)))); o = mix(o, vec4(mix(fc, vec3(1.6, 1.1, 0.2), smoothstep(R * 0.32, R * 0.2, r)), 1.0), fl * ins); }
			o.rgb += ins * vec3(0.10, 0.45, 0.10) * pow(fbm(vec2(p.x * 0.012 - t * 0.10, p.y * 0.02)), 3.0);
		} else for (int i = 0; i < 2; i++) { float z = 1.0 + float(i) * 0.6; vec2 q = (p + vec2(t * 9.0 / z, t * 17.0 / z)) * z * 0.024; q.x += 0.4 * sin(t * 0.8 + p.y * 0.03); vec2 id = floor(q); vec2 f = fract(q) - 0.5 - (vec2(h1(id), h1(id + 9.0)) - 0.5) * 0.7; float s = smoothstep(0.085, 0.0, length(f)) * step(0.45, h1(id + 4.0)) * smoothstep(8.0, -10.0, d) * (0.5 + 0.5 * sin(t * 2.0 + h1(id) * 30.0)); o.rgb += s * vec3(0.8, 2.0, 0.55); }
	} else if (kind == 4) {
		if (front < 0.5) {
			float a = ins * 0.34; o = vec4(vec3(0.42, 0.29, 0.10) * a, a); vec2 q = vec2(mod(p.x, 92.0) - 46.0, p.y - px.y * 0.5) ; float r = length(q); float an = atan(q.y, q.x) + t * 0.15;
			float s = smoothstep(1.4, 0.3, abs(r - 36.0)) + smoothstep(1.2, 0.3, abs(r - 28.0 - 4.0 * cos(an * 8.0))) + smoothstep(1.0, 0.2, abs(r - 13.0)); o.rgb += ins * s * vec3(1.15, 0.72, 0.20) * (0.35 + 0.35 * sin(t * 1.6 + floor(p.x / 92.0) * 0.8));
			o.rgb += ins * vec3(0.9, 0.62, 0.2) * smoothstep(-26.0, 0.0, d) * 0.30;
		} else {
			float x = p.x + (y - 0.5) * 46.0; float ray = pow(fbm(vec2(x * 0.024 + t * 0.07, t * 0.11)), 3.2) * 2.6; o.rgb = vec3(1.25, 0.92, 0.42) * ray * smoothstep(1.05, -0.10, y) * smoothstep(4.0, -12.0, abs(p.x - px.x * 0.5) - px.x * 0.5 + pad + 6.0) * smoothstep(-0.25, -0.05, y) * 0.62;
			vec2 q = (p + vec2(0.0, t * 15.0)) * 0.026; vec2 id = floor(q); vec2 f = fract(q) - 0.5 - (vec2(h1(id), h1(id + 9.0)) - 0.5) * 0.7; o.rgb += smoothstep(0.07, 0.0, length(f)) * step(0.5, h1(id)) * ins * (0.5 + 0.5 * sin(t * 2.4 + h1(id) * 30.0)) * vec3(2.2, 1.6, 0.6);
		}
	}
	COLOR = o * clamp(sweep, 0.0, 1.0);
}
