class_name PitGen
extends RefCounted
## Pitline's maze generator: a fresh board every round from a seed and a
## difficulty tier (0 easy, 1 medium, 2 hard). Plain integer grid work and
## one RandomNumberGenerator, so the same (VERSION, tier, seed) gives the
## same rows on every machine; the host still sends the rows and a hash
## (PitMazes) so a mismatch can never split a race.
##
## How a board is made:
## 1. A coarse grid of blocks (3-6 cells a side) separated by one-cell
##    walls. A layout picks the order the route visits the blocks and opens
##    the walls between them: fully (one wide space) or as a doorway (3-4
##    cells, where checkpoints go):
##      lanes    long left-right lanes, a doorway at alternate ends
##      columns  the same, up and down
##      spiral   rings in to the cup in the middle (or out from it)
##      warren   rooms joined as a random tree: dead ends to ignore
##      garden   two or three open fields split by gated fences, with
##               pillars to steer round
##    Long straight runs may get a chicane (a doorway off to one side).
## 2. Start in the first block, the cup in the last, 3-4 checkpoints in
##    doorways spread along the route.
## 3. Holes from features along the racing line: a slalom, a gate either
##    side of it, a rail along a wall, a hole on the outside of a turn (an
##    overshoot), or a scatter in open fields. Never touching a wall side
##    on, never near the start, a checkpoint or another hole.
## 4. Validate: PitMaze must accept it, and a fine grid (quarter cells) must
##    still hold a route from the start through every checkpoint to the cup
##    that keeps the ball's centre MARGIN[tier] clear of every rim. Holes
##    that break it come out again; a board that still fails, or ends up
##    with too few holes or checkpoints, is thrown away for the next try.

## Bump whenever the same (tier, seed) would give different rows: peers on
## another version race the host's rows (PitMazes.build_fresh) instead.
const VERSION := 4
const COLS := PitMaze.COLS
const ROWS := PitMaze.ROWS
const MAX_TRIES := 24

const LAYOUTS := ["lanes", "columns", "spiral", "warren", "garden", "trail"]
const LAYOUT_NAMES := {"lanes": "Run", "columns": "Switchback", "spiral": "Whirl", "warren": "Warren", "garden": "Garden", "trail": "Trail"}
## Which layouts each tier draws from (repeats weight them).
const TIER_LAYOUTS := [
	["lanes", "columns", "garden", "garden", "warren", "warren", "trail", "trail"],
	["lanes", "columns", "warren", "garden", "spiral", "trail"],
	["columns", "warren", "warren", "spiral", "spiral", "garden"],
]
const THEMES := ["maple", "birch", "cherry", "oak", "ash"]
const THEME_NAMES := {"maple": "Maple", "birch": "Birch", "cherry": "Cherry", "oak": "Oak", "ash": "Ash"}
const TIER_NAMES := ["easy", "medium", "hard"]

## Per tier: block size range, holes wanted, spacing between holes (cells,
## Chebyshev), how far beside the line features put holes (cells), the
## clear margin round every rim the route must keep (metres), checkpoints.
const BLOCK := [[5, 6], [4, 5], [3, 5]]
const HOLES := [[6, 9], [11, 14], [16, 21]]
const SPACING := [4, 3, 3]
const OFFSET := [[2.0, 2.6], [1.2, 1.8], [0.8, 1.3]]
const MARGIN := [0.006, 0.003, 0.0012]
const CPS := [[3, 3], [3, 4], [4, 4]]
## Fine route grid: nodes per cell.
const RES := 4

var tier := 0
var seed := 0
var layout := ""
var theme := ""
var rng := RandomNumberGenerator.new()
## Cells, row-major: 1 wall.
var g := PackedByteArray()
var xs: Array = []  # coarse column spans [x0, x1] (cells)
var ys: Array = []  # coarse row spans [y0, y1]
## Openings between coarse cells: key "a|b" (cell ids, a < b) -> [kind, pos, width]
## kind 1 full, 2 door.
var open := {}
## The route through coarse cells, in order (ids i + j * nx).
var route: Array[int] = []
var start := Vector2i.ZERO
var goal := Vector2i.ZERO
var cps: Array[Vector2i] = []
var holes: Array[Vector2i] = []
var bumpers: Array[Vector2i] = []
var pillars: Array[Vector2i] = []
var why := ""

## A board for (tier, seed): {rows, name, blurb, layout, theme, tier,
## tries, holes}. Tries a run of sub-seeds until one passes.
static func make(p_tier: int, p_seed: int) -> Dictionary:
	var t := clampi(p_tier, 0, 2)
	var last := ""
	for k in range(MAX_TRIES):
		var gen := PitGen.new()
		var rows := gen.build(t, p_seed, k)
		if not rows.is_empty():
			return {"rows": rows, "name": gen.display_name(), "blurb": gen.blurb(), "layout": gen.layout,
				"theme": gen.theme, "tier": t, "tries": k + 1, "holes": gen.holes.size()}
		last = gen.why
	push_warning("PitGen: tier %d seed %d failed %d tries (%s)" % [t, p_seed, MAX_TRIES, last])
	return {}

