// The last pass over Frontline's battlefield: shockwaves bend the picture, wildfire makes
// the air shimmer, big hits split the colours for a moment.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 px = vec2(1280.0, 720.0);
uniform vec4 shocks[4];   // x, y, age 0..1, strength
uniform vec4 heat[4];     // lane rects with a fire burning, w = 0: none
uniform float split = 0.0;
uniform vec4 flash = vec4(0.0);
uniform int act = -1;     // a campaign's act: its light lies on the whole table

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

// Embers that rise, mist lit by the moon, ash that falls.
vec3 air(vec2 p, vec3 c) {
	float t = TIME;
	if (act == 1) {
		float m = sin(p.x * 0.004 + t * 0.11 + 1.7 * sin(p.y * 0.006 - t * 0.07)) * sin(p.x * 0.0023 - t * 0.08 + p.y * 0.005);
		return c + vec3(0.05, 0.085, 0.13) * smoothstep(0.15, 0.95, m);
	}
	float way = act == 0 ? 26.0 : -20.0; float cell = act == 0 ? 120.0 : 84.0;
	vec2 q = p + vec2(18.0 * sin(t * 0.5 + p.y * 0.01), t * way); vec2 id = floor(q / cell); float r = hash(id);
	vec2 at = (vec2(hash(id + 3.1), hash(id + 7.7)) * 0.7 + 0.15) * cell; float d = length(q - id * cell - at);
	float k = smoothstep(act == 0 ? 2.4 : 2.9, 0.4, d) * step(0.45, r) * (0.55 + 0.45 * sin(t * (1.0 + 2.0 * r) + r * 40.0));
	return act == 0 ? c + vec3(1.1, 0.42, 0.10) * k * 0.75 : mix(c, vec3(0.62, 0.52, 0.72), k * 0.5);
}

void fragment() {
	vec2 p = UV * px; vec2 o = vec2(0.0);
	for (int i = 0; i < 4; i++) { vec4 s = shocks[i]; if (s.w <= 0.0) continue; vec2 d = p - s.xy; float r = length(d); float R = 24.0 + s.z * 210.0 * sqrt(s.w); float k = exp(-pow((r - R) / (15.0 + 16.0 * s.z), 2.0)) * (1.0 - s.z); o -= d / max(r, 1.0) * k * 17.0 * s.w; }
	for (int i = 0; i < 4; i++) { vec4 h = heat[i]; if (h.w <= 0.0) continue; vec2 c = abs(p - h.xy - h.zw * vec2(0.5, 0.35)) - h.zw * vec2(0.5, 0.75); float k = smoothstep(10.0, -40.0, max(c.x, c.y)); o += k * 1.5 * vec2(sin(p.y * 0.16 + TIME * 7.0 + p.x * 0.02), 0.6 * cos(p.x * 0.10 + TIME * 5.0)); }
	vec2 u = SCREEN_UV + o / px; vec3 c = texture(screen, u).rgb;
	if (split > 0.0) { vec2 k = (UV - 0.5) * split * 0.012; c.r = texture(screen, u + k).r; c.b = texture(screen, u - k).b; }
	if (act >= 0) {
		c = air(p, c);
		float l = dot(c, vec3(0.3, 0.59, 0.11)); vec2 v = UV - vec2(0.5, 0.46); float edge = smoothstep(0.30, 0.85, length(v * vec2(1.0, 0.92)) * 1.25);
		vec3 tint = act == 0 ? vec3(1.07, 0.98, 0.88) : (act == 1 ? vec3(0.76, 0.93, 1.20) : vec3(1.0, 0.81, 1.15));
		// Bright cards keep their colours, the ground and the shadows take the light.
		float k = (act == 0 ? 0.6 : 0.9) * (1.0 - 0.72 * smoothstep(0.16, 0.5, l));
		c = mix(c, mix(vec3(l), c, act == 0 ? 1.0 : 0.84) * tint, k) * (1.0 - edge * (act == 0 ? 0.25 : 0.42));
	}
	COLOR = vec4(c + flash.rgb * flash.a, 1.0);
}
