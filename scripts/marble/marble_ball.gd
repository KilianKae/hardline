class_name MarbleBall
extends Node3D
## One marble as drawn: a glossy sphere with a procedural pattern (a shader:
## swirl, stripes, spots or clear glass) in the player's colour, rolling by
## its own velocity, a name tag, and a ring under your own marble. Where it
## is comes from marble.gd (the host's state, a prediction, or dead
## reckoning); this node only draws.

const SHADER := """
shader_type spatial;
render_mode blend_mix, cull_back;
uniform vec4 base : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform int pattern = 0;
uniform float ghost = 0.0;
uniform float flash = 0.0;
varying vec3 n_obj;
void vertex() {
	n_obj = normalize(VERTEX);
}
void fragment() {
	vec3 n = n_obj;
	vec3 c = base.rgb;
	float a = 1.0;
	float band = 0.0;
	if (pattern == 0) {
		// Swirl: a twisted ribbon round the marble.
		float ang = atan(n.z, n.x);
		band = smoothstep(0.55, 0.75, sin(ang * 2.0 + n.y * 5.0));
		c = mix(c, vec3(1.0), band * 0.85);
	} else if (pattern == 1) {
		band = smoothstep(0.3, 0.45, abs(sin(n.y * 7.0)));
		c = mix(c * 0.45, c, band);
	} else if (pattern == 2) {
		float s = sin(n.x * 9.0) * sin(n.y * 9.0) * sin(n.z * 9.0);
		band = smoothstep(0.25, 0.4, s);
		c = mix(c, vec3(1.0, 0.98, 0.9), band);
	} else {
		// Glass: clear with a coloured core.
		float core = smoothstep(0.2, 0.9, abs(sin(atan(n.z, n.x) * 3.0 + n.y * 3.0)));
		c = mix(c * 1.2, vec3(1.0), 0.15 * core);
		a = 0.55 + 0.35 * core;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	c = mix(c, vec3(1.0), flash * 0.45);
	ALBEDO = c;
	ROUGHNESS = 0.12;
	METALLIC = 0.05;
	SPECULAR = 0.8;
	EMISSION = c * 0.06 + vec3(fres * 0.25) + vec3(flash * 0.5);
	ALPHA = a * (1.0 - ghost * 0.55);
}
"""

static var _shader: Shader

var id := 0
var pname := ""
var color := Color.WHITE
var color_index := 0
var pattern := 0
## This machine's player number (0 = P1), -1 for everyone else.
var local_slot := -1
var _mesh: MeshInstance3D
var _mat: ShaderMaterial
var _tag: Label3D
var _ring: MeshInstance3D
var _marker: Label3D
var _shadow_disc: MeshInstance3D
var _shadow_disc_mat: StandardMaterial3D
var _t := 0.0
var _flash := 0.0
## Its tag would overprint one in front: the tag fades out.
var crowded := false
## Squash on a knock: the axis it was hit along and how much.
var _squash_dir := Vector3.RIGHT
var _squash := 0.0

func setup(p_id: int, p_name: String, col: int, pat: int, slot := -1) -> MarbleBall:
	id = p_id
	pname = p_name
	local_slot = slot
	_build()
	set_look(col, pat)
	return self

func _build() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	_mesh = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = MarblePhysics.RADIUS
	sphere.height = MarblePhysics.RADIUS * 2.0
	sphere.radial_segments = 28
	sphere.rings = 14
	_mesh.mesh = sphere
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mesh.material_override = _mat
	add_child(_mesh)
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.fixed_size = true
	_tag.pixel_size = 0.0018
	_tag.font_size = 26
	_tag.outline_size = 12
	_tag.font = UiTheme.bold_font()
	_tag.position = Vector3(0, 0.95, 0)
	# Over every marble, not sorted in among them: other balls in a pack
	# cut the names in half (audit 2).
	_tag.render_priority = 20
	_tag.outline_render_priority = 19
	add_child(_tag)
	if local_slot >= 0:
		# Your own marble: a marker over it and a ring under it.
		_marker = Label3D.new()
		_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_marker.no_depth_test = true
		_marker.fixed_size = true
		_marker.pixel_size = 0.0018
		_marker.font_size = 34
		_marker.outline_size = 10
		_marker.font = UiTheme.display_font()
		_marker.text = "▼"
		_marker.position = Vector3(0, 1.0, 0)
		_marker.render_priority = 22
		_marker.outline_render_priority = 21
		add_child(_marker)
		_ring = MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.58
		torus.outer_radius = 0.8
		torus.rings = 24
		_ring.mesh = torus
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = Color(1, 1, 1, 0.8)
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ring.mesh.surface_set_material(0, rm)
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ring)
	# Soft ground-projected contact shadow disc (skipped on SumoBall which owns _blob).
	if not has_method("show_sumo"):
		_shadow_disc_mat = StandardMaterial3D.new()
		_shadow_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shadow_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0.55))
		g.set_color(1, Color(0, 0, 0, 0.0))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		_shadow_disc_mat.albedo_texture = gt
		_shadow_disc = MeshInstance3D.new()
		var quad := PlaneMesh.new()
		quad.size = Vector2(1.5, 1.5)
		_shadow_disc.mesh = quad
		_shadow_disc.material_override = _shadow_disc_mat
		_shadow_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shadow_disc.top_level = true
		add_child(_shadow_disc)

