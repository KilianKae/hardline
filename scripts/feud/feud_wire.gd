class_name FeudWire
extends RefCounted
## How the host's war reaches the others. One Sender per team turns every step into a message
## (Proto.F_STEP) with only what that team may see and what has changed since the last one; a
## client's Receiver writes it into its own FeudSim, a `replica` that never steps itself. The
## messages are reliable and in order, so each builds on the one before; a `full` one starts over.
##
## bytes: men who came into sight, men who changed (ten bytes each: _pack), men gone from sight.
## rest: [full, events, houses, house numbers, houses gone, spoils, spoils gone, zones or null,
## realms, orders of the realms people play from afar, tiles cleared [tile, what it was, by whom],
## what is left of tiles in work]. Trees and stones felled out of sight are told once somebody looks.

const D = preload("res://scripts/feud/feud_data.gd")
const Do = FeudSim.Do
const Ev = FeudSim.Ev

enum { MOVING = 1, WORKING = 2, AIR = 4, INSIDE = 8, MENDING = 16, BUFF = 32, ACT = 64, BURN = 128, FIGHTING = 256, BUSY = 512, FOE = 1024, RANK = 2048, CHOP = 8192 }

static func _pack(c: FeudSim.Unit) -> int:
	var flags := int(c.moving) * MOVING | int(c.working) * WORKING | int(c.air > 0.0) * AIR | int(c.inside != 0) * INSIDE | int(c.mending) * MENDING \
		| int(c.buff > 0.0) * BUFF | int(not c.act.is_empty()) * ACT | int(c.burn.x >= 0) * BURN | int(c.fighting > 0.0) * FIGHTING \
		| int(not c.orders.is_empty()) * BUSY | int(c.foe != 0) * FOE | c.rank * RANK | int(c.chop.x >= 0) * CHOP
	var turn := int(c.dir.angle() / TAU * 256.0 + 256.5) & 255
	var hp := clampi(ceili(c.hp / c.hp_max * 255.0), 1, 255)
	return int(c.pos.x * 100.0) | int(c.pos.y * 100.0) << 16 | turn << 32 | hp << 40 | flags << 48

