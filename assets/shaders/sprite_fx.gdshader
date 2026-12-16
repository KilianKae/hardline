// Player sprites (body, head, gun): a dark outline for readability and a
// white hit flash. `flash` is tweened 1 -> 0 by player.gd (~90 ms).
shader_type canvas_item;

uniform float flash : hint_range(0.0, 1.0) = 0.0;
// Flash colour; above 1 so it still reads white under the dark ambient.
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_boost = 2.4;
// Outline thickness in texels (0 = none) and colour.
uniform float outline_px = 0.0;
uniform vec4 outline_color : source_color = vec4(0.02, 0.025, 0.04, 1.0);

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec4 c = tex * COLOR;
	if (outline_px > 0.0) {
		vec2 o = TEXTURE_PIXEL_SIZE * outline_px;
		vec2 d = o * 0.7071;
		float a = texture(TEXTURE, UV + vec2(o.x, 0.0)).a;
		a = max(a, texture(TEXTURE, UV - vec2(o.x, 0.0)).a);
		a = max(a, texture(TEXTURE, UV + vec2(0.0, o.y)).a);
		a = max(a, texture(TEXTURE, UV - vec2(0.0, o.y)).a);
		a = max(a, texture(TEXTURE, UV + d).a);
		a = max(a, texture(TEXTURE, UV - d).a);
		a = max(a, texture(TEXTURE, UV + vec2(d.x, -d.y)).a);
		a = max(a, texture(TEXTURE, UV + vec2(-d.x, d.y)).a);
		float edge = a * outline_color.a * COLOR.a;
		float out_a = c.a + edge * (1.0 - c.a);
		vec3 rgb = (c.rgb * c.a + outline_color.rgb * edge * (1.0 - c.a)) / max(out_a, 0.0001);
		c = vec4(rgb, out_a);
	}
	c.rgb = mix(c.rgb, flash_color.rgb * flash_boost, flash);
	COLOR = c;
}
