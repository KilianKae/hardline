class_name SumoView
extends Node3D
## Draws a SumoArena at the arena clock: every tile as a stone block in the
## variant's palette (a seam between blocks so the grid reads), tiles that
## are about to go shaking and glowing ember red, then falling away into the
## haze; bumpers, the turntable's striped disc, bar and post; the sky, sun
## and fog of the theme, and floating rocks far below for depth. All
## generated here: no art files.

const THEMES := {
	"stone": {
		"floor": Color("#d9b48a"), "alt": Color("#c9a077"), "ice": Color("#bfe6f2"), "side": Color("#7a5b44"),
		"accent": Color("#ffcf6a"), "sky": Color("#3b5a8c"), "horizon": Color("#ffb37a"), "deep": Color("#26304f"),
		"sun": Color("#ffe6c4"), "sun_e": 1.25, "ambient": Color("#c7d4f0"), "rock": Color("#5a4a44"),
	},
	"garden": {
		"floor": Color("#7fbf5e"), "alt": Color("#6eae50"), "ice": Color("#c6ecff"), "side": Color("#5f6b45"),
		"accent": Color("#ff6ab4"), "sky": Color("#6cc6f5"), "horizon": Color("#fff0c2"), "deep": Color("#4c86a8"),
		"sun": Color("#fff6de"), "sun_e": 1.3, "ambient": Color("#d4ecff"), "rock": Color("#56604a"),
	},
	"frost": {
		"floor": Color("#c3cfdc"), "alt": Color("#b2c0cf"), "ice": Color("#7fd6ff"), "side": Color("#4f6076"),
		"accent": Color("#7ff2ff"), "sky": Color("#101d3e"), "horizon": Color("#5ec8c8"), "deep": Color("#0b1530"),
		"sun": Color("#dfeaff"), "sun_e": 1.0, "ambient": Color("#9ab8e6"), "rock": Color("#2f3b52"),
	},
	"lotus": {
		"floor": Color("#f3ead8"), "alt": Color("#e6dcc8"), "ice": Color("#c6ecff"), "side": Color("#7d6a5c"),
		"accent": Color("#ffd166"), "sky": Color("#3aa6a0"), "horizon": Color("#ffe1c6"), "deep": Color("#22605e"),
		"sun": Color("#fff3e0"), "sun_e": 1.2, "ambient": Color("#d6f0ea"), "rock": Color("#4a5a52"),
		"plates": [Color("#ff9fb2"), Color("#ffc58a"), Color("#8fdcb4"), Color("#b9a6ff")],
	},
	"turntable": {
		"floor": Color("#5b5f78"), "alt": Color("#51546c"), "ice": Color("#7ff2ff"), "side": Color("#2b2d3d"),
		"accent": Color("#ff3fa4"), "sky": Color("#1a0f33"), "horizon": Color("#ff7a59"), "deep": Color("#120a24"),
		"sun": Color("#ffd2f0"), "sun_e": 1.1, "ambient": Color("#9a8fe0"), "rock": Color("#2a2338"),
	},
	"ember": {
		"floor": Color("#5a4038"), "alt": Color("#4c352f"), "ice": Color("#9fd8ff"), "side": Color("#2a1a16"),
		"accent": Color("#ff8a3c"), "sky": Color("#2a0c0c"), "horizon": Color("#ff6a2a"), "deep": Color("#1a0606"),
		"sun": Color("#ffc59a"), "sun_e": 1.15, "ambient": Color("#e0a08a"), "rock": Color("#3a2420"),
	},
	"jade": {
		"floor": Color("#7fc8b0"), "alt": Color("#6fb89f"), "ice": Color("#d4f6ff"), "side": Color("#335a52"),
		"accent": Color("#9dff6a"), "sky": Color("#0f4a52"), "horizon": Color("#b8f0d0"), "deep": Color("#0a2e33"),
		"sun": Color("#f0fff0"), "sun_e": 1.2, "ambient": Color("#c0e8e0"), "rock": Color("#2c4a46"),
	},
	"dune": {
		"floor": Color("#e8c98a"), "alt": Color("#dbb877"), "ice": Color("#bfeaff"), "side": Color("#8a6a3e"),
		"accent": Color("#4ad0ff"), "sky": Color("#4f8fd6"), "horizon": Color("#ffd9a0"), "deep": Color("#7a5a3a"),
		"sun": Color("#fff2d0"), "sun_e": 1.35, "ambient": Color("#f0e0c8"), "rock": Color("#8a6a4a"),
	},
	"dusk": {
		"floor": Color("#8a7ab8"), "alt": Color("#7b6aa8"), "ice": Color("#bff2ff"), "side": Color("#3a2f5a"),
		"accent": Color("#ffc94a"), "sky": Color("#24183f"), "horizon": Color("#ff9a7a"), "deep": Color("#160f2a"),
		"sun": Color("#ffe0c8"), "sun_e": 1.1, "ambient": Color("#b8a8e8"), "rock": Color("#2f2645"),
	},
	"coral": {
		"floor": Color("#f6c2b0"), "alt": Color("#ecb29e"), "ice": Color("#c6f0ff"), "side": Color("#8a5a5a"),
		"accent": Color("#2ad4c4"), "sky": Color("#2f7fb8"), "horizon": Color("#ffe8d0"), "deep": Color("#1f4a6e"),
		"sun": Color("#fff4e8"), "sun_e": 1.25, "ambient": Color("#ffe0d8"), "rock": Color("#5a4a5a"),
	},
}
const WARN_COL := Color("#ff4a1c")
const WARN_STEPS := 5

