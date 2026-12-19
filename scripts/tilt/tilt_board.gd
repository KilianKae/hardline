class_name TiltBoard
extends RefCounted
## One Tiltline playfield: ten numbered target holes (a constellation the
## ball climbs star by star) among plain holes. Built from (seed, board
## number) with integer maths only (millimetres, squared distances), so
## every peer builds exactly the same layout and nothing travels on the wire
## but the seed.
##
## As on the real machines, the holes come in a few sizes and the targets
## are the smallest: plain holes are 34, 38 or 42 mm across, a target 32.
## Later boards are harder in three ways: more plain holes, tighter gaps
## between them and more of the big ones, and wider swings from one star to
## the next (more steering through the field, less straight climbing).
##
## Every target is reachable from the start: a grid search over the space
## the ball's centre may cross (clear of every other hole's capture ring)
## must reach it, or plain holes in the way are taken out until it does.

const W_MM := 460
const H_MM := 960
const TARGETS := 10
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

var seed := 0
var number := 1
## Hole centres in metres (board coordinates: x right, y up, origin at the
## playfield's bottom-left). The first TARGETS entries are the targets, in order.
var holes := PackedVector2Array()
## 0 for a plain hole, k for target k.
var kinds := PackedInt32Array()
## Hole radii in metres.
var radii := PackedFloat32Array()
## Plain holes taken out by the reachability pass (tests report it).
var cleared := 0

static func make(board_seed: int, board_number: int) -> TiltBoard:
	var b := TiltBoard.new()
	b.seed = board_seed
	b.number = maxi(1, board_number)
	b._generate()
	return b

func target_pos(k: int) -> Vector2:
	return holes[clampi(k, 1, TARGETS) - 1]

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
	_make_reachable(pts, rads)
	holes.clear()
	kinds.clear()
	radii.clear()
	for i in range(pts.size()):
		holes.append(Vector2(pts[i]) * 0.001)
		kinds.append(i + 1 if i < TARGETS else 0)
		radii.append(rads[i] * 0.001)

static func _d2(a: Vector2i, b: Vector2i) -> int:
	var dx := a.x - b.x
	var dy := a.y - b.y
	return dx * dx + dy * dy

# --- Reachability -------------------------------------------------------------

func _make_reachable(pts: Array[Vector2i], rads: Array[int]) -> void:
	for _round in range(60):
		var res := reach_all(pts, rads)
		var bad: int = res.bad
		if bad < 0:
			return
		# Take out the plain hole nearest to the gap between the furthest
		# point reached and the target.
		var from: Vector2i = res.closest
		var to: Vector2i = pts[bad]
		var best := -1
		var best_d := 1 << 30
		for i in range(TARGETS, pts.size()):
			var d := _seg_d2(pts[i], from, to)
			if d < best_d:
				best_d = d
				best = i
		if best < 0:
			return
		pts.remove_at(best)
		rads.remove_at(best)
		cleared += 1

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

## One search from the start over the space clear of every hole. A target
## counts as reached when the search gets next to its own ring (from there
## the ball rolls straight in). Returns {bad: first unreached target index
## or -1, closest: Vector2i, the reached cell nearest that target (mm)}.
static func reach_all(pts: Array[Vector2i], rads: Array[int]) -> Dictionary:
	var cols := _cols()
	var rows := _rows()
	var blocked := _blocked(pts, rads, -1, -CLEAR_IN)
	var seen := _flood(blocked, cols, rows, _cell(START_MM, cols, rows))
	for k in range(mini(TARGETS, pts.size())):
		var t := pts[k]
		var near := rads[k] - CLEAR_IN + GRID * 2
		var near2 := near * near
		# Any reached cell next to the target's ring?
		var cx0 := maxi(0, (t.x - near - BALL_R_MM) / GRID)
		var cx1 := mini(cols - 1, (t.x + near - BALL_R_MM) / GRID + 1)
		var cy0 := maxi(0, (t.y - near - START_MM.y) / GRID)
		var cy1 := mini(rows - 1, (t.y + near - START_MM.y) / GRID + 1)
		var ok := false
		for cy in range(cy0, cy1 + 1):
			for cx in range(cx0, cx1 + 1):
				var c := cy * cols + cx
				if seen[c] == 1 and _d2(_mm(c, cols), t) <= near2:
					ok = true
					break
			if ok:
				break
		if ok:
			continue
		var best := START_MM
		var best_d := 1 << 30
		for c in range(cols * rows):
			if seen[c] == 0:
				continue
			var mm := _mm(c, cols)
			var d := _d2(mm, t)
			if d < best_d:
				best_d = d
				best = mm
		return {"bad": k, "closest": best}
	return {"bad": -1, "closest": Vector2i.ZERO}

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
static func _blocked(pts: Array[Vector2i], rads: Array[int], skip: int, extra: int, weight := 0) -> PackedByteArray:
	var cols := _cols()
	var rows := _rows()
	var out := PackedByteArray()
	out.resize(cols * rows)
	for i in range(pts.size()):
		if i == skip:
			continue
		var r := rads[i] + extra
		var r2 := r * r
		var p := pts[i]
		var cx0 := maxi(0, (p.x - r - BALL_R_MM) / GRID)
		var cx1 := mini(cols - 1, (p.x + r - BALL_R_MM) / GRID + 1)
		var cy0 := maxi(0, (p.y - r - START_MM.y) / GRID)
		var cy1 := mini(rows - 1, (p.y + r - START_MM.y) / GRID + 1)
		for cy in range(cy0, cy1 + 1):
			var py := START_MM.y + cy * GRID - p.y
			for cx in range(cx0, cx1 + 1):
				var px := BALL_R_MM + cx * GRID - p.x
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