## The band each tier's boards must land in (PitGen.judge): falls per run
## of the casual keyboard model, average finish time of the casual keyboard
## and pad models (s), and whether the novice keyboard model must finish.
## Too easy only if both falls and time are under their low ends. Set from
## the classic mazes (Maple Run easy, Switchback medium, Whirlpool hard)
## and pitline_gen_test over hundreds of seeds: docs/playtest/pitline.md.
const BAND := [
	{"falls": [0.0, 1.0], "time": [0.0, 42.0], "novice": true},
	{"falls": [0.5, 2.5], "time": [28.0, 58.0], "novice": true},
	{"falls": [1.0, 4.0], "time": [40.0, 75.0], "novice": false},
]

## The band check the host runs on a fresh maze before it is raced
## (PitPicker, on a worker thread): the casual keyboard model races it
## twice, the pad and novice keyboard models once each. Gives {verdict:
## "ok" | "hard" | "easy" | "cancel", score (0 inside the band, more the
## further out), falls, time, done (share of runs finished)}. `job`: a
## PitPicker job, checked between runs so a quit does not wait for it.
static func judge(m: PitMaze, job := {}) -> Dictionary:
	if not m.problems.is_empty():
		return {"verdict": "hard", "score": 99.0, "falls": 0.0, "time": 0.0, "done": 0.0}
	var band: Dictionary = BAND[clampi(m.difficulty - 1, 0, 2)]
	var runs := [[PitHuman.casual(), 3], [PitHuman.casual(), 20], [PitHuman.pad(), 3], [PitHuman.novice(), 3]]
	var res: Array = []
	for r: Array in runs:
		if PitPicker.cancelled(job):
			return {"verdict": "cancel", "score": 99.0, "falls": 0.0, "time": 0.0, "done": 0.0}
		var one := (r[0] as PitHuman).play(m, int(r[1]), true, 100.0, job)
		if bool(one.cancelled):
			return {"verdict": "cancel", "score": 99.0, "falls": 0.0, "time": 0.0, "done": 0.0}
		res.append(one)
	var falls := (int(res[0].falls) + int(res[1].falls)) * 0.5
	var total := 0.0
	var timed := 0
	var done := 0
	for i in range(res.size()):
		var t := float(res[i].time)
		if t > 0.0:
			done += 1
			if i < 3:
				total += t
				timed += 1
	var time := total / timed if timed > 0 else 999.0
	var hard := maxf(0.0, falls - band.falls[1]) + maxf(0.0, time - band.time[1]) / 10.0 + (4.0 if done < 3 else 0.0)
	if band.novice and float(res[3].time) <= 0.0:
		hard += 2.0
	var easy := 0.0
	if falls < band.falls[0] and time < band.time[0]:
		easy = (band.falls[0] - falls) + (band.time[0] - time) / 10.0
	var verdict := "hard" if hard > 0.0 else ("easy" if easy > 0.0 else "ok")
	return {"verdict": verdict, "score": hard + easy, "falls": falls, "time": time if timed > 0 else 0.0, "done": float(done) / res.size()}

func display_name() -> String:
	return "%s %s" % [THEME_NAMES.get(theme, "Maple"), LAYOUT_NAMES.get(layout, "Run")]

func blurb() -> String:
	var b: String = {
		"lanes": "Long lanes, a doorway at each end.",
		"columns": "Up and down the columns.",
		"spiral": "Round and round to the cup.",
		"warren": "Rooms and doorways: skip the dead ends.",
		"trail": "A winding trail through every room.",
		"garden": "Open fields, gated fences, pillars.",
	}.get(layout, "")
	return ["Easy", "Medium", "Hard"][tier] + "  ·  " + b

