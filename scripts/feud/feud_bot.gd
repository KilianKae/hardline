class_name FeudBot
extends RefCounted
## Plays one side of Feudline through the same orders a person gives. A weaker bot thinks less
## often, keeps fewer masons and attacks at the wrong times. The hard one thinks fastest, and
## that alone does not beat the normal one, so its land also gives HARD_BONUS (the menu says so).

const D = preload("res://scripts/feud/feud_data.gd")
const Do = FeudSim.Do

## [seconds between thoughts, masons, most yards, advantage it wants before attacking, raids]
static var SKILLS := [[3.0, 2, 2, 1.0, false], [1.2, 6, 5, 1.25, true], [0.6, 7, 7, 1.15, true]]
## No attack before this second: the first minutes belong to building.
const PEACE := [420.0, 240.0, 150.0]
## An easy bot adds a soldier at most this often (seconds), up to EASY_ARMY of them.
const EASY_PACE := 15.0
const EASY_ARMY := 40
## How often its men think of their skills.
const WITS := [0.12, 0.6, 1.0]
const HARD_BONUS := 1.25
## When each may think of a Castle, in seconds.
const CASTLE_AT := [780.0, 340.0, 300.0]
const SMITHY_AT := [900.0, 480.0, 420.0]
const WORKS_AT := [1200.0, 690.0, 600.0]
## What a wave must be worth before it marches: at the end of the peace, and ten minutes later.
const WAVE := [420.0, 750.0, 750.0]
const BIG_WAVE := [900.0, 2000.0, 2000.0]
enum { GATHER, ATTACK, DEFEND }

var side := 0
var foe := 1              # the realm it is after: the one across the valley, then whoever is left
var skill := 1
var state := GATHER
var target := Vector2.ZERO
var _next := 0.0
var _last_attack := 0.0
var _rng := RandomNumberGenerator.new()
var _raiders: Array = []
var _strike: Array = []   # the men out attacking; the rest gather at the rally point
var _raid_next := 200.0
var _mending := {}        # the wounded on their way to a yard, or beside it
var _behind := false      # hard: outnumbered by what it has seen, so soldiers before great houses
var _met := {}            # id of an enemy -> when it was last seen
var _prey_at := Vector2.INF   # where their Lord was last seen
var _siege := false       # the last march: at their Lord, and at nothing else
var _look_at := Vector2.INF   # where it looks for him when it knows of nothing
var _tries := 0
var _camp := Vector2.INF  # where the army gathers before it
var _heaps := {}      # square -> [iron, where the biggest pile lies, its iron]
var _heaps_at := -1.0
var _post := Vector2.INF   # the field of spoils the army guards
var _post_at := 0.0

func _init(side_id: int, skill_level: int, seed_value := 1) -> void:
	side = side_id
	foe = side ^ 1
	skill = clampi(skill_level, 0, 2)
	_rng.seed = seed_value * 31 + side_id

func think(sim: FeudSim) -> void:
	if sim.time < _next or sim.winner >= 0:
		return
	_next = sim.time + float(SKILLS[skill][0]) * _rng.randf_range(0.85, 1.15)
	_choose_foe(sim)
	var own := sim.side_units(side)
	var foes := sim.foe_units(side).filter(func(c: FeudSim.Unit) -> bool: return sim.spots(side, c))
	for c: FeudSim.Unit in foes:
		_met[c.id] = sim.time
		if c.type == D.Unit.LORD and c.side == foe:
			_prey_at = c.pos
	var known := _known(sim)
	sim.sides[side].bonus = HARD_BONUS if skill == 2 else 1.0
	sim.sides[side].wits = WITS[skill]
	for t: int in D.SKILL:
		sim.sides[side].auto[t] = true
	var men := func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)
	_behind = skill == 2 and sim.time < 780.0 and _sum(own.filter(men)) < _share(sim, known.filter(men)) * (1.15 if _behind else 0.95)
	_lord(sim, foes)
	_works(sim, own, foes)
	_train(sim, own, known)
	_army(sim, own, foes, known)
	_dodge(sim)

## Its rival's Lord has fallen: on to the nearest that still stands.
func _choose_foe(sim: FeudSim) -> void:
	if not sim.sides[foe].lost:
		return
	var near := INF
	for s in range((side ^ 1) & 1, sim.sides.size(), 2):
		var d := FeudMap.center(FeudMap.base(s)).distance_to(_home())
		if not sim.sides[s].lost and d < near:
			near = d
			foe = s
	_prey_at = Vector2.INF
	_siege = false
	_camp = Vector2.INF

## The enemies it knows of: seen in the last two minutes and not seen to fall.
func _known(sim: FeudSim) -> Array:
	for id: int in _met.keys():
		if not sim.units.has(id) or sim.time - float(_met[id]) > 120.0:
			_met.erase(id)
	return sim.foe_units(side).filter(func(c: FeudSim.Unit) -> bool: return _met.has(c.id))

func _houses(sim: FeudSim, type := -1) -> Array:
	return sim.foe_buildings(side, type).filter(func(b: FeudSim.Building) -> bool: return sim.knows(side, b))

## Out of the rain and the fire, unless they are in the middle of a fight.
func _dodge(sim: FeudSim) -> void:
	if skill == 0:
		return
	for z: Dictionary in sim.zones:
		if (int(z.side) ^ side) & 1 == 0 or z.kind == D.Unit.MONKS or skill == 1 and _rng.randf() < 0.5:
			continue
		for c in sim.near(z.pos, float(z.r) + 0.5):
			if c.side != side or c.air > 0.0 or not c.act.is_empty() or c.speed < 3.5 or c.type == D.Unit.SPEARS and c.buff > 0.0 or c.foe != 0 and c.reach <= 0.0 and c.fighting > 1.0:
				continue
			var out := c.pos - (z.pos as Vector2)
			var then := c.orders.duplicate()
			sim.order_move([c.id], (z.pos as Vector2) + (out.normalized() if out.length() > 0.3 else Vector2.RIGHT) * (float(z.r) + 2.5))
			c.orders.append_array(then)

