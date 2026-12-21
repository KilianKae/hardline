class_name ArcView
extends Node2D
## Arcline's battlefield in world units (the scene's camera frames it): the
## ground (a shader reads the heightfield from a float texture: strata, a
## grass or snow lip, scorched crater walls, bedrock), the cannons, shells
## with their smoke trails, the aim preview and every particle. Everything
## here is presentation: `sim` is this peer's copy of the host's terrain and
## cannons, changed only by the shot records it replays and resynced on
## each turn.
##
## Dirt falls: a cut that reaches the surface opens its crater at once; ground
## left hanging over a cave (an auger's tunnel) sinks down with gravity.

const PALETTES := [
	{  # Ochre Downs: a long amber dusk
		"sky": [Color("#1d1533"), Color("#6b3355"), Color("#f2a35e")], "sun": Color("#ffd98a"),
		"hills": [Color("#8d4b5a"), Color("#5b3047")], "cloud": Color("#ffc6a0"),
		"strata": [Color("#b8743a"), Color("#a3602f"), Color("#c98a45"), Color("#8f532c"), Color("#b06a36")],
		"lip": Color("#d8b44a"), "scorch": Color("#2f1d14"), "rock": Color("#3b2a26"), "stars": false,
	},
	{  # Red Mesa: hot noon haze over terraces
		"sky": [Color("#173a6b"), Color("#4f7fb8"), Color("#f6c58f")], "sun": Color("#fff2c4"),
		"hills": [Color("#c97a5c"), Color("#9c4f3d")], "cloud": Color("#ffffff"),
		"strata": [Color("#c4573a"), Color("#d9774b"), Color("#a8432f"), Color("#e09a62"), Color("#b54d35")],
		"lip": Color("#e8a66b"), "scorch": Color("#331611"), "rock": Color("#40221e"), "stars": false,
	},
	{  # Frost Valley: a clear night on snow
		"sky": [Color("#050a1c"), Color("#122c55"), Color("#3d7aa6")], "sun": Color("#e8f2ff"),
		"hills": [Color("#2a4d72"), Color("#1a3354")], "cloud": Color("#9fc4e8"),
		"strata": [Color("#5a6f86"), Color("#4a5d73"), Color("#6b8299"), Color("#3f5063"), Color("#55697f")],
		"lip": Color("#eef6ff"), "scorch": Color("#151b26"), "rock": Color("#1d2430"), "stars": true,
	},
	{  # Twin Peaks: a green spring morning
		"sky": [Color("#3d7fc4"), Color("#88bde6"), Color("#f7e7c2")], "sun": Color("#fffbe6"),
		"hills": [Color("#6f9e7a"), Color("#4c7a5c")], "cloud": Color("#ffffff"),
		"strata": [Color("#7a5a3a"), Color("#8a6943"), Color("#6b4d31"), Color("#9a7a50"), Color("#5e4429")],
		"lip": Color("#6cc04a"), "scorch": Color("#22180f"), "rock": Color("#2e2620"), "stars": false,
	},
]

const SHADER := """
shader_type canvas_item;
uniform sampler2D hmap : filter_linear, repeat_disable;
uniform float world_w = 1920.0;
uniform float world_h = 1120.0;
uniform float bedrock = 1054.0;
uniform vec4 s0 : source_color;
uniform vec4 s1 : source_color;
uniform vec4 s2 : source_color;
uniform vec4 s3 : source_color;
uniform vec4 s4 : source_color;
uniform vec4 lip : source_color;
uniform vec4 scorch : source_color;
uniform vec4 rock : source_color;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
vec3 band(float k) {
	if (k < 0.5) return s0.rgb;
	if (k < 1.5) return s1.rgb;
	if (k < 2.5) return s2.rgb;
	if (k < 3.5) return s3.rgb;
	return s4.rgb;
}
void fragment() {
	vec2 wp = UV * vec2(world_w, world_h);
	vec2 hs = texture(hmap, vec2(UV.x, 0.5)).rg;
	float top = hs.r;
	float d = wp.y - top;
	float aa = max(fwidth(wp.y), 0.5);
	float a = smoothstep(-aa, aa, d);
	if (a <= 0.001) discard;
	float warp = vnoise(vec2(wp.x * 0.004, wp.y * 0.006)) * 46.0 + sin(wp.x * 0.0031) * 22.0;
	float b = (wp.y + warp) / 38.0;
	vec3 c = band(mod(floor(b), 5.0));
	// soft band edges, grain and pebbles
	c *= 0.93 + 0.1 * smoothstep(0.0, 0.25, fract(b));
	c *= 0.88 + 0.22 * vnoise(wp * 0.45);
	float peb = step(0.93, vnoise(wp * 0.11 + vec2(13.0, 7.0)));
	c = mix(c, c * 1.28, peb * 0.6);
	c *= mix(1.0, 0.58, smoothstep(0.0, 520.0, d));
	// the lip: grass or snow, scorched black where blasts have been
	float lw = 8.0 + vnoise(vec2(wp.x * 0.09, 3.0)) * 5.0;
	float on_lip = 1.0 - smoothstep(lw - 1.5, lw, d);
	vec3 lc = mix(lip.rgb, scorch.rgb, hs.g);
	c = mix(c, scorch.rgb * 1.3, hs.g * (1.0 - smoothstep(lw, lw + 30.0, d)) * 0.75);
	c = mix(c, lc, on_lip);
	c = mix(c, lc * 1.22 + vec3(0.04), (1.0 - smoothstep(0.0, 2.2, d)) * (1.0 - hs.g * 0.7));
	// a dark seam under the lip
	c *= 1.0 - 0.25 * (smoothstep(lw - 1.5, lw, d) - smoothstep(lw, lw + 3.0, d));
	float r = smoothstep(bedrock - 8.0, bedrock, wp.y + vnoise(vec2(wp.x * 0.05, 1.0)) * 10.0);
	c = mix(c, rock.rgb * (0.85 + 0.3 * vnoise(wp * 0.2)), r);
	COLOR = vec4(c, a);
}
"""

