class_name GolfDecor
extends RefCounted
## Puttline's set dressing: what stands on and around a green, by course
## theme. Pure looks: nothing here touches the physics, the hole data or
## the LAN hash, and every machine scatters the same props from the hole's
## id, so a screenshot from a client matches the host's.
##
##   Sunset Pier   pilings under the deck, rope floats, rowboats, gulls; lamps
##   Neon Arcade   arcade cabinets, neon signs; glowing rails and floor grid
##   Dune Gardens  saguaros, barrel cacti, palms, pots, rocks; tiled deck
##   Frost Hollow  snowy pines, snowmen, drifts; snow on the rails, lanterns
##   Jungle Ruins  broken pillars, fallen columns, stone idols, ferns, lily
##                 pads; flagstone deck, vines over the rails, torches
##
## The deck (the strip round the rails) gets a pattern per theme too, and
## blocks inside the hole are dressed as crates, adobe, ice or carved stone.

## A prop: kind, where, how big, its turn and a per-prop seed.
class Dressing:
	var kind := ""
	var p := Vector2.ZERO
	var r := 10.0
	var a := 0.0
	var s := 0

	func _init(k: String, pos: Vector2, rad: float, ang: float, sd: int) -> void:
		kind = k
		p = pos
		r = rad
		a = ang
		s = sd

## What may stand off the deck, by theme: kind -> [weight, min radius, max radius].
const GROUND := {
	"pier": {"piling": [2, 9.0, 13.0], "floats": [3, 30.0, 40.0], "boat": [2, 34.0, 42.0], "gull": [3, 8.0, 10.0], "pilings": [2, 26.0, 30.0]},
	"neon": {"cabinet": [4, 22.0, 26.0], "sign": [4, 22.0, 34.0], "star": [3, 10.0, 16.0], "dots": [2, 18.0, 26.0]},
	"dunes": {"saguaro": [4, 16.0, 22.0], "barrel": [3, 10.0, 14.0], "palm": [3, 34.0, 44.0], "pot": [2, 13.0, 16.0], "rock": [3, 10.0, 20.0]},
	"frost": {"pine": [6, 22.0, 36.0], "snowman": [2, 16.0, 19.0], "drift": [3, 18.0, 30.0], "ice": [2, 10.0, 16.0]},
	"ruins": {"pillar": [5, 17.0, 23.0], "column": [3, 40.0, 56.0], "idol": [2, 22.0, 26.0], "fern": [4, 16.0, 26.0], "lily": [4, 9.0, 15.0], "rubble": [3, 14.0, 20.0]},
}
## What stands on the deck's outer corners.
const CORNER := {"pier": "lamp", "neon": "post", "dunes": "pot", "frost": "lantern", "ruins": "torch"}

const DECK_W := 30.0

## Scatters a hole's props over the backdrop inside `vis` (the play area:
## never under the HUD's bars and board).
static func scatter(h: GolfHole, theme: String, vis: Rect2) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(h.id) ^ 0x5eed
	var kinds: Dictionary = GROUND.get(theme, GROUND.pier)
	var out: Array = []
	# Keep-outs: the deck grown by a prop's size (three sizes, so big props stay clear).
	var keep := {}
	for m: float in [16.0, 34.0, 58.0]:
		var ps: Array = []
		for g: PackedVector2Array in h.green:
			for q in Geometry2D.offset_polygon(g, DECK_W + m, Geometry2D.JOIN_ROUND):
				ps.append(q)
		keep[m] = ps
	# The pier stands on pilings: a row of them under the deck's outer edge.
	if theme == "pier":
		for g: PackedVector2Array in h.green:
			var n := g.size()
			for i in range(n):
				var a := g[i]
				var b := g[(i + 1) % n]
				var ln := a.distance_to(b)
				var d := (b - a) / maxf(ln, 0.001)
				var outn := Vector2(d.y, -d.x)
				if _inside_any(a.lerp(b, 0.5) + outn * 4.0, h.green):
					outn = -outn
				var u := 40.0
				while u < ln - 30.0:
					var q := a + d * u + outn * (DECK_W + 6.0)
					if _apart(q, 8.0, out) and not _inside_any(q, h.green):
						out.append(Dressing.new("stake", q, 8.0, 0.0, rng.randi()))
					u += 110.0
	var step := 74.0
	var y := vis.position.y + step * 0.5
	while y < vis.end.y:
		var x := vis.position.x + step * 0.5
		while x < vis.end.x:
			if rng.randf() < 0.62:
				var kind := _pick(rng, kinds)
				var spec: Array = kinds[kind]
				var r := rng.randf_range(float(spec[1]), float(spec[2]))
				var p := Vector2(x, y) + Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4)) * step
				var m := 16.0 if r <= 16.0 else (34.0 if r <= 34.0 else 58.0)
				if vis.grow(-r * 1.3).has_point(p) and not _inside_any(p, keep[m]) and _apart(p, r, out):
					out.append(Dressing.new(kind, p, r, rng.randf() * TAU, rng.randi()))
			x += step
		y += step
	# Lights (or pots, or torches) on the deck's outer corners.
	var corner: String = CORNER.get(theme, "lamp")
	var placed := 0
	for g: PackedVector2Array in h.green:
		var n := g.size()
		for i in range(n):
			var prev := g[(i + n - 1) % n]
			var cur := g[i]
			var nxt := g[(i + 1) % n]
			var e0 := (cur - prev).normalized()
			var e1 := (nxt - cur).normalized()
			if absf(e0.cross(e1)) < 0.2:
				continue  # not a corner
			# Off a convex corner, e0 - e1 points away from the felt; off a concave one, into it.
			var at := cur + (e0 - e1).normalized() * 20.0
			if _inside_any(at, h.green) or not _apart(at, 14.0, out):
				continue
			out.append(Dressing.new(corner, at, 11.0, (e0 - e1).angle(), rng.randi()))
			placed += 1
			if placed >= 8:
				break
	return out

