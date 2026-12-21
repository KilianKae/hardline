class_name PullStage
extends RefCounted
## Timberline's world around the tower: a sawn tree stump for a table at
## the treeline at dusk, pines and mountains fading into the haze, a low
## warm sun for long shadows (the gap above a loose block shows) and a
## lantern. Everything is generated here: meshes, shaders, sky.

const TIMBER := preload("res://assets/pull/timber.gdshader")
const STUMP_R := PullTower.STUMP_R
const STUMP_TOP := 0.0

static var _block_mat: ShaderMaterial

## The shared block material (per-block looks are instance uniforms).
static func block_material() -> ShaderMaterial:
	if _block_mat == null:
		_block_mat = ShaderMaterial.new()
		_block_mat.shader = TIMBER
	return _block_mat

## PullTower look callback: a box with the timber shader.
static func dress_block(mi: MeshInstance3D, i: int, size: Vector3) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = block_material()
	mi.set_instance_shader_parameter("seed", float(i) * 1.618 + 0.37)
	mi.set_instance_shader_parameter("size", size)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

static func build(root: Node3D, with_light := true) -> Dictionary:
	var env := WorldEnvironment.new()
	env.environment = _environment()
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.78, 0.55)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.rotation_degrees = Vector3(-28.0, -38.0, 0.0)
	root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.55, 0.66, 0.95)
	fill.light_energy = 0.32
	fill.rotation_degrees = Vector3(-35.0, 150.0, 0.0)
	root.add_child(fill)
	var lantern: OmniLight3D = null
	if with_light:
		lantern = OmniLight3D.new()
		lantern.light_color = Color(1.0, 0.66, 0.32)
		lantern.light_energy = 2.2
		lantern.omni_range = 26.0
		lantern.omni_attenuation = 1.4
		lantern.position = Vector3(-7.5, 4.5, 6.0)
		lantern.shadow_enabled = false
		root.add_child(lantern)
		root.add_child(_lantern_mesh(lantern.position))
	root.add_child(_stump())
	root.add_child(_ground())
	root.add_child(_forest())
	root.add_child(_mountains())
	return {"env": env, "sun": sun, "lantern": lantern}

static func _environment() -> Environment:
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.13, 0.17, 0.32)
	sm.sky_horizon_color = Color(0.98, 0.62, 0.42)
	sm.sky_curve = 0.12
	sm.ground_bottom_color = Color(0.05, 0.05, 0.06)
	sm.ground_horizon_color = Color(0.5, 0.36, 0.32)
	sm.sun_angle_max = 18.0
	sm.sun_curve = 0.08
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.55
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.05
	e.tonemap_white = 6.0
	e.glow_enabled = true
	e.glow_intensity = 0.35
	e.glow_bloom = 0.04
	e.glow_hdr_threshold = 1.1
	e.ssao_enabled = true
	e.ssao_radius = 1.2
	e.ssao_intensity = 1.6
	e.fog_enabled = true
	e.fog_light_color = Color(0.4, 0.43, 0.54)
	e.fog_density = 0.0048
	e.fog_sky_affect = 0.25
	e.fog_aerial_perspective = 0.25
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.08
	e.adjustment_contrast = 1.04
	return e

# --- The stump ----------------------------------------------------------------------

const STUMP_SHADER := """
shader_type spatial;
uniform float radius = 8.5;
varying vec3 obj;
varying vec3 onorm;
float hash(vec2 p) { p = fract(p * vec2(127.1, 311.7)); p += dot(p, p + 19.19); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y); }
void vertex() { obj = VERTEX; onorm = NORMAL; }
void fragment() {
	float r = length(obj.xz);
	float a = atan(obj.z, obj.x);
	if (onorm.y > 0.5) {
		// Sawn top: growth rings, saw marks, a darker heart, the bark rim.
		float w = vn(vec2(a * 3.0, r * 0.6)) * 0.35;
		float ring = fract((r + w) * 2.2);
		float band = smoothstep(0.0, 0.25, ring) * (1.0 - smoothstep(0.6, 1.0, ring));
		vec3 col = mix(vec3(0.55, 0.38, 0.22), vec3(0.78, 0.6, 0.4), band);
		col *= 0.85 + 0.15 * vn(vec2(obj.x * 0.4 + obj.z * 1.6, obj.z * 0.2) * 4.0);
		col *= mix(0.75, 1.0, smoothstep(0.0, 1.6, r));
		col = mix(col, vec3(0.42, 0.29, 0.18), smoothstep(radius - 0.9, radius - 0.4, r));
		col = mix(col, vec3(0.16, 0.11, 0.08), smoothstep(radius - 0.4, radius - 0.15, r));
		float crack = smoothstep(0.03, 0.0, abs(sin(a * 2.0 + 0.7)) * r * 0.25 - 0.02) * smoothstep(1.0, 4.0, r);
		col *= 1.0 - 0.35 * crack;
		ALBEDO = col;
		ROUGHNESS = 0.8;
	} else {
		// Bark: deep vertical furrows.
		float f = vn(vec2(a * 14.0, obj.y * 1.2)) * 0.7 + vn(vec2(a * 40.0, obj.y * 4.0)) * 0.3;
		vec3 col = mix(vec3(0.09, 0.065, 0.05), vec3(0.3, 0.22, 0.16), f);
		ALBEDO = col;
		ROUGHNESS = 0.95;
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(cos(a), 0.0, sin(a), 0.0)).xyz * (f - 0.5) * 0.6);
	}
}
"""

