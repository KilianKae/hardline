extends SceneTree
## Feudline's rules (scripts/feud/feud_sim.gd), headless and in seconds: the map, stores and costs,
## farms, building, training, who beats whom, spoils, burning fields and the end of a war.
##
##   $GODOT --headless --path . -s res://tests/feud_sim_test.gd

const D = preload("res://scripts/feud/feud_data.gd")
var fails := 0
var count := 0

func ok(good: bool, what: String) -> void:
	count += 1
	if not good:
		fails += 1
	print("[feud-test] %s %s" % ["OK  " if good else "FAIL", what])

func fresh(seed_value := 3) -> FeudSim:
	var sim := FeudSim.new()
	sim.start(seed_value)
	return sim

func run(sim: FeudSim, seconds: float) -> void:
	var to := sim.time + seconds
	while sim.time < to and sim.winner < 0:
		sim.step()

func _initialize() -> void:
	maps()
	valleys()
	stores()
	farms()
	yard()
	fights()
	spoils()
	fire()
	blow()
	castle()
	fog()
	shelter()
	great()
	smith()
	manor()
	market()
	veterans()
	ending()
	same()
	print("[feud-test] %s" % ("all %d passed" % count if fails == 0 else "%d of %d FAILED" % [fails, count]))
	quit(0 if fails == 0 else 1)

func maps() -> void:
	var even := true
	var way := true
	for s in [1, 2, 3, 4]:
		var m := fresh(s).map
		for y in FeudMap.H:
			for x in FeudMap.W:
				if m.at(Vector2i(x, y)) != m.at(Vector2i(FeudMap.W - 1 - x, FeudMap.H - 1 - y)):
					even = false
		way = way and m.path(FeudMap.center(FeudMap.base(0)) + Vector2(12, 0), FeudMap.center(FeudMap.base(1)) - Vector2(12, 0), 0).size() > 0
	ok(even, "four maps are the same for both sides, turned half round")
	ok(way, "there is a way from Keep to Keep on each")

func valleys() -> void:
	for i in FeudMap.VALLEYS.size():
		var m := FeudMap.new(i)
		var even := true
		for y in FeudMap.H:
			for x in FeudMap.W:
				even = even and m.ground[y * FeudMap.W + x] == m.ground[(FeudMap.H - 1 - y) * FeudMap.W + FeudMap.W - 1 - x]
		var reached := m.is_open(FeudMap.base(0) + Vector2i(6, 0)) and m.is_open(FeudMap.base(1) - Vector2i(6, 0))
		for v in m.veins:
			reached = reached and m.is_open(v) and m.at(v) == FeudMap.GRASS and m.at(v + Vector2i.ONE) == FeudMap.GRASS
		for g: Array in m.valley.gates:
			reached = reached and m.is_open(Vector2i(int(m.river_x(g[0])), int(g[0])))
		var rich := m.soil.count(2)
		ok(even and reached and m.veins.size() == 14 and rich > 60, "%s: fair, every vein and gate can be reached (%d rich fields)" % [m.valley.name, rich])

func stores() -> void:
	var sim := fresh()
	run(sim, 10.0)
	ok(absf(sim.sides[0].iron - (D.START_IRON + 10.0 * D.KEEP_IRON)) < 1.0, "the Keep alone earns its trickle of iron")
	var lord := sim.lord(0)
	var home := FeudMap.center(FeudMap.base(0))
	var vein := Vector2i(-1, -1)
	for v in sim.map.veins:
		if vein.x < 0 or FeudSim.build_center(D.Build.MINE, v).distance_to(home) < FeudSim.build_center(D.Build.MINE, vein).distance_to(home):
			vein = v
	ok(sim.why_not(0, D.Build.MINE, vein + Vector2i(4, 0)) != "", "no mine off a vein")
	var before := sim.sides[0].iron
	sim.order_build([lord.id], D.Build.MINE, vein)
	run(sim, 40.0)
	var mines := sim.side_buildings(0, D.Build.MINE)
	ok(mines.size() == 1 and (mines[0] as FeudSim.Building).done(), "the Lord builds a mine")
	ok(absf(sim.sides[0].iron_in - D.KEEP_IRON - D.MINE_IRON) < 0.01, "and it gives %.1f iron a second" % D.MINE_IRON)
	ok(sim.sides[0].iron < before + 40.0 * 2.0 - 30.0, "it cost iron")
	# Too little in store: the work slows down instead of stopping, and nothing goes below zero.
	sim.sides[0].iron = 0.0
	sim.order_build([lord.id], D.Build.YARD, sim.snap(D.Build.YARD, home + Vector2(16, 14)))
	run(sim, 30.0)
	var yards := sim.side_buildings(0, D.Build.YARD)
	ok(sim.sides[0].iron >= 0.0 and yards.size() == 1 and (yards[0] as FeudSim.Building).progress > 0.02 and not (yards[0] as FeudSim.Building).done(), "with empty stores work goes on at the pace of the income")

