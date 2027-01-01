extends SceneTree
## Feudline's network parts without a network: bots fight 2 v 2 in the fog while each team's
## FeudWire messages, encoded and decoded as Proto does, fill in a copy. The copies must match what
## the team may see and hold nothing else. Then FeudOrders: who may order what; and the team rules.
##
##   $GODOT --headless --path . -s res://tests/feud_net_test.gd [-- --minutes=7]

const D = preload("res://scripts/feud/feud_data.gd")
const Op = FeudOrders.Op
var _bad := 0
var _n := 0

func ok(good: bool, what: String) -> void:
	_n += 1
	_bad += int(not good)
	print("[feud-net] %s %s" % ["OK  " if good else "FAIL", what])

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var minutes := 7.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--minutes="):
			minutes = a.get_slice("=", 1).to_float()
	_copies(minutes)
	_orders()
	_teams()
	print("[feud-net] %s" % ("all %d passed" % _n if _bad == 0 else "%d of %d FAILED" % [_bad, _n]))
	quit(int(_bad > 0))

func _through(msg: Array) -> Array:
	return _open(Proto.encode(msg))

func _open(raw: PackedByteArray) -> Array:
	var got: Variant = Proto.decode(raw)
	return got if got is Array else []

func _copies(minutes: float) -> void:
	var sim := FeudSim.new()
	sim.start(5, 1, 2)
	sim.hide()
	var bots := range(4).map(func(s: int) -> FeudBot: return FeudBot.new(s, 2, 50 + s))
	var copies := []
	var wires := []
	var ends := []
	for t in 2:
		var c := FeudSim.new()
		c.start_replica(1, 2, true)
		copies.append(c)
		wires.append(FeudWire.Sender.new(t))
		ends.append(FeudWire.Receiver.new(c))
	var bytes := [0, 0]
	var top := 0
	var wrong := {}
	var checks := 0
	var undecoded := 0
	var ms := 0
	while sim.time < minutes * 60.0 and sim.winner < 0:
		for b: FeudBot in bots:
			b.think(sim)
		if sim.ticks % 600 == 100:   # the bots leave trees and stones alone: some masons are told
			for s in 4:
				var hands := sim.side_units(s).filter(func(c: FeudSim.Unit) -> bool: return c.type == D.Unit.MASONS).map(func(c: FeudSim.Unit) -> int: return c.id)
				sim.order_collect(hands.slice(0, 2), FeudMap.center(FeudMap.base(s)), false, 40.0, D.Take.TREES if sim.ticks % 1200 == 100 else D.Take.STONES)
		sim.step()
		for t in 2:
			if t == 1 and sim.ticks == 2400:   # somebody joins in the middle: a new stream, a new copy
				copies[1] = FeudSim.new()
				copies[1].start_replica(1, 2, true)
				wires[1] = FeudWire.Sender.new(1)
				ends[1] = FeudWire.Receiver.new(copies[1])
			elif t == 0 and sim.ticks == 3000:   # and here the old copy gets a full message
				wires[0] = FeudWire.Sender.new(0)
			var from := Time.get_ticks_usec()
			var raw := Proto.encode((wires[t] as FeudWire.Sender).step(sim, [t, t + 2]))
			ms += Time.get_ticks_usec() - from
			bytes[t] += raw.size()
			if sim.ticks > 5 and sim.ticks not in [2400, 3000]:
				top = maxi(top, raw.size())
			var msg: Array = _open(raw)
			if msg.is_empty():
				undecoded += 1
				continue
			(ends[t] as FeudWire.Receiver).apply(msg[1], msg[2], msg[3])
			if sim.ticks % 50 in [1, 2, 3]:   # caught up: whatever changes after that is a new matter
				_suspects[t] = _suspects[t].filter(func(id: int) -> bool: return _behind(sim, copies[t], id))
			elif sim.ticks % 50 == 4:
				_late_ones(sim, copies[t], t, wrong)
			if sim.ticks % 50 == 0 and (t == 0 or sim.ticks > 2410):
				checks += 1
				_compare(sim, copies[t], t, wrong)
	ok(sim.cleared.size() > 10, "trees and stones were cleared: %d tiles" % sim.cleared.size())
	ok(undecoded == 0, "every message passes Proto")
	ok(sim.units.size() > 30, "a war worth the name: %d men, %d houses after %.0f min, winner %d" % [sim.units.size(), sim.buildings.size(), sim.time / 60.0, sim.winner])
	for what: String in ["men", "hidden", "places", "health", "orders", "houses", "progress", "queues", "fields", "stores", "spoils", "zones", "sight", "ground", "left"]:
		ok(not wrong.has(what), "%s agree (%d looks)%s" % [what, checks, "" if not wrong.has(what) else ": " + str(wrong[what])])
	var secs := maxf(1.0, sim.time)
	print("[feud-net] %.1f and %.1f KB/s, largest step %.1f KB, %.2f ms a step to write both" % [bytes[0] / secs / 1024.0, bytes[1] / secs / 1024.0, top / 1024.0, ms / 1000.0 / sim.ticks])
	ok(maxi(bytes[0], bytes[1]) / secs < 40.0 * 1024.0, "less than 40 KB a second for each player")