## Draped over the rails (vines in the ruins, snow in the hollow): points on the outline.
static func drapes(h: GolfHole, theme: String) -> Array:
	if theme != "ruins" and theme != "frost":
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(h.id) ^ 0xd1a9e
	var out: Array = []
	for g: PackedVector2Array in h.green:
		var n := g.size()
		for i in range(n):
			var a := g[i]
			var b := g[(i + 1) % n]
			var ln := a.distance_to(b)
			var d := (b - a) / maxf(ln, 0.001)
			var outn := Vector2(d.y, -d.x)
			if _inside_any(a.lerp(b, 0.5) + outn * 4.0, h.green):
				outn = -outn
			var u := rng.randf_range(20.0, 90.0)
			while u < ln - 20.0:
				out.append([a + d * u, outn, d, rng.randi()])
				u += rng.randf_range(70.0, 170.0) if theme == "ruins" else rng.randf_range(40.0, 90.0)
	return out

static func _pick(rng: RandomNumberGenerator, kinds: Dictionary) -> String:
	var total := 0.0
	for k: String in kinds:
		total += float(kinds[k][0])
	var r := rng.randf() * total
	for k: String in kinds:
		r -= float(kinds[k][0])
		if r <= 0.0:
			return k
	return kinds.keys()[0]

static func _inside_any(p: Vector2, polys: Array) -> bool:
	for q: PackedVector2Array in polys:
		if Geometry2D.is_point_in_polygon(p, q):
			return true
	return false

static func _apart(p: Vector2, r: float, props: Array) -> bool:
	for o: RefCounted in props:
		if (o.get("p") as Vector2).distance_to(p) < float(o.get("r")) + r + 8.0:
			return false
	return true

# --- Drawing ---------------------------------------------------------------------------------

const SHADOW := Color(0, 0, 0, 0.28)