static func worth(c: FeudSim.Unit) -> float:
	var d := c.data()
	if c.type == D.Unit.LORD:
		return 220.0 * c.hp / c.hp_max
	if c.type == D.Unit.MASONS:
		return 5.0
	if c.type == D.Unit.MONKS:
		return 60.0 * c.hp / c.hp_max
	return (float(d.iron) + float(d.food) * 0.25) * c.hp / c.hp_max

func _near(list: Array, at: Vector2, radius: float) -> float:
	var sum := 0.0
	for c: FeudSim.Unit in list:
		if c.pos.distance_to(at) < radius:
			sum += worth(c)
	return sum

func _home() -> Vector2:
	return FeudMap.center(FeudMap.base(side))

## The Lord strikes when it is worth it: four men at once, or anybody close when he is in need.
func _lord(sim: FeudSim, foes: Array) -> void:
	var lord := sim.lord(side)
	if lord == null or lord.rest > 0.0 or sim.sides[side].food < D.BLOW_FOOD + (0.0 if lord.hp < lord.hp_max * 0.5 else 250.0):
		return
	if skill == 0 and _rng.randf() < 0.6:
		return
	var best := Vector2.INF
	var most := 110.0 if lord.fighting > 0.0 else 200.0
	for f: FeudSim.Unit in foes:
		if f.pos.distance_to(lord.pos) > D.BLOW_REACH + 3.0:
			continue
		var sum := 0.0
		for g: FeudSim.Unit in foes:
			if g.pos.distance_to(f.pos) < D.BLOW_RADIUS:
				sum += minf(worth(g), 160.0)
		if sum > most:
			most = sum
			best = f.pos
	if best != Vector2.INF:
		sim.order_blow(lord.id, best)

## Where the Lord runs to: behind his own men, or else to a tower or castle, or home.
func _refuge(sim: FeudSim, own: Array, lord: FeudSim.Unit) -> Vector2:
	var back := (_home() - FeudMap.heart(side)).normalized()
	var men := own.filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type) and c.pos.distance_to(lord.pos) < 60.0)
	if men.size() >= 5:
		return (_mid(men) + back * 7.0).clamp(Vector2(6, 6), FeudMap.SIZE - Vector2(6, 6))
	var best := _home()
	var near := 60.0
	for b: FeudSim.Building in sim.side_buildings(side):
		if float(b.data().dps) > 0.0 and b.done() and b.pos.distance_to(lord.pos) < near:
			near = b.pos.distance_to(lord.pos)
			best = (b.pos + back * (b.size.x + 3.0)).clamp(Vector2(6, 6), FeudMap.SIZE - Vector2(6, 6))
	return best

# --- Building ----------------------------------------------------------------------------

func _works(sim: FeudSim, own: Array, foes: Array) -> void:
	var free: Array = []
	for c: FeudSim.Unit in own:
		if float(c.data().labour) <= 0.0 or not c.orders.is_empty() and int(c.orders[0].do) == Do.BLOW:
			continue
		var danger := 0.0
		for f: FeudSim.Unit in foes:
			if D.is_soldier(f.type) and f.pos.distance_to(c.pos) < 20.0:
				danger += worth(f)
		var help := _soldiers_near(own, c.pos, 20.0) if danger > 0.0 else 0.0
		if danger > help * 1.2 + (150.0 if c.type == D.Unit.LORD and c.hp > c.hp_max * 0.5 else 0.0):
			var to := _refuge(sim, own, c) if c.type == D.Unit.LORD else _home() + (c.pos - _home()).normalized() * 9.0
			if c.pos.distance_to(to) > (6.0 if c.type == D.Unit.LORD else 3.0):
				sim.order_move([c.id], to)
			continue
		# Lending a yard a hand never ends by itself: anything else comes first.
		var lending := false
		if not c.orders.is_empty() and int(c.orders[0].do) == Do.HELP:
			var b: FeudSim.Building = sim.buildings.get(int(c.orders[0].target))
			lending = b != null and (b.done() and not b.queue.is_empty() or _behind and not b.done() and b.type in [D.Build.CASTLE, D.Build.WORKS] or _stuck(sim, b))
		if (c.orders.is_empty() and not c.working) or lending:
			free.append(c)
	for c: FeudSim.Unit in free:
		if c.type == D.Unit.MASONS and (skill > 0 or c.id % 2 == 0) and _send_for_spoils(sim, c, own, foes):
			continue
		# Finish what is started before starting more.
		var started: FeudSim.Building = null
		for b: FeudSim.Building in sim.side_buildings(side):
			if _behind and b.type in [D.Build.CASTLE, D.Build.WORKS] or _stuck(sim, b):
				continue
			if not b.done() and _hands(own, b) < (2 if not b.type in [D.Build.CASTLE, D.Build.WORKS] else 4) and _safe(foes, b.pos) and (started == null or b.pos.distance_to(c.pos) < started.pos.distance_to(c.pos)):
				started = b
		if started != null:
			sim.order_help([c.id], started.id)
			continue
		var want := _wanted(sim)
		if want >= 0 and _place(sim, c, want, foes):
			continue
		var yards := sim.side_buildings(side, D.Build.YARD).filter(func(b: FeudSim.Building) -> bool: return b.done() and not b.queue.is_empty())
		yards.append_array(sim.side_buildings(side, D.Build.CASTLE).filter(func(b: FeudSim.Building) -> bool: return b.done() and not b.queue.is_empty()))
		yards.append_array(sim.side_buildings(side, D.Build.WORKS).filter(func(b: FeudSim.Building) -> bool: return b.done() and not b.queue.is_empty()))
		yards.reverse()   # the Castle first
		if skill > 0 and not yards.is_empty() and c.orders.is_empty():
			sim.order_help([c.id], (yards[0] as FeudSim.Building).id)

