class_name SumoGen
extends RefCounted
## Edgeline's ring generator: a seed (and a size for the number of marbles)
## gives a PLAN, the plan gives a SumoArena, and a ring that a person could
## not play fairly is thrown away and the next attempt tried. Pure maths on
## a RandomNumberGenerator: host and clients build the same ring from
## (VERSION, seed, size), and SumoArena.geometry_hash() proves it.
##
## A plan picks, with weights and rules that keep it readable (at most one
## thing in the middle and one thing on the field):
## - an outline: round, lobed (a trefoil, clover, flower), a polygon, a
##   ring round a hole, or a round with bays bitten out of its edge;
## - in the middle: nothing, tilting plates round a fixed hub, a turntable
##   with one or two bars, a bare bar sweeping on a post, or a big bumper;
## - on the field: nothing, ice (a band, the rim, spokes, patches, the
##   middle) or bumpers (a ring of them, pins near the rim);
## - the crumble: from the edge in, petals bitten first, a spiral sweep,
##   whole rings in steps, or the middle first (a ring left round a hole);
## - a palette, a name and a one-line blurb from what it is.
##
## Validation: enough floor in one piece; fair spawns for every marble
## count of its size (the same room to the edge, none on ice or the
## table, apart from each other, the crumble reaching each about as soon);
## nothing unavoidable (bars and tables slow enough to outrun, bumpers off
## the edge, not too much ice). `problems()` lists what's wrong.

## Bump when a change would build different rings from the same seed.
const VERSION := 4
## Tuning knobs (round 3: ice and plate rings ran shortest):
## ice widths are scaled by ICE_WIDTH, a ring may be at most ICE_MAX ice,
## and plates tilt by PLATE_AMP (radians, lo..hi) over PLATE_PERIOD (s).
const ICE_WIDTH := 0.75
const ICE_MAX := 0.28
const PLATE_AMP := Vector2(0.06, 0.095)
const PLATE_PERIOD := Vector2(9.0, 12.5)
const ATTEMPTS := 24
static var debug := false
static var why := {}
## Size by marble count: 2-3 small, 4-5, 6-8 large. Snug enough that the
## first shoves can already put someone out (and the marbles read big on
## screen): round 4 cut these from 10.4, 10.9 and 12.3.
const SIZE_R := [8.6, 9.4, 11.0]
const SIZE_COUNTS := [[2, 3], [4, 5], [6, 7, 8]]
const MIN_TILES := [48, 70, 100]
## Crumble end (s) by size; tightened for 6-8P to reduce spectator wait.
const END := [88.0, 86.0, 74.0]

static func size_for(count: int) -> int:
	return 0 if count <= 3 else (1 if count <= 5 else 2)

# --- Classic rings --------------------------------------------------------------

static func classic(id: String) -> Dictionary:
	var p := {"variant": id, "name": SumoArena.DEFS[id].name, "blurb": SumoArena.DEFS[id].blurb, "theme": id,
		"shape": {"type": "round", "r": SumoArena.RING, "tidy": false},
		"crumble": {"type": "radial", "grace": SumoArena.GRACE, "end": SumoArena.SHRINK_END, "warn": SumoArena.WARN,
			"noise": SumoArena.NOISE}}
	match id:
		"garden":
			var b: Array = [[0.0, 0.0, 1.0]]
			for k in range(4):
				var q := Vector2.from_angle(PI * 0.25 + k * PI * 0.5) * 5.4
				b.append([q.x, q.y, 0.8])
			for k in range(4):
				var q := Vector2.from_angle(k * PI * 0.5) * 8.6
				b.append([q.x, q.y, 0.6])
			p.bumpers = b
		"frost":
			p.ice = {"type": "band", "r0": 4.0, "r1": 7.4}
		"lotus":
			p.plates = {"n": 4, "hub": SumoArena.HUB, "amp": SumoArena.TILT_AMP, "period": SumoArena.TILT_PERIOD,
				"mode": "breathe", "phase": 0.0, "hub_mode": "square"}
		"turntable":
			p.table = {"r": SumoArena.TABLE_R, "spin": SumoArena.TABLE_SPIN, "arms": 1, "arm_spin": SumoArena.ARM_SPIN}
	return p

# --- Shapes, ice, crumble ---------------------------------------------------------