class Sender:
	var team := 0            # -1: sees everything (the war is over)
	var _men := {}           # id -> what was sent last
	var _houses := {}        # id -> [the slow row, the numbers]
	var _piles := {}
	var _zones := []
	var _orders := {}
	var _bare := 0           # how many of sim.cleared were looked at,
	var _hidden := []        # and those of them the team has not seen yet
	var _left := {}          # tile -> what was sent of sim.worked
	var _fresh := true

	func _init(whose: int) -> void:
		team = whose

	func _sees(sim: FeudSim, p: Vector2) -> bool:
		return team < 0 or sim.sees(team, p)

	func _shown(sim: FeudSim, e: Array) -> bool:
		if team < 0 or not e[1] is Vector2 or sim.sees(team, e[1]):
			return true
		match int(e[0]):
			Ev.BELL, Ev.LORD: return true
			Ev.TRAINED: return D.UNITS[int(e[3])].has("great")
			Ev.VOLLEY, Ev.RAIN: return sim.sees(team, e[2])
		return false

	## `away`: the sides played by people at other machines.
	func step(sim: FeudSim, away: Array) -> Array:
		var full := _fresh
		_fresh = false
		var came := StreamPeerBuffer.new()
		var moved := StreamPeerBuffer.new()
		var gone := StreamPeerBuffer.new()
		var n := [0, 0, 0]
		var orders := []
		for c: FeudSim.Unit in sim.units.values():
			if team >= 0 and not sim.spots(team, c):
				continue
			var now := FeudWire._pack(c)
			var was: Variant = _men.get(c.id)
			if was == null:
				came.put_u16(c.id)
				came.put_u8(c.type)
				came.put_u8(c.side)
				n[0] += 1
			if was == null or int(was) != now:
				moved.put_u16(c.id)
				moved.put_64(now)
				n[1] += 1
				_men[c.id] = now
			if (full or was == null or (sim.ticks + c.id) % 3 == 0) and away.has(c.side):
				var row := _order_row(sim, c)
				if _orders.get(c.id) != row:
					_orders[c.id] = row
					orders.append(row)
		for id: int in _men.keys():
			if not sim.units.has(id) or team >= 0 and not sim.spots(team, sim.units[id]):
				_men.erase(id)
				_orders.erase(id)
				gone.put_u16(id)
				n[2] += 1
		var out := StreamPeerBuffer.new()
		var parts := [came, moved, gone]
		for i in 3:
			out.put_u16(n[i])
			out.put_data((parts[i] as StreamPeerBuffer).data_array)
		var rows := []
		var numbers := PackedFloat32Array()
		var razed := PackedInt32Array()
		for b: FeudSim.Building in sim.buildings.values():
			if team >= 0 and not sim.knows(team, b) or _houses.has(b.id) and (sim.ticks + b.id) % 2 != 0:
				continue
			var own := team < 0 or b.side & 1 == team
			var row := _house_row(b, own)
			var nums := PackedFloat32Array([b.id, ceilf(b.hp), snappedf(b.progress, 0.004), snappedf(b.train, 0.01) if own else 0.0, float(b.rung)])
			var old: Array = _houses.get(b.id, [null, null])
			if old[0] != row:
				rows.append(row)
			if old[1] != nums:
				numbers.append_array(nums)
			_houses[b.id] = [row, nums]
		for id: int in _houses.keys():
			if not sim.buildings.has(id):
				_houses.erase(id)
				razed.append(id)
		var piles := []
		var taken := PackedInt32Array()
		if full or sim.ticks % 3 == 0:
			var live := {}
			for p: Dictionary in sim.spoils:
				if team >= 0 and not sim.been(team, p.pos):
					continue
				live[p.id] = true
				var row := [p.id, p.pos, ceili(p.iron), p.seed]
				if _piles.get(p.id) != row:
					_piles[p.id] = row
					piles.append(row)
			for id: int in _piles.keys():
				if not live.has(id):
					_piles.erase(id)
					taken.append(id)
		var zones := []
		for z: Dictionary in sim.zones:
			if team < 0 or int(z.side) & 1 == team or sim.sees(team, z.pos):
				zones.append([z.kind, z.pos, z.r, z.side, z.from, z.to])
		var new_zones: Variant = null
		if full or zones != _zones:
			_zones = zones
			new_zones = zones
		var events := [] if team < 0 else sim.events.filter(func(e: Array) -> bool: return int(e[0]) != Ev.CLEARED and _shown(sim, e))   # -1: they have been told
		_hidden.append_array(sim.cleared.slice(_bare))
		_bare = sim.cleared.size()
		var bare := _hidden.filter(func(e: Array) -> bool: return _sees(sim, FeudMap.center(e[0])))
		if not bare.is_empty():
			_hidden = _hidden.filter(func(e: Array) -> bool: return not bare.has(e))
		var left := []
		if full or sim.ticks % 5 == 0:
			for t: Vector2i in sim.worked:
				var n_left := ceili(sim.worked[t])
				if _left.get(t) != n_left and _sees(sim, FeudMap.center(t)):
					_left[t] = n_left
					left.append([t, n_left])
		return [Proto.F_STEP, sim.ticks, out.data_array, [full, events, rows, numbers, razed, piles, taken, new_zones, _realms(sim) if full or sim.ticks % 3 == 1 else [], orders, bare, left]]

	func _order_row(sim: FeudSim, c: FeudSim.Unit) -> Array:
		var list := []
		for o: Dictionary in c.orders.slice(0, 12):
			list.append([o.do, o.get("pos", c.pos), int(o.get("target", o.get("build", 0))), o.get("tile", Vector2i.ZERO), o.get("radius", 0.0), o.get("what", 0)])
		return [c.id, roundi((sim.time + c.hush) * 10.0) if c.hush > 0.0 else 0, roundi((sim.time + c.rest) * 10.0) if c.rest > 0.0 else 0, list]

	func _house_row(b: FeudSim.Building, own: bool) -> Array:
		var blocks := PackedInt32Array()
		for f in b.fields:
			blocks.append(f.y * FeudMap.BW + f.x)
		var loops := PackedByteArray()
		if own:
			for l in b.loops:
				loops.append(int(l))
		return [b.id, b.side, b.type, b.tile, blocks, PackedInt32Array(b.queue) if own else PackedInt32Array(), loops,
			b.rally if own and b.rally != Vector2.INF else Vector2.ZERO, own and b.again]

	func _realms(sim: FeudSim) -> Array:
		var out := []
		for s in sim.sides:
			if team >= 0 and s.id & 1 != team:
				out.append(s.lost)
				continue
			var mask := 0
			for t: int in s.auto:
				mask |= int(s.auto[t]) << t
			out.append(PackedFloat32Array([float(s.lost), s.iron, s.food, s.iron_in, s.food_in, s.trade, s.iron_out, s.food_out, s.iron_want, s.food_want,
				s.upkeep, s.spoils_in, float(s.hungry), mask, s.craft[0], s.craft[1], s.craft[2], s.stats.killed, s.stats.spoils, s.wood_in]))
		return out

