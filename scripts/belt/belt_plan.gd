class_name BeltPlan
extends RefCounted
## Belt laying for people and bots alike: `route` finds the way of a new belt
## from one tile or machine to another, round rock and buildings and across
## other belts (a CROSSING where it does). Only makes commands: nothing here
## changes the sim, so it may differ between machines.

const D = preload("res://scripts/belt/belt_data.gd")
const W := BeltMap.W
const H := BeltMap.H
const LIMIT := 9000

## Belt pieces from `from` to `to`: [[x, y, dir, kind], ...], empty when there
## is no way (or nothing to lay).
## - from a machine: the belt starts at its side, leading away;
## - from the loose end of a belt: carries on; from the middle: a SPLITTER;
## - to a machine: ends pointing into it; to a belt: joins it from the side.
static func route(sim: BeltSim, team: int, from: Vector2i, to: Vector2i, reach: BeltSim.Drone = null) -> Array:
	var src := sim.at(from.x, from.y)
	var dst := sim.at(to.x, to.y)
	if src != null and src.team != team:
		return []
	if dst != null and dst.team != team:
		dst = null
	if from == to:
		if src != null and src.kind != D.K.BELT:
			return []
		return [[from.x, from.y, src.dir if src != null else (0 if team == 0 else 2), D.K.BELT]]
	if src != null and src == dst:
		return []
	var g := {}        # state -> cost; a state is cell * 4 + the direction it was entered in
	var back := {}     # state -> state before
	var buckets := {}
	var starts := {}   # state -> true
	var low := 0
	# Where the belt may begin.
	var begin: Array = []   # [cell, entered in direction, extra cost]
	var head: Array = []    # a piece laid on `from` itself
	if src == null:
		if not _free(sim, team, from.x, from.y):
			return []
		for d in range(4):
			begin.append([from, d, 0])
	elif src.kind == D.K.BELT or src.kind == D.K.SPLITTER:
		var loose := false
		if src.kind == D.K.BELT:
			var ahead := sim.at(src.x + int(D.DX[src.dir]), src.y + int(D.DY[src.dir]))
			loose = ahead == null or ahead.team != team or (ahead.kind == D.K.BELT and ahead.dir == D.opposite(src.dir)) \
				or ahead.kind in [D.K.WALL, D.K.MINER, D.K.MAGNET]
		for d in range(4):
			if src.kind == D.K.BELT and d == D.opposite(src.dir) and not _fed_from(sim, src):
				continue
			if d == D.opposite(src.dir) and src.kind == D.K.BELT:
				continue
			if not loose and src.kind == D.K.BELT and d == src.dir:
				continue
			begin.append([from + Vector2i(D.DX[d], D.DY[d]), d, 0])
		head = [from.x, from.y, 0, D.K.BELT if loose else D.K.SPLITTER]
	elif src.kind == D.K.JUNCTION:
		return []
	else:
		var r := BeltSim.rim(D.SIZE[src.kind])
		for i in range(0, r.size(), 3):
			begin.append([Vector2i(src.x + r[i], src.y + r[i + 1]), r[i + 2], 0])
	var goal_box := Rect2i(to, Vector2i.ONE)
	if dst != null and D.solid(dst.kind):
		goal_box = Rect2i(dst.x, dst.y, D.SIZE[dst.kind], D.SIZE[dst.kind])
	for s: Array in begin:
		var c: Vector2i = s[0]
		var hop := _enter(sim, team, c.x, c.y, s[1], src, dst)
		if hop < 0:
			# A machine right beside the goal needs no belt, but a splitter
			# or loose end facing it does its job at once.
			if not head.is_empty() and goal_box.has_point(c) and dst != null and D.solid(dst.kind):
				head[2] = s[1]
				return [head]
			continue
		var st: int = (c.y * W + c.x) * 4 + int(s[1])
		var h := _far(c, goal_box) * 10
		g[st] = hop
		starts[st] = true
		_push(buckets, hop + h, st)
	low = 1 << 30
	for k: int in buckets:
		low = mini(low, k)
	var steps := 0
	var found := -1
	var last_dir := 0
	var top := low + 6000
	var done := {}
	while low < top and found < 0:
		if not buckets.has(low):
			low += 1
			continue
		var states: PackedInt32Array = buckets[low]
		buckets.erase(low)
		for st in states:
			if done.has(st):
				continue
			done[st] = true
			steps += 1
			if steps > LIMIT:
				return []
			var cell := st / 4
			var x := cell % W
			var y := cell / W
			var din := st & 3
			var here := sim.at(x, y)
			var crossing := here != null and (here.kind == D.K.BELT or here.kind == D.K.JUNCTION) and Vector2i(x, y) != to
			# There yet?
			if Vector2i(x, y) == to and dst == null:
				found = st
				last_dir = din
				break
			for d in range(4):
				if d == D.opposite(din) and not (starts.has(st) and src == null):
					continue
				if crossing and d != din:
					continue
				# A machine hands over only to a belt leading straight away.
				if starts.has(st) and src != null and D.solid(src.kind) and src.kind != D.K.MINER and d != din:
					continue
				var nx: int = x + D.DX[d]
				var ny: int = y + D.DY[d]
				if dst != null and goal_box.has_point(Vector2i(nx, ny)):
					if D.solid(dst.kind) or dst.kind == D.K.SPLITTER or (dst.kind == D.K.BELT and d != D.opposite(dst.dir)):
						found = st
						last_dir = d
						break
					continue
				var hop := _enter(sim, team, nx, ny, d, src, dst)
				if hop < 0:
					continue
				var nst := (ny * W + nx) * 4 + d
				var cost: int = int(g[st]) + hop + (0 if d == din else 4)
				if not g.has(nst) or cost < int(g[nst]):
					g[nst] = cost
					back[nst] = st
					_push(buckets, cost + _far(Vector2i(nx, ny), goal_box) * 10, nst)
			if found >= 0:
				break
	if found < 0:
		return []
	# Walk back: every tile points where the next one lies.
	var out: Array = []
	var st := found
	var dir := last_dir
	while true:
		var cell := st / 4
		var x := cell % W
		var y := cell / W
		var here := sim.at(x, y)
		var kind := D.K.BELT
		if here != null and (here.kind == D.K.BELT or here.kind == D.K.JUNCTION) and Vector2i(x, y) != to:
			kind = D.K.JUNCTION
		if here == null or here.kind != kind or kind == D.K.BELT:
			out.append([x, y, dir, kind])
		dir = st & 3
		if not back.has(st):
			break
		st = back[st]
	if not head.is_empty():
		head[2] = dir
		out.append(head)
	out.reverse()
	if reach != null:
		out = out.filter(func(p: Array) -> bool: return sim.in_reach(reach, p[0], p[1]))
	return out