## The outline's radius at angle a.
static func radius_at(shape: Dictionary, a: float) -> float:
	var r := float(shape.get("r", SumoArena.RING))
	var k := int(shape.get("k", 0))
	var ph := float(shape.get("phase", 0.0))
	match str(shape.get("type", "round")):
		"lobes":
			return r * (1.0 + float(shape.get("amp", 0.15)) * cos(k * (a - ph)))
		"poly":
			var seg := TAU / k
			var x := fposmod(a - ph, seg) - seg * 0.5
			return r * cos(PI / k) / cos(x)
	return r

static func inside(shape: Dictionary, c: Vector2) -> bool:
	var d := c.length()
	if d > radius_at(shape, atan2(c.y, c.x)):
		return false
	if d < float(shape.get("hole", 0.0)):
		return false
	if str(shape.get("type", "")) == "bays":
		var k := int(shape.get("k", 4))
		var ph := float(shape.get("phase", 0.0))
		var br := float(shape.get("bay", 2.6))
		var r := float(shape.get("r", SumoArena.RING))
		for q in range(k):
			if c.distance_to(Vector2.from_angle(ph + TAU * q / k) * r) < br:
				return false
	return true

static func icy(ice: Dictionary, c: Vector2, depth: float) -> bool:
	var d := c.length()
	match str(ice.get("type", "")):
		"band":
			return d > float(ice.r0) and d < float(ice.r1)
		"rim":
			return depth < float(ice.w)
		"core":
			return d < float(ice.r)
		"spokes":
			if d < 2.2:
				return false
			var k := int(ice.k)
			var seg := TAU / k
			var x := fposmod(atan2(c.y, c.x) - float(ice.phase), seg)
			x = minf(x, seg - x)
			return sin(x) * d < float(ice.w)
		"patches":
			var k := int(ice.k)
			for q in range(k):
				if c.distance_to(Vector2.from_angle(float(ice.phase) + TAU * q / k) * float(ice.at)) < float(ice.r):
					return true
	return false

## When a tile goes, as a share of the crumble (0 first, 1 last).
static func crumble_share(cr: Dictionary, t: SumoArena.Tile, ring_r: float, max_depth: float) -> float:
	var c := Vector2(t.rest.x, t.rest.z)
	var erode := t.depth / maxf(0.5, max_depth)
	var a := atan2(c.y, c.x)
	var k := int(cr.get("k", 4))
	var ph := float(cr.get("phase", 0.0))
	match str(cr.get("type", "radial")):
		"radial":
			return 1.0 - clampf(t.dist / SumoArena.RING, 0.0, 1.0)
		"erode":
			return erode
		"petals":
			var w := 0.5 + 0.5 * cos(k * (a - ph))
			return erode - 0.34 * w * clampf(t.dist / 3.0, 0.0, 1.0)
		"spiral":
			# (The rim goes all round first; the sweep shows further in.)
			return 0.8 * erode + 0.2 * fposmod(k * (a - ph) / TAU, 1.0) * clampf(t.dist / 3.0, 0.0, 1.0) * clampf(erode * 3.0, 0.0, 1.0)
		"steps":
			var m := int(cr.get("m", 4))
			return floorf(erode * m * 0.999) / (m - 1) if m > 1 else erode
		"core":
			# The middle goes at mid-round, then the ring round it erodes.
			var core_r := float(cr.get("core", 2.6))
			if t.dist < core_r:
				return 0.42
			return clampf(minf(t.depth, t.dist - core_r) / maxf(1.0, (ring_r - core_r) * 0.5), 0.0, 1.0)
	return erode

# --- Generation -----------------------------------------------------------------

## The ring for this seed and size: the first valid attempt (or, if none
## is, a classic stone ring).
## `attempt` >= 0: build that attempt as it is (a client rebuilding the
## host's ring, which the host already validated).
static func generate(seed_v: int, size := 1, p_crumble := true, attempt := -1) -> SumoArena:
	size = clampi(size, 0, 2)
	if attempt >= 0 and attempt < ATTEMPTS:
		var b := SumoArena.from_plan(plan(seed_v, size, attempt), seed_v)
		b.crumble = p_crumble
		b.gen_attempt = attempt
		return b
	for k in range(ATTEMPTS):
		var p := plan(seed_v, size, k)
		var a := SumoArena.from_plan(p, seed_v)
		a.crumble = p_crumble
		a.gen_attempt = k
		if problems(a, size).is_empty():
			return a
	var fb := SumoArena.from_plan(classic("stone"), seed_v)
	fb.crumble = p_crumble
	fb.variant = SumoArena.GEN
	return fb

