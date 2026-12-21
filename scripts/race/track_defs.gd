class_name TrackDefs
extends RefCounted
## The circuits. Each is a few control points (a closed loop, driven in
## point order; the start line sits at the first point), the road half-width
## `hw`, the run-off out to the barrier, a theme, a default lap count and
## features placed by share of the lap (`at` 0..1; bridges are centred on
## `at`). RaceTrack turns them into geometry and validates them
## (tests/race_tracks.gd prints every track's report).
##
## Besides these, `random:<seed>` builds a seeded random circuit (the same
## seed gives the same track on every peer) and `daily` today's random one.

const RANDOM := "random"
const DAILY := "daily"

const THEMES := {
	"meadow": {"label": "Meadow"},
	"desert": {"label": "Desert"},
	"snow": {"label": "Snow"},
	"night": {"label": "Night city"},
	"harbor": {"label": "Harbor"},
	"volcano": {"label": "Volcano"},
}

static func ids() -> Array[String]:
	var out: Array[String] = []
	for d: Dictionary in defs():
		out.append(str(d.id))
	return out

static func defs() -> Array:
	return [
		{
			"id": "greenhill", "name": "Greenhill Ring", "theme": "meadow", "laps": 5,
			"blurb": "Fast and friendly: long straights, one chicane, one hairpin.",
			"points": [[600, 420], [1500, 400], [2350, 430], [2860, 640], [2950, 1050], [2700, 1380],
				[2250, 1420], [1950, 1180], [1600, 1180], [1300, 1450], [850, 1600], [430, 1450],
				[300, 1000], [360, 600]],
			"features": [
				{"kind": "boost", "at": 0.08, "len": 70, "d": 0, "w": 70},
				{"kind": "items", "at": 0.30, "count": 4},
				{"kind": "items", "at": 0.70, "count": 4},
				{"kind": "boost", "at": 0.86, "len": 70, "d": -30, "w": 70},
			],
		},
		{
			"id": "dunes", "name": "Dune Run", "theme": "desert", "laps": 4,
			"blurb": "Flowing desert sweepers, deep sand off the road and a big jump.",
			"runoff": 70,
			"points": [[500, 700], [1100, 380], [1800, 420], [2300, 760], [2900, 700], [3500, 420],
				[4100, 640], [4150, 1250], [3600, 1600], [2950, 1400], [2350, 1650], [1700, 1950],
				[1000, 1850], [520, 1350]],
			"features": [
				{"kind": "items", "at": 0.17, "count": 4},
				{"kind": "jump", "at": 0.38, "len": 40},
				{"kind": "boost", "at": 0.46, "len": 70, "d": 25, "w": 70},
				{"kind": "items", "at": 0.62, "count": 4},
				{"kind": "mud", "at": 0.76, "len": 160, "d": -50, "w": 70},
				{"kind": "boost", "at": 0.92, "len": 70, "d": -20, "w": 70},
			],
		},
		{
			"id": "frostbite", "name": "Frostbite Pass", "theme": "snow", "laps": 2, "scale": 1.1,
			"blurb": "Technical hairpins with black ice. Drift or slide.",
			"points": [[500, 450], [1500, 420], [2350, 470], [2700, 800], [2500, 1150], [2000, 1150],
				[1500, 1000], [1050, 1100], [1050, 1500], [1500, 1750], [2300, 1800], [3000, 1700],
				[3400, 1300], [3450, 750], [3650, 380], [4100, 500], [4220, 1000], [4150, 1500], [3900, 2200],
				[3100, 2450], [1800, 2450], [800, 2350], [380, 1900], [330, 1100]],
			"features": [
				{"kind": "items", "at": 0.12, "count": 4},
				{"kind": "ice", "at": 0.21, "len": 260, "d": 0, "w": 150},
				{"kind": "ice", "at": 0.47, "len": 220, "d": -40, "w": 110},
				{"kind": "items", "at": 0.55, "count": 4},
				{"kind": "boost", "at": 0.66, "len": 70, "d": 0, "w": 70},
				{"kind": "ice", "at": 0.80, "len": 300, "d": 30, "w": 120},
				{"kind": "boost", "at": 0.92, "len": 70, "d": 20, "w": 70},
			],
		},
		{
			"id": "neon", "name": "Neon Eight", "theme": "night", "laps": 4,
			"blurb": "A figure eight through the city at night, over its own bridge.",
			"points": _eight(Vector2(2000, 1150), 1650.0, 700.0, 18),
			"features": [
				{"kind": "bridge", "at": 0.75, "len": 760},
				{"kind": "items", "at": 0.12, "count": 4},
				{"kind": "boost", "at": 0.24, "len": 70, "d": 0, "w": 70},
				{"kind": "items", "at": 0.62, "count": 4},
				{"kind": "boost", "at": 0.74, "len": 70, "d": 0, "w": 70},
				{"kind": "oil", "at": 0.43, "len": 90, "d": 35, "w": 70},
			],
		},
		{
			"id": "harbor", "name": "Harbor Loop", "theme": "harbor", "laps": 3,
			"blurb": "Docks and boardwalk: tight quay corners, then flat out along the water.",
			"points": [[600, 500], [1600, 470], [2600, 500], [3300, 560], [3650, 900], [3450, 1250],
				[2950, 1250], [2700, 1550], [2950, 1900], [3450, 2000], [3600, 2350], [3150, 2650], [2450, 2600],
				[1700, 2350], [1300, 1900], [850, 2050], [450, 1800], [450, 1250], [480, 800]],
			"features": [
				{"kind": "items", "at": 0.16, "count": 4},
				{"kind": "boost", "at": 0.05, "len": 70, "d": 0, "w": 70},
				{"kind": "oil", "at": 0.33, "len": 80, "d": -30, "w": 60},
				{"kind": "items", "at": 0.58, "count": 4},
				{"kind": "jump", "at": 0.66, "len": 40},
				{"kind": "boost", "at": 0.80, "len": 70, "d": 0, "w": 70},
			],
		},
		{
			"id": "magma", "name": "Magma Works", "theme": "volcano", "laps": 3,
			"blurb": "Black rock and lava flats. Two jumps, and the edges will slow you down.",
			"runoff": 64,
			"points": [[700, 600], [1500, 450], [2300, 600], [2700, 1000], [3300, 1100], [3800, 800],
				[4300, 1000], [4300, 1700], [3700, 2050], [3000, 1800], [2400, 2000], [1700, 2250],
				[1100, 1950], [1000, 1500], [500, 1150]],
			"features": [
				{"kind": "boost", "at": 0.04, "len": 70, "d": 0, "w": 70},
				{"kind": "items", "at": 0.15, "count": 4},
				{"kind": "jump", "at": 0.30, "len": 40},
				{"kind": "items", "at": 0.52, "count": 4},
				{"kind": "jump", "at": 0.72, "len": 40},
				{"kind": "boost", "at": 0.82, "len": 70, "d": 25, "w": 70},
				{"kind": "mud", "at": 0.60, "len": 200, "d": 45, "w": 80},
			],
		},
	]