func set_look(col: int, pat: int) -> void:
	color_index = clampi(col, 0, Player.COLORS.size() - 1)
	color = Player.COLORS[color_index]
	pattern = clampi(pat, 0, MarbleConfig.PATTERNS.size() - 1)
	_mat.set_shader_parameter("base", color)
	_mat.set_shader_parameter("pattern", pattern)
	_tag.text = pname
	# A thick, near-opaque dark outline: pale tags faded on the pale
	# lagoon and glacier skies (audit 4).
	_tag.modulate = color.lightened(0.3)
	_tag.outline_modulate = Color(0.02, 0.02, 0.05, 0.95)
	if _ring != null:
		var rm := _ring.mesh.surface_get_material(0) as StandardMaterial3D
		rm.albedo_color = Color(color.lightened(0.4), 0.9)
		_marker.modulate = color.lightened(0.3)
		_marker.outline_modulate = Color(0, 0, 0, 0.8)

## Where the name tag sits (world), and whether it shows at all.
func tag_point() -> Vector3:
	return _tag.global_position

func tag_shown() -> bool:
	return _tag.visible

## Name tags: everyone else's, or every marble's on split screen.
func show_tag(on: bool) -> void:
	_tag.visible = on
	if _marker != null and on:
		_tag.position.y = 1.45

## A knock: a white flash and a quick squash along `along` (world).
func hit(power: float, along: Vector3) -> void:
	# Soft bumps barely glint; a real slam flashes white.
	_flash = maxf(_flash, clampf((power - 2.0) / 7.0, 0.12, 0.9))
	var a := Vector3(along.x, 0.0, along.z)
	if a.length() > 0.01:
		_squash_dir = a.normalized()
		_squash = clampf(power / 30.0, 0.08, 0.22)

## Draws the marble at `pos` rolling with `vel` (horizontal roll only).
## `ground_y` is the course floor height under the marble (-INF: directly beneath).
func show_state(pos: Vector3, vel: Vector3, ghost: float, falling: bool, dt: float, ground_y := -INF) -> void:
	_t += dt
	position = pos
	var hv := Vector3(vel.x, 0.0, vel.z)
	var sp := hv.length()
	if sp > 0.05 and dt > 0.0:
		var axis := Vector3.UP.cross(hv / sp)
		_mesh.basis = (Basis(axis, sp / MarblePhysics.RADIUS * dt) * _mesh.basis).orthonormalized()
	var blink := 0.0
	if ghost > 0.0:
		blink = 0.5 + 0.5 * sin(_t * 24.0)
	_mat.set_shader_parameter("ghost", blink)
	_flash = maxf(0.0, _flash - dt * 6.0)
	_mat.set_shader_parameter("flash", _flash)
	# The squash rides on this node's scale (the mesh keeps its roll).
	_squash = maxf(0.0, _squash - dt * 1.6)
	if _squash > 0.001:
		var d := _squash_dir
		var side := Vector3.UP.cross(d).normalized()
		var sq := Basis(d, Vector3.UP, side) * Basis.from_scale(Vector3(1.0 - _squash, 1.0 + _squash * 0.4, 1.0 + _squash * 0.5)) * Basis(d, Vector3.UP, side).transposed()
		_mesh.transform.basis = sq * _mesh.basis.orthonormalized()
	else:
		_mesh.basis = _mesh.basis.orthonormalized()
	if _ring != null:
		_ring.visible = not falling
		_ring.global_position = pos + Vector3(0, -MarblePhysics.RADIUS + 0.04, 0)
		_ring.global_basis = Basis.IDENTITY
		var pulse := 1.0 + 0.06 * sin(_t * 5.0)
		_ring.scale = Vector3(pulse, 1.0, pulse)
	if _shadow_disc != null:
		var gy := ground_y if ground_y > -9999.0 else (pos.y - MarblePhysics.RADIUS)
		var h := pos.y - MarblePhysics.RADIUS - gy
		var on_surface := not falling and h >= -0.45 and h < 4.5
		_shadow_disc.visible = on_surface
		if on_surface:
			var hc := maxf(0.0, h)
			_shadow_disc.global_position = Vector3(pos.x, gy + 0.03, pos.z)
			var bs := 1.0 - clampf(hc / 4.5, 0.0, 0.65)
			_shadow_disc.scale = Vector3(bs, 1.0, bs)
			_shadow_disc_mat.albedo_color = Color(1, 1, 1, 1.0 - clampf(hc / 4.5, 0.0, 0.72))
	# Crowded tags go (see Marble._declutter_tags), quickly but not in a blink.
	var want := 0.0 if crowded else (0.35 if falling else 0.9)
	_tag.modulate.a = move_toward(_tag.modulate.a, want, dt * (10.0 if want < _tag.modulate.a else 4.0))
	_tag.outline_modulate.a = 0.95 * _tag.modulate.a / 0.9
	if _marker != null:
		_marker.position.y = 1.0 + 0.08 * sin(_t * 6.0)
