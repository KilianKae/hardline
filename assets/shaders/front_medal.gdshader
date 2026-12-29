// Offline bake of Frontline's table metal (tools/gen_frontline_hud.gd): score medals,
// crown sockets, lane plaques, panels, buttons. Never used while playing.
// Shapes are distances in table units; heights become normals, lit from the top left.
shader_type canvas_item;
render_mode blend_disabled, unshaded;

uniform int kind = 0;
uniform vec2 px = vec2(256.0);
uniform float k = 3.0;          // pixels per table unit
uniform vec3 lo = vec3(0.12);
uniform vec3 mid = vec3(0.62);
uniform vec3 hi = vec3(1.0);

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { return 0.5 * vn(p) + 0.28 * vn(p * 2.3 + 3.0) + 0.22 * vn(p * 5.1 + 7.0); }
float box(vec2 p, vec2 h, float r) { vec2 q = abs(p) - h + r; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r; }
float cov(float d) { return clamp(0.5 - d * k, 0.0, 1.0); }
float dome(float d, float r) { return sqrt(max(0.0, 1.0 - d * d / (r * r))) * r; }
float bevel(float d, float w) { float t = clamp(-d / w, 0.0, 1.0); return w * (1.0 - (1.0 - t) * (1.0 - t)) * 0.8; }
vec4 over(vec4 a, vec3 c, float m) { float o = m + a.a * (1.0 - m); return o < 0.0001 ? vec4(c, 0.0) : vec4((c * m + a.rgb * a.a * (1.0 - m)) / o, o); }

// --- The outline of the metal: negative inside. ---
float clasp(vec2 p) { vec2 q = abs(p); vec2 u = vec2(q.x + q.y, q.x - q.y) * 0.70711; return box(u - vec2(49.0, 0.0), vec2(6.2, 7.0), 2.2); }
float frame(vec2 p, vec2 h, float r, float w) { float d = box(p, h, r); return max(d, -(d + w)); }
float tag(vec2 p) { return min(box(p - vec2(0.0, 6.5), vec2(28.0, 44.0), 8.0), length(p - vec2(0.0, -35.0)) - 15.5); }

float shape(vec2 p) {
	float r = length(p);
	if (kind == 0) return min(abs(r - 48.4) - 4.8, clasp(p));
	if (kind == 3 || kind == 4) return abs(r - 10.2) - 1.6;
	if (kind == 5) {
		float t = tag(p); float hole = t + 3.4;
		hole = max(hole, -(abs(p.y - 32.0) - 0.9));                       // the bar over the name
		hole = max(hole, -(abs(length(p - vec2(0.0, -35.0)) - 13.7) - 1.8)); // the ring round the mark
		return max(t, -hole);
	}
	if (kind == 8) return frame(p, px / k * 0.5 - 10.0, 10.0, 3.0);
	if (kind == 10) return frame(p, px / k * 0.5 - 8.0, 6.5, 2.1);
	if (kind == 12) return frame(p, px / k * 0.5 - 10.0, 11.0, 4.6);
	if (kind == 13) return abs(r - 19.4) - 2.0;
	if (kind == 14) return abs(r - 6.4) - 1.5;
	if (kind == 16) return abs(r - 8.2) - 1.7;
	return 1.0;
}

float height(vec2 p) {
	float r = length(p); float a = atan(p.y, p.x); float d = shape(p);
	if (kind == 0) {
		float h = dome(r - 49.4, 4.0) * 0.9;
		h -= 0.9 * smoothstep(0.7, 0.0, abs(r - 50.6));
		float bead = length(vec2((fract(a / TAU * 84.0) - 0.5) * TAU * 45.2 / 84.0, r - 45.2));
		h = max(h * smoothstep(46.0, 47.0, r), dome(bead, 1.55) * 1.2);
		float c = clasp(p);
		if (c < 0.0) {
			vec2 q = abs(p); vec2 u = vec2(q.x + q.y, q.x - q.y) * 0.70711 - vec2(49.0, 0.0);
			h = 2.0 + bevel(c, 1.8) * 1.5 - 0.8 * smoothstep(0.5, 0.0, abs(c + 2.7)) + dome(length(u), 2.3) * 0.9;
		}
		return h;
	}
	if (kind == 5) return bevel(d, 1.7) * 1.4;
	if (kind == 12) { float o = box(p, px / k * 0.5 - 10.0, 11.0); return bevel(d, 1.8) * 1.4 - 0.7 * smoothstep(0.55, 0.0, abs(o + 2.5)); }
	return bevel(d, 1.5) * 1.4;
}

