class_name TiltBoard
extends RefCounted
## One Tiltline playfield: ten numbered target holes (a constellation the
## ball climbs star by star) among plain holes. Built from (seed, board
## number, generator) with integer maths only (millimetres, squared
## distances, a seeded RandomNumberGenerator), so every peer builds exactly
## the same layout and nothing travels on the wire but the seed and the
## generator version (geo_hash() proves it).
##
## As on the real machines, the holes come in a few sizes and the targets
## are the smallest: plain holes are 34, 38 or 42 mm across, a target 32.
##
## Two generators:
## - GEN 2 (fresh boards, the default): every board of a game has its own
##   layout style (SCATTER, LANES, SHELVES, MOATS, CHEVRONS, CLUSTERS) and
##   colour, and its own target pattern. Then it is checked: every target has
##   a route on which the ball's centre keeps room_mm() clear of every other
##   rim (plain holes in the way are taken out until it does), and the board
##   must land in its difficulty band (how many targets need a tight gap,
##   band_for()); a board outside it is built again from the next attempt.
## - GEN 1 (classic): the round-1 blue-noise scatter, played on one fixed
##   seed (CLASSIC_SEED): the same six boards every game, to learn and to
##   compare scores, like a real cabinet's one playfield.
## Later boards are harder in four ways: more plain holes, tighter gaps
## between them and more of the big ones, wider swings from one star to the
## next, and less spare room on the route.

## The generator this build makes fresh boards with. The host sends it in
## the setup; a peer with another version would build other boards.
const GEN := 2
const CLASSIC_SEED := 1983
const W_MM := 460
const H_MM := 960
const TARGETS := 10
## The board shader holds at most 96 holes.
const MAX_HOLES := 96
## Where the ball's centre sits when the bar is all the way down.
const START_MM := Vector2i(230, 47)
## Plain holes keep out of the start strip and the side walls.
const HOLE_X_MIN := 28
const HOLE_X_MAX := 432
const HOLE_Y_MIN := 118
const HOLE_Y_MAX := 935
## Hole radii: every target, and the plain sizes (small, medium, large).
const TARGET_R_MM := 16
const PLAIN_R_MM := [17, 19, 21]
## The ball's centre is safe this far inside a hole's rim (TiltSim drops it
## 1.9 mm inside): clear of hole i means further than rads[i] - CLEAR_IN
## from its centre.
const CLEAR_IN := 0
const BALL_R_MM := 13
const GRID := 4
## GEN 2 checks search a coarser grid (fast enough to run a few per board).
const VGRID := 6
## Shapes (LANES, SHELVES, MOATS, CHEVRONS, CLUSTERS) are walls of holes
## this far apart rim to rim: too tight for the 26 mm ball, so they read
## and play as walls, with doors and gates that keep the full route room.
const WALL_MM := 10
const STYLES := ["SCATTER", "LANES", "SHELVES", "MOATS", "CHEVRONS", "CLUSTERS"]
## How the ten stars are laid out (each board of a game has its own):
## ZIGZAG wide swings, WANDER a random walk, SIDES along the walls, SNAKE
## rows of three across and back, TOWER a narrow climb up the middle,
## U-TURN up the left half and back down the right.
const PATTERNS := ["ZIGZAG", "WANDER", "SIDES", "SNAKE", "TOWER", "U-TURN"]
## What the player sees: one name per style, painted to match
## (TiltCabinet.THEMES). Classic boards are CLASSIC.
const NAMES := ["STARFIELD", "RACEWAY", "TERRACES", "LAGOON", "HERRINGBONE", "ARCHIPELAGO"]

var seed := 0
var number := 1
var gen := GEN
## Layout style (index into STYLES; GEN 1 boards are all SCATTER) and target pattern.
var style := 0
var pattern := 0
## Hole centres in metres (board coordinates: x right, y up, origin at the
## playfield's bottom-left). The first TARGETS entries are the targets, in order.
var holes := PackedVector2Array()
## 0 for a plain hole, k for target k.
var kinds := PackedInt32Array()
## Hole radii in metres.
var radii := PackedFloat32Array()
## Plain holes taken out by the route check (tests report it).
var cleared := 0
## GEN 2: attempts it took to land in the band, and the targets that need a tight gap.
var attempts := 1
var tight := 0

static var _cache := {}
static var _tasks := {}
static var _mutex := Mutex.new()

## The board, from the cache when it was built (or prefetched) before.
static func make(board_seed: int, board_number: int, generator := GEN) -> TiltBoard:
	var key := _key(board_seed, board_number, generator)
	_mutex.lock()
	var b: TiltBoard = _cache.get(key)
	var task: int = _tasks.get(key, -1)
	_mutex.unlock()
	if task >= 0:
		# Every pool task is waited for once (a finished one returns at once).
		WorkerThreadPool.wait_for_task_completion(task)
		_mutex.lock()
		_tasks.erase(key)
		b = _cache.get(key)
		_mutex.unlock()
		if b != null:
			return b
	b = build(board_seed, board_number, generator)
	_store(key, b)
	return b