## Orders and lists are sent every third and second step: what differed must agree a moment later.
var _suspects := [[], []]

func _orders_differ(c: FeudSim.Unit, k: FeudSim.Unit) -> bool:
	return k.orders.is_empty() != c.orders.is_empty() or absf(k.hush - c.hush) > 0.15 or absf(k.rest - c.rest) > 0.15

func _behind(sim: FeudSim, copy: FeudSim, id: int) -> bool:
	if sim.units.has(id) and copy.units.has(id):
		return _orders_differ(sim.units[id], copy.units[id])
	return sim.buildings.has(id) and copy.buildings.has(id) and ((sim.buildings[id] as FeudSim.Building).queue != (copy.buildings[id] as FeudSim.Building).queue or (sim.buildings[id] as FeudSim.Building).loops != (copy.buildings[id] as FeudSim.Building).loops)

func _late_ones(sim: FeudSim, copy: FeudSim, t: int, wrong: Dictionary) -> void:
	for id: int in _suspects[t]:
		if sim.units.has(id) and copy.units.has(id) and _orders_differ(sim.units[id], copy.units[id]):
			wrong.orders = [id, sim.time, (sim.units[id] as FeudSim.Unit).orders, (copy.units[id] as FeudSim.Unit).orders]
		if sim.buildings.has(id) and copy.buildings.has(id) and (sim.buildings[id] as FeudSim.Building).queue != (copy.buildings[id] as FeudSim.Building).queue:
			wrong.queues = [id, sim.time, (sim.buildings[id] as FeudSim.Building).queue, (copy.buildings[id] as FeudSim.Building).queue]
	_suspects[t].clear()