func farms() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	var best := Vector2i.ZERO
	var most := 0.0
	for y in range(-12, 13):
		for x in range(-12, 13):
			var at := sim.snap(D.Build.FARM, home + Vector2(x, y) * 2.0)
			if sim.why_not(0, D.Build.FARM, at) == "":
				var sum := 0.0
				for f in sim.farm_plan(at):
					sum += sim.field_yield(f)
				if sum > most:
					most = sum
					best = at
	sim.sides[0].iron = 1000.0
	var plan := sim.farm_plan(best)
	sim.order_build([sim.lord(0).id], D.Build.FARM, best)
	run(sim, 40.0)
	var farm: FeudSim.Building = sim.side_buildings(0, D.Build.FARM)[0]
	var early := farm.fields.size()
	run(sim, 60.0)
	ok(early < farm.fields.size(), "a farm ploughs more fields by itself (%d, then %d)" % [early, farm.fields.size()])
	run(sim, 140.0)
	ok(farm.fields.size() == mini(D.FIELD_MAX, plan.size()), "up to %d" % D.FIELD_MAX)
	ok(absf(sim.sides[0].food_in - D.KEEP_FOOD - most) < 0.5, "and gives what the plan promised (%.1f)" % most)

func yard() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	sim.sides[0].iron = 2000.0
	sim.sides[0].food = 6000.0
	sim.order_build([sim.lord(0).id], D.Build.YARD, sim.snap(D.Build.YARD, home + Vector2(16, 14)))
	run(sim, 60.0)
	var y: FeudSim.Building = sim.side_buildings(0, D.Build.YARD)[0]
	ok(y.done() and sim.train(y.id, D.Unit.SPEARS), "a yard takes orders")
	sim.train(y.id, D.Unit.ARCHERS)
	sim.untrain(y.id, 1)
	ok(y.queue.size() == 1, "and gives them up again")
	sim.order_stop([sim.lord(0).id])
	sim.order_move([sim.lord(0).id], home + Vector2(-20, 0))
	run(sim, 45.0)
	ok(sim.side_companies(0).size() == 2, "the spearmen march out")
	ok(sim.sides[0].upkeep > 0.0, "and eat")

## Two groups on open ground, no Lords near. Returns how much of each is left.
func fight(a: Dictionary, b: Dictionary) -> Vector2:
	return Vector2.ONE * float((load("res://tests/feud_match_test.gd") as GDScript).duel(a, b))

func fights() -> void:
	ok(fight({D.Unit.SPEARS: 4}, {D.Unit.RIDERS: 3}).x > 0.2, "spearmen beat riders")
	ok(fight({D.Unit.RIDERS: 3}, {D.Unit.ARCHERS: 4}).x > 0.2, "riders beat archers")
	ok(fight({D.Unit.SPEARS: 4, D.Unit.ARCHERS: 4}, {D.Unit.SPEARS: 8}).x > 0.1, "archers behind spearmen beat spearmen alone")

func spoils() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	var at := home + Vector2(22, 0)
	var foe := sim.add_company(1, D.Unit.SPEARS, at)
	for i in 3:
		sim.add_company(0, D.Unit.SPEARS, at + Vector2(-3, i * 3 - 3))
	sim.order_move([sim.lord(0).id], home + Vector2(-20, 0))   # an idle Lord would pick it up
	var stop := sim.time + 40.0
	while sim.companies.has(foe.id) and sim.time < stop:
		sim.step()
	ok(not sim.companies.has(foe.id), "three companies beat one")
	var lying: float = sim.spoils.reduce(func(t: float, p: Dictionary) -> float: return t + float(p.iron), 0.0)
	ok(lying >= float(D.UNITS[D.Unit.SPEARS].iron) * D.SPOILS * 0.9, "its iron lies on the field (%.0f)" % lying)
	var m := sim.add_company(0, D.Unit.MASONS, home + Vector2(12, 0))
	sim.order_collect([m.id], at)
	run(sim, 40.0)
	ok(float(sim.sides[0].stats.spoils) >= lying * 0.9, "masons bring it home (%.0f)" % float(sim.sides[0].stats.spoils))