var sim := ArcSim.new()
var style := 0
var pal: Dictionary = PALETTES[0]
## Drawn surface (dirt falling toward sim.top) and its fall speed per column.
var shown := PackedFloat32Array()
var _fall_v := PackedFloat32Array()
var scorch := PackedFloat32Array()
var _dirty := true
var _img: Image
var _tex: ImageTexture
var _terrain: Sprite2D
var _mat: ShaderMaterial
var units: UnitLayer
var fx: Sparks
var colors := {}  # seat -> Color
var names := {}   # seat -> String
## seat -> presentation of each cannon.
var looks := {}
var active := -1
## [angle, power] of the active cannon's aim, or empty.
var aim: Array = []
var aim_alpha := 0.0
## Shells in flight: [kind, pos, vel, id, bomblet]
var shells: Array = []
var time := 0.0
## seat -> where its last shot first went off (drawn on its next turn).
var last_hit := {}
## The flood as drawn (eases up to sim.tide).
var _tide_shown := ArcSim.NO_TIDE
## Brief screen flash intensity on heavy ordnance impacts (decays quickly).
var screen_flash := 0.0

class Look:
	var y := 0.0
	var angle := 45.0
	var recoil := 0.0
	var flash := 0.0
	var fall: Array = []  # [t0, t1, from, to]
	var dead := false
	var hp := 100
	var hurt := 0.0
	var smoke_in := 0.0

func _ready() -> void:
	_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	_mat.shader = sh
	_terrain = Sprite2D.new()
	_terrain.centered = false
	_terrain.material = _mat
	add_child(_terrain)
	units = UnitLayer.new()
	units.view = self
	add_child(units)
	fx = Sparks.new()
	fx.view = self
	add_child(fx)

# --- Terrain -------------------------------------------------------------------------------

## A new landscape (round start).
func load_round(info: Dictionary) -> void:
	style = int(info.get("style", 0)) % PALETTES.size()
	pal = PALETTES[style]
	sim = ArcSim.new()
	sim.width = float(info.get("width", 1920.0))
	sim.top = (info.get("tops", PackedFloat32Array()) as PackedFloat32Array).duplicate()
	sim.wind = float(info.get("wind", 0.0))
	sim.tide = float(info.get("tide", ArcSim.NO_TIDE))
	_tide_shown = sim.tide
	sim.load_rows(info.get("cannons", []))
	shown = sim.top.duplicate()
	_fall_v = PackedFloat32Array()
	_fall_v.resize(shown.size())
	scorch = PackedFloat32Array()
	scorch.resize(shown.size())
	looks.clear()
	last_hit.clear()
	for c in sim.cannons:
		var l := Look.new()
		l.y = c.y
		l.angle = 45.0 if c.x < sim.width * 0.5 else 135.0
		l.hp = c.hp
		l.dead = not c.alive
		looks[c.seat] = l
	shells.clear()
	fx.clear()
	var strata: Array = pal.strata
	for i in range(5):
		_mat.set_shader_parameter("s%d" % i, strata[i])
	_mat.set_shader_parameter("lip", pal.lip)
	_mat.set_shader_parameter("scorch", pal.scorch)
	_mat.set_shader_parameter("rock", pal.rock)
	_mat.set_shader_parameter("world_w", sim.width)
	_mat.set_shader_parameter("world_h", ArcSim.H + 40.0)
	_mat.set_shader_parameter("bedrock", ArcSim.BEDROCK)
	_img = null
	_dirty = true
	_upload()

## The host's terrain and cannons at a turn's start (should already match).
func resync(tops: PackedFloat32Array, rows: Array) -> void:
	if tops.size() == sim.top.size() and tops != sim.top:
		print("[arc] terrain resync (%d columns differed)" % _diff(tops, sim.top))
	if tops.size() == sim.top.size() or sim.top.is_empty():
		sim.top = tops.duplicate()
		if shown.size() != tops.size():
			shown = tops.duplicate()
			_fall_v.resize(tops.size())
			scorch.resize(tops.size())
		for i in range(shown.size()):
			if absf(shown[i] - sim.top[i]) > 0.01 and _fall_v[i] == 0.0:
				shown[i] = sim.top[i]
		_dirty = true
	var hp := {}
	for c in sim.cannons:
		hp[c.seat] = c.hp
	sim.load_rows(rows)
	for c in sim.cannons:
		var l: Look = looks.get(c.seat)
		if l == null:
			l = Look.new()
			looks[c.seat] = l
		if l.fall.is_empty():
			l.y = c.y
		l.hp = c.hp
		l.dead = not c.alive

static func _diff(a: PackedFloat32Array, b: PackedFloat32Array) -> int:
	var n := 0
	for i in range(mini(a.size(), b.size())):
		if a[i] != b[i]:
			n += 1
	return n

