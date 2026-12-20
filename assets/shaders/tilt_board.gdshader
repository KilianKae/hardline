shader_type spatial;
// Tiltline playfield: glossy enamel painted in the board style's art, the
// board's constellation (gold lines from star to star, bright up to the lit
// target), brass hole rims and an LED ring round every numbered target.
// The holes themselves are cut out (discard), so the hole tubes and the
// dark cavity behind the board show through. Coordinates are metres on the
// board, from UV: x = UV.x * size.x, y = (1 - UV.y) * size.y.

render_mode cull_disabled;

uniform vec2 size = vec2(0.46, 0.96);
uniform int hole_count = 0;
// xy: centre (m); z: 0 plain, k target k; w: radius (m).
uniform vec4 holes[96];
uniform int target = 1;
uniform float pulse = 1.0;
uniform vec3 lit_color : source_color = vec3(1.0, 0.72, 0.25);
uniform vec3 done_color : source_color = vec3(0.35, 0.95, 0.75);
uniform vec3 enamel_lo : source_color = vec3(0.012, 0.022, 0.06);
uniform vec3 enamel_hi : source_color = vec3(0.025, 0.05, 0.13);
uniform float board_tint = 0.0;
// TiltBoard style: 0 STARFIELD, 1 RACEWAY, 2 TERRACES, 3 LAGOON,
// 4 HERRINGBONE, 5 ARCHIPELAGO; `art` is its paint colour.
uniform int theme = 0;
// A rival's star just bumped this machine (1 fading to 0): the edges flash red.
uniform float jolt = 0.0;
// Where the ball was when it was kicked (m), and the shock ring's radius (m).
uniform vec2 jolt_at = vec2(-1.0);
uniform float jolt_ring = 0.0;
// FRENZY (the last 30 s, stars count double): gold lights chase up the rails.
uniform float frenzy = 0.0;
uniform float frenzy_t = 0.0;
uniform vec3 art : source_color = vec3(0.9, 0.9, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8), 0.0, 1.0);
	return length(pa - ba * h);
}

