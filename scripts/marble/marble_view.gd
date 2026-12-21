class_name MarbleView
extends Node3D
## Draws a MarbleCourse: every piece as a box with a procedural tile
## texture in the course's palette, support columns sinking into the haze
## below (the drops read as drops), checkpoint arches, the finish banner,
## the sweeper bars (turned by the course clock), and the sky, light and
## height fog of the theme. All generated here: no art files.

const THEMES := {
	"meadow": {
		"floor": Color("#8cc26a"), "alt": Color("#7db55c"), "bridge": Color("#b98b57"), "ice": Color("#c6ecff"),
		"post": Color("#f1e7cf"), "start": Color("#f4efe1"), "finish": Color("#f4efe1"), "bank": Color("#6ea653"),
		"column": Color("#6f5a44"), "sky": Color("#8fd0ff"), "horizon": Color("#ffe2b0"), "deep": Color("#7aa6c9"),
		"gate": Color("#ffc93a"), "sun": Color("#fff1d6"), "sun_e": 1.25, "ambient": Color("#cfe6ff"),
	},
	"copper": {
		"floor": Color("#c27b4c"), "alt": Color("#ad6a3f"), "bridge": Color("#7b8a93"), "ice": Color("#bfe6f2"),
		"post": Color("#3cb8a6"), "start": Color("#e3d6c4"), "finish": Color("#e3d6c4"), "bank": Color("#93603d"),
		"column": Color("#3e3a3a"), "sky": Color("#2f4659"), "horizon": Color("#f0955f"), "deep": Color("#3a3640"),
		"gate": Color("#3ae0d8"), "sun": Color("#ffd2a8"), "sun_e": 1.2, "ambient": Color("#9ab4c8"),
	},
	"glacier": {
		"floor": Color("#cddced"), "alt": Color("#bccfe3"), "bridge": Color("#6f86a3"), "ice": Color("#6cc8f5"),
		"post": Color("#3f6488"), "start": Color("#eef4fa"), "finish": Color("#eef4fa"), "bank": Color("#9db8d6"),
		"column": Color("#4c6580"), "sky": Color("#8fc4f0"), "horizon": Color("#e6f2ff"), "deep": Color("#7d9cc0"),
		"gate": Color("#ff5a4a"), "sun": Color("#f4f8ff"), "sun_e": 0.85, "ambient": Color("#b8d2ee"),
	},
	"dusk": {
		"floor": Color("#55457a"), "alt": Color("#62508b"), "bridge": Color("#2f2c44"), "ice": Color("#7ff2ff"),
		"post": Color("#ff6ad5"), "start": Color("#d8cff0"), "finish": Color("#d8cff0"), "bank": Color("#47396a"),
		"column": Color("#231d36"), "sky": Color("#1c1236"), "horizon": Color("#ff8a5c"), "deep": Color("#2a1d44"),
		"gate": Color("#5ee06a"), "sun": Color("#ffc6e8"), "sun_e": 1.15, "ambient": Color("#8c7fd0"),
	},
	# Generated courses only (CourseGen): sun-baked rock, and a tropical shallows.
	"canyon": {
		"floor": Color("#d99459"), "alt": Color("#c7834c"), "bridge": Color("#7a5236"), "ice": Color("#c4ecf2"),
		"post": Color("#4f9a5a"), "start": Color("#f4e8d4"), "finish": Color("#f4e8d4"), "bank": Color("#b66f3d"),
		"column": Color("#84502f"), "sky": Color("#79bfe6"), "horizon": Color("#ffd39c"), "deep": Color("#c4835a"),
		"gate": Color("#2fd0c0"), "sun": Color("#fff0d2"), "sun_e": 1.3, "ambient": Color("#ffe2c4"),
	},
	"lagoon": {
		"floor": Color("#eedfb9"), "alt": Color("#e2d0a3"), "bridge": Color("#9a6b44"), "ice": Color("#a8f0ff"),
		"post": Color("#ff7f6a"), "start": Color("#fdf8ec"), "finish": Color("#fdf8ec"), "bank": Color("#d6bf8c"),
		"column": Color("#3b8d98"), "sky": Color("#6cd2f2"), "horizon": Color("#dafbff"), "deep": Color("#1f9bb0"),
		"gate": Color("#ff4fa0"), "sun": Color("#fffaf0"), "sun_e": 1.2, "ambient": Color("#d2f4ff"),
	},
}