var arena: SumoArena
var theme_d := {}
var _tiles: Array[MeshInstance3D] = []
var _bumpers: Array[MeshInstance3D] = []
var _bump_pulse: Array[float] = []
var _disc: MeshInstance3D
var _arms: Array[MeshInstance3D] = []
var _post: MeshInstance3D
var _rocks: Array = []
var _sea: MeshInstance3D
var _mats := {}
var _env: WorldEnvironment
var _sun: DirectionalLight3D
var _t := 0.0
## The edge lip: a thin strip along every tile side that faces the drop (no
## neighbour, or one that has gone), light on dark floors and dark on light
## ones, so the edge reads on every theme (Lava's brown on red, Teal's mint
## on teal). It moves in as the ring crumbles.
const LIP_WIDTH := 0.11
const LIP_LIGHT := Color("#fff1d8")
const LIP_DARK := Color("#17191f")
const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
var _cell := {}
var _lips: Array = []
var _gone: PackedByteArray
var _gone_n := -1

func setup(a: SumoArena) -> SumoView:
	arena = a
	theme_d = theme_of(a)
	return self

## A ring's palette.
static func theme_of(a: SumoArena) -> Dictionary:
	return THEMES.get(a.theme, THEMES.get(a.variant, THEMES.stone))

## Plate q's colour (n plates): the theme's own, or hues round its floor.
func _plate_color(q: int) -> Color:
	if theme_d.has("plates") and q < theme_d.plates.size():
		return theme_d.plates[q]
	var base := Color(theme_d.floor)
	var c := Color.from_hsv(fposmod(base.h + 0.17 * q + 0.05, 1.0), clampf(base.s + 0.25, 0.3, 0.6), clampf(base.v + 0.05, 0.55, 0.95))
	return c

func _ready() -> void:
	_build_environment()
	var top_mesh := BoxMesh.new()
	top_mesh.size = Vector3(SumoArena.TILE - 0.07, MarbleCourse.THICK, SumoArena.TILE - 0.07)
	for tile in arena.tiles:
		var mi := MeshInstance3D.new()
		mi.mesh = top_mesh
		mi.material_override = _tile_mat(tile)
		add_child(mi)
		_tiles.append(mi)
	_build_lips()
	# Bumpers in the accent, unless that is as pale as the floor (lotus).
	var bump_col := Color(theme_d.accent)
	if absf(bump_col.get_luminance() - Color(theme_d.floor).get_luminance()) < 0.3:
		bump_col = Color("#ff4f7b")
	for b in arena.bumpers:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = b.r
		cyl.bottom_radius = b.r * 1.08
		cyl.height = 0.9
		cyl.radial_segments = 28
		mi.mesh = cyl
		mi.material_override = _glow_mat("bumper", bump_col, 0.35)
		var cap := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = b.r * 0.55
		torus.outer_radius = b.r * 0.85
		cap.mesh = torus
		cap.material_override = _glow_mat("bumper_cap", Color.WHITE, 1.2)
		cap.position = Vector3(0, 0.47, 0)
		mi.add_child(cap)
		add_child(mi)
		_bumpers.append(mi)
		_bump_pulse.append(0.0)
	if arena.table_r > 0.0:
		_disc = MeshInstance3D.new()
		var dm := CylinderMesh.new()
		dm.top_radius = arena.table_r
		dm.bottom_radius = arena.table_r
		dm.height = MarbleCourse.THICK + 0.04
		dm.radial_segments = 48
		_disc.mesh = dm
		var m := StandardMaterial3D.new()
		m.albedo_texture = _disc_texture(Color(theme_d.accent), Color(theme_d.floor).lightened(0.25))
		m.roughness = 0.5
		_disc.material_override = m
		add_child(_disc)
	for sw in arena.arms:
		var mi := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = sw.half * 2.0
		mi.mesh = am
		mi.material_override = _glow_mat("arm", Color("#ffd23f"), 0.5)
		add_child(mi)
		_arms.append(mi)
	if arena.post != null:
		_post = MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.42
		pm.bottom_radius = 0.48
		pm.height = 1.1
		_post.mesh = pm
		_post.material_override = _glow_mat("post", Color(theme_d.side).lightened(0.3), 0.0)
		add_child(_post)
	_build_rocks()
	update_clock(0.0, 0.0)

