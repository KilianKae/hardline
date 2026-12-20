class_name DiceArt
extends RefCounted
## Bluffline's generated art: a rounded die mesh with a pip atlas, the
## materials (felt, wood, leather, brass), and a 2D die for the HUD. No
## image files: everything is drawn here once and cached.

const TILE := 128
## Which face of the die mesh shows each value (opposite faces add to 7).
const FACE_DIR := {1: Vector3.UP, 6: Vector3.DOWN, 2: Vector3.BACK, 5: Vector3.FORWARD, 3: Vector3.RIGHT, 4: Vector3.LEFT}
const IVORY := Color(0.96, 0.93, 0.85)
const PIP := Color(0.11, 0.09, 0.09)
const PIP_ONE := Color(0.78, 0.12, 0.1)
## Pip spots per value on a -1..1 square.
const PIPS := {
	1: [Vector2.ZERO],
	2: [Vector2(-0.5, -0.5), Vector2(0.5, 0.5)],
	3: [Vector2(-0.5, -0.5), Vector2.ZERO, Vector2(0.5, 0.5)],
	4: [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)],
	5: [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2.ZERO, Vector2(-0.5, 0.5), Vector2(0.5, 0.5)],
	6: [Vector2(-0.5, -0.55), Vector2(0.5, -0.55), Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(-0.5, 0.55), Vector2(0.5, 0.55)],
}

static var _atlas: ImageTexture
static var _die_mesh: ArrayMesh
static var _mats := {}

## The 3x2 pip atlas (value v in tile v-1).
static func atlas() -> ImageTexture:
	if _atlas != null:
		return _atlas
	var img := Image.create(TILE * 3, TILE * 2, false, Image.FORMAT_RGBA8)
	for v in range(1, 7):
		var ox := ((v - 1) % 3) * TILE
		var oy := ((v - 1) / 3) * TILE
		for y in range(TILE):
			for x in range(TILE):
				# A faint warm shading towards the edges of each face.
				var e := maxf(absf(x - TILE * 0.5), absf(y - TILE * 0.5)) / (TILE * 0.5)
				img.set_pixel(ox + x, oy + y, IVORY.darkened(0.06 * pow(e, 3.0)))
		# Pips spread over the face with a clear gap between them: the 6's
		# columns are 35 px apart, the pips 29 px wide. (They used to sit 22
		# px apart and 33 px wide, so a 6 or 5 read as one blob.)
		var r := TILE * (0.115 if v != 1 else 0.19)
		var col := PIP_ONE if v == 1 else PIP
		for p: Vector2 in PIPS[v]:
			var c := Vector2(ox, oy) + (p + Vector2.ONE) * TILE * 0.5
			for y in range(int(c.y - r - 2), int(c.y + r + 3)):
				for x in range(int(c.x - r - 2), int(c.x + r + 3)):
					var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
					var a := clampf(r + 0.5 - d, 0.0, 1.0)
					if a > 0.0:
						var base := img.get_pixel(x, y)
						# A pip is a little dimple: darker towards its top edge.
						var shade := col.lightened(0.18 * clampf((y - c.y) / r, 0.0, 1.0))
						img.set_pixel(x, y, base.lerp(shade, a))
	img.generate_mipmaps()
	_atlas = ImageTexture.create_from_image(img)
	return _atlas