var course: MarbleCourse
var theme := {}
var _bars: Array[MeshInstance3D] = []
var _gates: Array = []   # [MeshInstance3D banner, base colour] per checkpoint
var _mats := {}
var _env: WorldEnvironment
var _sun: DirectionalLight3D

func setup(c: MarbleCourse) -> MarbleView:
	course = c
	theme = THEMES.get(c.theme, THEMES.meadow)
	return self

func _ready() -> void:
	_build_environment()
	for b: MarbleCourse.Box in course.boxes:
		_piece(b)
	for s: MarbleCourse.Sweeper in course.sweepers:
		var bar := MeshInstance3D.new()
		var m := BoxMesh.new()
		m.size = s.half * 2.0
		bar.mesh = m
		# Hazard red on every theme: a pusher block in the canyon's post
		# colour read as part of the track.
		bar.material_override = _mat("sweeper", Color(theme.post).lerp(Color("#ff4a3a"), 0.85), 0.35)
		add_child(bar)
		bar.position = s.pivot
		_bars.append(bar)
	for i in range(course.checkpoints.size()):
		_gates.append(_arch(course.checkpoints[i], Color(theme.gate), false))
	_arch(course.finish, Color.WHITE, true)

## Turns the sweepers to the course clock (seconds).
func update_clock(t: float) -> void:
	for i in range(_bars.size()):
		# Sweeper arms turn, pusher blocks slide: where the physics has them.
		var b := course.sweepers[i].box_at(t)
		_bars[i].transform = Transform3D(b.basis, b.center)

## Checkpoints the local player has passed glow green.
func mark_passed(cp: int) -> void:
	for i in range(_gates.size()):
		var banner: MeshInstance3D = _gates[i][0]
		var col: Color = Color("#5ee06a") if i < cp else _gates[i][1]
		(banner.material_override as StandardMaterial3D).albedo_color = col
		(banner.material_override as StandardMaterial3D).emission = col * 0.5

## A knock: a shock ring on the ground and a spray of sparks at `at`,
## bigger for harder knocks (`power`: closing speed, m/s).
func burst(at: Vector3, col: Color, power: float) -> void:
	var k := clampf((power - 2.0) / 8.0, 0.15, 1.0)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.40
	tm.outer_radius = 0.5
	tm.rings = 24
	tm.ring_segments = 6
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(col.lightened(0.45), 0.95)
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.position = at - Vector3(0, MarblePhysics.RADIUS * 0.6, 0)
	var life := 0.28 + 0.12 * k
	var tw := ring.create_tween().set_parallel()
	tw.tween_property(ring, "scale", Vector3.ONE * (1.8 + 2.6 * k), life).from(Vector3.ONE * 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(rm, "albedo_color:a", 0.0, life).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ring.queue_free)
	var sparks := CPUParticles3D.new()
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = 6 + int(12 * k)
	sparks.lifetime = 0.5
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 6
	sm.rings = 3
	var spm := StandardMaterial3D.new()
	spm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spm.albedo_color = Color(1.0, 0.95, 0.75).lerp(col, 0.25)
	sm.material = spm
	sparks.mesh = sm
	sparks.direction = Vector3.UP
	sparks.spread = 75.0
	sparks.initial_velocity_min = 2.5 + 3.0 * k
	sparks.initial_velocity_max = 4.5 + 5.0 * k
	sparks.gravity = Vector3(0, -16, 0)
	sparks.scale_amount_min = 0.6
	sparks.scale_amount_max = 1.3
	add_child(sparks)
	sparks.position = at
	sparks.emitting = true
	sparks.finished.connect(sparks.queue_free)

# --- Pieces -------------------------------------------------------------------------