static func _push(buckets: Dictionary, k: int, st: int) -> void:
	if buckets.has(k):
		var a: PackedInt32Array = buckets[k]
		a.append(st)
		buckets[k] = a
	else:
		buckets[k] = PackedInt32Array([st])

static func _far(c: Vector2i, box: Rect2i) -> int:
	var dx := maxi(0, maxi(box.position.x - c.x, c.x - box.end.x + 1))
	var dy := maxi(0, maxi(box.position.y - c.y, c.y - box.end.y + 1))
	return dx + dy

static func _free(sim: BeltSim, team: int, x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < W and y < H and sim.grid[y * W + x] == 0 and sim.map.at(x, y) != BeltMap.T.ROCK \
		and BeltMap.in_zone(team, x, 1)

static func _fed_from(sim: BeltSim, b: BeltSim.Building) -> bool:
	var p := sim.at(b.x - int(D.DX[b.dir]), b.y - int(D.DY[b.dir]))
	return p != null and p.team == b.team

## The price of entering a tile in direction d, -1 when a belt cannot.
static func _enter(sim: BeltSim, team: int, x: int, y: int, d: int, src: BeltSim.Building, dst: BeltSim.Building) -> int:
	if _free(sim, team, x, y):
		var cost := 10
		# Beside somebody else's miner it would pick up that ore too; beside
		# a loose belt end it would be fed by it.
		for k in range(4):
			var nb := sim.at(x + int(D.DX[k]), y + int(D.DY[k]))
			if nb == null or nb.team != team or nb == src or nb == dst:
				continue
			if nb.kind == D.K.MINER:
				cost += 45
			elif nb.kind == D.K.BELT and nb.dir == D.opposite(k):
				cost += 45
			elif nb.kind == D.K.SPLITTER:
				cost += 45
		return cost
	var b := sim.at(x, y)
	if b == null or b.team != team or b == dst or not BeltMap.in_zone(team, x, 1):
		return -1
	if b.kind == D.K.JUNCTION:
		# The other axis of a crossing, when nothing uses it.
		var a := sim.at(x - int(D.DX[d]), y - int(D.DY[d]))
		var c := sim.at(x + int(D.DX[d]), y + int(D.DY[d]))
		return 25 if a == null and c == null else -1
	if b.kind != D.K.BELT or b.dir % 2 == d % 2:
		return -1
	# Crossing a belt: only where it runs straight through.
	var behind := sim.at(x - int(D.DX[b.dir]), y - int(D.DY[b.dir]))
	var ahead := sim.at(x + int(D.DX[b.dir]), y + int(D.DY[b.dir]))
	if behind == null or ahead == null or behind.team != team or ahead.team != team:
		return -1
	if behind.kind == D.K.BELT and behind.dir != b.dir or behind.kind == D.K.MINER or D.solid(behind.kind):
		return -1
	if ahead.kind == D.K.BELT and ahead.dir == D.opposite(b.dir):
		return -1
	# Nothing may feed it from the sides either.
	for side: int in [d, D.opposite(d)]:
		var nb := sim.at(x + int(D.DX[side]), y + int(D.DY[side]))
		if nb != null and nb.team == team and (nb.kind == D.K.MINER or (nb.kind == D.K.BELT and nb.dir == D.opposite(side))):
			return -1
	return 25

## The LINE command that lays `path`.
static func line_cmd(path: Array) -> Array:
	var data := PackedInt32Array()
	for p: Array in path:
		data.append_array([p[0], p[1], p[2], p[3]])
	return [BeltSim.Op.LINE, data]

static func cost_of(sim: BeltSim, path: Array) -> int:
	var n := 0
	for p: Array in path:
		var b := sim.at(p[0], p[1])
		if b == null or b.kind != int(p[3]):
			n += int(D.COST[p[3]])
	return n

# --- Finding places (bot commanders, the starter base) -------------------------------------------------------

## Up to `n` miners on both sides of a straight belt over an ore field:
## {cmds, exit: the belt's loose end, ore: cells dug}, or {} for none.
static func mining_row(sim: BeltSim, team: int, ore: int, n: int, near: Vector2i) -> Dictionary:
	var best := {}
	var best_score := -(1 << 30)
	var span := maxi(2, ((n + 1) / 2) * 2)
	for y in range(2, H - 3):
		for x in range(1, W - 1):
			if sim.map.at(x, y) != ore and sim.map.at(x, y + 1) != ore and sim.map.at(x, y - 1) != ore:
				continue
			for flat: bool in [true, false]:
				var spots: Array = []
				var cells := 0
				var ok := true
				for k in range(span + 1):
					var c := Vector2i(x + k, y) if flat else Vector2i(x, y + k)
					if not _free(sim, team, c.x, c.y):
						ok = false
						break
					for nb_d in range(4):
						var nb := sim.at(c.x + int(D.DX[nb_d]), c.y + int(D.DY[nb_d]))
						if nb != null:
							ok = false
				if not ok:
					continue
				for k in range(0, span, 2):
					for side in range(2):
						var p := Vector2i(x + k, y - 2 if side == 0 else y + 1) if flat else Vector2i(x - 2 if side == 0 else x + 1, y + k)
						var o := _ore_under(sim, p, ore)
						if o >= 2 and sim.can_place(team, D.K.MINER, p.x, p.y):
							spots.append([o, p])
							cells += o
				if spots.is_empty():
					continue
				spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
				spots = spots.slice(0, n)
				cells = 0
				for s: Array in spots:
					cells += int(s[0])
				var score := cells * 12 - (absi(x - near.x) + absi(y - near.y)) * 2
				if score > best_score:
					best_score = score
					best = {"x": x, "y": y, "flat": flat, "spots": spots, "ore": cells}
	if best.is_empty():
		return {}
	var o := Vector2i(best.x, best.y)
	var axis := Vector2i(1, 0) if best.flat else Vector2i(0, 1)
	var a := o
	var b := o + axis * span
	# The belt runs toward the end nearer to where it is going.
	var fwd: bool = _far(b, Rect2i(near, Vector2i.ONE)) <= _far(a, Rect2i(near, Vector2i.ONE))
	var dir := (0 if fwd else 2) if best.flat else (1 if fwd else 3)
	if not fwd:
		o = o - axis
		if not _free(sim, team, o.x, o.y):
			o = o + axis
	var path: Array = []
	for k in range(span + 1):
		var c: Vector2i = o + axis * (k if fwd else span - k)
		path.append([c.x, c.y, dir, D.K.BELT])
	var cmds: Array = [line_cmd(path)]
	for s: Array in best.spots:
		var p: Vector2i = s[1]
		cmds.append([BeltSim.Op.BUILD, D.K.MINER, p.x, p.y, 0])
	var end: Array = path[path.size() - 1]
	return {"cmds": cmds, "exit": Vector2i(end[0], end[1]), "ore": best.ore}

static func _ore_under(sim: BeltSim, p: Vector2i, ore: int) -> int:
	var n := 0
	for j in range(2):
		for i in range(2):
			if sim.map.at(p.x + i, p.y + j) == ore:
				n += 1
	return n

## The nearest free place for `kind` round `near`, `gap` tiles clear of
## everything and off the ore. (-1, -1): none.
static func site(sim: BeltSim, team: int, kind: int, near: Vector2i, gap := 1, reach := 12) -> Vector2i:
	var s: int = D.SIZE[kind]
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in range(maxi(1, near.y - reach), mini(H - s - 1, near.y + reach) + 1):
		for x in range(maxi(1, near.x - reach), mini(W - s - 1, near.x + reach) + 1):
			var dx := x - near.x
			var dy := y - near.y
			var d := dx * dx + dy * dy
			if d >= best_d or not sim.can_place(team, kind, x, y):
				continue
			var ok := true
			for j in range(y - gap, y + s + gap):
				for i in range(x - gap, x + s + gap):
					if sim.at(i, j) != null or sim.map.at(i, j) >= BeltMap.T.IRON:
						ok = false
						break
				if not ok:
					break
			if ok:
				best = Vector2i(x, y)
				best_d = d
	return best
