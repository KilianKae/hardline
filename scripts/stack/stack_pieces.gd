class_name StackPieces
extends RefCounted
## Teeterline's blocks: the seven four-cell shapes, their colours, the
## order they are dealt in and the geometry the towers, views, bots and the
## host share. Units are cells (one block face); y points up from the top
## of the base, x from the base's centre.
##
## Each shape turns about a pivot chosen so that its cells stay on the cell
## grid after any quarter turn (a cell centre, or a cell corner for the bar
## and the square). A piece row on the wire is ROW floats:
## [n, kind, x, y, angle, flags] (n = the piece's number in the deal).

enum Kind { BAR, SQUARE, TEE, ESS, ZED, ELL, JAY }

## Cell lower-left corners, then the pivot.
const SHAPES := {
	Kind.BAR: [[Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(3, 0)], Vector2(2, 0.5)],
	Kind.SQUARE: [[Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)], Vector2(1, 1)],
	Kind.TEE: [[Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)], Vector2(1.5, 0.5)],
	Kind.ESS: [[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(2, 1)], Vector2(1.5, 0.5)],
	Kind.ZED: [[Vector2(1, 0), Vector2(2, 0), Vector2(0, 1), Vector2(1, 1)], Vector2(1.5, 0.5)],
	Kind.ELL: [[Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(2, 1)], Vector2(1.5, 0.5)],
	Kind.JAY: [[Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(0, 1)], Vector2(1.5, 0.5)],
}
const COUNT := 7
const NAMES := ["bar", "square", "tee", "ess", "zed", "ell", "jay"]
## Glazed-tile colours, one per shape.
const COLORS := [Color("#4fc3e8"), Color("#f2c14e"), Color("#b07be6"), Color("#6fd36f"),
	Color("#ef6461"), Color("#f39a4a"), Color("#5f86e8")]

## Piece flags (a curse rides on the piece it changes).
const F_ICE := 1
const F_BLOAT := 2
const F_RUSH := 4
## Still under its player's control (not yet dropped).
const F_ACTIVE := 8
## Being blown by a gust.
const F_GUST := 16
## Fell off (drawn falling away for a moment).
const F_LOST := 32
## Had come to rest and is now sliding or tipping: the tower is giving way
## there (drawn with a warning glow, so a collapse is seen coming).
const F_SLIP := 64
## Mortar-treated piece: heavy grip and high damping to lock solidly.
const F_MORTAR := 128

const ROW := 6
## How much bigger a bloated piece is.
const BLOAT_SCALE := 1.5

## Cell centres relative to the pivot (unrotated, unscaled).
static func cells(kind: int) -> PackedVector2Array:
	var def: Array = SHAPES[clampi(kind, 0, COUNT - 1)]
	var pivot: Vector2 = def[1]
	var out := PackedVector2Array()
	for c: Vector2 in def[0]:
		out.append(c + Vector2(0.5, 0.5) - pivot)
	return out

## The piece as few rectangles as cover it ([centre, size] in cells, centre
## relative to the pivot): runs of cells in a row, and equal runs stacked.
## One body of fewer, larger boxes has no seams inside it for a neighbour's
## corner to catch on, so towers stand steadier.
static func boxes(kind: int) -> Array:
	var def: Array = SHAPES[clampi(kind, 0, COUNT - 1)]
	var pivot: Vector2 = def[1]
	var rows := {}
	for c: Vector2 in def[0]:
		var y := int(c.y)
		if not rows.has(y):
			rows[y] = []
		rows[y].append(int(c.x))
	var runs: Array = []  # [x0, x1, y0, y1] in cells
	var ys := rows.keys()
	ys.sort()
	for y: int in ys:
		var xs: Array = rows[y]
		xs.sort()
		var x0: int = xs[0]
		var prev: int = xs[0]
		for i in range(1, xs.size() + 1):
			if i < xs.size() and int(xs[i]) == prev + 1:
				prev = xs[i]
				continue
			var merged := false
			for r: Array in runs:
				if r[0] == x0 and r[1] == prev + 1 and r[3] == y:
					r[3] = y + 1
					merged = true
			if not merged:
				runs.append([x0, prev + 1, y, y + 1])
			if i < xs.size():
				x0 = xs[i]
				prev = xs[i]
	var out: Array = []
	for r: Array in runs:
		var size := Vector2(r[1] - r[0], r[3] - r[2])
		out.append([Vector2(r[0], r[2]) + size * 0.5 - pivot, size])
	return out

## The centre of mass relative to the pivot.
static func centroid(kind: int) -> Vector2:
	var sum := Vector2.ZERO
	var cs := cells(kind)
	for c in cs:
		sum += c
	return sum / cs.size()

static func scale_for(flags: int) -> float:
	return BLOAT_SCALE if flags & F_BLOAT else 1.0

## Cell centres for a piece at `pos` turned by `angle` (radians, counter-
## clockwise, y up).
static func world_cells(kind: int, pos: Vector2, angle: float, flags := 0) -> PackedVector2Array:
	var s := scale_for(flags)
	var out := PackedVector2Array()
	for c in cells(kind):
		out.append(pos + (c * s).rotated(angle))
	return out

## The four corners of every cell (for the top and the bottom of a piece).
static func corners(kind: int, pos: Vector2, angle: float, flags := 0) -> PackedVector2Array:
	var s := scale_for(flags)
	var out := PackedVector2Array()
	var h := 0.5 * s
	for c in cells(kind):
		var cc := c * s
		for d: Vector2 in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]:
			out.append(pos + (cc + d).rotated(angle))
	return out

static func top_of(kind: int, pos: Vector2, angle: float, flags := 0) -> float:
	var top := -INF
	for p in corners(kind, pos, angle, flags):
		top = maxf(top, p.y)
	return top

## The height of a tower from its rows: the highest corner of any piece that
## is on the tower (not active, not lost). Pieces further than `reach` from
## the base's centre line do not count (they are falling off).
static func tower_height(rows: PackedFloat32Array, reach := 9.0) -> float:
	var top := 0.0
	var i := 0
	while i + ROW <= rows.size():
		var flags := int(rows[i + 5])
		if not (flags & (F_ACTIVE | F_LOST)) and absf(rows[i + 2]) < reach and rows[i + 3] > -1.0:
			top = maxf(top, top_of(int(rows[i + 1]), Vector2(rows[i + 2], rows[i + 3]), rows[i + 4], flags))
		i += ROW
	return top

## Pieces on the tower in `rows` (not active, not lost).
static func settled_count(rows: PackedFloat32Array) -> int:
	var n := 0
	var i := 0
	while i + ROW <= rows.size():
		if not (int(rows[i + 5]) & (F_ACTIVE | F_LOST)):
			n += 1
		i += ROW
	return n

## The deal: a shuffled bag of all seven, again and again, from a seed, so
## every player in a round gets the same pieces in the same order.
static func deal(seed_value: int, count: int) -> PackedInt32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedInt32Array()
	var last := -1
	while out.size() < count:
		var bag := [0, 1, 2, 3, 4, 5, 6]
		for i in range(bag.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var t: int = bag[i]
			bag[i] = bag[j]
			bag[j] = t
		# No shape twice in a row across a bag boundary.
		if bag[0] == last:
			var t2: int = bag[0]
			bag[0] = bag[6]
			bag[6] = t2
		for k: int in bag:
			out.append(k)
		last = bag[6]
	out.resize(count)
	return out

## Whether quarter turns of this shape look the same (for bots).
static func distinct_turns(kind: int) -> int:
	match kind:
		Kind.SQUARE: return 1
		Kind.BAR, Kind.ESS, Kind.ZED: return 2
	return 4
