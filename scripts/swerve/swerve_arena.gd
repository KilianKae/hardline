class_name SwerveArena
extends RefCounted
## One Swerveline arena: an outer shape (every one convex and symmetric
## through its middle), obstacles laid out with the same symmetry, a colour
## theme and the start spots. A round's arena is generated from a seed on
## the host (`generate`); clients rebuild it from its description
## (`describe` / `from_desc`), never from the seed, so they need none of the
## generator's random draws.
##
## Fair starts: every head starts on one ring round the middle, evenly
## spaced, all turned the same way along it (a pinwheel), so nobody faces a
## wall or a rival. `fairness()` measures each spot (the free run straight
## ahead, the room round it, the open floor near it) and the generator
## redraws the layout until every spot is within FAIR_SPREAD of the others.

enum Shape { RECT, ELLIPSE, STADIUM, HEX, OCTA }
enum Ob { DISC, BAR }

const SHAPE_NAMES := ["Box", "Oval", "Stadium", "Hex", "Octagon"]
## Obstacle layouts. "none" leaves the floor open.
const LAYOUTS := ["none", "pillar", "twin", "four", "bar", "twin_bars", "posts", "pinwheel"]
const LAYOUT_NAMES := {"none": "", "pillar": "Pillar", "twin": "Twin Pillars", "four": "Four Posts",
	"bar": "Long Bar", "twin_bars": "Twin Bars", "posts": "Post Ring", "pinwheel": "Pinwheel"}
## Colour themes: [name, floor, grid lines, wall glow].
const THEMES := [
	["Midnight", Color("#070a16"), Color("#16204a"), Color("#4a7dff")],
	["Ultraviolet", Color("#0c0617"), Color("#2a1450"), Color("#b05cff")],
	["Deep Sea", Color("#03111a"), Color("#0b3344"), Color("#2fd6ff")],
	["Ember", Color("#140806"), Color("#3a1810"), Color("#ff7a3a")],
	["Synth Dusk", Color("#120716"), Color("#3a1240"), Color("#ff4fb0")],
	["Toxic", Color("#061208"), Color("#14361c"), Color("#7cff5a")],
]
## Arena size (world units) by player count.
const SIZES := {2: Vector2(700, 450), 3: Vector2(770, 495), 4: Vector2(840, 540), 5: Vector2(900, 580),
	6: Vector2(960, 615), 7: Vector2(1010, 650), 8: Vector2(1060, 680)}
const FAIR_TRIES := 40
## Every spot's measures within this fraction of the best one's.
const FAIR_SPREAD := 0.16
const SPAWN_RING := 0.56
## Every start has at least this much straight floor ahead (about 1.6 s at
## the start speed; headings aim for 200-300). Asking more measured worse
## for people: the bots used the extra open floor better than they did.
const AHEAD_MIN := 150.0
const AHEAD_CAP := 300.0

var shape := Shape.RECT
var layout := "none"
var size := Vector2(840, 540)
var corner := 40.0
var obstacles: Array = []   # [Ob, center:Vector2, a:float, b:float, angle:float]
var theme := 0
var spawns: Array = []      # [pos:Vector2, angle:float]
var name := ""
var seed_v := 0
var attempt := 0

func center() -> Vector2:
	return size * 0.5

## Outer shape test (world units, (0,0) top-left).
func inside(p: Vector2) -> bool:
	var c := size * 0.5
	var d := p - c
	var a := c.x
	var b := c.y
	match shape:
		Shape.RECT:
			var q := Vector2(absf(d.x), absf(d.y)) - (c - Vector2(corner, corner))
			if q.x <= 0.0 or q.y <= 0.0:
				return absf(d.x) <= a and absf(d.y) <= b
			return q.length() <= corner
		Shape.ELLIPSE:
			return (d.x * d.x) / (a * a) + (d.y * d.y) / (b * b) <= 1.0
		Shape.STADIUM:
			var half := a - b
			var x := maxf(0.0, absf(d.x) - half)
			return x * x + d.y * d.y <= b * b
		Shape.HEX:
			# Flat top and bottom, points left and right.
			var ax := absf(d.x)
			var ay := absf(d.y)
			if ay > b:
				return false
			var cut := a - b * 0.62
			return ax <= cut + (b - ay) * (a - cut) / b
		Shape.OCTA:
			var ax := absf(d.x)
			var ay := absf(d.y)
			var ch := b * 0.42
			return ax <= a and ay <= b and ax + ay <= a + b - ch
	return false

