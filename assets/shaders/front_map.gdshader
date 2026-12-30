// The parchment of an act (FrontMap) or a painted scene: fills its rect whatever the shape,
// burnt dark towards the edges, with cloud shadows drifting over the land.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D sheet : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 px = vec2(1280.0, 720.0);
uniform vec4 shadow : source_color = vec4(0.16, 0.09, 0.05, 1.0);
uniform vec3 grade = vec3(0.92, 0.86, 0.80);
uniform float clouds = 0.22;
uniform vec4 clear = vec4(0.0, 0.0, 1.0, 1.0); // the part of the screen that stays light, in uv

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }

void fragment() {
	vec2 ts = vec2(textureSize(sheet, 0));
	float k = max(px.x / ts.x, px.y / ts.y);
	vec2 uv = (UV - 0.5) * px / (ts * k) + 0.5;
	vec3 c = texture(sheet, uv).rgb;
	vec2 p = UV * px;
	// Paper grain in screen pixels: the picture stays crisp however large it is shown.
	float g = vn(p * 1.9) * 0.6 + vn(p * vec2(0.5, 3.1)) * 0.4;
	c *= grade * (0.95 + 0.10 * g);
	vec2 q = p * 0.0042 + vec2(TIME * 0.018, TIME * 0.006);
	float cl = vn(q) * 0.55 + vn(q * 2.3 + 4.0) * 0.30 + vn(q * 5.1) * 0.15;
	c = mix(c, c * shadow.rgb * 2.2, clouds * smoothstep(0.50, 0.74, cl));
	// Burnt edges, uneven like real ones.
	vec2 a = (UV - clear.xy) / clear.zw;
	vec2 e = min(a, 1.0 - a) * px * clear.zw;
	float d = min(e.x, e.y) + (vn(p * 0.021) - 0.5) * 46.0 + (vn(p * 0.09) - 0.5) * 12.0;
	float burn = smoothstep(105.0, -30.0, d);
	c = mix(c, c * shadow.rgb * 1.5, burn * 0.85);
	c = mix(c, shadow.rgb * 0.16, smoothstep(10.0, -90.0, d));
	COLOR = vec4(c, 1.0) * COLOR;
}
