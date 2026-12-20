class_name SumoArena
extends MarbleCourse
## One Edgeline ring: square stone tiles floating over the void, built as a
## Dropline MarbleCourse so Dropline's MarblePhysics rolls marbles on it
## unchanged. Everything here is plain data and maths, a function of a PLAN
## (SumoGen: a generated one from a seed, or a classic ring) and the arena
## clock, so the host and every client agree on which tile is where without
## sending tiles.
##
## A plan says: the outline (round, lobed, a polygon, a ring with a hole, or
## a round with bays bitten out), which tiles are ice, the bumpers, tilting
## plates round a fixed hub, a turntable with bars or a bare sweeping bar,
## and the crumble: each tile's drop time from a pattern over the round
## (from the edge in, petals, a spiral, steps, or the middle first), plus a
## little noise. A tile shakes red for `warn` seconds, then falls away. By
## `end_time` nothing is left, so a round always ends.

const TILE := 1.5
## Classic rings: tile centres within this radius.
const RING := 11.6
## Classic crumble: arena clock before the first tile goes, and when the last one does.
const GRACE := 13.0
const SHRINK_END := 82.0
const WARN := 1.7
## Generated rings: the outer BITE of the crumble (by share) goes in step
## with time, so the rim is eaten early; the rest shrinks the standing area
## evenly, as before round 4.
const BITE := 0.35
## ... at this share of the span per share of the crumble (under 1: faster than in step).
const BITE_PACE := 0.75
const DROP_G := 14.0
const NOISE := 0.9
const SPAWN_R := 7.0
## Classic turntable and lotus plates.
const TABLE_R := 3.3
const TABLE_SPIN := 0.75
const ARM_SPIN := -1.3
const TILT_AMP := 0.122
const TILT_PERIOD := 9.0
const HUB := 2.25
## The id of a generated ring.
const GEN := "gen"

const DEFS := {
	"stone": {"name": "Stone Ring", "blurb": "A plain round of stone tiles. The edge crumbles in."},
	"garden": {"name": "Bumper Garden", "blurb": "Springy bumpers fling whatever touches them."},
	"frost": {"name": "Frost Ring", "blurb": "A band of ice round the middle: no grip, keep your line."},
	"lotus": {"name": "Lotus Plates", "blurb": "Four plates breathe up and down: bowl, flat, dome."},
	"turntable": {"name": "Turntable", "blurb": "The middle spins, and a bar sweeps across it."},
}
const ORDER := ["stone", "garden", "frost", "lotus", "turntable"]

class Tile:
	var i := 0
	var j := 0
	## Box centre at rest (top face at y = 0).
	var rest := Vector3.ZERO
	var dist := 0.0
	## Metres to the outline's nearest edge (at the start).
	var depth := 0.0
	var drop_at := INF
	## Tilting plate (index), -1 fixed.
	var plate := -1
	var slick := false
	var box: MarbleCourse.Box
	var moved := false
	## How far it has dropped now (m).
	var dy := 0.0

class Bumper:
	var pos := Vector2.ZERO
	var r := 0.8
	## The tile it stands on (falls with it), -1 none.
	var tile := -1
	## Top of the ground under it now (y).
	var y := 0.0
	var alive := true