## How far `p` is from the outer edge (positive inside), sampled: a cheap
## estimate used by the generator and the bots' scoring.
func edge_room(p: Vector2) -> float:
	var best := 1e9
	for k in range(16):
		var dir := Vector2.from_angle(k * TAU / 16.0)
		var lo := 0.0
		var hi := 900.0
		if not inside(p):
			return 0.0
		for _i in range(12):
			var mid := (lo + hi) * 0.5
			if inside(p + dir * mid):
				lo = mid
			else:
				hi = mid
		best = minf(best, lo)
	return best

## Inside an obstacle, grown by `pad`.
func in_obstacle(p: Vector2, pad := 0.0) -> bool:
	for o: Array in obstacles:
		if _ob_dist(o, p) <= pad:
			return true
	return false

## Signed distance from an obstacle's surface (negative inside).
static func _ob_dist(o: Array, p: Vector2) -> float:
	var c: Vector2 = o[1]
	match int(o[0]):
		Ob.DISC:
			return p.distance_to(c) - float(o[2])
		Ob.BAR:
			var dir := Vector2.from_angle(float(o[4]))
			var half := float(o[2])
			var t := clampf((p - c).dot(dir), -half, half)
			return p.distance_to(c + dir * t) - float(o[3])
	return 1e9

func solid(p: Vector2, pad := 0.0) -> bool:
	return not inside(p) or in_obstacle(p, pad)

## The outline as a closed polygon (drawing, previews).
func outline(points := 96) -> PackedVector2Array:
	var out := PackedVector2Array()
	var c := size * 0.5
	for k in range(points):
		var dir := Vector2.from_angle(k * TAU / points)
		var lo := 0.0
		var hi := size.length()
		for _i in range(18):
			var mid := (lo + hi) * 0.5
			if inside(c + dir * mid):
				lo = mid
			else:
				hi = mid
		out.append(c + dir * lo)
	return out

# --- Generation ----------------------------------------------------------------------------

static func size_for(n: int) -> Vector2:
	return SIZES[clampi(n, 2, 8)]

## A fresh arena for `n` heads from `seed`, redrawn until its starts are fair.
static func generate(seed: int, n: int, theme_hint := -1) -> SwerveArena:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var a := SwerveArena.new()
	a.seed_v = seed
	a.size = size_for(n)
	a.theme = theme_hint if theme_hint >= 0 else rng.randi() % THEMES.size()
	for attempt in range(FAIR_TRIES):
		a.attempt = attempt
		a.shape = (rng.randi() % Shape.size()) as Shape
		a.corner = rng.randf_range(30.0, 90.0)
		# Later attempts fall back to simpler floors.
		var pool: Array = LAYOUTS if attempt < FAIR_TRIES / 2 else ["none", "pillar", "twin"]
		a.layout = pool[rng.randi() % pool.size()] if rng.randf() > 0.18 else "none"
		a._lay_obstacles(rng, n)
		var turn := 1.0 if rng.randf() < 0.5 else -1.0
		a._place_spawns(n, rng.randf() * TAU, rng.randf_range(-0.45, 0.15), turn)
		if a.fair(n):
			break
		if attempt == FAIR_TRIES - 1:
			# Never fails: an open oval with even starts.
			a.shape = Shape.ELLIPSE
			a.layout = "none"
			a.obstacles = []
			for k in range(24):
				a._place_spawns(n, k * TAU / 24.0, -0.1, 1.0)
				if a.fair(n):
					break
	a.name = a._make_name()
	return a

func _make_name() -> String:
	var t: String = THEMES[theme][0]
	var l: String = LAYOUT_NAMES.get(layout, "")
	return "%s %s%s" % [t, SHAPE_NAMES[shape], "" if l == "" else " · " + l]

