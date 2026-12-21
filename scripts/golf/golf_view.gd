class_name GolfView
extends Node2D
## Draws a Puttline hole and its balls in hole coordinates (the scene sets
## this node's transform to fit the hole on screen). Everything is drawn in
## code from the hole data: a boardwalk over the bay, painted rails, felt
## with a generated nap texture and mowing stripes, sand, lagoons, shaded
## ramps with arrows downhill, pinwheels, tide gates, pipes, the big wheel,
## the cup and its flag. Then the balls (shadow, body, shine), everyone's
## aim lines, the local guide with its first bounce, and the effects: rings,
## sparks, splashes, sand puffs and the lip-in (the ball circles the rim and
## drops, then confetti).
##
## Two layers: the static hole (redrawn only on a new hole) under the live
## layer (every frame).

## The course's palette (GolfGen.THEMES; use_theme sets it).
static var FELT := Color("#2f9e52")
static var FELT_DARK := Color("#237c40")
static var RAIL := Color("#f3ead8")
static var RAIL_EDGE := Color("#b6a88a")
static var DECK := Color("#8b5e3c")
static var DECK_LINE := Color("#6e4a2f")
static var SAND := Color("#ead7a4")
static var LAGOON := Color("#2aa3c8")
static var BAY := Color("#0f4a5c")
const SHADOW := Color(0, 0, 0, 0.28)
static var BLOCK := Color("#c98b52")
static var theme := "pier"

static func use_theme(id: String) -> void:
	var t: Dictionary = GolfGen.THEMES.get(id, GolfGen.THEMES.pier)
	theme = id if GolfGen.THEMES.has(id) else "pier"
	FELT = Color(str(t.felt))
	FELT_DARK = Color(str(t.felt_dark))
	RAIL = Color(str(t.rail))
	RAIL_EDGE = Color(str(t.rail_edge))
	DECK = Color(str(t.deck))
	DECK_LINE = Color(str(t.deck_line))
	SAND = Color(str(t.sand))
	LAGOON = Color(str(t.lagoon))
	BAY = Color(str(t.bay))
	BLOCK = Color(str(t.block))
const BLADE_A := Color("#ff6b5a")
const BLADE_B := Color("#ffd166")
const GATE_A := Color("#3f7fd9")
const GATE_B := Color("#f3ead8")
const PIPE := Color("#7c8794")
const FLAG := Color("#ff4d6d")
const DECK_W := 30.0
const RAIL_W := 9.0
const SH := Vector2(5, 7)

var golf: Node
var hole: GolfHole
var shake := 0.0
var _static: StaticLayer
var _live: LiveLayer
var _t := 0.0
var felt_tex: ImageTexture
## [pos, r0, r1, born, life, color, width]
var _rings: Array = []
## [pos, vel, born, life, color, size, gravity]
var _bits: Array = []
## Lip-ins: [id, from, born, color, big]
var _sinks: Array = []
## Last drawn position of each ball (the lip-in starts there).
var last_pos := {}
var _trail := {}

func _ready() -> void:
	felt_tex = _make_felt()
	_static = StaticLayer.new()
	_static.view = self
	_static.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(_static)
	_live = LiveLayer.new()
	_live.view = self
	add_child(_live)

func set_hole(h: GolfHole) -> void:
	hole = h
	_rings.clear()
	_bits.clear()
	_sinks.clear()
	_trail.clear()
	if _static != null:
		_static.build()
		_static.queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	_rings = _rings.filter(func(r: Array) -> bool: return _t - float(r[3]) < float(r[4]))
	_bits = _bits.filter(func(b: Array) -> bool: return _t - float(b[2]) < float(b[3]))
	_sinks = _sinks.filter(func(s: Array) -> bool: return _t - float(s[2]) < 1.6)
	_live.queue_redraw()

static func _make_felt() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = 4242
	n.frequency = 0.09
	n.fractal_octaves = 3
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			# Seamless: blend the four wrapped samples.
			var fx := x / 128.0
			var fy := y / 128.0
			var v := n.get_noise_2d(x, y) * (1.0 - fx) * (1.0 - fy) + n.get_noise_2d(x - 128, y) * fx * (1.0 - fy) \
				+ n.get_noise_2d(x, y - 128) * (1.0 - fx) * fy + n.get_noise_2d(x - 128, y - 128) * fx * fy
			var g := 0.86 + v * 0.16 + (0.04 if (x * 7 + y * 13) % 17 == 0 else 0.0)
			img.set_pixel(x, y, Color(g, g, g, 1.0))
	return ImageTexture.create_from_image(img)

# --- Effects ----------------------------------------------------------------------------

func ring(pos: Vector2, r0: float, r1: float, life: float, col: Color, width: float) -> void:
	_rings.append([pos, r0, r1, _t, life, col, width])

func spark(pos: Vector2, col: Color, speed: int) -> void:
	var n := clampi(speed / 120, 2, 7)
	for i in range(n):
		var a := randf() * TAU
		_bits.append([pos, Vector2.from_angle(a) * randf_range(40.0, 120.0), _t, randf_range(0.15, 0.3), col.lightened(0.4), 2.0, 0.0])

func splash(pos: Vector2) -> void:
	ring(pos, 6.0, 40.0, 0.6, Color(1, 1, 1, 0.8), 3.0)
	ring(pos, 4.0, 26.0, 0.45, Color("#9fe8ff"), 2.0)
	for i in range(16):
		var a := randf() * TAU
		_bits.append([pos, Vector2.from_angle(a) * randf_range(40.0, 140.0) + Vector2(0, -80), _t, randf_range(0.35, 0.6), Color("#c8f4ff"), randf_range(2.0, 3.5), 380.0])

