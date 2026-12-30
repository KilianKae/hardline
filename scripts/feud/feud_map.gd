class_name FeudMap
extends RefCounted
## One of Feudline's valleys. Everything is mirrored by a half turn, so both sides play the same map. Tiles are 2 m; soil lies in blocks of 2x2 tiles
## (one block is one field). Also holds what stands on the ground and finds the paths.

enum { GRASS, WATER, FORD, WOODS, ROCK }

const TILE := 2.0
const W := 112
const LAND := 72        # one realm's strip of the valley, from north to south
const BW := 56
# How many strips lie one below the other (one for each pair of realms), and what follows from it.
# Set by the map made last: only one valley is played at a time.
static var lands := 1
static var H := LAND
static var BH := LAND / 2
static var SIZE := Vector2(W * TILE, LAND * TILE)

const BASE := Vector2i(15, 45)   # the first side's Keep (its centre tile)
const TIGHT := [1.0, 2.4, 1.25, 1.0]     # what a step costs by the room around it (_room)

## The valleys. woods, rocks and rich soil are blots of one side's half, [x, y, radius x, radius y];
## the other side's are these turned round, so what stands on the middle line needs its counterpart
## at H - y. river: [half its width, how far it swings], or empty. gates: the ways across the middle,
## [y, half height]; the roads lead there, and where there is a river they are its fords.
const VALLEYS := [
	{"name": "The Three Fords", "tip": "A river with three crossings. Hold two and you hold the valley.",
		"river": [2.6, 7.0], "gates": [[12, 3], [36, 4], [60, 3]],
		"woods": [[26, 29, 5, 3], [39, 27, 4, 4], [30, 66, 7, 4], [10, 26, 6, 4], [42, 54, 4, 4], [5, 66, 5, 5], [30, 8, 6, 4], [33, 39, 3, 3]],
		"rocks": [[49, 24, 2, 3], [20, 17, 3, 2], [37, 47, 2, 2], [3, 36, 3, 3]],
		"rich": [[23, 40, 6, 5], [45, 41, 6, 6], [41, 14, 6, 4], [20, 57, 5, 4]],
		"veins": [Vector2i(9, 39), Vector2i(20, 50), Vector2i(8, 53), Vector2i(31, 21), Vector2i(35, 59), Vector2i(49, 34), Vector2i(46, 9)]},
	{"name": "Kingswood", "tip": "No river, but a deep forest with three gaps. Riders come round where you do not look.",
		"river": [], "gates": [[8, 5], [36, 6], [64, 5]],
		"woods": [[56, 22, 7, 8], [56, 50, 7, 8], [36, 34, 4, 3], [28, 12, 5, 4], [27, 64, 6, 4], [43, 60, 3, 4], [8, 22, 6, 5], [44, 20, 3, 3]],
		"rocks": [[56, 24, 3, 3], [56, 48, 3, 3], [33, 50, 3, 2], [18, 27, 2, 2], [3, 60, 3, 4]],
		"rich": [[25, 40, 6, 5], [47, 36, 5, 5], [38, 7, 6, 3], [18, 59, 5, 4], [40, 44, 4, 4]],
		"veins": [Vector2i(9, 39), Vector2i(21, 50), Vector2i(8, 52), Vector2i(30, 25), Vector2i(36, 66), Vector2i(48, 40), Vector2i(48, 10)]},
	{"name": "The Broad Ford", "tip": "One wide crossing with the best ore and soil beside it. The war is won or lost there.",
		"river": [3.2, 3.0], "gates": [[5, 2], [36, 11], [67, 2]],
		"woods": [[40, 16, 6, 4], [40, 57, 5, 4], [24, 22, 5, 4], [26, 67, 7, 4], [6, 24, 5, 5], [31, 45, 3, 3]],
		"rocks": [[47, 20, 3, 3], [48, 53, 3, 3], [31, 31, 2, 2], [12, 9, 4, 3], [4, 65, 4, 4]],
		"rich": [[46, 31, 5, 4], [46, 42, 5, 4], [23, 39, 5, 5], [24, 8, 6, 4], [17, 58, 4, 4]],
		"veins": [Vector2i(9, 38), Vector2i(20, 51), Vector2i(8, 54), Vector2i(29, 15), Vector2i(33, 61), Vector2i(47, 28), Vector2i(47, 46)]},
]

var valley := {}                  # one of VALLEYS
var ground := PackedByteArray()   # per tile
var soil := PackedByteArray()     # per block: 0 barren, 1 poor, 2 rich
var veins: Array[Vector2i] = []   # top left tile of each 2x2 vein
var blocked := PackedByteArray()  # per tile: a building stands here
var version := 0                  # counts what was built and torn down: old paths may be wrong
var _room := PackedByteArray()    # per tile: 0 solid, 1 next to something solid, 2 one further, 3 open
var _open := PackedByteArray()    # per tile: 1 when it is joined to the fords, not a walled-in yard
var _foot := AStarGrid2D.new()
var _horse := AStarGrid2D.new()