## Start building a board on a worker thread (the next board, while the
## current one is played), so the board clear never waits for it.
static func prefetch(board_seed: int, board_number: int, generator := GEN) -> void:
	var key := _key(board_seed, board_number, generator)
	_mutex.lock()
	var known := _cache.has(key) or _tasks.has(key)
	_mutex.unlock()
	if known:
		return
	var id := WorkerThreadPool.add_task(func() -> void: _store(key, build(board_seed, board_number, generator)))
	_mutex.lock()
	_tasks[key] = id
	_mutex.unlock()

## The board if it is ready (cached, or a prefetch has finished), else null:
## never waits, so a menu picture can ask every frame.
static func peek(board_seed: int, board_number: int, generator := GEN) -> TiltBoard:
	var key := _key(board_seed, board_number, generator)
	_mutex.lock()
	var task: int = _tasks.get(key, -1)
	var done := task < 0 or WorkerThreadPool.is_task_completed(task)
	_mutex.unlock()
	if not done:
		return null
	if task < 0:
		_mutex.lock()
		var b: TiltBoard = _cache.get(key)
		_mutex.unlock()
		return b
	return make(board_seed, board_number, generator)

## A new board, never from the cache (tests build twice to compare).
static func build(board_seed: int, board_number: int, generator := GEN) -> TiltBoard:
	var b := TiltBoard.new()
	b.seed = board_seed
	b.number = maxi(1, board_number)
	b.gen = generator
	if generator == 1:
		b._generate()
	else:
		b._generate_v2()
	return b

static func _key(board_seed: int, board_number: int, generator: int) -> String:
	return "%d:%d:%d" % [generator, board_seed, maxi(1, board_number)]

static func _store(key: String, b: TiltBoard) -> void:
	_mutex.lock()
	if _cache.size() > 48:
		_cache.clear()
	_cache[key] = b
	_mutex.unlock()

func target_pos(k: int) -> Vector2:
	return holes[clampi(k, 1, TARGETS) - 1]

## The board's name for players ("RACEWAY"), CLASSIC for generator 1.
func board_name() -> String:
	return NAMES[style] if gen >= 2 else "CLASSIC"

func style_name() -> String:
	return STYLES[style]

## One number for the whole layout (FNV-1a over generator, seed, board and
## every hole's centre and radius in mm): equal on every peer, or the peers
## play different boards.
func geo_hash() -> int:
	var h := 2166136261
	var vals: Array[int] = [gen, seed, number, holes.size()]
	var hm := holes_mm()
	var rm := rads_mm()
	for i in range(hm.size()):
		vals.append(hm[i].x)
		vals.append(hm[i].y)
		vals.append(rm[i])
	for v in vals:
		for byte in range(4):
			h = ((h ^ ((v >> (byte * 8)) & 0xff)) * 16777619) & 0xffffffff
	return h

func geo_hex() -> String:
	return "%08x" % geo_hash()

## GEN 2: the least room (mm) the ball's centre keeps from every rim on the
## guaranteed route to each target, by board number.
## Measured with the human models (keys and pad, docs/playtest/tiltline.md):
## stars whose best route has 16 mm or less are where a person can lose
## five balls or more on one star; keyboard hands want much more room than
## pad hands, so board 1 (newcomers) is the most open.
static func room_mm(n: int) -> int:
	var by: Array[int] = [26, 23, 20, 18, 17, 16]
	return by[_d(n)]

## A target "needs a tight gap" when no route reaches it with this much room
## (mm, ball centre to every other rim): its best route has room_mm() to
## room_mm() + 4, the hardest a board may ask.
static func tight_mm(n: int) -> int:
	return room_mm(n) + 4

## The least rim-to-rim gap between two holes, by board number.
static func edge_mm(n: int) -> int:
	return maxi(32 - 3 * _d(n), 18)

## GEN 2: how many targets may need a tight gap, by board number.
static func band_for(n: int) -> Vector2i:
	var lo: Array[int] = [0, 0, 0, 1, 1, 2]
	var hi: Array[int] = [6, 7, 8, 9, 10, 10]
	var i := clampi(n - 1, 0, 5)
	return Vector2i(lo[i], hi[i])

