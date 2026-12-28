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

void fragment() {
	vec2 p = UV * px; vec2 o = vec2(0.0);
	for (int i = 0; i < 4; i++) { vec4 s = shocks[i]; if (s.w <= 0.0) continue; vec2 d = p - s.xy; float r = length(d); float R = 24.0 + s.z * 210.0 * sqrt(s.w); float k = exp(-pow((r - R) / (15.0 + 16.0 * s.z), 2.0)) * (1.0 - s.z); o -= d / max(r, 1.0) * k * 17.0 * s.w; }
	for (int i = 0; i < 4; i++) { vec4 h = heat[i]; if (h.w <= 0.0) continue; vec2 c = abs(p - h.xy - h.zw * vec2(0.5, 0.35)) - h.zw * vec2(0.5, 0.75); float k = smoothstep(10.0, -40.0, max(c.x, c.y)); o += k * 1.5 * vec2(sin(p.y * 0.16 + TIME * 7.0 + p.x * 0.02), 0.6 * cos(p.x * 0.10 + TIME * 5.0)); }
	vec2 u = SCREEN_UV + o / px; vec3 c = texture(screen, u).rgb;
	if (split > 0.0) { vec2 k = (UV - 0.5) * split * 0.012; c.r = texture(screen, u + k).r; c.b = texture(screen, u - k).b; }
	COLOR = vec4(c + flash.rgb * flash.a, 1.0);
}