## A site that waits for food while there is none, and iron to build farms with.
func _stuck(sim: FeudSim, b: FeudSim.Building) -> bool:
	return skill > 0 and not b.done() and int(b.data().food) > 0 and sim.sides[side].food < 40.0 and sim.sides[side].iron > 300.0

func _hands(own: Array, b: FeudSim.Building) -> int:
	var n := 0
	for c: FeudSim.Unit in own:
		if not c.orders.is_empty():
			var o: Dictionary = c.orders[0]
			if (int(o.do) == Do.HELP and int(o.target) == b.id) or (int(o.do) == Do.BUILD and o.tile == b.tile):
				n += 1
	return n

func _safe(foes: Array, at: Vector2) -> bool:
	for f: FeudSim.Unit in foes:
		if D.is_soldier(f.type) and f.pos.distance_to(at) < 26.0:
			return false
	return true

func _count(sim: FeudSim, own_type: int) -> int:
	var n := sim.side_buildings(side, own_type).size()
	for c: FeudSim.Unit in sim.side_units(side):   # and those on their way
		for o: Dictionary in c.orders:
			if int(o.do) == Do.BUILD and int(o.build) == own_type and (not sim.map.solid(o.tile) or D.BUILDS[own_type].has("on") and sim.old_at(side, own_type, o.tile) != null):
				n += 1
	return n

func _wanted(sim: FeudSim) -> int:
	var s := sim.sides[side]
	var mines := _count(sim, D.Build.MINE) + _count(sim, D.Build.DEEP)
	var farms := _count(sim, D.Build.FARM) + _count(sim, D.Build.MANOR)
	var yards := _count(sim, D.Build.YARD)
	if mines < 2:
		return D.Build.MINE
	if farms < 1:
		return D.Build.FARM
	if yards < 1:
		return D.Build.YARD
	if mines < (5 if skill == 2 else 3):   # the hard one digs first and musters later
		return D.Build.MINE
	if farms < 2:
		return D.Build.FARM
	# No bread and iron to spare: fields before anything that eats.
	if skill > 0 and s.food < 150.0 and s.iron > 300.0 and farms < 16 and _digging(sim, D.Build.FARM) < 2:
		return D.Build.FARM
	# One store runs over while the other is empty: trade.
	if skill > 0 and yards >= 1 and _digging(sim, D.Build.MARKET) < 1 and _count(sim, D.Build.MARKET) < 3 and (s.iron > 900.0 and s.food < 400.0 or s.food > 3200.0 and s.iron < 150.0):
		return D.Build.MARKET
	if s.food < 300.0 and s.iron > 1200.0 and farms < 12 and _count(sim, D.Build.FARM) - sim.side_buildings(side, D.Build.FARM).size() < 2 and sim.side_buildings(side, D.Build.FARM).all(func(b: FeudSim.Building) -> bool: return b.done()):
		return D.Build.FARM   # bread before great houses
	# The Castle: once the land carries it, and sooner when the stores overflow.
	var castle := sim.has_done(side, D.Build.CASTLE)
	if not _behind and _count(sim, D.Build.CASTLE) < 1 and yards >= 2 and mines >= 4 and farms >= 4 and sim.time > float(CASTLE_AT[skill]) and (s.iron > 120.0 and s.food > 250.0 or s.iron > 700.0):
		return D.Build.CASTLE
	if castle and _count(sim, D.Build.WORKS) < 1 and sim.time > float(WORKS_AT[skill]) and not _behind and s.iron_in > 13.0 and (s.iron > 150.0 and s.food > 400.0):
		return D.Build.WORKS
	# Both stores run over: more hands to spend them.
	if skill > 0 and s.iron > 600.0 and s.food > 1500.0 and yards < int(SKILLS[skill][2]) and _digging(sim, D.Build.YARD) < 1:
		return D.Build.YARD
	if castle and _shallow(sim) and _digging(sim) < 1 and (s.food > 400.0 or s.iron < 300.0):
		return D.Build.DEEP
	if _count(sim, D.Build.SMITHY) < 1 and sim.time > float(SMITHY_AT[skill]) and yards >= 2 and s.iron > 150.0:
		return D.Build.SMITHY
	if yards < int(SKILLS[skill][2]) and s.iron > 380.0 + yards * 60.0 and s.food > 500.0:
		return D.Build.YARD
	# A tower for every few mines, as BAR's players set light towers by their extractors: alone it stops
	# raiders, and with the army beside it, more.
	if skill > 0 and sim.time > PEACE[skill] - 60.0 and s.iron > 60.0 and _digging(sim, D.Build.TOWER) < 1 and _count(sim, D.Build.TOWER) < mini(3, mines / 2):
		return D.Build.TOWER
	# Soldiers cost about 4.5 food for every iron, and then they eat.
	var growing := 0.0   # what the farms still coming up will add
	for b: FeudSim.Building in sim.side_buildings(side):
		if D.is_farm(b.type):
			growing += (D.field_max(b.type) - b.fields.size()) * (0.9 if b.type == D.Build.FARM else 1.3)
	var hungry := s.food_in + growing - s.upkeep < s.iron_in * 4.5 and s.food < 2500.0 or s.food < 250.0 and sim.time > 180.0
	# Iron piles up while the yards wait for food: more fields, whatever the plan was.
	var starved := s.food < 300.0 and s.iron > 450.0
	if castle and (hungry or starved) and _digging(sim, D.Build.MANOR) < 1 and not sim.side_buildings(side, D.Build.FARM).is_empty():
		return D.Build.MANOR
	if hungry and farms < [5, 10, 12][skill] or starved and farms < [7, 14, 16][skill]:
		return D.Build.FARM
	if mines < [5, 7, 8][skill]:
		return D.Build.MINE
	if castle and _shallow(sim) and _digging(sim) < (1 if skill < 2 else 2):
		return D.Build.DEEP
	if s.iron > 900.0 and _count(sim, D.Build.TOWER) < 2:
		return D.Build.TOWER
	return -1