## "stone".."turntable" or GEN.
var variant := "stone"
var arena_seed := 0
## Which of SumoGen's attempts this is (-1: classic, or the fallback).
var gen_attempt := -1
var plan := {}
var tiles: Array[Tile] = []
var bumpers: Array[Bumper] = []
## Plates: count, hub (m from the middle to each hinge), tilt, period, how
## they move ("breathe": all together, "wave": one after another round).
var plates := 0
var plate_hub := HUB
var tilt_amp := TILT_AMP
var tilt_period := TILT_PERIOD
var tilt_mode := "breathe"
var plate_phase := 0.0
var _plate_dirs: Array[Vector3] = []
## Turntable: radius (0 none) and spin (rad/s); bars (Dropline Sweepers)
## turn over the middle on a post, with or without a table under them.
var table_r := 0.0
var spin := 0.0
var table_drop := INF
var arms: Array[Sweeper] = []
var post: MarbleCourse.Box
## The arm (the first bar), for older readers.
var arm: Sweeper
## Crumble timing for this ring.
var grace := GRACE
var end_time := SHRINK_END
var warn := WARN
## Outermost tile centre (m), and a hole in the middle (0 none).
var ring_r := RING
var hole_r := 0.0
## False in the warm-up: nothing crumbles.
var crumble := true
## Current tilt per plate (rad).
var tilts := PackedFloat32Array()
## The tilt of plate 0 (older readers).
var tilt := 0.0
var _index := {}
var _extras: Array = []
var _t := -1.0
var _spawns := {}
## Per tile: no start here (SumoGen's spawn check).
var spawn_bad := PackedByteArray()
var _standing_t := -1.0
var _standing := 0
var _standing_r := 0.0

static func ids() -> Array:
	return ORDER.duplicate()

static func has(id: String) -> bool:
	return DEFS.has(id) or id == GEN

static func display_name(id: String) -> String:
	if id == GEN:
		return "Generated ring"
	return str(DEFS.get(id, {}).get("name", id.capitalize()))

## A classic ring by id, or (GEN) the generated ring for this seed and size
## (0 small: 2-3 marbles, 1: 4-5, 2 large: 6-8).
static func make(arena_id: String, p_seed := 0, p_crumble := true, size := 1, attempt := -1) -> SumoArena:
	if arena_id == GEN:
		return SumoGen.generate(p_seed, size, p_crumble, attempt)
	var a := from_plan(SumoGen.classic(arena_id if DEFS.has(arena_id) else ORDER[0]), p_seed)
	a.crumble = p_crumble
	return a

## The ring for a plan (SumoGen). `p_seed` jitters the crumble.
static func from_plan(p: Dictionary, p_seed := 0) -> SumoArena:
	var a := SumoArena.new()
	a._build(p, p_seed)
	return a

## Classic: when a tile `e` metres from the middle drops (arena clock).
static func drop_time(e: float) -> float:
	return GRACE + (1.0 - clampf(e, 0.0, RING) / RING) * (SHRINK_END - GRACE)

func set_crumble(on: bool) -> void:
	crumble = on
	_t = -1.0
	_standing_t = -1.0

