// A small card painting shown large (FrontStops, events): smooth cubic enlarging, edges broken
// up a little as by a brush, and only a breath of canvas.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D art : source_color, filter_linear, repeat_disable;
uniform vec2 px = vec2(430.0);

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }

vec3 cubic(vec2 uv) {
	vec2 ts = vec2(textureSize(art, 0));
	vec2 p = uv * ts - 0.5; vec2 f = fract(p); vec2 i = floor(p) + 0.5;
	vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)); vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
	vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f)); vec2 w3 = f * f * (-0.5 + 0.5 * f);
	vec2 w12 = w1 + w2; vec2 t0 = (i - 1.0) / ts; vec2 t3 = (i + 2.0) / ts; vec2 t12 = (i + w2 / w12) / ts;
	vec3 c = texture(art, vec2(t12.x, t0.y)).rgb * w12.x * w0.y + texture(art, vec2(t0.x, t12.y)).rgb * w0.x * w12.y
		+ texture(art, t12).rgb * w12.x * w12.y + texture(art, vec2(t3.x, t12.y)).rgb * w3.x * w12.y + texture(art, vec2(t12.x, t3.y)).rgb * w12.x * w3.y;
	return c / (w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y);
}

void fragment() {
	vec2 p = UV * px;
	// The brush: strokes a few pixels long push the paint about.
	vec2 q = vec2(vn(p * 0.14) - 0.5, vn(p * 0.14 + 40.0) - 0.5);
	vec2 at = clamp(UV + q * 0.0036, 0.004, 0.996);
	// Half a texel to each side as well: takes the grain of the small picture off.
	vec2 e = 0.55 / vec2(textureSize(art, 0));
	vec3 c = cubic(at) * 0.40 + (cubic(at + e) + cubic(at - e) + cubic(at + vec2(e.x, -e.y)) + cubic(at + vec2(-e.x, e.y))) * 0.15;
	c *= 1.0 + 0.016 * (vn(p * 0.45) - 0.5);
	float d = length((UV - 0.5) * vec2(1.0, 1.05));
	c *= 1.0 - 0.38 * smoothstep(0.42, 0.74, d);
	COLOR = vec4(c, 1.0) * COLOR;
}