## A mine that can still be dug deeper.
func _shallow(sim: FeudSim) -> bool:
	return not sim.side_buildings(side, D.Build.MINE).is_empty()

func _digging(sim: FeudSim, type := D.Build.DEEP) -> int:
	return _count(sim, type) - sim.side_buildings(side, type).filter(func(b: FeudSim.Building) -> bool: return b.done()).size()

func _place(sim: FeudSim, c: FeudSim.Unit, type: int, foes: Array) -> bool:
	var best := Vector2i(-1, -1)
	var score := -INF
	var home := _home()
	match type:
		D.Build.MINE:
			for v in sim.map.veins:
				var p := FeudSim.build_center(type, v)
				if sim.why_not(side, type, v) != "" or not _safe(foes, p) or p.distance_to(home) > 100.0 or _taken(sim, v) or _allied(sim, p):
					continue
				var s := -p.distance_to(home) - p.distance_to(c.pos) * 0.4
				if s > score:
					score = s
					best = v
		D.Build.DEEP, D.Build.MANOR:
			for b: FeudSim.Building in sim.side_buildings(side, D.BUILDS[type].on):
				var s := b.fields.size() * 8.0 - b.pos.distance_to(home) - b.pos.distance_to(c.pos) * 0.4
				if b.done() and _safe(foes, b.pos) and not _taken(sim, b.tile) and s > score:
					score = s
					best = b.tile
		D.Build.FARM:
			for i in 18:
				var p := home + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(10.0, 75.0)
				var at := sim.snap(type, p)
				if sim.why_not(side, type, at) != "" or not _safe(foes, p) or _taken(sim, at) or _allied(sim, p):
					continue
				var gain := 0.0
				for f in sim.farm_plan(at):
					gain += sim.field_yield(f)
				var s := gain * 6.0 - p.distance_to(home) * 0.55
				if s > score:
					score = s
					best = at
		D.Build.YARD, D.Build.TOWER, D.Build.CASTLE, D.Build.SMITHY, D.Build.WORKS, D.Build.MARKET:
			var fwd := (FeudMap.heart(side) - home).normalized()
			var from := home + fwd * (18.0 if not type in [D.Build.CASTLE, D.Build.SMITHY, D.Build.WORKS, D.Build.MARKET] else 4.0)
			if type == D.Build.TOWER:
				var out := sim.side_buildings(side).filter(func(b: FeudSim.Building) -> bool: return b.type in [D.Build.MINE, D.Build.FARM])
				if not out.is_empty():
					from = (out[_rng.randi() % out.size()] as FeudSim.Building).pos + fwd * 8.0
			for i in 40:
				var p := from + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.0, 16.0 if not type in [D.Build.CASTLE, D.Build.SMITHY, D.Build.WORKS, D.Build.MARKET] else 30.0)
				var at := sim.snap(type, p)
				if sim.why_not(side, type, at) != "" or not _safe(foes, p) or _taken(sim, at):
					continue
				var s := -p.distance_to(from) - _soil_cost(sim, type, at) - (0.0 if _lane(sim, type, at) else 60.0)
				if s > score:
					score = s
					best = at
	if best.x < 0:
		return false
	sim.order_build([c.id], type, best)
	return true

## Room to walk round it on every side.
func _lane(sim: FeudSim, type: int, at: Vector2i) -> bool:
	var r := Rect2i(at, D.BUILDS[type].size).grow(2)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if FeudMap.inside(Vector2i(x, y)) and sim.map.blocked[y * FeudMap.W + x] != 0:
				return false
	return true

func _soil_cost(sim: FeudSim, type: int, at: Vector2i) -> float:
	var size: Vector2i = D.BUILDS[type].size
	return 15.0 if sim.map.soil[(at.y + size.y / 2) / 2 * FeudMap.BW + (at.x + size.x / 2) / 2] == 2 else 0.0

func _taken(sim: FeudSim, at: Vector2i) -> bool:
	for c: FeudSim.Unit in sim.side_units(side):
		for o: Dictionary in c.orders:
			if int(o.do) == Do.BUILD and (Vector2(o.tile) - Vector2(at)).length() < 6.0:
				return true
	return false

## Sends masons to the richest heap that is close and guarded well enough. Heaps are summed up in
## 14 m squares, once a thought.
func _send_for_spoils(sim: FeudSim, c: FeudSim.Unit, own: Array, foes: Array) -> bool:
	if _heaps_at != sim.time:
		_heaps_at = sim.time
		_heaps.clear()
		for p: Dictionary in sim.spoils:
			var key := Vector2i((p.pos as Vector2) / 14.0)
			var h: Array = _heaps.get(key, [0.0, p.pos, 0.0])
			h[0] += float(p.iron)
			if float(p.iron) > float(h[2]):
				h[2] = float(p.iron)
				h[1] = p.pos
			_heaps[key] = h
		for key: Vector2i in _heaps.keys():
			var at: Vector2 = _heaps[key][1]
			if float(_heaps[key][0]) < 6.0 or at.distance_to(_home()) > 150.0 or _soldiers_near(foes, at, 28.0) > _soldiers_near(own, at, 25.0) * 0.6:
				_heaps.erase(key)
	var best := Vector2i(-1, -1)
	var score := 0.25
	for key: Vector2i in _heaps:
		var h: Array = _heaps[key]
		var s := float(h[0]) / (25.0 + (h[1] as Vector2).distance_to(c.pos))
		if s > score:
			score = s
			best = key
	if best.x < 0:
		return false
	sim.order_collect([c.id], _heaps[best][1])
	_heaps[best][0] *= 0.5   # the next ones look elsewhere first
	return true