func puff(pos: Vector2) -> void:
	for i in range(10):
		var a := randf() * TAU
		_bits.append([pos, Vector2.from_angle(a) * randf_range(20.0, 70.0), _t, randf_range(0.3, 0.5), SAND.darkened(0.1), randf_range(2.0, 3.5), 0.0])

func sink(id: int, pos: Vector2, col: Color, big: bool) -> void:
	var from: Vector2 = last_pos.get(id, pos)
	if from.distance_to(hole.cup) > GolfPhysics.CUP_R * 1.5:
		from = hole.cup + (from - hole.cup).normalized() * GolfPhysics.CUP_R
	_sinks.append([id, from, _t, col, big])

func _burst(pos: Vector2, col: Color, big: bool) -> void:
	ring(pos, 10.0, 70.0 if big else 46.0, 0.6, Color("#ffd24a") if big else Color.WHITE, 4.0)
	ring(pos, 8.0, 40.0, 0.45, col, 3.0)
	var n := 40 if big else 18
	for i in range(n):
		var a := randf() * TAU
		var c: Color = [col, Color("#ffd24a"), Color.WHITE, col.lightened(0.3)][i % 4]
		_bits.append([pos, Vector2.from_angle(a) * randf_range(60.0, 220.0 if big else 150.0) + Vector2(0, -60), _t,
			randf_range(0.6, 1.1), c, randf_range(2.5, 4.0), 260.0])

## A good score of yours: rings out from the cup and a shower of confetti
## (an ace gets three waves and twice the confetti).
func cheer(pos: Vector2, col: Color, ace: bool, confetti := true) -> void:
	for k in range(3 if ace else 2):
		ring(pos, 14.0 + k * 10.0, 120.0 + k * 50.0, 0.7 + k * 0.15, Color("#ffd24a") if k % 2 == 0 else col, 5.0)
	if not confetti:
		return
	for i in range(90 if ace else 45):
		var a := randf() * TAU
		var c: Color = [col, Color("#ffd24a"), Color.WHITE, Color("#ff7aa8"), Color("#5fd3ff")][i % 5]
		_bits.append([pos, Vector2.from_angle(a) * randf_range(120.0, 380.0 if ace else 280.0) + Vector2(0, -120), _t,
			randf_range(0.9, 1.6), c, randf_range(3.0, 5.0), 300.0])

# --- Static layer --------------------------------------------------------------------------