## One attempt: the rows, or [] (why says what failed).
func build(p_tier: int, p_seed: int, attempt: int) -> PackedStringArray:
	tier = p_tier
	seed = p_seed
	# A plain integer mix (no engine hash): the same on every machine.
	# The layout follows the seed alone, not the attempt: layouts that fail
	# more tries (a Warren, a Garden) are not crowded out by the ones that
	# build first time (a Switchback).
	rng.seed = ((p_seed * 1000003 + p_tier * 7919 + VERSION * 31) & 0x7fffffffffff) + 1
	layout = TIER_LAYOUTS[tier][rng.randi_range(0, TIER_LAYOUTS[tier].size() - 1)]
	rng.seed = ((p_seed * 1000003 + p_tier * 7919 + attempt * 104729 + VERSION * 31) & 0x7fffffffffff) + 1
	theme = THEMES[posmod(p_seed, THEMES.size())]
	g.resize(COLS * ROWS)
	g.fill(0)
	match layout:
		"lanes": _lanes(false)
		"columns": _lanes(true)
		"spiral": _spiral()
		"warren": _warren()
		"garden": _garden()
		"trail": _trail()
	_render()
	if not _place_ends():
		return PackedStringArray()
	if layout == "garden":
		_pillars()
	var line := _line()
	if line.is_empty():
		why = "no line before holes"
		return PackedStringArray()
	_holes(line)
	var lo: int = HOLES[tier][0]
	if holes.size() < lo - 2:
		why = "only %d holes" % holes.size()
		return PackedStringArray()
	_bumpers(line)
	var rows := _rows()
	var m := PitMaze.parse("gen", "gen", Array(rows))
	if not m.problems.is_empty():
		why = "; ".join(m.problems)
		return PackedStringArray()
	if not _route_ok(MARGIN[tier]):
		why = "no clear route"
		return PackedStringArray()
	# Mirrored or turned half round, so the same layout comes four ways.
	return _flip(rows, rng.randi_range(0, 3))

## Rows mirrored left-right (bit 0) and/or top-bottom (bit 1).
static func _flip(rows: PackedStringArray, how: int) -> PackedStringArray:
	var out := PackedStringArray()
	for r in rows:
		if how & 1:
			var back := ""
			for i in range(r.length() - 1, -1, -1):
				back += r[i]
			out.append(back)
		else:
			out.append(r)
	if how & 2:
		out.reverse()
	return out

# --- Coarse grid --------------------------------------------------------------

## Splits `total` cells into n spans of at least `lo` with one-cell walls
## between, starting at cell 1.
func _spans(total: int, n: int) -> Array:
	var room := total - (n - 1)
	var w: Array = []
	for i in range(n):
		w.append(room / n)
	for i in range(room - (room / n) * n):
		w[rng.randi_range(0, n - 1)] += 1
	var out: Array = []
	var x := 1
	for i in range(n):
		out.append([x, x + int(w[i]) - 1])
		x += int(w[i]) + 1
	return out

## How many blocks fit `total` cells with blocks in the tier's size range.
func _count(total: int) -> int:
	var lo: int = BLOCK[tier][0]
	var hi: int = BLOCK[tier][1]
	var nmin := int(ceil(float(total + 1) / float(hi + 1)))
	var nmax := int(floor(float(total + 1) / float(lo + 1)))
	return rng.randi_range(nmin, maxi(nmin, nmax))

func _grid() -> void:
	xs = _spans(COLS - 2, _count(COLS - 2))
	ys = _spans(ROWS - 2, _count(ROWS - 2))

func _id(i: int, j: int) -> int:
	return i + j * xs.size()

func _ij(id: int) -> Vector2i:
	return Vector2i(id % xs.size(), id / xs.size())

func _key(a: int, b: int) -> String:
	return "%d|%d" % [mini(a, b), maxi(a, b)]

## Length of the wall between two neighbouring blocks.
func _seg_len(a: int, b: int) -> int:
	var pa := _ij(a)
	var pb := _ij(b)
	if pa.y == pb.y:
		return int(ys[pa.y][1]) - int(ys[pa.y][0]) + 1
	return int(xs[pa.x][1]) - int(xs[pa.x][0]) + 1

func _open_full(a: int, b: int) -> void:
	open[_key(a, b)] = [1, 0, 0]

## A doorway: at the "lo" end, the "hi" end, the middle or anywhere.
func _open_door(a: int, b: int, where := "any") -> void:
	var n := _seg_len(a, b)
	var w := mini(n, 3 if tier == 2 or n < 5 else rng.randi_range(3, 4))
	var p := 0
	match where:
		"lo": p = 0
		"hi": p = n - w
		"mid": p = (n - w) / 2
		_: p = rng.randi_range(0, n - w)
	open[_key(a, b)] = [2, p, w]

func _is_door(a: int, b: int) -> bool:
	return int(open.get(_key(a, b), [0])[0]) == 2