func _compare(sim: FeudSim, copy: FeudSim, t: int, wrong: Dictionary) -> void:
	var fail := func(what: String, how: Variant) -> void:
		if not wrong.has(what):
			wrong[what] = "%s at %.0f s, team %d" % [how, sim.time, t]
	for c: FeudSim.Unit in sim.units.values():
		if sim.spots(t, c) != copy.units.has(c.id):
			fail.call("men" if sim.spots(t, c) else "hidden", c.id)
			continue
		if not copy.units.has(c.id):
			continue
		var k: FeudSim.Unit = copy.units[c.id]
		if k.type != c.type or k.side != c.side or k.pos.distance_to(c.pos) > 0.03 or absf(k.dir.angle_to(c.dir)) > 0.05:
			fail.call("places", [c.pos, k.pos])
		if absf(k.hp - c.hp) > c.hp_max / 200.0 + 0.01 or k.rank != c.rank:
			fail.call("health", [c.hp, k.hp])
		if c.side & 1 == t and _orders_differ(c, k):
			_suspects[t].append(c.id)
	for id: int in copy.units:
		if not sim.units.has(id):
			fail.call("men", "dead %d" % id)
	for b: FeudSim.Building in sim.buildings.values():
		if sim.knows(t, b) != copy.buildings.has(b.id):
			if b.progress > 0.02:   # its row may be one step late
				fail.call("houses" if sim.knows(t, b) else "hidden", b.id)
			continue
		if not copy.buildings.has(b.id):
			continue
		var k: FeudSim.Building = copy.buildings[b.id]
		if k.type != b.type or k.tile != b.tile or k.pos != b.pos or absf(k.hp - b.hp) > 40.0:
			fail.call("houses", [b.type, k.type, b.hp, k.hp])
		if k.done() != b.done() and b.progress < 0.99 or absf(k.progress - b.progress) > 0.05:
			fail.call("progress", [b.progress, k.progress])
		if b.side & 1 == t:
			if k.queue != b.queue or k.loops != b.loops:
				_suspects[t].append(b.id)
		elif not k.queue.is_empty() or k.rally != Vector2.INF:
			fail.call("hidden", "an enemy's list")
		if absi(k.fields.size() - b.fields.size()) > 1:
			fail.call("fields", [b.fields.size(), k.fields.size()])
	for id: int in copy.buildings:
		if not sim.buildings.has(id):
			fail.call("houses", "gone %d" % id)
	for f: Vector2i in copy.fields:
		if not copy.buildings.has(copy.fields[f]):
			fail.call("fields", f)
	for s in 4:
		if s & 1 == t:
			if absf(copy.sides[s].iron - sim.sides[s].iron) > 25.0 or absf(copy.sides[s].food - sim.sides[s].food) > 40.0 or copy.sides[s].craft != sim.sides[s].craft or copy.sides[s].auto != sim.sides[s].auto:
				fail.call("stores", [sim.sides[s].iron, copy.sides[s].iron])
		elif copy.sides[s].iron != FeudSim.Realm.new().iron:
			fail.call("hidden", "an enemy's stores")
	for p: Dictionary in copy.spoils:
		if not sim.been(t, p.pos):
			fail.call("hidden", "spoils")
	if absi(copy.spoils.size() - sim.spoils.filter(func(p: Dictionary) -> bool: return sim.been(t, p.pos)).size()) > 6:
		fail.call("spoils", [sim.spoils.size(), copy.spoils.size()])
	for e: Array in sim.cleared:
		if sim.sees(t, FeudMap.center(e[0])) and copy.map.at(e[0]) != FeudMap.GRASS:
			fail.call("ground", "%s still stands" % e[0])
	for i in sim.map.ground.size():
		if copy.map.ground[i] == FeudMap.GRASS and sim.map.ground[i] != FeudMap.GRASS:
			fail.call("ground", "%d fell too soon" % i)
	for tile: Vector2i in sim.worked:
		if sim.sees(t, FeudMap.center(tile)) and copy.worked.has(tile) and absf(copy.worked[tile] - sim.worked[tile]) > 6.0:
			fail.call("left", [sim.worked[tile], copy.worked[tile]])
	if copy.zones.size() > sim.zones.size():
		fail.call("zones", copy.zones.size())
	var differ := 0
	for i in sim.seen[t].size():
		differ += int((sim.seen[t][i] == 2) != (copy.seen[t][i] == 2))
	if differ > sim.seen[t].size() / 12:
		fail.call("sight", "%d of %d" % [differ, sim.seen[t].size()])