vec3 metal(vec2 p) {
	float e = 0.4;
	vec3 n = normalize(vec3(height(p - vec2(e, 0.0)) - height(p + vec2(e, 0.0)), height(p - vec2(0.0, e)) - height(p + vec2(0.0, e)), 2.0 * e));
	vec3 l = normalize(vec3(-0.5, -0.72, 0.62));
	float dif = dot(n, l);
	float env = 0.5 + 0.5 * sin(n.y * 4.2 + n.x * 2.0 + 1.4);
	float worn = fbm(p * 0.55 + 20.0) - 0.5;
	bool slice = kind == 8 || kind == 10 || kind == 12;   // stretched later: no grain
	float t = 0.16 + 0.62 * max(dif, 0.0) + 0.16 * env * (1.0 - max(dif, 0.0)) + (slice ? 0.0 : worn * 0.30);
	// The far side of a round piece turns away from the light.
	if (!slice && kind != 5) t += 0.17 * dot(normalize(p + 0.001), vec2(-0.57, -0.82));
	vec3 c = mix(lo, mid, smoothstep(0.05, 0.62, t));
	c = mix(c, hi, smoothstep(0.62, 1.0, t) * 0.85);
	c += hi * pow(max(dot(n, normalize(l + vec3(0.0, 0.0, 1.0))), 0.0), 38.0) * 0.40;
	if (!slice) c *= 1.0 - 0.45 * smoothstep(0.70, 0.86, vn(p * 1.9 + 40.0)) * smoothstep(0.5, 0.75, vn(p * 0.6));
	return c;
}