## Control points of a figure eight (a stretched lemniscate) around `c`.
static func _eight(c: Vector2, half_w: float, half_h: float, n: int) -> Array:
	var out: Array = []
	for i in range(n):
		var t := TAU * float(i) / n
		var den := 1.0 + sin(t) * sin(t)
		var x := cos(t) / den
		var y := sin(t) * cos(t) / den
		out.append([c.x + x * half_w, c.y + y * half_h * 2.6])
	return out

static func find(id: String) -> Dictionary:
	for d: Dictionary in defs():
		if str(d.id) == id:
			return d
	return {}

static func display_name(id: String) -> String:
	if id == RANDOM:
		return "Random track"
	if id == DAILY:
		return "Daily track"
	if id.begins_with("random:"):
		return "Random #%s" % id.substr(7)
	if id.begins_with("daily:"):
		return "Daily %s" % id.substr(6)
	var d := find(id)
	return str(d.get("name", id))

## Today's daily id (local date): the same circuit for everyone that day.
static func daily_id() -> String:
	var t := Time.get_date_dict_from_system()
	return "daily:%04d-%02d-%02d" % [t.year, t.month, t.day]

## The usual lap count for a concrete id (generated circuits get about a
## minute of racing from their length).
static func laps_for(id: String) -> int:
	if id.begins_with("random:") or id.begins_with("daily:"):
		return build(id).laps
	return int(find(id).get("laps", 3))