func _build(p: Dictionary, s: int) -> void:
	plan = p
	variant = str(p.get("variant", "stone"))
	arena_seed = s
	id = variant
	name = str(p.get("name", "Ring"))
	theme = str(p.get("theme", variant))
	blurb = str(p.get("blurb", ""))
	# A one-sample "centre line": MarblePhysics tracks progress on it (unused here).
	path = PackedVector3Array([Vector3.ZERO])
	dist = PackedFloat32Array([0.0])
	dirs = PackedVector3Array([Vector3(0, 0, -1)])
	marks = PackedByteArray([0])
	start = Gate.new()
	finish = Gate.new()
	finish.pos = Vector3(0, -1000, 0)
	finish.path_i = 1 << 30
	var shape: Dictionary = p.get("shape", {"type": "round", "r": RING})
	var cr: Dictionary = p.get("crumble", {})
	grace = float(cr.get("grace", GRACE))
	end_time = float(cr.get("end", SHRINK_END))
	warn = float(cr.get("warn", WARN))
	hole_r = float(shape.get("hole", 0.0))
	# The outline: every grid cell whose centre is inside, then tidied
	# (no tile hanging on by one side, one connected piece).
	var cells := {}
	var reach := float(shape.get("r", RING)) * 1.5 + TILE
	var n := int(ceil(reach / TILE))
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			if SumoGen.inside(shape, Vector2(i, j) * TILE):
				cells[Vector2i(i, j)] = true
	if bool(shape.get("tidy", true)):
		cells = _tidy(cells)
	var keys: Array = cells.keys()
	keys.sort()
	ring_r = 0.0
	for k: Vector2i in keys:
		var t := Tile.new()
		t.i = k.x
		t.j = k.y
		var c := Vector2(k) * TILE
		t.dist = c.length()
		t.rest = Vector3(c.x, -THICK * 0.5, c.y)
		ring_r = maxf(ring_r, t.dist)
		_index[k] = tiles.size()
		tiles.append(t)
	widths = PackedFloat32Array([ring_r * 2.0])
	_depths(cells)
	# Surfaces: ice and plates.
	var ice: Dictionary = p.get("ice", {})
	var pl: Dictionary = p.get("plates", {})
	plates = int(pl.get("n", 0))
	if plates > 0:
		plate_hub = float(pl.get("hub", HUB))
		tilt_amp = float(pl.get("amp", TILT_AMP))
		tilt_period = float(pl.get("period", TILT_PERIOD))
		tilt_mode = str(pl.get("mode", "breathe"))
		plate_phase = float(pl.get("phase", 0.0))
		for q in range(plates):
			var ang := plate_phase + TAU * q / plates
			_plate_dirs.append(Vector3(cos(ang), 0.0, sin(ang)))
		tilts.resize(plates)
	for t in tiles:
		var c := Vector2(t.rest.x, t.rest.z)
		t.slick = SumoGen.icy(ice, c, t.depth)
		if plates > 0:
			t.plate = _plate_of(c, t, str(pl.get("hub_mode", "poly")))
		var tint := T_ICE if t.slick else (T_FLOOR if posmod(t.i + t.j, 2) == 0 else T_ALT)
		t.box = Box.new(t.rest, Basis.IDENTITY, Vector3(TILE * 0.5, THICK * 0.5, TILE * 0.5), SLICK if t.slick else SOLID, tint)
		boxes.append(t.box)
	# The crumble: a share 0 (first) .. 1 (last) per tile, plus noise.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([variant, s, int(p.get("gen", 0))])
	var noise := float(cr.get("noise", NOISE))
	var span := end_time - grace
	var max_depth := 0.0
	for t in tiles:
		max_depth = maxf(max_depth, t.depth)
	for t in tiles:
		var f := clampf(SumoGen.crumble_share(cr, t, ring_r, max_depth), 0.0, 1.0)
		if variant == GEN:
			# The outer band goes early (round 4: by 20 s the ring has closed
			# in on the start spots, so the first shoves can put someone
			# out); the middle lingers for the last duels.
			var bitten := BITE * BITE_PACE
			if f < BITE:
				f *= BITE_PACE
			else:
				var g := (f - BITE) / (1.0 - BITE)
				f = bitten + (1.0 - bitten) * (1.0 - (1.0 - g) * (1.0 - g))
		t.drop_at = grace + clampf(f, 0.0, 1.0) * span + rng.randf_range(-noise, noise) * span / ring_r
		t.drop_at = clampf(t.drop_at, grace, end_time)
	# Bumpers.
	for b: Array in p.get("bumpers", []):
		_bumper(Vector2(float(b[0]), float(b[1])), float(b[2]))
	# Turntable and bars.
	var tb: Dictionary = p.get("table", {})
	if not tb.is_empty():
		table_r = float(tb.get("r", 0.0))
		spin = float(tb.get("spin", 0.0)) if table_r > 0.0 else 0.0
		var bar := float(tb.get("bar", table_r - 0.3))
		var narm := int(tb.get("arms", 1))
		var arm_spin := float(tb.get("arm_spin", ARM_SPIN))
		# The table (or the middle under a bare bar) drops in one piece, when its first tile would.
		var hub_r := maxf(table_r, 0.9)
		table_drop = INF
		for t in tiles:
			if t.dist < hub_r + 0.3:
				table_drop = minf(table_drop, t.drop_at)
		for t in tiles:
			if t.dist < hub_r + 0.3:
				t.drop_at = table_drop
		for q in range(narm):
			arms.append(Sweeper.new(Vector3(0, 0.36, 0), Vector3(bar, 0.36, 0.2), arm_spin, PI * q / maxi(1, narm)))
		arm = arms[0] if not arms.is_empty() else null
		post = Box.new(Vector3(0, 0.55, 0), Basis.IDENTITY, Vector3(0.42, 0.55, 0.42), SOLID, T_POST)
		_extras = []
		for sw in arms:
			_extras.append(sw)
		_extras.append(post)
		obstacles.append([Vector2.ZERO, 0.6])
	update(0.0)

