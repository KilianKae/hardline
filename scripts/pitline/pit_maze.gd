class_name PitMaze
extends RefCounted
## One Pitline board, parsed from a text grid (PitMazes): walls, holes,
## numbered checkpoints, the start and the goal cup, plus the racing path
## through them (bots steer along it, progress bars measure along it).
##
## The board is COLS x ROWS cells of CELL metres; board coordinates are
## metres from its centre: x to the right, z toward the player (rows go
## down the text). Grid characters:
##   #  wall (one cell, 12.5 mm square, WALL_H tall)
##   .  floor        o  hole        S  start        G  goal cup
##   1-9  checkpoints, in order (every number up to the highest once), in a
##        doorway or on a narrow corridor's middle line
## Holes and the goal sit in the middle of their cell and may not touch a
## wall side-on (a hole is wider than a cell); checkpoints keep clear of
## holes, because a fallen ball is put back on its last checkpoint.

const COLS := 28
const ROWS := 22
const CELL := 0.0125
const W := COLS * CELL
const H := ROWS * CELL
const WALL_H := 0.012
## Hole radius: a 16 mm hole under a 12.7 mm ball.
const HOLE_R := 0.008
## Brass bumper peg radius: 9.2 mm peg in an open cell.
const BUMPER_R := 0.0046
## A checkpoint counts once the ball's centre is this close to its middle.
## Checkpoints sit in doorways (at most four cells wide) or on the middle
## line of three-cell corridors, so a ball going through always counts.
const CP_R := 0.025

var id := ""
var name := ""
var blurb := ""
var difficulty := 1
## Fresh (generated) mazes: their rows, wood theme (PitBoardView), and for
## every maze the geometry hash (PitMazes.geo_hash).
var fresh := false
var rows := PackedStringArray()
var theme := "maple"
## A fresh maze's PitGen layout ("lanes", "columns"…; "" for a classic).
var layout := ""
var geo := 0
## Cells, row-major: 1 wall, 0 open.
var walls := PackedByteArray()
## Hole centres (board metres), and per cell the hole index there (-1 none).
var holes := PackedVector2Array()
var hole_cell := PackedInt32Array()
var bumpers := PackedVector2Array()
var checkpoints := PackedVector2Array()
var start := Vector2.ZERO
var goal := Vector2.ZERO
## The racing line: start, through every checkpoint, to the goal.
var path := PackedVector2Array()
## Arc length at each path point, and at each checkpoint (then the goal).
var path_s := PackedFloat32Array()
var cp_s := PackedFloat32Array()
var length := 0.0
## Per path point: the speed a careful ball may carry there (bots).
var path_care := PackedFloat32Array()
var problems: Array[String] = []

static func parse(p_id: String, p_name: String, rows: Array, p_blurb := "", p_difficulty := 1) -> PitMaze:
	var m := PitMaze.new()
	m.id = p_id
	m.name = p_name
	m.blurb = p_blurb
	m.difficulty = p_difficulty
	m._parse(rows)
	if m.problems.is_empty():
		m._build_path()
	return m

static func cell_center(row: int, col: int) -> Vector2:
	return Vector2((col + 0.5) * CELL - W * 0.5, (row + 0.5) * CELL - H * 0.5)

static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x + W * 0.5) / CELL), floori((p.y + H * 0.5) / CELL))

func is_wall(col: int, row: int) -> bool:
	if col < 0 or row < 0 or col >= COLS or row >= ROWS:
		return true
	return walls[row * COLS + col] == 1

func hole_at(col: int, row: int) -> int:
	if col < 0 or row < 0 or col >= COLS or row >= ROWS:
		return -1
	return hole_cell[row * COLS + col]

## The goal cup counts as the last hole (index holes.size() - 1).
func goal_hole() -> int:
	return holes.size() - 1

