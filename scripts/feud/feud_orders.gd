class_name FeudOrders
extends RefCounted
## Every order a person can give in Feudline, in one shape, so that it can be carried out here or
## sent to the host (Proto.F_ORDER): [op, ids, at, n, flags, line]. apply() trusts nobody: only the
## side's own men and houses obey, and only for what that side could order on its own screen.

const D = preload("res://scripts/feud/feud_data.gd")

enum Op { MOVE, LINE, ATTACK, BUILD, HELP, COLLECT, BLOW, STOP, CAST, AUTO, CUT, TRAIN, UNTRAIN, AGAIN, RALLY, RAZE }
const FIGHT := 1
const QUEUE := 2
const ON := 4        # AUTO, AGAIN: on; TRAIN: again and again
const HERE := 8      # CAST: needs no place
const TAKE := 16     # COLLECT: times a mask of D.Take, what of it; n is the radius in tenths of a metre
const NEXT := 128    # right behind the order at work, ahead of the rest
# MOVE, LINE: n is the kind turned to the front + 1, or 0.
const MOST := 600    # men in one order
const EDGE := Vector2(2, 2)

static func message(op: int, ids: Array, at := Vector2.ZERO, n := 0, flags := 0, line := PackedVector2Array()) -> Array:
	var flat := PackedFloat32Array()
	for p in line:
		flat.append(p.x)
		flat.append(p.y)
	return [Proto.F_ORDER, op, PackedFloat32Array(ids.slice(0, MOST)), at, n, flags, flat]

## Carries it out for `side`. 0: it cannot be done.
static func apply(sim: FeudSim, side: int, msg: Array) -> int:
	var op := int(msg[1])
	var raw: PackedFloat32Array = msg[2]
	var at: Vector2 = msg[3]
	var n := int(msg[4])
	var flags := int(msg[5])
	var flat: PackedFloat32Array = msg[6]
	if side < 0 or side >= sim.sides.size() or sim.winner >= 0 or raw.size() > MOST or flat.size() > 1000 or raw.is_empty() and op != Op.AUTO:
		return 0
	if not at.is_finite() or Array(flat).any(func(f: float) -> bool: return not is_finite(f)):
		return 0
	var place: int = FeudSim.Place.NEXT if flags & NEXT != 0 else (FeudSim.Place.LAST if flags & QUEUE != 0 else FeudSim.Place.NOW)
	var spot := at.clamp(EDGE, FeudMap.SIZE - EDGE)
	if op == Op.AUTO:
		if not D.SKILL.has(n):
			return 0
		sim.order_auto(side, n, flags & ON != 0)
		return 1
	if op >= Op.TRAIN:
		var b: FeudSim.Building = sim.buildings.get(int(raw[0]))
		return 0 if b == null or b.side != side else _house(sim, b, op, n, flags, spot, at)
	var ids := []
	for f in raw:
		var c: FeudSim.Unit = sim.units.get(int(f))
		if c != null and c.side == side:
			ids.append(c.id)
	if ids.is_empty():
		return 0
	var first := n - 1 if D.UNITS.has(n - 1) else -1
	match op:
		Op.MOVE: sim.order_move(ids, spot, flags & FIGHT != 0, place, first)
		Op.LINE:
			var line := PackedVector2Array()
			for i in range(0, flat.size() - 1, 2):
				line.append(Vector2(flat[i], flat[i + 1]).clamp(EDGE, FeudMap.SIZE - EDGE))
			if line.size() < 2:
				return 0
			sim.order_line(ids, line, flags & FIGHT != 0, place, first)
		Op.ATTACK:
			var foe: FeudSim.Unit = sim.units.get(n)
			var house: FeudSim.Building = sim.buildings.get(n)
			if not (foe != null and (foe.side ^ side) & 1 == 1 and sim.spots(side, foe) or house != null and (house.side ^ side) & 1 == 1 and sim.knows(side, house)):
				return 0
			sim.order_attack(ids, n, place)
		Op.BUILD:
			var tile := Vector2i(at)
			if not n in D.BUILDABLE or not FeudMap.inside(tile):
				return 0
			sim.order_build(ids, n, tile, place)
		Op.HELP: sim.order_help(ids, n, place)
		Op.COLLECT:
			var what := flags / TAKE & D.TAKE_ALL
			if what == 0:
				return 0
			sim.order_collect(ids, spot, place, clampf(n * 0.1, 1.0, 80.0), what)
		Op.BLOW: return int(sim.order_blow(ids[0], spot))
		Op.STOP: sim.order_stop(ids)
		Op.CUT: sim.order_cut(ids, n, Vector2i(at))
		Op.CAST:
			if not D.SKILL.has(n) or (D.SKILL[n].at == "ground") == (flags & HERE != 0):
				return 0
			return sim.order_cast(ids, n, Vector2.INF if flags & HERE != 0 else spot)
		_: return 0
	return 1

static func _house(sim: FeudSim, b: FeudSim.Building, op: int, n: int, flags: int, spot: Vector2, at: Vector2) -> int:
	match op:
		Op.TRAIN: return int(sim.train(b.id, n, flags & ON != 0, flags & NEXT != 0))
		Op.UNTRAIN:
			# at.x: what stood there when he clicked; the list may have moved on since.
			if n < 0 or n >= b.queue.size() or b.queue[n] != int(at.x):
				return 0
			sim.untrain(b.id, n)
		Op.AGAIN: sim.set_again(b.id, flags & ON != 0)
		Op.RALLY: sim.set_rally(b.id, spot)
		Op.RAZE: sim.raze_own(b.id)
		_: return 0
	return 1