func _soldiers_near(list: Array, at: Vector2, radius: float) -> float:
	var sum := 0.0
	for c: FeudSim.Unit in list:
		if D.is_soldier(c.type) and c.pos.distance_to(at) < radius:
			sum += worth(c)
	return sum

# --- Training ----------------------------------------------------------------------------

func _train(sim: FeudSim, own: Array, foes: Array) -> void:
	var have := {}
	for c: FeudSim.Unit in own:
		have[c.type] = int(have.get(c.type, 0)) + 1
	var against := {}
	for c: FeudSim.Unit in foes:
		against[c.type] = int(against.get(c.type, 0)) + 1
	# Saving for the Castle or a deep mine: no new levies while the army holds its own.
	var saving := skill > 0 and sim.sides[side].iron < 150.0 and _sum(own) > _share(sim, foes) * 0.75 and sim.side_buildings(side).any(func(b: FeudSim.Building) -> bool: return not b.done() and (b.type in [D.Build.CASTLE, D.Build.DEEP, D.Build.WORKS]) or b.rung)
	# Ahead, and still without a Castle: put food by for it instead of ever more levies.
	if skill > 0 and sim.time > float(CASTLE_AT[skill]) + 60.0 and sim.sides[side].food < 1000.0 and not sim.has_done(side, D.Build.CASTLE) and _sum(own) > _share(sim, foes) * 1.1 + 200.0:
		saving = true
	if _behind:
		saving = false
	var castles := sim.side_buildings(side, D.Build.CASTLE).filter(func(b: FeudSim.Building) -> bool: return b.done())
	for b: FeudSim.Building in sim.side_buildings(side, D.Build.WORKS):
		b.rally = _rally(sim)
		if b.done() and b.queue.is_empty() and own.size() > 14:
			var foe_spears := int(against.get(D.Unit.SPEARS, 0)) / 3
			var odds := [1.0, 1.2 if foe_spears < 6 else 0.4, 0.9]
			var roll := _rng.randf() * (float(odds[0]) + float(odds[1]) + float(odds[2]))
			sim.train(b.id, D.Unit.BASTION if roll < odds[0] else (D.Unit.ELEPHANTS if roll < odds[0] + odds[1] else D.Unit.WARWOLF))
	# The smith works on what most of the army uses, once there is one.
	for b: FeudSim.Building in sim.side_buildings(side, D.Build.SMITHY):
		if b.done() and b.queue.is_empty() and own.size() > 24 and sim.sides[side].iron > 200.0:
			var bows := int(have.get(D.Unit.ARCHERS, 0)) + 3 * int(have.get(D.Unit.CROSSBOWS, 0))
			var line := D.Craft.ARROWS if bows * 2 > own.size() + 3 else D.Craft.BLADES
			if sim.sides[side].craft[D.Craft.MAIL] < sim.sides[side].craft[line]:
				line = D.Craft.MAIL
			sim.train(b.id, D.SMITH + line)
	for b: FeudSim.Building in castles:
		b.rally = _rally(sim)
		for i in 3 - b.queue.size():
			sim.train(b.id, _special(sim, have, against, b.queue))
	for b: FeudSim.Building in sim.side_buildings(side, D.Build.YARD):
		if not b.done():
			continue
		b.rally = _rally(sim)
		if b.queue.size() >= 3 or saving:
			continue
		var coming := 0
		for y: FeudSim.Building in sim.side_buildings(side, D.Build.YARD):
			coming += y.queue.count(D.Unit.MASONS)
		var soldiers := own.size() - int(have.get(D.Unit.MASONS, 0)) - 1
		if int(have.get(D.Unit.MASONS, 0)) + coming < mini(int(SKILLS[skill][1]) + (0 if castles.is_empty() else 2), (1 if skill == 0 else 2) + soldiers / 5):
			sim.train(b.id, D.Unit.MASONS)
			continue
		# With a Castle the yards only use what it leaves.
		if not castles.is_empty() and sim.sides[side].iron < 260.0 and soldiers > 24:
			continue
		if skill == 0 and soldiers + b.queue.size() >= mini(EASY_ARMY, int(sim.time / EASY_PACE)):
			continue
		for i in 1 if skill == 0 else 4 - b.queue.size():
			sim.train(b.id, _levy(have, against))

## What a yard trains next: against what it faces, and always some of each. Counts it in `have`.
func _levy(have: Dictionary, against: Dictionary) -> int:
	var n := func(t: int) -> float: return float(against.get(t, 0)) / 3.0
	var want := {D.Unit.SPEARS: 1.1, D.Unit.ARCHERS: 1.0, D.Unit.RIDERS: 0.55, D.Unit.AXES: 0.7}
	if skill > 0:
		var sharp := 1.0 if skill == 1 else 2.0
		want[D.Unit.SPEARS] += 0.45 * sharp * n.call(D.Unit.RIDERS) + 12.0 * n.call(D.Unit.ELEPHANTS) + 1.2 * n.call(D.Unit.KNIGHTS)
		want[D.Unit.ARCHERS] += 0.45 * sharp * n.call(D.Unit.AXES)
		want[D.Unit.RIDERS] += 0.35 * sharp * n.call(D.Unit.ARCHERS) + 0.3 * n.call(D.Unit.CROSSBOWS) + 0.3 * n.call(D.Unit.ARMS) + 0.15 * sharp * n.call(D.Unit.AXES) + 1.0 * n.call(D.Unit.TREBUCHET)
		want[D.Unit.AXES] += 0.4 * sharp * n.call(D.Unit.SPEARS)
	var pick := D.Unit.SPEARS
	var need := -INF
	for t: int in want:
		var s := float(want[t]) / (2.0 + int(have.get(t, 0))) * (_rng.randf_range(0.8, 1.2) if skill < 2 else 1.0)
		if s > need:
			need = s
			pick = t
	have[pick] = int(have.get(pick, 0)) + 1
	return pick