func _build_lips() -> void:
	var dark_floor := Color(theme_d.floor).get_luminance() < 0.45
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = LIP_LIGHT if dark_floor else LIP_DARK
	var strip := BoxMesh.new()
	var side := SumoArena.TILE - 0.07
	strip.size = Vector3(side, 0.05, LIP_WIDTH)
	var y := MarbleCourse.THICK * 0.5 - 0.02
	var half := side * 0.5 - LIP_WIDTH * 0.5
	_gone.resize(arena.tiles.size())
	for k in range(arena.tiles.size()):
		var tile: SumoArena.Tile = arena.tiles[k]
		_cell[Vector2i(tile.i, tile.j)] = k
		var four: Array[MeshInstance3D] = []
		for d in SIDES:
			var lip := MeshInstance3D.new()
			lip.mesh = strip
			lip.material_override = m
			lip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			lip.position = Vector3(d.x * half, y, d.y * half)
			if d.x != 0:
				lip.rotation.y = PI * 0.5
			lip.visible = false
			_tiles[k].add_child(lip)
			four.append(lip)
		_lips.append(four)

## Shows the lips on every side that faces the drop (run when a tile goes).
func _update_lips() -> void:
	var n := 0
	for k in range(arena.tiles.size()):
		var tile: SumoArena.Tile = arena.tiles[k]
		var g := 1 if tile.box.center.y < tile.rest.y - 0.3 else 0
		_gone[k] = g
		n += g
	if n == _gone_n:
		return
	_gone_n = n
	for k in range(arena.tiles.size()):
		var tile: SumoArena.Tile = arena.tiles[k]
		var four: Array = _lips[k]
		for s in range(4):
			var at := Vector2i(tile.i, tile.j) + SIDES[s]
			var other: int = _cell.get(at, -1)
			(four[s] as MeshInstance3D).visible = _gone[k] == 0 and (other < 0 or _gone[other] == 1)