## A blast or a tunnel bite (replay): the same cut the host made.
func apply_cut(c: Vector2, r: float) -> void:
	var a := maxi(0, sim.col_of(c.x - r))
	var b := mini(sim.top.size() - 1, sim.col_of(c.x + r))
	var opens: Array[int] = []
	for i in range(a, b + 1):
		var dx := (i + 0.5) * ArcSim.COL - c.x
		if absf(dx) >= r:
			continue
		var hc := sqrt(r * r - dx * dx)
		if c.y - hc <= sim.top[i]:
			opens.append(i)
		var s := 1.0 - absf(dx) / (r * 1.05)
		if c.y - hc <= sim.top[i] + 6.0:
			scorch[i] = maxf(scorch[i], clampf(s * 1.6, 0.0, 1.0))
	sim.cut(c, r)
	for i in opens:
		shown[i] = maxf(shown[i], sim.top[i])
	_dirty = true

func _upload() -> void:
	var n := shown.size()
	if n == 0:
		return
	var data := PackedFloat32Array()
	data.resize(n * 2)
	for i in range(n):
		data[i * 2] = shown[i]
		data[i * 2 + 1] = scorch[i]
	var bytes := data.to_byte_array()
	if _img == null or _img.get_width() != n:
		_img = Image.create_from_data(n, 1, false, Image.FORMAT_RGF, bytes)
		_tex = ImageTexture.create_from_image(_img)
		_mat.set_shader_parameter("hmap", _tex)
		# The sprite spans the world: a 1x1 white texture scaled up.
		var white := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		white.fill(Color.WHITE)
		_terrain.texture = ImageTexture.create_from_image(white)
		_terrain.scale = Vector2(sim.width, ArcSim.H + 40.0)
	else:
		_img.set_data(n, 1, false, Image.FORMAT_RGF, bytes)
		_tex.update(_img)
	_dirty = false

func surface(x: float) -> float:
	var i := sim.col_of(x)
	if i < 0 or i >= shown.size():
		return ArcSim.H
	return shown[i]

# --- Per frame -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	time += delta
	# Hanging dirt falls.
	var falling := 0
	for i in range(shown.size()):
		var t := sim.top[i]
		if shown[i] < t - 0.01:
			_fall_v[i] += 1400.0 * delta
			shown[i] = minf(t, shown[i] + _fall_v[i] * delta)
			falling += 1
			if randf() < delta * 6.0:
				fx.dust(Vector2((i + 0.5) * ArcSim.COL, shown[i]), pal.strata[i % 5])
		else:
			if shown[i] > t + 0.01:
				shown[i] = t
			_fall_v[i] = 0.0
	if falling > 0:
		_dirty = true
	if _dirty:
		_upload()
	for seat: int in looks:
		var l: Look = looks[seat]
		l.recoil = maxf(0.0, l.recoil - delta * 3.5)
		l.flash = maxf(0.0, l.flash - delta * 4.0)
		l.hurt = maxf(0.0, l.hurt - delta * 2.0)
		if l.dead:
			l.smoke_in -= delta
			if l.smoke_in <= 0.0:
				l.smoke_in = 0.16 + randf() * 0.12
				var c := sim.cannon(seat)
				if c != null:
					fx.smoke(Vector2(c.x + randf_range(-6, 6), l.y - 10.0), 0.6, Color(0.12, 0.11, 0.11, 0.55), sim.wind)
	aim_alpha = move_toward(aim_alpha, 1.0 if not aim.is_empty() else 0.0, delta * 5.0)
	screen_flash = maxf(0.0, screen_flash - delta * 2.2)
	if sim.tide < ArcSim.NO_TIDE:
		_tide_shown = minf(_tide_shown, ArcSim.H + 60.0)
		_tide_shown = move_toward(_tide_shown, sim.tide, delta * 40.0)
	else:
		_tide_shown = ArcSim.NO_TIDE
	units.queue_redraw()

## Where a cannon is drawn at playback time `t` (falls run on the record's clock).
func cannon_y(seat: int, t: float) -> float:
	var l: Look = looks.get(seat)
	if l == null:
		return 0.0
	if not l.fall.is_empty():
		var t0 := float(l.fall[0])
		var t1 := float(l.fall[1])
		if t >= t1:
			l.y = float(l.fall[3])
			l.fall = []
		elif t >= t0:
			var f := (t - t0) / maxf(0.001, t1 - t0)
			return lerpf(float(l.fall[2]), float(l.fall[3]), f * f)
		else:
			return float(l.fall[2])
	return l.y

func color_of(seat: int) -> Color:
	return colors.get(seat, Color("#cfd6e0"))

# --- Effects (the scene calls these as the shot plays) -------------------------------------

func muzzle(seat: int, angle: float) -> void:
	var c := sim.cannon(seat)
	var l: Look = looks.get(seat)
	if c == null or l == null:
		return
	l.angle = angle
	l.recoil = 1.0
	l.flash = 1.0
	var tip := Vector2(c.x, l.y - ArcSim.BODY_UP - 3.0) + Vector2(cos(deg_to_rad(angle)), -sin(deg_to_rad(angle))) * ArcSim.BARREL
	var dir := Vector2(cos(deg_to_rad(angle)), -sin(deg_to_rad(angle)))
	fx.flash(tip, 22.0, Color(1.0, 0.85, 0.5))
	for i in range(7):
		fx.smoke(tip + dir * randf_range(0, 10), 0.9, Color(0.85, 0.82, 0.78, 0.5), sim.wind, dir * randf_range(40, 140))
	for i in range(8):
		fx.spark(tip, dir.rotated(randf_range(-0.5, 0.5)) * randf_range(200, 420), Color(1.0, 0.8, 0.35))

