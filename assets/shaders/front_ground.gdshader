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
uniform vec4 lane_use = vec4(0.0); // per lane: 1 while units stand on it, 0 empty
uniform sampler2D marks : repeat_disable, filter_linear; // icon sheet with the rows' marks
uniform vec4 mark_front;        // the mark's cell: x, y, w, h in the sheet
uniform vec4 mark_back;
uniform vec4 quiet[3];          // labels on the front line: it burns low behind them
uniform vec4 lights[8];         // x, y, radius
uniform vec4 light_col[8];

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { return 0.52 * vn(p) + 0.27 * vn(p * 2.1 + 3.0) + 0.14 * vn(p * 4.3 + 7.0) + 0.07 * vn(p * 8.7); }
float rr(vec2 p, vec4 r, float c) { vec2 q = abs(p - r.xy - r.zw * 0.5) - r.zw * 0.5 + c; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - c; }

// Which way the nearest edge of the lane faces.
vec2 edge_dir(vec2 p, vec4 r, float c) {
	vec2 k = p - r.xy - r.zw * 0.5; vec2 q = abs(k) - r.zw * 0.5 + c; vec2 s = mix(vec2(-1.0), vec2(1.0), step(0.0, k));
	return s * (min(q.x, q.y) > 0.0 ? normalize(q) : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0)));
}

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
		vec4 r = lanes[i]; if (r.w <= 0.0) continue;
		float d = rr(p, r, 13.0); if (d > 60.0) continue;
		bool is_front = i == 1 || i == 2; vec4 hot = lane_hot[i]; float busy = max(lane_use[i], hot.a);
		float ins = smoothstep(0.8, -0.8, d); in_lane = max(in_lane, ins);
		vec3 sc = i < 2 ? top_col : bot_col; float up = clamp((p.y - r.y) / r.w, 0.0, 1.0);
		col *= 1.0 - ins * (0.36 + 0.38 * smoothstep(16.0, 0.0, -d) * (1.0 - 0.75 * up)); em *= 1.0 - 0.72 * ins;
		col += ins * sc * 0.020;
		// The frame: a bronze strip let into the ground, bevelled, lit from the top left.
		vec2 dir = edge_dir(p, r, 13.0); float lit = dot(dir, vec2(-0.55, -0.835));
		vec3 metal = mix(vec3(0.50, 0.35, 0.17), sc, 0.30) * mix(0.62, 1.0, busy);
		float strip = smoothstep(2.9, 2.1, abs(d + 1.2)); float side_of = smoothstep(-0.9, 0.9, d + 1.2) * 2.0 - 1.0;
		col *= 1.0 - 0.62 * smoothstep(5.2, 2.4, abs(d + 1.2)) * (1.0 - strip);
		col = mix(col, metal * (0.42 + 0.34 * lit * side_of + 0.10 * vn(p * 0.5)), strip);
		col += metal * strip * 0.45 * smoothstep(0.75, 0.0, abs(d + 1.2 - 1.3 * sign(lit)));
		// Inside it a hairline that turns inwards at the corners, with a stud in each.
		vec2 far = r.zw * 0.5 - abs(p - r.xy - r.zw * 0.5); float notch = length(far - 7.0) - 14.0;
		float hair = max(7.5 - min(far.x, far.y), -notch); float line = smoothstep(1.0, 0.25, abs(hair)) * ins; float under = smoothstep(1.0, 0.25, abs(hair + 1.2)) * ins;
		vec2 sq = far - 11.5; float stud = abs(sq.x) + abs(sq.y) - 4.2; float gem = smoothstep(0.7, -0.5, stud) * ins;
		// The edge that faces the enemy is toothed in Front, beaded in Back.
		float to_foe = i < 2 ? r.y + r.w - p.y : p.y - r.y; float x = abs(p.x - r.x - r.z * 0.5); float run_on = smoothstep(r.z * 0.5 - 24.0, r.z * 0.5 - 27.0, x) * ins; float orn;
		if (is_front) { float tw = abs(mod(x, 16.0) - 8.0); orn = smoothstep(0.6, -0.6, to_foe - 8.0 - (6.5 - tw * 1.15)) * step(8.0, to_foe) * step(tw, 6.0); }
		else { vec2 bd = vec2(mod(x, 16.0) - 8.0, to_foe - 12.5); orn = smoothstep(2.3, 1.3, length(bd)); }
		orn *= run_on;
		// The row's own mark, cut into the floor at the far end.
		vec4 cell = is_front ? mark_front : mark_back; vec2 mc = vec2(r.x + r.z - 66.0, r.y + r.w * 0.5); float ms = r.w * 0.80; vec2 mu = (p - mc) / ms + 0.5; float cut = 0.0; float lip = 0.0;
		if (mu.x > 0.0 && mu.y > 0.0 && mu.x < 1.0 && mu.y < 1.0) {
			cut = textureLod(marks, cell.xy + mu * cell.zw, 0.0).a; vec2 o = vec2(1.1, 1.4) / ms;
			lip = textureLod(marks, cell.xy + clamp(mu - o, 0.0, 1.0) * cell.zw, 0.0).a - textureLod(marks, cell.xy + clamp(mu + o, 0.0, 1.0) * cell.zw, 0.0).a;
		}
		float worn = 0.70 + 0.5 * vn(p * 0.21);
		vec3 inlay = metal * worn;
		col = mix(col, col * 0.45, under * 0.7); col = mix(col, inlay * 0.40, line * 0.80);
		col = mix(col, inlay * 0.34, orn * 0.65);
		col = mix(col, metal * (0.55 + 0.45 * sign(sq.x * sign(p.x - r.x - r.z * 0.5) + sq.y * sign(p.y - r.y - r.w * 0.5)) * 0.6), gem);
		col = mix(col, col * 0.50 + inlay * 0.05, cut * 0.75) + inlay * 0.22 * max(lip, 0.0); col *= 1.0 - 0.45 * max(-lip, 0.0);
		if (hot.a > 0.0) {
			// A legal target glows softly; the chosen one burns, with light running round its frame.
			float run = 0.55 + 0.45 * sin((p.x + p.y) * 0.075 - TIME * 6.0); float full = smoothstep(0.6, 1.0, hot.a);
			em += hot.rgb * hot.a * (strip * mix(0.50, 0.50 + 0.65 * run, full) + (line * 0.30 + orn * 0.45 + gem * 0.9 + cut * 0.16) * mix(0.5, 1.0, full)
				+ ins * (mix(0.012, 0.022, full) + mix(0.08, 0.13, full) * exp(d * 0.085)) + 0.20 * full * exp(-max(d, 0.0) * 0.12) * (1.0 - ins));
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
		// A push widens the fire a little; it never grows into a white band, and stays off the lanes.
		float ad = abs(dl); float push = clamp(surge, -1.0, 1.0); float s = 1.0 + 0.22 * abs(push); vec3 hue = mix(top_col, bot_col, smoothstep(-15.0, 15.0, dl + push * 11.0));
		e *= 1.0 - 0.80 * in_lane;
		float tongue = fbm(vec2(p.x * 0.030, p.y * 0.022 - TIME * 1.3 * sign(dl))) * (22.0 + 12.0 * max(0.0, push * sign(-dl)));
		em += hue * (1.25 * smoothstep(3.6, 0.0, ad) + 0.60 * smoothstep(tongue, 0.0, ad) + 0.10 * exp(-ad * 0.034)) * s * e;
		em += vec3(1.25, 1.08, 0.86) * smoothstep(1.7, 0.0, ad) * e;
	}
	float hand = smoothstep(px.y - 215.0, px.y - 30.0, p.y); col *= 1.0 - 0.82 * hand; em *= 1.0 - 0.75 * hand;
	float head = smoothstep(56.0, 8.0, p.y); col *= 1.0 - 0.7 * head; em *= 1.0 - 0.7 * head;
	COLOR = vec4(col + em * (1.0 - calm * 0.4), 1.0);
}