## Moves everything to arena time t (seconds); dt for the wobble.
func update_clock(t: float, dt: float) -> void:
	_t += dt
	arena.update(t)
	_update_lips()
	for i in range(_tiles.size()):
		var tile: SumoArena.Tile = arena.tiles[i]
		var mi := _tiles[i]
		var b := tile.box
		if b.center.y < -60.0:
			mi.visible = false
			continue
		mi.visible = true
		var w := arena.warn_of(tile, t)
		var pos := b.center
		if w > 0.0:
			# Shaking harder as it goes, glowing ember red.
			var k := w * w
			pos += Vector3(sin(_t * 41.0 + i) * 0.05, sin(_t * 33.0 + i * 1.7) * 0.03, cos(_t * 37.0 + i * 0.6) * 0.05) * (0.3 + k * 1.2)
			var step := clampi(int(w * WARN_STEPS), 0, WARN_STEPS - 1)
			mi.material_override = _warn_mat(tile, step)
		elif tile.dy > 0.0:
			mi.material_override = _warn_mat(tile, WARN_STEPS - 1)
		elif mi.material_override != _tile_mat(tile):
			mi.material_override = _tile_mat(tile)
		mi.transform = Transform3D(b.basis, pos)
	for i in range(_bumpers.size()):
		var bp: SumoArena.Bumper = arena.bumpers[i]
		var mi := _bumpers[i]
		mi.visible = bp.y > -40.0
		_bump_pulse[i] = maxf(0.0, _bump_pulse[i] - dt * 4.0)
		var s := 1.0 + _bump_pulse[i] * 0.35
		mi.position = Vector3(bp.pos.x, bp.y + 0.45, bp.pos.y)
		mi.scale = Vector3(s, 1.0 + _bump_pulse[i] * 0.15, s)
	if _post != null:
		var y := arena.post.center.y - 0.55
		var on := y > -40.0
		if _disc != null:
			_disc.visible = on
			_disc.position = Vector3(0, y - MarbleCourse.THICK * 0.5 + 0.02, 0)
			_disc.rotation = Vector3(0, arena.table_angle(t), 0)
		for k in range(_arms.size()):
			var sw: MarbleCourse.Sweeper = arena.arms[k]
			_arms[k].position = sw.pivot
			_arms[k].rotation = Vector3(0, sw.angle(t), 0)
			_arms[k].visible = on
		_post.position = arena.post.center
		_post.visible = on
	if _sea != null:
		(_sea.material_override as StandardMaterial3D).uv1_offset = Vector3(_t * 0.004, _t * 0.002, 0)
	for r: Array in _rocks:
		var mi: MeshInstance3D = r[0]
		mi.position = (r[1] as Vector3) + Vector3(0, sin(_t * float(r[2]) + float(r[3])) * 0.6, 0)
		mi.rotate_y(dt * float(r[2]) * 0.1)

## A bumper was hit (it swells for a moment).
func pulse_bumper(i: int) -> void:
	if i >= 0 and i < _bump_pulse.size():
		_bump_pulse[i] = 1.0

func bumper_pos(i: int) -> Vector3:
	if i < 0 or i >= arena.bumpers.size():
		return Vector3.ZERO
	var bp: SumoArena.Bumper = arena.bumpers[i]
	return Vector3(bp.pos.x, bp.y + 0.6, bp.pos.y)

# --- Materials ----------------------------------------------------------------------

func _tile_color(tile: SumoArena.Tile) -> Color:
	if tile.slick:
		return theme_d.ice
	if tile.plate >= 0:
		var pc: Color = _plate_color(tile.plate)
		return pc if posmod(tile.i + tile.j, 2) == 0 else pc.darkened(0.08)
	return theme_d.floor if posmod(tile.i + tile.j, 2) == 0 else theme_d.alt

func _tile_key(tile: SumoArena.Tile) -> String:
	return "t%d_%d_%d" % [1 if tile.slick else 0, tile.plate, posmod(tile.i + tile.j, 2)]

func _tile_mat(tile: SumoArena.Tile) -> StandardMaterial3D:
	var key := _tile_key(tile)
	if _mats.has(key):
		return _mats[key]
	var col := _tile_color(tile)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _block_texture(col, Color(theme_d.side), tile.slick)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / SumoArena.TILE
	m.uv1_offset = Vector3(0.5, 0.0, 0.5)
	m.roughness = 0.15 if tile.slick else 0.85
	if tile.slick:
		m.metallic_specular = 0.9
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
	_mats[key] = m
	return m

func _warn_mat(tile: SumoArena.Tile, step: int) -> StandardMaterial3D:
	var key := _tile_key(tile) + "_w%d" % step
	if _mats.has(key):
		return _mats[key]
	var k := float(step + 1) / WARN_STEPS
	var col := _tile_color(tile).lerp(WARN_COL, 0.25 + 0.55 * k)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _block_texture(col, Color(theme_d.side).lerp(WARN_COL, 0.4), tile.slick, true)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / SumoArena.TILE
	m.uv1_offset = Vector3(0.5, 0.0, 0.5)
	m.roughness = 0.7
	m.emission_enabled = true
	m.emission = WARN_COL * (0.15 + 0.6 * k)
	_mats[key] = m
	return m

func _glow_mat(key: String, col: Color, glow: float) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.35
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = col * glow
	_mats[key] = m
	return m

