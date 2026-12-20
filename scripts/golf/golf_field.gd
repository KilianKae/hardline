class_name GolfField
extends RefCounted
## How far every spot of a hole is from the cup along the felt (a grid
## Dijkstra round rails and blocks; sand and water cost more, tunnels and
## the loop are shortcuts). Bots score a tried putt by where it stops on
## this field, and the aim starts along it at the tee.

const CELL := 14.0
const SAND_COST := 2.5
const WATER_COST := 12.0
const FAR := 1.0e9

var hole: GolfHole
var origin := Vector2.ZERO
var w := 0
var h := 0
var dist := PackedFloat32Array()
var cost := PackedFloat32Array()

## `dry`: water is a wall (the hole judge checks there is a route round it).
func _init(hl: GolfHole, dry := false) -> void:
	hole = hl
	var b := hl.bounds.grow(CELL)
	origin = b.position
	w = ceili(b.size.x / CELL) + 1
	h = ceili(b.size.y / CELL) + 1
	cost.resize(w * h)
	dist.resize(w * h)
	for y in range(h):
		for x in range(w):
			var p := center(x, y)
			var c := 0.0
			if hl.on_green(p) and _clear(p):
				c = 1.0
				if hl.in_water(p):
					c = 0.0 if dry else WATER_COST
				elif hl.in_sand(p):
					c = SAND_COST
			cost[y * w + x] = c
			dist[y * w + x] = FAR
	_solve()

func center(x: int, y: int) -> Vector2:
	return origin + Vector2((x + 0.5) * CELL, (y + 0.5) * CELL)

func cell(p: Vector2) -> Vector2i:
	return Vector2i(clampi(floori((p.x - origin.x) / CELL), 0, w - 1), clampi(floori((p.y - origin.y) / CELL), 0, h - 1))

func _clear(p: Vector2) -> bool:
	var near: PackedInt32Array = hole.grid.get(hole.cell_of(p), PackedInt32Array())
	for i in near:
		if GolfPhysics._closest(hole.seg_a[i], hole.seg_b[i], p).distance_to(p) < GolfPhysics.R * 0.75 + hole.seg_r[i]:
			return false
	return true

func _solve() -> void:
	# Links: [from cell, to cell, cost] meaning `from` reaches the cup via `to`.
	var links := {}
	for tn: GolfHole.Tunnel in hole.tunnels:
		var a := _index(cell(tn.mouth(0)))
		var b := _index(cell(tn.mouth(1)))
		_link(links, a, b, tn.length * 0.5)
		_link(links, b, a, tn.length * 0.5)
	for lp: GolfHole.Loop in hole.loops:
		var a := _index(cell(lp.at - lp.dir * 8.0))
		var b := _index(cell(lp.at + lp.shift + lp.dir * 8.0))
		_link(links, b, a, lp.radius * 3.0)
	var heap := PackedInt32Array()
	var keys := PackedFloat32Array()
	var start := _index(cell(hole.cup))
	dist[start] = 0.0
	_push(heap, keys, start, 0.0)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while heap.size() > 0:
		var top := _pop(heap, keys)
		var i: int = top[0]
		var d: float = top[1]
		if d > dist[i]:
			continue
		var x := i % w
		var y := i / w
		for k in range(8):
			var dv: Vector2i = dirs[k]
			var nx := x + dv.x
			var ny := y + dv.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var j := ny * w + nx
			if cost[j] <= 0.0:
				continue
			var step := CELL
			if k >= 4:
				if cost[y * w + nx] <= 0.0 or cost[ny * w + x] <= 0.0:
					continue
				step = CELL * 1.4142
			var nd := d + step * (cost[j] + cost[i]) * 0.5
			if nd < dist[j]:
				dist[j] = nd
				_push(heap, keys, j, nd)
		for l: Array in links.get(i, []):
			var j: int = l[0]
			var nd: float = d + float(l[1])
			if cost[j] > 0.0 and nd < dist[j]:
				dist[j] = nd
				_push(heap, keys, j, nd)

static func _link(links: Dictionary, reach_from: int, via: int, c: float) -> void:
	var arr: Array = links.get(via, [])
	arr.append([reach_from, c])
	links[via] = arr

func _index(c: Vector2i) -> int:
	return c.y * w + c.x

## Path distance from `p` to the cup (FAR off the felt).
func at(p: Vector2) -> float:
	var c := cell(p)
	var best := FAR
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var x := c.x + dx
			var y := c.y + dy
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var d := dist[y * w + x]
			if d < FAR:
				best = minf(best, d + center(x, y).distance_to(p))
	return best

## The point `ahead` units along the shortest path from `p`.
func ahead_of(p: Vector2, ahead: float) -> Vector2:
	var c := cell(p)
	var travelled := 0.0
	var cur := c
	var pos := p
	for _n in range(400):
		var best := cur
		var bd := dist[cur.y * w + cur.x]
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var x := cur.x + dx
				var y := cur.y + dy
				if x < 0 or y < 0 or x >= w or y >= h:
					continue
				var d := dist[y * w + x]
				if d < bd:
					bd = d
					best = Vector2i(x, y)
		if best == cur:
			break
		var np := center(best.x, best.y)
		travelled += np.distance_to(pos)
		pos = np
		cur = best
		if travelled >= ahead:
			break
	return pos

# --- A small binary heap (cell index, key) ---------------------------------------

static func _push(heap: PackedInt32Array, keys: PackedFloat32Array, i: int, k: float) -> void:
	heap.append(i)
	keys.append(k)
	var c := heap.size() - 1
	while c > 0:
		var p := (c - 1) / 2
		if keys[p] <= keys[c]:
			break
		_swap(heap, keys, p, c)
		c = p

static func _pop(heap: PackedInt32Array, keys: PackedFloat32Array) -> Array:
	var out := [heap[0], keys[0]]
	var last := heap.size() - 1
	heap[0] = heap[last]
	keys[0] = keys[last]
	heap.resize(last)
	keys.resize(last)
	var c := 0
	while true:
		var l := c * 2 + 1
		var r := l + 1
		var m := c
		if l < last and keys[l] < keys[m]:
			m = l
		if r < last and keys[r] < keys[m]:
			m = r
		if m == c:
			break
		_swap(heap, keys, m, c)
		c = m
	return out

static func _swap(heap: PackedInt32Array, keys: PackedFloat32Array, a: int, b: int) -> void:
	var ti := heap[a]
	heap[a] = heap[b]
	heap[b] = ti
	var tk := keys[a]
	keys[a] = keys[b]
	keys[b] = tk