func boom(at: Vector2, r: float, kind: int) -> void:
	var dirt: Color = pal.strata[int(absf(at.y)) / 38 % 5]
	fx.explosion(at, r, kind, dirt, pal.lip, sim.wind)

func dig(at: Vector2, r: float) -> void:
	var dirt: Color = pal.strata[int(absf(at.y)) / 38 % 5]
	fx.dig(at, r, dirt)

func death(seat: int) -> void:
	var c := sim.cannon(seat)
	var l: Look = looks.get(seat)
	if c == null or l == null:
		return
	l.dead = true
	var at := Vector2(c.x, cannon_y(seat, clock) - 10.0)
	fx.explosion(at, 46.0, 9, color_of(seat).darkened(0.4), color_of(seat), sim.wind)
	for i in range(10):
		fx.chunk(at, Vector2(randf_range(-260, 260), randf_range(-520, -200)), color_of(seat).darkened(randf_range(0.1, 0.5)), randf_range(3.0, 6.0))

## The flood took a cannon: bubbles, the wreck goes dark.
func sink(seat: int) -> void:
	var c := sim.cannon(seat)
	var l: Look = looks.get(seat)
	if c == null or l == null:
		return
	l.dead = true
	for i in range(18):
		fx.smoke(Vector2(c.x + randf_range(-14, 14), l.y - 6), 0.8, Color(0.8, 0.92, 1.0, 0.5), 0.0, Vector2(0, randf_range(-80, -30)))

func tide_y() -> float:
	return _tide_shown

## A shell lands on a cannon: sparks and a ding.
func ding(at: Vector2, seat: int) -> void:
	var l: Look = looks.get(seat)
	if l != null:
		l.hurt = 1.0
	for i in range(14):
		fx.spark(at, Vector2.from_angle(randf() * TAU) * randf_range(150, 480), Color(1.0, 0.95, 0.7))

# --- Drawing: cannons, shells, the aim ------------------------------------------------------

