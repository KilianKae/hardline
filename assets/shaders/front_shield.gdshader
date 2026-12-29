// The dome over a shielded Frontline unit: glass with a honeycomb that lights up where it
// is struck, and breaks into cells.
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

uniform float amount = 0.0;   // 0 none, 1 standing
uniform float hit = 0.0;      // 1 just struck, fades
uniform float shatter = 0.0;  // 0 whole, 1 gone
uniform vec3 tint = vec3(0.25, 0.62, 1.0);
uniform vec2 px = vec2(136.0);
uniform vec2 gem = vec2(-33.0, -37.0); // the Power's stone, from the middle

float h1(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

void fragment() {
	vec2 p = (UV - 0.5) * 2.0; vec2 q = p / vec2(0.84, 0.86);
	float r = pow(pow(abs(q.x), 4.2) + pow(abs(q.y), 4.2), 1.0 / 4.2);
	float z = sqrt(max(0.0, 1.0 - r * r)); vec2 s = q * (1.0 + 0.55 * (1.0 - z)) * 4.6;
	vec2 k = vec2(1.0, 1.7320508); vec2 a = mod(s, k) - k * 0.5; vec2 b = mod(s - k * 0.5, k) - k * 0.5; vec2 g = dot(a, a) < dot(b, b) ? a : b; vec2 id = s - g;
	vec2 ag = abs(g); float hx = 0.5 - max(dot(ag, normalize(k)), ag.x); float cell = smoothstep(0.055, 0.0, hx);
	float in_d = smoothstep(1.0, 0.97, r); float rnd = h1(floor(id * 7.0 + 0.5));
	float rise = smoothstep(-0.15, 0.10, amount * 2.4 - 1.2 + p.y); float gone = step(shatter * 1.1, rnd * 0.85 + 0.12);
	float fres = pow(clamp(r, 0.0, 1.0), 9.0); float wave = exp(-pow((r - (1.0 - hit) * 1.25) * 6.0, 2.0)) * hit;
	float sweep = pow(0.5 + 0.5 * sin((q.x + q.y * 0.6) * 2.2 - TIME * 1.4), 26.0);
	float shine = smoothstep(0.24, 0.0, length((q - vec2(-0.42, -0.60)) * vec2(0.75, 1.9)));
	// The light stays at the rim: the portrait shows through, and the Power's stone is spared.
	float body = 0.15 + 0.85 * smoothstep(0.55, 0.95, r);
	vec3 e = tint * (0.62 * fres + cell * ((0.03 + 0.16 * r + 0.24 * sweep) * body + 2.6 * wave + 2.2 * shatter) + 1.4 * wave) + vec3(0.75, 0.90, 1.05) * (0.10 * shine + 0.70 * smoothstep(0.045, 0.0, abs(r - 0.975)));
	e *= mix(smoothstep(17.0, 23.0, length(p * px * 0.5 - gem)), 1.0, max(hit, shatter));
	e += (tint + 0.4) * 1.6 * smoothstep(0.10, 0.0, abs(amount * 2.4 - 1.2 + p.y)) * step(amount, 0.98);
	float al = in_d * rise * gone * step(0.001, amount) * (1.0 - shatter * 0.5);
	COLOR = vec4(e * al, al * 0.16 * fres);
}