## GEN 1 (classic): the round-1 generator, unchanged (its boards must not move).
func _generate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed) * 7919 + number * 104729 + 17
	var pts: Array[Vector2i] = []
	var rads: Array[int] = []
	# Targets climb the board with a sideways swing between neighbours,
	# wider on later boards.
	var swing := mini(110 + 14 * (number - 1), 190)
	var prev_x := -1000
	for k in range(1, TARGETS + 1):
		var y := 168 + (k - 1) * 77 + rng.randi_range(-12, 12)
		var x := 230
		for _try in range(80):
			x = rng.randi_range(48, 412)
			if absi(x - prev_x) < swing:
				continue
			var ok := true
			for p: Vector2i in pts:
				if _d2(p, Vector2i(x, y)) < 95 * 95:
					ok = false
					break
			if ok:
				break
		pts.append(Vector2i(x, y))
		rads.append(TARGET_R_MM)
		prev_x = x
	# Plain holes: a blue-noise scatter, denser on later boards, with more of
	# the big sizes. `edge` is the least rim-to-rim gap.
	var want := mini(46 + 7 * (number - 1), 84)
	var edge := maxi(32 - 3 * (number - 1), 18)
	var big := mini(10 + 7 * (number - 1), 40)
	var mid := 30
	var placed := 0
	for _try in range(7000):
		if placed >= want:
			break
		var p := Vector2i(rng.randi_range(HOLE_X_MIN, HOLE_X_MAX), rng.randi_range(HOLE_Y_MIN, HOLE_Y_MAX))
		var roll := rng.randi_range(0, 99)
		var r: int = PLAIN_R_MM[2] if roll < big else (PLAIN_R_MM[1] if roll < big + mid else PLAIN_R_MM[0])
		var ok := true
		for i in range(pts.size()):
			var need := edge + r + rads[i]
			if _d2(p, pts[i]) < need * need:
				ok = false
				break
		if ok:
			pts.append(p)
			rads.append(r)
			placed += 1
	cleared = _make_reachable(pts, rads)
	_store_layout(pts, rads)


# --- Generator 2: styles, patterns, checks --------------------------------------

## Board n's knobs, 0 (board 1) .. 1 (board 6 and on).
static func _d(n: int) -> int:
	return clampi(n - 1, 0, 5)

func _generate_v2() -> void:
	var n := number
	var d := _d(n)
	var order := style_order(seed)
	style = order[(n - 1) % order.size()]
	var best_pts: Array[Vector2i] = []
	var best_rads: Array[int] = []
	var best_miss := 1 << 20
	var band := band_for(n)
	for attempt in range(4):
		var rng := RandomNumberGenerator.new()
		rng.seed = absi(seed) * 7919 + n * 104729 + attempt * 15485863 + 29
		# The route shape is part of the board's look: the same on every try.
		pattern = _pattern_order()[(n - 1) % PATTERNS.size()]
		var pts: Array[Vector2i] = []
		var rads: Array[int] = []
		_targets_v2(rng, pts, rads, d)
		var edge := edge_mm(n)
		var big := 10 + 6 * d
		var want := 44 + 7 * d
		# The style's own shapes, then (all but LANES and SHELVES) a sprinkle
		# of loose holes, spaced wider so the shapes still read at a glance.
		match style:
			1:
				_lanes(rng, pts, rads, edge, big, d)
				_scatter(rng, pts, rads, edge + 12, big, pts.size() - TARGETS + want * d / 25)
			2:
				_shelves(rng, pts, rads, edge, big, d)
				_scatter(rng, pts, rads, edge + 12, big, pts.size() - TARGETS + want * d / 25)
			3:
				_moats(rng, pts, rads, edge, big, d)
				_scatter(rng, pts, rads, edge + 18, big, pts.size() - TARGETS + want / 4)
			4:
				_chevrons(rng, pts, rads, edge, big)
				_scatter(rng, pts, rads, edge + 16, big, pts.size() - TARGETS + want / 3)
			5:
				# Islands leave open water round every star: from board 4
				# on, a few stars get a moat first and the islands fill round.
				for _m in range(0 if d < 3 else d - 1):
					_moat(rng, pts, rads, rng.randi_range(0, TARGETS - 1), _size(rng, big), d, maxi(edge - 12, 18))
				_clusters(rng, pts, rads, edge, big, d)
				_scatter(rng, pts, rads, edge + 26, big, pts.size() - TARGETS + want / 6)
			_:
				_scatter(rng, pts, rads, edge, big, want)
		var removed := _make_reachable(pts, rads, room_mm(n), VGRID)
		if best_pts.is_empty():
			best_pts = pts
			best_rads = rads
		if count_reached(pts, rads, room_mm(n), VGRID) < TARGETS:
			continue
		# Too many squeezes: open the gaps on the way to the first ones.
		var res := scan(pts, rads, tight_mm(n), VGRID)
		var t := TARGETS - int(res.reached)
		var opened := 0
		while t > band.y and opened < 8 and _open_gap(pts, rads, res):
			opened += 1
			removed += 1
			res = scan(pts, rads, tight_mm(n), VGRID)
			t = TARGETS - int(res.reached)
		var miss := maxi(band.x - t, 0) + maxi(t - band.y, 0)
		if miss < best_miss:
			best_miss = miss
			best_pts = pts
			best_rads = rads
			cleared = removed
			tight = t
			attempts = attempt + 1
		if miss == 0:
			break
	# Too few squeezes (LANES and CLUSTERS get theirs from walls and
	# detours): close in on open stars, a hole at a time, on the best try.
	if tight < band.x and count_reached(best_pts, best_rads, room_mm(n), VGRID) == TARGETS:
		var rng := RandomNumberGenerator.new()
		rng.seed = absi(seed) * 6007 + n * 911 + 3
		tight = _tighten(rng, best_pts, best_rads, n, band.x, tight)
	_store_layout(best_pts, best_rads)