## Any id to a concrete one (random picks a seed, daily today's date).
static func resolve(id: String) -> String:
	if id == RANDOM:
		return "random:%d" % (randi() % 100000)
	if id == DAILY:
		return daily_id()
	if id.begins_with("daily:"):
		# Only real dates (daily:yyyy-mm-dd); anything else is today's.
		var d := id.substr(6).split("-")
		var ok := d.size() == 3 and d[0].length() == 4 and d[0].is_valid_int() and d[1].is_valid_int() and d[2].is_valid_int() \
			and d[1].to_int() >= 1 and d[1].to_int() <= 12 and d[2].to_int() >= 1 and d[2].to_int() <= 31
		return id if ok else daily_id()
	if id.begins_with("random:"):
		return id if id.substr(7).is_valid_int() else "random:%d" % (randi() % 100000)
	if not find(id).is_empty():
		return id
	return "greenhill"

static var _last_generated: RaceTrack

## The generator seed of a random:<n> or daily:<date> id.
static func seed_of(id: String) -> int:
	return int(id.substr(7)) if id.begins_with("random:") else hash(id) & 0x7fffffff

## Builds the track for a concrete id. Generated ones are kept for the next
## call (the host asks for the lap count, then the scene builds the track).
static func build(id: String) -> RaceTrack:
	if id.begins_with("random:") or id.begins_with("daily:"):
		if _last_generated != null and _last_generated.id == id:
			return _last_generated
		_last_generated = generate(seed_of(id), id)
		return _last_generated
	var d := find(id)
	if d.is_empty():
		d = defs()[0]
	return RaceTrack.from_def(d)

# --- Random circuits --------------------------------------------------------------

## A seeded random circuit: points on a wobbly ring, pushed in and out,
## checked by RaceTrack's validator; a few tries with derived seeds until
## one passes (the result depends only on the seed).
## Generated circuits are a little wider than the hand-made ones (92):
## nobody has learned them, so they forgive a late turn-in more.
const GEN_HW := 104.0
## Bump when generate() lays out a given seed differently: bests and ghosts
## saved on random/daily ids then belong to another road (RaceRecords).
const GEN_VERSION := 3

static func generated(id: String) -> bool:
	return id.begins_with("random:") or id.begins_with("daily:")

