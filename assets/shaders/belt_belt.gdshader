shader_type canvas_item;
// Beltline's conveyor tile (scripts/belt/belt_view.gd). Drawn as a unit quad
// turned so the belt runs right. The vertex colour says what kind it is:
// red 0 straight, 1 a curve in from the bottom; blue 1: mirrored curve (in
// from the top); green: this belt's team trim (0 blue, 1 red).
uniform float speed = 2.5;
varying flat vec3 kind;

void vertex() {
	kind = COLOR.rgb;
}

void fragment() {
	vec2 p = UV;
	float across; // 0 in the middle, 1 at the rail
	float along;
	if (kind.r > 0.5) {
		if (kind.b > 0.5) {
			p.y = 1.0 - p.y;
		}
		vec2 d = vec2(1.0, 1.0) - p;
		float r = length(d);
		across = abs(r - 0.5) * 2.0;
		along = atan(d.y, d.x) / 1.5708;
	} else {
		across = abs(p.y - 0.5) * 2.0;
		along = p.x;
	}
	float body = 1.0 - smoothstep(0.84, 0.88, across);
	float rail = smoothstep(0.66, 0.70, across) * body;
	float ch = fract(along * 2.0 - TIME * speed * 2.0 + across * 0.45);
	float mark = smoothstep(0.0, 0.08, ch) * (1.0 - smoothstep(0.26, 0.34, ch)) * (1.0 - smoothstep(0.5, 0.56, across));
	vec3 trim = mix(vec3(0.17, 0.40, 0.62), vec3(0.62, 0.22, 0.18), kind.g);
	vec3 c = mix(vec3(0.115, 0.13, 0.155), vec3(0.235, 0.265, 0.31), mark);
	c = mix(c, trim, rail);
	c = mix(c, trim * 1.5, rail * (1.0 - smoothstep(0.70, 0.75, across)));
	COLOR = vec4(c, body);
}