func fire() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(1))
	sim.sides[1].iron = 1000.0
	var lord := sim.lord(1)
	var at := Vector2i.ZERO
	var far := 0.0
	for y in range(-24, 25, 2):
		for x in range(-24, 1, 2):
			var tile := sim.snap(D.Build.FARM, home + Vector2(x, y) * 2.0)
			var d := Vector2(x, y).length() * 2.0
			if d > far and d < 60.0 and sim.why_not(1, D.Build.FARM, tile) == "" and sim.farm_plan(tile).size() >= 6:
				far = d
				at = tile
	sim.order_build([lord.id], D.Build.FARM, at)
	run(sim, 100.0)
	sim.order_move([lord.id], home)
	run(sim, 15.0)
	var farm: FeudSim.Building = sim.side_buildings(1, D.Build.FARM)[0]
	var had := farm.fields.size()
	for i in 2:
		var r := sim.add_company(0, D.Unit.RIDERS, farm.pos + Vector2(-8, i * 4))
		sim.order_move([r.id], FeudMap.block_center(farm.fields[0]), true)
	run(sim, 20.0)
	ok(int(sim.sides[0].stats.burnt) + int(sim.sides[1].stats.burnt) > 0, "riders burn fields (%d stood)" % had)

func blow() -> void:
	var sim := fresh()
	var lord := sim.lord(0)
	var foes := []
	for i in 3:
		foes.append(sim.add_company(1, D.Unit.SPEARS, lord.pos + Vector2(7 + i * 14, 0)))
	var food := sim.sides[0].food
	ok(sim.order_blow(lord.id, foes[0].pos), "the Lord can strike")
	run(sim, 1.0)
	ok(foes[0].hp < foes[0].hp_max * 0.35 and foes[2].hp == foes[2].hp_max, "his blow fells most of a company (%d men left), not those far off" % foes[0].men)
	ok(sim.sides[0].food < food - D.BLOW_FOOD * 0.9 and not sim.order_blow(lord.id, foes[0].pos), "it takes food and then he rests")

func castle() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	sim.sides[0].iron = 2000.0
	sim.sides[0].food = 6000.0
	var vein := sim.snap(D.Build.MINE, (Vector2(FeudMap.VALLEYS[0].veins[0]) + Vector2.ONE) * 2.0)
	var lord := sim.lord(0)
	sim.order_build([lord.id], D.Build.MINE, vein)
	run(sim, 40.0)
	ok(sim.why_not(0, D.Build.DEEP, vein) != "", "no deep mine without a Castle")
	var c := sim._add_building(0, D.Build.CASTLE, sim.snap(D.Build.CASTLE, home + Vector2(24, 4)))
	c.progress = 1.0
	c.hp = c.hp_max
	ok(sim.why_not(0, D.Build.DEEP, vein) == "", "with one, a mine can be dug deeper")
	sim.order_build([lord.id], D.Build.DEEP, vein)
	run(sim, 90.0)
	ok(absf(sim.sides[0].iron_in - D.KEEP_IRON - D.DEEP_IRON) < 0.01 and sim.side_buildings(0, D.Build.MINE).is_empty(), "and gives %.1f iron a second" % D.DEEP_IRON)
	ok(sim.train(c.id, D.Unit.KNIGHTS) and not sim.train(c.id, D.Unit.SPEARS), "a Castle trains knights, not levies")
	sim = fresh()
	var tower := sim._add_building(1, D.Build.TOWER, sim.snap(D.Build.TOWER, Vector2(130, 72)))
	tower.progress = 1.0
	tower.hp = tower.hp_max
	var t := sim.add_company(0, D.Unit.TREBUCHET, Vector2(92, 98))
	sim.order_attack([t.id], tower.id)
	run(sim, 70.0)
	ok(not sim.buildings.has(tower.id) and t.hp == t.hp_max, "a trebuchet brings down a tower from out of its reach")