## Walls from the coarse grid and its openings.
func _render() -> void:
	g.fill(0)
	for r in range(ROWS):
		for c in range(COLS):
			if r == 0 or c == 0 or r == ROWS - 1 or c == COLS - 1:
				g[r * COLS + c] = 1
	var nx := xs.size()
	var ny := ys.size()
	# Vertical walls (between columns i and i+1).
	for i in range(nx - 1):
		var x := int(xs[i][1]) + 1
		for j in range(ny):
			var o: Array = open.get(_key(_id(i, j), _id(i + 1, j)), [0, 0, 0])
			var y0 := int(ys[j][0])
			for y in range(y0, int(ys[j][1]) + 1):
				var gap := int(o[0]) == 1 or (int(o[0]) == 2 and y - y0 >= int(o[1]) and y - y0 < int(o[1]) + int(o[2]))
				g[y * COLS + x] = 0 if gap else 1
	# Horizontal walls (between rows j and j+1).
	for j in range(ny - 1):
		var y := int(ys[j][1]) + 1
		for i in range(nx):
			var o: Array = open.get(_key(_id(i, j), _id(i, j + 1)), [0, 0, 0])
			var x0 := int(xs[i][0])
			for x in range(x0, int(xs[i][1]) + 1):
				var gap := int(o[0]) == 1 or (int(o[0]) == 2 and x - x0 >= int(o[1]) and x - x0 < int(o[1]) + int(o[2]))
				g[y * COLS + x] = 0 if gap else 1
	# Joints: wall unless all four walls meeting there are fully open.
	for i in range(nx - 1):
		for j in range(ny - 1):
			var x := int(xs[i][1]) + 1
			var y := int(ys[j][1]) + 1
			var a := _id(i, j)
			var b := _id(i + 1, j)
			var c := _id(i, j + 1)
			var d := _id(i + 1, j + 1)
			var all_open := true
			for pr: Array in [[a, b], [c, d], [a, c], [b, d]]:
				if int(open.get(_key(pr[0], pr[1]), [0])[0]) != 1:
					all_open = false
			g[y * COLS + x] = 0 if all_open else 1
	_trim_stubs()

## One-cell nubs sticking out of a wall (or the rim), and lone wall cells,
## read as mistakes: take them out. A wall end that continues straight is
## kept, so only pieces one cell long go.
func _trim_stubs() -> void:
	var gone: Array[int] = []
	for r in range(1, ROWS - 1):
		for c in range(1, COLS - 1):
			if g[r * COLS + c] != 1:
				continue
			var nbs: Array[Vector2i] = []
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if _wall(c + d.x, r + d.y):
					nbs.append(d)
			if nbs.is_empty():
				gone.append(r * COLS + c)
			elif nbs.size() == 1:
				var on := Vector2i(c, r) + nbs[0] * 2
				var inside := on.x >= 0 and on.y >= 0 and on.x < COLS and on.y < ROWS
				if not (inside and _wall(on.x, on.y)):
					gone.append(r * COLS + c)
	for i in gone:
		g[i] = 0

func _wall(c: int, r: int) -> bool:
	if c < 0 or r < 0 or c >= COLS or r >= ROWS:
		return true
	return g[r * COLS + c] == 1

# --- Layouts ------------------------------------------------------------------

## Boustrophedon lanes (or columns): open along each lane, a doorway at
## alternating ends; long lanes may get a chicane.
func _lanes(vertical: bool) -> void:
	_grid()
	var nx := xs.size()
	var ny := ys.size()
	var lanes := nx if vertical else ny
	var along := ny if vertical else nx
	var flip := rng.randf() < 0.5
	for l in range(lanes):
		var fwd := (l % 2 == 0) != flip
		for k in range(along):
			var s := k if fwd else along - 1 - k
			route.append(_id(l, s) if vertical else _id(s, l))
	for n in range(route.size() - 1):
		var a := route[n]
		var b := route[n + 1]
		var pa := _ij(a)
		var pb := _ij(b)
		var across := (pa.x != pb.x) if vertical else (pa.y != pb.y)
		if across:
			# The turn into the next lane: a doorway hugging the far end.
			_open_door(a, b, "hi" if (pa.y if vertical else pa.x) > 0 else "lo")
		elif along > 2 and rng.randf() < [0.15, 0.3, 0.4][tier]:
			_open_door(a, b, "lo" if rng.randf() < 0.5 else "hi")
		else:
			_open_full(a, b)

## A trail that winds through every block once (a random path over the
## grid, from a corner): a new shape every seed, unlike the lanes and
## columns, which are one shape mirrored. Paths that are just lanes or
## columns again (few turns) are passed over.
func _trail() -> void:
	_grid()
	var nx := xs.size()
	var ny := ys.size()
	var corners: Array[int] = [_id(0, 0), _id(nx - 1, 0), _id(0, ny - 1), _id(nx - 1, ny - 1)]
	var best: Array[int] = []
	var best_turns := -1
	for attempt in range(12):
		var path: Array[int] = [corners[rng.randi_range(0, 3)]]
		if not _walk(path, nx * ny):
			continue
		var turns := 0
		var straight := 0
		var run := 0
		for n in range(1, path.size() - 1):
			if _turns(path[n - 1], path[n], path[n + 1]):
				turns += 1
				run = 0
			else:
				run += 1
				straight = maxi(straight, run)
		# Lanes have long straights and turns in pairs: want more bends.
		var score := turns - straight
		if score > best_turns:
			best_turns = score
			best = path
		if turns >= nx * ny / 2 and straight <= 1:
			break
	if best.is_empty():
		_lanes(rng.randf() < 0.5)
		return
	route = best
	for n in range(route.size() - 1):
		var turn := n > 0 and _turns(route[n - 1], route[n], route[n + 1])
		if turn and rng.randf() < [0.6, 0.6, 0.7][tier]:
			_open_door(route[n], route[n + 1], "any")
		else:
			_open_full(route[n], route[n + 1])