## Drops tiles held by fewer than two sides (they read as noise and catch
## marbles oddly) and keeps the largest connected piece.
static func _tidy(cells: Dictionary) -> Dictionary:
	var sides := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var changed := true
	while changed:
		changed = false
		for k: Vector2i in cells.keys():
			var nb := 0
			for d: Vector2i in sides:
				if cells.has(k + d):
					nb += 1
			if nb < 2:
				cells.erase(k)
				changed = true
	var best := {}
	var seen := {}
	var all: Array = cells.keys()
	all.sort()
	for k0: Vector2i in all:
		if seen.has(k0):
			continue
		var part := {}
		var todo: Array[Vector2i] = [k0]
		seen[k0] = true
		while not todo.is_empty():
			var k: Vector2i = todo.pop_back()
			part[k] = true
			for d: Vector2i in sides:
				var m: Vector2i = k + d
				if cells.has(m) and not seen.has(m):
					seen[m] = true
					todo.append(m)
		if part.size() > best.size():
			best = part
	return best

## Each tile's distance to the outline (the nearest cell that isn't floor).
func _depths(cells: Dictionary) -> void:
	var edge: Array[Vector2] = []
	var near := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	var seen := {}
	for k: Vector2i in cells:
		for d: Vector2i in near:
			var m: Vector2i = k + d
			if not cells.has(m) and not seen.has(m):
				seen[m] = true
				edge.append(Vector2(m) * TILE)
	for t in tiles:
		var c := Vector2(t.rest.x, t.rest.z)
		var best := INF
		for e in edge:
			best = minf(best, c.distance_squared_to(e))
		t.depth = maxf(0.0, sqrt(best) - TILE * 0.5)

## Which plate a tile is on (-1: the fixed hub).
func _plate_of(c: Vector2, t: Tile, hub_mode: String) -> int:
	if hub_mode == "square":
		# Classic lotus: a 3x3 hub, plates by quarter.
		if maxi(absi(t.i), absi(t.j)) <= 1:
			return -1
		return posmod(int(roundf((atan2(c.y, c.x) - plate_phase) / (TAU / plates))), plates)
	var q := posmod(int(roundf((atan2(c.y, c.x) - plate_phase) / (TAU / plates))), plates)
	var u := _plate_dirs[q]
	# Every plate tile lies beyond its hinge line (the hub is a regular polygon).
	if Vector2(u.x, u.z).dot(c) < plate_hub + TILE * 0.5:
		return -1
	return q

func _bumper(p: Vector2, r: float) -> void:
	var b := Bumper.new()
	b.pos = p
	b.r = r
	b.tile = tile_index(p)
	bumpers.append(b)
	obstacles.append([p, r])

## The tile under (x, z), -1 none.
func tile_index(p: Vector2) -> int:
	return int(_index.get(Vector2i(roundi(p.x / TILE), roundi(p.y / TILE)), -1))

## Plate q's tilt at t (rad; positive lifts its outer edge).
func plate_tilt(q: int, t: float) -> float:
	if plates <= 0:
		return 0.0
	var ph := TAU * t / tilt_period
	if tilt_mode == "wave":
		ph -= TAU * q / plates
	return -tilt_amp * sin(ph)