## A stone block face: the colour with grain, a bevelled light edge and a
## dark seam; cracked when it is about to go.
static func _block_texture(col: Color, seam: Color, smooth: bool, cracked := false) -> ImageTexture:
	var n := 48
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(col.to_rgba32()) & 0x7fffffff
	for y in range(n):
		for x in range(n):
			var c := col
			var g := rng.randf_range(-0.07, 0.07) * (0.35 if smooth else 1.0)
			c = c.lightened(g) if g > 0.0 else c.darkened(-g)
			var edge := mini(mini(x, n - 1 - x), mini(y, n - 1 - y))
			if edge < 2:
				c = c.lerp(seam, 0.55)
			elif edge < 4:
				c = c.lightened(0.12)
			if smooth and (x + y) % 23 == 0 and edge > 6:
				c = c.lightened(0.35)
			img.set_pixel(x, y, c)
	if cracked:
		# A few dark zig-zag cracks.
		for k in range(3):
			var px := rng.randi_range(8, n - 8)
			var py := rng.randi_range(8, n - 8)
			for s in range(18):
				px = clampi(px + rng.randi_range(-1, 1) + (1 if k % 2 == 0 else -1), 1, n - 2)
				py = clampi(py + rng.randi_range(-1, 1) + (1 if k < 2 else -1), 1, n - 2)
				img.set_pixel(px, py, col.darkened(0.6))
	return ImageTexture.create_from_image(img)

static func _disc_texture(a: Color, b: Color) -> ImageTexture:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in range(n):
		for x in range(n):
			var p := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5) / (n * 0.5)
			var ang := atan2(p.y, p.x)
			var r := p.length()
			var stripe := int(floor((ang + PI) / TAU * 12.0)) % 2 == 0
			var c := a if stripe else b
			if r > 0.9:
				c = c.darkened(0.35)
			elif absf(r - 0.55) < 0.03:
				c = Color.WHITE
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

# --- Sky, light, haze, rocks -----------------------------------------------------

func _build_environment() -> void:
	_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = theme_d.sky
	mat.sky_horizon_color = theme_d.horizon
	mat.ground_horizon_color = theme_d.horizon
	mat.ground_bottom_color = theme_d.deep
	mat.sun_angle_max = 30.0
	sky.sky_material = mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme_d.ambient
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(theme_d.deep).lerp(Color(theme_d.horizon), 0.3)
	env.fog_density = 0.0
	env.fog_height = -4.0
	env.fog_height_density = 0.09
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.06
	_env.environment = env
	add_child(_env)
	_sun = DirectionalLight3D.new()
	_sun.light_color = theme_d.sun
	_sun.light_energy = float(theme_d.sun_e)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 80.0
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.rotation_degrees = Vector3(-62.0, 28.0, 0.0)
	add_child(_sun)

func _build_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([arena.theme, arena.arena_seed])
	var mat := _glow_mat("rock", Color(theme_d.rock), 0.0)
	# A sea of cloud far below: soft generated noise in the theme's colours.
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(260, 260)
	sea.mesh = pm
	var sea_mat := StandardMaterial3D.new()
	sea_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	var nz := FastNoiseLite.new()
	nz.seed = rng.randi()
	nz.frequency = 0.012
	nz.fractal_octaves = 4
	tex.noise = nz
	var ramp := Gradient.new()
	ramp.set_color(0, Color(theme_d.deep).darkened(0.25))
	ramp.set_color(1, Color(theme_d.deep).lerp(Color(theme_d.horizon), 0.45))
	tex.color_ramp = ramp
	sea_mat.albedo_texture = tex
	sea_mat.uv1_scale = Vector3(3, 3, 3)
	sea.material_override = sea_mat
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position = Vector3(0, -34, 0)
	add_child(sea)
	_sea = sea
	# The ring's own rock under the middle (not under a hole: it would read
	# as floor; and built only when used, or it leaks), and stray ones far below.
	if arena.hole_r <= 0.0:
		var core := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = clampf(arena.ring_r * 0.35, 3.0, 4.6)
		cm.bottom_radius = 0.4
		cm.height = 9.0
		cm.radial_segments = 9
		core.mesh = cm
		core.material_override = mat
		core.position = Vector3(0, -7.5, 0)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(core)
	for i in range(14):
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := rng.randf_range(0.8, 2.6)
		sm.radius = r
		sm.height = r * rng.randf_range(1.1, 1.7)
		sm.radial_segments = 7
		sm.rings = 4
		mi.mesh = sm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(24.0, 44.0)
		var p := Vector3(cos(ang) * dist, rng.randf_range(-22.0, -9.0), sin(ang) * dist)
		mi.position = p
		mi.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)
		add_child(mi)
		_rocks.append([mi, p, rng.randf_range(0.2, 0.5), rng.randf() * TAU])
