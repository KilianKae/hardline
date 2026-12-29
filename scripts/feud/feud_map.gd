class_name FeudMap
extends RefCounted
## Feudline's valley. A river runs down the middle with three fords; everything is mirrored by a
## half turn, so both sides play the same map. Tiles are 2 m; soil lies in blocks of 2x2 tiles
## (one block is one field). Also holds what stands on the ground and finds the paths.

enum { GRASS, WATER, FORD, WOODS, ROCK }

const TILE := 2.0
const W := 112
const H := 72
const BW := 56
const BH := 36
const SIZE := Vector2(W * TILE, H * TILE)

const BASE := Vector2i(15, 45)   # the first side's Keep (its centre tile)
## One side's half; the other side's is this one turned round. [x, y, radius x, radius y]
const WOOD := [[26, 29, 5, 3], [39, 27, 4, 4], [30, 66, 7, 4], [10, 26, 6, 4], [42, 54, 4, 4], [5, 66, 5, 5], [30, 8, 6, 4], [33, 39, 3, 3]]
const ROCKS := [[49, 24, 2, 3], [20, 17, 3, 2], [37, 47, 2, 2], [3, 36, 3, 3]]
const RICH := [[23, 40, 6, 5], [45, 41, 6, 6], [41, 14, 6, 4], [20, 57, 5, 4]]
const VEINS := [Vector2i(9, 39), Vector2i(20, 50), Vector2i(8, 53), Vector2i(31, 21), Vector2i(35, 59), Vector2i(49, 34), Vector2i(46, 9)]
const FORDS := [[12, 3], [36, 4], [60, 3]]  # [middle y, half height]

var ground := PackedByteArray()   # per tile
var soil := PackedByteArray()     # per block: 0 barren, 1 poor, 2 rich
var veins: Array[Vector2i] = []   # top left tile of each 2x2 vein
var blocked := PackedByteArray()  # per tile: a building stands here
var version := 0                  # counts what was built and torn down: old paths may be wrong
var _foot := AStarGrid2D.new()
var _horse := AStarGrid2D.new()

func _init() -> void:
	ground.resize(W * H)
	blocked.resize(W * H)
	soil.resize(BW * BH)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.11
	for y in H:
		for x in W:
			var p := Vector2i(x, y) if x < W / 2 else Vector2i(W - 1 - x, H - 1 - y)
			ground[y * W + x] = _ground_at(p, noise)
	for v: Vector2i in VEINS:
		veins.append(v)
		veins.append(Vector2i(W - 2 - v.x, H - 2 - v.y))
	for v in veins:
		for dy in range(-1, 3):
			for dx in range(-1, 3):
				var i := (v.y + dy) * W + v.x + dx
				if ground[i] != WATER and ground[i] != FORD:
					ground[i] = GRASS
	for by in BH:
		for bx in BW:
			var b := Vector2i(bx, by) if bx < BW / 2 else Vector2i(BW - 1 - bx, BH - 1 - by)
			soil[by * BW + bx] = _soil_at(b, noise)
	for g: AStarGrid2D in [_foot, _horse]:
		g.region = Rect2i(0, 0, W, H)
		g.cell_size = Vector2(TILE, TILE)
		g.offset = Vector2(TILE, TILE) * 0.5
		g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		g.update()
	for y in H:
		for x in W:
			var t := Vector2i(x, y)
			if solid(t):
				_foot.set_point_solid(t)
				_horse.set_point_solid(t)
			else:
				_foot.set_point_weight_scale(t, 1.0 / pace(t, false))
				_horse.set_point_weight_scale(t, 1.0 / pace(t, true))

static func river_x(y: float) -> float:
	return W * 0.5 + 7.0 * sin((y - H * 0.5) / (H * 0.5) * PI)

func _in(list: Array, p: Vector2, wobble: float) -> bool:
	for e: Array in list:
		var d := Vector2((p.x - e[0]) / e[2], (p.y - e[1]) / e[3])
		if d.length() < 1.0 + wobble:
			return true
	return false

func _ground_at(t: Vector2i, noise: FastNoiseLite) -> int:
	var p := Vector2(t) + Vector2(0.5, 0.5)
	if absf(p.x - river_x(p.y)) < 2.6:
		for f: Array in FORDS:
			if absf(p.y - f[0]) < f[1]:
				return FORD
		return WATER
	var n := noise.get_noise_2d(p.x, p.y) * 0.5
	if (Vector2(t) - Vector2(BASE)).length() < 7.0:
		return GRASS
	if _in(ROCKS, p, n * 0.5):
		return ROCK
	return WOODS if _in(WOOD, p, n) else GRASS