void fragment() {
	vec2 p = vec2(UV.x * size.x, (1.0 - UV.y) * size.y);
	// The nearest rim (holes differ in size), and the distance to its centre.
	float emin = 1e9;
	int imin = -1;
	for (int i = 0; i < hole_count; i++) {
		float e = length(p - holes[i].xy) - holes[i].w;
		if (e < emin) {
			emin = e;
			imin = i;
		}
	}
	float hole_r = imin >= 0 ? holes[imin].w : 0.016;
	float d = emin + hole_r;
	if (d < hole_r) {
		discard;
	}
	float kind = imin >= 0 ? holes[imin].z : 0.0;

	// Enamel: a vertical gradient in the style's colours, then the style's
	// own painted art, so every board style reads as its own machine.
	vec2 q = p / size;
	vec3 col = mix(enamel_lo, enamel_hi, q.y);
	if (theme == 1) {
		// RACEWAY: painted lanes up the board, pinstripes, a chequered finish.
		float lane = fract(p.x / 0.092);
		col = mix(col, enamel_hi * 1.5, step(0.5, lane) * 0.35);
		float pin = 1.0 - smoothstep(0.0, 0.004, abs(lane - 0.5) * 0.092);
		col = mix(col, art, pin * 0.55);
		vec2 ch = floor(p / 0.02);
		float chk = mod(ch.x + ch.y, 2.0) * step(0.9, q.y);
		col = mix(col, art, chk * 0.5);
	} else if (theme == 2) {
		// TERRACES: warm planks across the board, with grain.
		float y = p.y + p.x * 0.06;
		float plank = fract(y / 0.06);
		float grain = vnoise(vec2(p.x * 22.0, y * 260.0)) * 0.5 + vnoise(vec2(p.x * 6.0, y * 90.0)) * 0.5;
		col *= 0.85 + 0.3 * grain;
		col *= mix(1.0, 0.55, 1.0 - smoothstep(0.0, 0.05, plank));
		col += art * 0.06 * step(0.5, fract(floor(y / 0.06) * 0.5));
	} else if (theme == 3) {
		// LAGOON: deep water with bright caustic lines.
		float c1 = abs(vnoise(p * 28.0 + vec2(0.0, TIME * 0.05)) - 0.5);
		float c2 = abs(vnoise(p * 41.0 - vec2(TIME * 0.04, 0.0)) - 0.5);
		float caustic = pow(1.0 - smoothstep(0.0, 0.08, min(c1, c2)), 2.0);
		col += art * caustic * 0.15;
	} else if (theme == 4) {
		// HERRINGBONE: chevron stripes pointing up the board.
		float v = (p.y - abs(p.x - size.x * 0.5) * 0.9) / 0.05;
		float band = step(0.5, fract(v));
		col = mix(col, enamel_hi * 1.6, band * 0.4);
		col = mix(col, art, (1.0 - smoothstep(0.0, 0.03, abs(fract(v) - 0.5))) * 0.45);
	} else if (theme == 5) {
		// ARCHIPELAGO: a sea chart, contour lines round low islands.
		float h = vnoise(p * 7.0) * 0.65 + vnoise(p * 17.0) * 0.35;
		col = mix(col, art * 0.2, smoothstep(0.56, 0.6, h));
		float iso = 1.0 - smoothstep(0.86, 0.96, abs(fract(h * 9.0) - 0.5) * 2.0);
		col = mix(col, art * 0.7, iso * 0.4);
	} else {
		// STARFIELD: slow nebula clouds and tiny stars.
		float neb = vnoise(p * 9.0) * 0.6 + vnoise(p * 23.0) * 0.4;
		col += vec3(0.045, 0.01, 0.07) * smoothstep(0.55, 0.95, neb) * (0.6 + board_tint);
		col += vec3(0.0, 0.02, 0.03) * smoothstep(0.5, 0.9, vnoise(p * 6.0 + 7.0));
		vec2 sc = floor(p * 900.0);
		float st = hash(sc);
		float star = step(0.9965, st) * (0.5 + 0.5 * hash(sc + 3.1));
		col += vec3(0.9, 0.92, 1.0) * star * 0.55;
	}

	// The constellation: target k to k+1.
	float line = 1e9;
	float line_done = 1e9;
	for (int k = 0; k < 9; k++) {
		if (k + 1 >= hole_count) break;
		float sd = seg_dist(p, holes[k].xy, holes[k + 1].xy);
		// Keep the lines off the target rings.
		if (length(p - holes[k].xy) < holes[k].w + 0.011 || length(p - holes[k + 1].xy) < holes[k + 1].w + 0.011) sd = 1e9;
		if (k + 2 <= target) {
			line_done = min(line_done, sd);
		} else {
			line = min(line, sd);
		}
	}
	float lw = 0.0009;
	col = mix(col, vec3(0.55, 0.45, 0.22), (1.0 - smoothstep(lw, lw + 0.0006, line)) * 0.55);
	vec3 emit = vec3(0.0);
	float ld = 1.0 - smoothstep(lw, lw + 0.0008, line_done);
	col = mix(col, done_color * 0.6, ld);
	emit += done_color * ld * 0.6;

	float metal = 0.0;
	float rough = 0.22;
	// Brass rim round every hole (a turned bevel: brighter on its inner edge).
	float rim = 1.0 - smoothstep(hole_r + 0.0016, hole_r + 0.0024, d);
	vec3 brass = vec3(0.78, 0.6, 0.3) * (0.75 + 0.35 * (1.0 - (d - hole_r) / 0.0024));
	// Numbered targets: an LED ring just outside the rim.
	if (kind > 0.5) {
		float ring = smoothstep(hole_r + 0.0032, hole_r + 0.0042, d) * (1.0 - smoothstep(hole_r + 0.0072, hole_r + 0.0082, d));
		// Twelve LEDs round the ring.
		vec2 rel = p - holes[imin].xy;
		float ang = atan(rel.y, rel.x);
		float led = smoothstep(0.55, 0.95, 0.5 + 0.5 * cos(ang * 12.0));
		float k = kind;
		vec3 ring_col;
		float on;
		if (abs(k - float(target)) < 0.5) {
			ring_col = lit_color;
			on = (0.45 + 0.55 * pulse) * 3.0;
		} else if (k < float(target)) {
			ring_col = done_color;
			on = 0.9;
		} else {
			ring_col = vec3(0.6, 0.2, 0.12);
			on = 0.0;
		}
		vec3 lens = mix(vec3(0.08, 0.03, 0.02), ring_col, 0.35 + 0.65 * led * step(0.01, on));
		col = mix(col, lens, ring);
		emit += ring_col * ring * led * on;
		// A soft halo on the enamel round the lit target.
		if (abs(k - float(target)) < 0.5) {
			float halo = exp(-(d - hole_r) * 160.0);
			emit += lit_color * halo * (0.3 + 0.5 * pulse);
		}
	}
	col = mix(col, brass, rim);
	metal = mix(metal, 1.0, rim);
	rough = mix(rough, 0.32, rim);
	// A darker worn ring just inside each rim, like real wear from the ball.
	col *= mix(1.0, 0.75, (1.0 - smoothstep(hole_r + 0.0024, hole_r + 0.006, d)) * (1.0 - rim));
	// A jolt: red light floods in from the side rails.
	// Only the rails and a shock ring round the ball: the holes keep their
	// contrast (audit 4: a flood over the whole board hid them).
	if (jolt > 0.0) {
		float edge = 1.0 - smoothstep(0.0, 0.05, min(p.x, size.x - p.x));
		emit += vec3(1.0, 0.18, 0.08) * jolt * edge * 2.4 * (1.0 - rim);
		float rd = abs(length(p - jolt_at) - jolt_ring);
		float ring = 1.0 - smoothstep(0.002, 0.007, rd);
		emit += vec3(1.0, 0.3, 0.12) * ring * jolt * 3.0 * (1.0 - rim);
	}
	if (frenzy > 0.0) {
		float edge = 1.0 - smoothstep(0.0, 0.03, min(p.x, size.x - p.x));
		float chase = step(0.55, fract(p.y * 9.0 - frenzy_t * 2.5));
		emit += vec3(1.0, 0.72, 0.2) * frenzy * edge * chase * 1.6 * (1.0 - rim);
	}
	// Orange peel in the enamel.
	float peel = vnoise(p * 1800.0);
	ALBEDO = col;
	METALLIC = metal;
	ROUGHNESS = rough + (peel - 0.5) * 0.06;
	SPECULAR = 0.5;
	CLEARCOAT = (1.0 - rim) * 0.6;
	CLEARCOAT_ROUGHNESS = 0.15;
	EMISSION = emit;
}
