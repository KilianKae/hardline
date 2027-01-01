shader_type spatial;
// The valley: grass, woods floor, rock, river bed and roads from `land`, soil from `soil`. The palette is here;
// the painted blades, leaves and stones come from two sheets of seven layers (tools/gen_feud_ground.py), and where
// two kinds of ground meet, the higher spots of each win: grass stands into a road, pebbles into the grass.
uniform sampler2D land : filter_linear, repeat_disable;   // r water, g woods, b rock, a road
uniform sampler2D soil : filter_linear, repeat_disable;   // r rich, g barren, b scorched
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray colour : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 size = vec2(224.0, 144.0);
uniform float show_soil = 0.0;    // 1 while placing a farm
uniform bool hilly = false;
uniform sampler2D lift : filter_linear, repeat_disable;   // metres, one texel for each corner of a tile (2 m)
varying float high;
varying vec2 at;
const float GRASS = 0.0, MEADOW = 1.0, EARTH = 2.0, FLOOR = 3.0, CRAG = 4.0, SHINGLE = 5.0, STRAW = 6.0;

// Bends the 2 m tiles into natural edges.
vec2 bent(vec2 p) {
	return p + (texture(noise, p * 0.011).rg - 0.5) * 5.0 + (texture(noise, p * 0.05).gr - 0.5) * 2.5;
}

float raised(vec2 p) {
	return texture(lift, (p * 0.5 + 0.5) / (size * 0.5 + 1.0)).r;
}

// How the ground climbs, metres a metre.
vec2 climb(vec2 p) {
	return vec2(raised(p + vec2(0.9, 0.0)) - raised(p - vec2(0.9, 0.0)), raised(p + vec2(0.0, 0.9)) - raised(p - vec2(0.0, 0.9))) / 1.8;
}

void vertex() {
	at = VERTEX.xz;
	vec4 l = texture(land, bent(at) / size);
	VERTEX.y = -1.5 * smoothstep(0.3, 0.8, l.r) + (texture(noise, at * 0.013).r - 0.5) * 0.35 * (1.0 - l.r);
	VERTEX.y += 0.5 * smoothstep(0.4, 1.0, l.b);
	if (hilly) {   // walls are rough, what one stands on is not
		float wall = smoothstep(0.7, 1.4, length(climb(at)));
		VERTEX.y += raised(at) + wall * ((texture(noise, at * 0.09).r - 0.5) * 2.4 + (texture(noise, at * 0.31).g - 0.5) * 1.3);
	}
	high = VERTEX.y;
}

// What lies on top so far: its colour, its slope and its height.
struct Top { vec3 c; vec2 slope; float h; };

Top look(float layer, vec2 uv, vec2 dx, vec2 dy, vec3 tone) {
	vec3 k = textureGrad(colour, vec3(uv, layer), dx, dy).rgb;
	vec3 r = textureGrad(relief, vec3(uv, layer), dx, dy).rgb;
	return Top(tone * k * k * 9.0, r.rg * 2.0 - 1.0, r.b);
}

void lay(inout Top t, float amount, float layer, vec2 uv, vec2 dx, vec2 dy, vec3 tone) {
	if (amount < 0.004) {
		return;
	}
	Top o = look(layer, uv, dx, dy, tone);
	float k = smoothstep(-0.2, 0.2, amount * 2.0 - 1.0 + (o.h - t.h) * 1.3 * (1.0 - abs(amount * 2.0 - 1.0)));
	t.c = mix(t.c, o.c, k);
	t.slope = mix(t.slope, o.slope, k);
	t.h = mix(t.h, o.h, k);
}