func _orders() -> void:
	var sim := FeudSim.new()
	sim.start(1, 0, 2)
	sim.hide()
	var give := func(side: int, op: int, ids: Array, at := Vector2.ZERO, n := 0, flags := 0, line := PackedVector2Array()) -> int:
		var msg := _through(FeudOrders.message(op, ids, at, n, flags, line))
		return -1 if msg.is_empty() else FeudOrders.apply(sim, side, msg)
	var mine := sim.lord(0)
	var foe := sim.lord(1)
	var home := mine.pos
	ok(give.call(0, Op.MOVE, [mine.id], home + Vector2(9, 0)) == 1 and mine.orders.size() == 1, "one's own man obeys")
	ok(give.call(2, Op.MOVE, [mine.id], home) == 0 and give.call(1, Op.STOP, [mine.id]) == 0 and mine.orders.size() == 1, "an ally's or an enemy's does not")
	ok(give.call(0, Op.COLLECT, [mine.id], home, 205, FeudOrders.TAKE * D.Take.TREES) == 1 and mine.orders[0].what == D.Take.TREES and absf(mine.orders[0].radius - 20.5) < 0.01, "what to collect, and how far around, comes through")
	ok(give.call(0, Op.COLLECT, [mine.id], home, 205) == 0, "collecting nothing is no order")
	ok(give.call(0, Op.ATTACK, [mine.id], Vector2.ZERO, foe.id) == 0, "nobody aims at a man he cannot see")
	ok(give.call(0, Op.ATTACK, [mine.id], Vector2.ZERO, sim.lord(2).id) == 0, "nor at an ally")
	ok(give.call(0, Op.MOVE, [mine.id], Vector2(1e9, -1e9)) == 1 and Rect2(Vector2.ZERO, FeudMap.SIZE).has_point(mine.orders[0].pos), "a place off the map becomes its edge")
	var yard := sim._add_building(1, D.Build.YARD, sim.snap(D.Build.YARD, foe.pos + Vector2(-16, 14)))
	yard.progress = 1.0
	yard.hp = yard.hp_max
	ok(give.call(0, Op.RAZE, [yard.id]) == 0 and give.call(0, Op.TRAIN, [yard.id], Vector2.ZERO, D.Unit.SPEARS) == 0, "nobody commands another's house")
	var at := sim.snap(D.Build.TOWER, home + Vector2(16, -14))
	var to := sim.snap(D.Build.TOWER, home + Vector2(26, 0))
	give.call(0, Op.MOVE, [mine.id], home + Vector2(9, 0))
	give.call(0, Op.BUILD, [mine.id], Vector2(at), D.Build.TOWER, FeudOrders.QUEUE)
	ok(give.call(0, Op.BUILD, [mine.id], Vector2(to), D.Build.TOWER, FeudOrders.QUEUE | FeudOrders.NEXT) == 1 and mine.orders.size() == 3 and mine.orders[1].tile == to, "what comes next comes through")
	ok(give.call(1, Op.CUT, [mine.id], Vector2(to), D.Build.TOWER) == 0 and mine.orders.size() == 3, "an enemy takes nothing off a chain")
	ok(give.call(0, Op.CUT, [mine.id], Vector2(to), D.Build.TOWER) == 1 and mine.orders.size() == 2 and mine.orders[1].tile == at, "one's own hand does")
	ok(give.call(0, Op.COLLECT, [mine.id], home, 205, FeudOrders.TAKE * D.Take.TREES | FeudOrders.NEXT) == 1 and mine.orders.size() == 3 and mine.orders[1].what == D.Take.TREES, "collecting next: still only trees")
	var junk := 0
	var luck := RandomNumberGenerator.new()
	luck.seed = 4
	for i in 4000:
		var ids := []
		for k in luck.randi_range(0, 4):
			ids.append(luck.randi_range(-3, 40))
		var line := PackedVector2Array()
		for k in luck.randi_range(0, 5):
			line.append(Vector2(luck.randf_range(-50, 400), luck.randf_range(-50, 400)))
		junk += int(give.call(luck.randi_range(-1, 5), luck.randi_range(-2, 19), ids, Vector2(luck.randf_range(-99, 400), luck.randf_range(-99, 400)), luck.randi_range(-5, 60), luck.randi_range(0, 255), line) > 0)
		if i % 40 == 0:
			sim.step()
	ok(range(4).all(func(i: int) -> bool: return sim.lord(i) != null), "4000 senseless orders do no harm (%d were possible)" % junk)
	for i in 300:
		sim.step()
	ok(sim.winner < 0, "and the war goes on")
	var nan := [Proto.F_ORDER, Op.MOVE, PackedFloat32Array([mine.id, NAN, INF]), Vector2(NAN, INF), 0, 0, PackedFloat32Array()]
	var got := _through(nan)
	if not got.is_empty():
		FeudOrders.apply(sim, 0, got)
		for i in 50:
			sim.step()
	ok(got.is_empty() or FeudOrders.apply(sim, 0, got) == 0, "not a number is not a place")

func _teams() -> void:
	for lands in [2, 3]:
		var m := FeudMap.new(0, lands)
		var fair := true
		for i in range(0, lands * 2, 2):
			var a := FeudMap.base(i)
			var b := FeudMap.base(i + 1)
			fair = fair and a.y / FeudMap.LAND == b.y / FeudMap.LAND and m.is_open(a) and m.is_open(b)
		ok(fair and m.veins.size() == FeudMap.new(0, 1).veins.size() * lands, "%d v %d: a strip for each pair of realms" % [lands, lands])
	var sim := FeudSim.new()
	sim.start(3, 0, 2)
	sim.hide()
	ok(sim.sees(0, sim.lord(2).pos) and not sim.sees(0, sim.lord(1).pos), "allies share their sight")
	var mason := sim.add_unit(2, D.Unit.MASONS, sim.lord(0).pos + Vector2(3, 0))
	ok(sim.foe_units(0).size() == 2 and not sim.foe_units(0).has(mason), "an ally is no enemy")
	sim._hurt(sim.lord(1), 9999.0, 0)
	for i in 5:
		sim.step()
	ok(sim.sides[1].lost and sim.winner < 0, "one Lord down: his side fights on")
	if sim.lord(3) != null:
		sim._hurt(sim.lord(3), 9999.0, 0)
	for i in 5:
		sim.step()
	ok(sim.winner == 0, "both down: the west has won")