static func generate(seed: int, id: String) -> RaceTrack:
	var themes := ["meadow", "desert", "snow", "night", "harbor", "volcano"]
	# The layout style is the seed's own, whatever the attempt: ring styles
	# need more tries to come out with character than eights, and drawing
	# the style afresh each try would make most circuits eights. Late tries
	# take any style.
	var pick := RandomNumberGenerator.new()
	pick.seed = seed * 31337 + 5
	var seed_style := pick.randi() % 4
	for attempt in range(40):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed * 7919 + attempt * 104729 + 17
		var n := rng.randi_range(9, 14)
		var rx := rng.randf_range(1350.0, 1900.0)
		var ry := rng.randf_range(850.0, 1150.0)
		var c := Vector2(rx + 500.0, ry + 500.0)
		var pts: Array = []
		var phase := rng.randf() * TAU
		# Four kinds of layout, so random circuits are not all potatoes:
		# a ring with a bay and a tongue across from it; a ring with two or
		# three deep bays (S-bends and kinks); a ring with a tongue or two
		# (hairpins at the tip); a lopsided figure eight over its own bridge.
		# Whatever comes out must pass has_character().
		var style := seed_style if attempt < 30 else rng.randi() % 4
		var ks: Array = []
		var angs: Array = []
		if style == 3:
			n = rng.randi_range(14, 18)
			pts = _wobbly_eight(rng, n)
		for i in range(n if style != 3 else 0):
			angs.append(phase + TAU * (float(i) + rng.randf_range(-0.25, 0.25)) / n)
			match style:
				0:
					ks.append(rng.randf_range(0.78, 1.02))
				1:
					ks.append(rng.randf_range(0.82, 1.05))
				_:
					ks.append(rng.randf_range(0.7, 0.92))
		if style == 0:
			# A bay, and a tongue across the ring from it.
			var at := rng.randi() % n
			_bay(rng, ks, at)
			_tongue(rng, ks, angs, (at + n / 2) % n)
		elif style == 1:
			var at := rng.randi() % n
			for b in range(rng.randi_range(2, 3)):
				_bay(rng, ks, at)
				at = (at + rng.randi_range(2, n / 2)) % n
		elif style == 2:
			var at := rng.randi() % n
			for b in range(rng.randi_range(1, 2)):
				_tongue(rng, ks, angs, at)
				at = (at + n / 2) % n
		for i in range(n if style != 3 else 0):
			pts.append([c.x + cos(angs[i]) * rx * ks[i], c.y + sin(angs[i]) * ry * ks[i]])
		# Ease corners tighter than the barriers allow (they would fold the
		# inner wall) by pulling the nearest control points towards their
		# neighbours, instead of throwing the whole layout away.
		var ok := false
		for relax in range(14):
			var tight: Array = RaceTrack.tightest({"points": pts, "hw": GEN_HW})
			if float(tight[0]) >= float(tight[3]) + 40.0:
				ok = float(tight[2]) > 9000.0 and float(tight[2]) < 17000.0
				break
			var at: Vector2 = tight[1]
			var near := 0
			var nd := INF
			for i in range(n):
				var dd := Vector2(pts[i][0], pts[i][1]).distance_to(at)
				if dd < nd:
					nd = dd
					near = i
			for i: int in [near, (near + 1) % n, (near - 1 + n) % n]:
				var p := Vector2(pts[i][0], pts[i][1])
				var mid := (Vector2(pts[(i - 1 + n) % n][0], pts[(i - 1 + n) % n][1]) + Vector2(pts[(i + 1) % n][0], pts[(i + 1) % n][1])) * 0.5
				var w := 0.35 if i == near else 0.15
				p = p.lerp(mid, w)
				pts[i] = [p.x, p.y]
		if not ok:
			continue
		var theme: String = themes[rng.randi() % themes.size()]
		var features: Array = []
		# On an eight the road crosses itself near 1/4 and 3/4 of the lap:
		# items and pads stay clear of both.
		var item_at := 0.1 if style == 3 else 0.2
		features.append({"kind": "items", "at": item_at + rng.randf() * 0.08, "count": 4})
		features.append({"kind": "items", "at": 0.62 + rng.randf() * 0.08, "count": 4})
		features.append({"kind": "boost", "at": 0.04, "len": 70, "d": 0, "w": 70})
		features.append({"kind": "boost", "at": 0.45 + rng.randf() * 0.1, "len": 70, "d": rng.randf_range(-30, 30), "w": 70})
		if rng.randf() < 0.6:
			features.append({"kind": "jump", "at": 0.35 + rng.randf() * 0.2, "len": 40})
		if theme == "snow":
			features.append({"kind": "ice", "at": 0.78, "len": 240, "d": 0, "w": 140})
		elif rng.randf() < 0.5:
			features.append({"kind": "oil" if rng.randf() < 0.5 else "mud", "at": 0.85, "len": 110, "d": rng.randf_range(-40, 40), "w": 70})
		var def := {
			"id": id, "name": display_name(id), "theme": theme, "laps": 3, "hw": GEN_HW,
			"points": pts, "features": features, "seed": seed,
			"reverse": rng.randf() < 0.5,
		}
		var t := RaceTrack.from_def(def, false)
		if not has_character(t, style == 3):
			continue
		if style == 3:
			var cross := _crossing(t)
			if cross < 0.0:
				continue
			features.append({"kind": "bridge", "at": cross / t.length, "len": 820})
			t._place_features(features)
			t._validate()
		# A jump goes on the straightest stretch of its part of the lap (a car
		# landing in a bend slides into the barrier).
		for f: Dictionary in features:
			if f.kind == "jump":
				f.at = _straightest(t, 0.3, 0.6)
				t._place_features(features)
				t._validate()
		# About a minute of racing, like the hand-made circuits.
		t.laps = clampi(roundi(44000.0 / t.length), 3, 5)
		if t.problems.is_empty() and t.length > 9000.0 and t.length < 17000.0:
			t.finish_build()
			return t
	# Never a broken layout: a known-good circuit under the random name.
	var d: Dictionary = defs()[seed % defs().size()].duplicate()
	d.id = id
	d.name = display_name(id)
	return RaceTrack.from_def(d)

