extends SceneTree
## Keepline balance report, headless (no assertions): plays many bot rounds
## straight on KeepSim and prints how they went, to tune pacing by numbers.
##   $GODOT --headless --path . -s res://tests/keep_balance.gd [-- --rounds=40]
## Per layout (2, 3, 4 keeps) and skill: round length, when the first brick
## and the first keep fall, how many knock-outs come only once the keeps
## crumble, bricks lost to sparks vs the crumble, catches and what a release
## does in the next 2 s, power-ups and whether their owner wins, and wins by
## seat (fairness). Then mixed skills: does a hard bot beat easy ones?

const DT := 1.0 / 60.0
const LAYOUTS := {2: [0, 2], 3: [0, 1, 2], 4: [0, 1, 2, 3]}

var rounds := 30

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rounds="):
			rounds = int(a.get_slice("=", 1))
	for n: int in [2, 3, 4]:
		for skill in range(3):
			var skills: Array = []
			for i in range(n):
				skills.append(skill)
			_report("%d keeps, skill %d" % [n, skill], LAYOUTS[n], skills)
	_report("4 keeps, hard vs 3 easy (seat 0 hard)", [0, 1, 2, 3], [2, 0, 0, 0])
	_report("4 keeps, hard vs 3 normal (seat 0 hard)", [0, 1, 2, 3], [2, 1, 1, 1])
	_report("2 keeps, normal vs easy (seat 0 normal)", [0, 2], [1, 0])
	print("== a player who chases the spark they see, view L s late (seat 0) vs a normal bot, 60 s x %d" % rounds)
	for lag: Array in [[0.0, 0.0], [0.08, 0.0], [0.08, 0.08], [0.18, 0.0], [0.18, 0.18]]:
		_lag_report(float(lag[0]), float(lag[1]))
	preload("res://tests/test_quit.gd").now(self, 0)

## Seat 0 is a simple "human": it slides its ward toward the nearest
## incoming spark as it saw it `lag` seconds ago (no reading ahead). Its ward
## is remote (set directly, as reports set it) with `grace`. How often does
## it block, compared with no lag?
func _lag_report(lag: float, grace: float) -> void:
	var blocks := 0
	var misses := 0
	var saves := 0
	for r in range(rounds):
		var sim := KeepSim.new(r * 613 + 9)
		sim.powerups = false
		sim.start_round([0, 2])
		var bot := KeepBot.new(2, 1, r + 5)
		var s := sim.seats[0]
		s.remote = true
		s.grace = grace
		var history: Array = []
		var c := KeepSim.corner(0)
		while sim.time < 60.0 and not sim.over:
			bot.think(sim, DT)
			var seen: Array = []
			for b: KeepSim.Ball in sim.balls:
				seen.append([b.pos, b.vel, b.wait > 0.0 or b.held_by >= 0 or b.pend])
			history.append([sim.time, seen])
			while history.size() > 1 and float(history[1][0]) <= sim.time - lag:
				history.pop_front()
			var view: Array = history[0][1]
			var target := 0.0
			var best := INF
			for v: Array in view:
				var p: Vector2 = v[0]
				var vel: Vector2 = v[1]
				if bool(v[2]) or (p - c).dot(vel) >= 0.0:
					continue
				# No reading ahead: the ward goes where the spark is drawn.
				var d := p.distance_to(c)
				if d < best and d < 560.0:
					best = d
					target = angle_difference(KeepSim.mid_angle(0), (p - c).angle())
			var step := KeepSim.WARD_SPEED * DT
			s.off = clampf(s.off + clampf(target - s.off, -step, step), -sim.off_limit(0), sim.off_limit(0))
			sim.step(DT)
			for ev: Array in sim.drain_events():
				if int(ev[0]) == KeepSim.Ev.WARD and int(ev[1]) == 0:
					blocks += 1
				elif int(ev[0]) == KeepSim.Ev.BRICK and int(ev[1]) == 0:
					misses += 1
		saves += sim.saves
	print("   lag %3d ms, grace %3d ms: blocks %d, bricks lost %d (%.0f%% blocked), saves %d" % [
		lag * 1000.0, grace * 1000.0, blocks, misses, 100.0 * blocks / maxi(1, blocks + misses), saves])