void fragment() {
	vec2 p = bent(at);
	vec4 l = texture(land, p / size);
	vec4 s = texture(soil, p / size);
	float n = texture(noise, at * 0.035).r;
	float wide = texture(noise, at * 0.009 + 0.37).r;
	float fray = texture(noise, at * 0.21).r - 0.5;
	// Turned against the map, so that the repeats do not line up with the fields. Bending it would smear the blades.
	vec2 uv = at / 8.0;
	uv = vec2(uv.x * 0.956 - uv.y * 0.292, uv.x * 0.292 + uv.y * 0.956);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec3 grass = mix(vec3(0.15, 0.23, 0.06), vec3(0.27, 0.325, 0.10), n);
	grass = mix(grass * vec3(0.72, 0.86, 0.75), grass * vec3(1.12, 1.03, 0.95), smoothstep(0.3, 0.7, wide));   // lusher and drier stretches
	vec3 rich = mix(vec3(0.075, 0.20, 0.045), vec3(0.13, 0.29, 0.07), n);
	vec3 dry = mix(vec3(0.285, 0.25, 0.115), vec3(0.35, 0.30, 0.145), n);
	vec3 earth = vec3(0.31, 0.23, 0.14) * (0.8 + n * 0.4);
	Top t = look(GRASS, uv, dx, dy, grass);
	lay(t, smoothstep(0.3, 0.7, s.r), MEADOW, uv, dx, dy, rich);
	lay(t, smoothstep(0.2, 0.95, s.g + fray * 0.5) * 0.92, STRAW, uv, dx, dy, dry);
	lay(t, smoothstep(0.66, 0.88, wide * 0.5 + n * 0.5 + fray * 0.2) * 0.75 * (1.0 - s.r), EARTH, uv, dx, dy, earth * 0.8);   // worn spots
	lay(t, smoothstep(0.25, 0.75, l.g), FLOOR, uv, dx, dy, vec3(0.135, 0.115, 0.055) * (0.75 + n * 0.5));
	lay(t, smoothstep(0.25, 0.9, l.a + fray * 0.35), EARTH, uv, dx, dy, earth);
	lay(t, smoothstep(0.3, 0.75, l.b), CRAG, uv, dx, dy, vec3(0.28, 0.26, 0.225));
	vec2 rise = vec2(0.0);
	float wall = 0.0;
	if (hilly) {
		rise = climb(at);
		float steep = length(rise);
		lay(t, smoothstep(0.42, 0.75, steep + fray * 0.25) * 0.8, EARTH, uv, dx, dy, earth * 0.85);   // the grass thins out
		wall = smoothstep(0.55, 0.95, steep + fray * 0.35);
		if (wall > 0.004) {   // rock seen from the side: laid on along the wall, in beds
			vec2 w = rise * rise / max(steep * steep, 0.0001);
			vec2 ua = vec2(at.y, high) / 6.0;
			vec2 ub = vec2(at.x, high) / 6.0;
			float bed = high * 0.55 + (n - 0.5) * 2.2 + (wide - 0.5) * 3.0;
			vec3 stone = mix(vec3(0.25, 0.215, 0.175), vec3(0.36, 0.31, 0.245), smoothstep(0.25, 0.75, texture(noise, vec2(bed * 0.17, 0.31)).r));
			stone *= 0.72 + 0.4 * smoothstep(0.0, 0.35, fract(bed)) * (0.75 + 0.5 * n);
			Top a = look(CRAG, ua, dFdx(ua), dFdy(ua), stone);
			Top b = look(CRAG, ub, dFdx(ub), dFdy(ub), stone);
			t.c = mix(t.c, a.c * w.x + b.c * w.y, wall);
			t.slope = mix(t.slope, (a.slope * w.x + b.slope * w.y) * 1.3, wall);
			t.h = mix(t.h, a.h * w.x + b.h * w.y, wall);
		}
	}
	// The bank: earth, then shingle, wet where the river reaches.
	lay(t, smoothstep(0.02, 0.2, l.r), EARTH, uv, dx, dy, vec3(0.33, 0.265, 0.17));
	lay(t, smoothstep(0.12, 0.36, l.r), SHINGLE, uv * 1.3, dx * 1.3, dy * 1.3, vec3(0.33, 0.29, 0.21));
	float wet = smoothstep(0.32, 0.46, l.r);
	t.c *= mix(1.0, 0.55, wet);
	float burnt = smoothstep(0.3, 0.8, s.b);
	t.c = mix(t.c, vec3(0.035, 0.03, 0.028) * (0.6 + t.h), burnt * 0.88);
	vec3 mark = mix(vec3(0.9, 0.45, 0.2) * 0.25, vec3(0.25, 0.9, 0.2) * 0.45, smoothstep(0.35, 0.65, s.r));
	mark = mix(mark, vec3(0.6, 0.05, 0.03), smoothstep(0.4, 0.75, s.g));
	t.c = mix(t.c, mark, show_soil * 0.5 * (1.0 - smoothstep(0.2, 0.5, l.r + l.g + l.b)));
	ALBEDO = t.c;
	ROUGHNESS = mix(0.95, 0.35, wet);
	SPECULAR = mix(0.2, 0.45, wet);
	vec2 k = vec2(t.slope.x * 0.956 + t.slope.y * 0.292, t.slope.y * 0.956 - t.slope.x * 0.292);   // turned back
	NORMAL = normalize((VIEW_MATRIX * vec4(k.x * 0.8 - rise.x, 1.0, k.y * 0.8 - rise.y, 0.0)).xyz);
}
