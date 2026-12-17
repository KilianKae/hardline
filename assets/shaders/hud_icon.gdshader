// HUD weapon icons: the dark-metal pickup sprites turned into light
// silhouettes that read on dark panels, keeping a hint of their shading.
// The draw colour (modulate) tints them: white for carried guns, a dim grey
// for empty slots, a player's colour in the kill feed.
shader_type canvas_item;

// In fragment() COLOR already holds texture * draw colour; keep the draw
// colour on its own so the dark texture does not darken the tint.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float l = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
	vec3 shade = mix(vec3(0.62, 0.66, 0.72), vec3(1.0), smoothstep(0.06, 0.40, l));
	COLOR = vec4(shade * tint.rgb, tex.a * tint.a);
}
