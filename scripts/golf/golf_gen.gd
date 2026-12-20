class_name GolfGen
extends RefCounted
## Puttline's hole generator: from a seed it lays out a hole as the same
## dictionary the hand-made holes use (GolfCourses), so GolfHole.build,
## the view, the bots and the field read it unchanged.
##
## A hole is a route of straight legs (straight or a narrow alley, dogleg,
## zigzag, hairpin, a staircase, split lanes, an open green, a round bowl,
## a kidney of round pools, a funnel or trumpet, a diagonal run, or two pads
## joined by pipes),
## then set pieces in the legs' free stretches: pinwheels, sliding gates,
## post slaloms, bumpers, islands, bunkers, side ponds, a lagoon with a
## kicker and a dry plank, humps, ramps, sidehills, a pipe across a
## hairpin, water behind the cup, guards round the cup. The course's theme
## (a palette and a mix of pieces) changes what turns up.
##
## Everything here is a pure function of (seed, version): RandomNumberGenerator
## is PCG, so every machine builds the same hole. Par, the stroke limit and
## the clock come from GolfJudge, which plays the hole before anyone does,
## and reaches clients from the host.

## Bump when a change here makes a seed lay out a different hole.
const VERSION := 4  # 2: corner squares kept clear of set pieces; 3: stairs and bowl footprints, alleys, wider width ranges;
## 4: kidney (round pools) and funnel footprints, shorter compact par 2s, plain names by shape

## Where greens may go in the 1000 x 620 frame.
const FX0 := 50.0
const FX1 := 950.0
const FY0 := 50.0
const FY1 := 570.0

## Course themes: a palette for the view and a mix of pieces.
const THEMES := {
	"pier": {
		"name": "Sunset Pier", "blurb": "A boardwalk over the bay: water, kickers and sliding gates.",
		"felt": "#2f9e52", "felt_dark": "#237c40", "rail": "#f3ead8", "rail_edge": "#b6a88a",
		"deck": "#8b5e3c", "deck_line": "#6e4a2f", "sand": "#ead7a4", "lagoon": "#2aa3c8", "bay": "#0f4a5c",
		"block": "#c98b52",
		"mix": {"spinner": 3, "gates": 4, "slalom": 2, "bumpers": 2, "island": 2, "bunker": 2, "pond": 4,
			"lagoon": 4, "hump": 2, "ramp": 2, "sidehill": 2},
		"shapes": {"straight": 2, "dogleg": 3, "zigzag": 2, "hairpin": 2, "split": 2, "open": 1, "diagonal": 2, "pipes": 2, "stairs": 2, "bowl": 1, "kidney": 3, "funnel": 2},
		"corner_sand": 0.35, "water_back": 0.35,
	},
	"neon": {
		"name": "Neon Arcade", "blurb": "A blacklight hall: pinwheels, gates and bumpers everywhere.",
		"felt": "#2a5fd6", "felt_dark": "#1f48a8", "rail": "#ff5fd2", "rail_edge": "#a83a8b",
		"deck": "#2a1d47", "deck_line": "#3d2b66", "sand": "#ffd166", "lagoon": "#2de2c8", "bay": "#130d24",
		"block": "#7a4fd6",
		"mix": {"spinner": 5, "gates": 4, "slalom": 3, "bumpers": 5, "island": 2, "bunker": 1, "pond": 1,
			"lagoon": 1, "hump": 1, "ramp": 1, "sidehill": 1},
		"shapes": {"straight": 2, "dogleg": 3, "zigzag": 3, "hairpin": 2, "split": 2, "open": 3, "diagonal": 2, "pipes": 2, "stairs": 2, "bowl": 2, "kidney": 3, "funnel": 2},
		"corner_sand": 0.1, "water_back": 0.15,
	},
	"dunes": {
		"name": "Dune Gardens", "blurb": "Terracotta and cactus: bunkers, humps and sidehills.",
		"felt": "#6f9e3a", "felt_dark": "#56802b", "rail": "#f6e2c2", "rail_edge": "#b99a6e",
		"deck": "#b8643a", "deck_line": "#94502e", "sand": "#f0c987", "lagoon": "#3fb3c9", "bay": "#d9a066",
		"block": "#a0522d",
		"mix": {"spinner": 1, "gates": 1, "slalom": 2, "bumpers": 1, "island": 2, "bunker": 5, "pond": 1,
			"lagoon": 1, "hump": 4, "ramp": 3, "sidehill": 4},
		"shapes": {"straight": 2, "dogleg": 3, "zigzag": 3, "hairpin": 1, "split": 2, "open": 2, "diagonal": 3, "pipes": 1, "stairs": 2, "bowl": 2, "kidney": 3, "funnel": 2},
		"corner_sand": 0.7, "water_back": 0.15,
	},
	"frost": {
		"name": "Frost Hollow", "blurb": "Snowbanks and frozen ponds: slaloms, ramps and pipes.",
		"felt": "#3a9e8f", "felt_dark": "#2c7f73", "rail": "#ffffff", "rail_edge": "#a9c1d1",
		"deck": "#dfe8ef", "deck_line": "#c3d2dd", "sand": "#f4f7fb", "lagoon": "#4d8fd6", "bay": "#9fb8cc",
		"block": "#7d97ad",
		"mix": {"spinner": 2, "gates": 2, "slalom": 4, "bumpers": 2, "island": 3, "bunker": 2, "pond": 3,
			"lagoon": 2, "hump": 2, "ramp": 3, "sidehill": 2},
		"shapes": {"straight": 2, "dogleg": 3, "zigzag": 2, "hairpin": 3, "split": 2, "open": 1, "diagonal": 2, "pipes": 3, "stairs": 3, "bowl": 1, "kidney": 3, "funnel": 2},
		"corner_sand": 0.3, "water_back": 0.3,
	},
	"ruins": {
		"name": "Jungle Ruins", "blurb": "Mossy stone and green pools: islands, pipes and pinwheels.",
		# Jade felt in sandstone walls over a dark jungle pool (it read as the pier's green before).
		"felt": "#2e7d5b", "felt_dark": "#226147", "rail": "#dcc48a", "rail_edge": "#9a8455",
		"deck": "#7a705c", "deck_line": "#655c4b", "sand": "#d8c79a", "lagoon": "#3fae7a", "bay": "#17402f",
		"block": "#8a8170",
		"mix": {"spinner": 3, "gates": 2, "slalom": 2, "bumpers": 2, "island": 4, "bunker": 2, "pond": 3,
			"lagoon": 3, "hump": 2, "ramp": 2, "sidehill": 2},
		"shapes": {"straight": 1, "dogleg": 3, "zigzag": 2, "hairpin": 3, "split": 3, "open": 2, "diagonal": 2, "pipes": 3, "stairs": 3, "bowl": 2, "kidney": 3, "funnel": 2},
		"corner_sand": 0.3, "water_back": 0.25,
	},
}
const THEME_ORDER := ["pier", "neon", "dunes", "frost", "ruins"]

