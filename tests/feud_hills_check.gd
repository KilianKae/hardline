extends Node
## See feud_hills_test.gd.

const D = preload("res://scripts/feud/feud_data.gd")
var count := 0
var fails := 0

func ok(good: bool, what: String) -> void:
	count += 1
	if not good:
		fails += 1
	print("[feud-hills] %s %s" % ["OK  " if good else "FAIL", what])

func _ready() -> void:
	for i in FeudMap.VALLEYS.size():
		if FeudMap.VALLEYS[i].has("hills"):
			for lands in [1, 2, 3]:
				land(i, lands)
			march(i)
	var flat := FeudMap.new(0)
	ok(not flat.hilly and flat.height(Vector2(50, 50)) == 0.0 and flat.reach_over(Vector2(10, 10), Vector2(90, 90)) == 0.0, "the Three Fords stay flat")
	worth()
	await pointer()
	print("[feud-hills] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	get_tree().quit(0 if fails == 0 else 1)

func land(which: int, lands: int) -> void:
	var m := FeudMap.new(which, lands)
	var what := "%s, %d v %d" % [m.valley.name, lands, lands]
	var n := m.ground.size()
	var even := true
	for i in n:
		even = even and m.ground[i] == m.ground[n - 1 - i]
	for i in m.lift.size():
		even = even and m.lift[i] == m.lift[m.lift.size() - 1 - i]
	ok(even, what + ": the same for both sides")
	var shut := []
	for v in m.veins:
		if not m.is_open(v) or m.steepness(v) > 0.6 or m.at(v) != FeudMap.GRASS or m.at(v + Vector2i.ONE) != FeudMap.GRASS:
			shut.append(v)
	for s in lands * 2:
		if not m.is_open(FeudMap.base(s)):
			shut.append(FeudMap.base(s))
	for g: Array in m.valley.gates:
		if not m.is_open(Vector2i(int(m.river_x(g[0])), int(g[0]))):
			shut.append(g)
	ok(shut.is_empty(), what + ": one can walk to every home, vein and gate %s" % [shut])
	ok(m.soil.count(2) >= 100 * lands, what + ": %d rich fields" % m.soil.count(2))
	var walls := 0
	var stray := 0
	for i in n:
		var t := Vector2i(i % FeudMap.W, i / FeudMap.W)
		walls += int(m.ground[i] == FeudMap.CLIFF)
		if m.ground[i] == FeudMap.GRASS and not m.is_open(t):
			stray += 1
	ok(walls > 150 * lands and stray < 12 * lands, what + ": %d tiles of cliff, %d of open ground nobody can reach" % [walls, stray])
	if lands > 1:
		return
	# Whatever can be built stands on nearly level ground.
	var worst := 0.0
	for y in range(0, FeudMap.H - 5):
		for x in range(0, FeudMap.W - 5):
			var low := INF
			var high := -INF
			var free := true
			for dy in 6:
				for dx in 6:
					free = free and m.at(Vector2i(x + dx, y + dy)) == FeudMap.GRASS
					var h := m.height(FeudMap.center(Vector2i(x + dx, y + dy)))
					low = minf(low, h)
					high = maxf(high, h)
			if free:
				worst = maxf(worst, high - low)
	ok(worst < 1.6, what + ": a castle stands level within %.1f m" % worst)

## Men and horses cross from home to home on their own feet, never through a wall.
func march(which: int) -> void:
	var sim := FeudSim.new()
	sim.start(3, which)
	var ids := []
	for i in 12:
		ids.append(sim.add_unit(0, D.Unit.RIDERS if i % 2 else D.Unit.SPEARS, FeudMap.center(FeudMap.base(0)) + Vector2(8 + i % 3 * 2.5, i / 3 * 2.5)).id)
	var goal := FeudMap.center(FeudMap.base(1)) - Vector2(16, 0)
	sim.units.erase(sim.lord(1).id)   # alone
	sim.order_move(ids, goal)
	var inside := 0
	var most := -INF
	var least := INF
	for i in 900:
		for c: FeudSim.Unit in sim.units.values():
			inside += int(sim.map.at(FeudMap.tile(c.pos)) in [FeudMap.CLIFF, FeudMap.WATER])
			most = maxf(most, sim.map.height(c.pos))
			least = minf(least, sim.map.height(c.pos))
		sim.winner = -1
		sim.step()
	var there := ids.filter(func(id: int) -> bool: return (sim.units[id] as FeudSim.Unit).pos.distance_to(goal) < 14.0).size()
	ok(there == 12 and inside == 0, "%s: %d of 12 march across in 90 s, over %.0f to %.0f m, none through a wall" % [sim.map.valley.name, there, least, most])

func worth() -> void:
	var which := 0
	for i in FeudMap.VALLEYS.size():
		if FeudMap.VALLEYS[i].name == "The High Table":
			which = i
	var sim := FeudSim.new()
	sim.start(3, which)
	var m := sim.map
	var top := Vector2(56, 40) * 2.0
	var low := Vector2(16, 45) * 2.0
	ok(m.height(top) > 7.5 and absf(m.height(low)) < 1.0, "the table is %.1f m high" % m.height(top))
	ok(m.reach_over(top, low) > 3.0 and m.reach_over(low, top) < -2.5, "archers on it reach %.1f m farther, those below %.1f m less" % [m.reach_over(top, low), -m.reach_over(low, top)])
	ok(m.outlook(top) > 5.0 and m.outlook(low) < 0.5, "and see %.1f m farther" % m.outlook(top))
	var ramp := Vector2i(37, 40)
	ok(m.at(ramp) == FeudMap.SLOPE and m.pace(ramp, false) < 1.0, "a ramp is slower to climb")
	ok(sim.why_not(0, D.Build.TOWER, ramp) == "Too steep to build", "and nothing can be built on it")
	ok(sim.why_not(0, D.Build.TOWER, Vector2i(54, 40)) == "", "a watchtower can stand on the table")
	# One archer above and one below, too far apart for the one below.
	var a := sim.add_unit(0, D.Unit.ARCHERS, top)
	var b := sim.add_unit(1, D.Unit.ARCHERS, top)
	a.foe = b.id
	b.foe = a.id
	var edge := Vector2.ZERO
	for i in 200:   # from the edge straight down
		edge = top + Vector2(0, i * 0.5)
		if m.height(edge) < m.height(top) - 2.0:
			break
	a.pos = edge - Vector2(0, 3)
	b.pos = edge + Vector2(0, 19.0)
	ok(sim._engage(a, a.pos, 40.0) and a.cool > 0.0, "the archer above shoots at %.0f m" % a.pos.distance_to(b.pos))
	sim._engage(b, b.pos, 40.0)
	ok(b.cool <= 0.0, "the one below has to come closer")

func pointer() -> void:
	FeudConfig.ensure()
	FeudConfig.seed = 4
	FeudConfig.fog = false
	for i in FeudMap.VALLEYS.size():
		if not FeudMap.VALLEYS[i].has("hills"):
			continue
		FeudConfig.valley = i + 1
		var game: Node = (load("res://scenes/feud.tscn") as PackedScene).instantiate()
		get_tree().root.add_child(game)
		for k in 3:
			await get_tree().process_frame
		var off := 0.0
		var tried := 0
		var mid := get_viewport().get_visible_rect().size * 0.5
		var m: FeudMap = game.sim.map
		for y in range(16, 136, 12):
			for x in range(16, 212, 14):
				var p := Vector2(x + 0.7, y + 0.7)
				if m.at(FeudMap.tile(p)) in [FeudMap.CLIFF, FeudMap.WATER]:
					continue
				game._focus = p
				game._dist = 45.0
				game._want_dist = 45.0
				game._ground_y = game._under_focus()
				game._aim_camera()
				var hit: Vector2 = game.to_ground(game.to_screen(p))
				if hit.y > p.y + 1.0 and game.sim.map.height(hit) > m.height(p) + 1.0:   # behind a hill
					continue
				tried += 1
				if hit.distance_to(p) > 0.6:
					print("    %s (%d, %.1f m) -> %s (%d, %.1f m)" % [p, m.at(FeudMap.tile(p)), m.height(p), hit, m.at(FeudMap.tile(hit)), m.height(hit)])
				off = maxf(off, hit.distance_to(p))
		ok(tried > 90 and off < 0.6, "%s: %d clicks land where they point, at most %.2f m off" % [m.valley.name, tried, off])
		game._focus = FeudMap.SIZE * 0.5
		game._dist = game.farthest()
		game._want_dist = game._dist
		game._ground_y = game._under_focus()
		game._aim_camera()
		ok(mid.distance_to(game.to_screen(FeudMap.SIZE * 0.5)) < mid.y * 0.3, "%s: and from the very top the middle is in the middle" % m.valley.name)
		game.queue_free()
		await get_tree().process_frame