## Extends `path` to visit all `want` blocks once (random depth-first, with
## backtracking); true when it did. Small grids only (a few hundred steps).
func _walk(path: Array[int], want: int, budget := [400]) -> bool:
	if path.size() == want:
		return true
	budget[0] -= 1
	if budget[0] <= 0:
		return false
	var at := _ij(path.back())
	var nb: Array[int] = []
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var p := at + d
		if p.x >= 0 and p.y >= 0 and p.x < xs.size() and p.y < ys.size() and not path.has(_id(p.x, p.y)):
			nb.append(_id(p.x, p.y))
	# Shuffle with the generator's own rng (same on every machine).
	for i in range(nb.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := nb[i]
		nb[i] = nb[j]
		nb[j] = t
	for b in nb:
		path.append(b)
		if _walk(path, want, budget):
			return true
		path.pop_back()
	return false

## A spiral over the blocks, from a corner in to the middle (or out).
func _spiral() -> void:
	_grid()
	var nx := xs.size()
	var ny := ys.size()
	var order: Array[int] = []
	var x0 := 0
	var y0 := 0
	var x1 := nx - 1
	var y1 := ny - 1
	while x0 <= x1 and y0 <= y1:
		for i in range(x0, x1 + 1):
			order.append(_id(i, y0))
		for j in range(y0 + 1, y1 + 1):
			order.append(_id(x1, j))
		if y1 > y0:
			for i in range(x1 - 1, x0 - 1, -1):
				order.append(_id(i, y1))
		if x1 > x0:
			for j in range(y1 - 1, y0, -1):
				order.append(_id(x0, j))
		x0 += 1
		y0 += 1
		x1 -= 1
		y1 -= 1
	if rng.randf() < 0.3:
		order.reverse()
	route = order
	for n in range(route.size() - 1):
		var turn := n > 0 and n < route.size() - 1 and _turns(route[n - 1], route[n], route[n + 1])
		if not turn and rng.randf() < [0.2, 0.3, 0.35][tier]:
			_open_door(route[n], route[n + 1], "any")
		else:
			_open_full(route[n], route[n + 1])

func _turns(a: int, b: int, c: int) -> bool:
	var d1 := _ij(b) - _ij(a)
	var d2 := _ij(c) - _ij(b)
	return d1 != d2

## Rooms joined as a random tree (doorways), from one corner; the cup in
## the room furthest along the tree.
func _warren() -> void:
	_grid()
	var nx := xs.size()
	var ny := ys.size()
	var corner: int = [_id(0, 0), _id(nx - 1, 0), _id(0, ny - 1), _id(nx - 1, ny - 1)][rng.randi_range(0, 3)]
	var parent := {corner: -1}
	var depth := {corner: 0}
	var stack: Array[int] = [corner]
	while not stack.is_empty():
		var cur: int = stack.back()
		var nb: Array[int] = []
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var p := _ij(cur) + d
			if p.x >= 0 and p.y >= 0 and p.x < nx and p.y < ny and not parent.has(_id(p.x, p.y)):
				nb.append(_id(p.x, p.y))
		if nb.is_empty():
			stack.pop_back()
			continue
		var nxt: int = nb[rng.randi_range(0, nb.size() - 1)]
		parent[nxt] = cur
		depth[nxt] = int(depth[cur]) + 1
		_open_door(cur, nxt, "any")
		stack.append(nxt)
	var far: int = corner
	for id: int in depth:
		if int(depth[id]) > int(depth[far]):
			far = id
	var back: Array[int] = []
	var k: int = far
	while k != -1:
		back.append(k)
		k = int(parent[k])
	back.reverse()
	route = back

## Two or three fields (bands of blocks), open inside, split by fences with
## one gate each; the route crosses them end to end.
func _garden() -> void:
	_grid()
	var nx := xs.size()
	var ny := ys.size()
	var vertical := false
	var bands := mini(4, nx)
	# Band edges along the split axis.
	var along := ny if vertical else nx
	var cuts: Array[int] = []
	for b in range(1, bands):
		cuts.append(int(round(float(along) * b / bands)))
	var band_of := func(k: int) -> int:
		var b := 0
		for c in cuts:
			if k >= c:
				b += 1
		return b
	for i in range(nx):
		for j in range(ny):
			var a := _id(i, j)
			if i + 1 < nx:
				var same: bool = vertical or band_of.call(i) == band_of.call(i + 1)
				if same:
					_open_full(a, _id(i + 1, j))
			if j + 1 < ny:
				var same2: bool = (not vertical) or band_of.call(j) == band_of.call(j + 1)
				if same2:
					_open_full(a, _id(i, j + 1))
	# One gate per fence, alternating sides so the route sweeps across.
	var other := nx if vertical else ny
	var side := rng.randi_range(0, 1)
	route.clear()
	var first := _id(0, 0) if side == 0 else (_id(0, ny - 1) if not vertical else _id(nx - 1, 0))
	route.append(first)
	for c in cuts:
		var lane := (other - 1) if side == 0 else 0
		side = 1 - side
		var a := _id(c - 1, lane) if not vertical else _id(lane, c - 1)
		var b := _id(c, lane) if not vertical else _id(lane, c)
		_open_door(a, b, "mid")
		route.append(a)
		route.append(b)
	var lane2 := (other - 1) if side == 0 else 0
	route.append(_id(along - 1, lane2) if not vertical else _id(lane2, along - 1))

# --- Start, cup, checkpoints --------------------------------------------------

func _block_centre(id: int) -> Vector2i:
	var p := _ij(id)
	return Vector2i((int(xs[p.x][0]) + int(xs[p.x][1])) / 2, (int(ys[p.y][0]) + int(ys[p.y][1])) / 2)

## The doorway cell between two blocks (its middle), or (-1, -1).
func _door_cell(a: int, b: int) -> Vector2i:
	var o: Array = open.get(_key(a, b), [0])
	if int(o[0]) != 2:
		return Vector2i(-1, -1)
	var pa := _ij(a)
	var pb := _ij(b)
	var mid := int(o[1]) + int(o[2]) / 2
	if pa.y == pb.y:
		return Vector2i(int(xs[mini(pa.x, pb.x)][1]) + 1, int(ys[pa.y][0]) + mid)
	return Vector2i(int(xs[pa.x][0]) + mid, int(ys[mini(pa.y, pb.y)][1]) + 1)

func _place_ends() -> bool:
	if route.size() < 2:
		why = "route too short"
		return false
	start = _end_cell(route[0], route[1])
	goal = _end_cell(route[route.size() - 1], route[route.size() - 2])
	# Doorways along the route, in order.
	# (not right by the start: the first checkpoint should take some rolling)
	var doors: Array[Vector2i] = []
	for n in range(route.size() - 1):
		var d := _door_cell(route[n], route[n + 1])
		if d.x >= 0 and Vector2(d - start).length() >= 6.0:
			doors.append(d)
	var lo: int = CPS[tier][0]
	var hi: int = CPS[tier][1]
	var want := rng.randi_range(lo, hi)
	# A garden has a gate per fence: three on any tier.
	if layout == "garden":
		lo = mini(lo, 3)
		want = mini(want, maxi(lo, doors.size()))
	if doors.size() < lo:
		why = "only %d doorways" % doors.size()
		return false
	want = mini(want, doors.size())
	cps.clear()
	for k in range(want):
		# Spread along the doorways, the last well before the cup.
		var idx := int(floor((k + 0.5) * doors.size() / float(want)))
		cps.append(doors[clampi(idx, 0, doors.size() - 1)])
	for k in range(cps.size() - 1):
		if cps[k] == cps[k + 1]:
			why = "checkpoints doubled"
			return false
	return true

## The cell of a block furthest from where the route leaves (or enters) it.
func _end_cell(id: int, toward: int) -> Vector2i:
	var p := _ij(id)
	var q := _ij(toward)
	var c := _block_centre(id)
	var x := c.x
	var y := c.y
	if q.x > p.x:
		x = int(xs[p.x][0]) + 1
	elif q.x < p.x:
		x = int(xs[p.x][1]) - 1
	if q.y > p.y:
		y = int(ys[p.y][0]) + 1
	elif q.y < p.y:
		y = int(ys[p.y][1]) - 1
	return Vector2i(clampi(x, int(xs[p.x][0]) + 1, int(xs[p.x][1]) - 1), clampi(y, int(ys[p.y][0]) + 1, int(ys[p.y][1]) - 1))

## Garden fields get a few single-cell pillars to steer round.
func _pillars() -> void:
	var want := rng.randi_range(4, 7 + tier * 2)
	for t in range(want * 6):
		if pillars.size() >= want:
			break
		var c := Vector2i(rng.randi_range(2, COLS - 3), rng.randi_range(2, ROWS - 3))
		var ok := true
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if _wall(c.x + dx, c.y + dy):
					ok = false
		if not ok or _near_marks(c, 3.0):
			continue
		g[c.y * COLS + c.x] = 1
		pillars.append(c)

func _near_marks(c: Vector2i, cells: float) -> bool:
	if Vector2(c - start).length() < cells or Vector2(c - goal).length() < cells:
		return true
	for p in cps:
		if Vector2(c - p).length() < cells:
			return true
	return false

# --- Holes ----------------------------------------------------------------------

func _rows(with_holes := true) -> PackedStringArray:
	var out := PackedStringArray()
	for r in range(ROWS):
		var line := ""
		for c in range(COLS):
			var ch := "#" if g[r * COLS + c] == 1 else "."
			line += ch
		out.append(line)
	var put := func(p: Vector2i, ch: String) -> void:
		var s: String = out[p.y]
		out[p.y] = s.substr(0, p.x) + ch + s.substr(p.x + 1)
	if with_holes:
		for h in holes:
			put.call(h, "o")
		for b in bumpers:
			put.call(b, "b")
	for k in range(cps.size()):
		put.call(cps[k], str(k + 1))
	put.call(start, "S")
	put.call(goal, "G")
	return out

## The racing line through the walls alone (cells, as floats), or [].
func _line() -> PackedVector2Array:
	var m := PitMaze.parse("gen", "gen", Array(_rows(false)))
	if not m.problems.is_empty():
		why = "walls: " + "; ".join(m.problems)
		return PackedVector2Array()
	var out := PackedVector2Array()
	for p in m.path:
		out.append(Vector2((p.x + PitMaze.W * 0.5) / PitMaze.CELL, (p.y + PitMaze.H * 0.5) / PitMaze.CELL))
	return out

## Whether a hole may go in cell c.
func _hole_ok(c: Vector2i) -> bool:
	if c.x < 1 or c.y < 1 or c.x >= COLS - 1 or c.y >= ROWS - 1 or _wall(c.x, c.y):
		return false
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _wall(c.x + d.x, c.y + d.y):
			return false
	if _near_marks(c, 2.6 if tier > 0 else 3.6):
		return false
	var sp: int = SPACING[tier]
	for h in holes:
		if maxi(absi(h.x - c.x), absi(h.y - c.y)) < sp:
			return false
	return true

func _try_hole(p: Vector2) -> bool:
	var c := Vector2i(floori(p.x), floori(p.y))
	if not _hole_ok(c):
		return false
	holes.append(c)
	return true

func _holes(line: PackedVector2Array) -> void:
	var lo: int = HOLES[tier][0]
	var hi: int = HOLES[tier][1]
	var want := rng.randi_range(lo, hi)
	var off_lo: float = OFFSET[tier][0]
	var off_hi: float = OFFSET[tier][1]
	# Arc length along the line (cells).
	var s := PackedFloat32Array()
	s.resize(line.size())
	for i in range(1, line.size()):
		s[i] = s[i - 1] + line[i].distance_to(line[i - 1])
	var total := s[s.size() - 1]
	var at := func(d: float) -> int:
		var i := 0
		while i < s.size() - 1 and s[i] < d:
			i += 1
		return i
	var normal := func(i: int) -> Vector2:
		var a := line[maxi(0, i - 2)]
		var b := line[mini(line.size() - 1, i + 2)]
		var t := (b - a).normalized()
		return Vector2(-t.y, t.x)
	# Overshoot holes on the outside of turns (not on easy boards).
	if tier > 0:
		for i in range(3, line.size() - 3):
			if holes.size() >= want / 3 + tier:
				break
			var d1 := (line[i] - line[i - 3]).normalized()
			var d2 := (line[i + 3] - line[i]).normalized()
			if d1.angle_to(d2) > 1.0 or d1.angle_to(d2) < -1.0:
				var outer := (d1 - d2).normalized()
				if rng.randf() < 0.5:
					_try_hole(line[i] + outer * rng.randf_range(off_lo + 0.3, off_hi + 0.6) + Vector2(0.5, 0.5) * 0.0)
	# Features along the line until enough holes.
	var d := rng.randf_range(4.0, 7.0)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var guard := 0
	while holes.size() < want and guard < 200:
		guard += 1
		if d >= total - 3.0:
			d = rng.randf_range(3.0, 6.0)
		var i: int = at.call(d)
		var n: Vector2 = normal.call(i)
		var kind := rng.randi_range(0, 3)
		var off := rng.randf_range(off_lo, off_hi)
		match kind:
			0:  # slalom: one side, then the other
				_try_hole(line[i] + n * off * side)
				side = -side
				d += rng.randf_range(3.0, 5.0)
			1:  # gate: both sides at once
				_try_hole(line[i] + n * off)
				_try_hole(line[i] - n * (off + rng.randf_range(0.0, 0.6)))
				d += rng.randf_range(4.0, 6.0)
			2:  # rail: a few on the same side
				for k in range(2 + tier):
					var j: int = at.call(d + k * float(SPACING[tier]))
					_try_hole(line[j] + (normal.call(j) as Vector2) * off * side)
				d += float(SPACING[tier]) * (2 + tier) + 2.0
				side = -side
			3:  # scatter near the line
				_try_hole(line[i] + n * off * side * rng.randf_range(1.0, 2.2) + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)))
				d += rng.randf_range(2.0, 4.0)
	# Gardens: a scatter in the open fields as well.
	if layout == "garden":
		for t in range(40):
			if holes.size() >= want + 2:
				break
			_try_hole(Vector2(rng.randf_range(2, COLS - 2), rng.randf_range(2, ROWS - 2)))
	# Keep only what leaves a clear route (drop the newest first).
	while not holes.is_empty() and not _route_ok(MARGIN[tier]):
		holes.pop_back()