class Receiver:
	var sim: FeudSim
	var _piles := {}

	func _init(copy: FeudSim) -> void:
		sim = copy

	func apply(tick: int, bytes: PackedByteArray, rest: Array) -> void:
		sim.ticks = tick
		sim.time = tick * FeudSim.DT
		var full: bool = rest[0]
		var old_men := sim.units.duplicate() if full else {}
		var old_houses := sim.buildings.duplicate() if full else {}
		for row: Array in rest[2]:
			_house(row)
			old_houses.erase(int(row[0]))
		for id: int in Array(rest[4]) + old_houses.keys():
			if sim.buildings.has(id):
				sim._remove_building(sim.buildings[id])
		var nums: PackedFloat32Array = rest[3]
		for i in range(0, nums.size() - 4, 5):
			var b: FeudSim.Building = sim.buildings.get(int(nums[i]))
			if b != null:
				if nums[i + 1] < b.hp and b.done():
					b.hurt = 4.0
				b.hp = nums[i + 1]
				b.progress = 1.0 if nums[i + 2] > 0.999 else nums[i + 2]
				b.train = nums[i + 3]
				b.rung = nums[i + 4] > 0.5
		for b: FeudSim.Building in sim.buildings.values():
			b.hurt = maxf(0.0, b.hurt - FeudSim.DT)
		var p := StreamPeerBuffer.new()
		p.data_array = bytes
		for i in p.get_u16():
			var id := p.get_u16()
			var type := p.get_u8()
			var side := p.get_u8()
			old_men.erase(id)
			if not sim.units.has(id):
				sim._next = id
				sim.add_unit(side, type, Vector2.ZERO).hp = -1.0
		for i in p.get_u16():
			var id := p.get_u16()
			var packed := p.get_64()
			if sim.units.has(id):
				_man(sim.units[id], packed)
		for i in p.get_u16():
			sim.units.erase(p.get_u16())
		for id: int in old_men:
			sim.units.erase(id)
		if full:
			_piles.clear()
		for row: Array in rest[5]:
			_piles[row[0]] = {"id": row[0], "pos": row[1], "iron": float(row[2]), "seed": row[3]}
		for id: int in rest[6]:
			_piles.erase(id)
		sim.spoils = _piles.values()
		if rest[7] != null:
			sim.zones = (rest[7] as Array).map(func(z: Array) -> Dictionary: return {"kind": z[0], "pos": z[1], "r": z[2], "side": z[3], "from": z[4], "to": z[5]})
		_realms(rest[8])
		for row: Array in rest[9]:
			if sim.units.has(int(row[0])):
				_orders(sim.units[int(row[0])], row)
		sim.events = rest[1]
		for e: Array in rest[10]:
			var t: Vector2i = e[0]
			sim.worked.erase(t)
			if sim.map.at(t) != FeudMap.GRASS:
				sim.map.clear(t)
				sim.events.append([Ev.CLEARED, FeudMap.center(t), e[2], t, e[1]])
		for e: Array in rest[11]:
			sim.worked[e[0]] = float(e[1])
		for e: Array in sim.events:
			_event(e)
		_age()
		if sim.fog and (full or tick % 3 == 0):
			for t in 2 if full else 1:
				sim._watch(t if full else tick / 3 % 2)
		sim._sort_cells()

	## What only counts down, between the messages that would say so.
	func _age() -> void:
		for c: FeudSim.Unit in sim.units.values():
			if c.hush > 0.0 or c.rest > 0.0 or c.air > 0.0 or c.wind > 0.0:
				c.hush = maxf(0.0, c.hush - FeudSim.DT)
				c.rest = maxf(0.0, c.rest - FeudSim.DT)
				c.air = maxf(0.01, c.air - FeudSim.DT) if c.air > 0.0 else 0.0
				if c.wind > 0.0:
					c.wind += FeudSim.DT
					if c.wind > 1.2:   # the blow never fell
						c.wind = 0.0

	func _man(c: FeudSim.Unit, packed: int) -> void:
		var at := Vector2(packed & 0xFFFF, (packed >> 16) & 0xFFFF) * 0.01
		var flags := (packed >> 48) & 0xFFFF
		c.pos = at
		c.dir = Vector2.from_angle(((packed >> 32) & 255) * TAU / 256.0)
		c.hp = c.hp_max * ((packed >> 40) & 255) / 255.0
		c.moving = flags & MOVING != 0
		c.working = flags & WORKING != 0
		c.air = 0.0 if flags & AIR == 0 else (c.air if c.air > 0.0 else D.TOSS)
		c.inside = 0
		if flags & INSIDE != 0:
			for b in sim.side_buildings(c.side, D.Build.KEEP):
				c.inside = b.id
		c.mending = flags & MENDING != 0
		c.buff = float(flags & BUFF != 0)
		c.act = {"far": true} if flags & ACT != 0 else {}
		c.burn = Vector2i.ZERO if flags & BURN != 0 else Vector2i(-1, -1)
		c.fighting = float(flags & FIGHTING != 0)
		c.foe = -1 if flags & FOE != 0 else 0
		c.rank = (flags / RANK) & 3
		c.chop = _growth_by(c) if flags & CHOP != 0 else Vector2i(-1, -1)
		c.work_at = FeudMap.center(c.chop) if c.chop.x >= 0 else c.work_at
		if flags & BUSY == 0:
			if not (c.wind > 0.0):
				c.orders = []
		elif c.orders.is_empty():   # what it is follows
			c.orders = [{"do": Do.IDLE, "pos": at}]

	## The trees or stones he is working on: the nearest ones ahead of him.
	func _growth_by(c: FeudSim.Unit) -> Vector2i:
		var best := Vector2i(-1, -1)
		var near := INF
		var ahead := c.pos + c.dir * 2.0
		for t in sim.growth(ahead, 3.0, D.Take.TREES | D.Take.STONES):
			var d := FeudMap.center(t).distance_squared_to(ahead)
			if d < near:
				near = d
				best = t
		return best

	func _orders(c: FeudSim.Unit, row: Array) -> void:
		c.hush = maxf(0.0, row[1] * 0.1 - sim.time)
		c.rest = maxf(0.0, row[2] * 0.1 - sim.time)
		c.orders = (row[3] as Array).map(func(o: Array) -> Dictionary: return {"do": o[0], "pos": o[1], "target": o[2], "build": o[2], "tile": o[3], "radius": o[4], "what": o[5]})

	func _house(row: Array) -> void:
		var id := int(row[0])
		var b: FeudSim.Building = sim.buildings.get(id)
		if b == null:
			sim._next = id
			b = sim._add_building(row[1], row[2], row[3])
		for f in b.fields:
			sim.fields.erase(f)
		b.fields.clear()
		for i: int in row[4]:
			var f := Vector2i(i % FeudMap.BW, i / FeudMap.BW)
			b.fields.append(f)
			sim.fields[f] = id
		b.queue.assign(Array(row[5]))
		b.loops.assign(Array(row[6]).map(func(l: int) -> bool: return l != 0))
		b.rally = row[7] if row[7] != Vector2.ZERO else Vector2.INF
		b.again = row[8]

	func _realms(rows: Array) -> void:
		for i in mini(rows.size(), sim.sides.size()):
			var s := sim.sides[i]
			if rows[i] is bool:
				s.lost = rows[i]
				continue
			var v: PackedFloat32Array = rows[i]
			s.lost = v[0] > 0.5
			s.iron = v[1]
			s.food = v[2]
			s.iron_in = v[3]
			s.food_in = v[4]
			s.trade = int(v[5])
			s.iron_out = v[6]
			s.food_out = v[7]
			s.iron_want = v[8]
			s.food_want = v[9]
			s.upkeep = v[10]
			s.spoils_in = v[11]
			s.hungry = v[12] > 0.5
			for t: int in s.auto:
				s.auto[t] = (int(v[13]) >> t) & 1 == 1
			for k in 3:
				s.craft[k] = int(v[14 + k])
			s.stats.killed = v[17]
			s.stats.spoils = v[18]
			s.wood_in = v[19]

	func _event(e: Array) -> void:
		match int(e[0]):
			Ev.BURNT: sim.scorched[e[3]] = sim.time + D.SCORCH
			Ev.RAISE, Ev.BLOW:
				var c := sim.lord(int(e[2]))
				if c != null:   # so that everybody sees where the sword will fall
					c.wind = 0.1 if int(e[0]) == Ev.RAISE else 0.0
					if int(e[0]) == Ev.RAISE:
						c.orders = [{"do": Do.BLOW, "pos": e[1]}]
