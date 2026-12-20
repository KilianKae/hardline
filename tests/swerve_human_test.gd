extends SceneTree
## Swerveline balance with modelled people (SwerveHuman: reaction delay,
## short look-ahead, noisy judgement; keys all-or-nothing with a shortest
## press, a pad analog and shaky), headless:
##
##   $GODOT --headless --path . -s res://tests/swerve_human_test.gd [-- --rounds=10]
##
## Every model (novice / casual / expert, on keys and on a pad) plays rounds
## against three bots of each skill on freshly generated arenas, its start
## spot rotating. Measured per pairing: the model's win share, how long it
## lasts, time to the first crash and to the first exciting moment (a
## crash, an orb taken, a squeeze through a gap), round length. Then four
## equal bots play many rounds to check no start spot wins more than its
## share. Also: how crashes happen (a rival's trail, your own, the wall),
## cut-offs a round and those by spirits (--no-spirits for the old rules).
## Prints a table and `[swerve-human] OK/FAIL` lines; exit 1 on a FAIL.

const Quit = preload("res://tests/test_quit.gd")
const MODELS := [["novice", "keys"], ["novice", "pad"], ["casual", "keys"], ["casual", "pad"], ["expert", "keys"], ["expert", "pad"]]

var _fails := 0
var _passes := 0
var _rounds := 10
var _spirits := true
## Over every round: crashes by cause, cut-offs (and those from spirits), the
## model's own cuts.
var _tally := {"crashes": 0, "rival": 0, "own": 0, "wall": 0, "cuts": 0, "spirit_cuts": 0, "rounds": 0,
	"my_cuts": 0, "my_spirit_cuts": 0, "my_spirit_s": 0.0, "duels": 0}

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rounds="):
			_rounds = maxi(2, a.get_slice("=", 1).to_int())
		if a == "--no-spirits":
			_spirits = false
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
	print("[swerve-human] %s %s" % ["OK  " if ok else "FAIL", what])

## One round: the model at `spot`, bots of `skill` elsewhere.
func _round(seed: int, model: Array, skill: int, spot: int, n := 4) -> Dictionary:
	var sim := SwerveSim.new()
	sim.start(SwerveArena.generate(seed, n), range(n), seed)
	sim.spirits_on = _spirits
	var human := SwerveHuman.new(str(model[0]), str(model[1]), seed * 7 + 1)
	var bots: Array = []
	for i in range(n):
		bots.append(SwerveBot.new(skill, seed * 13 + i))
	var first_crash := -1.0
	var first_fun := -1.0
	while not sim.over() and sim.tick < 60 * 120:
		var turns := {}
		for h in sim.heads:
			if h.alive:
				turns[h.slot] = human.control(sim, h, SwerveSim.DT) if h.slot == spot else (bots[h.slot] as SwerveBot).think(sim, h, SwerveSim.DT)
			elif h.spirit:
				turns[h.slot] = human.control(sim, h, SwerveSim.DT) if h.slot == spot else (bots[h.slot] as SwerveBot).spirit_think(sim, h, SwerveSim.DT)
				if h.slot == spot:
					_tally.my_spirit_s += SwerveSim.DT
		sim.step(turns)
		for e: Array in sim.events:
			var k := int(e[0])
			if k == SwerveSim.Ev.CRASH:
				_tally.crashes += 1
				var by := int(e[2])
				if by == -2 or by == -3:
					_tally.wall += 1
				elif by == int(e[1]):
					_tally.own += 1
				else:
					_tally.rival += 1
			elif k == SwerveSim.Ev.CUT:
				_tally.cuts += 1
				var spirit := sim.head(int(e[1])).spirit
				if spirit:
					_tally.spirit_cuts += 1
				if int(e[1]) == spot:
					_tally.my_cuts += 1
					if spirit:
						_tally.my_spirit_cuts += 1
			elif k == SwerveSim.Ev.DUEL:
				_tally.duels += 1
			if k == SwerveSim.Ev.CRASH and first_crash < 0.0:
				first_crash = sim.time()
			if first_fun < 0.0 and k in [SwerveSim.Ev.CRASH, SwerveSim.Ev.ORB_TAKE, SwerveSim.Ev.SQUEEZE]:
				first_fun = sim.time()
	_tally.rounds += 1
	var me := sim.head(spot)
	return {
		"won": me.alive or (me.place == 1 and sim.alive_count() == 0 and _alone_first(sim, spot)),
		"life": (me.crash_tick if me.crash_tick > 0 else sim.tick) * SwerveSim.DT,
		"len": sim.time(), "first_crash": first_crash, "first_fun": first_fun, "place": me.place,
		"points": me.points,
	}