## Adds plain holes beside stars that are still reached with room to spare
## (at tight_mm), keeping each one that makes another star a squeeze and
## leaves every star reachable at room_mm. Returns the new tight count.
static func _tighten(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], n: int, need: int, t: int) -> int:
	var room := room_mm(n)
	var d := _d(n)
	var open := scan(pts, rads, tight_mm(n), VGRID).open as PackedInt32Array
	for _try in range(14):
		if t >= need or pts.size() >= MAX_HOLES - 8 or open.is_empty():
			break
		var k := open[rng.randi_range(0, open.size() - 1)]
		var before := pts.size()
		_moat(rng, pts, rads, k, PLAIN_R_MM[rng.randi_range(0, 1)], d, maxi(edge_mm(n) - 12, 18))
		var res := scan(pts, rads, tight_mm(n), VGRID)
		var nt := TARGETS - int(res.reached)
		if pts.size() > before and nt > t and count_reached(pts, rads, room, VGRID) == TARGETS:
			t = nt
			open = res.open as PackedInt32Array
		else:
			pts.resize(before)
			rads.resize(before)
	return t

## The six route shapes in a seeded order, board 1 never U-TURN (it asks
## you to bring the ball back down, not a first lesson).
func _pattern_order() -> Array[int]:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed) * 48611 + 17
	var order: Array[int] = [0, 1, 2, 3, 4, 5]
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[j]
		order[j] = tmp
	if order[0] == 5:
		order[0] = order[1]
		order[1] = 5
	return order

## Board 1's style is one of these (MOATS and CLUSTERS are the two busiest).
const FIRST_STYLES: Array[int] = [0, 1, 2, 4]

## The six styles in a seeded order: every game shows them in another order.
## Board 1 is one of FIRST_STYLES, each as likely (audit 3: the old order,
## seeded straight from small seeds, opened on TERRACES or STARFIELD 3 times
## in 4).
static func style_order(board_seed: int) -> Array[int]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix(absi(board_seed) + 5)
	var first: int = FIRST_STYLES[rng.randi_range(0, FIRST_STYLES.size() - 1)]
	var rest: Array[int] = []
	for st in range(6):
		if st != first:
			rest.append(st)
	for i in range(rest.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := rest[i]
		rest[i] = rest[j]
		rest[j] = tmp
	var order: Array[int] = [first]
	order.append_array(rest)
	return order

## Board 1's style for a seed (cheap: no board is built).
static func first_style(board_seed: int) -> int:
	return style_order(board_seed)[0]

## A seed scrambled into a well-spread 31-bit number (a few Lehmer steps),
## so neighbouring seeds start their generators far apart.
static func _mix(x: int) -> int:
	var v := (x % 2147483646) + 1
	for _i in range(3):
		v = (v * 48271) % 2147483647
	return v

func _store_layout(pts: Array[Vector2i], rads: Array[int]) -> void:
	holes.clear()
	kinds.clear()
	radii.clear()
	for i in range(mini(pts.size(), MAX_HOLES)):
		holes.append(Vector2(pts[i]) * 0.001)
		kinds.append(i + 1 if i < TARGETS else 0)
		radii.append(rads[i] * 0.001)

## Ten targets climbing the board: ZIGZAG swings wide from side to side,
## WANDER drifts, SIDES visits left, right and middle thirds in turn.
func _targets_v2(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], d: int) -> void:
	var swing := 110 + 16 * d
	var prev_x := rng.randi_range(120, 340)
	var thirds: Array[int] = [0, 2, 1]
	if rng.randi_range(0, 1) == 1:
		thirds = [2, 0, 1]
	for k in range(1, TARGETS + 1):
		var y := 168 + (k - 1) * 77 + rng.randi_range(-12, 12)
		var x := 230
		for _try in range(80):
			match pattern:
				3:
					# SNAKE: rows of three, left to right, then back.
					var row := (k - 1) / 3
					var col := (k - 1) % 3
					if row % 2 == 1:
						col = 2 - col
					if k == TARGETS:
						col = 1
					x = 85 + col * 145 + rng.randi_range(-22, 22)
					y = 180 + row * 238 + rng.randi_range(-14, 14)
				4:
					# TOWER: a narrow climb up the middle.
					x = (182 if k % 2 == 1 else 278) + rng.randi_range(-14, 14)
				5:
					# U-TURN: up the left half, over the top, down the right.
					if k <= 5:
						x = rng.randi_range(55, 150)
						y = 175 + (k - 1) * 160 + rng.randi_range(-12, 12)
					else:
						x = rng.randi_range(310, 405)
						y = 860 - (k - 6) * 160 + rng.randi_range(-12, 12)
				1:
					var step := rng.randi_range(60, 110 + 12 * d)
					x = prev_x + (step if rng.randi_range(0, 1) == 1 else -step)
					if x < 48 or x > 412:
						x = prev_x - (x - prev_x)
				2:
					var third := thirds[(k - 1) % 3]
					x = 48 + third * 121 + rng.randi_range(0, 121)
				_:
					x = rng.randi_range(48, 412)
					if absi(x - prev_x) < swing:
						continue
			x = clampi(x, 48, 412)
			if _fits(pts, rads, Vector2i(x, y), TARGET_R_MM, 95 - 2 * TARGET_R_MM):
				break
		pts.append(Vector2i(x, y))
		rads.append(TARGET_R_MM)
		prev_x = x