func tilt_angle(t: float) -> float:
	return plate_tilt(0, t)

## A plate's outward direction.
func plate_dir(q: int) -> Vector3:
	return _plate_dirs[q]

## How far a tile has dropped at t (0: in place).
func _drop(at: float, t: float) -> float:
	if not crumble or t < at:
		return 0.0
	var k := t - at
	return 0.5 * DROP_G * k * k

## Moves every tile, bumper and turntable part to arena time t.
func update(t: float) -> void:
	if t == _t:
		return
	_t = t
	var bases: Array[Basis] = []
	var hinges: Array[Vector3] = []
	for q in range(plates):
		var u := _plate_dirs[q]
		tilts[q] = plate_tilt(q, t)
		bases.append(Basis(Vector3.UP.cross(u), tilts[q]))
		hinges.append(u * plate_hub)
	tilt = tilts[0] if plates > 0 else 0.0
	for tile in tiles:
		var dy := _drop(tile.drop_at, t)
		tile.dy = dy
		if tile.plate < 0 and dy == 0.0:
			if tile.moved:
				tile.box.center = tile.rest
				tile.box.basis = Basis.IDENTITY
				tile.box.update_bounds()
				tile.moved = false
			continue
		var c := tile.rest
		var b := Basis.IDENTITY
		if tile.plate >= 0:
			b = bases[tile.plate]
			c = hinges[tile.plate] + b * (tile.rest - hinges[tile.plate])
		if dy > 40.0:
			c.y = -1000.0
		else:
			c.y -= dy
		tile.box.center = c
		tile.box.basis = b
		tile.box.update_bounds()
		tile.moved = true
	for bp in bumpers:
		if bp.tile < 0:
			continue
		var tb := tiles[bp.tile].box
		bp.y = tb.center.y + THICK * 0.5
		bp.alive = bp.y > -1.5
	if post != null:
		var dy := _drop(table_drop, t)
		var y := -1000.0 if dy > 40.0 else -dy
		for sw in arms:
			sw.pivot.y = y + 0.36
		post.center.y = y + 0.55
		post.update_bounds()

## How the table under the middle is turned at t (drawing).
func table_angle(t: float) -> float:
	return spin * t

## The turntable (or the bars' post) is still there at t.
func table_alive(t: float) -> bool:
	return post != null and _drop(table_drop, t) < 1.5

## The pieces a sphere at p (radius r) may touch: the tiles round it and,
## near the middle, the bars and post. A tile in the same plane as the one
## under the marble's centre is left out: touching its edge would only
## nudge the marble along a seam (an internal edge).
func near_sphere(p: Vector3, r: float) -> Array:
	var out: Array = []
	var m := r + 0.2
	var i0 := floori((p.x - m) / TILE + 0.5)
	var i1 := floori((p.x + m) / TILE + 0.5)
	var j0 := floori((p.z - m) / TILE + 0.5)
	var j1 := floori((p.z + m) / TILE + 0.5)
	var under: int = _index.get(Vector2i(roundi(p.x / TILE), roundi(p.z / TILE)), -1)
	var plane := -99
	if under >= 0 and tiles[under].dy == 0.0:
		plane = tiles[under].plate
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var k: int = _index.get(Vector2i(i, j), -1)
			if k < 0:
				continue
			var tile := tiles[k]
			if k != under and plane != -99 and tile.dy == 0.0 and tile.plate == plane:
				continue
			out.append(tile.box)
	if not _extras.is_empty():
		var reach := maxf(table_r, arms[0].half.x if not arms.is_empty() else 0.5) + 1.0 + r
		if p.x * p.x + p.z * p.z < reach * reach:
			out.append_array(_extras)
	return out

## Ground under (x, z) that still stands at t (bots).
func floor_ok(p: Vector2, t: float) -> bool:
	var k := tile_index(p)
	if k >= 0:
		return not crumble or t < tiles[k].drop_at
	return false