static func _pick(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for k: String in weights:
		total += float(weights[k])
	var x := rng.randf() * total
	for k: String in weights:
		x -= float(weights[k])
		if x <= 0.0:
			return k
	return weights.keys()[0]

## A candidate plan (not yet validated).
static func plan(seed_v: int, size: int, attempt := 0) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([VERSION, seed_v, size, attempt])
	var r: float = SIZE_R[size] * rng.randf_range(0.95, 1.06)
	var sh := _pick(rng, {"round": 1.5, "lobes": 3.0, "poly": 2.0, "donut": 1.4, "bays": 1.6})
	var shape := {"type": sh, "r": r, "phase": rng.randf() * TAU}
	match sh:
		"lobes":
			shape.k = [3, 4, 5, 6][rng.randi() % 4]
			shape.amp = rng.randf_range(0.1, 0.2) if int(shape.k) <= 4 else rng.randf_range(0.07, 0.13)
		"poly":
			shape.k = [4, 6, 6, 8][rng.randi() % 4]
			shape.r = r * 1.04
		"donut":
			shape.type = "round"
			shape.hole = rng.randf_range(2.0, 2.9) + size * 0.3
			shape.r = r * 1.05
		"bays":
			shape.k = [3, 4, 5][rng.randi() % 3]
			shape.bay = rng.randf_range(2.0, 2.7)
			shape.r = r * 1.05
	var hole := float(shape.get("hole", 0.0)) > 0.0
	var mid := "none" if hole else _pick(rng, {"none": 2.5, "plates": 2.0, "table": 2.0, "bar": 1.4, "bumper": 1.0})
	var field := _pick(rng, {"none": 2.0, "ice": 2.6, "bumpers": 2.0 if mid != "plates" else 0.0})
	var p := {"variant": SumoArena.GEN, "gen": VERSION, "seed": seed_v, "size": size, "shape": shape, "mid": mid, "field": field}
	var bumpers: Array = []
	match mid:
		"plates":
			var n: int = [3, 4, 4, 6][rng.randi() % 4]
			p.plates = {"n": n, "hub": rng.randf_range(1.6, 2.4), "amp": rng.randf_range(PLATE_AMP.x, PLATE_AMP.y),
				"period": rng.randf_range(PLATE_PERIOD.x, PLATE_PERIOD.y), "mode": "wave" if rng.randf() < 0.5 else "breathe",
				"phase": rng.randf() * TAU}
		"table":
			var tr := rng.randf_range(2.6, 3.5)
			p.table = {"r": tr, "spin": rng.randf_range(0.5, 0.82) * (1.0 if rng.randf() < 0.5 else -1.0),
				"arms": 1 if rng.randf() < 0.6 else 2, "arm_spin": 0.0}
			p.table.arm_spin = -signf(float(p.table.spin)) * rng.randf_range(0.9, 1.3)
		"bar":
			var bar := minf(r * rng.randf_range(0.42, 0.52), 6.2)
			p.table = {"r": 0.0, "spin": 0.0, "arms": 1, "bar": bar, "arm_spin": rng.randf_range(0.42, 0.62) * (1.0 if rng.randf() < 0.5 else -1.0)}
		"bumper":
			bumpers.append([0.0, 0.0, rng.randf_range(0.9, 1.2)])
	match field:
		"ice":
			var kinds := {"band": 2.0, "rim": 1.2, "spokes": 1.6, "patches": 1.6, "core": 1.0 if mid == "none" and not hole else 0.0}
			var ice := {"type": _pick(rng, kinds), "phase": rng.randf() * TAU}
			match str(ice.type):
				"band":
					var r0 := rng.randf_range(0.3, 0.5) * r
					ice.r0 = maxf(r0, float(shape.get("hole", 0.0)) + 1.5)
					ice.r1 = float(ice.r0) + rng.randf_range(2.2, 3.4) * ICE_WIDTH
				"rim":
					ice.w = rng.randf_range(1.4, 2.2) * ICE_WIDTH
				"core":
					ice.r = rng.randf_range(2.2, 3.4) * ICE_WIDTH
				"spokes":
					ice.k = [3, 4, 5, 6][rng.randi() % 4]
					ice.w = rng.randf_range(0.8, 1.2) * ICE_WIDTH
				"patches":
					ice.k = [3, 4, 5, 6][rng.randi() % 4]
					ice.r = rng.randf_range(1.6, 2.3) * ICE_WIDTH
					ice.at = rng.randf_range(0.45, 0.62) * r
			p.ice = ice
		"bumpers":
			var k: int = [3, 4, 5, 6][rng.randi() % 4]
			var at := rng.randf_range(0.38, 0.62) * r
			var br := rng.randf_range(0.55, 0.85)
			var ph := rng.randf() * TAU
			for q in range(k):
				var v := Vector2.from_angle(ph + TAU * q / k) * at
				bumpers.append([v.x, v.y, br])
	if not bumpers.is_empty():
		p.bumpers = bumpers
	# The crumble.
	var kinds := {"erode": 2.5, "petals": 2.0, "spiral": 1.6, "steps": 1.4,
		"core": 1.2 if mid == "none" and not hole and str(p.get("ice", {}).get("type", "")) != "core" and bumpers.is_empty() else 0.0}
	var cr := {"type": _pick(rng, kinds), "k": [3, 4, 5, 6][rng.randi() % 4], "phase": rng.randf() * TAU,
		"grace": rng.randf_range(6.5, 8.5), "end": float(END[size]) + rng.randf_range(-3.0, 4.0),
		"noise": rng.randf_range(0.3, 0.6), "warn": SumoArena.WARN}
	if sh == "lobes" or sh == "poly" or sh == "bays":
		cr.k = int(shape.k)
		cr.phase = float(shape.phase)
	match str(cr.type):
		"steps":
			cr.m = rng.randi_range(4, 6)
			cr.warn = 2.6
			cr.noise = 0.0
		"core":
			cr.core = rng.randf_range(2.2, 3.2)
	p.crumble = cr
	p.theme = _theme_for(rng, p)
	p.name = _name_for(rng, p)
	p.blurb = _blurb_for(p)
	return p

const THEME_IDS := ["stone", "garden", "frost", "lotus", "turntable", "ember", "jade", "dune", "dusk", "coral"]

static func _theme_for(rng: RandomNumberGenerator, p: Dictionary) -> String:
	var w := {}
	for t: String in THEME_IDS:
		w[t] = 1.0
	if p.has("ice"):
		# (Round 5: 4.0 made every other ice ring the same pale blue.)
		w.frost = 2.2
		w.jade = 1.8
		w.coral = 1.4
		w.ember = 0.2
		w.dune = 0.3
	if p.has("plates"):
		w.lotus = 3.0
		w.coral = 2.0
	if p.has("table") or str(p.mid) == "bar":
		w.turntable = 3.0
		w.dusk = 2.0
	if p.has("bumpers"):
		w.garden = 3.0
		w.coral = 1.5
	return _pick(rng, w)

const ADJ := {"stone": ["Stone", "Old", "Granite"], "garden": ["Moss", "Meadow", "Clover"], "frost": ["Frost", "Glacier", "Rime"],
	"lotus": ["Lotus", "Pearl", "Lily"], "turntable": ["Neon", "Night", "Arcade"], "ember": ["Ember", "Cinder", "Lava"],
	"jade": ["Jade", "Teal", "Lagoon"], "dune": ["Dune", "Sand", "Sun"], "dusk": ["Dusk", "Violet", "Twilight"],
	"coral": ["Coral", "Reef", "Shell"]}

static func _name_for(rng: RandomNumberGenerator, p: Dictionary) -> String:
	var adj: Array = ADJ[p.theme]
	var noun := "Ring"
	var sh: Dictionary = p.shape
	match str(sh.type):
		"lobes": noun = {3: "Trefoil", 4: "Clover", 5: "Flower", 6: "Rosette"}[int(sh.k)]
		"poly": noun = {4: "Square", 6: "Hex", 8: "Octagon"}[int(sh.k)]
		"bays": noun = "Bays"
	if float(sh.get("hole", 0.0)) > 0.0:
		noun = "Halo"
	match str(p.mid):
		"plates": noun = "Plates" if noun == "Ring" else noun + " Plates"
		"table": noun = "Spin" if noun == "Ring" else noun + " Spin"
		"bar": noun = "Sweep" if noun == "Ring" else noun + " Sweep"
	if noun == "Ring" and p.has("ice"):
		noun = "Glaze"
	if noun == "Ring" and p.has("bumpers"):
		noun = "Pins"
	return "%s %s" % [adj[rng.randi() % adj.size()], noun]

static func _blurb_for(p: Dictionary) -> String:
	var bits: PackedStringArray = []
	match str(p.mid):
		"plates": bits.append("%d plates %s round a fixed hub" % [int(p.plates.n), "tilt in a wave" if str(p.plates.mode) == "wave" else "breathe up and down"])
		"table": bits.append("the middle spins under %s" % ("a bar" if int(p.table.arms) == 1 else "two bars"))
		"bar": bits.append("a long bar sweeps round the middle")
		"bumper": bits.append("a big bumper holds the middle")
	if p.has("ice"):
		bits.append({"band": "a band of ice", "rim": "an icy rim", "core": "an ice-slick middle", "spokes": "spokes of ice",
			"patches": "patches of ice"}[str(p.ice.type)])
	if p.has("bumpers") and str(p.mid) != "bumper":
		bits.append("bumpers round the field")
	if float(p.shape.get("hole", 0.0)) > 0.0:
		bits.append("a hole in the middle")
	var cr: String = {"erode": "the edge crumbles in", "petals": "petals bite in first", "spiral": "the crumble sweeps round",
		"steps": "whole rings drop at once", "core": "the middle drops at half time"}[str(p.crumble.type)]
	bits.append(cr)
	var s := ", ".join(bits)
	return s.left(1).to_upper() + s.substr(1) + "."

# --- Validation -----------------------------------------------------------------

## What makes this ring unplayable or unfair (empty: fine).
static func problems(a: SumoArena, size: int) -> PackedStringArray:
	var out: PackedStringArray = []
	if a.tiles.size() < int(MIN_TILES[size]):
		out.append("too small (%d tiles)" % a.tiles.size())
		return out
	var ice := 0
	for t in a.tiles:
		if t.slick:
			ice += 1
	if ice > a.tiles.size() * ICE_MAX:
		out.append("too much ice (%d of %d)" % [ice, a.tiles.size()])
	# Bars and tables you can outrun; bumpers you can pass by the edge.
	if not a.arms.is_empty():
		var tip := absf(a.arms[0].omega) * a.arms[0].half.x
		if tip > 4.8:
			out.append("bar too fast (%.1f m/s at the tip)" % tip)
	if absf(a.spin) * a.table_r > 3.0:
		out.append("table too fast")
	for b in a.bumpers:
		if b.tile < 0:
			out.append("bumper off the floor")
			continue
		var room := a.tiles[b.tile].depth - b.r
		if room < 1.6:
			out.append("bumper too close to the edge (%.1f m)" % room)
	# The deepest standing ground near the end must be a real place to fight.
	var last := 0
	for t in a.tiles:
		if t.drop_at >= a.end_time - 12.0:
			last += 1
	if last < 5:
		out.append("nothing to stand on near the end (%d tiles)" % last)
	# Fair spawns for every marble count of this size.
	for n: int in SIZE_COUNTS[size]:
		var sp := fair_spawns(a, n, true)
		if sp.is_empty():
			out.append("no fair spawns for %d" % n)
		else:
			a._spawns[n] = sp
	return out

## Room to the edge (m) at p, from the tiles' depths (bilinear), negative off the floor.
static func clearance(a: SumoArena, p: Vector2) -> float:
	var g := p / SumoArena.TILE
	var i0 := floori(g.x)
	var j0 := floori(g.y)
	var fx := g.x - i0
	var fy := g.y - j0
	var v := 0.0
	for di in [0, 1]:
		for dj in [0, 1]:
			var k: int = a._index.get(Vector2i(i0 + di, j0 + dj), -1)
			var d := (a.tiles[k].depth + SumoArena.TILE * 0.5) if k >= 0 else -SumoArena.TILE * 0.5
			v += d * (fx if di == 1 else 1.0 - fx) * (fy if dj == 1 else 1.0 - fy)
	return v - SumoArena.TILE * 0.5

## n fair spawn points (Vector2), or [] when none is fair (`strict`), else
## the least unfair. Spawns sit at evenly spaced angles, each pulled in
## along its ray until it has the same room to the edge as the others, so
## lobes and bays can't hand anyone a worse start.
static func fair_spawns(a: SumoArena, n: int, strict := false) -> Array:
	_prepare(a)
	var best: Array = []
	var best_score := -INF
	var loose: Array = []
	var loose_score := -INF
	for room in [3.6, 3.0, 2.5, 2.1]:
		for s in range(12):
			var off := TAU / n * s / 12.0 + 0.13
			var r := _spawns_at(a, n, off, room)
			if float(r[0]) > best_score and bool(r[2]):
				best_score = float(r[0])
				best = r[1]
			if float(r[0]) > loose_score:
				loose_score = float(r[0])
				loose = r[1]
		if not best.is_empty():
			return best
	return [] if strict else loose

## [score, points, fair] for n spawns at angle offset off, `room` m from the edge.
static func _spawns_at(a: SumoArena, n: int, off: float, room: float) -> Array:
	var pts: Array = []
	var lo := INF
	var hi := -INF
	var c_lo := INF
	var c_hi := -INF
	var s_lo := INF
	var s_hi := -INF
	var plated := -1
	var ok := true
	var r_lo := maxf(2.6, a.hole_r + 1.6)
	for q in range(n):
		# Along its ray, or a little to either side (round a spoke of ice, say).
		var found := Vector2.INF
		for da in [0.0, 0.07, -0.07, 0.14, -0.14, 0.21, -0.21]:
			var dir := Vector2.from_angle(off + TAU * q / n + da)
			# (No point further out can have `room` to the edge.)
			var r := a.ring_r + SumoArena.TILE * 0.5 - room
			while r >= r_lo:
				var p := dir * r
				var k := a.tile_index(p)
				if k >= 0 and a.spawn_bad[k] == 0 and clearance(a, p) >= room:
					found = p
					break
				r -= 0.25
			if found != Vector2.INF:
				break
		if found == Vector2.INF:
			if debug:
				why["ray"] = int(why.get("ray", 0)) + 1
			return [-INF, pts, false]
		var k2 := a.tile_index(found)
		var on_plate := 1 if a.tiles[k2].plate >= 0 else 0
		if plated >= 0 and on_plate != plated:
			ok = false
		plated = on_plate
		var c := clearance(a, found)
		lo = minf(lo, c)
		hi = maxf(hi, c)
		c_lo = minf(c_lo, found.length())
		c_hi = maxf(c_hi, found.length())
		s_lo = minf(s_lo, a.tiles[k2].drop_at)
		s_hi = maxf(s_hi, a.tiles[k2].drop_at)
		pts.append(found)
	var gap := INF
	for q in range(n):
		gap = minf(gap, (pts[q] as Vector2).distance_to(pts[(q + 1) % n]))
	var spread := hi - lo
	var mid_spread := c_hi - c_lo
	ok = ok and spread <= 0.7 and mid_spread <= 3.2 and gap >= 2.6 and s_hi - s_lo <= 16.0
	if debug:
		for w in [["spread", spread > 0.7], ["mid", mid_spread > 3.2], ["gap", gap < 2.6], ["soon", s_hi - s_lo > 16.0], ["plate", not ok and spread <= 0.7 and mid_spread <= 3.2 and gap >= 2.6 and s_hi - s_lo <= 16.0]]:
			if w[1]:
				why[w[0]] = int(why.get(w[0], 0)) + 1
	return [room - spread * 2.0 - mid_spread * 0.4 - (s_hi - s_lo) * 0.1 + minf(gap, 5.0) * 0.2, pts, ok]

## Per tile: whether a marble may start there (not on or beside ice, not
## under the bars, not by a bumper).
static func _prepare(a: SumoArena) -> void:
	if a.spawn_bad.size() == a.tiles.size():
		return
	a.spawn_bad.resize(a.tiles.size())
	var reach := 0.0
	if a.post != null:
		reach = maxf(a.table_r, a.arms[0].half.x if not a.arms.is_empty() else 0.0) + 1.0
	for k in range(a.tiles.size()):
		var t := a.tiles[k]
		var c := Vector2(t.rest.x, t.rest.z)
		var bad := t.slick or c.length() < reach
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var m: int = a._index.get(Vector2i(t.i, t.j) + d, -1)
			if m >= 0 and a.tiles[m].slick:
				bad = true
		for b in a.bumpers:
			if c.distance_to(b.pos) < b.r + 1.6:
				bad = true
		a.spawn_bad[k] = 1 if bad else 0