## Hole names by the piece that defines it.
const NAMES := {
	"spinner": ["The Pinwheel", "Windmill Lane", "Whirligig", "The Propeller", "Spin Cycle", "Turnstile"],
	"gates": ["Tide Gates", "Sliding Doors", "The Shutters", "Gatekeeper", "Drawbridge", "Lock and Key"],
	"slalom": ["Slalom", "The Picket Fence", "Pin Alley", "Weaver", "Forest of Posts"],
	"bumpers": ["Bumper Cars", "Pinball", "Rebound Row", "Ricochet"],
	# One or two bumpers: no "Bumper Cars" (a first-time audit found it bland for its name).
	"bumper": ["Boing", "Kickback", "The Bumper", "Ricochet"],
	"island": ["Pick a Side", "The Island", "Fork in the Road", "Split Decision", "Two Ways Round"],
	"bunker": ["The Beach", "Sandtrap", "Bunker Hill", "Dune Walk", "Sandbar"],
	"pond": ["Duck Pond", "Close to the Edge", "Shoreline", "Wet Feet", "Puddle Lane"],
	"lagoon": ["Lagoon Leap", "Splashdown", "The Plank", "Leap of Faith", "Over the Moat"],
	"hump": ["Camelback", "Speed Bump", "The Hill", "Up and Over", "Roller"],
	"ramp": ["Uphill Battle", "The Climb", "Steep Street", "Rampart"],
	"sidehill": ["Sidehill", "The Lean", "Tilted", "Off Camber", "Breaker"],
	"tunnel": ["Under the Pier", "The Pipes", "Shortcut", "Wormhole", "Down the Drain"],
	"water_back": ["Overshoot", "Don't Run It Past", "Edge of the World", "Last Chance"],
	"split": ["Fast Lane", "Two Lanes", "The Narrows", "High Road, Low Road", "Shortcut Alley"],
	"plain": ["First Light", "Straight Shot", "Warm-up", "The Runway", "Easy Does It"],
}
const HINTS := {
	"spinner": "Time it through the blades.",
	"gates": "Wait for the gap in the gates.",
	"slalom": "Weave through the posts.",
	"bumpers": "Bumpers kick back hard.",
	"island": "Pick a side of the island.",
	"bunker": "Stay out of the sand.",
	"pond": "Water on one side: keep it tight.",
	"lagoon": "Hit the kicker hard to clear the water, or creep along the plank.",
	"hump": "Over the hump: firm, not too firm.",
	"ramp": "Uphill: give it some.",
	"sidehill": "It breaks sideways: aim up the slope.",
	"tunnel": "A pipe cuts the corner, if you hit its mouth.",
	"water_back": "Don't run it past: water behind the cup.",
	"split": "The narrow lane is quicker.",
	"plain": "Line it up and roll it in.",
}

## A hole with no defining piece is named after its shape (audit 4: a
## staircase was called "Straight Shot").
const SHAPE_NAMES := {
	"straight": ["Straight Shot", "The Runway", "Easy Does It", "Bowling Alley"],
	"dogleg": ["Dogleg", "The Corner", "Elbow Room", "Round the Bend"],
	"zigzag": ["Zigzag", "S-Bend", "Switchback", "The Snake"],
	"hairpin": ["Hairpin", "U-Turn", "Back Again", "Round Trip"],
	"stairs": ["The Stairs", "Step Down", "Staircase", "Stepping Stones"],
	"bowl": ["The Bowl", "Saucer", "Round the Rim", "Dish"],
	"open": ["The Plaza", "Open Green", "Wide Open"],
	"diagonal": ["Cross Country", "Corner to Corner", "The Long Diagonal"],
	"kidney": ["Meander", "Kidney Bean", "Rock Pools", "String of Pearls"],
	"funnel": ["The Funnel", "Bottleneck", "Trumpet", "Narrowing"],
	"split": ["Two Lanes", "The Narrows"],
	"pipes": ["The Pipes", "Down the Drain"],
}

## Which piece names the hole, most telling first.
const NAME_ORDER := ["tunnel", "lagoon", "spinner", "gates", "split", "island", "hump", "sidehill", "slalom",
	"bumpers", "pond", "ramp", "water_back", "bunker"]

## One straight piece of the route.
class Leg:
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var w := 160.0
	var d := Vector2.RIGHT
	var n := Vector2.DOWN
	var length := 0.0
	## Stretches [u0, u1] along the leg already taken.
	var used: Array = []
	func _init(pa: Vector2, pb: Vector2, pw: float) -> void:
		a = pa
		b = pb
		w = pw
		length = a.distance_to(b)
		d = (b - a) / maxf(length, 0.001)
		n = Vector2(-d.y, d.x)
	func at(u: float, v := 0.0) -> Vector2:
		return a + d * u + n * v
	func hw() -> float:
		return w * 0.5
	func is_free(u0: float, u1: float) -> bool:
		if u0 < -hw() + 20.0 or u1 > length + hw() - 20.0:
			return false
		for s: Array in used:
			if u1 > float(s[0]) and u0 < float(s[1]):
				return false
		return true
	func take(u0: float, u1: float) -> void:
		used.append([u0, u1])
	## The felt this leg covers: its rectangle with square ends.
	func shape() -> Variant:
		return quad(-hw(), length + hw(), -hw(), hw())
	## The patch between u0..u1 along and v0..v1 across: a Rect2 when the
	## leg runs along an axis, else a polygon.
	func quad(u0: float, u1: float, v0: float, v1: float) -> Variant:
		var pts: Array = [at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)]
		if absf(d.x) < 0.0001 or absf(d.y) < 0.0001:
			var mn := Vector2(INF, INF)
			var mx := Vector2(-INF, -INF)
			for q: Vector2 in pts:
				mn = mn.min(q)
				mx = mx.max(q)
			return Rect2(mn, mx - mn)
		if (pts[1] - pts[0]).cross(pts[2] - pts[1]) < 0.0:
			pts.reverse()
		return pts

