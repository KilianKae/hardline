extends SceneTree
## Bot against bot, headless: how Feudline's matches run. For tuning, and the balance checks of
## tests/feud_sim_test.gd run on the same pieces.
##
##   $GODOT --headless --path . -s res://tests/feud_match_test.gd -- --games=4 --skills=1,1 --seed=1 [--log] [--duel] [--duel2] [--dull=0] [--tune=0.6,6,7,1.4,1] [--lands=2]
##
## --log prints both sides every minute; --duel only fights equal-cost groups of each kind. --dull: that side never
## uses a skill.

const D = preload("res://scripts/feud/feud_data.gd")
static var LIMIT := 25.0   # minutes (--limit=)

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
		if a.begins_with("--limit="): LIMIT = a.get_slice("=", 1).to_float()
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
	var lands := 1   # realms on each side: 2 is 2 v 2, the skills then go to west and east
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lands="):
			lands = a.get_slice("=", 1).to_int()
	sim.start(seed_value, valley, lands)
	if not "--nofog" in OS.get_cmdline_user_args():
		sim.hide()
	var bots := []
	for i in lands * 2:
		bots.append(FeudBot.new(i, skills[i % 2], seed_value + i * 77))
	var t0 := Time.get_ticks_msec()
	var firsts := {}
	var dull := -1
	var host := []   # the largest army each had
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dull="):
			dull = a.get_slice("=", 1).to_int()
	host.resize(lands * 2)
	host.fill(0)
	var slowest := 0
	while sim.winner < 0 and sim.time < LIMIT * 60.0:
		var u := Time.get_ticks_usec()
		for b: FeudBot in bots:
			b.think(sim)
		if dull >= 0:   # what the skills are worth: one side does without
			sim.sides[dull].wits = 0.0
		sim.step()
		slowest = maxi(slowest, Time.get_ticks_usec() - u)
		if sim.ticks % 50 == 0:
			for s in lands * 2:
				host[s] = maxi(host[s], sim.side_units(s).filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)).size())
		for e: Array in sim.events:
			var key := ""
			match int(e[0]):
				FeudSim.Ev.FALL: key = "blood"
				FeudSim.Ev.LORD: key = "Lord %d" % e[2]
				FeudSim.Ev.BURNT: key = "burnt"
				FeudSim.Ev.COLLECT: key = "spoils"
				FeudSim.Ev.TRAINED: key = "soldier" if not D.UNITS[int(e[3])].has("great") else str(D.UNITS[int(e[3])].name)
				FeudSim.Ev.BUILT: key = {D.Build.YARD: "yard", D.Build.CASTLE: "castle", D.Build.DEEP: "deep", D.Build.WORKS: "works"}.get(int(e[3]), "")
			if key != "" and not firsts.has(key):
				firsts[key] = clock(sim.time)
		if log_on and sim.ticks % 600 == 0:
			var line := "%5s" % clock(sim.time)
			for s in sim.sides:
				var n := {}
				for c: FeudSim.Unit in sim.side_units(s.id):
					n[c.type] = int(n.get(c.type, 0)) + 1
				line += "  | Fe %4d +%.1f -%.1f  Fo %4d +%2d -%2d eat %2d  M%d F%d Y%d T%d C%d D%d  ma%d sp%d ar%d ri%d ax%d / A%d X%d K%d T%d m%d %s" % [s.iron, s.iron_in, s.iron_out, s.food, s.food_in, s.food_out, s.upkeep,
					sim.side_buildings(s.id, D.Build.MINE).size(), sim.side_buildings(s.id, D.Build.FARM).size(), sim.side_buildings(s.id, D.Build.YARD).size(), sim.side_buildings(s.id, D.Build.TOWER).size(), sim.side_buildings(s.id, D.Build.CASTLE).size(), sim.side_buildings(s.id, D.Build.DEEP).size(),
					n.get(1, 0), n.get(2, 0), n.get(3, 0), n.get(4, 0), n.get(12, 0), n.get(5, 0), n.get(6, 0), n.get(7, 0), n.get(8, 0), n.get(13, 0), ["wait", "ATK", "DEF"][(bots[s.id] as FeudBot).state]]
			print(line, "  spoils ", int(sim.spoils.reduce(func(a: float, p: Dictionary) -> float: return a + float(p.iron), 0.0)))
	if brief:
		return sim
	print("[feud-match] seed %d skills %s: winner %d at %s, largest armies %s, firsts %s" % [seed_value, skills, sim.winner, clock(sim.time), host, firsts])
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
				var c := sim.add_unit(s, type, mid + Vector2(-16 if s == 0 else 16, (ids.size() % 10 - 4.5) * 2.3) + Vector2((ids.size() / 10) * (-2.3 if s == 0 else 2.3), 0) + Vector2(luck.randf_range(-0.5, 0.5), luck.randf_range(-0.5, 0.5)))
				ids.append(c.id)
				total[s] += FeudBot.worth(c)
		sim.order_move(ids, mid + Vector2(20 if s == 0 else -20, 0), true)
	for s in sim.sides:   # everybody uses his skill as he sees fit
		for t: int in s.auto:
			s.auto[t] = true
	sim.sides[0].food = 1e6
	sim.sides[1].food = 1e6
	for i in 1200:
		sim.step()
		var left := [0.0, 0.0]
		for c: FeudSim.Unit in sim.units.values():
			if D.is_soldier(c.type):
				left[c.side] += FeudBot.worth(c)
		if left[0] <= 0.0 or left[1] <= 0.0 or i == 1199:
			return left[0] / total[0] - left[1] / total[1]
	return 0.0

static func price(t: int) -> float:
	return float(D.UNITS[t].iron) + float(D.UNITS[t].food) * 0.25

## `n` of one kind against as many of another as the same price buys.
static func even(a: int, b: int, n: int) -> float:
	var nb := maxi(1, roundi(n * price(a) / price(b)))
	var out := duel({a: n}, {b: nb})
	print("[feud-duel] %-28s %+.2f" % ["%s v %s" % [D.some(a, n), D.some(b, nb)], out])
	return out

## The Castle's men and the Great Works against what their price buys.
static func duels2() -> void:
	for p: Array in [[5, 2], [5, 3], [5, 4], [5, 12], [6, 5], [6, 2], [7, 6], [7, 3], [7, 2], [7, 5], [7, 12], [4, 6]]:
		even(p[0], p[1], 6 if p[0] != 4 else 15)
	for t: int in [9, 10, 11]:
		for f: int in [2, 3, 4, 5, 7, 8, 12]:
			even(t, f, 1)

static func duels() -> void:
	for n in [2, 6, 16]:
		for p: Array in [[2, 4], [4, 3], [3, 12], [12, 2], [2, 3], [4, 12]]:
			even(p[0], p[1], n)
	print("[feud-duel] mixed 10sp+10ar v 20 spears: %+.2f" % duel({2: 10, 3: 10}, {2: 20}))
	print("[feud-duel] mixed 10sp+10ar v 15 riders: %+.2f" % duel({2: 10, 3: 10}, {4: 15}))
	print("[feud-duel] 6 arms+2 monks v 8 arms: %+.2f" % duel({5: 6, 13: 2}, {5: 8}))