func _parse(rows: Array) -> void:
	walls.resize(COLS * ROWS)
	hole_cell.resize(COLS * ROWS)
	hole_cell.fill(-1)
	if rows.size() != ROWS:
		problems.append("%d rows, want %d" % [rows.size(), ROWS])
		return
	var cps := {}
	var starts := 0
	var goals := 0
	var goal_cell := Vector2i(-1, -1)
	for r in range(ROWS):
		var line: String = rows[r]
		if line.length() != COLS:
			problems.append("row %d is %d wide, want %d" % [r, line.length(), COLS])
			return
		for c in range(COLS):
			var ch := line[c]
			var at := cell_center(r, c)
			walls[r * COLS + c] = 1 if ch == "#" else 0
			if (r == 0 or c == 0 or r == ROWS - 1 or c == COLS - 1) and ch != "#":
				problems.append("border open at row %d col %d" % [r, c])
			match ch:
				"#", ".":
					pass
				"o":
					hole_cell[r * COLS + c] = holes.size()
					holes.append(at)
				"b":
					bumpers.append(at)
				"S":
					start = at
					starts += 1
				"G":
					goal = at
					goal_cell = Vector2i(c, r)
					goals += 1
				_:
					if ch >= "1" and ch <= "9":
						var n := ch.to_int()
						if cps.has(n):
							problems.append("checkpoint %d twice" % n)
						cps[n] = at
					else:
						problems.append("unknown '%s' at row %d col %d" % [ch, r, c])
	if starts != 1 or goals != 1:
		problems.append("%d starts and %d goals, want one each" % [starts, goals])
		return
	hole_cell[goal_cell.y * COLS + goal_cell.x] = holes.size()
	holes.append(goal)
	for n in range(1, cps.size() + 1):
		if not cps.has(n):
			problems.append("checkpoint %d missing" % n)
			return
		checkpoints.append(cps[n])
	# Holes wider than their cell may not cut into a wall's side.
	for i in range(holes.size()):
		var hc := cell_of(holes[i])
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if is_wall(hc.x + d.x, hc.y + d.y):
				problems.append("hole at row %d col %d touches a wall" % [hc.y, hc.x])
				break
	for i in range(checkpoints.size()):
		for h in range(holes.size() - 1):
			if checkpoints[i].distance_to(holes[h]) < 2.0 * CELL:
				problems.append("checkpoint %d too close to a hole" % (i + 1))

## Distance from a point to the nearest hole centre (the goal excluded).
func hole_clearance(p: Vector2) -> float:
	var best := 1.0
	for i in range(holes.size() - 1):
		best = minf(best, p.distance_to(holes[i]))
	return best

# --- Racing line ------------------------------------------------------------

## Grid path leg by leg (Dijkstra, 8-connected, no corner cutting) with a
## cost for passing close to holes and walls, then lightly smoothed.
func _build_path() -> void:
	var stops: Array[Vector2] = [start]
	for c in checkpoints:
		stops.append(c)
	stops.append(goal)
	var cost := _cell_costs()
	var cells: Array[Vector2i] = []
	for i in range(stops.size() - 1):
		var leg := _route(cell_of(stops[i]), cell_of(stops[i + 1]), cost)
		if leg.is_empty():
			problems.append("no way from %s to %s" % [_stop_name(i), _stop_name(i + 1)])
			return
		if not cells.is_empty():
			leg.remove_at(0)
		cells.append_array(leg)
	var pts := PackedVector2Array()
	for c in cells:
		pts.append(cell_center(c.y, c.x))
	# Smooth, keeping each point clear of holes and walls.
	for _pass in range(3):
		var out := pts.duplicate()
		for i in range(1, pts.size() - 1):
			var q := (pts[i - 1] + pts[i] * 2.0 + pts[i + 1]) * 0.25
			if hole_clearance(q) >= hole_clearance(pts[i]) - 0.0005 or hole_clearance(q) > 0.016:
				if _wall_clear(q, 0.0062):
					out[i] = q
		pts = out
	path = pts
	path_s.resize(pts.size())
	path_care.resize(pts.size())
	var s := 0.0
	for i in range(pts.size()):
		if i > 0:
			s += pts[i].distance_to(pts[i - 1])
		path_s[i] = s
	length = s
	# Checkpoint arc positions: the path point at each checkpoint cell.
	var k := 0
	for i in range(pts.size()):
		if k < checkpoints.size() and cells[i] == cell_of(checkpoints[k]):
			cp_s.append(path_s[i])
			k += 1
	while cp_s.size() < checkpoints.size():
		cp_s.append(length)
	cp_s.append(length)
	# Care: slow near holes and before sharp bends.
	for i in range(pts.size()):
		var clear := hole_clearance(pts[i])
		var care := 1.0
		if clear < 0.03:
			care = lerpf(0.35, 1.0, clampf((clear - 0.009) / 0.021, 0.0, 1.0))
		var a := pts[maxi(0, i - 2)]
		var b := pts[i]
		var c := pts[mini(pts.size() - 1, i + 2)]
		if a != b and b != c:
			var turn := absf((b - a).angle_to(c - b))
			care = minf(care, lerpf(1.0, 0.45, clampf(turn / 1.6, 0.0, 1.0)))
		path_care[i] = care
	# Looking ahead: a slow spot slows the approach too.
	for _pass in range(2):
		for i in range(pts.size() - 2, -1, -1):
			path_care[i] = minf(path_care[i], path_care[i + 1] + 0.12)

func _stop_name(i: int) -> String:
	if i == 0:
		return "start"
	if i > checkpoints.size():
		return "goal"
	return "checkpoint %d" % i

func _wall_clear(p: Vector2, r: float) -> bool:
	var c := cell_of(p)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not is_wall(c.x + dx, c.y + dy):
				continue
			var lo := Vector2((c.x + dx) * CELL - W * 0.5, (c.y + dy) * CELL - H * 0.5)
			var q := p.clamp(lo, lo + Vector2(CELL, CELL))
			if q.distance_to(p) < r:
				return false
	return true

