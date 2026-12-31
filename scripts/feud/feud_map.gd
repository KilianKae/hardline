class_name FeudMap
extends RefCounted
## One of Feudline's valleys. Everything is mirrored by a half turn, so both sides play the same map. Tiles are 2 m; soil lies in blocks of 2x2 tiles
## (one block is one field). Also holds what stands on the ground, how high it lies, and finds the paths.

## CLIFF is too steep to stand on (or cut off by such walls), SLOPE is a ramp: one can climb it, not build on it.
enum { GRASS, WATER, FORD, WOODS, ROCK, CLIFF, SLOPE, BRIDGE }
const PACE_FOOT := [1.0, 1.0, 0.6, 0.65, 1.0, 1.0, 0.8, 1.0]    # how fast each lets you go
const PACE_HORSE := [1.0, 1.0, 0.6, 0.4, 1.0, 1.0, 0.8, 1.0]
const TOO_STEEP := 1.5   # metres between the corners of a tile: from here on it is a cliff
const STEEP := 0.42      # and from here on a ramp
const WALL := 2.2        # tiles from the top of a cliff to its foot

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

const BASE := Vector2i(15, 45)   # where the first side's Lord starts
const TIGHT := [1.0, 2.4, 1.25, 1.0]     # what a step costs by the room around it (_room)

## The valleys. woods, rocks and rich soil are blots of one side's half, [x, y, radius x, radius y];
## the other side's are these turned round, so what stands on the middle line needs its counterpart
## at H - y. river: [half its width, how far it swings], or empty. gates: the ways across the middle,
## [y, half height]; the roads lead there, and where there is a river they are its fords.
## Landscapes with hills also have (all in tiles, heights in metres; what is said here holds for both sides at once):
## base: how high the land lies (0; rivers always run at 0). gorge: half the width of the floor of a gorge that the
## river has cut, the gates are bridges over it. hills, the highest counts: ["shelf", x, height] everything west of
## x, ["mesa", x, y, radius x, radius y, height], ["ridge", x, y, x, y, half width, height]; and then
## ["ramp", x, y, x, y, half width, height, height] cut through them, 8 tiles or more for 5 m.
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
	{"name": "The Gorge", "tip": "A torrent has cut the land in two, and three bridges cross it. Each side has a hill that looks down on one of them.",
		"river": [1.9, 4.0], "gates": [[10, 2], [36, 3], [62, 2]], "base": 9.0, "gorge": 3.6,
		"hills": [["mesa", 38, 21, 6, 5, 14.0], ["ramp", 24, 21, 34, 21, 2.5, 9.0, 14.0]],
		"woods": [[26, 31, 5, 3], [30, 66, 7, 4], [10, 24, 6, 4], [43, 53, 4, 4], [5, 66, 5, 5], [28, 8, 6, 4], [38, 21, 2, 2]],
		"rocks": [[20, 15, 3, 2], [36, 47, 2, 2], [3, 36, 3, 3], [46, 30, 1.5, 2]],
		"rich": [[23, 40, 6, 5], [42, 40, 5, 5], [40, 11, 6, 4], [20, 57, 5, 4]],
		"veins": [Vector2i(9, 39), Vector2i(20, 50), Vector2i(8, 53), Vector2i(26, 14), Vector2i(35, 59), Vector2i(45, 34), Vector2i(41, 7)]},
	{"name": "The High Table", "tip": "A great table of rock stands in the middle, with ore and black soil on top. Two ramps a side lead up, the low road goes round.",
		"river": [], "gates": [[36, 4], [6, 4], [66, 4]],
		"hills": [["mesa", 56, 36, 16, 14, 8.5], ["ramp", 30, 42, 44, 39, 3, 0.0, 8.5], ["ramp", 46, 9, 50, 25, 2.5, 0.0, 8.5]],
		"woods": [[28, 24, 5, 4], [36, 60, 6, 5], [8, 22, 6, 5], [22, 66, 6, 3], [62, 63, 3, 3], [33, 6, 5, 3], [31, 34, 3, 2]],
		"rocks": [[38, 20, 2, 3], [18, 27, 2, 2], [3, 60, 3, 4]],
		"rich": [[25, 48, 6, 5], [50, 41, 5, 5], [38, 13, 5, 4], [18, 59, 5, 4], [55, 29, 4, 3]],
		"veins": [Vector2i(9, 39), Vector2i(21, 50), Vector2i(8, 52), Vector2i(30, 16), Vector2i(43, 63), Vector2i(48, 32), Vector2i(57, 26)]},
	{"name": "The Deep Vale", "tip": "Both homes stand on highlands. Terraces step down to a river with the best soil: easy to go down, hard to come up.",
		"river": [2.2, 5.0], "gates": [[12, 3], [36, 3], [60, 3]],
		"hills": [["shelf", 32, 10.0], ["shelf", 42, 5.0], ["ramp", 28, 20, 38, 20, 2.5, 10.0, 5.0], ["ramp", 28, 52, 38, 52, 2.5, 10.0, 5.0],
			["ramp", 38, 36, 48, 36, 3, 5.0, 0.0], ["ramp", 38, 8, 47, 8, 2.5, 5.0, 0.0], ["ramp", 38, 64, 48, 64, 2.5, 5.0, 0.0]],
		"woods": [[24, 30, 4, 4], [10, 26, 6, 4], [24, 66, 6, 4], [5, 66, 5, 5], [18, 8, 7, 4], [37, 28, 2, 3], [37, 44, 2, 3], [48, 25, 2, 3], [52, 48, 3, 3]],
		"rocks": [[20, 17, 3, 2], [3, 36, 3, 3], [48, 56, 2, 2]],
		"rich": [[23, 42, 5, 5], [48, 18, 4, 5], [51, 42, 4, 4], [18, 58, 5, 4], [37, 14, 3, 4]],
		"veins": [Vector2i(9, 39), Vector2i(20, 50), Vector2i(8, 53), Vector2i(26, 11), Vector2i(36, 57), Vector2i(36, 32), Vector2i(48, 30)]},
	{"name": "The Passes", "tip": "Two mountain chains and a winding canyon between them. Each has two passes, and a steep path over the top.",
		"river": [], "gates": [[24, 4], [48, 4]],
		"hills": [["ridge", 39, -3, 34, 17, 2.5, 12.0], ["ridge", 32, 31, 37, 50, 3, 13.0], ["ridge", 39, 62, 44, 76, 2.5, 12.0], ["ridge", 54, 29, 58, 43, 2, 11.0],
			["ramp", 24, 41, 34, 41, 2, 0.0, 5.5], ["ramp", 34, 41, 44, 41, 2, 5.5, 0.0]],
		"woods": [[26, 10, 5, 4], [25, 62, 6, 4], [8, 24, 6, 5], [47, 30, 3, 4], [50, 62, 3, 4], [5, 66, 5, 4]],
		"rocks": [[18, 27, 2, 2], [43, 24, 1.5, 2], [3, 36, 3, 3], [42, 54, 2, 1.5]],
		"rich": [[23, 48, 5, 4], [48, 10, 5, 5], [47, 47, 4, 5], [18, 58, 5, 4], [24, 33, 4, 4]],
		"veins": [Vector2i(9, 39), Vector2i(20, 50), Vector2i(8, 53), Vector2i(26, 22), Vector2i(31, 59), Vector2i(47, 38), Vector2i(50, 4)]},
]

