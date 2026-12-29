extends SceneTree
## Bot against bot, headless: how Feudline's matches run. For tuning, and the balance checks of
## tests/feud_sim_test.gd run on the same pieces.
##
##   $GODOT --headless --path . -s res://tests/feud_match_test.gd -- --games=4 --skills=1,1 --seed=1 [--log] [--duel] [--tune=0.6,6,7,1.4,1]
##
## --log prints both sides every minute; --duel only fights equal-cost groups of each company type.

const D = preload("res://scripts/feud/feud_data.gd")
const LIMIT := 25.0   # minutes

func _initialize() -> void:
	var games := 4
	var skills := [1, 1]
	var first := 1
	var log_on := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--games="): games = a.get_slice("=", 1).to_int()
		if a.begins_with("--seed="): first = a.get_slice("=", 1).to_int()
		if a.begins_with("--skills="):
			var p := a.get_slice("=", 1).split(",")
			skills = [p[0].to_int(), p[1].to_int()]
		if a == "--log": log_on = true
		if a.begins_with("--tune="):   # other numbers for the hard bot (FeudBot.SKILLS)
			var row := a.get_slice("=", 1).split_floats(",")
			FeudBot.SKILLS[2] = [row[0], int(row[1]), int(row[2]), row[3], row[4] > 0.0]
		if a == "--duel2":
			duels2()
			quit()
			return
		if a == "--duel":
			duels()
			quit()
			return
	var wins := [0, 0, 0]
	var times := []
	var share := 0.0
	var t0 := Time.get_ticks_msec()
	for g in games:
		var sim := play(first + g, skills, log_on, "--brief" in OS.get_cmdline_user_args())
		wins[sim.winner] += 1   # -1: undecided, the last
		times.append(sim.time)
		var fallen: float = (sim.sides[0].stats.lost + sim.sides[1].stats.lost) * D.SPOILS
		share += (sim.sides[0].stats.spoils + sim.sides[1].stats.spoils) / maxf(1.0, fallen) / games
	times.sort()
	print("[feud-tally] %s: wins %s, length %s / %s / %s, spoils collected %d%%, %d ms" % [skills, wins, clock(times[0]), clock(times[games / 2]), clock(times[-1]), share * 100.0, Time.get_ticks_msec() - t0])
	quit()

static func clock(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]

static func play(seed_value: int, skills: Array, log_on := false, brief := false) -> FeudSim:
	var sim := FeudSim.new()
	var valley := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--valley="):
			valley = a.get_slice("=", 1).to_int()
	sim.start(seed_value, valley)
	if not "--nofog" in OS.get_cmdline_user_args():
		sim.hide()
	var bots := [FeudBot.new(0, skills[0], seed_value), FeudBot.new(1, skills[1], seed_value + 77)]
	var t0 := Time.get_ticks_msec()
	var firsts := {}
	var slowest := 0
	while sim.winner < 0 and sim.time < LIMIT * 60.0:
		var u := Time.get_ticks_usec()
		for b: FeudBot in bots:
			b.think(sim)
		sim.step()
		slowest = maxi(slowest, Time.get_ticks_usec() - u)
		for e: Array in sim.events:
			var key := ""
			match int(e[0]):
				FeudSim.Ev.FALL: key = "blood"
				FeudSim.Ev.BURNT: key = "burnt"
				FeudSim.Ev.COLLECT: key = "spoils"
				FeudSim.Ev.TRAINED: key = "company" if not D.UNITS[int(e[3])].has("great") else str(D.UNITS[int(e[3])].name)
				FeudSim.Ev.BUILT: key = {D.Build.YARD: "yard", D.Build.CASTLE: "castle", D.Build.DEEP: "deep", D.Build.WORKS: "works"}.get(int(e[3]), "")
			if key != "" and not firsts.has(key):
				firsts[key] = clock(sim.time)
		if log_on and sim.ticks % 600 == 0:
			var line := "%5s" % clock(sim.time)
			for s in sim.sides:
				var n := {}
				for c: FeudSim.Company in sim.side_companies(s.id):
					n[c.type] = int(n.get(c.type, 0)) + 1
				line += "  | Fe %4d +%.1f -%.1f  Fo %4d +%2d -%2d eat %2d  M%d F%d Y%d T%d C%d D%d  ma%d sp%d ar%d ri%d / A%d X%d K%d T%d %s" % [s.iron, s.iron_in, s.iron_out, s.food, s.food_in, s.food_out, s.upkeep,
					sim.side_buildings(s.id, D.Build.MINE).size(), sim.side_buildings(s.id, D.Build.FARM).size(), sim.side_buildings(s.id, D.Build.YARD).size(), sim.side_buildings(s.id, D.Build.TOWER).size(), sim.side_buildings(s.id, D.Build.CASTLE).size(), sim.side_buildings(s.id, D.Build.DEEP).size(),
					n.get(1, 0), n.get(2, 0), n.get(3, 0), n.get(4, 0), n.get(5, 0), n.get(6, 0), n.get(7, 0), n.get(8, 0), ["wait", "ATK", "DEF"][(bots[s.id] as FeudBot).state]]
			print(line, "  spoils ", int(sim.spoils.reduce(func(a: float, p: Dictionary) -> float: return a + float(p.iron), 0.0)))
	if brief:
		return sim
	print("[feud-match] seed %d skills %s: winner %d at %s, firsts %s" % [seed_value, skills, sim.winner, clock(sim.time), firsts])
	for s in sim.sides:
		print("    side %d mined %d spoils %d killed %d lost %d trained %d burnt %d" % [s.id, s.stats.mined, s.stats.spoils, s.stats.killed, s.stats.lost, s.stats.trained, s.stats.burnt])
	print("    %d ticks in %d ms, slowest %d us" % [sim.ticks, Time.get_ticks_msec() - t0, slowest])
	return sim