func _lay_obstacles(rng: RandomNumberGenerator, n: int) -> void:
	obstacles = []
	var c := size * 0.5
	var s := size.y
	var rot := rng.randf() * PI
	match layout:
		"pillar":
			obstacles.append([Ob.DISC, c, s * rng.randf_range(0.07, 0.11), 0.0, 0.0])
		"twin":
			var off := Vector2.from_angle(rot) * Vector2(size.x * 0.2, s * 0.16)
			var r := s * rng.randf_range(0.045, 0.07)
			obstacles.append([Ob.DISC, c + off, r, 0.0, 0.0])
			obstacles.append([Ob.DISC, c - off, r, 0.0, 0.0])
		"four":
			var r := s * rng.randf_range(0.035, 0.05)
			var ox := size.x * rng.randf_range(0.16, 0.24)
			var oy := s * rng.randf_range(0.15, 0.22)
			for sx: float in [-1.0, 1.0]:
				for sy: float in [-1.0, 1.0]:
					obstacles.append([Ob.DISC, c + Vector2(ox * sx, oy * sy), r, 0.0, 0.0])
		"bar":
			obstacles.append([Ob.BAR, c, size.x * rng.randf_range(0.12, 0.18), s * 0.022, rot])
		"twin_bars":
			var half := s * rng.randf_range(0.1, 0.14)
			var off := Vector2(0, s * rng.randf_range(0.13, 0.19)).rotated(rot)
			obstacles.append([Ob.BAR, c + off, half, s * 0.02, rot])
			obstacles.append([Ob.BAR, c - off, half, s * 0.02, rot])
		"posts":
			var k := 6 if n % 3 == 0 or n == 2 else (8 if n % 4 == 0 else n * 2 if n <= 4 else n)
			var rr := s * rng.randf_range(0.12, 0.18)
			for i in range(k):
				var dir := Vector2.from_angle(rot + i * TAU / k)
				obstacles.append([Ob.DISC, c + dir * Vector2(rr * size.x / s, rr), s * 0.022, 0.0, 0.0])
		"pinwheel":
			var arms := 4 if n % 2 == 0 else 3
			var half := s * 0.075
			for i in range(arms):
				var ang := rot + i * TAU / arms
				var dir := Vector2.from_angle(ang)
				obstacles.append([Ob.BAR, c + dir * s * 0.12, half, s * 0.018, ang + PI * 0.5])

## n spots spread evenly along the curve that keeps the same distance from
## the wall all the way round (the same room round every spot, whatever the
## shape), all heading the same way round (`turn` +1: anticlockwise) with
## `tilt` towards the middle; then each spot's tilt is tuned a little so
## its free run ahead matches the others'.
func _place_spawns(n: int, start: float, tilt: float, turn: float) -> void:
	spawns = []
	var keep := minf(size.x, size.y) * 0.5 * (1.0 - SPAWN_RING)
	var inner: PackedVector2Array = []
	var shrunk := Geometry2D.offset_polygon(outline(160), -keep)
	for poly: PackedVector2Array in shrunk:
		if poly.size() > inner.size():
			inner = poly
	if inner.size() < 8:
		return
	# Equal steps along the curve, from a point `start` (0..TAU) of the way round.
	var lens := PackedFloat32Array([0.0])
	for i in range(inner.size()):
		lens.append(lens[i] + inner[i].distance_to(inner[(i + 1) % inner.size()]))
	var total := lens[lens.size() - 1]
	var c := size * 0.5
	var base: Array = []
	for k in range(n):
		var at := fposmod(start / TAU * total + k * total / n, total)
		var i := lens.bsearch(at) - 1
		i = clampi(i, 0, inner.size() - 1)
		var a := inner[i]
		var b := inner[(i + 1) % inner.size()]
		var f := (at - lens[i]) / maxf(0.001, lens[i + 1] - lens[i])
		var p := a.lerp(b, f)
		# The polygon runs clockwise or anticlockwise: face the way `turn` asks.
		var tangent := (b - a).normalized()
		var inward := (c - p).normalized()
		if signf(tangent.cross(inward)) != signf(turn):
			tangent = -tangent
		base.append([p, tangent, inward])
	# Each spot's run ahead at a few tilts round `tilt`.
	var tilts := [0.0, -0.08, 0.08, -0.16, 0.16, -0.24, 0.24, -0.32, 0.32, -0.4, 0.4, 0.5, 0.6, 0.7]
	var runs: Array = []
	for b: Array in base:
		var row: Array = []
		for dt: float in tilts:
			row.append(_run_ahead(b[0], _tilted(b[1], b[2], tilt + dt)))
		runs.append(row)
	var firsts: Array = runs.map(func(r: Array) -> float: return float(r[0]))
	firsts.sort()
	var want := clampf(float(firsts[firsts.size() / 2]), 200.0, AHEAD_CAP)
	for k in range(n):
		var best := 0
		var best_cost := 1e9
		for j in range(tilts.size()):
			var cost := absf(float(runs[k][j]) - want) + absf(float(tilts[j])) * 120.0
			if cost < best_cost:
				best_cost = cost
				best = j
		var dir := _tilted(base[k][1], base[k][2], tilt + float(tilts[best]))
		spawns.append([base[k][0], dir.angle()])

static func _tilted(tangent: Vector2, inward: Vector2, tilt: float) -> Vector2:
	return (tangent + inward * tilt * 0.9).normalized()

## The straight run from p before a wall or obstacle, up to AHEAD_CAP (more
## than that is as good: nearly three seconds to pick a line).
func _run_ahead(p: Vector2, dir: Vector2) -> float:
	var ahead := 0.0
	while ahead < AHEAD_CAP and not solid(p + dir * ahead):
		ahead += 4.0
	return ahead