static func _stump() -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = STUMP_R
	cm.bottom_radius = STUMP_R * 1.18
	cm.height = 7.0
	cm.radial_segments = 64
	cm.rings = 4
	mi.mesh = cm
	mi.position = Vector3(0, STUMP_TOP - 3.5, 0)
	var sh := Shader.new()
	sh.code = STUMP_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("radius", STUMP_R)
	mi.material_override = mat
	n.add_child(mi)
	# Roots spreading into the ground.
	for k in range(6):
		var root := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.9
		rm.bottom_radius = 1.6
		rm.height = 7.0
		rm.radial_segments = 12
		root.mesh = rm
		var a := TAU * k / 6.0 + 0.4
		root.position = Vector3(cos(a) * (STUMP_R + 1.4), -6.0, sin(a) * (STUMP_R + 1.4))
		root.rotation = Vector3(0, -a, 0)
		root.rotate_object_local(Vector3.FORWARD, deg_to_rad(62.0))
		root.material_override = mat
		n.add_child(root)
	return n

static func _ground() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(600, 600)
	mi.mesh = pm
	mi.position = Vector3(0, -7.0, 0)
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 w;
float hash(vec2 p) { p = fract(p * vec2(127.1, 311.7)); p += dot(p, p + 19.19); return fract(p.x * p.y); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y); }
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = vn(w.xz * 0.15) * 0.6 + vn(w.xz * 0.9) * 0.4;
	vec3 moss = mix(vec3(0.07, 0.09, 0.05), vec3(0.16, 0.17, 0.08), n);
	vec3 needles = vec3(0.17, 0.12, 0.07);
	ALBEDO = mix(moss, needles, 0.75 * smoothstep(0.5, 0.85, vn(w.xz * 0.4 + 7.0)));
	ROUGHNESS = 0.95;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mi.material_override = mat
	return mi

## Pines in rings around the clearing: cones on trunks, darker with distance.
static func _forest() -> Node3D:
	var n := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var needle := StandardMaterial3D.new()
	needle.albedo_color = Color(0.08, 0.14, 0.095)
	needle.vertex_color_use_as_albedo = true
	needle.roughness = 0.95
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.12, 0.08, 0.06)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 10
	cone.rings = 1
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.18
	trunk.bottom_radius = 0.28
	trunk.height = 1.0
	trunk.radial_segments = 6
	var mm_c := MultiMesh.new()
	mm_c.transform_format = MultiMesh.TRANSFORM_3D
	mm_c.use_colors = true
	mm_c.mesh = cone
	var mm_t := MultiMesh.new()
	mm_t.transform_format = MultiMesh.TRANSFORM_3D
	mm_t.mesh = trunk
	var cones: Array[Transform3D] = []
	var cone_colors: Array[Color] = []
	var trunks: Array[Transform3D] = []
	for i in range(340):
		var a := rng.randf() * TAU
		var d := rng.randf_range(58.0, 200.0)
		# Keep a gap in the trees behind the usual views open toward the sunset.
		var p := Vector3(cos(a) * d, -7.0, sin(a) * d)
		var h := rng.randf_range(14.0, 30.0) * (1.0 + d / 260.0)
		var w := h * rng.randf_range(0.2, 0.28)
		var val := rng.randf_range(0.72, 1.25) * clampf(1.15 - d / 320.0, 0.58, 1.1)
		var base_tint := Color(rng.randf_range(0.84, 1.08) * val, rng.randf_range(0.92, 1.15) * val, rng.randf_range(0.84, 1.12) * val)
		var tiers := 3
		for k in range(tiers):
			var kh := h * (0.55 - 0.1 * k)
			var kw := w * (1.0 - 0.22 * k)
			var y := p.y + h * 0.22 + h * 0.2 * k + kh * 0.5
			cones.append(Transform3D(Basis.from_scale(Vector3(kw, kh, kw)), Vector3(p.x, y, p.z)))
			var tier_k := 0.9 + 0.08 * k
			cone_colors.append(Color(base_tint.r * tier_k, base_tint.g * tier_k, base_tint.b * tier_k))
		trunks.append(Transform3D(Basis.from_scale(Vector3(w * 0.6, h * 0.35, w * 0.6)), p + Vector3.UP * h * 0.17))
	mm_c.instance_count = cones.size()
	for i in range(cones.size()):
		mm_c.set_instance_transform(i, cones[i])
		mm_c.set_instance_color(i, cone_colors[i])
	mm_t.instance_count = trunks.size()
	for i in range(trunks.size()):
		mm_t.set_instance_transform(i, trunks[i])
	var ci := MultiMeshInstance3D.new()
	ci.multimesh = mm_c
	ci.material_override = needle
	ci.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(ci)
	var ti := MultiMeshInstance3D.new()
	ti.multimesh = mm_t
	ti.material_override = bark
	ti.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(ti)
	return n