func _report(label: String, layout: Array, skills: Array) -> void:
	var lens: Array = []
	var first_brick: Array = []
	var first_ko: Array = []
	var kos := 0
	var kos_late := 0
	var decider_late := 0
	var by_spark := 0
	var by_crumble := 0
	var catches := 0
	var releases := 0
	var release_brick := 0
	var release_ko := 0
	var powers := {0: 0, 1: 0}
	var power_owner_won := 0
	var power_rounds := 0
	## Per power: [pickups whose keep went on to win, pickups].
	var by_kind := {0: [0, 0], 1: [0, 0]}
	var mend_gain := 0
	var wins := {}
	var ward_hits := 0
	for r in range(rounds):
		var sim := KeepSim.new(r * 977 + layout.size() * 31 + int(skills[0]) * 7 + 3)
		sim.start_round(layout)
		var bots: Array = []
		for k in range(layout.size()):
			bots.append(KeepBot.new(int(layout[k]), int(skills[k]), r * 131 + k + 1))
		var fb := -1.0
		var fk := -1.0
		var last_ko_t := 0.0
		## ball id -> [release time, seat]
		var rel := {}
		var powered := {}
		var picks: Array = []
		while not sim.over and sim.time < KeepSim.HARD_CAP + 5.0:
			for bot: KeepBot in bots:
				bot.think(sim, DT)
			sim.step(DT)
			for ev: Array in sim.drain_events():
				match int(ev[0]):
					KeepSim.Ev.BRICK:
						by_spark += 1
						if fb < 0.0:
							fb = sim.time
						for id: int in rel.keys():
							if sim.time - float(rel[id][0]) < 2.0 and int(rel[id][1]) != int(ev[1]):
								release_brick += 1
								rel.erase(id)
								break
					KeepSim.Ev.CRUMBLE:
						by_crumble += 1
					KeepSim.Ev.HEART:
						kos += 1
						last_ko_t = sim.time
						if sim.time >= KeepSim.CRUMBLE_AT:
							kos_late += 1
						if fk < 0.0:
							fk = sim.time
						for id: int in rel.keys():
							if sim.time - float(rel[id][0]) < 2.0 and int(rel[id][1]) == int(ev[2]):
								release_ko += 1
					KeepSim.Ev.CATCH:
						catches += 1
					KeepSim.Ev.RELEASE:
						releases += 1
						rel[int(ev[2])] = [sim.time, int(ev[1])]
					KeepSim.Ev.WARD:
						ward_hits += 1
					KeepSim.Ev.POWER:
						powers[int(ev[2])] += 1
						powered[int(ev[1])] = true
						picks.append([int(ev[1]), int(ev[2])])
		lens.append(sim.time)
		first_brick.append(fb)
		first_ko.append(fk)
		if last_ko_t >= KeepSim.CRUMBLE_AT:
			decider_late += 1
		wins[sim.winner] = int(wins.get(sim.winner, 0)) + 1
		for pk: Array in picks:
			by_kind[pk[1]][1] += 1
			if pk[0] == sim.winner:
				by_kind[pk[1]][0] += 1
		if not powered.is_empty():
			power_rounds += 1
			if powered.has(sim.winner):
				power_owner_won += 1
	print("== %s (%d rounds)" % [label, rounds])
	print("   length    mean %5.1f  median %5.1f  min %5.1f  max %5.1f" % [_mean(lens), _median(lens), lens.min(), lens.max()])
	print("   1st brick mean %5.1f   1st KO mean %5.1f  median %5.1f" % [_mean(first_brick), _mean(first_ko), _median(first_ko)])
	print("   KOs %d, %d%% after the crumble starts; round decided after it: %d%%" % [kos, 100 * kos_late / maxi(1, kos), 100 * decider_late / rounds])
	print("   bricks: sparks %d, crumble %d   ward hits/round %.0f" % [by_spark, by_crumble, float(ward_hits) / rounds])
	print("   catches %d releases %d -> brick in 2 s %d, KO %d" % [catches, releases, release_brick, release_ko])
	print("   powers wide %d mend %d; a powered keep won %d of %d rounds; taker won: wide %d%%, mend %d%% (even odds %d%%)" % [
		powers[0], powers[1], power_owner_won, power_rounds,
		100 * by_kind[0][0] / maxi(1, by_kind[0][1]), 100 * by_kind[1][0] / maxi(1, by_kind[1][1]), 100 / layout.size()])
	var w := []
	for s: int in layout:
		w.append("seat %d: %d" % [s, int(wins.get(s, 0))])
	print("   wins " + ", ".join(w))

func _mean(a: Array) -> float:
	var s := 0.0
	var n := 0
	for x: float in a:
		if x >= 0.0:
			s += x
			n += 1
	return s / maxi(1, n)

func _median(a: Array) -> float:
	var b: Array = a.filter(func(x: float) -> bool: return x >= 0.0)
	if b.is_empty():
		return -1.0
	b.sort()
	return float(b[b.size() / 2])