class UnitLayer extends Node2D:
	var view: ArcView

	func _draw() -> void:
		var v := view
		var t := v.time
		for c in v.sim.cannons:
			var l: Look = v.looks.get(c.seat)
			if l == null:
				continue
			_cannon(c, l, v.cannon_y(c.seat, v.play_clock()), v.color_of(c.seat), c.seat == v.active)
		var ty := v.tide_y()
		if ty < ArcSim.H + 50.0:
			_flood(ty, t)
		if not v.aim.is_empty() and v.active >= 0 and v.aim_alpha > 0.01:
			if v.last_hit.has(v.active):
				_last_mark(v.last_hit[v.active], v.color_of(v.active), v.aim_alpha)
			_aim(v.active, float(v.aim[0]), float(v.aim[1]))
		for s: Array in v.shells:
			_shell(int(s[0]), s[1], s[2], bool(s[4]), t)

	func _flood(ty: float, t: float) -> void:
		var w := view.sim.width
		var water := Color(0.13, 0.42, 0.62, 0.72)
		draw_rect(Rect2(-200, ty, w + 400, ArcSim.H + 200 - ty), water)
		var pts := PackedVector2Array()
		var x := -200.0
		while x <= w + 200.0:
			pts.append(Vector2(x, ty + sin(x * 0.03 + t * 2.4) * 3.0 + sin(x * 0.011 - t * 1.3) * 2.0))
			x += 12.0
		draw_polyline(pts, Color(0.75, 0.92, 1.0, 0.85), 3.0)
		draw_rect(Rect2(-200, ty + 6, w + 400, 10), Color(0.4, 0.7, 0.9, 0.25))
		# Animated surface foam crests and subtle underwater caustic ribbons.
		var fx := -160.0 + fmod(t * 18.0, 64.0)
		while fx <= w + 160.0:
			var wy := ty + sin(fx * 0.03 + t * 2.4) * 3.0 + sin(fx * 0.011 - t * 1.3) * 2.0
			var fa := 0.28 + 0.18 * sin(fx * 0.05 + t * 3.1)
			draw_line(Vector2(fx, wy + 2.5), Vector2(fx + 18.0, wy + 2.5), Color(0.92, 0.98, 1.0, fa), 2.0, true)
			fx += 64.0
		for layer in range(3):
			var depth := 22.0 + layer * 28.0
			if ty + depth > ArcSim.H + 40.0:
				break
			var cpts := PackedVector2Array()
			var cx := -200.0
			var spd := (1.4 + layer * 0.45) * (1.0 if layer % 2 == 0 else -1.0)
			while cx <= w + 200.0:
				var cy := ty + depth + sin(cx * (0.018 + layer * 0.006) + t * spd + layer * 2.1) * (4.5 - layer * 0.8)
				cpts.append(Vector2(cx, cy))
				cx += 24.0
			draw_polyline(cpts, Color(0.7, 0.94, 1.0, 0.14 - layer * 0.03), 2.5 - layer * 0.5, true)

	## Drawn in local units scaled by K around the ground point under it.
	const K := 1.45

	func _cannon(c: ArcSim.Cannon, l: Look, y: float, col: Color, on_turn: bool) -> void:
		var x := c.x
		if on_turn:
			var pulse := 0.5 + 0.5 * sin(view.time * 6.0)
			draw_arc(Vector2(x, y - 12), 34.0 + pulse * 4.0, 0, TAU, 40, Color(col, 0.3 + pulse * 0.3), 2.5)
		draw_set_transform(Vector2(x, y), 0.0, Vector2(K, K))
		# Subtle curved ground-contact shadow grounding the cannon on the slope.
		var sh_outer := PackedVector2Array()
		var sh_inner := PackedVector2Array()
		for k in range(16):
			var ang := TAU * k / 16.0
			sh_outer.append(Vector2(cos(ang) * 16.5, sin(ang) * 3.2 + 0.6))
			sh_inner.append(Vector2(cos(ang) * 12.5, sin(ang) * 1.8 + 0.3))
		draw_colored_polygon(sh_outer, Color(0, 0, 0, 0.28))
		draw_colored_polygon(sh_inner, Color(0, 0, 0, 0.24))
		if l.dead:
			# A wreck: a scorched hull, the barrel askew.
			var wreck := Color(0.16, 0.14, 0.13)
			draw_rect(Rect2(-13, -7, 26, 7), wreck)
			draw_circle(Vector2(0, -8), 8.0, wreck.lightened(0.05))
			draw_line(Vector2(0, -9), Vector2(0, -9) + Vector2.from_angle(-0.25 if l.angle < 90.0 else PI + 0.25) * 15.0, wreck, 4.0)
			draw_rect(Rect2(-10, -4, 20, 2), col.darkened(0.6))
			draw_set_transform(Vector2.ZERO)
			return
		var hurt := l.hurt
		var body := col.lerp(Color.WHITE, hurt * 0.6)
		var dark := col.darkened(0.45)
		var a := deg_to_rad(l.angle)
		var dir := Vector2(cos(a), -sin(a))
		var pivot := Vector2(0, -(ArcSim.BODY_UP + 3.0) / K)
		var blen := ArcSim.BARREL / K
		# Barrel (behind the dome), pulled back on recoil.
		var back := l.recoil * l.recoil * 6.0
		var b0 := pivot + dir * (3.0 - back)
		var b1 := pivot + dir * (blen - back)
		draw_line(b0, b1, Color(0.1, 0.1, 0.12), 7.0)
		draw_line(b0, b1, Color(0.46, 0.48, 0.52), 4.0)
		draw_line(b1 - dir * 4.0, b1, Color(0.18, 0.18, 0.2), 7.5)
		if l.flash > 0.0:
			draw_circle(b1 + dir * 4.0, 6.0 + l.flash * 8.0, Color(1.0, 0.9, 0.55, l.flash))
		# Treads
		draw_rect(Rect2(-14, -7, 28, 7), Color(0.1, 0.1, 0.12))
		for k in range(5):
			draw_circle(Vector2(-10.0 + k * 5.0, -3.5), 2.4, Color(0.34, 0.35, 0.38))
		# Hull and dome
		var hull := PackedVector2Array([Vector2(-15, -7), Vector2(15, -7), Vector2(11, -13), Vector2(-11, -13)])
		draw_colored_polygon(hull, dark)
		draw_circle(pivot, 8.5, body)
		draw_rect(Rect2(-12, -13, 24, 3), body)
		draw_arc(pivot, 8.5, PI + 0.4, TAU - 0.4, 12, body.lightened(0.35), 2.0)
		draw_circle(pivot + Vector2(-3, -3), 2.2, Color(1, 1, 1, 0.55))
		if on_turn:
			_pennant(col)
		draw_set_transform(Vector2.ZERO)

	## A pennant on a short mast at the back of the cannon on its turn: it
	## streams downwind, longer and livelier the harder the wind blows.
	func _pennant(col: Color) -> void:
		var w := view.sim.wind
		var f := clampf(absf(w) / ArcSim.WIND_MAX, 0.0, 1.0)
		var side := -1.0 if w >= 0.0 else 1.0  # the mast stands upwind of the dome
		var foot := Vector2(side * 13.0, -8.0)
		var tip := foot + Vector2(0, -15)
		draw_line(foot, tip, Color(0.1, 0.1, 0.12), 3.0)
		draw_line(foot, tip, Color(0.75, 0.75, 0.78), 1.5)
		var dir := signf(w) if absf(w) > 0.05 else 0.0
		var length := 7.0 + 15.0 * f
		var droop := (1.0 - f) * 9.0
		var t := view.time * (3.0 + 9.0 * f)
		var pts := PackedVector2Array([tip])
		for k in range(1, 6):
			var u := k / 5.0
			pts.append(tip + Vector2(dir * length * u + (0.0 if dir != 0.0 else 2.0 * u), droop * u + sin(t - u * 4.0) * (1.0 + 2.5 * f) * u))
		for k in range(5, 0, -1):
			var u := k / 5.0
			pts.append(tip + Vector2(dir * length * u, 6.0 * (1.0 - u * 0.75) + droop * u + sin(t - u * 4.0) * (1.0 + 2.5 * f) * u))
		draw_colored_polygon(pts, col.lightened(0.25))
		draw_polyline(pts, Color(0, 0, 0, 0.45), 1.0)

	## Where this cannon's last shot landed: a cross to correct from, big
	## enough to find at the overview zoom, with a label.
	func _last_mark(p: Vector2, col: Color, a: float) -> void:
		var s := 15.0
		var c := Color(col.lightened(0.45), 0.95 * a)
		for d: Vector2 in [Vector2(s, s), Vector2(s, -s)]:
			draw_line(p - d, p + d, Color(0, 0, 0, 0.6 * a), 9.0)
		for d: Vector2 in [Vector2(s, s), Vector2(s, -s)]:
			draw_line(p - d, p + d, c, 4.5)
		var r := 24.0 + sin(view.time * 3.0) * 3.0
		draw_arc(p, r, 0, TAU, 32, Color(0, 0, 0, 0.35 * a), 5.0)
		draw_arc(p, r, 0, TAU, 32, Color(c, 0.65 * a), 2.5)
		var f := ThemeDB.fallback_font
		var at := p + Vector2(-60, -r - 10)
		# On (or by) a cannon the label goes below, clear of its name tag.
		for cn: ArcSim.Cannon in view.sim.cannons:
			if cn.alive and absf(cn.x - p.x) < 70.0 and absf(view.cannon_y(cn.seat, view.play_clock()) - p.y) < 90.0:
				at = p + Vector2(-60, r + 22)
				break
		draw_string_outline(f, at, "LAST SHOT", HORIZONTAL_ALIGNMENT_CENTER, 120, 17, 6, Color(0, 0, 0, 0.75 * a))
		draw_string(f, at, "LAST SHOT", HORIZONTAL_ALIGNMENT_CENTER, 120, 17, c)

	## The first moments of the shot only (gravity, no wind): enough to see
	## the line it leaves on, not where it lands.
	func _aim(seat: int, angle: float, power: float) -> void:
		var v := view
		var c := v.sim.cannon(seat)
		if c == null or not c.alive:
			return
		var col := v.color_of(seat)
		var y := v.cannon_y(seat, v.play_clock())
		var a := deg_to_rad(angle)
		var dir := Vector2(cos(a), -sin(a))
		var p0 := Vector2(c.x, y - ArcSim.BODY_UP - 3.0) + dir * ArcSim.BARREL
		var vel := ArcSim.launch_velocity(angle, power)
		var g := Vector2(0, ArcSim.GRAVITY)
		var dots := 11
		var span := 0.40
		for k in range(1, dots + 1):
			var tt := span * k / dots
			var p := p0 + vel * tt + g * (0.5 * tt * tt)
			var fade := (1.0 - float(k - 1) / dots) * v.aim_alpha
			var flow := 0.75 + 0.25 * sin(view.time * 7.0 - k * 0.6)
			var r := 4.2 - k * 0.2
			draw_circle(p, r + 2.4, Color(0, 0, 0, 0.72 * fade))
			draw_circle(p, r, Color(col.lightened(0.55), fade * flow))
		# A power gauge arc around the cannon.
		var pf := clampf(power / 100.0, 0.0, 1.0)
		var base := Vector2(c.x, y - 10)
		draw_arc(base, 40.0, -a - 0.5, -a + 0.5, 16, Color(0, 0, 0, 0.68 * v.aim_alpha), 8.5)
		draw_arc(base, 40.0, -a - 0.5, -a - 0.5 + pf, 16, Color(col.lightened(0.35), 0.98 * v.aim_alpha), 4.2)

	func _shell(kind: int, p: Vector2, vel: Vector2, bomblet: bool, t: float) -> void:
		var d := vel.normalized() if vel.length() > 1.0 else Vector2.RIGHT
		draw_circle(p, 9.0 if not bomblet else 6.0, Color(1.0, 0.8, 0.4, 0.22))
		match kind:
			ArcSim.Shell.CLUSTER:
				if bomblet:
					draw_circle(p, 3.6, Color("#ffcf4a"))
					draw_circle(p, 1.6, Color("#5a3a12"))
				else:
					draw_circle(p, 6.5, Color("#2b2b30"))
					draw_arc(p, 6.5, t * 8.0, t * 8.0 + PI, 8, Color("#ffcf4a"), 2.5)
					draw_circle(p - d * 2.0, 2.0, Color("#ffcf4a"))
			ArcSim.Shell.DIGGER:
				var tip := p + d * 9.0
				var side := d.orthogonal() * 4.5
				draw_colored_polygon(PackedVector2Array([tip, p - d * 5.0 + side, p - d * 5.0 - side]), Color("#c9ced8"))
				draw_line(p - d * 5.0 + side * 0.6, tip - d * 3.0, Color("#6b7280"), 1.5)
				draw_line(p - d * 5.0, p - d * 9.0, Color("#ff7a3a"), 3.0)
			ArcSim.Shell.BOUNCER:
				draw_circle(p, 5.8, Color("#7be37b"))
				draw_arc(p, 5.8, -t * 12.0, -t * 12.0 + 2.0, 6, Color("#1f5f2a"), 2.0)
				draw_circle(p + Vector2(-1.8, -1.8), 1.6, Color(1, 1, 1, 0.8))
			_:
				draw_circle(p, 5.2, Color("#1d1e22"))
				draw_circle(p + d * 1.5, 3.0, Color("#6c6f78"))
				draw_circle(p - d * 4.5, 2.4, Color("#ff9a3a"))