class StaticLayer extends Node2D:
	var view: GolfView
	var deck: Array = []
	var rails: Array = []
	var stripes: Array = []
	var slope_bands: Array = []  # [poly, color]
	var specks: PackedVector2Array
	## Sand and lagoons cut to the felt (a bunker may hang over a rail in the data).
	var sand: Array = []
	var water: Array = []
	## Set dressing (GolfDecor): props round the green, drapes over its rails.
	var props: Array = []
	var drapes: Array = []

	func build() -> void:
		var h := view.hole
		props = GolfDecor.scatter(h, GolfView.theme, _vis(h))
		drapes = GolfDecor.drapes(h, GolfView.theme)
		deck.clear()
		rails.clear()
		stripes.clear()
		slope_bands.clear()
		for g: PackedVector2Array in h.green:
			for p in Geometry2D.offset_polygon(g, GolfView.DECK_W, Geometry2D.JOIN_ROUND):
				deck.append(p)
			for p in Geometry2D.offset_polygon(g, GolfView.RAIL_W, Geometry2D.JOIN_ROUND):
				rails.append(p)
			# Mowing stripes across the hole.
			var x := h.bounds.position.x - 40.0
			var k := 0
			while x < h.bounds.end.x + 40.0:
				if k % 2 == 0:
					var band := PackedVector2Array([Vector2(x, h.bounds.position.y - 40), Vector2(x + 46, h.bounds.position.y - 40),
						Vector2(x + 46 - 60, h.bounds.end.y + 40), Vector2(x - 60, h.bounds.end.y + 40)])
					for q in Geometry2D.intersect_polygons(g, band):
						stripes.append(q)
				x += 46.0
				k += 1
		sand.clear()
		water.clear()
		for poly: PackedVector2Array in h.sand:
			sand.append_array(_on_felt(h, poly))
		for poly: PackedVector2Array in h.water:
			water.append_array(_on_felt(h, poly))
		for s: Array in h.slopes:
			for q in _on_felt(h, s[0]):
				_slope(q, s[1])
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(h.id)
		specks = PackedVector2Array()
		for poly: PackedVector2Array in sand:
			var box := GolfHole._box(poly)
			for i in range(int(box.get_area() / 90.0)):
				var p := box.position + Vector2(rng.randf(), rng.randf()) * box.size
				if Geometry2D.is_point_in_polygon(p, poly):
					specks.append(p)

	## Where props may stand, in hole coordinates: the play area as
	## golf._place_view fits it, so none sits under the top bar, the SCORES
	## column or the stroke bar (audit 4: a pine on the clock, a snowman on
	## the board).
	func _vis(h: GolfHole) -> Rect2:
		if view.golf == null or not view.golf.has_method("play_rect"):
			return h.bounds.grow(400.0)
		var r: Rect2 = view.golf.play_rect()
		var t: Transform2D = view.golf.view_fit(h)
		var inv := t.affine_inverse()
		return Rect2(inv * r.position, Vector2.ZERO).expand(inv * r.end)

	static func _on_felt(h: GolfHole, poly: PackedVector2Array) -> Array:
		var out: Array = []
		for g: PackedVector2Array in h.green:
			for q in Geometry2D.intersect_polygons(poly, g):
				if not Geometry2D.is_polygon_clockwise(q):
					out.append(q)
		return out

	## A ramp in bands: light at the top, darker downhill.
	func _slope(poly: PackedVector2Array, acc: Vector2) -> void:
		var d := acc.normalized()
		var side := Vector2(-d.y, d.x)
		var lo := INF
		var hi := -INF
		for p in poly:
			lo = minf(lo, p.dot(d))
			hi = maxf(hi, p.dot(d))
		var n := 6
		var c := GolfHole._box(poly).get_center()
		for i in range(n):
			var a := lo + (hi - lo) * i / n
			var b := lo + (hi - lo) * (i + 1) / n
			var ctr := c - d * c.dot(d)
			var band := PackedVector2Array([ctr + d * a - side * 2000.0, ctr + d * b - side * 2000.0,
				ctr + d * b + side * 2000.0, ctr + d * a + side * 2000.0])
			var shade := 0.16 - 0.3 * (i + 0.5) / n
			var col := Color(1, 1, 1, shade) if shade > 0.0 else Color(0, 0, 0, -shade)
			for q in Geometry2D.intersect_polygons(poly, band):
				slope_bands.append([q, col])

	func _draw() -> void:
		var h := view.hole
		if h == null:
			return
		var th := GolfView.theme
		# What stands round the green (off the deck).
		for o: RefCounted in props:
			if o.get("kind") != GolfDecor.CORNER.get(th, ""):
				GolfDecor.draw_prop(self, o)
		# Boardwalk (or flagstones, tiles, a snowbank) and its shadow.
		for p: PackedVector2Array in deck:
			draw_colored_polygon(_moved(p, GolfView.SH * 2.0), Color(0, 0, 0, 0.3))
		for p: PackedVector2Array in deck:
			draw_colored_polygon(p, GolfView.DECK)
		GolfDecor.draw_deck(self, deck, h.bounds, th, GolfView.DECK_LINE, hash(h.id))
		# Rails, then the felt inside them.
		for p: PackedVector2Array in rails:
			draw_colored_polygon(_moved(p, GolfView.SH), GolfView.SHADOW)
		if th == "neon":
			for p: PackedVector2Array in rails:
				draw_polyline(_closed(p), Color(GolfView.RAIL, 0.14), 16.0, true)
				draw_polyline(_closed(p), Color(GolfView.RAIL, 0.25), 8.0, true)
		for p: PackedVector2Array in rails:
			draw_colored_polygon(p, GolfView.RAIL)
			draw_polyline(_closed(p), GolfView.RAIL_EDGE, 2.0, true)
		if th == "ruins":
			# Stone rails: block joints.
			for g: PackedVector2Array in h.green:
				for i in range(g.size()):
					var a := g[i]
					var b := g[(i + 1) % g.size()]
					var ln := a.distance_to(b)
					var dd := (b - a) / maxf(ln, 0.001)
					var nn := Vector2(-dd.y, dd.x)
					var u := 18.0
					while u < ln:
						draw_line(a + dd * u + nn * GolfView.RAIL_W, a + dd * u - nn * GolfView.RAIL_W, GolfView.RAIL_EDGE, 2.0)
						u += 30.0
		for d: Array in drapes:
			GolfDecor.draw_drape(self, d, th)
		for o: RefCounted in props:
			if o.get("kind") == GolfDecor.CORNER.get(th, ""):
				GolfDecor.draw_prop(self, o)
		for g: PackedVector2Array in h.green:
			var uv := PackedVector2Array()
			for q in g:
				uv.append(q / 128.0)
			draw_colored_polygon(g, GolfView.FELT, uv, view.felt_tex)
		for s: PackedVector2Array in stripes:
			draw_colored_polygon(s, Color(1, 1, 1, 0.045))
		GolfDecor.draw_felt(self, h, th)
		# Inner shadow along the rails.
		for g: PackedVector2Array in h.green:
			draw_polyline(_closed(g), Color(0, 0, 0, 0.22), 5.0, true)
		# Zones.
		for sb: Array in slope_bands:
			draw_colored_polygon(sb[0], sb[1])
		for s: Array in h.slopes:
			_chevrons(s[0], s[1])
		for poly: PackedVector2Array in sand:
			draw_colored_polygon(poly, GolfView.SAND.darkened(0.12))
			for q in Geometry2D.offset_polygon(poly, -3.0, Geometry2D.JOIN_ROUND):
				draw_colored_polygon(q, GolfView.SAND)
		for p in view._static.specks:
			draw_circle(p, 1.2, GolfView.SAND.darkened(0.22))
		for poly: PackedVector2Array in water:
			draw_colored_polygon(poly, GolfView.LAGOON.darkened(0.25))
			for q in Geometry2D.offset_polygon(poly, -4.0, Geometry2D.JOIN_ROUND):
				draw_colored_polygon(q, GolfView.LAGOON)
			draw_polyline(_closed(poly), Color(1, 1, 1, 0.35), 2.0, true)
		# Tee mat.
		var side := Vector2(-h.tee_dir.y, h.tee_dir.x)
		var c := h.tee - h.tee_dir * 13.0
		var mat := PackedVector2Array([c + side * 64 - h.tee_dir * 30, c + side * 64 + h.tee_dir * 30,
			c - side * 64 + h.tee_dir * 30, c - side * 64 - h.tee_dir * 30])
		draw_colored_polygon(mat, Color(0, 0, 0, 0.12))
		draw_polyline(_closed(mat), Color(1, 1, 1, 0.18), 2.0, true)
		for s: float in [-1.0, 1.0]:
			# Tee markers: flat pegs along the tee line, never round like a ball.
			var m: Vector2 = h.tee + h.tee_dir * 22.0 + side * 70.0 * s
			var a0 := m - h.tee_dir * 9.0
			var a1 := m + h.tee_dir * 9.0
			draw_line(a0 + Vector2(2, 3), a1 + Vector2(2, 3), GolfView.SHADOW, 6.0)
			draw_line(a0, a1, Color("#1c1f26"), 6.0)
			draw_line(a0 + h.tee_dir * 1.5, a1 - h.tee_dir * 1.5, GolfView.RAIL, 3.0)
		# Kickers.
		for j: Array in h.jumps:
			_kicker(j[0], j[1], j[2])
		# Blocks, rails inside the hole, posts, bumpers.
		for bl: PackedVector2Array in h.blocks:
			draw_colored_polygon(_moved(bl, GolfView.SH), GolfView.SHADOW)
			GolfDecor.draw_block(self, bl, th, GolfView.BLOCK)
		for w: PackedVector2Array in h.walls:
			draw_polyline(_moved(w, GolfView.SH), GolfView.SHADOW, GolfHole.RAIL_R * 2.0 + 2.0, true)
		for w: PackedVector2Array in h.walls:
			draw_polyline(w, GolfView.RAIL_EDGE, GolfHole.RAIL_R * 2.0 + 2.0, true)
			draw_polyline(w, GolfView.RAIL, GolfHole.RAIL_R * 2.0 - 1.0, true)
			for p in [w[0], w[w.size() - 1]]:
				draw_circle(p, GolfHole.RAIL_R + 1.0, GolfView.RAIL_EDGE)
				draw_circle(p, GolfHole.RAIL_R - 0.5, GolfView.RAIL)
		for p: Array in h.posts:
			draw_circle(p[0] + GolfView.SH, float(p[1]), GolfView.SHADOW)
			# A rail post, not a ball: flat cap, a bolt in the middle, no shine.
			var pr := float(p[1])
			draw_circle(p[0], pr + 1.5, Color("#1c1f26"))
			draw_circle(p[0], pr, GolfView.RAIL_EDGE)
			draw_circle(p[0], pr * 0.74, GolfView.RAIL)
			# A cross-head bolt: no ball has one.
			draw_line(p[0] - Vector2(pr * 0.38, 0), p[0] + Vector2(pr * 0.38, 0), GolfView.RAIL_EDGE.darkened(0.3), 2.5)
			draw_line(p[0] - Vector2(0, pr * 0.38), p[0] + Vector2(0, pr * 0.38), GolfView.RAIL_EDGE.darkened(0.3), 2.5)
		for p: Array in h.bumpers:
			var r := float(p[1])
			draw_circle(p[0] + GolfView.SH, r, GolfView.SHADOW)
			draw_circle(p[0], r, Color("#e23d55"))
			draw_circle(p[0], r * 0.62, Color("#ffd24a"))
			draw_circle(p[0], r * 0.3, Color("#e23d55"))
		# Pipe mouths (the pipes themselves go over the balls).
		for tn: GolfHole.Tunnel in h.tunnels:
			for e in range(2):
				var m := tn.mouth(e)
				draw_circle(m, 19.0, Color(0, 0, 0, 0.55))
		# The cup.
		draw_circle(h.cup, GolfPhysics.CUP_R + 3.0, Color(1, 1, 1, 0.9))
		draw_circle(h.cup, GolfPhysics.CUP_R, Color("#14181e"))
		draw_arc(h.cup + Vector2(0, -2), GolfPhysics.CUP_R - 3.0, PI * 1.1, PI * 1.9, 12, Color(1, 1, 1, 0.12), 2.0, true)

	func _chevrons(poly: PackedVector2Array, acc: Vector2) -> void:
		var d := acc.normalized()
		var side := Vector2(-d.y, d.x)
		var box := GolfHole._box(poly)
		var step := 46.0
		var c := box.get_center()
		var span := box.size.length() * 0.5
		var u := -span
		while u <= span:
			var v := -span
			while v <= span:
				var p := c + d * u + side * v
				if Geometry2D.is_point_in_polygon(p, poly) and Geometry2D.is_point_in_polygon(p + d * 9.0, poly) and Geometry2D.is_point_in_polygon(p - d * 9.0, poly):
					var a := clampf(acc.length() / 400.0, 0.3, 0.9)
					draw_polyline(PackedVector2Array([p - d * 6.0 + side * 9.0, p + d * 5.0, p - d * 6.0 - side * 9.0]), Color(1, 1, 1, 0.22 * a + 0.08), 3.0, true)
				v += step
			u += step * 0.7

	## A kicker: a pale ramp rising to a red lip, chevrons the way it throws.
	func _kicker(a: Vector2, b: Vector2, dir: Vector2) -> void:
		var back := -dir * 44.0
		var poly := PackedVector2Array([a + back, a, b, b + back])
		draw_colored_polygon(_moved(poly, GolfView.SH * 0.6), GolfView.SHADOW)
		for i in range(4):
			var f0 := i / 4.0
			var f1 := (i + 1) / 4.0
			var band := PackedVector2Array([a + back * (1.0 - f0), a + back * (1.0 - f1), b + back * (1.0 - f1), b + back * (1.0 - f0)])
			draw_colored_polygon(band, Color("#c9d3df").lerp(Color("#f4f7fb"), f1))
		var side := (b - a).normalized()
		var n := maxi(1, int(a.distance_to(b) / 40.0))
		for i in range(n):
			var c := a.lerp(b, (i + 0.5) / n) + back * 0.5
			draw_polyline(PackedVector2Array([c - dir * 8.0 - side * 9.0, c + dir * 6.0, c - dir * 8.0 + side * 9.0]), Color("#ff6b5a"), 4.0, true)
		draw_line(a, b, Color("#e23d55"), 5.0, true)
		draw_line(a + dir * 2.5, b + dir * 2.5, Color(0, 0, 0, 0.3), 2.0, true)

	static func _moved(p: PackedVector2Array, off: Vector2) -> PackedVector2Array:
		var out := PackedVector2Array()
		for q in p:
			out.append(q + off)
		return out

	static func _closed(p: PackedVector2Array) -> PackedVector2Array:
		var out := p.duplicate()
		if out.size() > 0:
			out.append(out[0])
		return out

