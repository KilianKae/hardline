shader_type spatial;
// Feudline's soldiers and buildings. Vertex colours are the paint; alpha 0 marks cloth in the side's
// colour. UV.x tells what moves: 1 / 2 legs, 3 weapon arm, 4 cloth in the wind, 5 / 6 a horse's legs.
// INSTANCE_CUSTOM: step phase, walk 0-1, strike 0-1, side + 0.49 * flash.
render_mode cull_disabled;
// Linear, in the order of FeudView.SIDE_COLORS.
const vec3 CLOTH[6] = vec3[](vec3(0.013, 0.068, 0.393), vec3(0.393, 0.013, 0.010), vec3(0.006, 0.300, 0.230),
	vec3(0.560, 0.180, 0.008), vec3(0.170, 0.045, 0.420), vec3(0.500, 0.050, 0.240));
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform bool crowd = true;
uniform int side = 0;
uniform float flash = 0.0;
uniform float ghost = 0.0;
uniform vec3 ghost_color : source_color = vec3(0.4, 1.0, 0.5);
varying flat vec3 cloth;
varying flat float lit;
varying vec3 at;
varying vec3 way;
varying float foot;

void vertex() {
	float w = crowd ? INSTANCE_CUSTOM.w : float(side);
	cloth = CLOTH[clamp(int(w), 0, 5)];
	lit = crowd ? fract(w) * 2.04 : flash;
	float part = UV.x;
	foot = smoothstep(-0.2, crowd ? 1.3 : 1.6, VERTEX.y);
	if (crowd) {
		float phase = INSTANCE_CUSTOM.x;
		float walk = INSTANCE_CUSTOM.y;
		float strike = INSTANCE_CUSTOM.z;
		float s = sin(phase);
		if (part > 0.5 && part < 2.5) {
			float k = part < 1.5 ? 1.0 : -1.0;
			VERTEX.z += s * k * walk * 0.32 * clamp(0.8 - VERTEX.y, 0.0, 0.8) / 0.8;
		} else if (part > 4.5) {
			float k = part < 5.5 ? 1.0 : -1.0;
			VERTEX.z += s * k * walk * 0.55 * clamp(1.1 - VERTEX.y, 0.0, 1.1);
		} else {
			VERTEX.y += abs(cos(phase)) * walk * 0.07;
		}
		if (part > 2.5 && part < 3.5) {
			VERTEX.z += strike * 0.65;
			VERTEX.y -= strike * 0.15 * VERTEX.y;
		}
	}
	if (part > 3.5 && part < 4.5) {
		VERTEX.x += sin(TIME * 4.0 + UV.y * 5.0 + NODE_POSITION_WORLD.x) * 0.14 * UV.y;
	}
	at = crowd ? VERTEX : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	way = crowd ? NORMAL : (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 c = COLOR.a < 0.5 ? cloth * (0.55 + 0.9 * max(COLOR.r, 0.0)) : pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	// Worn, not painted: grain from three sides, darker towards the ground.
	float grain;
	if (crowd) {   // hundreds of small men: one look at the noise has to do
		grain = texture(noise, vec2(at.x + at.z, at.y * 0.45 + at.z * 0.3) * 1.1).r;
	} else {
		vec3 w = pow(abs(normalize(way)), vec3(4.0));
		w /= w.x + w.y + w.z;
		const vec2 LONG = vec2(0.7, 0.245);
		grain = texture(noise, at.zy * LONG).r * w.x + texture(noise, at.xz * 0.7).r * w.y + texture(noise, at.xy * LONG).r * w.z;
	}
	c *= (0.68 + 0.64 * grain) * mix(0.62, 1.05, foot);
	ALBEDO = mix(c, vec3(1.0), clamp(lit, 0.0, 1.0) * 0.6);
	ROUGHNESS = 0.85;
	if (ghost > 0.0) {
		ALBEDO = mix(ALBEDO, ghost_color, 0.6);
		EMISSION = ghost_color * 0.35;
	}
}
