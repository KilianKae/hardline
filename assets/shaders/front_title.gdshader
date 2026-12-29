// Turns a label's flat gold into struck metal: light above, a dark waist, a warm glow below.
shader_type canvas_item;

uniform float top = 0.0;
uniform float bottom = 60.0;
varying float y;

void vertex() { y = clamp((VERTEX.y - top) / (bottom - top), 0.0, 1.0); }

void fragment() {
	vec3 g = mix(vec3(1.0, 0.96, 0.76), vec3(0.98, 0.76, 0.28), smoothstep(0.0, 0.48, y));
	g = mix(g, vec3(0.62, 0.34, 0.08), smoothstep(0.47, 0.55, y) * 0.85);
	g = mix(g, vec3(1.0, 0.80, 0.34), smoothstep(0.55, 1.0, y));
	float letter = smoothstep(0.3, 0.7, max(COLOR.r, COLOR.g)); // the outline stays dark
	COLOR.rgb = mix(COLOR.rgb, g, letter);
}
