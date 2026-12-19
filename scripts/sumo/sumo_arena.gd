class_name SumoArena
extends MarbleCourse
## One Edgeline ring: a round of square stone tiles floating over the void,
## built as a Dropline MarbleCourse so Dropline's MarblePhysics rolls
## marbles on it unchanged. Everything here is plain data and maths, a
## function of the variant, the seed and the arena clock, so the host and
## every client agree on which tile is where without sending tiles.
##
## The edge crumbles inward: each tile has a drop time from its distance to
## the middle (plus a little noise), shakes red for WARN seconds, then
## falls away. By SHRINK_END nothing is left, so a round always ends.
##
## Variants: stone (plain), garden (bumpers that fling you), frost (a ring
## of slick ice), lotus (four plates hinged on a fixed hub that breathe
## between a bowl and a dome), turntable (the middle spins under a sweeping
## bar, Dropline's Sweeper).

const TILE := 1.5
## Tile centres lie within this radius.
const RING := 11.6
## Arena clock (countdown included) before the first tile goes, and when the last one does.
const GRACE := 13.0
const SHRINK_END := 82.0
## Seconds a tile shakes before it drops; its fall acceleration.
const WARN := 1.7
const DROP_G := 14.0
## Each tile's drop distance is jittered by up to this (organic crumble).
const NOISE := 0.9
const SPAWN_R := 7.0
## Turntable radius and spins (rad/s): the disc, and the bar over it.
const TABLE_R := 3.3
const TABLE_SPIN := 0.75
const ARM_SPIN := -1.3
## Lotus plates: tilt amplitude (rad), period (s), hub half-width (m).
const TILT_AMP := 0.122
const TILT_PERIOD := 9.0
const HUB := 2.25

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
	var drop_at := INF
	## Lotus plate (0 +X, 1 +Z, 2 -X, 3 -Z), -1 fixed.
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

var variant := "stone"
var arena_seed := 0
var tiles: Array[Tile] = []
var bumpers: Array[Bumper] = []
var plates := 0
var spin := 0.0
var table_drop := INF
## False in the warm-up: nothing crumbles.
var crumble := true
var arm: MarbleCourse.Sweeper
var post: MarbleCourse.Box
var tilt := 0.0
var _index := {}
var _extras: Array = []
var _t := -1.0

static func ids() -> Array:
	return ORDER.duplicate()

static func has(id: String) -> bool:
	return DEFS.has(id)

static func display_name(id: String) -> String:
	return str(DEFS.get(id, {}).get("name", id.capitalize()))

static func make(arena_id: String, p_seed := 0, p_crumble := true) -> SumoArena:
	var a := SumoArena.new()
	a._build(arena_id if DEFS.has(arena_id) else ORDER[0], p_seed)
	a.crumble = p_crumble
	return a

## When a tile `e` metres from the middle drops (arena clock).
static func drop_time(e: float) -> float:
	return GRACE + (1.0 - clampf(e, 0.0, RING) / RING) * (SHRINK_END - GRACE)

## The radius still standing at arena time t (about; HUD and camera).
func safe_radius(t: float) -> float:
	if not crumble or t <= GRACE:
		return RING
	return clampf(RING * (1.0 - (t - GRACE) / (SHRINK_END - GRACE)), 0.0, RING)

func set_crumble(on: bool) -> void:
	crumble = on
	_t = -1.0