## The record's clock, for falls (the scene sets it while a shot plays).
var clock := 0.0
func play_clock() -> float:
	return clock

# --- Particles -------------------------------------------------------------------------------

class Sparks extends Node2D:
	var view: ArcView
	## [pos, vel, life, max_life, size, color, kind, spin, grow]
	var parts: Array = []
	## [pos, r0, r1, life, max_life, color, width]
	var rings: Array = []
	## [pos, r, life, max_life, color]
	var flashes: Array = []

	const DEBRIS := 0
	const SMOKE := 1
	const SPARK := 2
	const FIRE := 3
	const DUST := 4
	const EMBER := 5

	func clear() -> void:
		parts.clear()
		rings.clear()
		flashes.clear()

	func _add(pos: Vector2, vel: Vector2, life: float, size: float, col: Color, kind: int, grow := 0.0) -> void:
		if parts.size() > 1400:
			parts.pop_front()
		parts.append([pos, vel, life, life, size, col, kind, randf_range(-8.0, 8.0), grow])

	func flash(pos: Vector2, r: float, col: Color, life := 0.09) -> void:
		flashes.append([pos, r, life, life, col])

	func ring(pos: Vector2, r0: float, r1: float, life: float, col: Color, width := 4.0) -> void:
		rings.append([pos, r0, r1, life, life, col, width])

	func smoke(pos: Vector2, life: float, col: Color, wind: float, vel := Vector2.ZERO) -> void:
		_add(pos, vel + Vector2(wind * 4.0 + randf_range(-12, 12), randf_range(-40, -15)), life * randf_range(0.8, 1.3), randf_range(5.0, 9.0), col, SMOKE, randf_range(14.0, 26.0))

	func trail(pos: Vector2, col: Color, wind: float) -> void:
		_add(pos, Vector2(wind * 2.0, randf_range(-12, -4)), randf_range(0.5, 0.8), randf_range(2.0, 3.2), col, SMOKE, randf_range(7.0, 11.0))

	func spark(pos: Vector2, vel: Vector2, col: Color) -> void:
		_add(pos, vel, randf_range(0.2, 0.5), randf_range(1.5, 2.6), col, SPARK)

	func chunk(pos: Vector2, vel: Vector2, col: Color, size: float) -> void:
		_add(pos, vel, randf_range(1.4, 2.4), size, col, DEBRIS)

	func dust(pos: Vector2, col: Color) -> void:
		_add(pos + Vector2(randf_range(-3, 3), 0), Vector2(randf_range(-20, 20), randf_range(-30, -5)), randf_range(0.5, 0.9), randf_range(3.0, 5.0), Color(col.lightened(0.15), 0.55), DUST, 10.0)

	func explosion(at: Vector2, r: float, kind: int, dirt: Color, lip: Color, wind: float) -> void:
		var big := r / 42.0
		flash(at, r * 2.4, Color(1.0, 0.97, 0.85), 0.1)
		flash(at, r * 1.6, Color(1.0, 0.75, 0.3), 0.22)
		ring(at, r * 0.4, r * 3.0, 0.38, Color(1.0, 0.9, 0.7, 0.85), 6.0 * big)
		ring(at, r * 0.2, r * 1.8, 0.55, Color(dirt.lightened(0.3), 0.5), 10.0 * big)
		# Heavy ordnance impact: extra crisp shockwave ring + brief screen flash.
		if r >= 35.0 or kind == ArcSim.Shell.DIGGER or kind == 9:
			ring(at, r * 0.55, r * 4.3, 0.44, Color(1.0, 0.97, 0.9, 0.92), 3.6 * big)
			if view != null:
				view.screen_flash = maxf(view.screen_flash, clampf(0.14 + big * 0.12, 0.14, 0.30))
		var n := int(22 + r * 0.7)
		for i in range(n):
			var ang := randf_range(PI * 1.05, PI * 1.95) if i % 3 != 0 else randf() * TAU
			var sp := randf_range(180.0, 560.0) * (0.7 + big * 0.45)
			var col := dirt.darkened(randf_range(-0.15, 0.35)) if i % 4 != 0 else lip
			chunk(at + Vector2.from_angle(ang) * r * 0.3, Vector2.from_angle(ang) * sp, col, randf_range(2.0, 4.6) * (0.8 + big * 0.3))
		# Fire: dark red billows outside, a hot yellow-white core.
		for i in range(int(8 + r * 0.25)):
			var off := Vector2.from_angle(randf() * TAU) * randf_range(r * 0.2, r * 0.75)
			_add(at + off, off * 3.0 + Vector2(0, -90), randf_range(0.35, 0.65), randf_range(r * 0.28, r * 0.45), Color(0.85, randf_range(0.22, 0.4), 0.1, 0.85), FIRE, r * 0.8)
		for i in range(int(5 + r * 0.15)):
			var off := Vector2.from_angle(randf() * TAU) * randf_range(0.0, r * 0.4)
			_add(at + off, off * 2.5 + Vector2(0, -60), randf_range(0.2, 0.4), randf_range(r * 0.22, r * 0.36), Color(1.0, randf_range(0.75, 0.95), 0.45, 0.95), FIRE, r * 0.6)
		# A few big clods thrown high.
		for i in range(int(3 + r * 0.08)):
			chunk(at, Vector2(randf_range(-240, 240), randf_range(-700, -380)), dirt.darkened(randf_range(0.05, 0.3)), randf_range(5.0, 8.0))
		for i in range(int(6 + r * 0.2)):
			var off := Vector2.from_angle(randf() * TAU) * randf_range(0.0, r * 0.7)
			_add(at + off + Vector2(0, -r * 0.2), Vector2(wind * 5.0 + randf_range(-25, 25), randf_range(-70, -25)), randf_range(1.6, 2.8), randf_range(r * 0.2, r * 0.35), Color(0.24, 0.22, 0.21, 0.6), SMOKE, r * 0.5)
		for i in range(int(10 + r * 0.3)):
			_add(at, Vector2.from_angle(randf_range(PI, TAU)) * randf_range(200, 650), randf_range(0.5, 1.2), randf_range(1.4, 2.4), Color(1.0, 0.75, 0.3), EMBER)
		if kind == ArcSim.Shell.DIGGER:
			for i in range(16):
				chunk(at, Vector2(randf_range(-160, 160), randf_range(-620, -320)), dirt.darkened(randf_range(0.0, 0.3)), randf_range(2.5, 5.0))

	func dig(at: Vector2, r: float, dirt: Color) -> void:
		for i in range(5):
			chunk(at, Vector2(randf_range(-140, 140), randf_range(-360, -120)), dirt.darkened(randf_range(0.0, 0.3)), randf_range(1.8, 3.4))
		_add(at, Vector2(0, -30), 0.6, r * 0.6, Color(dirt.lightened(0.2), 0.4), DUST, 20.0)

	func _process(delta: float) -> void:
		var v := view
		var keep: Array = []
		for p: Array in parts:
			p[2] = float(p[2]) - delta
			if float(p[2]) <= 0.0:
				continue
			var kind := int(p[6])
			var vel: Vector2 = p[1]
			var pos: Vector2 = p[0]
			match kind:
				DEBRIS, SPARK, EMBER:
					vel.y += (900.0 if kind == DEBRIS else 600.0) * delta
					vel.x += v.sim.wind * 3.0 * delta
					pos += vel * delta
					if kind == DEBRIS:
						var gy := v.surface(pos.x)
						if pos.y >= gy and vel.y > 0.0:
							pos.y = gy
							if vel.length() < 90.0:
								vel = Vector2.ZERO
								p[2] = minf(float(p[2]), 0.6)
							else:
								vel = Vector2(vel.x * 0.45, -vel.y * 0.3)
				SMOKE, DUST:
					vel *= 1.0 - delta * 1.8
					vel.x += v.sim.wind * 6.0 * delta
					vel.y -= 14.0 * delta
					pos += vel * delta
					p[4] = float(p[4]) + float(p[8]) * delta
				FIRE:
					vel *= 1.0 - delta * 5.0
					pos += vel * delta
					p[4] = float(p[4]) + float(p[8]) * delta
			p[0] = pos
			p[1] = vel
			keep.append(p)
		parts = keep
		rings = rings.filter(func(r: Array) -> bool:
			r[3] = float(r[3]) - delta
			return float(r[3]) > 0.0)
		flashes = flashes.filter(func(f: Array) -> bool:
			f[2] = float(f[2]) - delta
			return float(f[2]) > 0.0)
		queue_redraw()

	func _draw() -> void:
		for p: Array in parts:
			var kind := int(p[6])
			var f := float(p[2]) / float(p[3])
			var col: Color = p[5]
			var pos: Vector2 = p[0]
			var s := float(p[4])
			match kind:
				DEBRIS:
					var a := float(p[7]) * (1.0 - f)
					var x := Vector2(cos(a), sin(a)) * s
					var y := x.orthogonal()
					draw_colored_polygon(PackedVector2Array([pos - x - y, pos + x - y, pos + x + y, pos - x + y]), Color(col, minf(1.0, f * 3.0)))
				SMOKE, DUST:
					draw_circle(pos, s, Color(col, col.a * f * f))
				FIRE:
					var c2 := col.lerp(Color(0.25, 0.12, 0.08), (1.0 - f) * 0.8)
					draw_circle(pos, s, Color(c2, col.a * minf(1.0, f * 1.6)))
					draw_circle(pos + Vector2(-s * 0.2, -s * 0.25), s * 0.55, Color(c2.lightened(0.25), col.a * f * 0.7))
				SPARK, EMBER:
					var vel: Vector2 = p[1]
					draw_line(pos, pos - vel * 0.025, Color(col, f), s)
		for r: Array in rings:
			var f := 1.0 - float(r[3]) / float(r[4])
			var e := 1.0 - (1.0 - f) * (1.0 - f)
			var col: Color = r[5]
			draw_arc(r[0], lerpf(float(r[1]), float(r[2]), e), 0, TAU, 48, Color(col, col.a * (1.0 - f)), float(r[6]) * (1.0 - f) + 1.0)
		for fl: Array in flashes:
			var f := float(fl[2]) / float(fl[3])
			var col: Color = fl[4]
			var r := float(fl[1]) * (0.75 + 0.35 * (1.0 - f))
			# A soft glow: rings of falling alpha, a hot core.
			for k in range(5):
				var rr := r * (1.0 - k * 0.17)
				draw_circle(fl[0], rr, Color(col, f * (0.12 + k * 0.07)))
			draw_circle(fl[0], r * 0.22, Color(1, 1, 1, f * 0.8))
		if view != null and view.screen_flash > 0.005:
			draw_rect(Rect2(-400.0, -600.0, view.sim.width + 800.0, ArcSim.H + 1000.0), Color(1.0, 0.96, 0.88, view.screen_flash))