## Is a hole of radius r at p clear (rim to rim, at least `edge` mm) of all
## holes so far, and inside the hole area?
static func _fits(pts: Array[Vector2i], rads: Array[int], p: Vector2i, r: int, edge: int, near_target := -1) -> bool:
	if p.x < HOLE_X_MIN or p.x > HOLE_X_MAX or p.y < HOLE_Y_MIN or p.y > HOLE_Y_MAX:
		return false
	for i in range(pts.size()):
		var need := (near_target if i < TARGETS and near_target >= 0 else edge) + r + rads[i]
		if _d2(p, pts[i]) < need * need:
			return false
	return true

static func _size(rng: RandomNumberGenerator, big: int) -> int:
	var roll := rng.randi_range(0, 99)
	return PLAIN_R_MM[2] if roll < big else (PLAIN_R_MM[1] if roll < big + 30 else PLAIN_R_MM[0])

static func _add(pts: Array[Vector2i], rads: Array[int], p: Vector2i, r: int, edge: int, near_target := -1) -> bool:
	if pts.size() >= MAX_HOLES or not _fits(pts, rads, p, r, edge, near_target):
		return false
	pts.append(p)
	rads.append(r)
	return true

## Blue noise up to `want` plain holes (the whole of SCATTER, the fill of the rest).
func _scatter(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], edge: int, big: int, want: int) -> void:
	# Buckets of 80 mm (more than the widest spacing, 32 + 21 + 21): a
	# candidate only checks the holes in its own and the eight next buckets.
	const B := 80
	var bw := W_MM / B + 1
	var buckets: Array[PackedInt32Array] = []
	for _i in range(bw * (H_MM / B + 1)):
		buckets.append(PackedInt32Array())
	for i in range(pts.size()):
		buckets[(pts[i].y / B) * bw + pts[i].x / B].append(i)
	var misses := 0
	for _try in range(4000):
		if pts.size() - TARGETS >= want or misses > 350 or pts.size() >= MAX_HOLES:
			return
		var p := Vector2i(rng.randi_range(HOLE_X_MIN, HOLE_X_MAX), rng.randi_range(HOLE_Y_MIN, HOLE_Y_MAX))
		var r := _size(rng, big)
		var ok := true
		var bx := p.x / B
		var by := p.y / B
		for yy in range(maxi(by - 1, 0), by + 2):
			for xx in range(maxi(bx - 1, 0), mini(bx + 2, bw)):
				var bi := yy * bw + xx
				if bi >= buckets.size():
					continue
				for i in buckets[bi]:
					var need := edge + r + rads[i]
					if _d2(p, pts[i]) < need * need:
						ok = false
						break
				if not ok:
					break
			if not ok:
				break
		if ok:
			buckets[by * bw + bx].append(pts.size())
			pts.append(p)
			rads.append(r)
			misses = 0
		else:
			misses += 1

## LANES: four or five columns of holes up the board, with gates: climbing
## is easy, crossing over to another lane means threading a gate.
func _lanes(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], edge: int, big: int, d: int) -> void:
	var near := maxi(edge - 12, 18)
	var cols := rng.randi_range(3, 4) + (1 if d >= 3 else 0)
	var span := HOLE_X_MAX - HOLE_X_MIN - 40
	var gate := 16 - d
	for c in range(cols):
		var x0 := HOLE_X_MIN + 20 + c * span / (cols - 1) + rng.randi_range(-8, 8)
		var y := HOLE_Y_MIN + rng.randi_range(0, 40)
		while y < HOLE_Y_MAX:
			var r := _size(rng, big)
			if rng.randi_range(0, 99) < gate:
				y += 2 * r + 46
			else:
				_add(pts, rads, Vector2i(x0 + rng.randi_range(-2, 2), y), r, WALL_MM, near)
			y += 2 * r + WALL_MM + rng.randi_range(0, 3)

## SHELVES: sloping rows of holes across the board, each with a door or two
## that never line up with the row below: the climb zigzags.
func _shelves(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], edge: int, big: int, d: int) -> void:
	var near := maxi(edge - 12, 18)
	var y0 := HOLE_Y_MIN + 30 + rng.randi_range(0, 30) - 4 * d
	var left_door := rng.randi_range(0, 1) == 1
	while y0 < HOLE_Y_MAX - 20:
		var slope := rng.randi_range(-50, 50)
		var door_x := rng.randi_range(70, 200) if left_door else rng.randi_range(260, 390)
		var door_w := rng.randi_range(66, 90)
		var x := HOLE_X_MIN + rng.randi_range(0, 16)
		while x <= HOLE_X_MAX:
			var r := _size(rng, big)
			if absi(x - door_x) > door_w / 2 + r:
				_add(pts, rads, Vector2i(x, y0 + slope * (x - 230) / 230), r, WALL_MM, near)
			x += 2 * r + WALL_MM + rng.randi_range(0, 3)
		left_door = not left_door
		y0 += rng.randi_range(112 - 6 * d, 146 - 8 * d)