func _tint_color(tint: int) -> Color:
	match tint:
		MarbleCourse.T_ALT: return theme.alt
		MarbleCourse.T_BRIDGE: return theme.bridge
		MarbleCourse.T_ICE: return theme.ice
		MarbleCourse.T_POST: return theme.post
		MarbleCourse.T_START: return theme.start
		MarbleCourse.T_FINISH: return theme.finish
		MarbleCourse.T_BANK: return theme.bank
		MarbleCourse.T_BOOST: return theme.gate
	return theme.floor

func _piece(b: MarbleCourse.Box) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = b.half * 2.0
	mi.mesh = m
	var key := "tint%d" % b.tint
	var col := _tint_color(b.tint)
	if b.tint == MarbleCourse.T_ICE:
		mi.material_override = _mat(key, col, 0.08, true)
	elif b.tint == MarbleCourse.T_POST:
		mi.material_override = _mat(key, col, 0.5)
	elif b.tint == MarbleCourse.T_START:
		# Stripes, not chequers: only the finish is chequered (audit 2: the
		# start pad looked like a finish).
		mi.material_override = _stripe_mat(key, col, Color(theme.gate))
	elif b.tint == MarbleCourse.T_FINISH:
		mi.material_override = _checker_mat(key, col)
	elif b.tint == MarbleCourse.T_BOOST:
		mi.material_override = _boost_mat(key, Color(theme.floor), Color(theme.gate))
	else:
		mi.material_override = _tile_mat(key, col)
	mi.transform = Transform3D(b.basis, b.center)
	add_child(mi)
	# Contrasting edge-trim strips along both sides of walkable course slabs so
	# drop-offs, narrow planks and edges pop cleanly against the sky/fog.
	if b.tint != MarbleCourse.T_POST and b.tint != MarbleCourse.T_BANK and b.basis.y.y > 0.7 and b.half.x >= 0.6 and b.half.z >= 0.6:
		var trim_w := 0.14
		var trim_h := 0.05
		var trim_mesh := BoxMesh.new()
		trim_mesh.size = Vector3(trim_w, trim_h, b.half.z * 2.0)
		var trim_col := Color(theme.start).lerp(Color(theme.gate), 0.35)
		var trim_mat := _mat("edge_trim", trim_col, 0.55)
		for side: float in [-1.0, 1.0]:
			var trim := MeshInstance3D.new()
			trim.mesh = trim_mesh
			trim.material_override = trim_mat
			trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var off := b.basis.x * (side * (b.half.x - trim_w * 0.5)) + b.basis.y * (b.half.y + trim_h * 0.35)
			trim.transform = Transform3D(b.basis, b.center + off)
			add_child(trim)
	# Support columns under floor pieces, fading down into the haze.
	if b.tint != MarbleCourse.T_POST and b.basis.y.y > 0.95 and b.half.x * b.half.z > 2.0:
		var col_mi := MeshInstance3D.new()
		var cm := BoxMesh.new()
		var depth := 26.0
		cm.size = Vector3(minf(b.half.x, 1.2), depth, minf(b.half.z, 1.2))
		col_mi.mesh = cm
		col_mi.material_override = _mat("column", Color(theme.column), 0.9)
		col_mi.position = b.center - Vector3(0, b.half.y + depth * 0.5, 0)
		col_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(col_mi)

func _arch(g: MarbleCourse.Gate, col: Color, finish: bool) -> Array:
	var right := Vector3.UP.cross(g.dir)
	var half := g.width * 0.5 + 0.35
	for s: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.25, 2.6, 0.25)
		post.mesh = pm
		post.material_override = _mat("arch_post", Color(0.95, 0.95, 0.97), 0.5)
		post.position = g.pos + right * (half * s) + Vector3(0, 1.3, 0)
		add_child(post)
	var banner := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(half * 2.0 + 0.25, 0.5, 0.12)
	banner.mesh = bm
	if finish:
		banner.material_override = _checker_mat("finish_banner", Color.WHITE, 2.0)
	else:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = true
		m.emission = col * 0.5
		banner.material_override = m
	banner.transform = Transform3D(MarbleCourse.basis_along(g.dir), g.pos + Vector3(0, 2.6, 0))
	add_child(banner)
	return [banner, col]