## What the Castle trains next: against what it faces, and trebuchets once there are guards for them.
func _special(sim: FeudSim, have: Dictionary, against: Dictionary, queue: Array) -> int:
	var n := func(t: int) -> float: return float(against.get(t, 0)) / 3.0
	var want := {D.Unit.ARMS: 1.2, D.Unit.CROSSBOWS: 1.0, D.Unit.KNIGHTS: 0.9, D.Unit.TREBUCHET: 0.25, D.Unit.MONKS: 0.4}
	if skill > 0:
		want[D.Unit.ARMS] += 0.12 * n.call(D.Unit.ARCHERS) + 0.1 * n.call(D.Unit.SPEARS)
		want[D.Unit.CROSSBOWS] += 0.5 * n.call(D.Unit.ARMS) + 0.3 * n.call(D.Unit.KNIGHTS)
		want[D.Unit.KNIGHTS] += 0.12 * n.call(D.Unit.ARCHERS) + 0.4 * n.call(D.Unit.CROSSBOWS) + 0.5 * n.call(D.Unit.TREBUCHET) - 0.08 * n.call(D.Unit.SPEARS)
		if _houses(sim, D.Build.TOWER).size() + _houses(sim, D.Build.CASTLE).size() > 1:
			want[D.Unit.TREBUCHET] += 0.15
		want[D.Unit.TREBUCHET] += 3.0 * n.call(D.Unit.BASTION)
		want[D.Unit.KNIGHTS] += 4.0 * n.call(D.Unit.WARWOLF)
	var pick := D.Unit.ARMS
	var need := -INF
	for t: int in want:
		var s := float(want[t]) / (1.0 + int(have.get(t, 0)) + queue.count(t)) * _rng.randf_range(0.85, 1.15)
		if s > need:
			need = s
			pick = t
	return pick

## Where the army waits: before its houses, or over a rich field of spoils on this side of the valley,
## so that masons can carry it home.
func _rally(sim: FeudSim) -> Vector2:
	if skill > 0 and sim.time > _post_at:
		_post_at = sim.time + 8.0
		var best := Vector2.INF
		var most := 140.0
		for key: Vector2i in _heaps:
			var at: Vector2 = _heaps[key][1]
			var iron := float(_heaps[key][0]) * (1.5 if _post != Vector2.INF and at.distance_to(_post) < 16.0 else 1.0)
			if iron > most and at.distance_to(_home()) < at.distance_to(FeudMap.center(FeudMap.base(side ^ 1))) + 10.0:
				most = iron
				best = at
		var strong := _sum(sim.side_units(side)) > _share(sim, _known(sim)) * 0.7
		_post = best if strong else Vector2.INF
	if _post != Vector2.INF:
		return _post
	return _home() + (FeudMap.heart(side) - _home()).normalized() * 34.0

# --- Fighting ----------------------------------------------------------------------------

func _army(sim: FeudSim, own: Array, foes: Array, known: Array) -> void:
	_raiders = _raiders.filter(func(id: int) -> bool: return sim.units.has(id))
	var army: Array = own.filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type) and not _raiders.has(c.id))
	var enemy: Array = foes.filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type))
	if skill > 0 and not _siege:
		army = _mend(sim, army, foes)
	else:
		_mending.clear()
	if army.is_empty():
		state = GATHER
		return
	_raid(sim, army, enemy)
	_strike = _strike.filter(func(id: int) -> bool: return sim.units.has(id))
	var band: Array = army.filter(func(c: FeudSim.Unit) -> bool: return _strike.has(c.id))
	var reserve: Array = army.filter(func(c: FeudSim.Unit) -> bool: return not _strike.has(c.id))
	var mine := _sum(army)
	var theirs := _share(sim, known.filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)))
	var rally := _rally(sim)
	# The war is won: everybody at their Lord, no more regrouping.
	var prey := sim.lord(foe)
	if prey != null and skill > 0 and sim.time > 480.0:
		var walls := _walls(sim, _hunted(sim, prey))
		var was := _siege
		_siege = mine > theirs * 1.4 + 300.0 + walls * 0.5 if _siege else mine > theirs * 2.2 + 600.0 + walls
		if _siege:
			if not was:
				_camp = rally
			_finish(sim, army, prey, mine)
			return
	else:
		_siege = false
	# Someone at the door? Meet them together, or not at all (unless it is their Lord).
	var intruder := Vector2.INF
	var near := 34.0
	var chief := sim.lord(side)
	for f: FeudSim.Unit in enemy:
		for b: FeudSim.Building in sim.side_buildings(side):
			if b.gap(f.pos) < near:
				near = b.gap(f.pos)
				intruder = f.pos
		if chief != null and f.pos.distance_to(chief.pos) - 12.0 < near:
			near = f.pos.distance_to(chief.pos) - 12.0
			intruder = f.pos
	if intruder != Vector2.INF:
		var guards := reserve if state == ATTACK and _mid(band).distance_to(_home()) > 95.0 else army
		var danger := _near(enemy, intruder, 30.0)
		var close := intruder.distance_to(_home()) < 45.0
		var together := skill < 2 or _near(guards, _mid(guards), 26.0) > danger * 1.05
		if (close or _sum(guards) > danger * (0.5 if skill == 0 else 0.9)) and (together or danger < 120.0 or intruder.distance_to(_home()) < 26.0):
			_send(sim, guards, intruder)
		else:
			_gather(sim, guards, rally, true)
		if guards.size() == army.size():
			state = DEFEND
			_strike = []
			return
	elif state == DEFEND:
		state = GATHER
	if state == ATTACK:
		if band.is_empty():
			state = GATHER
			_last_attack = sim.time
			return
		var mid := _mid(band)
		var here := _near(army, mid, 35.0) + _near(_allies(sim), mid, 35.0)
		var there := _near(foes, mid, 32.0) + _walls(sim, mid)
		if there > here * float([1.7, 1.1, 1.0][skill]) and there > 100.0:
			state = GATHER
			_last_attack = sim.time
			sim.order_move(_strike, rally)
			_strike = []
			return
		target = _target(sim, mid, mine, theirs)
		if skill == 2:
			# Stragglers catch up before the band goes on: it arrives as one.
			var apart: Array = band.filter(func(c: FeudSim.Unit) -> bool: return c.pos.distance_to(mid) > 22.0 and c.foe == 0)
			if apart.size() * 3 > band.size() and there < 60.0:
				sim.order_move(_ids(band.filter(func(c: FeudSim.Unit) -> bool: return c.foe == 0)), mid, true)
				_gather(sim, reserve, rally, false)
				return
		_send(sim, band, target)
		# Fresh men follow as a group, never one by one (an easy bot does just that).
		if intruder == Vector2.INF and _near(reserve, rally, 22.0) > (0.0 if skill == 0 else _wave(sim) * 0.4):
			for c: FeudSim.Unit in reserve:
				if c.pos.distance_to(rally) < 22.0:
					_strike.append(c.id)
		_gather(sim, reserve, rally, false)
		return
	var patience := clampf((sim.time - _last_attack - 240.0) / 300.0, 0.0, 0.5)
	var ready := _near(army, rally, 25.0)
	if sim.time > float(PEACE[skill]) and ready > _wave(sim) and ready > theirs * (float(SKILLS[skill][3]) - patience) * lerpf(1.0, 0.8, clampf((sim.time - 600.0) / 600.0, 0.0, 1.0)) + 80.0:
		state = ATTACK
		_strike = _ids(army.filter(func(c: FeudSim.Unit) -> bool: return c.pos.distance_to(rally) < 25.0))
		return
	_gather(sim, army, rally, false)

