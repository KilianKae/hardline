// A Frontline card or token as a slab tilted in space: true perspective, an edge, a soft
// shadow on the table, a glow around it, frost, foil and burning away.
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

uniform sampler2D face : source_color, filter_linear_mipmap;
uniform sampler2D back : source_color, filter_linear_mipmap;
uniform sampler2D cracks : filter_linear_mipmap;
uniform vec2 card = vec2(96.0, 104.0);
uniform vec2 quad = vec2(200.0, 200.0);
uniform vec2 rot = vec2(0.0);
uniform float lift = 5.0;       // height above the table: pushes the shadow away
uniform float alpha = 1.0;
uniform float shade = 1.0;      // whole-face brightness
uniform vec4 flash = vec4(1.0, 1.0, 1.0, 0.0);
uniform vec4 glow = vec4(1.0, 0.8, 0.3, 0.0);
uniform float dissolve = 0.0;
uniform vec4 burn = vec4(4.0, 1.4, 0.3, 1.0);
uniform float frost = 0.0;
uniform float gray = 0.0;
uniform float foil = 0.0;
uniform float doom = 0.0;       // red-hot cracks: this one is about to break

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { return 0.52 * vn(p) + 0.27 * vn(p * 2.1 + 3.0) + 0.14 * vn(p * 4.3 + 7.0) + 0.07 * vn(p * 8.7); }
float sd(vec2 p) { vec2 q = abs(p) - card * 0.5 + 10.0; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - 10.0; }
vec4 at(sampler2D t, vec2 q, vec2 dx, vec2 dy) { vec2 u = q / card + 0.5; vec2 k = step(vec2(0.0), u) * step(u, vec2(1.0)); return textureGrad(t, u, dx, dy) * k.x * k.y; }

void fragment() {
	vec2 p = (UV - 0.5) * quad;
	float cx = cos(rot.x); float sx = sin(rot.x); float cy = cos(rot.y); float sy = sin(rot.y);
	vec3 a = vec3(cy, sy * sx, -sy * cx); vec3 b = vec3(0.0, cx, sx); vec3 n = cross(a, b);
	float D = card.y * 3.4; vec3 dir = vec3(p, D); float nd = dot(n, dir); float side = nd >= 0.0 ? 1.0 : -1.0;
	float inv = 1.0 / (abs(nd) < 1.0 ? side : nd);
	vec3 hit = vec3(0.0, 0.0, -D) + dir * (n.z * D * inv); vec2 q = vec2(dot(hit, a), dot(hit, b));
	vec3 off = n * 5.0 * side; vec3 hit2 = vec3(0.0, 0.0, -D) + dir * ((n.z * D + 5.0 * side) * inv) - off; vec2 q2 = vec2(dot(hit2, a), dot(hit2, b));
	vec2 ux = dFdx(q / card); vec2 uy = dFdy(q / card);
	float d = sd(q);
	vec4 c = side > 0.0 ? at(face, q, ux, uy) : at(back, vec2(-q.x, q.y), ux, uy);
	vec3 rgb = c.rgb * shade;
	rgb = mix(rgb, vec3(dot(rgb, vec3(0.3, 0.55, 0.15))) * vec3(0.72, 0.72, 0.8), gray);
	// Tilting catches the light above the table.
	float lit = dot(normalize(n * side), normalize(vec3(-0.35, -0.55, 0.9))); rgb *= 0.62 + 0.46 * lit;
	if (foil > 0.0) { float s = (q.x + q.y * 0.55) / card.x; rgb += foil * (0.6 + 0.4 * cos(vec3(0.0, 2.1, 4.2) + s * 5.0)) * pow(0.5 + 0.5 * sin(s * 4.0 - TIME * 1.1 + (rot.x - rot.y) * 5.0), 22.0) * 0.20; }
	if (frost > 0.0) {
		float k = fbm(q * 0.10) * 0.8 + 0.4 * fbm(q * 0.31); float m = smoothstep(1.0 - frost * 0.62, 1.35 - frost * 0.55, k + smoothstep(-20.0, -1.0, d) * 0.5) * smoothstep(-17.0, -3.0, d) * smoothstep(card.y * 0.40, card.y * 0.27, q.y);
		rgb = mix(rgb, rgb * vec3(0.55, 0.80, 1.15), frost * 0.7); rgb = mix(rgb, vec3(0.62, 0.82, 0.98) * (0.70 + 0.5 * k), m * 0.9);
		rgb += frost * step(0.985, h1(floor(q * 0.5))) * pow(0.5 + 0.5 * sin(TIME * 2.0 + h1(floor(q * 0.5) + 3.0) * 40.0), 12.0) * vec3(1.2, 1.6, 2.0);
	}
	if (doom > 0.0) { float k = texture(cracks, q / card * 0.92 + 0.5).a; rgb = mix(rgb, rgb * 0.55, doom * 0.7); rgb += doom * k * vec3(2.2, 0.36, 0.08) * (0.75 + 0.25 * sin(TIME * 9.0)); }
	rgb = mix(rgb, flash.rgb, flash.a);
	float cov = c.a;
	// The slab's edge shows where only its far side is under the ray.
	float e2 = smoothstep(0.6, -0.6, sd(q2)) * (1.0 - cov); rgb = rgb * 1.0; vec3 edge = vec3(0.13, 0.085, 0.045) * (0.8 + 0.6 * float(q2.y < 0.0));
	vec4 o = vec4(rgb * cov + edge * e2, cov + e2);
	if (dissolve > 0.0) {
		float k = fbm(q * 0.075 + 11.0) * 0.78 + 0.22 * (0.5 - q.y / card.y); float cut = dissolve * 1.25 - 0.12; float keep = smoothstep(cut, cut + 0.015, k);
		float hot = smoothstep(cut + 0.14, cut, k) * keep; o.rgb = mix(o.rgb, o.rgb * 0.12, smoothstep(cut + 0.30, cut + 0.08, k)); o *= keep; o.rgb += burn.rgb * hot * o.a;
	}
	float gone = 1.0 - dissolve;
	float sh = 0.0; { vec2 sp = p - vec2(0.18, 0.62) * lift; float bl = 3.0 + lift * 0.75; sh = 0.62 * smoothstep(bl, -bl * 0.8, sd(sp / max(0.3, mix(1.0, abs(n.z), 0.8)))) / (1.0 + lift * 0.012); }
	o += vec4(0.0, 0.0, 0.0, sh * gone) * (1.0 - o.a);
	float g = glow.a * gone * (exp(-max(d, 0.0) * 0.20) * 0.38 + smoothstep(3.2, 0.6, abs(d - 1.0)) * 1.1) * step(-1.5, d);
	o.rgb += glow.rgb * g * (1.0 - cov * 0.6);
	COLOR = o * alpha;
}