## A bay: one control point pulled deep in (S-bends and kinks).
static func _bay(rng: RandomNumberGenerator, ks: Array, at: int) -> void:
	ks[at] = rng.randf_range(0.32, 0.5)

## A tongue at control point `at`: two tip points far out, close together,
## on narrow sides, so the road runs out, turns back on itself and returns.
static func _tongue(rng: RandomNumberGenerator, ks: Array, angs: Array, at: int) -> void:
	var n := ks.size()
	var tip := rng.randf_range(1.4, 1.6)
	var t1 := (at + 1) % n
	var mid := _ang_mid(float(angs[at]), float(angs[t1]))
	for j: int in [at, t1]:
		ks[j] = tip
		angs[j] = _ang_lerp(float(angs[j]), mid, TONGUE_TIP)
	for j: int in [(at - 1 + n) % n, (at + 2) % n]:
		ks[j] = minf(float(ks[j]), 0.82)
		angs[j] = _ang_lerp(float(angs[j]), mid, TONGUE_SIDE)

## How far a tongue's tip points and its side points close in on its middle.
const TONGUE_TIP := 0.25
const TONGUE_SIDE := 0.35

## The angle `t` of the way from `a` to `b`, the short way round.
static func _ang_lerp(a: float, b: float, t: float) -> float:
	return a + wrapf(b - a, -PI, PI) * t

static func _ang_mid(a: float, b: float) -> float:
	return _ang_lerp(a, b, 0.5)

## Character (audit 4: some fresh circuits were plain blobs, a convex ring
## of gentle bends). A circuit needs CHAR_CORNERS real corners (the road
## turning CHAR_CORNER rad within CHAR_WINDOW px) and something to learn:
## it is an eight, has a hairpin (CHAR_HAIRPIN rad within CHAR_WINDOW px)
## or a bay at least CHAR_BAY of its short side deep inside its outline.
const CHAR_WINDOW := 1000.0
const CHAR_CORNER := 1.05
const CHAR_CORNERS := 3
const CHAR_HAIRPIN := 2.1
const CHAR_BAY := 0.14

static func has_character(t: RaceTrack, eight: bool) -> bool:
	var m := character(t)
	if eight:
		return int(m.corners) >= 2  # its two lobes are corners enough
	return int(m.corners) >= CHAR_CORNERS and (int(m.hairpins) > 0 or float(m.bay) >= CHAR_BAY)