## MOATS: most targets sit in a ring of holes with one opening, mostly from
## below, sideways on later boards.
func _moats(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], edge: int, big: int, d: int) -> void:
	var near := maxi(edge - 12, 18)
	for k in range(TARGETS):
		if rng.randi_range(0, 99) >= 70 + 6 * d:
			continue
		_moat(rng, pts, rads, k, _size(rng, big), d, near)

## A ring of holes round star k with one opening, mostly downward.
static func _moat(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], k: int, r: int, d: int, near: int) -> void:
	var c := pts[k]
	var ring := TARGET_R_MM + r + 22 + rng.randi_range(0, 6)
	var gap := deg_to_rad(float(rng.randi_range(75, 100)))
	var open := deg_to_rad(float(-90 + rng.randi_range(-35 - 10 * d, 35 + 10 * d)))
	var step := float(2 * r + WALL_MM + 1) / float(ring)
	var a := open + gap * 0.5
	while a < open + TAU - gap * 0.5:
		var p := c + Vector2i(roundi(cos(a) * ring), roundi(sin(a) * ring))
		_add(pts, rads, p, r, WALL_MM, near)
		a += step

## CHEVRONS: slanted lines of holes from the side walls, in a herringbone:
## each one is a ramp the ball must get round at its open end.
func _chevrons(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], edge: int, big: int) -> void:
	var near := maxi(edge - 12, 18)
	var y0 := HOLE_Y_MIN + rng.randi_range(10, 50)
	var from_left := rng.randi_range(0, 1) == 1
	while y0 < HOLE_Y_MAX - 30:
		var length := rng.randi_range(170, 270)
		var rise := rng.randi_range(-70, 90)
		var r := _size(rng, big)
		var steps := length / (2 * r + WALL_MM + 1)
		for s in range(steps + 1):
			var x := HOLE_X_MIN + s * length / maxi(steps, 1)
			if not from_left:
				x = HOLE_X_MAX - (x - HOLE_X_MIN)
			_add(pts, rads, Vector2i(x, y0 + s * rise / maxi(steps, 1)), r, WALL_MM, near)
		from_left = not from_left
		y0 += rng.randi_range(105, 140)

## CLUSTERS: tight clumps of holes with open ground between them.
func _clusters(rng: RandomNumberGenerator, pts: Array[Vector2i], rads: Array[int], edge: int, big: int, d: int) -> void:
	var near := maxi(edge - 12, 18)
	var count := rng.randi_range(6, 8) + d / 2
	for _c in range(count):
		var c := Vector2i(rng.randi_range(70, 390), rng.randi_range(HOLE_Y_MIN + 40, HOLE_Y_MAX - 30))
		var spread := rng.randi_range(36, 60)
		for _try in range(40):
			var p := c + Vector2i(rng.randi_range(-spread, spread), rng.randi_range(-spread, spread))
			if _d2(p, c) <= spread * spread:
				_add(pts, rads, p, _size(rng, big), WALL_MM, near)

static func _d2(a: Vector2i, b: Vector2i) -> int:
	var dx := a.x - b.x
	var dy := a.y - b.y
	return dx * dx + dy * dy

# --- Reachability -------------------------------------------------------------

## Take plain holes out until every target has a route keeping `extra` mm
## of room from every other rim. Returns how many went.
func _make_reachable(pts: Array[Vector2i], rads: Array[int], extra := -CLEAR_IN, g := GRID) -> int:
	var removed := 0
	for _round in range(80):
		var res := scan(pts, rads, extra, g)
		var bad: int = res.bad
		if bad < 0:
			return removed
		if not _open_gap(pts, rads, res):
			return removed
		removed += 1
	return removed

## Take out the plain hole nearest to the gap between the furthest point a
## search reached and the target it missed (`res` from reach_all).
static func _open_gap(pts: Array[Vector2i], rads: Array[int], res: Dictionary) -> bool:
	var from: Vector2i = res.closest
	var to: Vector2i = pts[int(res.bad)]
	var best := -1
	var best_d := 1 << 30
	for i in range(TARGETS, pts.size()):
		var d := _seg_d2(pts[i], from, to)
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return false
	pts.remove_at(best)
	rads.remove_at(best)
	return true

## Squared distance from p to the segment a-b (integer mm, rounded).
static func _seg_d2(p: Vector2i, a: Vector2i, b: Vector2i) -> int:
	var ab := Vector2(b - a)
	var ap := Vector2(p - a)
	var l2 := ab.length_squared()
	var t := 0.0 if l2 <= 0.0 else clampf(ap.dot(ab) / l2, 0.0, 1.0)
	var q := Vector2(a) + ab * t
	return int((Vector2(p) - q).length_squared())