var valley := {}                  # one of VALLEYS
var ground := PackedByteArray()   # per tile
var soil := PackedByteArray()     # per block: 0 barren, 1 poor, 2 rich
var veins: Array[Vector2i] = []   # top left tile of each 2x2 vein
var blocked := PackedByteArray()  # per tile: a building stands here
var hilly := false                # false: all of it lies at 0
var lift := PackedFloat32Array()  # how high each corner of a tile lies, metres: (W + 1) x (H + 1)
var level := 0.0                  # how high the ground one can walk on lies on average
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
	hilly = valley.has("hills")
	if hilly:
		_raise(noise)
	for y in H:
		for x in W:
			var p := Vector2i(x, y) if x < W / 2 else Vector2i(W - 1 - x, H - 1 - y)
			ground[y * W + x] = _ground_at(Vector2i(p.x, p.y % LAND), noise)
	for k in lands:
		for v: Vector2i in valley.veins:
			veins.append(v + Vector2i(0, k * LAND))
			veins.append(Vector2i(W - 2 - v.x, H - 2 - v.y - k * LAND))
	if hilly:
		_carve()
	for v in veins:
		for dy in range(-1, 3):
			for dx in range(-1, 3):
				var i := (v.y + dy) * W + v.x + dx
				if ground[i] in [ROCK, WOODS]:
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

# --- Hills -------------------------------------------------------------------------------