## A die with rounded edges, 1 unit across, UVs into the atlas.
static func die_mesh() -> ArrayMesh:
	if _die_mesh != null:
		return _die_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 6
	const R := 0.24
	for v in range(1, 7):
		var n: Vector3 = FACE_DIR[v]
		# Two axes across the face.
		var a := Vector3.RIGHT if absf(n.x) < 0.5 else Vector3.BACK
		var b := n.cross(a)
		var tile := Vector2(((v - 1) % 3) / 3.0, ((v - 1) / 3) / 2.0)
		var grid: Array = []
		for j in range(N + 1):
			var row: Array = []
			for i in range(N + 1):
				var s := -1.0 + 2.0 * i / N
				var t := -1.0 + 2.0 * j / N
				var p := n + a * s + b * t
				var inner := p.clamp(Vector3.ONE * -(1.0 - R), Vector3.ONE * (1.0 - R))
				var off := p - inner
				var nrm := off.normalized() if off.length() > 0.0001 else n
				var pos := (inner + nrm * R) * 0.5
				var uv := tile + Vector2((s + 1.0) * 0.5 / 3.0, (t + 1.0) * 0.5 / 2.0)
				row.append([pos, nrm, uv])
			grid.append(row)
		for j in range(N):
			for i in range(N):
				var q := [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
				# Wind so the face looks outward.
				var e1: Vector3 = q[1][0] - q[0][0]
				var e2: Vector3 = q[2][0] - q[0][0]
				var order := [0, 1, 2, 0, 2, 3] if e1.cross(e2).dot(n) < 0.0 else [0, 2, 1, 0, 3, 2]
				for k: int in order:
					st.set_normal(q[k][1])
					st.set_uv(q[k][2])
					st.add_vertex(q[k][0])
	_die_mesh = st.commit()
	return _die_mesh

## The basis that puts `value` on top, turned `yaw` about the vertical.
static func face_up(value: int, yaw: float) -> Basis:
	var dir: Vector3 = FACE_DIR.get(value, Vector3.UP)
	var q: Quaternion
	if dir == Vector3.UP:
		q = Quaternion.IDENTITY
	elif dir == Vector3.DOWN:
		q = Quaternion(Vector3.RIGHT, PI)
	else:
		q = Quaternion(dir, Vector3.UP)
	return Basis(Quaternion(Vector3.UP, yaw) * q)

## A die's material: `state` "" (plain), "gold" (counted), "wild" (a
## counted wild 1) or "dim" (does not count).
static func die_material(tint: Color, state := "") -> StandardMaterial3D:
	var key := "die" + tint.to_html() + state
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = atlas()
	m.albedo_color = Color.WHITE.lerp(tint, 0.22)
	match state:
		"gold", "wild":
			var glow := Color(1.0, 0.72, 0.2) if state == "gold" else Color(0.3, 0.8, 1.0)
			m.albedo_color = Color.WHITE.lerp(glow, 0.35)
			m.emission_enabled = true
			m.emission = glow
			m.emission_energy_multiplier = 0.9
		"dim":
			m.albedo_color = Color.WHITE.lerp(tint, 0.22).darkened(0.62)
	m.roughness = 0.32
	m.metallic_specular = 0.6
	m.clearcoat_enabled = true
	m.clearcoat = 0.6
	m.clearcoat_roughness = 0.2
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m

## Overlays: the gold of a counted die, the blue of a wild 1, the dim of a die that does not count.
static func overlay(kind: String) -> StandardMaterial3D:
	var key := "ov_" + kind
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	match kind:
		"gold":
			m.albedo_color = Color(1.0, 0.78, 0.25, 0.28)
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		"wild":
			m.albedo_color = Color(0.3, 0.8, 1.0, 0.3)
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		"dim":
			m.albedo_color = Color(0.02, 0.02, 0.03, 0.62)
		"ghost":
			m.albedo_color = Color(1, 1, 1, 0.0)
	_mats[key] = m
	return m

static func felt() -> StandardMaterial3D:
	if _mats.has("felt"):
		return _mats.felt
	var m := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = noise
	var grad := Gradient.new()
	grad.set_color(0, Color("#0f3524"))
	grad.set_color(1, Color("#1a4d35"))
	tex.color_ramp = grad
	m.albedo_texture = tex
	m.uv1_scale = Vector3(6, 6, 6)
	m.roughness = 0.95
	m.metallic_specular = 0.15
	_mats.felt = m
	return m

static func wood(dark := false) -> StandardMaterial3D:
	var key := "wood_dark" if dark else "wood"
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = 0.006
	noise.fractal_octaves = 4
	noise.fractal_lacunarity = 2.6
	# Long grain: the noise stretched along the board.
	var tex := NoiseTexture2D.new()
	tex.width = 1024
	tex.height = 64
	tex.seamless = true
	tex.noise = noise
	var grad := Gradient.new()
	grad.set_color(0, Color("#1e0f08") if not dark else Color("#0e0805"))
	grad.add_point(0.55, Color("#3b2012") if not dark else Color("#1a100a"))
	grad.set_color(grad.get_point_count() - 1, Color("#5a321b") if not dark else Color("#24160d"))
	tex.color_ramp = grad
	m.albedo_texture = tex
	m.uv1_scale = Vector3(3, 1, 1)
	m.roughness = 0.38 if not dark else 0.8
	m.clearcoat_enabled = not dark
	m.clearcoat = 0.5
	_mats[key] = m
	return m

static func leather(tint: Color) -> StandardMaterial3D:
	var key := "leather" + tint.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.25
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	var grad := Gradient.new()
	grad.set_color(0, Color("#2b170d").lerp(tint, 0.12))
	grad.set_color(1, Color("#5b3420").lerp(tint, 0.18))
	tex.color_ramp = grad
	m.albedo_texture = tex
	m.roughness = 0.62
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m

static func brass(tint := Color("#d9a441")) -> StandardMaterial3D:
	var key := "brass" + tint.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.metallic = 0.85
	m.roughness = 0.3
	_mats[key] = m
	return m

## A die face on a CanvasItem: rounded ivory square, pips. `hl` 0..1 glows it.
static func draw_die(ci: CanvasItem, center: Vector2, size: float, value: int, tint := Color.WHITE,
		alpha := 1.0, hl := Color(0, 0, 0, 0)) -> void:
	var r := Rect2(center - Vector2.ONE * size * 0.5, Vector2.ONE * size)
	if hl.a > 0.0:
		var glow := UiTheme.box(Color(hl, hl.a * 0.55), Color(hl, hl.a), int(size * 0.28), maxi(2, int(size * 0.07)), 0)
		ci.draw_style_box(glow, r.grow(size * 0.14))
	var body := UiTheme.box(Color(IVORY.lerp(tint, 0.18), alpha), Color(0, 0, 0, 0.35 * alpha), int(size * 0.2), maxi(1, int(size * 0.04)), 0)
	ci.draw_style_box(body, r)
	if value < 1 or value > 6:
		# Unknown: a question mark.
		ci.draw_string(UiTheme.display_font(), center + Vector2(-size * 0.22, size * 0.28), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, int(size * 0.8), Color(PIP, alpha * 0.6))
		return
	var pr := size * (0.09 if value != 1 else 0.13)
	for p: Vector2 in PIPS[value]:
		ci.draw_circle(center + p * size * 0.5, pr, Color(PIP_ONE if value == 1 else PIP, alpha))
