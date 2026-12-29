extends SceneTree
## How Feudline's companies find their way and get along on it: marches, fords, a crowded town,
## groups crossing, many on one foe, orders into the river. Prints numbers, and fails when they
## get worse than the limits.
##
##   $GODOT --headless --path . -s res://tests/feud_path_test.gd

const D = preload("res://scripts/feud/feud_data.gd")
const U = D.Unit
var fails := 0

func ok(good: bool, what: String) -> void:
	if not good:
		fails += 1
	print("[feud-path] %s %s" % ["OK  " if good else "FAIL", what])

func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	march()
	ford()
	town()
	cross()
	ring()
	river()
	yard()
	print("[feud-path] %s, %d ms" % ["all passed" if fails == 0 else "%d FAILED" % fails, Time.get_ticks_msec() - t0])
	quit(0 if fails == 0 else 1)

func fresh() -> FeudSim:
	var sim := FeudSim.new()
	sim.start(3)
	for s in 2:   # the Lords stay out of it
		sim.lord(s).pos = Vector2(6, 6) if s == 0 else FeudMap.SIZE - Vector2(6, 6)
		sim.lord(s).post = sim.lord(s).pos
	return sim

func band(sim: FeudSim, at: Vector2, types: Array, side := 0) -> Array:
	var ids := []
	for i in types.size():
		var p := at + Vector2((i / 5) * -5.6, (i % 5 - 2) * 5.6)
		ids.append(sim.add_company(side, types[i], FeudMap.center(sim.map.open_tile(FeudMap.tile(p), at))).id)
	return ids

func mix(n: int) -> Array:
	var out := []
	for i in n:
		out.append([U.SPEARS, U.ARCHERS, U.SPEARS, U.RIDERS][i % 4])
	return out

## Runs until everyone stands (or the limit), measuring. late: arrival over the undisturbed time.
func watch(sim: FeudSim, ids: Array, limit: float) -> Dictionary:
	var m := {"walls": 0, "overlap": 0.0, "turn": 0.0, "way": 0.0, "last": 0.0, "late": 0.0, "home": 0, "jitter": 0.0}
	var ideal := {}
	var at := {}
	var head := {}
	var done := {}
	for id: int in ids:
		var c: FeudSim.Company = sim.companies[id]
		var way := sim.map.path(c.pos, c.orders[0].pos, c.data().horse)
		var from := c.pos
		var t := 0.0
		for p in way:
			for i in 20:
				t += from.distance_to(p) / 20.0 / (float(c.data().speed) * sim.map.pace(FeudMap.tile(from.lerp(p, i / 20.0)), c.data().horse))
			from = p
		ideal[id] = t
		at[id] = c.pos
	var start := sim.time
	var n := 0
	while sim.time < start + limit:
		sim.step()
		for i in ids.size():
			var c: FeudSim.Company = sim.companies[ids[i]]
			var d: Vector2 = c.pos - at[c.id]
			at[c.id] = c.pos
			if sim.map.solid(FeudMap.tile(c.pos)):
				m.walls += 1
			m.way += d.length()
			if d.length() > 0.08:
				if head.has(c.id):
					m.turn += absf((head[c.id] as Vector2).angle_to(d))
				head[c.id] = d
			if c.orders.is_empty() and not done.has(c.id):
				done[c.id] = sim.time - start
				m.last = sim.time - start
				m.late = maxf(m.late, m.last - ideal[c.id])
			for j in range(i + 1, ids.size()):
				var o: FeudSim.Company = sim.companies[ids[j]]
				var need: float = (float(c.data().radius) + float(o.data().radius)) * 0.6
				if c.pos.distance_to(o.pos) < need:
					m.overlap += 1.0
		n += 1
		if done.size() == ids.size():
			break
	m.home = done.size()
	m.overlap /= n * ids.size()
	m.turn = m.turn / m.way * 100.0
	for i in 30:   # let them settle, then they should stand still
		sim.step()
	for id: int in ids:
		at[id] = sim.companies[id].pos
	for i in 50:
		sim.step()
		for id: int in ids:
			m.jitter += at[id].distance_to(sim.companies[id].pos) / ids.size()
			at[id] = sim.companies[id].pos
	return m

func tell(name: String, m: Dictionary, n: int, late: float) -> void:
	ok(m.home == n and m.walls == 0 and m.late < late and m.turn < 28.0 and m.overlap < 0.12 and m.jitter < 2.5,
		"%-22s %d/%d there, last at %.0f s (%.0f late), %d ticks in walls, overlap %.3f, turning %.1f rad/100 m, fidget %.2f m" % [name, m.home, n, m.last, m.late, m.walls, m.overlap, m.turn, m.jitter])

