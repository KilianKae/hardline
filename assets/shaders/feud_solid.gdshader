shader_type spatial;
// Trees, rocks and ploughed soil: the paint is the vertex colour (sRGB), roughened by noise laid on from three sides,
// darker at the foot. leafy: every tree a hue of its own, light through the leaves, a slow sway.
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float leafy = 0.0;
uniform float tall = 4.0;
uniform float moss = 0.0;
varying vec3 at;
varying vec3 way;
varying float up;
varying flat float hue;

void vertex() {
	up = clamp(VERTEX.y / tall, 0.0, 1.0);
	vec3 o = MODEL_MATRIX[3].xyz;
	hue = fract(sin(dot(o.xz, vec2(12.9, 78.2))) * 43758.5);
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	way = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	VERTEX.x += leafy * up * up * sin(TIME * 1.3 + o.x * 0.25 + o.z * 0.2) * 0.12;
}

float rough(float s) {
	vec3 w = pow(abs(way), vec3(4.0));
	w /= w.x + w.y + w.z;
	return texture(noise, at.zy * s).r * w.x + texture(noise, at.xz * s).r * w.y + texture(noise, at.xy * s).r * w.z;
}

void fragment() {
	vec3 c = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	float fine;
	float d;
	if (leafy > 0.5) {   // whole forests: one look at the noise has to do
		fine = texture(noise, at.xz * 1.3 + at.y * vec2(0.9, 0.7)).r;
		d = fine;
	} else {
		fine = rough(1.9);
		d = rough(0.45) * 0.6 + fine * 0.4;
	}
	c *= (0.55 + d * 0.95) * mix(0.55, 1.12, smoothstep(0.0, 0.8, up));
	c *= mix(vec3(1.0), mix(vec3(0.85, 0.95, 0.9), vec3(1.2, 1.06, 0.78), hue), leafy);
	c = mix(c, vec3(0.10, 0.15, 0.04), moss * smoothstep(0.72, 0.95, way.y) * smoothstep(0.35, 0.8, d) * 0.6);
	ALBEDO = c;
	BACKLIGHT = c * 0.6 * clamp(up, 0.0, 1.0) * leafy;
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(fine - 0.5, 0.0, d - 0.5, 0.0)).xyz * 0.7);
}