# --- Materials ----------------------------------------------------------------------

func _mat(key: String, col: Color, rough: float, glossy := false) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if glossy:
		m.metallic = 0.1
		m.metallic_specular = 0.9
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
		m.albedo_texture = _tile_texture(col, 0.06, true)
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	_mats[key] = m
	return m

func _tile_mat(key: String, col: Color) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	m.albedo_texture = _tile_texture(col, 0.1, false)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	m.roughness = 0.85
	_mats[key] = m
	return m

func _checker_mat(key: String, col: Color, scale := 1.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _checker_texture(col)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.roughness = 0.7
	_mats[key] = m
	return m

func _stripe_mat(key: String, col: Color, band: Color) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _stripe_texture(col, band)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	m.roughness = 0.75
	_mats[key] = m
	return m

func _boost_mat(key: String, base: Color, accent: Color) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = _boost_texture(base.darkened(0.35), accent.lightened(0.15))
	m.emission_enabled = true
	m.emission = accent * 0.35
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	m.roughness = 0.45
	_mats[key] = m
	return m

static func _boost_texture(base: Color, accent: Color) -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in range(n):
		for x in range(n):
			var cx := absf(float(x) / float(n) - 0.5) * 2.0
			var v := fmod(float(y) / float(n) * 2.0 + cx * 0.85, 1.0)
			var chev := smoothstep(0.12, 0.2, v) * (1.0 - smoothstep(0.45, 0.53, v))
			img.set_pixel(x, y, base.lerp(accent, chev))
	return ImageTexture.create_from_image(img)

## Diagonal bands of the start colour and the theme's gate colour, with a
## soft edge between (it tiles: the bands run corner to corner).
static func _stripe_texture(col: Color, band: Color) -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var light := band
	for y in range(n):
		for x in range(n):
			var u := float((x + y) % 32) / 32.0
			var k := smoothstep(0.42, 0.5, u) - smoothstep(0.92, 1.0, u)
			img.set_pixel(x, y, col.lerp(light, k))
	return ImageTexture.create_from_image(img)

## A 2 m stone tile: the base colour with a little grain and a darker seam.
static func _tile_texture(col: Color, grain: float, smooth: bool) -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(col.to_rgba32()) & 0x7fffffff
	for y in range(n):
		for x in range(n):
			var c := col
			var g := rng.randf_range(-grain, grain) * (0.4 if smooth else 1.0)
			c = c.lightened(g) if g > 0.0 else c.darkened(-g)
			var edge := mini(mini(x, n - 1 - x), mini(y, n - 1 - y))
			if edge < 2:
				c = c.darkened(0.22 if not smooth else 0.08)
			elif edge < 4:
				c = c.lightened(0.05)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	return tex

static func _checker_texture(col: Color) -> ImageTexture:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in range(n):
		for x in range(n):
			var dark := ((x / 16) + (y / 16)) % 2 == 0
			img.set_pixel(x, y, Color(0.12, 0.12, 0.15) if dark else col)
	return ImageTexture.create_from_image(img)

# --- Sky, light, haze ---------------------------------------------------------------

func _build_environment() -> void:
	_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = theme.sky
	mat.sky_horizon_color = theme.horizon
	mat.ground_horizon_color = theme.horizon
	mat.ground_bottom_color = theme.deep
	mat.sun_angle_max = 30.0
	sky.sky_material = mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme.ambient
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(theme.deep).lerp(Color(theme.horizon), 0.35)
	env.fog_density = 0.0
	var low := INF
	for p: Vector3 in course.path:
		low = minf(low, p.y)
	env.fog_height = low - 3.0
	env.fog_height_density = 0.12
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.05
	_env.environment = env
	add_child(_env)
	_sun = DirectionalLight3D.new()
	_sun.light_color = theme.sun
	_sun.light_energy = float(theme.sun_e)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 90.0
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.rotation_degrees = Vector3(-58.0, 20.0, 0.0)
	add_child(_sun)