static func _cols() -> int:
	return (W_MM - 2 * BALL_R_MM) / GRID + 1

static func _rows() -> int:
	return (H_MM - START_MM.y) / GRID + 1

## One search from the start over the space clear of every hole (by
## `extra` mm more than its rim; on a `g` mm grid). A target counts as
## reached when the search gets next to its own ring (from there the ball
## rolls straight in). Returns {reached: how many targets, bad: the first
## unreached target index or -1, closest: Vector2i, the reached cell nearest
## that target (mm)}.
static func scan(pts: Array[Vector2i], rads: Array[int], extra := -CLEAR_IN, g := GRID) -> Dictionary:
	var cols := (W_MM - 2 * BALL_R_MM) / g + 1
	var rows := (H_MM - START_MM.y) / g + 1
	var blocked := _blocked(pts, rads, -1, extra, 0, g)
	var start := clampi((START_MM.x - BALL_R_MM) / g, 0, cols - 1)
	var seen := _flood(blocked, cols, rows, start)
	var reached := 0
	var bad := -1
	var open := PackedInt32Array()
	for k in range(mini(TARGETS, pts.size())):
		var t := pts[k]
		var near := rads[k] + extra + g * 2
		var near2 := near * near
		# Any reached cell next to the target's ring?
		var cx0 := maxi(0, (t.x - near - BALL_R_MM) / g)
		var cx1 := mini(cols - 1, (t.x + near - BALL_R_MM) / g + 1)
		var cy0 := maxi(0, (t.y - near - START_MM.y) / g)
		var cy1 := mini(rows - 1, (t.y + near - START_MM.y) / g + 1)
		var ok := false
		for cy in range(cy0, cy1 + 1):
			for cx in range(cx0, cx1 + 1):
				var c := cy * cols + cx
				var mm := Vector2i(BALL_R_MM + cx * g, START_MM.y + cy * g)
				if seen[c] == 1 and _d2(mm, t) <= near2:
					ok = true
					break
			if ok:
				break
		if ok:
			reached += 1
			open.append(k)
		elif bad < 0:
			bad = k
	if bad < 0:
		return {"reached": reached, "bad": -1, "closest": Vector2i.ZERO, "open": open}
	var best := START_MM
	var best_d := 1 << 30
	var tb := pts[bad]
	for c in range(cols * rows):
		if seen[c] == 0:
			continue
		var mm := Vector2i(BALL_R_MM + (c % cols) * g, START_MM.y + (c / cols) * g)
		var d := _d2(mm, tb)
		if d < best_d:
			best_d = d
			best = mm
	return {"reached": reached, "bad": bad, "closest": best, "open": open}

static func reach_all(pts: Array[Vector2i], rads: Array[int], extra := -CLEAR_IN) -> Dictionary:
	return scan(pts, rads, extra)

## How many targets have a route keeping `extra` mm of room from every
## other rim (one search from the start).
static func count_reached(pts: Array[Vector2i], rads: Array[int], extra: int, g := GRID) -> int:
	return int(scan(pts, rads, extra, g).reached)

## Kept for tests: is target k (index) reachable?
static func reach(pts: Array[Vector2i], rads: Array[int], k: int) -> Dictionary:
	var cols := _cols()
	var rows := _rows()
	var blocked := _blocked(pts, rads, k, -CLEAR_IN)
	var seen := _flood(blocked, cols, rows, _cell(START_MM, cols, rows))
	var c := _cell(pts[k], cols, rows)
	return {"ok": seen[c] == 1, "closest": pts[k]}

static func _flood(blocked: PackedByteArray, cols: int, rows: int, start: int) -> PackedByteArray:
	var total := cols * rows
	var seen := PackedByteArray()
	seen.resize(total)
	var queue := PackedInt32Array()
	queue.resize(total)
	var tail := 0
	queue[tail] = start
	tail += 1
	seen[start] = 1
	var head := 0
	while head < tail:
		var c := queue[head]
		head += 1
		var cx := c % cols
		var n := c - 1
		if cx > 0 and seen[n] == 0 and blocked[n] == 0:
			seen[n] = 1
			queue[tail] = n
			tail += 1
		n = c + 1
		if cx < cols - 1 and seen[n] == 0 and blocked[n] == 0:
			seen[n] = 1
			queue[tail] = n
			tail += 1
		n = c - cols
		if n >= 0 and seen[n] == 0 and blocked[n] == 0:
			seen[n] = 1
			queue[tail] = n
			tail += 1
		n = c + cols
		if n < total and seen[n] == 0 and blocked[n] == 0:
			seen[n] = 1
			queue[tail] = n
			tail += 1
	return seen