func _init(which := 0, strips := 1) -> void:
	lands = strips
	H = LAND * strips
	BH = H / 2
	SIZE = Vector2(W * TILE, H * TILE)
	valley = VALLEYS[which]
	ground.resize(W * H)
	blocked.resize(W * H)
	soil.resize(BW * BH)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.11
	for y in H:
		for x in W:
			var p := Vector2i(x, y) if x < W / 2 else Vector2i(W - 1 - x, H - 1 - y)
			ground[y * W + x] = _ground_at(Vector2i(p.x, p.y % LAND), noise)
	for k in lands:
		for v: Vector2i in valley.veins:
			veins.append(v + Vector2i(0, k * LAND))
			veins.append(Vector2i(W - 2 - v.x, H - 2 - v.y - k * LAND))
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
	_room.resize(W * H)
	_weigh(Rect2i(0, 0, W, H))
	_flood()

## Finds all ground joined to the heart of the valley.
func _flood() -> void:
	_open.resize(W * H)
	_open.fill(0)
	var heart := Vector2i(W / 2, H / 2)
	for r in 12:   # somebody may have built there
		for dx in [-r, r]:
			if _room[heart.y * W + heart.x + dx] > 0:
				heart.x += dx
				break
		if _room[heart.y * W + heart.x] > 0:
			break
	var first := heart.y * W + heart.x
	var edge := PackedInt32Array([first])
	_open[first] = 1
	while not edge.is_empty():
		var i := edge[edge.size() - 1]
		edge.resize(edge.size() - 1)
		var x := i % W
		if x > 0 and _open[i - 1] == 0 and _room[i - 1] > 0:
			_open[i - 1] = 1
			edge.append(i - 1)
		if x < W - 1 and _open[i + 1] == 0 and _room[i + 1] > 0:
			_open[i + 1] = 1
			edge.append(i + 1)
		if i >= W and _open[i - W] == 0 and _room[i - W] > 0:
			_open[i - W] = 1
			edge.append(i - W)
		if i < W * (H - 1) and _open[i + W] == 0 and _room[i + W] > 0:
			_open[i + W] = 1
			edge.append(i + W)

func is_open(t: Vector2i) -> bool:
	return _open[t.y * W + t.x] == 1

## How close solid things are, and with it what a step costs: paths keep off walls and shores when
## there is room, and still find the narrow way when there is not.
func _weigh(r: Rect2i) -> void:
	r = r.intersection(Rect2i(0, 0, W, H))
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var t := Vector2i(x, y)
			var room := 3
			if solid(t):
				room = 0
			else:
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						var q := t + Vector2i(dx, dy)
						if inside(q) and solid(q):
							room = mini(room, maxi(absi(dx), absi(dy)))
			_room[y * W + x] = room
			_foot.set_point_solid(t, room == 0)
			_horse.set_point_solid(t, room == 0)
			if room > 0:
				_foot.set_point_weight_scale(t, TIGHT[room] / pace(t, false))
				_horse.set_point_weight_scale(t, TIGHT[room] / pace(t, true))

## The middle of the river, or of the valley where there is none.
func river_x(y: float) -> float:
	return W * 0.5 + (0.0 if valley.river.is_empty() else float(valley.river[1])) * sin((fposmod(y, LAND) - LAND * 0.5) / (LAND * 0.5) * PI)

func _in(list: Array, p: Vector2, wobble: float) -> bool:
	for e: Array in list:
		var d := Vector2((p.x - e[0]) / e[2], (p.y - e[1]) / e[3])
		if d.length() < 1.0 + wobble:
			return true
		if lands > 1:   # what crosses the edge of a strip goes on in the next
			for off in [-LAND, LAND]:
				if Vector2(d.x, (p.y + off - e[1]) / e[3]).length() < 1.0 + wobble:
					return true
	return false

func _ground_at(t: Vector2i, noise: FastNoiseLite) -> int:
	var p := Vector2(t) + Vector2(0.5, 0.5)
	if not valley.river.is_empty() and absf(p.x - river_x(p.y)) < float(valley.river[0]):
		for f: Array in valley.gates:
			if absf(p.y - f[0]) < f[1]:
				return FORD
		return WATER
	var n := noise.get_noise_2d(p.x, p.y) * 0.5
	if (Vector2(t) - Vector2(BASE)).length() < 7.0:
		return GRASS
	if _in(valley.rocks, p, n * 0.5):
		return ROCK
	return WOODS if _in(valley.woods, p, n) else GRASS

func _soil_at(b: Vector2i, noise: FastNoiseLite) -> int:
	for dy in 2:
		for dx in 2:
			if ground[(b.y * 2 + dy) * W + b.x * 2 + dx] != GRASS:
				return 0
	var p := Vector2(b.x * 2, b.y * 2 % LAND) + Vector2.ONE
	if _in(valley.rich, p, noise.get_noise_2d(p.x + 300.0, p.y) * 0.3):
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