## Corners, hairpins and bay depth (share of the short side) of a circuit.
static func character(t: RaceTrack) -> Dictionary:
	var step := t.length / t.count
	var win := maxi(1, int(CHAR_WINDOW / step))
	# Heading change over each window ahead, from a running sum.
	var turn := PackedFloat32Array()
	turn.resize(t.count)
	var h := 0.0
	for k in range(win):
		h += t.curv[k % t.count] * step
	for a in range(t.count):
		turn[a] = absf(h)
		h += (t.curv[(a + win) % t.count] - t.curv[a]) * step
	# A corner is a run of windows over CHAR_CORNER (start where none is).
	var start := 0
	for a in range(t.count):
		if turn[a] < turn[start]:
			start = a
	var corners := 0
	var hairpins := 0
	var peak := 0.0
	for k in range(t.count + 1):
		var v := turn[(start + k) % t.count]
		if v >= CHAR_CORNER:
			peak = maxf(peak, v)
		elif peak > 0.0:
			corners += 1
			if peak >= CHAR_HAIRPIN:
				hairpins += 1
			peak = 0.0
	# Bay: the deepest the road goes inside its convex outline.
	var pts := PackedVector2Array()
	for i in range(0, t.count, 4):
		pts.append(t.pts[i])
	var hull := Geometry2D.convex_hull(pts)
	var deep := 0.0
	for p in pts:
		var d := INF
		for k in range(hull.size() - 1):
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, hull[k], hull[k + 1])))
		deep = maxf(deep, d)
	var short := minf(t.bounds.size.x, t.bounds.size.y)
	return {"corners": corners, "hairpins": hairpins, "bay": deep / maxf(short, 1.0)}

## Control points of a figure eight with uneven lobes, a tilt and a wobble.
static func _wobbly_eight(rng: RandomNumberGenerator, n: int) -> Array:
	var half_w := rng.randf_range(1450.0, 1850.0)
	var half_h := rng.randf_range(600.0, 780.0)
	var left := rng.randf_range(0.78, 1.0)    # one lobe smaller than the other
	var tilt := rng.randf_range(-0.22, 0.22)
	var c := Vector2(2300.0, 1500.0)
	var out: Array = []
	var phase := rng.randf_range(-0.12, 0.12)
	for i in range(n):
		var t := TAU * (float(i) + phase) / n
		var den := 1.0 + sin(t) * sin(t)
		var p := Vector2(cos(t) / den * half_w, sin(t) * cos(t) / den * half_h * 2.6)
		if p.x < 0.0:
			p *= left
		p *= rng.randf_range(0.93, 1.07)
		p = p.rotated(tilt) + c
		out.append([p.x, p.y])
	return out

## Where a figure eight crosses itself (race distance), or -1.
static func _crossing(t: RaceTrack) -> float:
	var best := INF
	var at := -1.0
	var step := t.length / t.count
	var far := int(2000.0 / step)
	for i in range(0, t.count, 2):
		for j in range(i + far, t.count - far + i, 2):
			var jj := j % t.count
			var dd := t.pts[i].distance_squared_to(t.pts[jj])
			if dd < best:
				best = dd
				at = float(i) * step
	return at if best < 80.0 * 80.0 else -1.0

## The share of the lap between `from` and `to` whose road, from 300 px
## before to 700 px after, turns least.
static func _straightest(t: RaceTrack, from: float, to: float) -> float:
	var step := t.length / t.count
	var back := int(300.0 / step)
	var ahead := int(700.0 / step)
	var best := from
	var best_turn := INF
	for i in range(int(from * t.count), int(to * t.count), 2):
		var turn := 0.0
		for k in range(-back, ahead + 1, 2):
			turn = maxf(turn, absf(t.curv[(i + k + t.count) % t.count]))
		if turn < best_turn:
			best_turn = turn
			best = float(i) / t.count
	return best