func _soil_at(b: Vector2i, noise: FastNoiseLite) -> int:
	for dy in 2:
		for dx in 2:
			if ground[(b.y * 2 + dy) * W + b.x * 2 + dx] != GRASS:
				return 0
	var p := Vector2(b * 2) + Vector2.ONE
	if _in(RICH, p, noise.get_noise_2d(p.x + 300.0, p.y) * 0.3):
		return 2
	return 0 if noise.get_noise_2d(p.x, p.y + 500.0) > 0.28 else 1

# --- Ground ------------------------------------------------------------------------------

static func inside(t: Vector2i) -> bool:
	return t.x >= 0 and t.y >= 0 and t.x < W and t.y < H

static func tile(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(p.x / TILE), 0, W - 1), clampi(int(p.y / TILE), 0, H - 1))

static func center(t: Vector2i) -> Vector2:
	return (Vector2(t) + Vector2(0.5, 0.5)) * TILE

static func block(p: Vector2) -> Vector2i:
	return tile(p) / 2

static func block_center(b: Vector2i) -> Vector2:
	return (Vector2(b) * 2.0 + Vector2.ONE) * TILE

## Where a side's Keep stands (0 west, 1 east), as its centre tile.
static func base(side: int) -> Vector2i:
	return BASE if side == 0 else Vector2i(W - 1, H - 1) - BASE

func at(t: Vector2i) -> int:
	return ground[t.y * W + t.x]

func solid(t: Vector2i) -> bool:
	var g := ground[t.y * W + t.x]
	return g == WATER or g == ROCK or blocked[t.y * W + t.x] != 0

## How fast the ground lets you go, 1 on grass.
func pace(t: Vector2i, horse: bool) -> float:
	match ground[t.y * W + t.x]:
		FORD: return 0.6
		WOODS: return 0.4 if horse else 0.65
	return 1.0

func in_woods(p: Vector2) -> bool:
	return at(tile(p)) == WOODS

func set_blocked(r: Rect2i, on: bool) -> void:
	version += 1
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			blocked[y * W + x] = 1 if on else 0
			_foot.set_point_solid(Vector2i(x, y), on)
			_horse.set_point_solid(Vector2i(x, y), on)

func vein_at(t: Vector2i) -> bool:
	return veins.has(t)

# --- Paths -------------------------------------------------------------------------------

## The nearest tile to `t` you can stand on, from the side of `from`.
func open_tile(t: Vector2i, from: Vector2) -> Vector2i:
	if not solid(t):
		return t
	for r in range(1, 14):
		var best := Vector2i(-1, -1)
		var score := INF
		for y in range(t.y - r, t.y + r + 1):
			for x in range(t.x - r, t.x + r + 1):
				if maxi(absi(x - t.x), absi(y - t.y)) != r:
					continue
				var c := Vector2i(x, y)
				if inside(c) and not solid(c):
					var s := center(c).distance_squared_to(from)
					if s < score:
						score = s
						best = c
		if best.x >= 0:
			return best
	return t

func path(from: Vector2, to: Vector2, horse: bool) -> PackedVector2Array:
	var a := open_tile(tile(from), from)
	var goal := tile(to)
	var b := open_tile(goal, from)
	var end := to if b == goal else center(b)
	if clear(from, end):
		return PackedVector2Array([end])
	var raw := (_horse if horse else _foot).get_point_path(a, b)
	if raw.is_empty():
		return raw
	raw[raw.size() - 1] = end
	# Pull the string tight over open grass, a few tiles at a time.
	var out := PackedVector2Array()
	var here := from
	var i := 0
	while i < raw.size():
		var j := i
		while j + 1 < raw.size() and j < i + 24:
			var k := mini(j + 4, raw.size() - 1)
			if not clear(here, raw[k]):
				break
			j = k
		out.append(raw[j])
		here = raw[j]
		i = j + 1
	return out

## A straight walk over open grass.
func clear(a: Vector2, b: Vector2) -> bool:
	var d := a.distance_to(b)
	var n := int(ceil(d / 0.9)) + 1
	var side := (b - a).normalized().orthogonal() * 0.7
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		for q: Vector2 in [p - side, p + side]:
			var t := tile(q)
			var k := t.y * W + t.x
			if blocked[k] != 0 or ground[k] != GRASS:
				return false
	return true
