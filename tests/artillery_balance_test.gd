extends SceneTree
## Arcline fairness and aim, headless, over many generated maps:
##
##   $GODOT --headless --path . -s res://tests/artillery_balance_test.gd [-- --maps=240 --shot-maps=20 --duels=30]
##
## 1. Spawns: the host's reroll loop (ArcSim.spawn_problem) over every style
##    and 2-8 cannons. Counts rerolls; fails if any map stays unfair.
## 2. First shot: a noiseless bot fires the opening shot at every rival with
##    every shell; no cannon may die to it (fails on a kill).
## 3. Aim curve: each bot skill fires again and again at one sitting target,
##    with the wind changing between shots as in a match; prints the hit
##    rate by shot number (a hit: any damage to the target).
## Prints `[arc-bal]` lines; exit code 1 on failure.

const STYLES := 4
const COUNTS := [2, 3, 4, 5, 6, 8]

var failures: Array[String] = []
var maps := 240
## Opening-shot maps, and duels per bot skill for the aim curve.
var shot_maps := 20
var duels := 30
## --skill=<0..2>: only that skill's aim curve (and skip the rest; for parallel runs).
var only_skill := -1

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--maps="):
			maps = maxi(4, a.get_slice("=", 1).to_int())
		elif a.begins_with("--shot-maps="):
			shot_maps = maxi(2, a.get_slice("=", 1).to_int())
		elif a.begins_with("--skill="):
			only_skill = clampi(a.get_slice("=", 1).to_int(), 0, 2)
		elif a.begins_with("--duels="):
			duels = maxi(2, a.get_slice("=", 1).to_int())
	var t0 := Time.get_ticks_msec()
	if only_skill < 0:
		_spawns()
		_first_shot()
	_aim_curve()
	print("[arc-bal] %d ms" % (Time.get_ticks_msec() - t0))
	print("[arc-bal] passed=%s failed=%d %s" % [str(failures.is_empty()), failures.size(), "; ".join(failures.slice(0, 8))])
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

## The host's own loop (ArcServer._start_round), returning [sim, rerolls].
static func make_round(seed_v: int, style: int, n: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var spots: Array = []
	for i in range(n):
		spots.append(i)
	for i in range(n - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: int = spots[i]
		spots[i] = spots[j]
		spots[j] = tmp
	var w := 1920.0 if n <= 4 else 2560.0
	var sim: ArcSim
	var rerolls := 0
	for attempt in range(ArcSim.FAIR_TRIES):
		sim = ArcSim.new()
		sim.generate(seed_v + attempt * 7919, style, w)
		sim.place(spots)
		if sim.spawn_problem() == "":
			break
		rerolls += 1
	sim.roll_wind(true)
	return [sim, rerolls]

func _spawns() -> void:
	var why := {}
	var rerolled := 0
	var unfair := 0
	var total := 0
	var worst := 0
	for m in range(maps):
		var style := m % STYLES
		var n: int = COUNTS[m % COUNTS.size()]
		var seed_v := 1000 + m * 31
		# What the first try's problem was, for the histogram.
		var probe := ArcSim.new()
		probe.generate(seed_v, style, 1920.0 if n <= 4 else 2560.0)
		var spots: Array = []
		for i in range(n):
			spots.append(i)
		probe.place(spots)
		var p := probe.spawn_problem()
		if p != "":
			why[p] = int(why.get(p, 0)) + 1
		var r := make_round(seed_v, style, n)
		var sim: ArcSim = r[0]
		total += 1
		worst = maxi(worst, int(r[1]))
		if int(r[1]) > 0:
			rerolled += 1
		if sim.spawn_problem() != "":
			unfair += 1
	print("[arc-bal] spawns: %d maps, %d needed a reroll (most %d), %d still unfair; first-try problems %s" % [total, rerolled, worst, unfair, str(why)])
	_check(unfair == 0, "%d maps kept unfair spawns" % unfair)

func _first_shot() -> void:
	var kills := 0
	var shots := 0
	var max_dmg := 0
	var dmg_hist := [0, 0, 0, 0, 0]  # 0, 1-29, 30-54, 55-79, 80+
	var n_maps := shot_maps
	for m in range(n_maps):
		var n: int = COUNTS[m % COUNTS.size()]
		var r := make_round(5000 + m * 17, m % STYLES, n)
		var sim: ArcSim = r[0]
		var me := sim.cannons[0]
		for t in sim.cannons:
			if t == me:
				continue
			for kind in range(4):
				var bot := ArcBot.new(me.seat, 2, 77 + m)
				bot.perfect = true
				bot.target_seat = t.seat
				ArcBot.force_shell = kind if kind > 0 else -1
				bot.begin(sim)
				var guard := 0
				while not bot.ready and guard < 400:
					bot.think(0.05)
					guard += 1
				ArcBot.force_shell = -1
				var s := sim.clone()
				var rec := s.fire(me.seat, bot.angle, bot.power, bot.shell)
				if rec.is_empty():
					continue
				shots += 1
				var worst := 0
				for c in s.cannons:
					if c.seat != me.seat:
						worst = maxi(worst, ArcSim.HP - c.hp)
						if not c.alive:
							kills += 1
				max_dmg = maxi(max_dmg, worst)
				dmg_hist[0 if worst == 0 else (1 if worst < 30 else (2 if worst < 55 else (3 if worst < 80 else 4)))] += 1
	print("[arc-bal] first shot: %d perfect opening shots, most damage to one cannon %d, damage spread [0, 1-29, 30-54, 55-79, 80+] %s, kills %d" % [shots, max_dmg, str(dmg_hist), kills])
	_check(kills == 0, "an opening shot killed %d times" % kills)
	_check(max_dmg <= ArcSim.SHOT_MAX, "one shot took %d" % max_dmg)

func _aim_curve() -> void:
	const SHOTS := 6
	var n_maps := duels
	for skill in range(3):
		if only_skill >= 0 and skill != only_skill:
			continue
		var hits := []
		var tries := []
		hits.resize(SHOTS)
		tries.resize(SHOTS)
		hits.fill(0)
		tries.fill(0)
		var first_hit_sum := 0.0
		var first_hit_n := 0
		for m in range(n_maps):
			var r := make_round(9000 + m * 13, m % STYLES, 2)
			var sim: ArcSim = r[0]
			var me := sim.cannons[0]
			var target := sim.cannons[1]
			var bot := ArcBot.new(me.seat, skill, 300 + m)
			bot.target_seat = target.seat
			var first := -1
			for k in range(SHOTS):
				bot.begin(sim)
				var guard := 0
				while not bot.ready and guard < 400:
					bot.think(0.05)
					guard += 1
				var hp := target.hp
				var rec := sim.fire(me.seat, bot.angle, bot.power, ArcSim.Shell.STANDARD)
				tries[k] += 1
				var hit := not rec.is_empty() and target.hp < hp
				if hit:
					hits[k] += 1
					if first < 0:
						first = k + 1
				# Keep the target standing, so later shots are measured too.
				target.hp = ArcSim.HP
				target.alive = true
				me.hp = ArcSim.HP
				me.alive = true
				sim.roll_wind()
			if first > 0:
				first_hit_sum += first
				first_hit_n += 1
		var rates: Array = []
		for k in range(SHOTS):
			rates.append("%d%%" % int(round(100.0 * hits[k] / maxf(1.0, tries[k]))))
		print("[arc-bal] skill %d hit rate by shot %s, first hit on shot %.1f on average (%d/%d duels hit within %d)" % [skill, ", ".join(rates), first_hit_sum / maxf(1.0, first_hit_n), first_hit_n, n_maps, SHOTS])

func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