## The height of every corner, from the shapes in `hills`, those turned half round, and in the strips beside.
func _raise(noise: FastNoiseLite) -> void:
	var w := W + 1
	var n := w * (H + 1)
	var base := float(valley.get("base", 0.0))
	lift.resize(n)
	lift.fill(base)
	# Bends the edges, the same for both sides, and nothing where one strip meets the next.
	var bend := PackedFloat32Array()
	bend.resize(n)
	for y in H + 1:
		var in_strip := float(y % LAND)
		var calm := smoothstep(0.0, 6.0, minf(in_strip, LAND - in_strip))
		for x in w:
			bend[y * w + x] = (noise.get_noise_2d(x, in_strip) + noise.get_noise_2d(W - x, LAND - in_strip)) * calm
	var shapes := []
	var ramps := []
	for h: Array in valley.hills:
		for k in range(-1, lands + 1):
			for turned: bool in [false, true]:
				var e := h.duplicate()
				for i: int in {"shelf": [], "mesa": [1], "ridge": [1, 3], "ramp": [1, 3]}[h[0]]:
					e[i] = W - float(h[i]) if turned else float(h[i])
					e[i + 1] = (LAND - float(h[i + 1]) if turned else float(h[i + 1])) + k * LAND
				if h[0] == "shelf":
					if k != 0:
						continue
					e = ["ridge", W + 60.0, -60.0, W + 60.0, H + 60.0, 60.0 + float(h[1]), h[2]] if turned else ["ridge", -60.0, -60.0, -60.0, H + 60.0, 60.0 + float(h[1]), h[2]]
				(ramps if h[0] == "ramp" else shapes).append(e)
	for e: Array in shapes:
		var mesa: bool = e[0] == "mesa"
		var a := Vector2(e[1], e[2])
		var b := a if mesa else Vector2(e[3], e[4])
		var r := Vector2(e[3], e[4]) if mesa else Vector2(e[5], e[5])
		var top := float(e[5] if mesa else e[6])
		for i: int in _corners(a, b, r + Vector2.ONE * (WALL + 2.5)):
			var p := Vector2(i % w, i / w)
			var off := 0.0
			if mesa:   # a square with very round corners
				var u := ((p - a) / r).abs()
				off = (pow(pow(u.x, 3.0) + pow(u.y, 3.0), 1.0 / 3.0) - 1.0) * minf(r.x, r.y)
			else:
				off = p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) - r.x
			var k := 1.0 - smoothstep(0.0, WALL, off + bend[i] * 1.6)
			if k > 0.0:
				lift[i] = maxf(lift[i], lerpf(base, top, k))
	# A little up and down everywhere but at the river.
	var bed := float(valley.get("gorge", 0.0)) + (0.0 if valley.river.is_empty() else float(valley.river[0]))
	for i in n:
		var from_river := absf(i % w - river_x(i / w))
		if valley.has("gorge"):
			lift[i] = lerpf(0.0, lift[i], smoothstep(0.0, WALL, from_river - float(valley.gorge) + bend[i] * 0.8))
		lift[i] += bend[i] * 0.5 * (1.0 if bed == 0.0 else smoothstep(bed + 3.0, bed + 7.0, from_river))
		lift[i] = maxf(lift[i], -0.1 if base == 0.0 else 0.0)   # the river's water would stand in deeper hollows
	for e: Array in ramps:
		var a := Vector2(e[1], e[2])
		var b := Vector2(e[3], e[4])
		for i: int in _corners(a, b, Vector2.ONE * (float(e[5]) + 1.5)):
			var p := Vector2(i % w, i / w)
			var along := (p - a).dot(b - a) / a.distance_squared_to(b)
			if along < 0.0 or along > 1.0:
				continue
			var k := 1.0 - smoothstep(0.0, 1.4, p.distance_to(a.lerp(b, along)) - float(e[5]))
			lift[i] = lerpf(lift[i], lerpf(float(e[6]), float(e[7]), along), k)
	for i in n / 2:   # to the last digit the same for both sides
		lift[n - 1 - i] = lift[i]

## All corners less than `r` from the rectangle between a and b.
func _corners(a: Vector2, b: Vector2, r: Vector2) -> PackedInt32Array:
	var out := PackedInt32Array()
	for y in range(maxi(0, ceili(minf(a.y, b.y) - r.y)), mini(H, floori(maxf(a.y, b.y) + r.y)) + 1):
		for x in range(maxi(0, ceili(minf(a.x, b.x) - r.x)), mini(W, floori(maxf(a.x, b.x) + r.x)) + 1):
			out.append(y * (W + 1) + x)
	return out

