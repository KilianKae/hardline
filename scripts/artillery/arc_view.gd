class_name ArcView
extends Node2D
## Arcline's battlefield in world units (the scene's camera frames it): the
## ground (a shader reads the heightfield from a float texture: strata, a
## grass or snow lip, scorched crater walls, bedrock), girders, persistent
## mines and sentries, cannons (including knockback/jetpack arcs and blinks),
## all 32 weapon projectiles, target reticles, lightning, orbital beams and
## particles.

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
	c *= 0.93 + 0.1 * smoothstep(0.0, 0.25, fract(b));
	c *= 0.88 + 0.22 * vnoise(wp * 0.45);
	float peb = step(0.93, vnoise(wp * 0.11 + vec2(13.0, 7.0)));
	c = mix(c, c * 1.28, peb * 0.6);
	c *= mix(1.0, 0.58, smoothstep(0.0, 520.0, d));
	float lw = 8.0 + vnoise(vec2(wp.x * 0.09, 3.0)) * 5.0;
	float on_lip = 1.0 - smoothstep(lw - 1.5, lw, d);
	vec3 lc = mix(lip.rgb, scorch.rgb, hs.g);
	c = mix(c, scorch.rgb * 1.3, hs.g * (1.0 - smoothstep(lw, lw + 30.0, d)) * 0.75);
	c = mix(c, lc, on_lip);
	c = mix(c, lc * 1.22 + vec3(0.04), (1.0 - smoothstep(0.0, 2.2, d)) * (1.0 - hs.g * 0.7));
	c *= 1.0 - 0.25 * (smoothstep(lw - 1.5, lw, d) - smoothstep(lw, lw + 3.0, d));
	float r = smoothstep(bedrock - 8.0, bedrock, wp.y + vnoise(vec2(wp.x * 0.05, 1.0)) * 10.0);
	c = mix(c, rock.rgb * (0.85 + 0.3 * vnoise(wp * 0.2)), r);
	COLOR = vec4(c, a);
}
"""

var sim := ArcSim.new()
var style := 0
var pal: Dictionary = PALETTES[0]
var shown := PackedFloat32Array()
var _fall_v := PackedFloat32Array()
var scorch := PackedFloat32Array()
## Built girders for steel cap trim where intact: [at:Vector2, tilt_deg:float, half_len:float]
var girders: Array = []
var _dirty := true
var _img: Image
var _tex: ImageTexture
var _terrain: Sprite2D
var _mat: ShaderMaterial
var units: UnitLayer
var fx: Sparks
var colors := {}  # seat -> Color
var names := {}   # seat -> String
var looks := {}
var active := -1
## [angle, power, shell] of the active cannon's aim, or empty.
var aim: Array = []
var aim_alpha := 0.0
## Shells in flight: [kind, pos, vel, id, bomblet]
var shells: Array = []
var time := 0.0
var last_hit := {}
var _tide_shown := ArcSim.NO_TIDE
var screen_flash := 0.0

class Look:
	var x := 0.0
	var y := 0.0
	var angle := 45.0
	var recoil := 0.0
	var flash := 0.0
	var fall: Array = []  # [t0, t1, from_y, to_y]
	var leap: Array = []  # [t0, t1, from_x, from_y, to_x, to_y, lift]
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
	sim.load_props(info.get("props", []))
	shown = sim.top.duplicate()
	_fall_v = PackedFloat32Array()
	_fall_v.resize(shown.size())
	scorch = PackedFloat32Array()
	scorch.resize(shown.size())
	girders.clear()
	looks.clear()
	last_hit.clear()
	for c in sim.cannons:
		var l := Look.new()
		l.x = c.x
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

func resync(tops: PackedFloat32Array, rows: Array, props: Array) -> void:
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
	sim.load_rows(rows)
	sim.load_props(props)
	for c in sim.cannons:
		var l: Look = looks.get(c.seat)
		if l == null:
			l = Look.new()
			looks[c.seat] = l
		if l.fall.is_empty() and l.leap.is_empty():
			l.x = c.x
			l.y = c.y
		l.hp = c.hp
		l.dead = not c.alive

static func _diff(a: PackedFloat32Array, b: PackedFloat32Array) -> int:
	var n := 0
	for i in range(mini(a.size(), b.size())):
		if a[i] != b[i]:
			n += 1
	return n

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
	for pr in sim.props:
		pr.y = sim.surface(pr.x)
	_dirty = true

func apply_build(at: Vector2, tilt_deg: float, half_len: float, quiet := false) -> void:
	sim.raise_girder(at, tilt_deg, half_len)
	for i in range(mini(shown.size(), sim.top.size())):
		if sim.top[i] < shown[i]:
			shown[i] = sim.top[i]
			_fall_v[i] = 0.0
	girders.append([at, tilt_deg, half_len])
	for pr in sim.props:
		pr.y = sim.surface(pr.x)
	_dirty = true
	if not quiet:
		var rad := deg_to_rad(tilt_deg)
		var dir := Vector2(cos(rad), sin(rad))
		for k in range(-4, 5):
			var p := at + dir * (k * half_len * 0.22)
			fx.dust(p, Color("#b8c2d0"))
			fx.spark(p, Vector2.from_angle(randf() * TAU) * randf_range(90, 240), Color("#ffd98a"))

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
				var cx := cannon_x(seat, clock)
				fx.smoke(Vector2(cx + randf_range(-6, 6), l.y - 10.0), 0.6, Color(0.12, 0.11, 0.11, 0.55), sim.wind)
	aim_alpha = move_toward(aim_alpha, 1.0 if not aim.is_empty() else 0.0, delta * 5.0)
	screen_flash = maxf(0.0, screen_flash - delta * 2.2)
	if sim.tide < ArcSim.NO_TIDE:
		_tide_shown = minf(_tide_shown, ArcSim.H + 60.0)
		_tide_shown = move_toward(_tide_shown, sim.tide, delta * 40.0)
	else:
		_tide_shown = ArcSim.NO_TIDE
	units.queue_redraw()

func cannon_x(seat: int, t: float) -> float:
	var l: Look = looks.get(seat)
	var c := sim.cannon(seat)
	if l == null:
		return c.x if c != null else 0.0
	if not l.leap.is_empty():
		var t0 := float(l.leap[0])
		var t1 := float(l.leap[1])
		if t >= t1:
			l.x = float(l.leap[4])
		elif t >= t0:
			var u := clampf((t - t0) / maxf(0.001, t1 - t0), 0.0, 1.0)
			return lerpf(float(l.leap[2]), float(l.leap[4]), u)
		else:
			return float(l.leap[2])
	return c.x if c != null else l.x

func cannon_y(seat: int, t: float) -> float:
	var l: Look = looks.get(seat)
	if l == null:
		return 0.0
	if not l.leap.is_empty():
		var t0 := float(l.leap[0])
		var t1 := float(l.leap[1])
		if t >= t1:
			l.x = float(l.leap[4])
			l.y = float(l.leap[5])
			l.leap = []
		elif t >= t0:
			var u := clampf((t - t0) / maxf(0.001, t1 - t0), 0.0, 1.0)
			var lift := float(l.leap[6])
			return lerpf(float(l.leap[3]), float(l.leap[5]), u) - lift * 4.0 * u * (1.0 - u)
		else:
			return float(l.leap[3])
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

# --- Effects -------------------------------------------------------------------------------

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

func blink_fx(from_p: Vector2, to_p: Vector2, col: Color) -> void:
	for p in [from_p, to_p]:
		fx.flash(p + Vector2(0, -14), 34.0, Color("#7ef4ff"), 0.16)
		fx.ring(p + Vector2(0, -14), 6.0, 56.0, 0.34, Color("#7ef4ff", 0.9), 3.5)
		for i in range(14):
			fx.spark(p + Vector2(0, -14), Vector2.from_angle(randf() * TAU) * randf_range(120, 340), col.lightened(0.45))

## A cannon thrown, jumping or lifted: it flies from `from` to `to` between
## the shot-clock times t0 and t1.
func leap(seat: int, from: Vector2, to: Vector2, t0: float, t1: float) -> void:
	var l: Look = looks.get(seat)
	if l == null:
		return
	var air := t1 - t0
	l.fall = []
	l.leap = [t0, t1, from.x, from.y, to.x, to.y, 440.0 * air * air / 8.0]
	l.x = to.x
	l.y = to.y

func death(seat: int) -> void:
	var c := sim.cannon(seat)
	var l: Look = looks.get(seat)
	if c == null or l == null:
		return
	l.dead = true
	var at := Vector2(cannon_x(seat, clock), cannon_y(seat, clock) - 10.0)
	fx.explosion(at, 46.0, 99, color_of(seat).darkened(0.4), color_of(seat), sim.wind)
	for i in range(10):
		fx.chunk(at, Vector2(randf_range(-260, 260), randf_range(-520, -200)), color_of(seat).darkened(randf_range(0.1, 0.5)), randf_range(3.0, 6.0))

func sink(seat: int) -> void:
	var c := sim.cannon(seat)
	var l: Look = looks.get(seat)
	if c == null or l == null:
		return
	l.dead = true
	var cx := cannon_x(seat, clock)
	for i in range(18):
		fx.smoke(Vector2(cx + randf_range(-14, 14), l.y - 6), 0.8, Color(0.8, 0.92, 1.0, 0.5), 0.0, Vector2(0, randf_range(-80, -30)))

func tide_y() -> float:
	return _tide_shown

func ding(at: Vector2, seat: int) -> void:
	var l: Look = looks.get(seat)
	if l != null:
		l.hurt = 1.0
	for i in range(14):
		fx.spark(at, Vector2.from_angle(randf() * TAU) * randf_range(150, 480), Color(1.0, 0.95, 0.7))

# --- Drawing: girders, props, cannons, shells, the aim -------------------------------------

class UnitLayer extends Node2D:
	var view: ArcView

	func _draw() -> void:
		var v := view
		var t := v.time
		var pc := v.play_clock()
		_draw_girders(v)
		_draw_props(v, t)
		for c in v.sim.cannons:
			var l: Look = v.looks.get(c.seat)
			if l == null:
				continue
			_cannon(c, l, v.cannon_x(c.seat, pc), v.cannon_y(c.seat, pc), v.color_of(c.seat), c.seat == v.active)
		var ty := v.tide_y()
		if ty < ArcSim.H + 50.0:
			_flood(ty, t)
		if not v.aim.is_empty() and v.active >= 0 and v.aim_alpha > 0.01:
			var sh_kind := int(v.aim[2]) if v.aim.size() > 2 else 0
			if v.last_hit.has(v.active) and not ArcSim.is_target_weapon(sh_kind):
				_last_mark(v.last_hit[v.active], v.color_of(v.active), v.aim_alpha)
			_aim(v.active, float(v.aim[0]), float(v.aim[1]), sh_kind)
		for s: Array in v.shells:
			_shell(int(s[0]), s[1], s[2], bool(s[4]), t)

	func _draw_girders(v: ArcView) -> void:
		for g: Array in v.girders:
			var at: Vector2 = g[0]
			var tilt := float(g[1])
			var half_len := float(g[2])
			var rad := deg_to_rad(clampf(tilt, -38.0, 38.0))
			var span_x := maxf(18.0, cos(rad) * half_len)
			var slope := tan(rad)
			var seg := PackedVector2Array()
			var x := at.x - span_x
			while x <= at.x + span_x + 1.0:
				var dx := x - at.x
				var edge := clampf(1.0 - absf(dx) / span_x, 0.0, 1.0)
				var cap_y := clampf(at.y + dx * slope - ArcSim.GIRDER_THICK * 0.5 * minf(1.0, edge * 6.0), ArcSim.H * 0.14, ArcSim.BEDROCK - 12.0)
				if v.surface(x) <= cap_y + 5.0:
					seg.append(Vector2(x, v.surface(x) + 4.0))
				else:
					if seg.size() >= 2:
						draw_polyline(seg, Color("#3a414d"), 9.0)
						draw_polyline(seg, Color("#96a3b8"), 4.5)
					seg = PackedVector2Array()
				x += 6.0
			if seg.size() >= 2:
				draw_polyline(seg, Color("#3a414d"), 9.0)
				draw_polyline(seg, Color("#96a3b8"), 4.5)

	func _draw_props(v: ArcView, t: float) -> void:
		for pr: ArcSim.FieldProp in v.sim.props:
			var p := Vector2(pr.x, v.surface(pr.x))
			var col := v.color_of(pr.owner)
			if pr.kind == ArcSim.PropKind.MINE:
				draw_rect(Rect2(p.x - 9, p.y - 5, 18, 5), Color("#262b30"))
				draw_circle(p + Vector2(0, -5), 6.0, Color("#49525c"))
				var blink := sin(t * 9.0 + pr.id * 1.7) > -0.1
				draw_circle(p + Vector2(0, -7), 2.8, Color("#ff3b3b") if blink else Color("#5e1919"))
				if blink:
					draw_circle(p + Vector2(0, -7), 6.5, Color(1.0, 0.25, 0.2, 0.24))
			else:
				# Auto-sentry tripod & scanning head.
				draw_line(p + Vector2(-9, 0), p + Vector2(0, -11), Color("#22262e"), 3.0)
				draw_line(p + Vector2(9, 0), p + Vector2(0, -11), Color("#22262e"), 3.0)
				var head := p + Vector2(0, -13)
				var scan := sin(t * 2.6 + pr.id) * 0.45
				var bdir := Vector2(cos(scan), sin(scan) * 0.25) * (1.0 if pr.x < v.sim.width * 0.5 else -1.0)
				draw_line(head, head + bdir * 13.0, Color("#3e444f"), 4.0)
				draw_circle(head, 6.2, col.darkened(0.15))
				draw_circle(head + bdir * 2.5, 2.3, Color("#ff4a4a"))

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
		var fx_x := -160.0 + fmod(t * 18.0, 64.0)
		while fx_x <= w + 160.0:
			var wy := ty + sin(fx_x * 0.03 + t * 2.4) * 3.0 + sin(fx_x * 0.011 - t * 1.3) * 2.0
			var fa := 0.28 + 0.18 * sin(fx_x * 0.05 + t * 3.1)
			draw_line(Vector2(fx_x, wy + 2.5), Vector2(fx_x + 18.0, wy + 2.5), Color(0.92, 0.98, 1.0, fa), 2.0, true)
			fx_x += 64.0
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

	const K := 1.45

	func _cannon(_c: ArcSim.Cannon, l: Look, x: float, y: float, col: Color, on_turn: bool) -> void:
		if on_turn:
			var pulse := 0.5 + 0.5 * sin(view.time * 6.0)
			draw_arc(Vector2(x, y - 12), 34.0 + pulse * 4.0, 0, TAU, 40, Color(col, 0.3 + pulse * 0.3), 2.5)
		draw_set_transform(Vector2(x, y), 0.0, Vector2(K, K))
		if l.leap.is_empty():
			var sh_outer := PackedVector2Array()
			var sh_inner := PackedVector2Array()
			for k in range(16):
				var ang := TAU * k / 16.0
				sh_outer.append(Vector2(cos(ang) * 16.5, sin(ang) * 3.2 + 0.6))
				sh_inner.append(Vector2(cos(ang) * 12.5, sin(ang) * 1.8 + 0.3))
			draw_colored_polygon(sh_outer, Color(0, 0, 0, 0.28))
			draw_colored_polygon(sh_inner, Color(0, 0, 0, 0.24))
		else:
			draw_circle(Vector2(0, 3.0), 7.5, Color(1.0, 0.72, 0.25, 0.55))
		if l.dead:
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
		var back := l.recoil * l.recoil * 6.0
		var b0 := pivot + dir * (3.0 - back)
		var b1 := pivot + dir * (blen - back)
		draw_line(b0, b1, Color(0.1, 0.1, 0.12), 7.0)
		draw_line(b0, b1, Color(0.46, 0.48, 0.52), 4.0)
		draw_line(b1 - dir * 4.0, b1, Color(0.18, 0.18, 0.2), 7.5)
		if l.flash > 0.0:
			draw_circle(b1 + dir * 4.0, 6.0 + l.flash * 8.0, Color(1.0, 0.9, 0.55, l.flash))
		draw_rect(Rect2(-14, -7, 28, 7), Color(0.1, 0.1, 0.12))
		for k in range(5):
			draw_circle(Vector2(-10.0 + k * 5.0, -3.5), 2.4, Color(0.34, 0.35, 0.38))
		var hull := PackedVector2Array([Vector2(-15, -7), Vector2(15, -7), Vector2(11, -13), Vector2(-11, -13)])
		draw_colored_polygon(hull, dark)
		draw_circle(pivot, 8.5, body)
		draw_rect(Rect2(-12, -13, 24, 3), body)
		draw_arc(pivot, 8.5, PI + 0.4, TAU - 0.4, 12, body.lightened(0.35), 2.0)
		draw_circle(pivot + Vector2(-3, -3), 2.2, Color(1, 1, 1, 0.55))
		if on_turn:
			_pennant(col)
		draw_set_transform(Vector2.ZERO)

	func _pennant(col: Color) -> void:
		var w := view.sim.wind
		var f := clampf(absf(w) / ArcSim.WIND_MAX, 0.0, 1.0)
		var side := -1.0 if w >= 0.0 else 1.0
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
		for cn: ArcSim.Cannon in view.sim.cannons:
			if cn.alive and absf(cn.x - p.x) < 70.0 and absf(view.cannon_y(cn.seat, view.play_clock()) - p.y) < 90.0:
				at = p + Vector2(-60, r + 22)
				break
		draw_string_outline(f, at, "LAST SHOT", HORIZONTAL_ALIGNMENT_CENTER, 120, 17, 6, Color(0, 0, 0, 0.75 * a))
		draw_string(f, at, "LAST SHOT", HORIZONTAL_ALIGNMENT_CENTER, 120, 17, c)

	func _aim(seat: int, angle: float, power: float, shell_kind: int) -> void:
		var v := view
		var c := v.sim.cannon(seat)
		if c == null or not c.alive:
			return
		var col := v.color_of(seat)
		var cx := v.cannon_x(seat, v.play_clock())
		var y := v.cannon_y(seat, v.play_clock())

		if ArcSim.is_target_weapon(shell_kind):
			_aim_target(col, angle, power, shell_kind)
			return
		if ArcSim.is_global_weapon(shell_kind):
			var dir_x := 1.0 if angle <= 90.0 else -1.0
			for k in range(-2, 3):
				var sp := Vector2(cx + k * 70.0, y - 135.0 + absf(k) * 12.0)
				draw_line(sp - Vector2(dir_x * 16.0, 26.0), sp, Color("#ff7840", 0.75 * v.aim_alpha), 3.5)
				draw_circle(sp, 5.0, Color("#ffd24a", 0.85 * v.aim_alpha))
			return

		var a := deg_to_rad(angle)
		var dir := Vector2(cos(a), -sin(a))
		var p0 := Vector2(cx, y - ArcSim.BODY_UP - 3.0) + dir * ArcSim.BARREL
		if shell_kind == ArcSim.Shell.RAILGUN:
			# Extended sniper laser sight!
			for k in range(1, 22):
				var lp := p0 + dir * (k * 18.0)
				if v.sim.solid(lp):
					draw_circle(lp, 4.5, Color(1.0, 0.25, 0.35, 0.85 * v.aim_alpha))
					break
				var fade := (1.0 - k / 24.0) * v.aim_alpha
				draw_circle(lp, 2.2, Color(1.0, 0.25, 0.35, 0.78 * fade))
		var vel := ArcSim.launch_velocity(angle, power)
		var g := Vector2(0, ArcSim.GRAVITY)
		if ArcSim.is_flat_weapon(shell_kind):
			vel = dir * (900.0 + power * 2.0)
			g = Vector2(0, 85.0 if shell_kind != ArcSim.Shell.RAILGUN else 0.0)
		elif shell_kind == ArcSim.Shell.DYNAMITE:
			vel *= 0.44
		var dots := 11
		var span := 0.22 if ArcSim.is_flat_weapon(shell_kind) else 0.40
		for k in range(1, dots + 1):
			var tt := span * k / dots
			var p := p0 + vel * tt + g * (0.5 * tt * tt)
			var fade := (1.0 - float(k - 1) / dots) * v.aim_alpha
			var flow := 0.75 + 0.25 * sin(view.time * 7.0 - k * 0.6)
			var r := 4.2 - k * 0.2
			draw_circle(p, r + 2.4, Color(0, 0, 0, 0.72 * fade))
			draw_circle(p, r, Color(col.lightened(0.55), fade * flow))
		var pf := clampf(power / 100.0, 0.0, 1.0)
		var base := Vector2(cx, y - 10)
		draw_arc(base, 40.0, -a - 0.5, -a + 0.5, 16, Color(0, 0, 0, 0.68 * v.aim_alpha), 8.5)
		draw_arc(base, 40.0, -a - 0.5, -a - 0.5 + pf, 16, Color(col.lightened(0.35), 0.98 * v.aim_alpha), 4.2)

	func _aim_target(col: Color, angle: float, power: float, shell_kind: int) -> void:
		var v := view
		var a := v.aim_alpha
		var tx := ArcSim.target_x(power, v.sim.width)
		var ty := minf(v.surface(tx), ArcSim.BEDROCK)
		var p := Vector2(tx, ty)
		var c := col.lightened(0.45)
		var pulse := 0.5 + 0.5 * sin(v.time * 7.0)
		var r := 24.0 + pulse * 4.0

		if shell_kind == ArcSim.Shell.GIRDER:
			var tilt := clampf((90.0 - angle) * 0.42, -32.0, 32.0)
			var rad := deg_to_rad(tilt)
			var d := Vector2(cos(rad), sin(rad)) * ArcSim.GIRDER_HALF
			var center := Vector2(tx, ty - 16.0)
			draw_line(center - d, center + d, Color(0, 0, 0, 0.55 * a), 22.0)
			draw_line(center - d, center + d, Color(c, 0.65 * a), 16.0)
		elif shell_kind == ArcSim.Shell.TELEPORT:
			var ry := v.sim.rest_y(tx)
			draw_circle(Vector2(tx, ry - 14.0), 15.0, Color("#7ef4ff", (0.28 + 0.15 * pulse) * a))
			draw_arc(Vector2(tx, ry - 14.0), 19.0, 0, TAU, 24, Color("#7ef4ff", 0.85 * a), 2.5)
		elif shell_kind in [ArcSim.Shell.AIRSTRIKE, ArcSim.Shell.CARPET]:
			var sweep := 1.0 if angle <= 90.0 else -1.0
			var sky_p := Vector2(tx, ty - 130.0)
			draw_line(sky_p - Vector2(sweep * 70.0, 0), sky_p + Vector2(sweep * 70.0, 0), Color(c, 0.85 * a), 4.0)
			var tip := sky_p + Vector2(sweep * 76.0, 0)
			draw_colored_polygon(PackedVector2Array([tip, tip - Vector2(sweep * 16.0, -9.0), tip - Vector2(sweep * 16.0, 9.0)]), Color(c, 0.92 * a))
			for k in range(-2, 3):
				var bx := tx + k * 48.0
				draw_circle(Vector2(bx, v.surface(bx)), 4.0, Color(c, 0.6 * a))
		else:
			# Vertical orbital guide line for Buster, Orbital, Donkey!
			for k in range(1, 18):
				var gy := ty - k * 24.0
				draw_circle(Vector2(tx, gy), 2.4, Color(c, (1.0 - k / 20.0) * 0.75 * a))

		draw_arc(p, r, 0, TAU, 32, Color(0, 0, 0, 0.65 * a), 6.0)
		draw_arc(p, r, 0, TAU, 32, Color(c, 0.95 * a), 3.0)
		for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(p + d * (r - 7.0), p + d * (r + 9.0), Color(0, 0, 0, 0.7 * a), 5.0)
			draw_line(p + d * (r - 7.0), p + d * (r + 9.0), Color(c, a), 2.5)

	func _shell(kind: int, p: Vector2, vel: Vector2, bomblet: bool, t: float) -> void:
		var d := vel.normalized() if vel.length() > 1.0 else Vector2.RIGHT
		var orth := d.orthogonal()
		draw_circle(p, 9.0 if not bomblet else 6.0, Color(1.0, 0.8, 0.4, 0.22))
		match kind:
			ArcSim.Shell.CLUSTER, ArcSim.Shell.FRAG:
				if bomblet:
					draw_circle(p, 3.8, Color("#ffcf4a"))
					draw_circle(p, 1.6, Color("#5a3a12"))
				else:
					draw_circle(p, 6.5, Color("#2b2b30"))
					draw_arc(p, 6.5, t * 8.0, t * 8.0 + PI, 8, Color("#ffcf4a" if kind == ArcSim.Shell.CLUSTER else "#ff7a45"), 2.5)
					draw_circle(p - d * 2.0, 2.0, Color("#ffcf4a"))
			ArcSim.Shell.DIGGER, ArcSim.Shell.BUSTER:
				var tip := p + d * 10.5
				var side := orth * 5.0
				var body_c := Color("#c9ced8") if kind == ArcSim.Shell.DIGGER else Color("#ffd24a")
				draw_colored_polygon(PackedVector2Array([tip, p - d * 6.0 + side, p - d * 6.0 - side]), body_c)
				draw_line(p - d * 6.0 + side * 0.6, tip - d * 3.0, Color("#353942"), 2.0)
				draw_line(p - d * 6.0, p - d * 10.0, Color("#ff6a2a"), 3.2)
			ArcSim.Shell.BOUNCER:
				draw_circle(p, 5.8, Color("#7be37b"))
				draw_arc(p, 5.8, -t * 12.0, -t * 12.0 + 2.0, 6, Color("#1f5f2a"), 2.0)
				draw_circle(p + Vector2(-1.8, -1.8), 1.6, Color(1, 1, 1, 0.8))
			ArcSim.Shell.HOMER:
				var tip := p + d * 10.0
				draw_line(p - d * 8.0, tip, Color("#eef2f7"), 5.0)
				draw_colored_polygon(PackedVector2Array([tip + d * 3.0, tip - d * 3.0 + orth * 3.5, tip - d * 3.0 - orth * 3.5]), Color("#ff3b3b"))
				draw_line(p - d * 8.0, p - d * 14.0, Color(1.0, 0.65, 0.2, 0.9), 3.6)
			ArcSim.Shell.BOOMER:
				var spin := t * 16.0
				var b1 := Vector2.from_angle(spin) * 8.5
				var b2 := Vector2.from_angle(spin + 2.2) * 8.5
				draw_polyline(PackedVector2Array([p + b1, p, p + b2]), Color("#6fe8ff"), 4.0)
			ArcSim.Shell.FALCON:
				var tip := p + d * 11.0
				var w1 := p - d * 4.0 + orth * 9.5
				var w2 := p - d * 4.0 - orth * 9.5
				draw_colored_polygon(PackedVector2Array([tip, w1, p - d * 7.0, w2]), Color("#ffd24a"))
				draw_circle(p + d * 3.0, 2.5, Color("#ff3b3b"))
			ArcSim.Shell.DYNAMITE:
				draw_rect(Rect2(p.x - 4, p.y - 8, 8, 15), Color("#d93829"))
				draw_line(p + Vector2(0, -8), p + Vector2(4, -13), Color("#d8c8a8"), 1.8)
				draw_circle(p + Vector2(4, -13), 2.8 + sin(t * 28.0) * 1.0, Color("#fff06a"))
			ArcSim.Shell.MINE, ArcSim.Shell.SENTRY:
				draw_circle(p, 5.5, Color("#49525c"))
				draw_circle(p, 2.4, Color("#ff4242"))
			ArcSim.Shell.NAPALM, ArcSim.Shell.FLAMER:
				var r := 5.0 if bomblet else 7.2
				draw_circle(p, r + 2.5, Color(1.0, 0.38, 0.08, 0.55))
				draw_circle(p, r, Color(1.0, 0.76, 0.2))
				draw_circle(p, r * 0.5, Color(1.0, 0.97, 0.75))
			ArcSim.Shell.VENOM:
				draw_circle(p, 6.2, Color("#4de868"))
				draw_circle(p + Vector2(-1.5, -1.5), 2.4, Color("#c8ffd0"))
			ArcSim.Shell.TESLA:
				draw_circle(p, 6.4, Color("#24384d"))
				draw_arc(p, 7.2, t * 14.0, t * 14.0 + 4.2, 8, Color("#6ef2ff"), 2.4)
				draw_circle(p, 3.0, Color("#d9ffff"))
			ArcSim.Shell.BANANA:
				var spin := t * 14.0
				var r := 5.8 if bomblet else 8.2
				draw_arc(p, r, spin, spin + 2.1, 8, Color("#ffe033"), 4.2 if not bomblet else 3.2)
			ArcSim.Shell.HOLY:
				draw_circle(p, 8.0, Color("#ffd54a"))
				draw_arc(p, 8.0, 0, TAU, 16, Color("#fff6b8"), 2.0)
				draw_line(p + Vector2(0, -14), p + Vector2(0, -8), Color("#fff6b8"), 2.5)
				draw_line(p + Vector2(-3.5, -11.5), p + Vector2(3.5, -11.5), Color("#fff6b8"), 2.5)
			ArcSim.Shell.SHOTGUN, ArcSim.Shell.GATLING:
				draw_line(p - d * 9.0, p + d * 4.0, Color("#ffe48a"), 3.2 if kind == ArcSim.Shell.SHOTGUN else 2.4)
			ArcSim.Shell.RAILGUN:
				draw_line(p - d * 24.0, p + d * 6.0, Color(0.45, 0.95, 1.0, 0.55), 6.0)
				draw_line(p - d * 18.0, p + d * 6.0, Color.WHITE, 2.8)
			ArcSim.Shell.BATTER:
				draw_circle(p, 7.2, Color("#dce4f0"))
				draw_arc(p + d * 3.0, 10.0, d.angle() - 0.9, d.angle() + 0.9, 8, Color(1.0, 0.85, 0.45, 0.85), 3.0)
			ArcSim.Shell.ROVER:
				var dir_x := 1.0 if vel.x >= -0.1 else -1.0
				draw_circle(p + Vector2(0, -2), 7.2, Color("#f4f0e6"))
				draw_circle(p + Vector2(dir_x * 5.5, -4.5), 4.2, Color("#2a2a30"))
				draw_circle(p + Vector2(-4.0, 4.0), 2.6, Color("#222428"))
				draw_circle(p + Vector2(4.0, 4.0), 2.6, Color("#222428"))
			ArcSim.Shell.ANVIL:
				draw_rect(Rect2(p.x - 13, p.y - 16, 26, 30), Color("#7d828c"))
				draw_rect(Rect2(p.x - 11, p.y - 14, 22, 26), Color("#9ca2ae"))
				draw_rect(Rect2(p.x - 7, p.y - 6, 4, 4), Color("#2c3038"))
				draw_rect(Rect2(p.x + 3, p.y - 6, 4, 4), Color("#2c3038"))
			ArcSim.Shell.METEORS:
				draw_circle(p - d * 5.0, 10.0, Color(1.0, 0.36, 0.08, 0.6))
				draw_circle(p, 7.5, Color("#5c2e1e"))
				draw_circle(p + d * 2.0, 4.0, Color("#ffb84a"))
			_:
				draw_circle(p, 5.2, Color("#1d1e22"))
				draw_circle(p + d * 1.5, 3.0, Color("#6c6f78"))
				draw_circle(p - d * 4.5, 2.4, Color("#ff9a3a"))

var clock := 0.0
func play_clock() -> float:
	return clock

# --- Particles & Beams -----------------------------------------------------------------------

class Sparks extends Node2D:
	var view: ArcView
	var parts: Array = []
	var rings: Array = []
	var flashes: Array = []
	## [from:Vector2, to:Vector2, life, max_life, col:Color, jagged:bool]
	var bolts: Array = []
	## [x:float, top_y:float, bot_y:float, life, max_life]
	var beams: Array = []
	## [pos:Vector2, r:float, life, max_life, col:Color]
	var clouds: Array = []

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
		bolts.clear()
		beams.clear()
		clouds.clear()

	func _add(pos: Vector2, vel: Vector2, life: float, size: float, col: Color, kind: int, grow := 0.0) -> void:
		if parts.size() > 1400:
			parts.pop_front()
		parts.append([pos, vel, life, life, size, col, kind, randf_range(-8.0, 8.0), grow])

	func flash(pos: Vector2, r: float, col: Color, life := 0.09) -> void:
		flashes.append([pos, r, life, life, col])

	func ring(pos: Vector2, r0: float, r1: float, life: float, col: Color, width := 4.0) -> void:
		rings.append([pos, r0, r1, life, life, col, width])

	func bolt(from_p: Vector2, to_p: Vector2, col: Color, jagged := true, life := 0.28) -> void:
		bolts.append([from_p, to_p, life, life, col, jagged])

	func beam(x: float, top_y: float, bot_y: float, life := 0.58) -> void:
		beams.append([x, top_y, bot_y, life, life])
		if view != null:
			view.screen_flash = maxf(view.screen_flash, 0.28)

	func gas_cloud(pos: Vector2, r: float, life := 1.4) -> void:
		clouds.append([pos, r, life, life, Color(0.28, 0.92, 0.42, 0.42)])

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
		var flash_c := Color(1.0, 0.97, 0.85)
		if kind == ArcSim.Shell.TESLA:
			flash_c = Color(0.65, 0.96, 1.0)
		elif kind == ArcSim.Shell.HOLY:
			flash_c = Color(1.0, 0.95, 0.55)
		elif kind == ArcSim.Shell.VENOM:
			flash_c = Color(0.55, 1.0, 0.62)
		flash(at, r * 2.4, flash_c, 0.1)
		flash(at, r * 1.6, Color(1.0, 0.75, 0.3) if kind != ArcSim.Shell.TESLA else Color(0.35, 0.85, 1.0), 0.22)
		ring(at, r * 0.4, r * 3.0, 0.38, Color(flash_c, 0.85), 6.0 * big)
		ring(at, r * 0.2, r * 1.8, 0.55, Color(dirt.lightened(0.3), 0.5), 10.0 * big)
		if r >= 35.0 or kind in [ArcSim.Shell.DIGGER, ArcSim.Shell.HOLY, ArcSim.Shell.ANVIL, ArcSim.Shell.ORBITAL] or kind == 99:
			ring(at, r * 0.55, r * 4.3, 0.44, Color(1.0, 0.97, 0.9, 0.92), 3.6 * big)
			if view != null:
				view.screen_flash = maxf(view.screen_flash, clampf(0.14 + big * 0.12, 0.14, 0.32))
		var n := int(22 + r * 0.7)
		for i in range(n):
			var ang := randf_range(PI * 1.05, PI * 1.95) if i % 3 != 0 else randf() * TAU
			var sp := randf_range(180.0, 560.0) * (0.7 + big * 0.45)
			var col := dirt.darkened(randf_range(-0.15, 0.35)) if i % 4 != 0 else lip
			chunk(at + Vector2.from_angle(ang) * r * 0.3, Vector2.from_angle(ang) * sp, col, randf_range(2.0, 4.6) * (0.8 + big * 0.3))
		for i in range(int(8 + r * 0.25)):
			var off := Vector2.from_angle(randf() * TAU) * randf_range(r * 0.2, r * 0.75)
			_add(at + off, off * 3.0 + Vector2(0, -90), randf_range(0.35, 0.65), randf_range(r * 0.28, r * 0.45), Color(0.85, randf_range(0.22, 0.4), 0.1, 0.85), FIRE, r * 0.8)
		for i in range(int(5 + r * 0.15)):
			var off := Vector2.from_angle(randf() * TAU) * randf_range(0.0, r * 0.4)
			_add(at + off, off * 2.5 + Vector2(0, -60), randf_range(0.2, 0.4), randf_range(r * 0.22, r * 0.36), Color(1.0, randf_range(0.75, 0.95), 0.45, 0.95), FIRE, r * 0.6)
		for i in range(int(3 + r * 0.08)):
			chunk(at, Vector2(randf_range(-240, 240), randf_range(-700, -380)), dirt.darkened(randf_range(0.05, 0.3)), randf_range(5.0, 8.0))
		for i in range(int(6 + r * 0.2)):
			var off := Vector2.from_angle(randf() * TAU) * randf_range(0.0, r * 0.7)
			_add(at + off + Vector2(0, -r * 0.2), Vector2(wind * 5.0 + randf_range(-25, 25), randf_range(-70, -25)), randf_range(1.6, 2.8), randf_range(r * 0.2, r * 0.35), Color(0.24, 0.22, 0.21, 0.6), SMOKE, r * 0.5)
		for i in range(int(10 + r * 0.3)):
			_add(at, Vector2.from_angle(randf_range(PI, TAU)) * randf_range(200, 650), randf_range(0.5, 1.2), randf_range(1.4, 2.4), Color(1.0, 0.75, 0.3), EMBER)
		if kind in [ArcSim.Shell.DIGGER, ArcSim.Shell.BUSTER]:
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
		bolts = bolts.filter(func(b: Array) -> bool:
			b[2] = float(b[2]) - delta
			return float(b[2]) > 0.0)
		beams = beams.filter(func(bm: Array) -> bool:
			bm[3] = float(bm[3]) - delta
			return float(bm[3]) > 0.0)
		clouds = clouds.filter(func(cl: Array) -> bool:
			cl[2] = float(cl[2]) - delta
			return float(cl[2]) > 0.0)
		queue_redraw()

	func _draw() -> void:
		for cl: Array in clouds:
			var f := float(cl[2]) / float(cl[3])
			var pos: Vector2 = cl[0]
			var r := float(cl[1]) * (1.0 + (1.0 - f) * 0.25)
			var col: Color = cl[4]
			for k in range(5):
				var off := Vector2(cos(k * 1.3 + view.time * 2.0) * r * 0.42, sin(k * 1.9 - view.time * 1.7) * r * 0.26 - (1.0 - f) * 18.0)
				draw_circle(pos + off, r * 0.55, Color(col, col.a * f))
		for bm: Array in beams:
			var f := float(bm[3]) / float(bm[4])
			var bx := float(bm[0])
			var bot_y := float(bm[2])
			var w := (28.0 + sin(view.time * 40.0) * 5.0) * minf(1.0, f * 1.8)
			draw_rect(Rect2(bx - w * 1.3, -280.0, w * 2.6, bot_y + 280.0), Color(0.32, 0.88, 1.0, 0.34 * f))
			draw_rect(Rect2(bx - w * 0.65, -280.0, w * 1.3, bot_y + 280.0), Color(0.82, 0.98, 1.0, 0.72 * f))
			draw_rect(Rect2(bx - w * 0.28, -280.0, w * 0.56, bot_y + 280.0), Color(1.0, 1.0, 1.0, 0.96 * f))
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
		for b: Array in bolts:
			var f := float(b[2]) / float(b[3])
			var a0: Vector2 = b[0]
			var a1: Vector2 = b[1]
			var col: Color = b[4]
			if bool(b[5]):
				var pts := PackedVector2Array([a0])
				var orth := (a1 - a0).normalized().orthogonal()
				for k in range(1, 7):
					var u := k / 7.0
					var jag := sin(view.time * 55.0 + k * 2.7) * 14.0
					pts.append(a0.lerp(a1, u) + orth * jag)
				pts.append(a1)
				draw_polyline(pts, Color(col, 0.45 * f), 7.0)
				draw_polyline(pts, Color(1, 1, 1, 0.95 * f), 2.6)
			else:
				draw_line(a0, a1, Color(col, 0.55 * f), 5.5)
				draw_line(a0, a1, Color(1, 0.9, 0.9, 0.95 * f), 2.2)
		for r: Array in rings:
			var f := 1.0 - float(r[3]) / float(r[4])
			var e := 1.0 - (1.0 - f) * (1.0 - f)
			var col: Color = r[5]
			draw_arc(r[0], lerpf(float(r[1]), float(r[2]), e), 0, TAU, 48, Color(col, col.a * (1.0 - f)), float(r[6]) * (1.0 - f) + 1.0)
		for fl: Array in flashes:
			var f := float(fl[2]) / float(fl[3])
			var col: Color = fl[4]
			var r := float(fl[1]) * (0.75 + 0.35 * (1.0 - f))
			for k in range(5):
				var rr := r * (1.0 - k * 0.17)
				draw_circle(fl[0], rr, Color(col, f * (0.12 + k * 0.07)))