func _wave(sim: FeudSim) -> float:
	return lerpf(WAVE[skill], BIG_WAVE[skill], clampf((sim.time - float(PEACE[skill])) / 600.0, 0.0, 1.0))

## Everybody gathers at the camp, marches as one, and hunts him down.
func _finish(sim: FeudSim, army: Array, prey: FeudSim.Unit, mine: float) -> void:
	state = ATTACK
	_strike = _ids(army)
	var prize := prey.id
	target = _hunted(sim, prey)
	var seen := sim.spots(side, prey)
	if _camp != Vector2.INF:
		if _near(army, _camp, 28.0) < mine * 0.7:
			_gather(sim, army, _camp, false)
			return
		_camp = Vector2.INF
	var far: Array = []
	for c: FeudSim.Unit in army:
		if c.pos.distance_to(target) >= 26.0:
			far.append(c)
		elif not seen:   # not here after all: what stands here goes, then on
			far.append(c)
		else:
			if c.orders.is_empty() or int(c.orders[0].do) != Do.ATTACK or int(c.orders[0].target) != prize:
				sim.order_attack([c.id], prize)
	_send(sim, far, target)

## The badly hurt who are worth it go home to be patched up; the others are returned.
func _mend(sim: FeudSim, army: Array, foes: Array) -> Array:
	var yards := sim.side_buildings(side).filter(func(b: FeudSim.Building) -> bool: return b.done() and D.TRAINS.has(b.type))
	if yards.is_empty() or sim.sides[side].food < 60.0 and sim.sides[side].iron < 20.0:
		_mending.clear()
		return army
	var fit: Array = []
	for c: FeudSim.Unit in army:
		var share := c.hp / c.hp_max
		if share > 0.9 or not _mending.has(c.id) and (share > 0.4 or float(c.data().iron) < 60.0):
			_mending.erase(c.id)
			fit.append(c)
			continue
		var best: FeudSim.Building = null
		for b: FeudSim.Building in yards:
			if best == null or b.pos.distance_to(c.pos) < best.pos.distance_to(c.pos):
				best = b
		# Far off, cornered, or the yard itself is under attack: better to fight.
		if best.gap(c.pos) > 120.0 or c.foe != 0 and float(c.data().speed) < 3.5 or not _safe(foes, best.pos):
			_mending.erase(c.id)
			fit.append(c)
			continue
		_mending[c.id] = true
		if best.gap(c.pos) > D.MEND_NEAR - 1.0 and (c.orders.is_empty() or int(c.orders[0].do) != Do.MOVE):
			sim.order_move([c.id], best.pos + (c.pos - best.pos).normalized() * (best.size.x + 4.0))
	return fit

## Where it believes their Lord is.
func _hunted(sim: FeudSim, prey: FeudSim.Unit) -> Vector2:
	if sim.spots(side, prey):
		return prey.pos
	if _prey_at != Vector2.INF and not sim.sees(side, _prey_at):
		return _prey_at
	var base := FeudMap.center(FeudMap.base(foe))
	if not sim.been(side, base):
		return base
	# Not where he was: house by house, for without any he is seen from everywhere.
	var best := Vector2.INF
	for b: FeudSim.Building in _houses(sim):
		if b.side == foe and (best == Vector2.INF or b.pos.distance_to(base) < best.distance_to(base)):
			best = b.pos
	if best != Vector2.INF:
		return best
	# And where nobody has looked for a while.
	while _look_at == Vector2.INF or sim.sees(side, _look_at):
		_look_at = (base + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(10.0, 90.0)).clamp(Vector2(8, 8), FeudMap.SIZE - Vector2(8, 8))
		_tries += 1
		if _tries % 20 == 0:
			break
	return _look_at