func _cell_costs() -> PackedFloat32Array:
	var cost := PackedFloat32Array()
	cost.resize(COLS * ROWS)
	for r in range(ROWS):
		for c in range(COLS):
			var i := r * COLS + c
			if walls[i] == 1:
				cost[i] = -1.0
				continue
			var p := cell_center(r, c)
			var hc := hole_clearance(p)
			if hc < HOLE_R:
				cost[i] = -1.0
				continue
			var k := 1.0
			if hc < 0.019:
				k += 6.0
			elif hc < 0.026:
				k += 1.5
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if is_wall(c + d.x, r + d.y):
					k += 0.6
			for bp in bumpers:
				if p.distance_to(bp) < CELL * 1.1:
					k += 12.0
			cost[i] = k
	# The goal cup is the destination, not a hole to avoid.
	var g := cell_of(goal)
	cost[g.y * COLS + g.x] = 1.0
	return cost

func _route(from: Vector2i, to: Vector2i, cost: PackedFloat32Array) -> Array[Vector2i]:
	var n := COLS * ROWS
	var dist := PackedFloat64Array()
	dist.resize(n)
	dist.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var start_i := from.y * COLS + from.x
	var goal_i := to.y * COLS + to.x
	dist[start_i] = 0.0
	# A small binary heap of [dist, cell].
	var heap: Array = [[0.0, start_i]]
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var d: float = top[0]
		var i: int = top[1]
		if d > dist[i]:
			continue
		if i == goal_i:
			break
		var cx := i % COLS
		var cy := i / COLS
		for dir in dirs:
			var nx := cx + dir.x
			var ny := cy + dir.y
			if nx < 0 or ny < 0 or nx >= COLS or ny >= ROWS:
				continue
			var j := ny * COLS + nx
			if cost[j] < 0.0:
				continue
			var step := 1.0
			if dir.x != 0 and dir.y != 0:
				if cost[cy * COLS + nx] < 0.0 or cost[ny * COLS + cx] < 0.0:
					continue
				step = 1.4142
			var nd := d + step * (cost[i] + cost[j]) * 0.5
			if nd < dist[j]:
				dist[j] = nd
				prev[j] = i
				_heap_push(heap, [nd, j])
	var out: Array[Vector2i] = []
	if dist[goal_i] == INF:
		return out
	var k := goal_i
	while k != -1:
		out.append(Vector2i(k % COLS, k / COLS))
		k = prev[k]
	out.reverse()
	return out

static func _heap_push(h: Array, item: Array) -> void:
	h.append(item)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if float(h[p][0]) <= float(item[0]):
			break
		h[i] = h[p]
		i = p
	h[i] = item

static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if h.is_empty():
		return top
	var i := 0
	var n := h.size()
	while true:
		var l := i * 2 + 1
		if l >= n:
			break
		var c := l
		if l + 1 < n and float(h[l + 1][0]) < float(h[l][0]):
			c = l + 1
		if float(h[c][0]) >= float(last[0]):
			break
		h[i] = h[c]
		i = c
	h[i] = last
	return top

## Arc length of the path point nearest `p`, searching around index `hint`
## (returns [s, index]). Progress bars and bots use it.
func project(p: Vector2, hint: int, back := 6, ahead := 14) -> Array:
	var best := INF
	var best_s := 0.0
	var best_i := hint
	var lo := maxi(0, hint - back)
	var hi := mini(path.size() - 2, hint + ahead)
	for i in range(lo, hi + 1):
		var a := path[i]
		var b := path[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var q := a + ab * t
		var d := q.distance_squared_to(p)
		if d < best:
			best = d
			best_s = path_s[i] + (path_s[i + 1] - path_s[i]) * t
			best_i = i
	return [best_s, best_i]

## The path point `s` metres along the line.
func point_at(s: float, hint := 0) -> Vector2:
	s = clampf(s, 0.0, length)
	var i := clampi(hint, 0, path.size() - 2)
	while i > 0 and path_s[i] > s:
		i -= 1
	while i < path.size() - 2 and path_s[i + 1] < s:
		i += 1
	var seg := path_s[i + 1] - path_s[i]
	var t := 0.0 if seg <= 0.0 else (s - path_s[i]) / seg
	return path[i].lerp(path[i + 1], clampf(t, 0.0, 1.0))

func care_at(s: float, hint := 0) -> float:
	var i := clampi(hint, 0, path.size() - 1)
	while i > 0 and path_s[i] > s:
		i -= 1
	while i < path.size() - 1 and path_s[i] < s:
		i += 1
	return path_care[i]

func describe() -> String:
	if not problems.is_empty():
		return "%s: %s" % [id, "; ".join(problems)]
	return "%s \"%s\": %d holes, %d checkpoints, line %.2f m" % [id, name, holes.size() - 1, checkpoints.size(), length]