func _build(arena_id: String, s: int) -> void:
	variant = arena_id
	arena_seed = s
	id = arena_id
	name = str(DEFS[arena_id].name)
	theme = arena_id
	blurb = str(DEFS[arena_id].blurb)
	# A one-sample "centre line": MarblePhysics tracks progress on it (unused here).
	path = PackedVector3Array([Vector3.ZERO])
	widths = PackedFloat32Array([RING * 2.0])
	dist = PackedFloat32Array([0.0])
	dirs = PackedVector3Array([Vector3(0, 0, -1)])
	marks = PackedByteArray([0])
	start = Gate.new()
	finish = Gate.new()
	finish.pos = Vector3(0, -1000, 0)
	finish.path_i = 1 << 30
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([arena_id, s])
	var n := int(ceil(RING / TILE))
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var c := Vector2(i, j) * TILE
			var d := c.length()
			if d > RING:
				continue
			var t := Tile.new()
			t.i = i
			t.j = j
			t.dist = d
			t.rest = Vector3(c.x, -THICK * 0.5, c.y)
			t.slick = arena_id == "frost" and d > 4.0 and d < 7.4
			var tint := T_ICE if t.slick else (T_FLOOR if posmod(i + j, 2) == 0 else T_ALT)
			t.box = Box.new(t.rest, Basis.IDENTITY, Vector3(TILE * 0.5, THICK * 0.5, TILE * 0.5), SLICK if t.slick else SOLID, tint)
			t.drop_at = drop_time(d + rng.randf_range(-NOISE, NOISE))
			if arena_id == "lotus" and maxi(absi(i), absi(j)) > 1:
				t.plate = posmod(int(roundf(atan2(c.y, c.x) / (PI * 0.5))), 4)
			_index[Vector2i(i, j)] = tiles.size()
			tiles.append(t)
			boxes.append(t.box)
	match arena_id:
		"garden":
			_bumper(Vector2.ZERO, 1.0)
			for k in range(4):
				_bumper(Vector2.from_angle(PI * 0.25 + k * PI * 0.5) * 5.4, 0.8)
			for k in range(4):
				_bumper(Vector2.from_angle(k * PI * 0.5) * 8.6, 0.6)
		"lotus":
			plates = 4
		"turntable":
			spin = TABLE_SPIN
			# The table is the tiles under it (they grip like a spinning disc,
			# SumoPhysics) and drop with it; the bar is Dropline's Sweeper.
			table_drop = drop_time(1.8)
			for t in tiles:
				if t.dist < TABLE_R + 0.3:
					t.drop_at = table_drop
			arm = Sweeper.new(Vector3(0, 0.36, 0), Vector3(TABLE_R - 0.3, 0.36, 0.2), ARM_SPIN, 0.0)
			post = Box.new(Vector3(0, 0.55, 0), Basis.IDENTITY, Vector3(0.42, 0.55, 0.42), SOLID, T_POST)
			_extras = [arm, post]
			obstacles.append([Vector2.ZERO, 0.6])
	update(0.0)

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

func tilt_angle(t: float) -> float:
	return -TILT_AMP * sin(TAU * t / TILT_PERIOD) if plates > 0 else 0.0

## A lotus plate's outward direction.
static func plate_dir(p: int) -> Vector3:
	return [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)][p]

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
	tilt = tilt_angle(t)
	var bases: Array[Basis] = []
	var hinges: Array[Vector3] = []
	for p in range(plates):
		var u := plate_dir(p)
		bases.append(Basis(Vector3.UP.cross(u), tilt))
		hinges.append(u * HUB)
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
	if spin != 0.0:
		var dy := _drop(table_drop, t)
		var y := -1000.0 if dy > 40.0 else -dy
		arm.pivot.y = y + 0.36
		post.center.y = y + 0.55
		post.update_bounds()

## How the table under the middle is turned at t (drawing).
func table_angle(t: float) -> float:
	return spin * t

## The turntable is still there at t.
func table_alive(t: float) -> bool:
	return spin != 0.0 and _drop(table_drop, t) < 1.5

## The pieces a sphere at p (radius r) may touch: the tiles round it and,
## near the middle, the turntable's bar and post. A tile in the same plane
## as the one under the marble's centre is left out: touching its edge
## would only nudge the marble along a seam (an internal edge).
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
	if not _extras.is_empty() and p.x * p.x + p.z * p.z < (TABLE_R + 1.0 + r) * (TABLE_R + 1.0 + r):
		out.append_array(_extras)
	return out

## Ground under (x, z) that still stands `ahead` seconds after t (bots).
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

## Where marble `slot` of `count` starts: evenly round a circle, facing in.
func spawn(slot: int, count: int) -> Vector3:
	var n := maxi(count, 2)
	var ang := TAU * float(slot) / n + PI / 8.0
	return Vector3(cos(ang) * SPAWN_R, MarblePhysics.RADIUS + 0.02, sin(ang) * SPAWN_R)

## 0..1 while a tile shakes before it drops, 0 otherwise.
func warn_of(tile: Tile, t: float) -> float:
	if not crumble or t >= tile.drop_at or t < tile.drop_at - WARN:
		return 0.0
	return (t - (tile.drop_at - WARN)) / WARN

func describe() -> String:
	return "%s (%s): %d tiles, %d bumpers, %d plates, spin %.2f" % [variant, name, tiles.size(), bumpers.size(), plates, spin]