func _sum(list: Array) -> float:
	return list.reduce(func(t: float, c: FeudSim.Unit) -> float: return t + worth(c), 0.0)

## What one realm of theirs is worth: an ally sees to the others.
func _share(sim: FeudSim, list: Array) -> float:
	return _sum(list) / (sim.sides.size() / 2)

func _allies(sim: FeudSim) -> Array:
	if sim.sides.size() <= 2:
		return []
	return sim.units.values().filter(func(c: FeudSim.Unit) -> bool: return c.side != side and (c.side ^ side) & 1 == 0)

## Closer to an ally's home than to its own: that land is his.
func _allied(sim: FeudSim, p: Vector2) -> bool:
	for s in range(side & 1, sim.sides.size(), 2):
		if s != side and FeudMap.center(FeudMap.base(s)).distance_to(p) < _home().distance_to(p):
			return true
	return false

func _mid(list: Array) -> Vector2:
	var m := Vector2.ZERO
	for c: FeudSim.Unit in list:
		m += c.pos / list.size()
	return m if not list.is_empty() else _home()

func _gather(sim: FeudSim, list: Array, at: Vector2, away: bool) -> void:
	for c: FeudSim.Unit in list:
		if c.pos.distance_to(at) > 18.0 and (away or c.foe == 0) and (c.orders.is_empty() or (c.orders[0].get("pos", at) as Vector2).distance_to(at) > 18.0):
			sim.order_move([c.id], at + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * 10.0, not away)

func _ids(list: Array) -> Array:
	return list.map(func(c: FeudSim.Unit) -> int: return c.id)

func _walls(sim: FeudSim, at: Vector2) -> float:
	var sum := 0.0
	for b: FeudSim.Building in _houses(sim):
		if float(b.data().dps) > 0.0 and b.done() and b.gap(at) < float(b.data().range) + 4.0:
			sum += 110.0 if b.type == D.Build.TOWER else 450.0
	return sum

## Outlying mines and farms first; the Lord once his army is gone.
func _target(sim: FeudSim, mid: Vector2, mine: float, theirs: float) -> Vector2:
	var lord := sim.lord(foe)
	var bold := clampf((sim.time - 480.0) / 600.0, 0.0, 1.0)   # late in a war half a chance will do
	if lord != null and mine > theirs * lerpf(2.0, 1.3, bold) + lerpf(300.0, 150.0, bold):
		return _hunted(sim, lord)
	var best := _hunted(sim, lord) if lord != null else FeudMap.heart(side)
	var score := INF
	var foe_home := FeudMap.center(FeudMap.base(foe))
	for b: FeudSim.Building in _houses(sim):
		var s := b.pos.distance_to(mid) - b.pos.distance_to(foe_home) * 0.35
		if s < score:
			score = s
			best = b.pos
	return best

## Sends those not already on their way there.
func _send(sim: FeudSim, army: Array, to: Vector2) -> void:
	var late: Array = []
	for c: FeudSim.Unit in army:
		if c.foe != 0 or c.burn.x >= 0:
			continue
		if c.orders.is_empty() or int(c.orders[0].do) != Do.FIGHT or (c.orders[0].pos as Vector2).distance_to(to) > 16.0:
			if c.pos.distance_to(to) > 7.0:
				late.append(c.id)
	if not late.is_empty():
		sim.order_move(late, to, true)

## Six riders go round the fight and burn a farm.
func _raid(sim: FeudSim, army: Array, enemy: Array) -> void:
	if not bool(SKILLS[skill][4]):
		return
	if _raiders.is_empty():
		if sim.time < _raid_next:
			return
		var riders := army.filter(func(c: FeudSim.Unit) -> bool: return c.type == D.Unit.RIDERS and c.hp > c.hp_max * 0.6)
		if riders.size() < 6 or state == DEFEND:
			return
		_raiders = _ids(riders.slice(0, 6))
		for id: int in _raiders:
			for i in range(army.size() - 1, -1, -1):
				if (army[i] as FeudSim.Unit).id == id:
					army.remove_at(i)
		_raid_next = sim.time + 90.0
	var lead: FeudSim.Unit = sim.units[_raiders[0]]
	var danger := 0.0
	for f: FeudSim.Unit in enemy:
		if f.pos.distance_to(lead.pos) < 18.0:
			danger += worth(f) * D.versus(f.type, D.Unit.RIDERS)
	if danger > 50.0 * _raiders.size() or _raiders.size() < 3:
		sim.order_move(_raiders, _rally(sim))
		_raiders = []
		return
	if lead.burn.x >= 0 or lead.foe != 0 or (not lead.orders.is_empty() and int(lead.orders[0].do) == Do.FIGHT):
		return
	var best := Vector2.INF
	var score := INF
	for f: Vector2i in sim.fields:
		var farm: FeudSim.Building = sim.buildings[sim.fields[f]]
		if (farm.side ^ side) & 1 == 0 or not sim.knows(side, farm):
			continue
		var p := FeudMap.block_center(f)
		var s := p.distance_to(lead.pos) + _near(enemy, p, 24.0) * 0.4 + _walls(sim, p) * 0.5
		if s < score:
			score = s
			best = p
	if best == Vector2.INF:   # nothing known yet: ride and look
		best = (FeudMap.center(FeudMap.base(foe)) + Vector2.from_angle(_rng.randf() * TAU) * 38.0).clamp(Vector2(8, 8), FeudMap.SIZE - Vector2(8, 8))
	sim.order_move(_raiders, best, true)