## Metres from p along dir to the first missing ground at time t (up to max_d).
func edge_distance(p: Vector2, dir: Vector2, t: float, max_d := 8.0) -> float:
	var d := 0.0
	while d < max_d:
		if not floor_ok(p + dir * d, t):
			return d
		d += 0.5
	return max_d

## Where bots go to hold the middle from p: the middle, or on a ring with a
## hole, the middle of the ring round it.
func home_for(p: Vector2) -> Vector2:
	if hole_r <= 0.0:
		return Vector2.ZERO
	var dir := p.normalized() if p.length() > 0.1 else Vector2(1, 0)
	return dir * (hole_r + (ring_r - hole_r) * 0.45)

## Where marble `slot` of `count` starts: evenly round a circle, as SumoGen
## found fair for this ring (the same room to the edge for everyone).
func spawn(slot: int, count: int) -> Vector3:
	var n := maxi(count, 2)
	var pts: Array = spawn_points(n)
	var p: Vector2 = pts[posmod(slot, n)]
	return Vector3(p.x, MarblePhysics.RADIUS + 0.02, p.y)

## The n start points (classic rings: a circle of SPAWN_R).
func spawn_points(n: int) -> Array:
	if _spawns.has(n):
		return _spawns[n]
	var pts: Array = []
	if variant == GEN:
		pts = SumoGen.fair_spawns(self, n)
	if pts.size() != n:
		pts = []
		for q in range(n):
			pts.append(Vector2.from_angle(TAU * float(q) / n + PI / 8.0) * SPAWN_R)
	_spawns[n] = pts
	return pts

## 0..1 while a tile shakes before it drops, 0 otherwise.
func warn_of(tile: Tile, t: float) -> float:
	if not crumble or t >= tile.drop_at or t < tile.drop_at - warn:
		return 0.0
	return (t - (tile.drop_at - warn)) / warn

## Tiles still standing at t, and the furthest one's distance (HUD, camera).
func _count_standing(t: float) -> void:
	if t == _standing_t:
		return
	_standing_t = t
	_standing = 0
	_standing_r = 0.0
	for tile in tiles:
		if not crumble or t < tile.drop_at:
			_standing += 1
			_standing_r = maxf(_standing_r, tile.dist)

## The share of the ring still standing at t (1 at the start).
func standing_share(t: float) -> float:
	_count_standing(t)
	return float(_standing) / maxf(1.0, tiles.size())

## The radius still standing at t (camera and bots).
func safe_radius(t: float) -> float:
	_count_standing(t)
	return _standing_r

## A hash of everything that shapes play: tiles, surfaces, drop times,
## bumpers, plates, the table and bars. Host and clients compare it.
## (Overrides MarbleCourse's, same shape: a short md5.)
func geometry_hash() -> String:
	var parts: Array = [variant, tiles.size(), plates, plate_hub, tilt_amp, tilt_period, tilt_mode, plate_phase,
		table_r, spin, arms.size(), grace, end_time, warn, hole_r]
	for t in tiles:
		parts.append([t.i, t.j, t.plate, t.slick, roundi(t.drop_at * 1000.0)])
	for b in bumpers:
		parts.append([roundi(b.pos.x * 1000.0), roundi(b.pos.y * 1000.0), roundi(b.r * 1000.0)])
	for sw in arms:
		parts.append([roundi(sw.half.x * 1000.0), roundi(sw.omega * 1000.0), roundi(sw.phase * 1000.0)])
	return var_to_str(parts).md5_text().substr(0, 12)

func describe() -> String:
	return "%s (%s): %d tiles, %d bumpers, %d plates, table %.1f, %d bars, ice %d, crumble %s %.0f-%.0f s" % [
		variant, name, tiles.size(), bumpers.size(), plates, table_r, arms.size(),
		tiles.filter(func(x: Tile) -> bool: return x.slick).size(), str(plan.get("crumble", {}).get("type", "radial")),
		grace, end_time]