## Where a side's Keep stands (even: west, odd: east; 0 and 1 in the first strip), as its centre tile.
static func base(side: int) -> Vector2i:
	return (BASE if side & 1 == 0 else Vector2i(W - 1, LAND - 1) - BASE) + Vector2i(0, side / 2 * LAND)

## The middle of a side's own strip.
static func heart(side: int) -> Vector2:
	return Vector2(W, LAND * (side / 2 * 2 + 1)) * TILE * 0.5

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
	_weigh(r.grow(2))
	_flood()

## The trees or the stones on a tile are gone: open ground from now on.
func clear(t: Vector2i) -> void:
	var rock := at(t) == ROCK
	ground[t.y * W + t.x] = GRASS
	if rock:
		version += 1
		_weigh(Rect2i(t, Vector2i.ONE).grow(2))
		_flood()
	else:
		_weigh(Rect2i(t, Vector2i.ONE))

## Can somebody stand on this tile or right beside it?
func in_reach(t: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var q := t + Vector2i(dx, dy)
			if inside(q) and is_open(q):
				return true
	return false

func vein_at(t: Vector2i) -> bool:
	return veins.has(t)

# --- Paths -------------------------------------------------------------------------------

## The nearest tile to `t` you can walk away from, from the side of `from`.
func open_tile(t: Vector2i, from: Vector2) -> Vector2i:
	if is_open(t):
		return t
	for r in range(1, 14):
		var best := Vector2i(-1, -1)
		var score := INF
		for y in range(t.y - r, t.y + r + 1):
			for x in range(t.x - r, t.x + r + 1):
				if maxi(absi(x - t.x), absi(y - t.y)) != r:
					continue
				var c := Vector2i(x, y)
				if inside(c) and is_open(c):
					var s := center(c).distance_squared_to(from)
					if s < score:
						score = s
						best = c
		if best.x >= 0:
			return best
	return t

## The way from `from` to `to` (or as near to it as one can stand), as few straight legs.
func path(from: Vector2, to: Vector2, horse: bool) -> PackedVector2Array:
	var goal := tile(to)
	var b := open_tile(goal, from)
	var end := to if b == goal else center(b)
	var open := walk(from, end, horse)
	if open < from.distance_to(end) * 1.02:
		return PackedVector2Array([end])
	var raw := (_horse if horse else _foot).get_point_path(open_tile(tile(from), from), b)
	if raw.is_empty():
		return raw
	raw[raw.size() - 1] = end
	# What each point is from the start, so a straight leg can be held against the steps it saves.
	var cost := PackedFloat32Array([0.0])
	for i in range(1, raw.size()):
		cost.append(cost[i - 1] + raw[i].distance_to(raw[i - 1]) * _step_cost(tile(raw[i]), horse))
	var out := PackedVector2Array()
	var here := from
	var i := 0
	while i < raw.size() - 1:
		var j := i + 1
		var stride := 8
		while stride > 0 and j < raw.size() - 1:
			var k := mini(j + stride, raw.size() - 1)
			if walk(here, raw[k], horse) <= (cost[k] - cost[i]) * 1.02 + 1.0:
				j = k
			else:
				stride /= 2
		out.append(raw[j])
		here = raw[j]
		i = j
	return out if not out.is_empty() else PackedVector2Array([end])

func _step_cost(t: Vector2i, horse: bool) -> float:
	return TIGHT[_room[t.y * W + t.x]] / pace(t, horse)

## What the straight line costs: its length on open grass, more in woods, fords and tight places,
## INF when something solid is in the way.
func walk(a: Vector2, b: Vector2, horse: bool) -> float:
	var d := a.distance_to(b)
	var n := int(ceil(d / 1.4)) + 1
	var sum := 0.0
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		var k := int(p.y / TILE) * W + int(p.x / TILE)
		var room := _room[k]
		if room == 0:
			return INF
		var g := ground[k]
		sum += TIGHT[room] if g == GRASS else TIGHT[room] / (0.6 if g == FORD else (0.4 if horse else 0.65))
	return sum / n * d

## Nothing solid on the straight line.
func no_wall(a: Vector2, b: Vector2) -> bool:
	var n := int(ceil(a.distance_to(b) / 1.2)) + 1
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		if _room[int(p.y / TILE) * W + int(p.x / TILE)] == 0:
			return false
	return true

func solid_at(p: Vector2) -> bool:
	return _room[int(p.y / TILE) * W + int(p.x / TILE)] == 0

## Tiles one can walk to from `t` in a few steps: this side of the river, not the other.
func around(t: Vector2i, steps: int) -> Dictionary:
	var seen := {t: 0}
	var edge: Array[Vector2i] = [t]
	for i in steps:
		var next: Array[Vector2i] = []
		for e in edge:
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := e + d
				if inside(q) and not seen.has(q) and not solid(q):
					seen[q] = i + 1
					next.append(q)
		edge = next
	return seen