## Cells the ball's centre cannot cross: within (radius + extra) mm of any
## hole but `skip`. With weight > 0 the cells near holes get a cost instead
## (path planning).
static func _blocked(pts: Array[Vector2i], rads: Array[int], skip: int, extra: int, weight := 0, g := GRID) -> PackedByteArray:
	var cols := (W_MM - 2 * BALL_R_MM) / g + 1
	var rows := (H_MM - START_MM.y) / g + 1
	var out := PackedByteArray()
	out.resize(cols * rows)
	for i in range(pts.size()):
		if i == skip:
			continue
		var r := rads[i] + extra
		var r2 := r * r
		var p := pts[i]
		var cx0 := maxi(0, (p.x - r - BALL_R_MM) / g)
		var cx1 := mini(cols - 1, (p.x + r - BALL_R_MM) / g + 1)
		var cy0 := maxi(0, (p.y - r - START_MM.y) / g)
		var cy1 := mini(rows - 1, (p.y + r - START_MM.y) / g + 1)
		for cy in range(cy0, cy1 + 1):
			var py := START_MM.y + cy * g - p.y
			for cx in range(cx0, cx1 + 1):
				var px := BALL_R_MM + cx * g - p.x
				var d2 := px * px + py * py
				if d2 < r2:
					var c := cy * cols + cx
					if weight > 0:
						out[c] = maxi(out[c], 1 + (r2 - d2) * weight / r2)
					else:
						out[c] = 1
	return out

static func _cell(mm: Vector2i, cols: int, rows: int) -> int:
	var cx := clampi((mm.x - BALL_R_MM) / GRID, 0, cols - 1)
	var cy := clampi((mm.y - START_MM.y) / GRID, 0, rows - 1)
	return cy * cols + cx

static func _mm(c: int, cols: int) -> Vector2i:
	return Vector2i(BALL_R_MM + (c % cols) * GRID, START_MM.y + (c / cols) * GRID)

## Holes in millimetres (TiltBot plans on the same grid).
func holes_mm() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for h: Vector2 in holes:
		out.append(Vector2i(roundi(h.x * 1000.0), roundi(h.y * 1000.0)))
	return out

## Hole radii in millimetres.
func rads_mm() -> Array[int]:
	var out: Array[int] = []
	for r: float in radii:
		out.append(roundi(r * 1000.0))
	return out

func radius(i: int) -> float:
	return radii[i]

## A safe path for the ball's centre from `from` (metres) to target k (1..10),
## in metres, or empty when there is none. Prefers clearance and straight
## climbs (Dial's algorithm over the same grid; TiltBot follows it).
func path_to(k: int, from: Vector2) -> PackedVector2Array:
	var pts := holes_mm()
	var rads := rads_mm()
	var ki := k - 1
	var cols := _cols()
	var rows := _rows()
	var total := cols * rows
	var blocked := _blocked(pts, rads, ki, -CLEAR_IN)
	var near := _blocked(pts, rads, ki, 11, 5)
	# Keep off the side walls too: the rod tilts slowest with the ball at an
	# end, and the ball bounces off the wall, so steering there is clumsy.
	for c0 in range(total):
		var wx := mini(c0 % cols, cols - 1 - c0 % cols) * GRID
		if wx < 12:
			near[c0] = maxi(near[c0], 1 + (12 - wx) / 4)
	var start := _cell(Vector2i(roundi(from.x * 1000.0), roundi(from.y * 1000.0)), cols, rows)
	var goal := _cell(pts[ki], cols, rows)
	var dist := PackedInt32Array()
	dist.resize(total)
	dist.fill(1 << 29)
	var prev := PackedInt32Array()
	prev.resize(total)
	prev.fill(-1)
	const NB := 16
	var buckets: Array[PackedInt32Array] = []
	for i in range(NB):
		buckets.append(PackedInt32Array())
	dist[start] = 0
	buckets[0].append(start)
	var cur := 0
	var empty_run := 0
	var found := -1
	while empty_run < NB:
		var bi := cur % NB
		if buckets[bi].is_empty():
			empty_run += 1
			cur += 1
			continue
		empty_run = 0
		var c := buckets[bi][buckets[bi].size() - 1]
		buckets[bi].remove_at(buckets[bi].size() - 1)
		if dist[c] != cur:
			continue
		if c == goal:
			found = c
			break
		var cx := c % cols
		for side in range(4):
			var n := c
			var sideways := false
			match side:
				0:
					if cx == 0:
						continue
					n = c - 1
					sideways = true
				1:
					if cx == cols - 1:
						continue
					n = c + 1
					sideways = true
				2:
					n = c - cols
					if n < 0:
						continue
				3:
					n = c + cols
					if n >= total:
						continue
			if blocked[n] == 1 and n != goal:
				continue
			# Sideways moves cost a little more: climbing is easy, steering is not.
			var nd := cur + (2 if sideways else 1) + near[n]
			if nd < dist[n]:
				dist[n] = nd
				prev[n] = c
				buckets[nd % NB].append(n)
	var out := PackedVector2Array()
	if found < 0:
		return out
	var c2 := found
	while c2 >= 0:
		out.append(Vector2(_mm(c2, cols)) * 0.001)
		c2 = prev[c2]
	out.reverse()
	out.append(target_pos(k))
	return out