static func _ring(n: int, c: Vector2, r: float, a0 := 0.0, wob := 0.0, sd := 0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(n):
		var t := a0 + TAU * i / n
		var rr := r * (1.0 + wob * sin(t * 3.0 + sd) * 0.5 + wob * cos(t * 5.0 + sd * 1.7) * 0.5)
		out.append(c + Vector2(cos(t), sin(t)) * rr)
	return out

static func _rot(pts: Array, c: Vector2, a: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Vector2 in pts:
		out.append(c + q.rotated(a))
	return out

static func _shift(p: PackedVector2Array, off: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in p:
		out.append(q + off)
	return out

static func _closed(p: PackedVector2Array) -> PackedVector2Array:
	var out := p.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out

## Something lit: soft rings fading out.
static func _glow(ci: CanvasItem, c: Vector2, r: float, col: Color, k := 1.0) -> void:
	for i in range(4):
		var f := 1.0 - i / 4.0
		ci.draw_circle(c, r * (1.0 + i * 0.6), Color(col, 0.12 * f * k))

static func draw_prop(ci: CanvasItem, o: RefCounted) -> void:
	var c: Vector2 = o.get("p")
	var r: float = o.get("r")
	var a: float = o.get("a")
	var seed_i: int = o.get("s")
	match str(o.get("kind")):
		# --- Pier ---
		"piling":
			ci.draw_arc(c, r + 6.0, 0.0, TAU, 24, Color(1, 1, 1, 0.12), 2.0, true)
			ci.draw_circle(c + Vector2(4, 6), r, SHADOW)
			ci.draw_circle(c, r, Color("#5b3b22"))
			ci.draw_circle(c, r * 0.8, Color("#8b5e3c"))
			ci.draw_arc(c, r * 0.5, 0.0, TAU, 16, Color("#6e4a2f"), 1.5, true)
			ci.draw_circle(c, r * 0.15, Color("#6e4a2f"))
		"pilings":
			for k in range(3):
				var q := c + Vector2.RIGHT.rotated(a + k * TAU / 3.0) * r * 0.55
				ci.draw_circle(q + Vector2(4, 6), 9.0, SHADOW)
				ci.draw_circle(q, 9.0, Color("#5b3b22"))
				ci.draw_circle(q, 7.0, Color("#8b5e3c"))
			ci.draw_arc(c, r * 0.55, 0.0, TAU, 24, Color("#d9c7a0"), 3.0, true)  # a rope round them
		"stake":
			# A piling half under the deck.
			ci.draw_arc(c, r + 4.0, 0.0, TAU, 18, Color(1, 1, 1, 0.1), 2.0, true)
			ci.draw_circle(c, r, Color("#4a2f1b"))
			ci.draw_circle(c, r * 0.75, Color("#7a5232"))
		"floats":
			# A rope of floats (long, never round like a ball).
			var d0 := Vector2.RIGHT.rotated(a)
			var a0 := c - d0 * r
			var a1 := c + d0 * r
			ci.draw_line(a0 + Vector2(3, 4), a1 + Vector2(3, 4), Color(0, 0, 0, 0.18), 2.0)
			ci.draw_line(a0, a1, Color("#e9dcc0"), 2.0)
			var nf := int(r / 9.0)
			for k in range(nf + 1):
				var q := a0.lerp(a1, float(k) / nf)
				var cap := PackedVector2Array([q - d0 * 5.0 + d0.orthogonal() * 3.0, q + d0 * 5.0 + d0.orthogonal() * 3.0, q + d0 * 5.0 - d0.orthogonal() * 3.0, q - d0 * 5.0 - d0.orthogonal() * 3.0])
				ci.draw_colored_polygon(cap, Color("#ffb02e") if k % 2 == 0 else Color("#f4f1e8"))
		"boat":
			var hull: Array = []
			for i in range(14):
				var t := TAU * i / 14.0
				hull.append(Vector2(cos(t) * r, sin(t) * r * 0.42 * (1.0 - 0.35 * maxf(0.0, cos(t)))))
			var hp := _rot(hull, c, a)
			ci.draw_colored_polygon(_shift(hp, Vector2(6, 8)), SHADOW)
			ci.draw_colored_polygon(hp, Color("#f2efe6"))
			var inner: Array = []
			for q: Vector2 in hull:
				inner.append(q * 0.8)
			ci.draw_colored_polygon(_rot(inner, c, a), Color("#9a6a43"))
			for u: float in [-0.35, 0.15]:
				ci.draw_line(c + Vector2(r * u, -r * 0.3).rotated(a), c + Vector2(r * u, r * 0.3).rotated(a), Color("#6e4a2f"), 4.0)
			# Oars.
			for s: float in [-1.0, 1.0]:
				ci.draw_line(c + Vector2(-r * 0.1, s * r * 0.28).rotated(a), c + Vector2(-r * 0.55, s * r * 0.9).rotated(a), Color("#c9a46a"), 3.0)
		"gull":
			var w := r
			var pts := _rot([Vector2(-w, -w * 0.35), Vector2(-w * 0.45, -w * 0.1), Vector2(0, 0), Vector2(w * 0.45, -w * 0.1), Vector2(w, -w * 0.35)], c, a * 0.2)
			ci.draw_polyline(_shift(pts, Vector2(8, 12)), Color(0, 0, 0, 0.18), 2.5, true)
			ci.draw_polyline(pts, Color("#f4f6f8"), 3.0, true)
		"lamp":
			_glow(ci, c, 14.0, Color("#ffd98a"))
			ci.draw_circle(c + Vector2(3, 4), 7.0, SHADOW)
			ci.draw_circle(c, 7.0, Color("#2b2f36"))
			ci.draw_circle(c, 4.5, Color("#ffe7a8"))
		# --- Neon ---
		"cabinet":
			var body := _rot([Vector2(-r, -r * 0.7), Vector2(r, -r * 0.7), Vector2(r, r * 0.7), Vector2(-r, r * 0.7)], c, a)
			ci.draw_colored_polygon(_shift(body, Vector2(5, 7)), Color(0, 0, 0, 0.45))
			ci.draw_colored_polygon(body, Color("#1b1430"))
			var hue: Color = [Color("#ff5fd2"), Color("#2de2c8"), Color("#ffd166"), Color("#7aa2ff")][seed_i % 4]
			ci.draw_polyline(_closed(body), Color(hue, 0.9), 2.0, true)
			var scr := _rot([Vector2(-r * 0.7, -r * 0.45), Vector2(r * 0.2, -r * 0.45), Vector2(r * 0.2, r * 0.45), Vector2(-r * 0.7, r * 0.45)], c, a)
			ci.draw_colored_polygon(scr, Color(hue, 0.55))
			ci.draw_polyline(_closed(scr), hue.lightened(0.4), 1.5, true)
			ci.draw_circle(c + Vector2(r * 0.55, -r * 0.2).rotated(a), 3.5, Color("#ff4d6d"))
			ci.draw_circle(c + Vector2(r * 0.55, r * 0.25).rotated(a), 2.5, Color("#ffd166"))
		"sign":
			var hue2: Color = [Color("#ff5fd2"), Color("#2de2c8"), Color("#ffd166")][seed_i % 3]
			var pts := PackedVector2Array()
			match seed_i % 3:
				0:  # a lightning bolt
					pts = _rot([Vector2(-r * 0.2, -r), Vector2(r * 0.35, -r * 0.1), Vector2(-r * 0.05, -r * 0.05), Vector2(r * 0.25, r), Vector2(-r * 0.4, 0.0), Vector2(0.0, 0.0), Vector2(-r * 0.2, -r)], c, a * 0.3)
				1:  # a ring
					pts = _closed(_ring(28, c, r * 0.8))
				_:  # a zigzag
					pts = _rot([Vector2(-r, 0), Vector2(-r * 0.5, -r * 0.5), Vector2(0, 0), Vector2(r * 0.5, -r * 0.5), Vector2(r, 0)], c, a)
			ci.draw_polyline(pts, Color(hue2, 0.16), 12.0, true)
			ci.draw_polyline(pts, Color(hue2, 0.35), 6.0, true)
			ci.draw_polyline(pts, hue2.lightened(0.5), 2.5, true)
		"star":
			var hue3: Color = [Color("#ffd166"), Color("#ff5fd2"), Color("#2de2c8")][seed_i % 3]
			var st: Array = []
			for i in range(10):
				st.append(Vector2.RIGHT.rotated(TAU * i / 10.0 - PI * 0.5) * (r if i % 2 == 0 else r * 0.45))
			var sp := _closed(_rot(st, c, a * 0.2))
			ci.draw_polyline(sp, Color(hue3, 0.2), 8.0, true)
			ci.draw_polyline(sp, hue3.lightened(0.4), 2.0, true)
		"dots":
			for k in range(7):
				var q := c + Vector2.RIGHT.rotated(a + k * TAU / 7.0) * r
				_glow(ci, q, 3.0, Color("#2de2c8"), 1.3)
				ci.draw_circle(q, 2.5, Color("#b9fff4"))
		"post":
			_glow(ci, c, 12.0, Color("#ff5fd2"), 1.4)
			ci.draw_circle(c, 6.0, Color("#1b1430"))
			ci.draw_circle(c, 3.5, Color("#ffc2f0"))
		# --- Dunes ---
		"saguaro":
			ci.draw_circle(c + Vector2(r * 0.3, r * 0.45), r * 0.6, Color(0, 0, 0, 0.14))
			for k in range(2):
				var arm := c + Vector2.RIGHT.rotated(a + k * PI) * r * 0.95
				ci.draw_line(c, arm, Color("#3f7a3a"), r * 0.7)
				ci.draw_circle(arm, r * 0.4, Color("#4f9147"))
				ci.draw_circle(arm, r * 0.18, Color("#6fb062"))
			ci.draw_circle(c, r * 0.62, Color("#3f7a3a"))
			for k in range(8):
				var t := TAU * k / 8.0
				ci.draw_line(c + Vector2(cos(t), sin(t)) * r * 0.15, c + Vector2(cos(t), sin(t)) * r * 0.58, Color("#2f5f2b"), 1.5)
			ci.draw_circle(c, r * 0.16, Color("#6fb062"))
		"barrel":
			ci.draw_circle(c + Vector2(3, 5), r, SHADOW)
			ci.draw_circle(c, r, Color("#4f9147"))
			for k in range(10):
				var t := TAU * k / 10.0
				ci.draw_line(c + Vector2(cos(t), sin(t)) * r * 0.25, c + Vector2(cos(t), sin(t)) * r * 0.95, Color("#3a7034"), 1.5)
			ci.draw_circle(c, r * 0.32, Color("#ff7aa8"))
			ci.draw_circle(c, r * 0.14, Color("#ffd166"))
		"palm":
			ci.draw_circle(c + Vector2(r * 0.25, r * 0.35), r * 0.45, Color(0, 0, 0, 0.12))
			for k in range(7):
				var t := a + TAU * k / 7.0
				var tip := c + Vector2(cos(t), sin(t)) * r
				var sidev := Vector2(-sin(t), cos(t)) * r * 0.16
				var mid := c + Vector2(cos(t), sin(t)) * r * 0.5
				ci.draw_colored_polygon(PackedVector2Array([c, mid + sidev, tip, mid - sidev]), Color("#3f8f3a") if k % 2 == 0 else Color("#4fa548"))
				ci.draw_line(c, tip, Color("#2f6f2b"), 1.5)
			ci.draw_circle(c, r * 0.14, Color("#8a6a3f"))
		"pot":
			ci.draw_circle(c + Vector2(3, 5), r, SHADOW)
			ci.draw_circle(c, r, Color("#b8643a"))
			ci.draw_circle(c, r * 0.78, Color("#94502e"))
			ci.draw_circle(c, r * 0.66, Color("#5a3a22"))
			for k in range(5):
				var t := a + TAU * k / 5.0
				ci.draw_line(c, c + Vector2(cos(t), sin(t)) * r * 0.9, Color("#4f9147"), 3.0)
			ci.draw_circle(c, r * 0.22, Color("#ff7aa8"))
		"rock":
			var rp := _ring(9, c, r, a, 0.35, seed_i % 97)
			ci.draw_colored_polygon(_shift(rp, Vector2(4, 6)), SHADOW)
			ci.draw_colored_polygon(rp, Color("#b08a63"))
			ci.draw_colored_polygon(_ring(9, c - Vector2(r, r) * 0.15, r * 0.6, a, 0.3, seed_i % 97), Color("#c9a37a"))
		# --- Frost ---
		"pine":
			ci.draw_circle(c + Vector2(r * 0.25, r * 0.35), r * 0.8, Color(0.15, 0.2, 0.35, 0.18))
			for tier in range(3):
				var tr := r * (1.0 - tier * 0.28)
				var pts: Array = []
				var n := 9
				for i in range(n * 2):
					pts.append(Vector2.RIGHT.rotated(a + TAU * i / (n * 2)) * (tr if i % 2 == 0 else tr * 0.7))
				var poly := _rot(pts, c, tier * 0.3)
				ci.draw_colored_polygon(poly, Color("#1f5a45").lightened(tier * 0.08))
				# Snow on the tips.
				for i in range(0, n * 2, 2):
					if (int(i / 2.0) + tier) % 2 == 0:
						var tip := c + (pts[i] as Vector2).rotated(tier * 0.3) * 0.88
						ci.draw_circle(tip, tr * 0.12, Color("#f4f8fc"))
			ci.draw_circle(c, r * 0.14, Color("#f4f8fc"))
		"snowman":
			ci.draw_circle(c + Vector2(6, 8), r, Color(0.15, 0.2, 0.35, 0.22))
			ci.draw_circle(c, r, Color("#e9f0f7"))
			ci.draw_circle(c + Vector2(1, 1), r * 0.72, Color("#f7fbff"))
			var face := Vector2.RIGHT.rotated(a)
			ci.draw_arc(c, r * 0.58, a + 1.2, a + 2.6, 10, Color("#e2443a"), 5.0, true)  # scarf
			ci.draw_circle(c, r * 0.5, Color("#ffffff"))
			ci.draw_colored_polygon(PackedVector2Array([c + face.rotated(PI * 0.5) * 3.0, c + face * r * 0.95, c - face.rotated(PI * 0.5) * 3.0]), Color("#ff8c2e"))
			for s: float in [-1.0, 1.0]:
				ci.draw_circle(c + face * r * 0.2 + face.rotated(PI * 0.5) * s * r * 0.22, 1.8, Color("#22252b"))
			# Stick arms.
			for s: float in [-1.0, 1.0]:
				var side := face.rotated(PI * 0.5 * s)
				ci.draw_line(c + side * r * 0.9, c + side * r * 1.6 + face * r * 0.3, Color("#6e4a2f"), 2.0)
		"drift":
			var dp := _ring(12, c, r, a, 0.25, seed_i % 53)
			ci.draw_colored_polygon(_shift(dp, Vector2(4, 6)), Color(0.35, 0.45, 0.6, 0.25))
			ci.draw_colored_polygon(dp, Color("#eef4fa"))
			ci.draw_colored_polygon(_ring(10, c - Vector2(r, r) * 0.18, r * 0.55, a, 0.2, seed_i % 53), Color("#ffffff"))
		"ice":
			var ip := _ring(6, c, r, a, 0.3, seed_i % 41)
			ci.draw_colored_polygon(_shift(ip, Vector2(3, 5)), Color(0.2, 0.3, 0.5, 0.25))
			ci.draw_colored_polygon(ip, Color("#a9d4f0"))
			ci.draw_polyline(_closed(ip), Color("#e8f6ff"), 1.5, true)
			ci.draw_line(c - Vector2(r, 0).rotated(a) * 0.5, c + Vector2(r, 0).rotated(a + 0.5) * 0.6, Color(1, 1, 1, 0.7), 1.5)
		"lantern":
			_glow(ci, c, 13.0, Color("#ffcf7a"))
			ci.draw_circle(c + Vector2(3, 4), 7.0, SHADOW)
			ci.draw_circle(c, 7.0, Color("#3a3f4a"))
			ci.draw_circle(c, 4.5, Color("#ffd98a"))
			ci.draw_arc(c, 7.5, PI * 1.1, PI * 1.9, 8, Color("#ffffff"), 3.0, true)  # snow on its cap
		# --- Ruins ---
		"pillar":
			var base := _rot([Vector2(-r * 1.15, -r * 1.15), Vector2(r * 1.15, -r * 1.15), Vector2(r * 1.15, r * 1.15), Vector2(-r * 1.15, r * 1.15)], c, a * 0.1)
			ci.draw_colored_polygon(_shift(base, Vector2(r * 0.5, r * 0.7)), Color(0, 0, 0, 0.3))
			ci.draw_colored_polygon(base, Color("#8a7448"))
			ci.draw_polyline(_closed(base), Color("#6e5c38"), 2.0, true)
			ci.draw_circle(c, r, Color("#9a8455"))
			ci.draw_circle(c, r * 0.9, Color("#cdb47e"))
			for k in range(12):
				var t := TAU * k / 12.0
				ci.draw_line(c + Vector2(cos(t), sin(t)) * r * 0.72, c + Vector2(cos(t), sin(t)) * r * 0.9, Color("#9a8455"), 2.0)
			ci.draw_circle(c, r * 0.62, Color("#dcc48a"))
			# The broken top: a bite out of it.
			var bite := _ring(8, c + Vector2.RIGHT.rotated(a) * r * 0.55, r * 0.55, a, 0.4, seed_i % 31)
			for q in Geometry2D.intersect_polygons(bite, _ring(16, c, r * 0.9)):
				ci.draw_colored_polygon(q, Color("#8a7448"))
			# Moss.
			ci.draw_circle(c + Vector2.RIGHT.rotated(a + 2.4) * r * 0.55, r * 0.32, Color("#4f8a3a"))
			ci.draw_circle(c + Vector2.RIGHT.rotated(a + 2.0) * r * 0.7, r * 0.2, Color("#62a046"))
		"column":
			var half := r
			var wd := 13.0
			var body := _rot([Vector2(-half, -wd), Vector2(half, -wd), Vector2(half, wd), Vector2(-half, wd)], c, a)
			ci.draw_colored_polygon(_shift(body, Vector2(6, 9)), Color(0, 0, 0, 0.3))
			ci.draw_colored_polygon(body, Color("#cdb47e"))
			ci.draw_line(c + Vector2(-half, -wd * 0.3).rotated(a), c + Vector2(half, -wd * 0.3).rotated(a), Color("#e4cf9c"), 5.0)
			ci.draw_line(c + Vector2(-half, wd * 0.7).rotated(a), c + Vector2(half, wd * 0.7).rotated(a), Color("#9a8455"), 3.0)
			var segs := 3 + seed_i % 2
			for k in range(1, segs):
				var u := -half + 2.0 * half * k / segs
				ci.draw_line(c + Vector2(u, -wd).rotated(a), c + Vector2(u, wd).rotated(a), Color("#8a7448"), 2.5)
			ci.draw_circle(c + Vector2(half, 0).rotated(a), wd, Color("#b9a06c"))
			ci.draw_circle(c + Vector2(half, 0).rotated(a), wd * 0.55, Color("#9a8455"))
			ci.draw_circle(c + Vector2(-half * 0.3, wd * 0.5).rotated(a), 6.0, Color("#4f8a3a"))
		"idol":
			var sq := _rot([Vector2(-r, -r), Vector2(r, -r), Vector2(r, r), Vector2(-r, r)], c, a * 0.15)
			ci.draw_colored_polygon(_shift(sq, Vector2(7, 9)), Color(0, 0, 0, 0.3))
			ci.draw_colored_polygon(sq, Color("#8a8170"))
			var top := _rot([Vector2(-r * 0.85, -r * 0.85), Vector2(r * 0.85, -r * 0.85), Vector2(r * 0.85, r * 0.85), Vector2(-r * 0.85, r * 0.85)], c, a * 0.15)
			ci.draw_colored_polygon(top, Color("#a89c84"))
			var rot := a * 0.15
			# A carved face: brow, eyes, a wide mouth.
			ci.draw_line(c + Vector2(-r * 0.6, -r * 0.4).rotated(rot), c + Vector2(r * 0.6, -r * 0.4).rotated(rot), Color("#5d564a"), 3.0)
			for s: float in [-1.0, 1.0]:
				var eye := _rot([Vector2(-r * 0.18, -r * 0.1), Vector2(r * 0.18, -r * 0.1), Vector2(r * 0.18, r * 0.1), Vector2(-r * 0.18, r * 0.1)], c + Vector2(s * r * 0.35, -r * 0.12).rotated(rot), rot)
				ci.draw_colored_polygon(eye, Color("#2a2620"))
			ci.draw_line(c + Vector2(-r * 0.45, r * 0.42).rotated(rot), c + Vector2(r * 0.45, r * 0.42).rotated(rot), Color("#2a2620"), 4.0)
			for k in range(4):
				var u := -r * 0.3 + r * 0.2 * k
				ci.draw_line(c + Vector2(u, r * 0.32).rotated(rot), c + Vector2(u, r * 0.52).rotated(rot), Color("#a89c84"), 2.0)
			ci.draw_circle(c + Vector2(r * 0.7, -r * 0.7).rotated(rot), r * 0.3, Color("#4f8a3a"))
			ci.draw_circle(c + Vector2(r * 0.45, -r * 0.85).rotated(rot), r * 0.18, Color("#62a046"))
		"fern":
			ci.draw_circle(c + Vector2(4, 6), r * 0.6, Color(0, 0, 0, 0.18))
			var fronds := 6 + seed_i % 3
			for k in range(fronds):
				var t := a + TAU * k / fronds
				var d := Vector2(cos(t), sin(t))
				var sd := Vector2(-d.y, d.x)
				var tip := c + d * r + sd * r * 0.15
				ci.draw_line(c, tip, Color("#2f6f2b"), 2.0, true)
				for j in range(1, 5):
					var q := c.lerp(tip, j / 5.0)
					var leaf := r * 0.28 * (1.0 - j / 6.0)
					ci.draw_line(q, q + (sd + d * 0.6).normalized() * leaf, Color("#4fa548"), 2.5, true)
					ci.draw_line(q, q + (-sd + d * 0.6).normalized() * leaf, Color("#5fb556"), 2.5, true)
		"lily":
			ci.draw_arc(c, r + 4.0, 0.0, TAU, 18, Color(1, 1, 1, 0.08), 1.5, true)
			var pad := PackedVector2Array([c])
			for i in range(15):
				pad.append(c + Vector2.RIGHT.rotated(a + 0.5 + (TAU - 0.5) * i / 14.0) * r)
			ci.draw_colored_polygon(pad, Color("#3f8f3a"))
			ci.draw_line(c, c + Vector2.RIGHT.rotated(a + PI) * r * 0.7, Color("#2f6f2b"), 1.5)
			if seed_i % 3 == 0:
				for k in range(5):
					ci.draw_circle(c + Vector2.RIGHT.rotated(a + TAU * k / 5.0) * r * 0.28, r * 0.24, Color("#ff9ac8"))
				ci.draw_circle(c, r * 0.16, Color("#ffd166"))
		"rubble":
			for k in range(3):
				var q := c + Vector2.RIGHT.rotated(a + k * 2.1) * r * 0.55
				var s := r * (0.42 - k * 0.08)
				var blk := _rot([Vector2(-s, -s), Vector2(s, -s), Vector2(s, s), Vector2(-s, s)], q, a + k)
				ci.draw_colored_polygon(_shift(blk, Vector2(4, 6)), Color(0, 0, 0, 0.28))
				ci.draw_colored_polygon(blk, Color("#b9a06c") if k != 1 else Color("#8a8170"))
				ci.draw_polyline(_closed(blk), Color("#8a7448"), 1.5, true)
		"torch":
			_glow(ci, c, 15.0, Color("#ff9a3a"), 1.3)
			ci.draw_circle(c + Vector2(3, 4), 8.0, SHADOW)
			ci.draw_circle(c, 8.0, Color("#5d564a"))
			ci.draw_circle(c, 5.5, Color("#ff7a2e"))
			ci.draw_circle(c - Vector2(0.5, 1), 3.0, Color("#ffe08a"))

## A drape over the rail: [where on the outline, outward, along, seed].
static func draw_drape(ci: CanvasItem, d: Array, theme: String) -> void:
	var at: Vector2 = d[0]
	var outn: Vector2 = d[1]
	var along: Vector2 = d[2]
	var sd: int = d[3]
	if theme == "frost":
		# A lump of snow on the rail.
		var w := 10.0 + (sd % 7) * 2.0
		ci.draw_colored_polygon(_rot([Vector2(-w, 2), Vector2(-w * 0.6, -4), Vector2(0, -6), Vector2(w * 0.6, -4), Vector2(w, 2), Vector2(0, 5)], at + outn * 4.0, along.angle()), Color("#ffffff"))
		return
	# A vine: from the deck's outer edge over the rail, leaves along it.
	var ln := 26.0 + (sd % 13)
	var bend := ((sd % 5) - 2) * 4.0
	var p0 := at + outn * (DECK_W + 4.0) + along * bend
	var p1 := at + outn * 14.0 - along * bend * 0.5
	var p2 := at - outn * 2.0 + along * bend
	var pts := PackedVector2Array()
	for i in range(9):
		var t := i / 8.0
		pts.append(p0.lerp(p1, t).lerp(p1.lerp(p2, t), t))
	ci.draw_polyline(pts, Color("#2f6f2b"), 3.0, true)
	for i in range(1, 9, 2):
		var q := pts[i]
		var sgn := 1.0 if i % 4 == 1 else -1.0
		var tip := q + along * sgn * 8.0 + outn * 2.0
		ci.draw_colored_polygon(PackedVector2Array([q, q.lerp(tip, 0.5) + outn * 3.0, tip, q.lerp(tip, 0.5) - outn * 3.0]), Color("#4fa548") if i % 3 else Color("#62b552"))
	if ln > 34.0:
		ci.draw_circle(p2, 3.0, Color("#ff9ac8"))

## The deck's pattern, per theme (the pier keeps its planks).
static func draw_deck(ci: CanvasItem, deck: Array, bounds: Rect2, theme: String, line: Color, sd: int) -> void:
	var b := bounds.grow(DECK_W + 2.0)
	match theme:
		"ruins":
			# Flagstones: rows of stones, joints staggered.
			var rng := RandomNumberGenerator.new()
			rng.seed = sd
			var y := b.position.y
			while y < b.end.y:
				_clip_line(ci, deck, Vector2(b.position.x, y), Vector2(b.end.x, y), line, 2.0)
				var x := b.position.x + rng.randf_range(0.0, 30.0)
				while x < b.end.x:
					_clip_line(ci, deck, Vector2(x, y), Vector2(x, y + 22.0), line, 2.0)
					x += rng.randf_range(26.0, 46.0)
				y += 22.0
			# Moss on the stones.
			for p: PackedVector2Array in deck:
				for i in range(0, p.size(), 7):
					if rng.randf() < 0.45:
						ci.draw_circle(p[i], rng.randf_range(5.0, 11.0), Color("#3f7a34", 0.75))
						ci.draw_circle(p[i] + Vector2(4, -3), rng.randf_range(3.0, 6.0), Color("#55923f", 0.8))
		"dunes":
			var y2 := b.position.y
			while y2 < b.end.y:
				_clip_line(ci, deck, Vector2(b.position.x, y2), Vector2(b.end.x, y2), line, 2.0)
				y2 += 24.0
			var x2 := b.position.x
			while x2 < b.end.x:
				_clip_line(ci, deck, Vector2(x2, b.position.y), Vector2(x2, b.end.y), line, 2.0)
				x2 += 24.0
		"neon":
			var y3 := b.position.y
			while y3 < b.end.y:
				_clip_line(ci, deck, Vector2(b.position.x, y3), Vector2(b.end.x, y3), Color("#2de2c8", 0.22), 1.5)
				y3 += 30.0
			var x3 := b.position.x
			while x3 < b.end.x:
				_clip_line(ci, deck, Vector2(x3, b.position.y), Vector2(x3, b.end.y), Color("#2de2c8", 0.22), 1.5)
				x3 += 30.0
		"frost":
			# A snowbank: soft blue hollows, a few glints.
			var rng2 := RandomNumberGenerator.new()
			rng2.seed = sd
			for p: PackedVector2Array in deck:
				for i in range(0, p.size(), 3):
					ci.draw_circle(p[i], rng2.randf_range(6.0, 12.0), Color("#c3d2dd", 0.6))
				for i in range(0, p.size(), 2):
					ci.draw_circle(p[i] + Vector2(rng2.randf_range(-6, 6), rng2.randf_range(-6, 6)), 1.3, Color(1, 1, 1, 0.9))
		_:
			var y4 := b.position.y
			while y4 < b.end.y:
				_clip_line(ci, deck, Vector2(b.position.x, y4), Vector2(b.end.x, y4), line, 2.0)
				y4 += 16.0

static func _clip_line(ci: CanvasItem, polys: Array, a: Vector2, b: Vector2, col: Color, w: float) -> void:
	var seg := PackedVector2Array([a, b])
	for p: PackedVector2Array in polys:
		for q in Geometry2D.intersect_polyline_with_polygon(seg, p):
			ci.draw_polyline(q, col, w)

## A block in the hole, dressed by theme (it still is the same block).
static func draw_block(ci: CanvasItem, bl: PackedVector2Array, theme: String, base: Color) -> void:
	var box := Rect2(bl[0], Vector2.ZERO)
	for q in bl:
		box = box.expand(q)
	match theme:
		"ruins":
			ci.draw_colored_polygon(bl, Color("#a89c84"))
			var y := box.position.y + 20.0
			while y < box.end.y:
				_clip_line(ci, [bl], Vector2(box.position.x, y), Vector2(box.end.x, y), Color("#7d7362"), 2.0)
				y += 20.0
			var row := 0
			y = box.position.y
			while y < box.end.y:
				var x := box.position.x + (17.0 if row % 2 else 0.0) + 34.0
				while x < box.end.x:
					_clip_line(ci, [bl], Vector2(x, y), Vector2(x, minf(y + 20.0, box.end.y)), Color("#7d7362"), 2.0)
					x += 34.0
				y += 20.0
				row += 1
			ci.draw_polyline(_closed(bl), Color("#5d564a"), 2.5, true)
			ci.draw_circle(box.position + Vector2(6, 6), 9.0, Color("#4f8a3a"))
			ci.draw_circle(box.position + Vector2(16, 4), 6.0, Color("#62a046"))
			if box.size.x > 70.0 and box.size.y > 40.0:
				var c := box.get_center()
				ci.draw_arc(c, 11.0, 0.0, TAU, 20, Color("#5d564a"), 2.5, true)
				ci.draw_circle(c, 3.0, Color("#5d564a"))
		"dunes":
			ci.draw_colored_polygon(bl, Color("#c9774a"))
			var y2 := box.position.y + 14.0
			var row2 := 0
			while y2 < box.end.y:
				_clip_line(ci, [bl], Vector2(box.position.x, y2), Vector2(box.end.x, y2), Color("#a0522d"), 2.0)
				y2 += 14.0
			y2 = box.position.y
			while y2 < box.end.y:
				var x2 := box.position.x + (14.0 if row2 % 2 else 0.0) + 28.0
				while x2 < box.end.x:
					_clip_line(ci, [bl], Vector2(x2, y2), Vector2(x2, minf(y2 + 14.0, box.end.y)), Color("#a0522d"), 2.0)
					x2 += 28.0
				y2 += 14.0
				row2 += 1
			ci.draw_polyline(_closed(bl), Color("#7a3d22"), 2.5, true)
		"frost":
			ci.draw_colored_polygon(bl, Color("#bfe0f5"))
			for q in Geometry2D.offset_polygon(bl, -5.0):
				ci.draw_colored_polygon(q, Color("#d8eefb"))
			ci.draw_line(box.position + Vector2(8, 8), box.position + Vector2(minf(40.0, box.size.x - 8), 8), Color(1, 1, 1, 0.9), 3.0)
			ci.draw_line(box.get_center() - Vector2(12, 6), box.get_center() + Vector2(10, 8), Color("#8fbfe0"), 1.5)
			ci.draw_line(box.get_center() + Vector2(10, 8), box.get_center() + Vector2(22, 2), Color("#8fbfe0"), 1.5)
			ci.draw_polyline(_closed(bl), Color("#7da9c9"), 2.5, true)
		"neon":
			ci.draw_colored_polygon(bl, Color("#1b1430"))
			ci.draw_polyline(_closed(bl), Color("#ff5fd2", 0.25), 10.0, true)
			ci.draw_polyline(_closed(bl), Color("#ffc2f0"), 2.5, true)
		_:
			# A crate: planks and a cross brace.
			ci.draw_colored_polygon(bl, base)
			var y5 := box.position.y + 12.0
			while y5 < box.end.y:
				_clip_line(ci, [bl], Vector2(box.position.x, y5), Vector2(box.end.x, y5), base.darkened(0.22), 1.5)
				y5 += 12.0
			if box.size.x < box.size.y * 3.0 and box.size.y < box.size.x * 3.0:
				_clip_line(ci, [bl], box.position, box.end, base.darkened(0.3), 4.0)
				_clip_line(ci, [bl], Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y), base.darkened(0.3), 4.0)
			ci.draw_polyline(_closed(bl), base.darkened(0.35), 2.5, true)

## A few touches on the felt itself: fallen leaves in the ruins, frost at
## the corners of the hollow, blown sand in the dunes.
static func draw_felt(ci: CanvasItem, h: GolfHole, theme: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(h.id) ^ 0xfe17
	match theme:
		"ruins":
			for g: PackedVector2Array in h.green:
				var box := GolfHole._box(g)
				for i in range(int(box.get_area() / 9000.0)):
					var p := box.position + Vector2(rng.randf(), rng.randf()) * box.size
					if not Geometry2D.is_point_in_polygon(p, g) or h.in_water(p):
						continue
					var d := Vector2.RIGHT.rotated(rng.randf() * TAU)
					var sd := Vector2(-d.y, d.x)
					ci.draw_colored_polygon(PackedVector2Array([p - d * 4.0, p + sd * 2.0, p + d * 4.0, p - sd * 2.0]), Color("#a8c75a", 0.55) if i % 3 else Color("#d9a24a", 0.5))
		"frost":
			for g: PackedVector2Array in h.green:
				for q in g:
					for k in range(3):
						ci.draw_circle(q + Vector2(rng.randf_range(-14, 14), rng.randf_range(-14, 14)), rng.randf_range(8.0, 16.0), Color(1, 1, 1, 0.08))
		"dunes":
			for g: PackedVector2Array in h.green:
				for q in g:
					ci.draw_circle(q, 18.0, Color("#f0c987", 0.12))

## The backdrop under the hole, in screen space, by theme.
static func draw_backdrop(ci: CanvasItem, sz: Vector2, t: float, theme: String, bay: Color) -> void:
	ci.draw_rect(Rect2(Vector2.ZERO, sz), bay)
	match theme:
		"neon":
			var step := 48.0
			var off := fmod(t * 8.0, step)
			var x := -step + off
			while x < sz.x + step:
				ci.draw_line(Vector2(x, 0), Vector2(x, sz.y), Color("#ff5fd2", 0.06), 2.0)
				x += step
			var y := -step + off
			while y < sz.y + step:
				ci.draw_line(Vector2(0, y), Vector2(sz.x, y), Color("#2de2c8", 0.05), 2.0)
				y += step
			for i in range(40):
				var p := Vector2(fmod(i * 197.3, sz.x), fmod(i * 131.7, sz.y))
				var tw := 0.5 + 0.5 * sin(t * 2.0 + i)
				ci.draw_circle(p, 1.5, Color(1, 1, 1, 0.25 * tw))
		"dunes":
			for i in range(22):
				var y2 := sz.y * (i + 0.5) / 22.0
				var pts := PackedVector2Array()
				for k in range(41):
					var x2 := sz.x * k / 40.0
					pts.append(Vector2(x2, y2 + sin(x2 * 0.008 + i * 0.9) * 9.0 + sin(x2 * 0.021 + t * 0.15 + i) * 2.0))
				ci.draw_polyline(pts, Color(0.45, 0.25, 0.1, 0.08), 3.0, true)
				ci.draw_polyline(_shift(pts, Vector2(0, -3)), Color(1, 0.95, 0.85, 0.07), 2.0, true)
		"frost":
			for i in range(14):
				var y3 := sz.y * (i + 0.5) / 14.0
				var pts2 := PackedVector2Array()
				for k in range(41):
					var x3 := sz.x * k / 40.0
					pts2.append(Vector2(x3, y3 + sin(x3 * 0.006 + i * 1.7) * 14.0))
				ci.draw_polyline(pts2, Color(0.55, 0.68, 0.8, 0.18), 6.0, true)
			# Falling snow.
			for i in range(70):
				var x4 := fmod(i * 173.1 + sin(t * 0.5 + i) * 20.0, sz.x)
				var y4 := fmod(i * 97.3 + t * (18.0 + (i % 5) * 6.0), sz.y)
				ci.draw_circle(Vector2(x4, y4), 1.5 + (i % 3) * 0.7, Color(1, 1, 1, 0.7))
		"ruins":
			for i in range(16):
				var y5 := sz.y * (i + 0.5) / 16.0
				var pts3 := PackedVector2Array()
				for k in range(41):
					var x5 := sz.x * k / 40.0
					pts3.append(Vector2(x5, y5 + sin(x5 * 0.01 + t * 0.4 + i * 1.1) * 4.0))
				ci.draw_polyline(pts3, Color(0.6, 1.0, 0.7, 0.035), 2.0, true)
			# Leaves drifting on the pool.
			for i in range(18):
				var p2 := Vector2(fmod(i * 211.7 + t * (4.0 + i % 3), sz.x), fmod(i * 157.9 + sin(t * 0.3 + i) * 10.0, sz.y))
				var d := Vector2.RIGHT.rotated(i * 1.3 + t * 0.1)
				var sd2 := Vector2(-d.y, d.x)
				ci.draw_colored_polygon(PackedVector2Array([p2 - d * 6.0, p2 + sd2 * 3.0, p2 + d * 6.0, p2 - sd2 * 3.0]), Color("#6fa846", 0.5) if i % 3 else Color("#c9903a", 0.5))
		_:
			for i in range(18):
				var y6 := sz.y * (i + 0.5) / 18.0
				var pts4 := PackedVector2Array()
				for k in range(41):
					var x6 := sz.x * k / 40.0
					pts4.append(Vector2(x6, y6 + sin(x6 * 0.012 + t * 0.7 + i * 1.3) * 5.0))
				ci.draw_polyline(pts4, Color(1, 1, 1, 0.03), 2.0, true)