func _alone_first(sim: SwerveSim, slot: int) -> bool:
	for h in sim.heads:
		if h.slot != slot and h.place == 1:
			return false
	return true

func _median(xs: Array) -> float:
	var v := xs.filter(func(x: float) -> bool: return x >= 0.0)
	if v.is_empty():
		return -1.0
	v.sort()
	return float(v[v.size() / 2])

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var share := {}
	var lens := {}
	print("[swerve-human] %d rounds per pairing, 4 heads each" % _rounds)
	print("[swerve-human] %-14s %-7s %6s %7s %7s %8s %8s %7s" % ["model", "bots", "wins", "life s", "pts", "1st out", "1st fun", "round"])
	for model: Array in MODELS:
		for skill in range(3):
			var wins := 0
			var life := 0.0
			var pts := 0.0
			var firsts: Array = []
			var funs: Array = []
			var ls: Array = []
			for r in range(_rounds):
				var res := _round(20000 + skill * 1000 + r * 7 + MODELS.find(model) * 101, model, skill, r % 4)
				wins += 1 if res.won else 0
				life += float(res.life)
				pts += float(res.points)
				firsts.append(float(res.first_crash))
				funs.append(float(res.first_fun))
				ls.append(float(res.len))
			var key := "%s/%s" % model
			share[key + "/" + str(skill)] = float(wins) / _rounds
			lens[key + "/" + str(skill)] = ls.reduce(func(a: float, b: float) -> float: return a + b) / ls.size()
			print("[swerve-human] %-14s %-7s %5.0f%% %7.1f %7.1f %8.1f %8.1f %7.1f" % [key, SwerveBot.skill_name(skill), 100.0 * wins / _rounds,
				life / _rounds, pts / _rounds, _median(firsts), _median(funs), lens[key + "/" + str(skill)]])
			if skill == 0:
				_check(_median(funs) <= 10.0, "%s vs easy bots: something happens within 10 s (median %.1f s)" % [key, _median(funs)])
	# The ladder of skill: people with more of it win more, bots with more of it beat people.
	var nov_easy := (float(share["novice/keys/0"]) + float(share["novice/pad/0"])) * 0.5
	var nov_hard := (float(share["novice/keys/2"]) + float(share["novice/pad/2"])) * 0.5
	var exp_easy := (float(share["expert/keys/0"]) + float(share["expert/pad/0"])) * 0.5
	var exp_norm := (float(share["expert/keys/1"]) + float(share["expert/pad/1"])) * 0.5
	var exp_hard := (float(share["expert/keys/2"]) + float(share["expert/pad/2"])) * 0.5
	var cas_norm := (float(share["casual/keys/1"]) + float(share["casual/pad/1"])) * 0.5
	_check(nov_easy >= 0.15, "a novice beats easy bots now and then (%.0f%% of rounds; a fair share is 25%%)" % (nov_easy * 100.0))
	_check(nov_hard <= 0.25, "hard bots are too good for a novice (%.0f%%)" % (nov_hard * 100.0))
	_check(exp_easy >= 0.5, "an expert wins most rounds against easy bots (%.0f%%)" % (exp_easy * 100.0))
	_check((exp_hard + exp_norm) * 0.5 >= 0.15, "an expert takes rounds off normal and hard bots (%.0f%% and %.0f%%)" % [exp_norm * 100.0, exp_hard * 100.0])
	_check(cas_norm >= 0.1, "a casual player gets rounds off normal bots (%.0f%%)" % (cas_norm * 100.0))
	var keys := 0.0
	var pads := 0.0
	for p in ["novice", "casual", "expert"]:
		for k in range(3):
			keys += float(share["%s/keys/%d" % [p, k]])
			pads += float(share["%s/pad/%d" % [p, k]])
	_check(absf(keys - pads) / 9.0 < 0.15, "keys and pad are about even (%.0f%% vs %.0f%% average win share)" % [keys / 9.0 * 100.0, pads / 9.0 * 100.0])
	var cas_len := (float(lens["casual/keys/1"]) + float(lens["casual/pad/1"])) * 0.5
	_check(cas_len >= 14.0 and cas_len <= 40.0, "a casual player's rounds against normal bots last %.1f s (15-40 s wanted)" % cas_len)
	# Interaction: how crashes happen, and how often a trail takes someone out.
	var tc := maxf(1.0, float(_tally.crashes))
	var model_rounds := float(_tally.rounds)
	print("[swerve-human] crashes (model rounds): %d · into a rival's trail %.0f%% · own trail %.0f%% · wall/obstacle %.0f%%" % [_tally.crashes,
		100.0 * _tally.rival / tc, 100.0 * _tally.own / tc, 100.0 * _tally.wall / tc])
	print("[swerve-human] cut-offs: %.2f a round (%d, %d by spirits) · the model cut %d (%d as a spirit) · %.1f s a round as a spirit" % [
		_tally.cuts / model_rounds, _tally.cuts, _tally.spirit_cuts, _tally.my_cuts, _tally.my_spirit_cuts, _tally.my_spirit_s / model_rounds])
	if _spirits:
		_check(float(_tally.cuts) / model_rounds >= 0.8, "trails take rivals out: %.2f cut-offs a round" % (_tally.cuts / model_rounds))
		_check(_tally.spirit_cuts > 0 and _tally.my_spirit_cuts > 0, "spirits cut people off (%d), the modelled people's too (%d)" % [_tally.spirit_cuts, _tally.my_spirit_cuts])
	# Start spots: four equal bots, every spot should win about a quarter.
	# The spots rotate between the bots each round, so a bot's luck isn't
	# counted as its spot's.
	var spot_wins := [0, 0, 0, 0]
	var total := 0
	var fair_rounds := _rounds * 8
	for r in range(fair_rounds):
		var a := SwerveArena.generate(50000 + r, 4)
		var rot := r % 4
		var sp: Array = []
		for i in range(4):
			sp.append(a.spawns[(i + rot) % 4])
		a.spawns = sp
		var sim := SwerveSim.new()
		sim.start(a, [0, 1, 2, 3], r)
		var bots: Array = []
		for i in range(4):
			bots.append(SwerveBot.new(1, hash([r, i])))
		while not sim.over() and sim.tick < 60 * 120:
			var turns := {}
			for h in sim.heads:
				if h.alive:
					turns[h.slot] = (bots[h.slot] as SwerveBot).think(sim, h, SwerveSim.DT)
			sim.step(turns)
		for h in sim.heads:
			if h.alive:
				spot_wins[(h.slot + rot) % 4] += 1
				total += 1
	var lo: int = spot_wins.min()
	var hi: int = spot_wins.max()
	_check(total > 0 and float(hi - lo) / total <= 0.2, "no start spot wins much more than its share: %s of %d rounds" % [str(spot_wins), total])
	print("[swerve-human] %d checks, %d failed, %d ms" % [_passes + _fails, _fails, Time.get_ticks_msec() - t0])
	Quit.now(self, 1 if _fails > 0 else 0)