func fog() -> void:
	var sim := fresh()
	sim.hide()
	var far := sim.add_company(1, D.Unit.SPEARS, Vector2(112, 40))
	run(sim, 1.0)
	ok(not sim.spots(0, far) and sim.spots(1, far), "a far company is hidden from the enemy only")
	ok(sim.knows(0, sim.side_buildings(1, D.Build.KEEP)[0]), "both know where the Keeps stand")
	var farm := stand(sim, 1, D.Build.FARM, Vector2(112, 24))
	run(sim, 1.0)
	ok(not sim.knows(0, farm), "a house nobody saw is not on the map")
	var scout := sim.add_company(0, D.Unit.RIDERS, Vector2(80, 40))
	run(sim, 1.0)
	ok(sim.spots(0, far) and sim.knows(0, farm), "a rider finds both")
	sim.order_attack([scout.id], far.id)
	sim.order_move([far.id], Vector2(200, 40))
	sim.companies.erase(scout.id)
	run(sim, 2.0)
	ok(not sim.spots(0, far) and sim.knows(0, farm), "without him the men vanish and the house stays")
	farm = stand(sim, 1, D.Build.CASTLE, Vector2(120, 24))   # stands a few stones
	sim.met[0][farm.id] = true
	var t := sim.add_company(0, D.Unit.TREBUCHET, farm.pos + Vector2(-46, 0))
	run(sim, 3.0)
	ok(t.foe == farm.id, "a trebuchet throws at what is known")
	var wolf := sim.add_company(0, D.Unit.WARWOLF, farm.pos + Vector2(-88, 20))
	sim.order_move([wolf.id], farm.pos, true)
	var stood := wolf.pos
	run(sim, 4.0)
	ok(wolf.foe == farm.id and wolf.pos.distance_to(stood) < 8.0, "the Warwolf uses its whole range")
	sim.buildings.erase(sim.side_buildings(1, D.Build.KEEP)[0].id)
	run(sim, 1.0)
	ok(sim.spots(0, sim.lord(1)), "a Lord without a Keep is seen from everywhere")

func veterans() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	var arms := sim.add_company(0, D.Unit.ARMS, Vector2(110, 40))
	for i in 5:
		sim.add_company(1, D.Unit.ARCHERS, Vector2(120, 32 + i * 4))
	sim.order_move([arms.id], Vector2(120, 40), true)
	run(sim, 40.0)
	ok(arms.rank >= 1, "a company that fells its own price becomes veteran (rank %d)" % arms.rank)
	var yard := stand(sim, 0, D.Build.YARD, home + Vector2(24, 4))
	var c := sim.add_company(0, D.Unit.SPEARS, yard.pos + Vector2(10, 0))
	c.hp = c.hp_max * 0.3
	c.men = 3
	var iron := sim.sides[0].iron
	run(sim, 30.0)
	ok(c.men == c.men_max and c.hp > c.hp_max * 0.99, "ranks fill beside a yard (%d men)" % c.men)
	ok(sim.sides[0].iron < iron, "for a price")

func market() -> void:
	var sim := fresh()
	stand(sim, 0, D.Build.MARKET, FeudMap.center(FeudMap.base(0)) + Vector2(24, 4))
	var s := sim.sides[0]
	s.iron = 1800.0
	s.food = 100.0
	run(sim, 60.0)
	ok(s.food > 500.0 and s.iron < 1700.0, "a market sells iron when food is short (%.0f, %.0f)" % [s.iron, s.food])
	s.iron = 50.0
	s.food = 5000.0
	run(sim, 60.0)
	ok(s.iron > 170.0 and s.food < 4500.0, "and food when iron is short (%.0f, %.0f)" % [s.iron, s.food])
	s.iron = 1000.0
	s.food = 3000.0
	run(sim, 1.0)
	ok(s.trade == 0, "level stores are left alone")

func shelter() -> void:
	var sim := fresh()
	var lord := sim.lord(1)
	sim.order_shelter(lord.id)
	run(sim, 6.0)
	ok(lord.inside != 0, "the Lord takes shelter in his Keep")
	for i in 6:
		sim.add_company(0, D.Unit.ARMS, lord.pos + Vector2(-14, i * 5 - 12))
	sim.order_attack(sim.side_companies(0).map(func(c: FeudSim.Company) -> int: return c.id), lord.id)
	run(sim, 10.0)
	ok(lord.hp == lord.hp_max and sim.side_buildings(1, D.Build.KEEP)[0].hp < sim.side_buildings(1, D.Build.KEEP)[0].hp_max, "they strike the walls, not him")
	run(sim, 60.0)
	ok(sim.side_buildings(1, D.Build.KEEP).is_empty() and sim.winner == 0, "when the Keep is down he falls")

