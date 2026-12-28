// Frontline's battlefield. Each player's half is their own land; the two meet at a burning
// front line that is pushed towards whoever is losing. Lanes are carved into the ground,
// and every explosion on the table lights the relief around it.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D top_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D top_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D bot_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D bot_map : repeat_enable, filter_linear_mipmap;
uniform vec2 px = vec2(1280.0, 720.0);
uniform vec3 top_col = vec3(0.1, 0.4, 0.9);
uniform vec3 bot_col = vec3(0.9, 0.3, 0.1);
uniform vec3 top_glow = vec3(0.1);
uniform vec3 bot_glow = vec3(0.1);
uniform float line_y = 300.0;
uniform float surge = 0.0;      // + mine pushes, - theirs
uniform float calm = 0.0;       // 1: no line (menus)
uniform vec4 lanes[4];          // x, y, w, h
uniform vec4 lane_hot[4];       // rgb, strength
uniform vec4 quiet[3];          // labels on the front line: it burns low behind them
uniform vec4 lights[8];         // x, y, radius
uniform vec4 light_col[8];

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { return 0.52 * vn(p) + 0.27 * vn(p * 2.1 + 3.0) + 0.14 * vn(p * 4.3 + 7.0) + 0.07 * vn(p * 8.7); }
float rr(vec2 p, vec4 r, float c) { vec2 q = abs(p - r.xy - r.zw * 0.5) - r.zw * 0.5 + c; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - c; }

// Mirrored, so the land has no seam wherever it runs out.
vec2 fold(vec2 g) { return 1.0 - abs(mod(g, 2.0) - 1.0); }

void fragment() {
	vec2 p = UV * px;
	float wob = (fbm(vec2(p.x * 0.013, TIME * 0.35)) - 0.5) * 20.0 + (vn(vec2(p.x * 0.07, TIME * 1.4)) - 0.5) * 6.0;
	float dl = p.y - line_y - wob * (1.0 - calm); float mine = smoothstep(-1.5, 1.5, dl);
	// The table leans away: the far side is narrower.
	float per = mix(0.80, 1.06, UV.y); vec2 g = vec2((p.x - px.x * 0.5) / per, p.y / per) / (vec2(1600.0, 686.0) * max(px.x / 1280.0, px.y / 720.0)) + vec2(0.5, 0.0); vec2 gb = fold(g + vec2(0.13, 0.0)); g = fold(g);
	vec4 mt = texture(top_map, g); vec4 mb = texture(bot_map, gb); vec4 m = mix(mt, mb, mine);
	vec3 col = mix(texture(top_tex, g).rgb, texture(bot_tex, gb).rgb, mine);
	vec3 side = mix(top_col, bot_col, mine);
	vec3 n = vec3(m.xy * 2.0 - 1.0, 0.0); n.z = sqrt(max(0.05, 1.0 - dot(n.xy, n.xy)));
	col = mix(vec3(dot(col, vec3(0.33))), col, 0.82) * 0.62;
	// Pools of light over the middle, dark towards the rim.
	vec2 v = (UV - vec2(0.5, 0.44)) * vec2(1.02, 1.28); float vig = smoothstep(0.86, 0.12, length(v));
	col *= 0.13 + 1.02 * vig; col += side * 0.030 * vig;
	float cloud = fbm(p * 0.0042 + vec2(TIME * 0.018, 0.0)); col *= 0.72 + 0.52 * cloud;
	vec3 em = mix(top_glow, bot_glow, mine) * m.b * (0.55 + 0.65 * fbm(p * 0.017 + vec2(0.0, TIME * 0.22))) * (0.35 + 0.65 * vig);

	float in_lane = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 r = lanes[i]; float d = rr(p, r, 13.0); float ins = smoothstep(0.8, -0.8, d); in_lane = max(in_lane, ins);
		vec3 sc = i < 2 ? top_col : bot_col; float up = clamp((p.y - r.y) / r.w, 0.0, 1.0);
		col *= 1.0 - ins * (0.36 + 0.38 * smoothstep(16.0, 0.0, -d) * (1.0 - 0.75 * up)); em *= 1.0 - 0.72 * ins;
		col += ins * sc * 0.020;
		float rim = smoothstep(1.7, 0.3, abs(d)); col = mix(col, mix(vec3(0.60, 0.45, 0.22), sc, 0.35) * (0.28 + 0.60 * up), rim * 0.85);
		vec4 hot = lane_hot[i];
		if (hot.a > 0.0) {
			float run = 0.55 + 0.45 * sin((p.x + p.y) * 0.075 - TIME * 6.0);
			em += hot.rgb * hot.a * (smoothstep(2.6, 0.2, abs(d)) * (0.7 + 0.9 * run) + ins * (0.05 + 0.16 * exp(d * 0.085)) + 0.30 * exp(-max(d, 0.0) * 0.12) * (1.0 - ins));
		}
	}
	for (int i = 0; i < 8; i++) {
		if (light_col[i].a <= 0.0) continue;
		vec3 to = vec3(lights[i].xy - p, lights[i].z * 0.42); float r = length(to.xy) / lights[i].z; float f = max(0.0, 1.0 - r); vec3 l = normalize(to);
		float df = max(0.0, dot(n, l)); float sp = pow(max(0.0, dot(n, normalize(l + vec3(0, 0, 1)))), 24.0) * m.a;
		em += light_col[i].rgb * light_col[i].a * f * f * (df * (col * 3.4 + 0.035) + sp * 0.45);
	}
	if (calm < 1.0) {
		float e = smoothstep(0.03, 0.16, UV.x) * smoothstep(0.97, 0.86, UV.x);
		for (int i = 0; i < 3; i++) { if (quiet[i].z > 0.0) e *= mix(0.03, 1.0, smoothstep(0.0, 26.0, rr(p, quiet[i], 8.0))); }
		float ad = abs(dl); float s = 1.0 + 0.9 * abs(surge); vec3 hue = mix(top_col, bot_col, smoothstep(-15.0, 15.0, dl + surge * 11.0));
		float tongue = fbm(vec2(p.x * 0.030, p.y * 0.022 - TIME * 1.3 * sign(dl))) * (22.0 + 26.0 * max(0.0, surge * sign(-dl)));
		em += hue * (2.3 * smoothstep(3.6, 0.0, ad) + 0.85 * smoothstep(tongue, 0.0, ad) + 0.16 * exp(-ad * 0.028)) * s * e;
		em += vec3(2.6, 2.3, 1.9) * smoothstep(1.7, 0.0, ad) * s * e;
	}
	float hand = smoothstep(px.y - 215.0, px.y - 30.0, p.y); col *= 1.0 - 0.82 * hand; em *= 1.0 - 0.75 * hand;
	float head = smoothstep(56.0, 8.0, p.y); col *= 1.0 - 0.7 * head; em *= 1.0 - 0.7 * head;
	COLOR = vec4(col + em * (1.0 - calm * 0.4), 1.0);
}