## The mean of five fights from slightly different places: one alone may go either way.
static func duel(a: Dictionary, b: Dictionary) -> float:
	var sum := 0.0
	for i in 5:
		sum += _duel(a, b, i + 1) / 5.0
	return sum

## Fights `a` against `b` (type -> count) on open ground; returns the share of worth left, + for a.
static func _duel(a: Dictionary, b: Dictionary, seed_value: int) -> float:
	var sim := FeudSim.new()
	sim.start(seed_value)
	var total := [0.0, 0.0]
	var mid := Vector2(82, 98)
	var luck := RandomNumberGenerator.new()
	luck.seed = seed_value
	for s in 2:
		var ids := []
		var army: Dictionary = [a, b][s]
		for type: int in army:
			for i in int(army[type]):
				var c := sim.add_company(s, type, mid + Vector2(-20 if s == 0 else 20, (ids.size() % 6 - 2.5) * 5.0) + Vector2((ids.size() / 6) * (-5 if s == 0 else 5), 0) + Vector2(luck.randf_range(-1.5, 1.5), luck.randf_range(-1.5, 1.5)))
				ids.append(c.id)
				total[s] += FeudBot.worth(c)
		sim.order_move(ids, mid + Vector2(20 if s == 0 else -20, 0), true)
	sim.sides[0].food = 1e6
	sim.sides[1].food = 1e6
	for i in 1200:
		sim.step()
		var left := [0.0, 0.0]
		for c: FeudSim.Company in sim.companies.values():
			if D.is_soldier(c.type):
				left[c.side] += FeudBot.worth(c)
		if left[0] <= 0.0 or left[1] <= 0.0 or i == 1199:
			return left[0] / total[0] - left[1] / total[1]
	return 0.0

## Castle companies against what their price buys, three a side.
static func duels2() -> void:
	var worth := {}
	for t: int in D.UNITS:
		worth[t] = float(D.UNITS[t].iron) + float(D.UNITS[t].food) * 0.25
	for p: Array in [[5, 2], [5, 3], [5, 4], [6, 5], [6, 2], [7, 6], [7, 3], [7, 2], [7, 5], [4, 6]]:
		var na := 3
		var nb := maxi(1, roundi(na * worth[p[0]] / worth[p[1]]))
		print("[feud-duel] %d %s v %d %s: %+.2f" % [na, D.UNITS[p[0]].short, nb, D.UNITS[p[1]].short, duel({p[0]: na}, {p[1]: nb})])
	for t: int in [9, 10, 11]:
		var n := {2: roundi(worth[t] / worth[2]), 4: roundi(worth[t] / worth[4]), 5: maxi(1, roundi(worth[t] / worth[5])), 7: maxi(1, roundi(worth[t] / worth[7])), 8: maxi(1, roundi(worth[t] / worth[8]))}
		for f: int in n:
			print("[feud-duel] 1 %s v %d %s: %+.2f" % [D.UNITS[t].short, n[f], D.UNITS[f].short, duel({t: 1}, {f: n[f]})])
	print("[feud-duel] mixed Castle (2 arms 2 bolts 1 knights) v 6 spears 6 archers 5 riders: %+.2f" % duel({5: 2, 6: 2, 7: 1}, {2: 6, 3: 6, 4: 5}))

static func duels() -> void:
	var names := {2: "spears", 3: "archers", 4: "riders"}
	for n in [1, 3, 8]:
		for p: Array in [[2, 4], [4, 3], [3, 2]]:
			# Equal worth: spears 115, archers 120, riders 155.
			var w := {2: 115.0, 3: 120.0, 4: 155.0}
			var na := maxi(1, roundi(n * 120.0 / w[p[0]]))
			var nb := maxi(1, roundi(n * 120.0 / w[p[1]]))
			print("[feud-duel] %d %s v %d %s: %+.2f" % [na, names[p[0]], nb, names[p[1]], duel({p[0]: na}, {p[1]: nb})])
	print("[feud-duel] mixed 4sp+4ar v 8 spears: %+.2f" % duel({2: 4, 3: 4}, {2: 8}))
	print("[feud-duel] mixed 4sp+4ar v 6 riders: %+.2f" % duel({2: 4, 3: 4}, {4: 6}))