func great() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	sim.sides[0].iron = 2000.0
	sim.sides[0].food = 6000.0
	stand(sim, 0, D.Build.CASTLE, home + Vector2(-2, 22))
	var w := stand(sim, 0, D.Build.WORKS, home + Vector2(26, 4))
	sim.train(w.id, D.Unit.WARWOLF)
	sim.step()
	ok(sim.events.any(func(e: Array) -> bool: return e[0] == FeudSim.Ev.BELL), "a bell rings when a Great Work is begun")
	var e := sim.add_company(0, D.Unit.ELEPHANTS, Vector2(84, 98))
	e.hp = e.hp_max * 0.2
	var friend := sim.add_company(0, D.Unit.SPEARS, Vector2(88, 98))
	run(sim, 4.0)
	ok(friend.hp < friend.hp_max, "dying elephants trample friends too")
	run(sim, 20.0)
	var lying: float = sim.spoils.reduce(func(t: float, p: Dictionary) -> float: return t + float(p.iron), 0.0)
	ok(not sim.companies.has(e.id) and lying > 700.0, "and leave a mountain of iron (%.0f)" % lying)

func stand(sim: FeudSim, side: int, type: int, at: Vector2) -> FeudSim.Building:
	var b := sim._add_building(side, type, sim.snap(type, at))
	b.progress = 1.0
	b.hp = b.hp_max
	return b

func smith() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	sim.sides[0].iron = 2000.0
	sim.sides[0].food = 6000.0
	var s := stand(sim, 0, D.Build.SMITHY, home + Vector2(20, 4))
	ok(sim.train(s.id, D.SMITH + D.Craft.MAIL) and not sim.train(s.id, D.SMITH + D.Craft.MAIL), "the smith works on one level of mail at a time")
	run(sim, 60.0)
	ok(sim.sides[0].craft[D.Craft.MAIL] == 1, "and finishes it")
	ok(not sim.train(s.id, D.SMITH + D.Craft.MAIL), "level II needs a Castle")
	var a := sim.add_company(0, D.Unit.SPEARS, home + Vector2(30, 0))
	var b := sim.add_company(1, D.Unit.SPEARS, home + Vector2(34, 0))
	run(sim, 8.0)
	ok(a.hp / a.hp_max > b.hp / b.hp_max + 0.03, "men in mail outlast men without (%d%% to %d%%)" % [a.hp / a.hp_max * 100, b.hp / b.hp_max * 100])

func manor() -> void:
	var sim := fresh()
	var home := FeudMap.center(FeudMap.base(0))
	sim.sides[0].iron = 2000.0
	sim.sides[0].food = 6000.0
	stand(sim, 0, D.Build.CASTLE, home + Vector2(24, 4))
	var f := stand(sim, 0, D.Build.FARM, home + Vector2(-6, 16))
	run(sim, 100.0)
	var had := f.fields.size()
	var before := sim.sides[0].food_in - D.KEEP_FOOD
	sim.order_build([sim.lord(0).id], D.Build.MANOR, f.tile)
	run(sim, 65.0)
	var m := sim.side_buildings(0, D.Build.MANOR)
	ok(m.size() == 1 and (m[0] as FeudSim.Building).done() and (m[0] as FeudSim.Building).fields.size() >= had, "a manor takes over the farm's %d fields" % had)
	ok(sim.sides[0].food_in - D.KEEP_FOOD > before * 1.5, "and they give more (%.1f, then %.1f)" % [before, sim.sides[0].food_in - D.KEEP_FOOD])

func ending() -> void:
	var sim := fresh()
	sim.lord(1).hp = 1.0
	var at := sim.lord(1).pos
	for i in 4:
		sim.add_company(0, D.Unit.RIDERS, at + Vector2(-6, i * 3 - 5))
	sim.order_attack(sim.side_companies(0).map(func(c: FeudSim.Company) -> int: return c.id), sim.lord(1).id)
	run(sim, 60.0)
	ok(sim.winner == 0, "the war ends when a Lord falls")

func same() -> void:
	var marks := []
	for i in 2:
		var sim := fresh(9)
		var bots := [FeudBot.new(0, 1, 5), FeudBot.new(1, 1, 6)]
		while sim.time < 240.0:
			for b: FeudBot in bots:
				b.think(sim)
			sim.step()
		marks.append([sim.companies.size(), sim.sides[0].iron, sim.sides[1].food, sim.spoils.size()])
	ok(marks[0] == marks[1], "the same seed gives the same war")
