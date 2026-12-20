shader_type spatial;
// Tiltline's steel ball: a polished bearing ball mirrors what is round it,
// and here that is always the same machine. So the reflection is drawn from
// a small model of it instead of the room's sky (which is tinted for mood):
// the playfield's lamp tube above and in front (a bright streak), the lit
// arcade behind the player, the dark cabinet sides, the navy board behind
// and the floor below. The ball reads as silver on any board, under any
// lighting, at every machine in the row.
//
// `shade` darkens it as it drops into a hole (1 = on the rod, 0 = gone).

render_mode unshaded, cull_back;

uniform float shade = 1.0;
uniform vec3 board_col : source_color = vec3(0.05, 0.07, 0.16);
uniform vec3 room_col : source_color = vec3(0.72, 0.7, 0.76);
uniform vec3 lamp_col : source_color = vec3(1.0, 0.96, 0.88);
uniform float lamp_energy = 3.2;

varying vec3 w_normal;
varying vec3 w_pos;

void vertex() {
	w_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 env(vec3 r) {
	// Below: the dark floor and control panel; level: the lit arcade behind
	// the player; above: the cabinet's dim header.
	vec3 c = mix(vec3(0.05, 0.045, 0.055), room_col, smoothstep(-0.7, -0.05, r.y));
	c = mix(c, vec3(0.16, 0.15, 0.18), smoothstep(0.4, 0.85, r.y));
	// Behind the ball: the enamel board fills that half of the world.
	c = mix(c, board_col, smoothstep(0.05, -0.4, r.z));
	// The cabinet's black sides to the left and right.
	c *= mix(1.0, 0.3, smoothstep(0.55, 0.95, abs(r.x)));
	// The lamp tube: a long horizontal streak up and in front.
	float tube = exp(-pow((r.y - 0.62) / 0.07, 2.0)) * smoothstep(-0.05, 0.25, r.z) * (1.0 - smoothstep(0.5, 0.85, abs(r.x)));
	c += lamp_col * tube * lamp_energy;
	return c;
}

void fragment() {
	vec3 n = normalize(w_normal);
	vec3 v = normalize(CAMERA_POSITION_WORLD - w_pos);
	vec3 r = reflect(-v, n);
	// Steel's reflectance rises a little toward grazing angles.
	float f = 0.62 + 0.38 * pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 4.0);
	vec3 c = env(r) * f * vec3(0.96, 0.97, 1.0);
	ALBEDO = c * shade;
}