void fragment() {
	vec2 p = (UV - 0.5) * px / k;
	float r = length(p); float a = atan(p.y, p.x);
	vec4 o = vec4(0.0);
	float d = shape(p);
	vec2 half_ = px / k * 0.5;
	if (kind == 1) { // Enamel of a medal, grey: tinted when drawn.
		vec3 n = normalize(vec3(p / 58.0, 1.0));
		float v = 0.50 + 0.62 * dot(n, normalize(vec3(-0.45, -0.75, 0.75))) - 0.22;
		v *= 1.0 - 0.75 * smoothstep(30.0, 45.0, length(p + vec2(-2.0, -3.5) * -1.0));
		// Engine-turned rays under the glaze.
		v *= 1.0 + 0.045 * sin(a * 40.0 + sin(r * 0.42) * 2.2) * smoothstep(5.0, 20.0, r) * smoothstep(44.0, 36.0, r);
		v += 0.10 * smoothstep(3.0, 0.0, abs(length(p + vec2(4.0, 6.0)) - 41.0)) * smoothstep(0.0, 1.0, p.x * 0.02 + p.y * 0.03);
		o = vec4(vec3(clamp(v, 0.03, 1.0)), cov(r - 45.5));
	} else if (kind == 2) { // Light running round a gold ring.
		float w = pow(max(cos(a), 0.0), 26.0) + 0.45 * pow(max(-cos(a), 0.0), 40.0);
		o = vec4(1.0, 0.97, 0.82, w * smoothstep(5.0, 1.0, abs(r - 48.8)));
	} else if (kind == 6) { // Face of a lane plaque, grey.
		float t = tag(p);
		float in_ = smoothstep(-2.0, -12.0, t);
		float v = mix(0.10, 0.30, in_) + 0.10 * smoothstep(20.0, -30.0, p.y);
		if (p.y > 32.0) v = mix(0.62, 0.40, (p.y - 32.0) / 16.0);
		float b = length(p - vec2(0.0, -35.0));
		if (b < 13.7) v = 0.52 - 0.25 * smoothstep(4.0, 13.0, length(p - vec2(1.5, -32.5)));
		o = vec4(vec3(v), cov(t + 1.0));
	} else if (kind == 7 || kind == 9) { // Dark leather inside a panel.
		float pad = kind == 7 ? 10.0 : 8.0; float rad = kind == 7 ? 10.0 : 6.5;
		float b = box(p, half_ - pad, rad);
		float sh = box(p - vec2(0.0, 2.5), half_ - pad, rad);
		o = vec4(0.0, 0.0, 0.0, 0.62 * smoothstep(6.0, -2.0, sh));
		vec3 c = mix(vec3(0.090, 0.066, 0.058), vec3(0.046, 0.033, 0.034), smoothstep(0.0, kind == 7 ? 16.0 : 9.0, p.y + half_.y - pad)); // even in the middle, where it stretches
		c *= mix(0.35, 1.0, smoothstep(-1.5, -7.0, b));
		o = over(o, c, cov(b + 0.4) * 0.94);
	} else if (kind == 11) { // Body of a button, grey.
		float b = box(p, half_ - 10.0, 11.0);
		o = vec4(0.0, 0.0, 0.0, 0.68 * smoothstep(7.0, -2.0, box(p - vec2(0.0, 4.0), half_ - 10.0, 11.0)));
		float y = p.y / (half_.y - 10.0);
		float v = mix(0.80, 0.36, smoothstep(-0.9, 0.9, y));
		v += 0.22 * smoothstep(1.6, 0.0, abs(b + 6.2)) * smoothstep(0.1, -0.8, y);
		v *= mix(0.45, 1.0, smoothstep(-4.0, -9.0, b));
		o = over(o, vec3(v), cov(b + 0.6));
	} else if (kind == 15) { // A stud of light: rounds already played.
		float v = 0.45 + 0.55 * smoothstep(6.0, -1.0, length(p + vec2(1.4, 1.8)));
		o = vec4(mix(lo, mid, v), cov(r - 5.2));
		o = over(o, hi, smoothstep(2.2, 0.4, length(p + vec2(1.6, 1.9))) * 0.9);
	} else {
		// Metal: a soft shadow, a dark edge all round, what lies behind it, and the metal.
		bool slice = kind == 8 || kind == 10 || kind == 12;
		if (kind == 0) o = vec4(0.0, 0.0, 0.0, 0.60 * smoothstep(8.0, 0.0, abs(length(p - vec2(1.5, 4.0)) - 48.5) - 4.0));
		if (kind == 5) {
			o = vec4(0.0, 0.0, 0.0, 0.60 * smoothstep(6.0, -1.0, tag(p - vec2(1.0, 3.0))) * smoothstep(-4.0, 0.0, tag(p)));
			float s = shape(p - vec2(0.8, 1.8));
			o = over(o, vec3(0.0), 0.65 * smoothstep(2.0, -0.6, s) * cov(tag(p)));
		}
		if (kind == 3 || kind == 4 || kind == 13 || kind == 14 || kind == 16) {
			float R = kind == 13 ? 19.4 : (kind == 14 ? 6.4 : (kind == 16 ? 8.2 : 10.2));
			o = vec4(0.0, 0.0, 0.0, 0.55 * smoothstep(5.0, -1.0, length(p - vec2(0.5, 2.0)) - R - 2.0));
			vec3 c = vec3(0.045, 0.032, 0.030) * (0.5 + 1.1 * smoothstep(-R, R, p.x * 0.4 + p.y));
			if (kind == 4) c = mix(vec3(0.95, 0.52, 0.10), vec3(0.30, 0.10, 0.02), smoothstep(1.0, R, length(p - vec2(0.0, 1.0))));
			if (kind == 16) { // The round being played: molten gold in its ring.
				c = mix(vec3(1.0, 0.95, 0.70), vec3(1.0, 0.56, 0.10), smoothstep(0.5, 5.5, length(p + vec2(0.8, 1.0))));
				c = mix(c, vec3(0.55, 0.17, 0.02), smoothstep(4.0, 7.5, r));
			}
			o = over(o, c, cov(r - R));
		}
		if (!slice || kind == 12) o = over(o, vec3(0.03, 0.018, 0.015), cov(d - 1.1) * 0.95);
		else o = over(o, vec3(0.03, 0.018, 0.015), cov(d - 0.8) * 0.85);
		o = over(o, clamp(metal(p), 0.0, 1.0), cov(d));
	}
	COLOR = o;
}