## Per spot: [free run ahead, room round it, open floor near it (0..1)].
func spot_measures(i: int) -> Array:
	return [_measure(i, 0), _measure(i, 1), _measure(i, 2)]

func _measure(i: int, k: int) -> float:
	var p: Vector2 = spawns[i][0]
	match k:
		0:
			return _run_ahead(p, Vector2.from_angle(float(spawns[i][1])))
		1:
			var room := 1e9
			for j in range(24):
				var d := Vector2.from_angle(j * TAU / 24.0)
				var r := 0.0
				while r < 200.0 and not solid(p + d * r):
					r += 4.0
				room = minf(room, r)
			return room
	var free := 0
	var total := 0
	for gx in range(-8, 9):
		for gy in range(-8, 9):
			var o := Vector2(gx, gy) * 18.0
			if o.length() > 150.0:
				continue
			total += 1
			if not solid(p + o):
				free += 1
	return float(free) / maxf(1.0, total)

## Every start is clear and none is much better than the others. Cheapest
## checks first: most rejected layouts never pay for the slow ones.
func fair(n: int) -> bool:
	if spawns.size() != n:
		return false
	# Two heads never start on each other's line within a second.
	for i in range(n):
		var p: Vector2 = spawns[i][0]
		var dir := Vector2.from_angle(float(spawns[i][1]))
		for j in range(n):
			if i == j:
				continue
			var rel: Vector2 = spawns[j][0] - p
			var along := rel.dot(dir)
			if along > 0.0 and along < 120.0 and absf(rel.cross(dir)) < 22.0:
				return false
	# The run ahead and the room round a spot decide the first seconds; the
	# open floor near it evens out quickly.
	for k in range(3):
		var lo := 1e9
		var hi := 0.0
		for i in range(n):
			var v := _measure(i, k)
			lo = minf(lo, v)
			hi = maxf(hi, v)
		if (k == 0 and lo < AHEAD_MIN) or (k == 1 and lo < 46.0):
			return false
		var spread := FAIR_SPREAD if k < 2 else 0.1
		if hi > 0.0 and (hi - lo) / hi > spread:
			return false
	return true

## The spread of each measure across the spots (tests): [ahead, room, free].
func spread() -> Array:
	var lo := [1e9, 1e9, 1e9]
	var hi := [0.0, 0.0, 0.0]
	for i in range(spawns.size()):
		var m := spot_measures(i)
		for k in range(3):
			lo[k] = minf(lo[k], float(m[k]))
			hi[k] = maxf(hi[k], float(m[k]))
	var out: Array = []
	for k in range(3):
		out.append((hi[k] - lo[k]) / maxf(0.001, hi[k]))
	return out

# --- On the wire -----------------------------------------------------------------------------

func describe() -> Dictionary:
	var sp: Array = []
	for s: Array in spawns:
		sp.append([s[0], s[1]])
	return {"shape": shape, "layout": layout, "size": size, "corner": corner, "obstacles": obstacles.duplicate(true),
		"theme": theme, "spawns": sp, "name": name, "seed": seed_v, "attempt": attempt}

static func from_desc(d: Dictionary) -> SwerveArena:
	var a := SwerveArena.new()
	a.shape = clampi(int(d.get("shape", 0)), 0, Shape.size() - 1) as Shape
	a.layout = str(d.get("layout", "none"))
	var sz: Variant = d.get("size", Vector2(840, 540))
	a.size = sz if sz is Vector2 else Vector2(840, 540)
	a.size = a.size.clamp(Vector2(300, 200), Vector2(1400, 900))
	a.corner = float(d.get("corner", 40.0))
	a.theme = clampi(int(d.get("theme", 0)), 0, THEMES.size() - 1)
	a.name = str(d.get("name", ""))
	a.seed_v = int(d.get("seed", 0))
	a.attempt = int(d.get("attempt", 0))
	a.obstacles = []
	for o: Variant in d.get("obstacles", []):
		if o is Array and (o as Array).size() == 5 and (o as Array)[1] is Vector2:
			a.obstacles.append([int(o[0]), o[1], float(o[2]), float(o[3]), float(o[4])])
	a.spawns = []
	for s: Variant in d.get("spawns", []):
		if s is Array and (s as Array).size() == 2 and (s as Array)[0] is Vector2:
			a.spawns.append([s[0], float(s[1])])
	return a

## Same layout as another (clients check the host's description round-trips).
func geometry_hash() -> String:
	return str(hash([shape, layout, size, snappedf(corner, 0.01), obstacles, spawns])).md5_text().left(8)