func march() -> void:
	for n in [8, 24]:
		var sim := fresh()
		var ids := band(sim, Vector2(62, 88), mix(n))
		sim.order_move(ids, Vector2(150, 56))
		tell("march of %d" % n, watch(sim, ids, 120.0), n, 9.0 if n < 10 else 18.0)
	var sim := fresh()
	var ids := band(sim, Vector2(50, 100), mix(12))
	sim.order_move(ids, Vector2(60, 40))
	tell("through woods, 12", watch(sim, ids, 90.0), 12, 10.0)

func ford() -> void:
	var sim := fresh()
	var ids := band(sim, Vector2(84, 72), mix(20))
	sim.order_move(ids, Vector2(144, 72), true)
	tell("over a ford, 20", watch(sim, ids, 90.0), 20, 16.0)

func town() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	for p: Vector2 in [Vector2(14, -10), Vector2(14, 2), Vector2(14, 14), Vector2(26, -6), Vector2(26, 8), Vector2(2, 16), Vector2(2, -16), Vector2(-14, 4)]:
		var type := D.Build.YARD if p.x == 14 else D.Build.FARM
		var t := sim.snap(type, home + p)
		if sim.why_not(0, type, t) == "":
			sim._add_building(0, type, t).progress = 1.0
	var ids := band(sim, home + Vector2(-12, 20), mix(10))
	sim.order_move(ids, home + Vector2(44, -4))
	tell("out of a town, 10", watch(sim, ids, 60.0), 10, 9.0)

func cross() -> void:
	var sim := fresh()
	var a := band(sim, Vector2(60, 98), mix(10))
	var b := band(sim, Vector2(104, 98), mix(10))
	sim.order_move(a, Vector2(100, 98))
	sim.order_move(b, Vector2(56, 98))
	tell("two groups crossing", watch(sim, a + b, 60.0), 20, 8.0)
	# And one walks through friends who stand there.
	sim = fresh()
	b = band(sim, Vector2(84, 98), mix(15))
	for i in 20:
		sim.step()
	a = band(sim, Vector2(56, 98), mix(5))
	sim.order_move(a, Vector2(104, 98))
	tell("through friends, 5", watch(sim, a, 60.0), 5, 7.0)

func ring() -> void:
	var sim := fresh()
	var foe := sim.add_company(1, U.SPEARS, Vector2(84, 98))
	foe.hp_max = 1e6
	foe.hp = 1e6
	var ids := band(sim, Vector2(60, 98), [U.SPEARS, U.SPEARS, U.SPEARS, U.SPEARS, U.SPEARS, U.SPEARS, U.SPEARS, U.SPEARS])
	sim.order_attack(ids, foe.id)
	for i in 160:
		sim.step()
	var on := 0
	for id: int in ids:
		if sim.companies.has(id) and sim.companies[id].fighting > 0.6:
			on += 1
	ok(on >= 5, "around one foe: %d of 8 strike" % on)

## Houses built round a spot: whoever stands there gets out, and so do those trained inside.
func yard() -> void:
	var sim := fresh()
	var mid := Vector2i(42, 49)
	var c := sim.add_company(0, U.SPEARS, FeudMap.center(mid))
	for t: Vector2i in [Vector2i(-4, -1), Vector2i(2, -1), Vector2i(-1, -4), Vector2i(-1, 2), Vector2i(-5, -5), Vector2i(2, -5), Vector2i(-5, 3), Vector2i(2, 3)]:
		sim._add_building(0, D.Build.FARM, mid + t).progress = 1.0
	ok(sim.map.is_open(FeudMap.tile(c.pos)), "nobody stays walled in")
	sim._muster(sim.side_buildings(0, D.Build.FARM)[1], U.RIDERS)
	var all := true
	for o: FeudSim.Company in sim.side_companies(0):
		all = all and (o.type == U.LORD or sim.map.is_open(FeudMap.tile(o.pos)))
	ok(all, "nobody is trained into a walled-in yard")

func river() -> void:
	var sim := fresh()
	var ids := band(sim, Vector2(80, 72), mix(12))
	var to := Vector2(FeudMap.river_x(24) * 2.0 - 7.0, 48)   # on the bank: half the ranks would swim
	sim.order_move(ids, to)
	var m := watch(sim, ids, 60.0)
	var far := 0.0
	var near := INF
	for i in ids.size():
		var p: Vector2 = sim.companies[ids[i]].pos
		far = maxf(far, p.distance_to(to))
		for j in i:
			near = minf(near, p.distance_to(sim.companies[ids[j]].pos))
	tell("to the river bank, 12", m, 12, 12.0)
	ok(far < 26.0 and near > 2.8, "they stand together on this side: the farthest %.0f m off, no closer than %.1f m" % [far, near])
