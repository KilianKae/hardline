shader_type spatial;
// The valley: grass, woods floor, rock, river bed and roads from `land`, soil from `soil`.
uniform sampler2D land : filter_linear, repeat_disable;   // r water, g woods, b rock, a road
uniform sampler2D soil : filter_linear, repeat_disable;   // r rich, g barren, b scorched
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec2 size = vec2(224.0, 144.0);
uniform float show_soil = 0.0;    // 1 while placing a farm
varying vec2 at;

// Bends the 2 m tiles into natural edges.
vec2 bent(vec2 p) {
	return p + (texture(noise, p * 0.011).rg - 0.5) * 5.0 + (texture(noise, p * 0.05).gr - 0.5) * 2.5;
}

void vertex() {
	at = VERTEX.xz;
	vec4 l = texture(land, bent(at) / size);
	VERTEX.y = -1.5 * smoothstep(0.3, 0.8, l.r) + (texture(noise, at * 0.013).r - 0.5) * 0.35 * (1.0 - l.r);
	VERTEX.y += 0.5 * smoothstep(0.4, 1.0, l.b);
}

void fragment() {
	vec2 wob = bent(at) - at;
	vec4 l = texture(land, (at + wob) / size);
	vec4 s = texture(soil, (at + wob) / size);
	float n = texture(noise, at * 0.035).r;
	float fine = texture(noise, at * 0.31).r;
	vec3 grass = mix(vec3(0.16, 0.235, 0.065), vec3(0.27, 0.33, 0.10), n) * (0.75 + fine * 0.5);
	vec3 rich = mix(vec3(0.075, 0.20, 0.045), vec3(0.13, 0.29, 0.07), n) * (0.75 + fine * 0.5);
	vec3 dry = mix(vec3(0.36, 0.31, 0.17), vec3(0.45, 0.38, 0.22), n) * (0.8 + fine * 0.4);
	vec3 c = mix(grass, rich, smoothstep(0.35, 0.65, s.r));
	c = mix(c, dry, smoothstep(0.4, 0.75, s.g) * 0.8);
	// Flowers where the soil is best.
	float dots = step(0.79, texture(noise, at * 0.83).r) * smoothstep(0.6, 0.8, s.r);
	c = mix(c, vec3(0.75, 0.62, 0.25), dots * 0.5);
	c = mix(c, vec3(0.12, 0.13, 0.05) * (0.7 + fine * 0.6), smoothstep(0.3, 0.7, l.g));
	c = mix(c, vec3(0.30, 0.28, 0.25) * (0.6 + fine * 0.8), smoothstep(0.35, 0.7, l.b));
	c = mix(c, vec3(0.36, 0.27, 0.16) * (0.75 + fine * 0.5), smoothstep(0.35, 0.75, l.a) * 0.75);
	c = mix(c, vec3(0.33, 0.28, 0.18) * (0.7 + fine * 0.5), smoothstep(0.15, 0.45, l.r));
	c = mix(c, vec3(0.035, 0.03, 0.028), smoothstep(0.3, 0.8, s.b) * 0.85);
	vec3 mark = mix(vec3(0.9, 0.45, 0.2) * 0.25, vec3(0.25, 0.9, 0.2) * 0.45, smoothstep(0.35, 0.65, s.r));
	mark = mix(mark, vec3(0.6, 0.05, 0.03), smoothstep(0.4, 0.75, s.g));
	c = mix(c, mark, show_soil * 0.5 * (1.0 - smoothstep(0.2, 0.5, l.r + l.g + l.b)));
	ALBEDO = c;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