# --- Live layer ------------------------------------------------------------------------------

class LiveLayer extends Node2D:
	var view: GolfView

	## Where a "YOU" marker goes: straight up if that is clear of the other
	## balls, else the side farthest from them; never where the tag would
	## leave `keep` (the play area: at the right wall it ran under the
	## scoreboard, audit 3).
	static func _clear_side(p: Vector2, rows: Array, id: int, keep := Rect2()) -> Vector2:
		var best := Vector2(0, -1)
		var best_d := -1.0
		for dir: Vector2 in [Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1),
				Vector2(0.7071, -0.7071), Vector2(-0.7071, -0.7071), Vector2(0.7071, 0.7071), Vector2(-0.7071, 0.7071)]:
			var at := p + dir * 30.0
			if keep.has_area():
				# The tag's middle (as _draw places it) with half the width of "YOU" (24) and of a line (12).
				var tag := p + dir * 36.0 + Vector2(dir.x * 18.0 if absf(dir.x) > 0.5 else 0.0, -2.0)
				if not keep.grow_individual(-24.0, -12.0, -24.0, -12.0).has_point(tag):
					continue
			var near := 1e9
			for r: Array in rows:
				if int(r[0]) != id and int(r[3]) != GolfPhysics.State.SUNK:
					near = minf(near, (r[1] as Vector2).distance_to(at))
			if near >= 34.0:
				return dir  # the first clear side, up first
			if near > best_d:
				best_d = near
				best = dir
		return best

	func _draw() -> void:
		var v := view
		var g: Node = v.golf
		var h := v.hole
		if h == null or g == null:
			return
		var t: float = g.hole_time
		var rows: Array = g.rows
		# Lightweight animated backdrop accents per theme.
		_ambient(v._t)
		# Water shimmer on lagoons.
		for poly: PackedVector2Array in h.water:
			var box := GolfHole._box(poly)
			for i in range(int(box.get_area() / 2200.0)):
				var seed_v := float(i * 37 % 101) / 101.0
				var p := box.position + Vector2(fmod(seed_v * 7.3 + v._t * 0.02, 1.0), fmod(seed_v * 3.1, 1.0)) * box.size
				if Geometry2D.is_point_in_polygon(p, poly):
					var a := 0.25 + 0.25 * sin(v._t * 2.0 + i)
					draw_line(p, p + Vector2(9, 0), Color(1, 1, 1, a), 2.0, true)
		# Tide gates and pinwheels (shadow, then the piece).
		for mv: GolfHole.Mover in h.movers:
			_gate(mv, t)
		for sp: GolfHole.Spinner in h.spinners:
			_pinwheel(sp, t)
		# Balls in pipes show faintly under the pipe.
		for r: Array in rows:
			if int(r[3]) == GolfPhysics.State.TUNNEL:
				draw_circle(r[1], GolfPhysics.R * 0.8, Color(g.color_of(int(r[0])), 0.5))
		for tn: GolfHole.Tunnel in h.tunnels:
			_pipe(tn)
		# Aim lines (others) under the balls.
		for r: Array in rows:
			var id := int(r[0])
			if int(r[3]) != GolfPhysics.State.REST or g.is_local(id):
				continue
			if not (g.phase == GolfServer.Phase.PLAY or g.phase == GolfServer.Phase.WARMUP):
				continue
			var col: Color = g.color_of(id)
			var dir := Vector2.from_angle(float(r[5]))
			var charging := int(r[7]) & GolfServer.R_CHARGING != 0
			var len := 34.0 + (float(r[6]) * 110.0 if charging else 0.0)
			_dots(r[1] + dir * 16.0, r[1] + dir * (16.0 + len), Color(col, 0.28 if charging else 0.15), 1.4)
		# Own guide.
		var me: Array = g.my_row()
		if not me.is_empty() and g.can_putt():
			_guide(me[1], g.aim, g.power, g.charging, g.color_of(Net.local_id), h)
		for s: GolfSeat in g.seats:
			var sr := s.my_row()
			if not sr.is_empty() and s.can_putt():
				_guide(sr[1], s.aim, s.power, s.charging, g.color_of(s.id), h)
		# The big wheel (back half), balls, the wheel's front.
		for lp: GolfHole.Loop in h.loops:
			_wheel(lp, false)
		var drawn := {}
		for r: Array in rows:
			var st := int(r[3])
			var id := int(r[0])
			if st == GolfPhysics.State.SUNK or st == GolfPhysics.State.OUT or st == GolfPhysics.State.WATER or st == GolfPhysics.State.TUNNEL:
				continue
			_ball(r[1], float(r[2]), g.color_of(id), g.is_local(id), st)
			drawn[id] = true
			v.last_pos[id] = r[1]
		for lp: GolfHole.Loop in h.loops:
			_wheel(lp, true)
		# Lip-ins.
		for s: Array in v._sinks:
			_lip_in(s)
		# The flag, over the cup.
		_flag(h.cup, rows)
		# Names over resting balls.
		var font := UiTheme.bold_font()
		var labels: Array = []
		var keep := Rect2()
		if g.has_method("play_rect"):
			var pr: Rect2 = g.play_rect()
			var inv := v.transform.affine_inverse()
			keep = Rect2(inv * pr.position, Vector2.ZERO).expand(inv * pr.end)
		for r: Array in rows:
			var id := int(r[0])
			if not drawn.has(id):
				continue
			var st := int(r[3])
			var p: Vector2 = r[1] - Vector2(0, float(r[2]))
			var mine: bool = g.is_local(id)
			if mine:
				var bob := sin(v._t * 5.0) * 2.0
				# Over the ball, or whichever side is clear: on a crowded tee a
				# marker over the ball sat on the next one (first-time audit).
				var up := _clear_side(p, rows, id, keep)
				var across := Vector2(-up.y, up.x)
				var tip := p + up * (20.0 + bob)
				draw_colored_polygon(PackedVector2Array([tip, tip + up * 10.0 - across * 7.0, tip + up * 10.0 + across * 7.0]), Color.WHITE)
				if st == GolfPhysics.State.REST:
					var tag: String = g.local_tag(id)
					var at := p + up * (36.0 + bob) + Vector2(-40, 5)
					if absf(up.x) > 0.5:
						at += Vector2(up.x * 18.0, 0)  # beside the ball: clear of the arrow
					draw_string_outline(font, at, tag, HORIZONTAL_ALIGNMENT_CENTER, 80, 13, 4, Color(0, 0, 0, 0.6))
					draw_string(font, at, tag, HORIZONTAL_ALIGNMENT_CENTER, 80, 13, Color.WHITE if g.is_me(id) else g.color_of(id).lightened(0.5))
			elif st == GolfPhysics.State.REST:
				# Names only where they read: not on the crowded tee (the board has them),
				# not over another ball or another name.
				var crowded := int(r[4]) == 0
				for q: Vector2 in labels:
					if absf(q.x - p.x) < 70.0 and absf(q.y - p.y) < 16.0:
						crowded = true
				for o: Array in rows:
					var op: Vector2 = o[1]
					if int(o[0]) != id and absf(op.x - p.x) < 44.0 and op.y < p.y - 2.0 and op.y > p.y - 34.0:
						crowded = true
				if crowded:
					continue
				labels.append(p)
				var nm: String = g.name_of(id)
				draw_string_outline(font, p + Vector2(-60, -16), nm, HORIZONTAL_ALIGNMENT_CENTER, 120, 11, 4, Color(0, 0, 0, 0.55))
				draw_string(font, p + Vector2(-60, -16), nm, HORIZONTAL_ALIGNMENT_CENTER, 120, 11, Color(g.color_of(id).lightened(0.45), 0.9))
		# Effects.
		for rr: Array in v._rings:
			var age: float = v._t - float(rr[3])
			var f := age / float(rr[4])
			var col: Color = rr[5]
			draw_arc(rr[0], lerpf(float(rr[1]), float(rr[2]), ease(f, 0.4)), 0.0, TAU, 32, Color(col, col.a * (1.0 - f)), float(rr[6]) * (1.0 - f * 0.5), true)
		for b: Array in v._bits:
			var age: float = v._t - float(b[2])
			var f := age / float(b[3])
			var p: Vector2 = b[0] + (b[1] as Vector2) * age + Vector2(0, 0.5 * float(b[6]) * age * age)
			var col: Color = b[4]
			draw_circle(p, float(b[5]) * (1.0 - f * 0.5), Color(col, 1.0 - f))

	func _ambient(t: float) -> void:
		if view._static == null:
			return
		var th := GolfView.theme
		match th:
			"pier":
				# Subtle animated water-ripple arcs around pilings, stakes and boats.
				for o: RefCounted in view._static.props:
					var k: String = str(o.get("kind"))
					if k != "piling" and k != "stake" and k != "boat":
						continue
					var c: Vector2 = o.get("p")
					var r: float = float(o.get("r"))
					var sd: int = int(o.get("s"))
					var phase := fmod(t * 0.32 + float(sd % 97) / 97.0, 1.0)
					var rr := r + 4.0 + phase * 18.0
					var a := (1.0 - phase) * 0.16
					var a0 := float(sd % 13) * 0.45
					draw_arc(c, rr, a0, a0 + PI * 1.15, 16, Color(1, 1, 1, a), 1.5, true)
			"ruins":
				# Warm torch flicker on deck-corner torches.
				for o: RefCounted in view._static.props:
					if str(o.get("kind")) != "torch":
						continue
					var c: Vector2 = o.get("p")
					var sd: int = int(o.get("s"))
					var f := 0.5 + 0.35 * sin(t * 9.5 + sd) + 0.15 * sin(t * 17.3 + sd * 1.7)
					draw_circle(c, 16.0 + f * 9.0, Color("#ff9a3a", 0.09 + f * 0.08))
					draw_circle(c, 8.0 + f * 3.5, Color("#ffbe55", 0.12 + f * 0.1))
					var j := Vector2(sin(t * 13.0 + sd) * 1.2, cos(t * 11.0 + sd * 1.3) * 1.2 - 0.8)
					draw_circle(c + j, 2.4 + f * 1.2, Color("#fff0a8", 0.75 + f * 0.2))
			"neon":
				# Breathing neon rail pulse and corner post shimmer.
				var pulse := 0.5 + 0.5 * sin(t * 2.4)
				for p: PackedVector2Array in view._static.rails:
					draw_polyline(StaticLayer._closed(p), Color(GolfView.RAIL, 0.06 + pulse * 0.12), 11.0 + pulse * 4.0, true)
				for o: RefCounted in view._static.props:
					if str(o.get("kind")) != "post":
						continue
					var c: Vector2 = o.get("p")
					var sd: int = int(o.get("s"))
					var pf := 0.5 + 0.5 * sin(t * 3.2 + sd)
					draw_circle(c, 10.0 + pf * 6.0, Color("#ff5fd2", 0.08 + pf * 0.1))

	func _ball(p: Vector2, z: float, col: Color, mine: bool, st: int) -> void:
		var lift := Vector2(0, -z)
		var r := GolfPhysics.R * (1.0 + z / 160.0)
		draw_circle(p + Vector2(3, 4) + Vector2(z * 0.25, z * 0.35), GolfPhysics.R * (1.0 - minf(z / 200.0, 0.4)), Color(0, 0, 0, 0.32 - minf(z / 400.0, 0.15)))
		if mine:
			draw_arc(p + lift, r + 3.5, 0.0, TAU, 28, Color(1, 1, 1, 0.85), 2.5, true)
		draw_circle(p + lift, r, col.darkened(0.35))
		draw_circle(p + lift - Vector2(0.8, 0.8), r * 0.86, col)
		draw_circle(p + lift - Vector2(r * 0.32, r * 0.36), r * 0.34, Color(1, 1, 1, 0.75))
		# Dimples.
		for k in range(3):
			draw_circle(p + lift + Vector2.from_angle(0.6 + k * 2.1) * r * 0.45, 1.1, Color(0, 0, 0, 0.14))
		if st == GolfPhysics.State.AIR or st == GolfPhysics.State.LOOP:
			pass

	func _guide(from: Vector2, angle: float, pw: float, charging: bool, col: Color, h: GolfHole) -> void:
		var dir := Vector2.from_angle(angle)
		var full := 60.0 + (pw * 300.0 if charging else 120.0)
		var hit := h.raycast(from, dir, full)
		var end := from + dir * full
		var a := 0.95 if charging else 0.7
		if hit.is_empty():
			_dots(from + dir * 15.0, end, Color(1, 1, 1, a), 3.0)
		else:
			var p: Vector2 = hit[0]
			_dots(from + dir * 15.0, p, Color(1, 1, 1, a), 3.0)
			var n: Vector2 = hit[1]
			var out := dir - n * (2.0 * dir.dot(n))
			var rest := (full - float(hit[2])) * 0.6
			if rest > 6.0:
				_dots(p, p + out * rest, Color(1, 1, 1, a * 0.5), 2.5)
			draw_circle(p, 3.5, Color(1, 1, 1, a))
		draw_circle(end if hit.is_empty() else hit[0], 2.0, col)
		if charging:
			var c := Color(1.0, 1.0 - pw * 0.6, 0.35 - pw * 0.3, 0.95)
			draw_arc(from, GolfPhysics.R + 8.0, -PI * 0.5, -PI * 0.5 + TAU * pw, 32, c, 4.0, true)

	func _dots(a: Vector2, b: Vector2, col: Color, r: float) -> void:
		var l := a.distance_to(b)
		var n := int(l / 12.0)
		var march := fmod(view._t * 30.0, 12.0)
		for i in range(n + 1):
			var f := (i * 12.0 + march) / maxf(l, 0.001)
			if f > 1.0:
				break
			draw_circle(a.lerp(b, f), r * (1.0 - f * 0.4), col)

	func _pinwheel(sp: GolfHole.Spinner, t: float) -> void:
		for pass_i in range(2):
			for k in range(sp.arms):
				var a := sp.angle(t, k)
				var d := Vector2.from_angle(a)
				var side := Vector2(-d.y, d.x)
				var tip := sp.c + d * sp.length
				var base := sp.c + d * sp.hub_r
				var blade := PackedVector2Array([base - side * sp.arm_r, tip - side * sp.arm_r * 1.6, tip + side * sp.arm_r * 2.8, base + side * sp.arm_r])
				if pass_i == 0:
					draw_colored_polygon(StaticLayer._moved(blade, GolfView.SH * 1.6), GolfView.SHADOW)
				else:
					draw_colored_polygon(blade, GolfView.BLADE_A if k % 2 == 0 else GolfView.BLADE_B)
					draw_polyline(StaticLayer._closed(blade), Color(0, 0, 0, 0.25), 1.5, true)
		draw_circle(sp.c + GolfView.SH, sp.hub_r, GolfView.SHADOW)
		draw_circle(sp.c, sp.hub_r, Color("#f3ead8"))
		draw_circle(sp.c, sp.hub_r * 0.45, Color("#3a4250"))

	func _gate(mv: GolfHole.Mover, t: float) -> void:
		var off := mv.offset(t)
		var a := mv.a + off
		var b := mv.b + off
		draw_line(a + GolfView.SH, b + GolfView.SH, GolfView.SHADOW, mv.radius * 2.0 + 2.0, true)
		draw_line(a, b, GolfView.GATE_A.darkened(0.3), mv.radius * 2.0 + 2.0, true)
		var n := int(a.distance_to(b) / 18.0)
		for i in range(n):
			var p0 := a.lerp(b, (i + 0.1) / n)
			var p1 := a.lerp(b, (i + 0.9) / n)
			draw_line(p0, p1, GolfView.GATE_A if i % 2 == 0 else GolfView.GATE_B, mv.radius * 2.0 - 2.0)
		for p in [a, b]:
			draw_circle(p, mv.radius + 1.0, GolfView.GATE_A.darkened(0.3))
		# The track it slides on.
		var axis := mv.amp.normalized()
		var mid := (mv.a + mv.b) * 0.5
		draw_line(mid - mv.amp - axis * 4.0, mid + mv.amp + axis * 4.0, Color(0, 0, 0, 0.12), 3.0)

	func _pipe(tn: GolfHole.Tunnel) -> void:
		var pts := tn.points
		draw_polyline(StaticLayer._moved(pts, GolfView.SH * 2.0), Color(0, 0, 0, 0.3), 40.0, true)
		draw_polyline(pts, GolfView.PIPE.darkened(0.35), 38.0, true)
		draw_polyline(pts, GolfView.PIPE, 30.0, true)
		draw_polyline(StaticLayer._moved(pts, Vector2(-4, -5)), Color(1, 1, 1, 0.22), 7.0, true)
		# Bands along it.
		var s := 30.0
		while s < tn.length - 20.0:
			var p := tn.at(s)
			var q := tn.at(s + 1.0)
			var d := (q - p).normalized()
			var side := Vector2(-d.y, d.x)
			draw_line(p - side * 18.0, p + side * 18.0, GolfView.PIPE.darkened(0.25), 4.0, true)
			s += 44.0
		for e in range(2):
			var m := tn.mouth(e)
			var into := tn.into(e)
			var side := Vector2(-into.y, into.x)
			draw_line(m - side * 20.0 + into * 6.0, m + side * 20.0 + into * 6.0, GolfView.PIPE.darkened(0.45), 8.0, true)
			draw_line(m - side * 20.0 + into * 2.0, m + side * 20.0 + into * 2.0, Color("#ffd24a"), 3.0, true)

	## The big wheel: a hoop standing on the lane, seen from above at an angle.
	func _wheel(lp: GolfHole.Loop, front: bool) -> void:
		var n := 40
		var pts := PackedVector2Array()
		for i in range(n + 1):
			var a := TAU * i / n
			pts.append(lp.ground(a) - Vector2(0, lp.height(a)))
		if not front:
			draw_polyline(StaticLayer._moved(pts, Vector2.ZERO).duplicate(), Color(0, 0, 0, 0.0), 1.0)
			# Feet and shadow on the felt.
			var sh := PackedVector2Array()
			for i in range(n + 1):
				var a := TAU * i / n
				sh.append(lp.ground(a) + Vector2(lp.height(a) * 0.35, lp.height(a) * 0.1))
			draw_polyline(sh, Color(0, 0, 0, 0.22), 10.0, true)
			draw_polyline(pts, Color("#8d99a8"), 14.0, true)
		else:
			# Front rim: the near half (rising and falling sides).
			var half := PackedVector2Array()
			for i in range(n / 2 + 1):
				var a := PI * 0.5 + PI * i / n
				half.append(lp.ground(a) - Vector2(0, lp.height(a)))
			draw_polyline(pts, Color("#c9d3df"), 7.0, true)
			draw_polyline(half, Color(1, 1, 1, 0.5), 3.0, true)
			for s: float in [-1.0, 1.0]:
				var foot := lp.at + lp.dir * lp.radius * 0.2 * s + lp.shift * 0.5
				draw_line(foot, lp.ground(PI) - Vector2(0, lp.height(PI) * 0.5), Color("#6f7a88"), 4.0, true)

	func _flag(cup: Vector2, rows: Array) -> void:
		# The pin leans away when a ball is close, so it never hides a putt.
		var near := false
		for r: Array in rows:
			if int(r[3]) == GolfPhysics.State.ROLL and (r[1] as Vector2).distance_to(cup) < 90.0:
				near = true
		var top := cup + Vector2(10, -58) if not near else cup + Vector2(36, -40)
		draw_line(cup + Vector2(3, 3), top + Vector2(18, 26), GolfView.SHADOW, 3.0, true)
		draw_line(cup, top, Color("#e8e8e8"), 3.0, true)
		var wave := sin(view._t * 4.0) * 4.0
		var flag := PackedVector2Array([top, top + Vector2(30, 6 + wave), top + Vector2(2, 18)])
		draw_colored_polygon(flag, GolfView.FLAG)
		draw_polyline(StaticLayer._closed(flag), GolfView.FLAG.darkened(0.3), 1.5, true)
		draw_circle(top, 2.5, Color("#ffd24a"))

	## The lip-in: round the rim once, shrinking, then down with a burst.
	func _lip_in(s: Array) -> void:
		var v := view
		var cup := v.hole.cup
		var age: float = v._t - float(s[2])
		var from: Vector2 = s[1]
		var col: Color = s[3]
		const RIM := 0.5
		if age < RIM:
			var f := age / RIM
			var a0 := (from - cup).angle()
			var r0 := maxf(from.distance_to(cup), GolfPhysics.CUP_R * 0.7)
			var a := a0 + f * PI * 1.4
			var r := r0 * (1.0 - f * f)
			var p := cup + Vector2.from_angle(a) * r
			var k := 1.0 - f * 0.45
			draw_circle(p + Vector2(2, 3), GolfPhysics.R * k, Color(0, 0, 0, 0.3))
			draw_circle(p, GolfPhysics.R * k, col.darkened(0.2 + f * 0.4))
			draw_circle(p - Vector2(2, 2) * k, GolfPhysics.R * 0.35 * k, Color(1, 1, 1, 0.6 * (1.0 - f)))
		elif s.size() < 6:
			s.append(true)
			v._burst(cup, col, bool(s[4]))
		# The cup glows for a moment.
		var glow := clampf(1.0 - absf(age - RIM) / 0.6, 0.0, 1.0)
		if glow > 0.0:
			draw_arc(cup, GolfPhysics.CUP_R + 5.0, 0.0, TAU, 32, Color(col.lightened(0.4), glow), 3.0, true)

## The bay under the boardwalk, in screen space: deep water, slow swells.
class Bay extends Node2D:
	var _t := 0.0
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		GolfDecor.draw_backdrop(self, get_viewport_rect().size, _t, GolfView.theme, GolfView.BAY)