## Places 2-3 brass bumper pegs on open cells beside the racing line (never
## blocking the route, walls, holes, start, goal or checkpoints).
func _bumpers(line: PackedVector2Array) -> void:
	bumpers.clear()
	var want := 2 + mini(1, tier)
	var cands: Array[Vector2i] = []
	for r in range(2, ROWS - 2):
		for c in range(2, COLS - 2):
			if _wall(c, r):
				continue
			var p := Vector2i(c, r)
			if p.distance_to(start) < 3.0 or p.distance_to(goal) < 3.0:
				continue
			var ok := true
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if _wall(c + d.x, r + d.y):
					ok = false
					break
			if not ok:
				continue
			for cp in cps:
				if p.distance_to(cp) < 3.0:
					ok = false
					break
			if not ok:
				continue
			for h in holes:
				if p.distance_to(h) < 2.6:
					ok = false
					break
			if not ok:
				continue
			var fp := Vector2(c + 0.5, r + 0.5)
			var min_line := 99.0
			for lp in line:
				min_line = minf(min_line, fp.distance_to(lp))
			if min_line >= 1.6 and min_line <= 3.8:
				cands.append(p)
	for _i in range(want):
		if cands.is_empty():
			break
		var idx := rng.randi_range(0, cands.size() - 1)
		var pick := cands[idx]
		cands.remove_at(idx)
		var far := true
		for b in bumpers:
			if pick.distance_to(b) < 4.5:
				far = false
				break
		if far:
			bumpers.append(pick)