## Metres between the lowest and the highest corner of a tile.
func steepness(t: Vector2i) -> float:
	var i := t.y * (W + 1) + t.x
	var j := i + W + 1
	return maxf(maxf(lift[i], lift[i + 1]), maxf(lift[j], lift[j + 1])) - minf(minf(lift[i], lift[i + 1]), minf(lift[j], lift[j + 1]))

## Makes cliffs, ramps and bridges of the ground, and rock of what nobody can get to.
func _carve() -> void:
	var gorge := float(valley.get("gorge", 0.0))
	var base := float(valley.get("base", 0.0))
	for i in ground.size():
		var t := Vector2i(i % W, i / W)
		if gorge > 0.0:
			var mid := river_x(t.y + 0.5)
			var over := false
			if absf(t.x + 0.5 - mid) < gorge + WALL + 2.0:
				var c := i + t.y   # its first corner
				var low := minf(minf(lift[c], lift[c + 1]), minf(lift[c + W + 1], lift[c + W + 2]))
				for g: Array in valley.gates:
					over = over or low < base - 0.2 and absf(t.y % LAND + 0.5 - float(g[0])) < float(g[1])
			if over:
				ground[i] = BRIDGE
				continue
			if ground[i] == FORD:
				ground[i] = WATER
		if ground[i] == WATER or ground[i] == FORD:
			continue
		var steep := steepness(t)
		if steep > TOO_STEEP:
			ground[i] = CLIFF
		elif steep > STEEP:
			ground[i] = SLOPE
	var home := BASE.y * W + BASE.x
	var seen := PackedByteArray()
	seen.resize(W * H)
	seen[home] = 1
	var edge := PackedInt32Array([home])
	var sum := 0.0
	var many := 0
	while not edge.is_empty():
		var i := edge[edge.size() - 1]
		edge.resize(edge.size() - 1)
		sum += lift[i + i / W]
		many += 1
		var x := i % W
		for j: int in [i - 1 if x > 0 else -1, i + 1 if x < W - 1 else -1, i - W, i + W]:
			if j >= 0 and j < W * H and seen[j] == 0 and ground[j] != WATER and ground[j] != CLIFF:
				seen[j] = 1
				edge.append(j)
	level = sum / many
	for i in ground.size():
		if seen[i] == 0 and ground[i] != WATER:
			ground[i] = CLIFF

## How high one stands there: on the ground, or on a bridge. (The cut of a ford is the picture's affair.)
func height(p: Vector2) -> float:
	if not hilly:
		return 0.0
	var x := clampf(p.x / TILE, 0.0, W - 0.001)
	var y := clampf(p.y / TILE, 0.0, H - 0.001)
	var i := int(y) * W + int(x)
	if ground[i] == BRIDGE:
		return float(valley.base) + 0.1
	return _land(x, y)

func _land(x: float, y: float) -> float:
	var i := int(y) * (W + 1) + int(x)
	return lerpf(lerpf(lift[i], lift[i + 1], x - int(x)), lerpf(lift[i + W + 1], lift[i + W + 2], x - int(x)), y - int(y))

## What standing higher than the other adds to a shot, in metres (less than nothing from below).
func reach_over(from: Vector2, to: Vector2) -> float:
	return clampf((height(from) - height(to)) * 0.5, -3.0, 4.0) if hilly else 0.0

## How much farther one sees from up there.
func outlook(p: Vector2) -> float:
	return clampf((height(p) - level) * 1.2, 0.0, 8.0) if hilly else 0.0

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

## Where a side starts, its Lord's place (even: west, odd: east; 0 and 1 in the first strip).
static func base(side: int) -> Vector2i:
	return (BASE if side & 1 == 0 else Vector2i(W - 1, LAND - 1) - BASE) + Vector2i(0, side / 2 * LAND)

## The middle of a side's own strip.
static func heart(side: int) -> Vector2:
	return Vector2(W, LAND * (side / 2 * 2 + 1)) * TILE * 0.5

func at(t: Vector2i) -> int:
	return ground[t.y * W + t.x]

func solid(t: Vector2i) -> bool:
	var g := ground[t.y * W + t.x]
	return g == WATER or g == ROCK or g == CLIFF or blocked[t.y * W + t.x] != 0

## How fast the ground lets you go, 1 on grass.
func pace(t: Vector2i, horse: bool) -> float:
	return (PACE_HORSE if horse else PACE_FOOT)[ground[t.y * W + t.x]]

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
		sum += TIGHT[room] if g == GRASS else TIGHT[room] / (PACE_HORSE[g] if horse else PACE_FOOT[g])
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