## A course's theme from its seed.
static func theme_for(course_seed: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = course_seed * 7919 + 13
	return THEME_ORDER[rng.randi() % THEME_ORDER.size()]

## The pars a course aims for, hole by hole (9 or a quick 3).
static func wants(course_seed: int, count: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = course_seed * 31 + 7
	var pool: Array = [2, 3, 4] if count <= 3 else [2, 2, 3, 3, 3, 3, 3, 4, 4]
	while pool.size() < count:
		pool.append(3)
	pool.resize(count)
	# Shuffle (Fisher-Yates on our own rng), and do not open on a par 4.
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: int = pool[i]
		pool[i] = pool[j]
		pool[j] = t
	if pool[0] == 4:
		for i in range(1, pool.size()):
			if pool[i] != 4:
				pool[0] = pool[i]
				pool[i] = 4
				break
	return pool

## The seed of one hole try.
static func hole_seed(course_seed: int, index: int, attempt: int) -> int:
	# Our own integer mix (not hash()), so it never depends on the engine build.
	var x := (course_seed & 0x7fffffff) * 1000003 + index * 7919 + attempt * 104729 + VERSION * 31
	x = (x ^ (x >> 13)) * 1274126177
	return (x ^ (x >> 16)) & 0x7fffffffffff

## Lays out one hole. `want`: the par it aims for (2-4); `taken`: names
## already used on this course.
static func make(course_seed: int, index: int, attempt: int, theme_id: String, want: int, taken: Array = []) -> Dictionary:
	var th: Dictionary = THEMES.get(theme_id, THEMES.pier)
	var rng := RandomNumberGenerator.new()
	rng.seed = hole_seed(course_seed, index, attempt)
	var g := {"rng": rng, "th": th, "want": want, "legs": [], "green": [], "d": {}, "feats": [], "reserved": []}
	var shape := _pick_shape(g)
	match shape:
		"straight": _straight(g)
		"dogleg": _dogleg(g)
		"zigzag": _zigzag(g)
		"hairpin": _hairpin(g)
		"split": _split(g)
		"open": _open(g)
		"diagonal": _diagonal(g)
		"pipes": _pipes(g)
		"stairs": _stairs(g)
		"bowl": _bowl(g)
		"kidney": _kidney(g)
		"funnel": _funnel(g)
	_place_tee_and_cup(g)
	_add_features(g, shape)
	var d: Dictionary = g.d
	d["green"] = g.green
	var feats: Array = g.feats
	var main := "plain"
	for f: String in NAME_ORDER:
		if feats.has(f):
			main = f
			break
	if main == "bumpers" and ((d as Dictionary).get("bumpers", []) as Array).size() < 3:
		main = "bumper"
	d["name"] = _name(rng, main, taken, SHAPE_NAMES.get(shape, NAMES.plain) if main == "plain" else [])
	var hints: Array = []
	var ordered: Array = []
	for f: String in NAME_ORDER:
		if feats.has(f):
			ordered.append(f)
	for f: String in ordered:
		if HINTS.has(f) and not hints.has(HINTS[f]) and hints.size() < 2:
			hints.append(HINTS[f])
	if hints.is_empty():
		hints.append(HINTS.plain)
	d["blurb"] = " ".join(hints)
	d["features"] = feats
	d["shape"] = shape
	d["par"] = want
	d["limit"] = want + 3
	d["time"] = 35.0 + 10.0 * want
	return d

static func _pick(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for k: String in weights:
		total += float(weights[k])
	var r := rng.randf() * total
	for k: String in weights:
		r -= float(weights[k])
		if r <= 0.0:
			return k
	return weights.keys()[0]

static func _pick_shape(g: Dictionary) -> String:
	var rng: RandomNumberGenerator = g.rng
	var w: Dictionary = (g.th.shapes as Dictionary).duplicate()
	match int(g.want):
		2:
			w.erase("hairpin")
			w.erase("zigzag")
			w.erase("pipes")
			w.erase("stairs")
			w["straight"] = float(w.get("straight", 1)) * 2.0
		4:
			w.erase("straight")
			w["zigzag"] = float(w.get("zigzag", 1)) * 1.5
			w["hairpin"] = float(w.get("hairpin", 1)) * 1.5
			w["stairs"] = float(w.get("stairs", 1)) * 1.5
	return _pick(rng, w)

static func _name(rng: RandomNumberGenerator, feat: String, taken: Array, own: Array = []) -> String:
	var list: Array = own if not own.is_empty() else NAMES.get(feat, NAMES.plain)
	var k := rng.randi() % list.size()
	for i in range(list.size()):
		var nm: String = list[(k + i) % list.size()]
		if not taken.has(nm):
			return nm
	var all: Array = []
	for f: String in NAMES:
		all.append_array(NAMES[f])
	for nm: String in all:
		if not taken.has(nm):
			return nm
	return list[k]

## Mirrors a point (and every leg) so routes come in all four turns.
static func _mirror(g: Dictionary, legs: Array, fx: bool, fy: bool) -> Array:
	var out: Array = []
	for l: Array in legs:
		var a: Vector2 = l[0]
		var b: Vector2 = l[1]
		if fx:
			a.x = 1000.0 - a.x
			b.x = 1000.0 - b.x
		if fy:
			a.y = 620.0 - a.y
			b.y = 620.0 - b.y
		out.append([a, b, l[2]])
	return out

static func _set_legs(g: Dictionary, raw: Array, felt := true) -> void:
	var rng: RandomNumberGenerator = g.rng
	raw = _mirror(g, raw, rng.randf() < 0.5, rng.randf() < 0.5)
	for i in range(raw.size()):
		var l: Array = raw[i]
		var leg := Leg.new(l[0], l[1], float(l[2]))
		# A bend's square belongs to both legs: no set piece there, so two
		# legs' slopes or hazards never pile up in one corner.
		if i > 0:
			leg.take(-leg.hw() - 20.0, leg.hw() + 10.0)
		if i < raw.size() - 1:
			leg.take(leg.length - leg.hw() - 10.0, leg.length + leg.hw() + 20.0)
		g.legs.append(leg)
		if felt:
			g.green.append(leg.shape())

# --- Routes ------------------------------------------------------------------------

static func _straight(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var want := int(g.want)
	var w := rng.randf_range(150.0, 200.0) if want == 2 else rng.randf_range(160.0, 240.0)
	if rng.randf() < 0.3:
		w = rng.randf_range(100.0, 120.0)  # a narrow alley: a different scale on first look
	if want == 2 and rng.randf() < 0.3:
		# Up the screen instead.
		var x := rng.randf_range(250.0, 750.0)
		_set_legs(g, [[Vector2(x, FY1 - w * 0.5), Vector2(x, FY0 + w * 0.5), w]])
		return
	var total := rng.randf_range(420.0, 760.0) if want == 2 else rng.randf_range(780.0, 900.0)
	var x0 := FX0 + rng.randf_range(0.0, (FX1 - FX0) - total)
	var y := rng.randf_range(FY0 + w * 0.5 + 40.0, FY1 - w * 0.5 - 40.0)
	_set_legs(g, [[Vector2(x0 + w * 0.5, y), Vector2(x0 + total - w * 0.5, y), w]])

static func _dogleg(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var w := rng.randf_range(120.0, 230.0)
	var ya := rng.randf_range(FY0 + w * 0.5, FY0 + w * 0.5 + 70.0)
	var yb := rng.randf_range(FY1 - w * 0.5 - 60.0, FY1 - w * 0.5)
	if int(g.want) == 2:
		yb = ya + rng.randf_range(260.0, 330.0)
	var x0 := FX0 + w * 0.5 + rng.randf_range(0.0, 80.0)
	var xc := rng.randf_range(560.0, FX1 - w * 0.5)
	if int(g.want) == 2:
		xc = x0 + rng.randf_range(380.0, 520.0)
	_set_legs(g, [[Vector2(x0, ya), Vector2(xc, ya), w], [Vector2(xc, ya), Vector2(xc, yb), w]])

static func _zigzag(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var w := rng.randf_range(115.0, 145.0) if int(g.want) >= 4 else rng.randf_range(130.0, 180.0)
	var ya := rng.randf_range(FY0 + w * 0.5, FY0 + w * 0.5 + 40.0)
	var yb := rng.randf_range(FY1 - w * 0.5 - 40.0, FY1 - w * 0.5)
	var x0 := FX0 + w * 0.5 + rng.randf_range(0.0, 40.0)
	var x1 := rng.randf_range(400.0, 600.0)
	var x2 := FX1 - w * 0.5 - rng.randf_range(0.0, 40.0)
	_set_legs(g, [[Vector2(x0, ya), Vector2(x1, ya), w], [Vector2(x1, ya), Vector2(x1, yb), w], [Vector2(x1, yb), Vector2(x2, yb), w]])

static func _hairpin(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var w := rng.randf_range(115.0, 140.0) if int(g.want) >= 4 else rng.randf_range(130.0, 170.0)
	var ya := rng.randf_range(FY0 + w * 0.5, FY0 + w * 0.5 + 40.0)
	var yb := rng.randf_range(FY1 - w * 0.5 - 40.0, FY1 - w * 0.5)
	var x0 := FX0 + w * 0.5 + rng.randf_range(0.0, 60.0)
	var x1 := FX1 - w * 0.5 - rng.randf_range(0.0, 30.0)
	var x2 := FX0 + w * 0.5 + rng.randf_range(60.0, 220.0)
	g["hairpin"] = true
	_set_legs(g, [[Vector2(x0, ya), Vector2(x1, ya), w], [Vector2(x1, ya), Vector2(x1, yb), w], [Vector2(x1, yb), Vector2(x2, yb), w]])

static func _split(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var w := rng.randf_range(250.0, 320.0)
	var total := rng.randf_range(820.0, 900.0)
	var x0 := FX0 + rng.randf_range(0.0, (FX1 - FX0) - total)
	var y := rng.randf_range(FY0 + w * 0.5 + 20.0, FY1 - w * 0.5 - 20.0)
	_set_legs(g, [[Vector2(x0 + w * 0.5, y), Vector2(x0 + total - w * 0.5, y), w]])
	var leg: Leg = g.legs[0]
	# An island down the middle, off centre: a narrow quick lane, a wide one.
	var narrow := rng.randf_range(58.0, 68.0)
	var wide := rng.randf_range(95.0, 120.0)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var v_n := side * (leg.hw() - narrow)
	var v_w := -side * (leg.hw() - wide)
	var u0 := leg.length * rng.randf_range(0.22, 0.3)
	var u1 := leg.length * rng.randf_range(0.7, 0.78)
	var block: Array = [leg.at(u0, v_n), leg.at(u1, v_n), leg.at(u1, v_w), leg.at(u0, v_w)]
	g.d["blocks"] = [_poly_rect(block)]
	g["split"] = {"u0": u0, "u1": u1, "narrow_v": side * (leg.hw() - narrow * 0.5), "wide_v": -side * (leg.hw() - wide * 0.5), "wide": wide, "side": side}
	g.feats.append("split")
	var mid := rng.randf_range(u0 + 60.0, u1 - 60.0)
	var wv := -side * (leg.hw() - wide * 0.5)
	if rng.randf() < 0.55:
		_add(g, "sand", [leg.at(mid, wv), wide * 0.42])
	else:
		_add(g, "posts", [leg.at(mid - 45.0, wv + side * wide * 0.22), 12.0])
		_add(g, "posts", [leg.at(mid + 45.0, wv - side * wide * 0.22), 12.0])
	leg.take(u0 - 10.0, u1 + 10.0)
	g.reserved.append([leg.at((u0 + u1) * 0.5), (u1 - u0) * 0.5])

static func _open(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var ww := rng.randf_range(640.0, 860.0)
	var hh := rng.randf_range(340.0, 460.0)
	var c := Vector2(rng.randf_range(FX0 + ww * 0.5, FX1 - ww * 0.5), rng.randf_range(FY0 + hh * 0.5, FY1 - hh * 0.5))
	var cut := rng.randf_range(50.0, 110.0)
	var x0 := c.x - ww * 0.5
	var x1 := c.x + ww * 0.5
	var y0 := c.y - hh * 0.5
	var y1 := c.y + hh * 0.5
	g.green.append([Vector2(x0 + cut, y0), Vector2(x1 - cut, y0), Vector2(x1, y0 + cut), Vector2(x1, y1 - cut),
		Vector2(x1 - cut, y1), Vector2(x0 + cut, y1), Vector2(x0, y1 - cut), Vector2(x0, y0 + cut)])
	# One wide leg across it, so pieces and the tee have a frame of reference.
	var flip := rng.randf() < 0.5
	var a := Vector2(x0 + 90.0, c.y + rng.randf_range(-hh * 0.25, hh * 0.25))
	var b := Vector2(x1 - 90.0, c.y + rng.randf_range(-hh * 0.25, hh * 0.25))
	b.y = a.y
	if flip:
		var t := a
		a = b
		b = t
	var leg := Leg.new(a, b, minf(hh - 2.0 * cut, 260.0))
	g.legs.append(leg)
	g["open"] = Rect2(x0, y0, ww, hh)

static func _diagonal(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var pad := rng.randf_range(170.0, 210.0)
	var w := rng.randf_range(120.0, 160.0)
	var a := Vector2(rng.randf_range(FX0 + pad * 0.5, 260.0), rng.randf_range(FY1 - pad * 0.5 - 60.0, FY1 - pad * 0.5))
	var b := Vector2(rng.randf_range(740.0, FX1 - pad * 0.5), rng.randf_range(FY0 + pad * 0.5, FY0 + pad * 0.5 + 60.0))
	if rng.randf() < 0.5:
		a.y = 620.0 - a.y
		b.y = 620.0 - b.y
	if rng.randf() < 0.5:
		a.x = 1000.0 - a.x
		b.x = 1000.0 - b.x
	g.green.append(Rect2(a - Vector2(pad, pad) * 0.5, Vector2(pad, pad)))
	g.green.append(Rect2(b - Vector2(pad, pad) * 0.5, Vector2(pad, pad)))
	var leg := Leg.new(a, b, w)
	g.green.append(leg.quad(0.0, leg.length, -leg.hw(), leg.hw()))
	g.legs.append(leg)
	g["diagonal"] = pad

static func _pipes(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var gap := rng.randf_range(170.0, 240.0)
	var wa := rng.randf_range(300.0, 360.0)
	var wb := (FX1 - FX0) - wa - gap - rng.randf_range(0.0, 40.0)
	var ha := rng.randf_range(300.0, 420.0)
	var hb := rng.randf_range(300.0, 420.0)
	var ya := rng.randf_range(FY0, FY1 - ha)
	var yb := rng.randf_range(FY0, FY1 - hb)
	var ra := Rect2(FX0, ya, wa, ha)
	var rb := Rect2(FX0 + wa + gap, yb, wb, hb)
	var fx := rng.randf() < 0.5
	if fx:
		ra = Rect2(1000.0 - ra.end.x, ra.position.y, ra.size.x, ra.size.y)
		rb = Rect2(1000.0 - rb.end.x, rb.position.y, rb.size.x, rb.size.y)
	g.green.append(ra)
	g.green.append(rb)
	var sgn := -1.0 if fx else 1.0
	var ca := ra.get_center()
	var cb := rb.get_center()
	# Legs inside each pad, from its far side to the pipe side and on.
	var la := Leg.new(Vector2(ca.x - sgn * (wa * 0.5 - 70.0), ca.y), Vector2(ca.x + sgn * (wa * 0.5 - 60.0), ca.y), minf(ha, 200.0))
	var lb := Leg.new(Vector2(cb.x - sgn * (wb * 0.5 - 60.0), cb.y), Vector2(cb.x + sgn * (wb * 0.5 - 70.0), cb.y), minf(hb, 200.0))
	g.legs.append(la)
	g.legs.append(lb)
	# Two pipes: one straight across, one crossing it.
	var edge_a := ra.end.x if not fx else ra.position.x
	var edge_b := rb.position.x if not fx else rb.end.x
	var tunnels: Array = []
	var walls: Array = []
	var ys_a: Array = [ra.position.y + rng.randf_range(70.0, ha * 0.4), ra.end.y - rng.randf_range(70.0, ha * 0.4)]
	var ys_b: Array = [rb.position.y + rng.randf_range(70.0, hb * 0.4), rb.end.y - rng.randf_range(70.0, hb * 0.4)]
	var cross := rng.randf() < 0.6
	var count := 2 if rng.randf() < 0.75 else 1
	for k in range(count):
		var y0: float = ys_a[k]
		var y1: float = ys_b[(k + 1) % 2 if cross else k]
		var m0 := Vector2(edge_a - sgn * 20.0, y0)
		var m1 := Vector2(edge_b + sgn * 20.0, y1)
		var mid := gap * 0.4
		tunnels.append([m0, Vector2(edge_a + sgn * mid * 0.5, y0), Vector2(edge_b - sgn * mid * 0.5, y1), m1])
		# A funnel at the tee side's mouth.
		walls.append([Vector2(edge_a - sgn * 60.0, y0 - 40.0), Vector2(edge_a, y0 - 24.0)])
		walls.append([Vector2(edge_a - sgn * 60.0, y0 + 40.0), Vector2(edge_a, y0 + 24.0)])
		g.reserved.append([m0, 60.0])
		g.reserved.append([m1, 50.0])
	g.d["tunnels"] = tunnels
	g.d["walls"] = walls
	g.feats.append("tunnel")
	g["pipes"] = true

## A staircase: short legs turning back and forth down the frame (two
## steps, or three on a par 4).
static func _stairs(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var steps := 3 if int(g.want) >= 4 else 2
	var w := rng.randf_range(110.0, 130.0) if steps == 3 else rng.randf_range(120.0, 150.0)
	var x0 := FX0 + w * 0.5 + rng.randf_range(0.0, 30.0)
	var y0 := FY0 + w * 0.5 + rng.randf_range(0.0, 30.0)
	var dx := ((FX1 - w * 0.5) - x0) / steps
	var dy := ((FY1 - w * 0.5) - y0 - rng.randf_range(0.0, 30.0)) / (steps if steps == 2 else steps - 1)
	var pts: Array = [Vector2(x0, y0)]
	var p := Vector2(x0, y0)
	for k in range(steps * 2 - (1 if steps == 3 else 0)):
		p = p + (Vector2(dx, 0) if k % 2 == 0 else Vector2(0, dy))
		pts.append(p)
	var raw: Array = []
	for k in range(pts.size() - 1):
		raw.append([pts[k], pts[k + 1], w])
	_set_legs(g, raw)

## A round bowl: one big circle of felt, a wide leg across it.
static func _bowl(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var r := rng.randf_range(215.0, 255.0)
	var c := Vector2(rng.randf_range(FX0 + r + 40.0, FX1 - r - 40.0), rng.randf_range(FY0 + r, maxf(FY0 + r, FY1 - r)))
	# Stretched a little across: an ellipse reads less like a plate.
	var sx := rng.randf_range(1.15, 1.5)
	var poly: Array = []
	for i in range(24):
		var t := TAU * i / 24.0
		poly.append(c + Vector2(cos(t) * r * sx, sin(t) * r))
	g.green.append(poly)
	var ang := rng.randf_range(-0.25, 0.25)
	var dir := Vector2.RIGHT.rotated(ang)
	if rng.randf() < 0.5:
		dir = -dir
	var reach := r * sx - 95.0
	var leg := Leg.new(c - dir * reach, c + dir * reach, minf(r * 1.1, 250.0))
	g.legs.append(leg)
	g["open"] = Rect2(c - Vector2(r * sx, r), Vector2(r * sx, r) * 2.0)
	g["bowl"] = r

## A kidney: round pools of felt, each overlapping the next, the route
## through their middles (no straight walls at all). Three pools, or four
## smaller ones on a par 4; the sizes differ pool to pool.
static func _kidney(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var n := 2 + mini(int(g.want), 3)  # par 2: 4 pools, 3 and 4: 5
	var rs: Array = []
	for i in range(n):
		rs.append(rng.randf_range(80.0, 112.0) if n >= 5 else rng.randf_range(90.0, 125.0))
	var pts: Array = [Vector2(0, 0)]
	var turn := 1.0 if rng.randf() < 0.5 else -1.0
	for i in range(1, n):
		var dd := 0.84 * (float(rs[i - 1]) + float(rs[i]))
		# Bent hard each way: no straight line from the first pool to the last.
		var ang := turn * rng.randf_range(0.7, 1.0)
		turn = -turn
		pts.append((pts[i - 1] as Vector2) + Vector2.RIGHT.rotated(ang) * dd)
	# Fit the chain in the frame.
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for i in range(n):
		mn = mn.min((pts[i] as Vector2) - Vector2.ONE * float(rs[i]))
		mx = mx.max((pts[i] as Vector2) + Vector2.ONE * float(rs[i]))
	if mx.x - mn.x > FX1 - FX0 or mx.y - mn.y > FY1 - FY0:
		# Too long for the frame: pull the pools in a little (they overlap more).
		var k := minf((FX1 - FX0) / (mx.x - mn.x), (FY1 - FY0) / (mx.y - mn.y))
		for i in range(n):
			pts[i] = (pts[i] as Vector2) * k
			rs[i] = float(rs[i]) * maxf(k, 0.85)
		mn = Vector2(INF, INF)
		mx = Vector2(-INF, -INF)
		for i in range(n):
			mn = mn.min((pts[i] as Vector2) - Vector2.ONE * float(rs[i]))
			mx = mx.max((pts[i] as Vector2) + Vector2.ONE * float(rs[i]))
	var room := Vector2(FX1 - FX0, FY1 - FY0) - (mx - mn)
	var off := Vector2(FX0, FY0) - mn + Vector2(rng.randf() * maxf(0.0, room.x), rng.randf() * maxf(0.0, room.y))
	var raw: Array = []
	var w := 1e9
	for i in range(n):
		w = minf(w, float(rs[i]))
	w = minf(w * 1.05, 140.0)
	for i in range(n - 1):
		raw.append([(pts[i] as Vector2) + off, (pts[i + 1] as Vector2) + off, w])
	# _set_legs mirrors: mirror the pools the same way, so draw them from its legs.
	_set_legs(g, raw, false)
	var legs: Array = g.legs
	for i in range(n):
		var c: Vector2 = (legs[i] as Leg).a if i < n - 1 else (legs[n - 2] as Leg).b
		var poly: Array = []
		for k in range(22):
			var t := TAU * k / 22.0
			poly.append(c + Vector2(cos(t), sin(t)) * float(rs[i]))
		g.green.append(poly)
	g["kidney"] = true

## A funnel (wide at the tee, narrowing to the cup) or a trumpet (a lane
## opening into a wide basin round the cup).
static func _funnel(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var trumpet := rng.randf() < 0.45
	var narrow := rng.randf_range(150.0, 175.0) if trumpet else rng.randf_range(105.0, 130.0)
	var wide := rng.randf_range(330.0, 420.0)
	var total := rng.randf_range(680.0, 880.0)
	var x0 := FX0 + rng.randf_range(0.0, (FX1 - FX0) - total)
	var y := rng.randf_range(FY0 + wide * 0.5, FY1 - wide * 0.5)
	var w0 := narrow if trumpet else wide
	var w1 := wide if trumpet else narrow
	var raw: Array = [[Vector2(x0 + narrow * 0.5, y), Vector2(x0 + total - narrow * 0.5, y), narrow]]
	_set_legs(g, raw, false)
	var leg: Leg = g.legs[0]
	var a := leg.a - leg.d * leg.hw()
	var b := leg.b + leg.d * leg.hw()
	g.green.append([a + leg.n * w0 * 0.5, b + leg.n * w1 * 0.5, b - leg.n * w1 * 0.5, a - leg.n * w0 * 0.5])
	g["funnel"] = true

static func _poly_rect(p: Array) -> Variant:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for q: Vector2 in p:
		mn = mn.min(q)
		mx = mx.max(q)
	return Rect2(mn, mx - mn)

# --- Tee and cup -------------------------------------------------------------------

static func _place_tee_and_cup(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var legs: Array = g.legs
	var first: Leg = legs[0]
	var last: Leg = legs[legs.size() - 1]
	var tee := first.at(-first.hw() + 52.0)
	if g.has("diagonal"):
		tee = first.a - first.d * 20.0
	elif g.has("open") or g.has("pipes"):
		tee = first.a
	g.d["tee"] = [tee, first.d]
	first.take(-first.hw(), -first.hw() + 150.0)
	g.reserved.append([tee - first.d * 14.0, 70.0])
	var back := 60.0
	var water_back := false
	var th: Dictionary = g.th
	if not g.has("pipes") and not g.has("open") and not g.has("diagonal") and not g.has("kidney") and not g.has("funnel") and rng.randf() < float(th.water_back) and last.length > 240.0:
		water_back = true
		back = 130.0
	var cup := last.at(last.length + last.hw() - back, rng.randf_range(-last.hw() * 0.4, last.hw() * 0.4))
	if g.has("split"):
		var sp: Dictionary = g.split
		cup = last.at(last.length + last.hw() - back, float(sp.narrow_v) * rng.randf_range(0.3, 0.8))
	if g.has("diagonal"):
		cup = last.b + last.d * 20.0 + last.n * rng.randf_range(-30.0, 30.0)
	elif g.has("bowl"):
		cup = last.b + last.n * rng.randf_range(-float(g.bowl) * 0.25, float(g.bowl) * 0.25)
	elif g.has("open"):
		var o: Rect2 = g.open
		cup = last.b + last.n * rng.randf_range(-o.size.y * 0.3, o.size.y * 0.3)
	g.d["cup"] = cup
	last.take(last.length + last.hw() - back - 90.0, last.length + last.hw())
	g.reserved.append([cup, 55.0])
	if water_back:
		_add(g, "water", last.quad(last.length + last.hw() - 62.0, last.length + last.hw() + 2.0, -last.hw() - 2.0, last.hw() + 2.0))
		g.feats.append("water_back")

static func _add(g: Dictionary, key: String, v: Variant) -> void:
	var d: Dictionary = g.d
	if not d.has(key):
		d[key] = []
	(d[key] as Array).append(v)

## Clear of the tee, the cup and every piece so far.
static func _room(g: Dictionary, p: Vector2, r: float) -> bool:
	for res: Array in g.reserved:
		if p.distance_to(res[0]) < r + float(res[1]):
			return false
	return true

# --- Set pieces --------------------------------------------------------------------

static func _add_features(g: Dictionary, shape: String) -> void:
	var rng: RandomNumberGenerator = g.rng
	var th: Dictionary = g.th
	var want := int(g.want)
	var count := want - 1 + (1 if want >= 4 else 0)
	if shape == "pipes" or shape == "split":
		count = maxi(0, count - 1)
	if shape == "hairpin" and rng.randf() < 0.6:
		_hairpin_pipe(g)
	var mix: Dictionary = (th.mix as Dictionary).duplicate()
	var tries := 0
	var placed := 0
	while placed < count and tries < 24:
		tries += 1
		var f := _pick(rng, mix)
		var legs: Array = g.legs
		var leg: Leg = legs[rng.randi() % legs.size()]
		if g.has("split") and rng.randf() < 0.7:
			leg = legs[0]
		if _feature(g, f, leg):
			placed += 1
			g.feats.append(f)
			# Less of the same next time.
			mix[f] = float(mix[f]) * 0.3
	# Bunkers on the outside of bends.
	var legs2: Array = g.legs
	for i in range(legs2.size() - 1):
		if rng.randf() < float(th.corner_sand):
			var l0: Leg = legs2[i]
			var l1: Leg = legs2[i + 1]
			var corner := l0.b + l0.d * l0.hw() - l1.d * l1.hw()
			var r := rng.randf_range(55.0, 80.0)
			if _room(g, corner, r * 0.4):
				_add(g, "sand", [corner, r])
				if not g.feats.has("bunker"):
					g.feats.append("bunker")
	# Guard the cup on short straight runs, or it is a tap-in from the tee.
	var d: Dictionary = g.d
	var cup: Vector2 = d.cup
	var tee: Vector2 = (d.tee as Array)[0]
	var straight_in: bool = g.legs.size() == 1 and not g.has("split") and not g.has("pipes")
	if straight_in and (want <= 3 or rng.randf() < 0.5):
		var last: Leg = g.legs[g.legs.size() - 1]
		match rng.randi() % 3:
			0:
				var s := rng.randf_range(34.0, 42.0)
				_add(g, "posts", [cup + last.n * s - last.d * 10.0, 12.0])
				_add(g, "posts", [cup - last.n * s - last.d * 10.0, 12.0])
			1:
				var c := cup - last.d * rng.randf_range(55.0, 70.0)
				_add(g, "blocks", _poly_rect([c + last.n * 26.0 - last.d * 9.0, c - last.n * 26.0 + last.d * 9.0]))
			_:
				var s2 := rng.randf_range(44.0, 52.0)
				_add(g, "bumpers", [cup - last.d * s2 + last.n * 30.0, 13.0])
				_add(g, "bumpers", [cup - last.d * s2 - last.n * 30.0, 13.0])
		if cup.distance_to(tee) < 520.0 and not g.feats.has("bunker"):
			var bk := cup + last.d * 52.0
			_add(g, "sand", [bk, 40.0])

## A pipe across the gap of a hairpin: from the first leg into the last.
static func _hairpin_pipe(g: Dictionary) -> void:
	var rng: RandomNumberGenerator = g.rng
	var legs: Array = g.legs
	var l0: Leg = legs[0]
	var l2: Leg = legs[2]
	# Mouth on l0's inner rail (towards l2), exit on l2's inner rail.
	var side0 := 1.0 if (l2.a - l0.a).dot(l0.n) > 0.0 else -1.0
	var u0 := l0.length * rng.randf_range(0.45, 0.65)
	var m0 := l0.at(u0, side0 * (l0.hw() - 20.0))
	var x := m0.x
	# The point on l2 straight across.
	var u2 := (Vector2(x, l2.a.y) - l2.a).dot(l2.d)
	u2 = clampf(u2, l2.length * 0.25, l2.length * 0.75)
	var side2 := 1.0 if (l0.a - l2.a).dot(l2.n) > 0.0 else -1.0
	var m2 := l2.at(u2, side2 * (l2.hw() - 20.0))
	var into0 := l0.n * side0
	var into2 := l2.n * side2
	_add(g, "tunnels", [m0, m0 + into0 * 50.0, m2 + into2 * 50.0, m2])
	var e0 := l0.at(u0, side0 * l0.hw())
	_add(g, "walls", [e0 - l0.d * 24.0, e0 - l0.d * 40.0 - into0 * 50.0])
	_add(g, "walls", [e0 + l0.d * 24.0, e0 + l0.d * 40.0 - into0 * 50.0])
	l0.take(u0 - 60.0, u0 + 60.0)
	l2.take(u2 - 50.0, u2 + 50.0)
	g.reserved.append([m0, 60.0])
	g.reserved.append([m2, 50.0])
	g.feats.append("tunnel")

## Puts one piece in a free stretch of `leg`. False if it does not fit.
static func _feature(g: Dictionary, f: String, leg: Leg) -> bool:
	var rng: RandomNumberGenerator = g.rng
	var hw := leg.hw()
	match f:
		"spinner":
			var ln := hw - 32.0
			if ln < 50.0:
				return false
			var span := ln + 16.0
			var u := _slot(g, leg, span, span)
			if is_nan(u):
				return false
			var c := leg.at(u)
			var arms := [2, 3, 3, 4][rng.randi() % 4] as int
			var spd := rng.randf_range(0.9, 1.45) * (1.0 if rng.randf() < 0.5 else -1.0)
			_add(g, "spinners", [c, arms, ln, spd, rng.randf_range(0.0, TAU)])
			leg.take(u - span, u + span)
			g.reserved.append([c, ln + 10.0])
			return true
		"gates":
			var two := leg.length > 380.0 and rng.randf() < 0.6
			var span := 130.0 if two else 40.0
			var u := _slot(g, leg, span, 70.0)
			if is_nan(u):
				return false
			var gl := 2.0 * hw * rng.randf_range(0.58, 0.66)
			var amp := (hw - gl * 0.5) * 0.92
			var spd := rng.randf_range(1.0, 1.45)
			var ph := rng.randf_range(0.0, TAU)
			var us: Array = [u] if not two else [u - 55.0, u + 55.0]
			for k in range(us.size()):
				var c := leg.at(float(us[k]))
				_add(g, "movers", [c - leg.n * gl * 0.5, c + leg.n * gl * 0.5, leg.n * amp, spd, ph + PI * k])
				g.reserved.append([c, 30.0])
			leg.take(u - span * 0.5 - 30.0, u + span * 0.5 + 30.0)
			return true
		"slalom":
			var k := rng.randi_range(3, 4)
			var gap := rng.randf_range(70.0, 90.0)
			var span := gap * (k - 1)
			var u := _slot(g, leg, span * 0.5 + 20.0, span * 0.5 + 20.0)
			if is_nan(u):
				return false
			var off := hw * rng.randf_range(0.3, 0.42)
			var s0 := 1.0 if rng.randf() < 0.5 else -1.0
			for i in range(k):
				var p := leg.at(u - span * 0.5 + gap * i, s0 * off * (1.0 if i % 2 == 0 else -1.0))
				_add(g, "posts", [p, rng.randf_range(12.0, 16.0)])
			leg.take(u - span * 0.5 - 20.0, u + span * 0.5 + 20.0)
			g.reserved.append([leg.at(u), span * 0.5])
			return true
		"bumpers":
			var k := rng.randi_range(1, 3) if hw > 90.0 else 1
			var u := _slot(g, leg, 70.0, 70.0)
			if is_nan(u):
				return false
			for i in range(k):
				var p := leg.at(u + rng.randf_range(-50.0, 50.0), rng.randf_range(-hw + 42.0, hw - 42.0))
				var ok := true
				var list: Array = (g.d as Dictionary).get("bumpers", [])
				for q: Array in list:
					if (q[0] as Vector2).distance_to(p) < 60.0:
						ok = false
				if ok:
					_add(g, "bumpers", [p, rng.randf_range(15.0, 18.0)])
			leg.take(u - 80.0, u + 80.0)
			g.reserved.append([leg.at(u), 60.0])
			return true
		"island":
			if leg.w < 190.0 or g.has("split"):
				return false
			var ln := rng.randf_range(110.0, 200.0)
			var u := _slot(g, leg, ln * 0.5 + 10.0, ln * 0.5 + 10.0)
			if is_nan(u):
				return false
			var lane := rng.randf_range(58.0, 76.0)
			var off := rng.randf_range(-1.0, 1.0) * maxf(0.0, hw - lane - 40.0 - 24.0) * 0.5
			var v0 := -hw + lane
			var v1 := hw - lane
			v0 = maxf(v0, off - 60.0)
			v1 = minf(v1, off + 60.0)
			if v1 - v0 < 30.0:
				return false
			_add(g, "blocks", leg.quad(u - ln * 0.5, u + ln * 0.5, v0, v1))
			leg.take(u - ln * 0.5 - 10.0, u + ln * 0.5 + 10.0)
			g.reserved.append([leg.at(u), ln * 0.5])
			return true
		"bunker":
			var r := rng.randf_range(45.0, 68.0)
			var u := _slot(g, leg, r, r)
			if is_nan(u):
				return false
			var v := (hw - r * 0.45) * (1.0 if rng.randf() < 0.5 else -1.0)
			if rng.randf() < 0.3:
				v = 0.0
				r = minf(r, hw - 34.0)
				if r < 36.0:
					return false
			_add(g, "sand", [leg.at(u, v), r])
			leg.take(u - r, u + r)
			return true
		"pond":
			var ln := rng.randf_range(130.0, 210.0)
			var dry := rng.randf_range(72.0, 90.0)
			var pw := leg.w - dry
			if pw < 50.0:
				return false
			pw = minf(pw, leg.w * 0.48)
			var u := _slot(g, leg, ln * 0.5, ln * 0.5)
			if is_nan(u):
				return false
			var s := 1.0 if rng.randf() < 0.5 else -1.0
			_add(g, "water", leg.quad(u - ln * 0.5, u + ln * 0.5, minf(s * (hw + 2.0), s * (hw - pw)), maxf(s * (hw + 2.0), s * (hw - pw))))
			leg.take(u - ln * 0.5, u + ln * 0.5)
			g.reserved.append([leg.at(u, s * (hw - pw * 0.5)), minf(ln, pw) * 0.5])
			return true
		"lagoon":
			if leg.w < 148.0 or g.has("split"):
				return false
			var ln := rng.randf_range(90.0, 130.0)
			var run := 50.0
			var u := _slot(g, leg, ln * 0.5 + run, ln * 0.5 + 50.0)
			if is_nan(u):
				return false
			var plank := clampf(leg.w * 0.3, 46.0, 60.0)
			var s := 1.0 if rng.randf() < 0.5 else -1.0
			var va := -s * (hw + 2.0)
			var vb := s * (hw - plank)
			_add(g, "water", leg.quad(u - ln * 0.5, u + ln * 0.5, minf(va, vb), maxf(va, vb)))
			# The kicker in front of the water, across the water's width.
			var ka := leg.at(u - ln * 0.5 - 4.0, -s * hw)
			var kb := leg.at(u - ln * 0.5 - 4.0, s * (hw - plank - 4.0))
			_add(g, "jumps", [ka, kb, leg.d])
			leg.take(u - ln * 0.5 - run, u + ln * 0.5 + 50.0)
			g.reserved.append([leg.at(u), ln * 0.5 + 20.0])
			return true
		"hump":
			var l1 := rng.randf_range(50.0, 80.0)
			var l2 := rng.randf_range(50.0, 80.0)
			var acc := rng.randf_range(230.0, 340.0)
			var u := _slot(g, leg, l1 + 10.0, l2 + 10.0)
			if is_nan(u):
				return false
			_add(g, "slopes", [_band(leg, u - l1, u), -leg.d * acc])
			_add(g, "slopes", [_band(leg, u, u + l2), leg.d * acc])
			leg.take(u - l1 - 10.0, u + l2 + 10.0)
			return true
		"ramp":
			var ln := rng.randf_range(90.0, 160.0)
			var acc := rng.randf_range(150.0, 240.0)
			var u := _slot(g, leg, ln * 0.5 + 10.0, ln * 0.5 + 10.0)
			if is_nan(u):
				return false
			_add(g, "slopes", [_band(leg, u - ln * 0.5, u + ln * 0.5), -leg.d * acc])
			leg.take(u - ln * 0.5 - 10.0, u + ln * 0.5 + 10.0)
			return true
		"sidehill":
			var ln := rng.randf_range(150.0, 240.0)
			var acc := rng.randf_range(100.0, 160.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			var u := _slot(g, leg, ln * 0.5, ln * 0.5)
			if is_nan(u):
				return false
			_add(g, "slopes", [_band(leg, u - ln * 0.5, u + ln * 0.5), leg.n * acc])
			leg.take(u - ln * 0.5, u + ln * 0.5)
			return true
	return false

## A free spot along the leg with `before` and `after` room; NAN if none.
static func _slot(g: Dictionary, leg: Leg, before: float, after: float) -> float:
	var rng: RandomNumberGenerator = g.rng
	var lo := -leg.hw() + before + 20.0
	var hi := leg.length + leg.hw() - after - 20.0
	if hi <= lo:
		return NAN
	for _i in range(8):
		var u := rng.randf_range(lo, hi)
		if leg.is_free(u - before, u + after) and _room(g, leg.at(u), minf(before, after) * 0.5):
			return u
	return NAN

## A band across the whole leg between u0 and u1.
static func _band(leg: Leg, u0: float, u1: float) -> Variant:
	return leg.quad(u0, u1, -leg.hw() - 2.0, leg.hw() + 2.0)