## A ring of jagged peaks, unshaded and hazy blue.
static func _mountains() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var segs := 160
	var radius := 380.0
	var hs := PackedFloat32Array()
	for i in range(segs):
		var a := TAU * i / segs
		var hgt := 40.0 + 55.0 * absf(sin(a * 3.0 + 0.6)) + 30.0 * absf(sin(a * 7.0 + 1.9)) + rng.randf_range(0.0, 18.0)
		hs.append(hgt)
	var base_haze := Color(0.29, 0.25, 0.36)
	var peak_tint := Color(0.14, 0.16, 0.28)
	for i in range(segs):
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := Vector3(cos(a0) * radius, -10.0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, -10.0, sin(a1) * radius)
		var t0 := p0 + Vector3.UP * hs[i]
		var t1 := p1 + Vector3.UP * hs[(i + 1) % segs]
		st.set_color(base_haze)
		st.add_vertex(p0)
		st.set_color(peak_tint)
		st.add_vertex(t0)
		st.set_color(peak_tint)
		st.add_vertex(t1)
		st.set_color(base_haze)
		st.add_vertex(p0)
		st.set_color(peak_tint)
		st.add_vertex(t1)
		st.set_color(base_haze)
		st.add_vertex(p1)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static var _dust_mesh: BoxMesh
static var _dust_mat: StandardMaterial3D

## Tiny wood-dust / splinter puff when a block scrapes out or lands on top.
static func emit_dust(parent: Node3D, at: Vector3, count := 10, spread := 0.65) -> void:
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	if _dust_mesh == null:
		_dust_mat = StandardMaterial3D.new()
		_dust_mat.albedo_color = Color(0.84, 0.66, 0.42)
		_dust_mat.roughness = 0.9
		_dust_mesh = BoxMesh.new()
		_dust_mesh.size = Vector3(0.11, 0.045, 0.045)
		_dust_mesh.material = _dust_mat
	var p := CPUParticles3D.new()
	p.position = at
	p.mesh = _dust_mesh
	p.amount = count
	p.lifetime = 0.55
	p.one_shot = true
	p.explosiveness = 0.85
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(spread, 0.2, spread)
	p.direction = Vector3(0.0, 0.6, 0.0)
	p.spread = 110.0
	p.initial_velocity_min = 0.9
	p.initial_velocity_max = 2.6
	p.gravity = Vector3(0.0, -7.5, 0.0)
	p.angular_velocity_min = -240.0
	p.angular_velocity_max = 240.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.25
	p.emitting = true
	parent.add_child(p)
	var tree := parent.get_tree()
	if tree != null:
		tree.create_timer(0.8).timeout.connect(func() -> void:
			if is_instance_valid(p):
				p.queue_free())

static func _lantern_mesh(at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = at
	var glass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.35
	gm.bottom_radius = 0.4
	gm.height = 0.9
	glass.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(1.0, 0.75, 0.4)
	gmat.emission_enabled = true
	gmat.emission = Color(1.0, 0.62, 0.25)
	gmat.emission_energy_multiplier = 3.0
	glass.material_override = gmat
	n.add_child(glass)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.1
	cm.bottom_radius = 0.48
	cm.height = 0.3
	cap.mesh = cm
	cap.position = Vector3(0, 0.6, 0)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.15, 0.12, 0.1)
	metal.metallic = 0.7
	metal.roughness = 0.4
	cap.material_override = metal
	n.add_child(cap)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.07
	pm.bottom_radius = 0.09
	pm.height = at.y + 7.0
	pole.mesh = pm
	pole.position = Vector3(0, -(at.y + 7.0) * 0.5 - 0.45, 0)
	pole.material_override = metal
	n.add_child(pole)
	return n