# --- Route check ------------------------------------------------------------------

var _wall_free := PackedByteArray()

## Fine nodes where the ball's centre clears every wall.
func _wall_mask() -> PackedByteArray:
	var w := COLS * RES
	var h := ROWS * RES
	var step := PitMaze.CELL / RES
	var free := PackedByteArray()
	free.resize(w * h)
	for ny in range(h):
		for nx in range(w):
			var px := (nx + 0.5) * step
			var py := (ny + 0.5) * step
			var c := Vector2i(int(px / PitMaze.CELL), int(py / PitMaze.CELL))
			var ok := not _wall(c.x, c.y)
			if ok:
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if not _wall(c.x + dx, c.y + dy):
							continue
						var lo := Vector2((c.x + dx) * PitMaze.CELL, (c.y + dy) * PitMaze.CELL)
						var q := Vector2(px, py).clamp(lo, lo + Vector2(PitMaze.CELL, PitMaze.CELL))
						if q.distance_to(Vector2(px, py)) < PitSim.BALL_R - 0.0002:
							ok = false
			free[ny * w + nx] = 1 if ok else 0
	return free

## A route from the start through every checkpoint to the cup on a fine
## grid, the ball's centre clear of walls and MARGIN clear of every rim.
func _route_ok(margin: float) -> bool:
	var w := COLS * RES
	var h := ROWS * RES
	var step := PitMaze.CELL / RES
	if _wall_free.is_empty():
		_wall_free = _wall_mask()
	var free := _wall_free.duplicate()
	var r_hole := PitMaze.HOLE_R + margin
	var reach := int(ceil(r_hole / step)) + 1
	for hc in holes:
		var hp := (Vector2(hc) + Vector2(0.5, 0.5)) * PitMaze.CELL
		var cx := int(hp.x / step)
		var cy := int(hp.y / step)
		for ny in range(maxi(0, cy - reach), mini(h, cy + reach + 1)):
			for nx in range(maxi(0, cx - reach), mini(w, cx + reach + 1)):
				if hp.distance_to(Vector2((nx + 0.5) * step, (ny + 0.5) * step)) < r_hole:
					free[ny * w + nx] = 0
	var node := func(cell: Vector2i) -> int:
		return (cell.y * RES + RES / 2) * w + cell.x * RES + RES / 2
	var seen := PackedByteArray()
	seen.resize(w * h)
	var from: int = node.call(start)
	if free[from] == 0:
		return false
	var queue := PackedInt32Array([from])
	seen[from] = 1
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cx := cur % w
		var cy := cur / w
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var x2 := cx + dx
				var y2 := cy + dy
				if x2 < 0 or y2 < 0 or x2 >= w or y2 >= h:
					continue
				var k := y2 * w + x2
				if seen[k] == 0 and free[k] == 1:
					seen[k] = 1
					queue.append(k)
	if seen[node.call(goal)] == 0:
		return false
	for p in cps:
		if seen[node.call(p)] == 0:
			return false
	return true
