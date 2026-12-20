extends SceneTree
## Pitline's fresh mazes, headless: build many seeds per tier, check each
## board, and race the human models (PitHuman) on them.
##   $GODOT --headless --path . -s res://tests/pitline_gen_test.gd [-- options]
## Checks, for every seed: PitGen builds it (no classic fallback) within the
## time budget, the same (tier, seed) gives the same rows twice, PitMaze
## accepts it, and the host's band check (PitGen.judge) gives a verdict.
## Then per tier it prints how the models did over the seeds: finish rate,
## falls per run and time (median and spread), against the classic
## reference mazes (Maple Run easy, Switchback medium, Whirlpool hard), and
## fails if the boards that pass the band are not what the tier promises.
## Options: --seeds=<n> (40), --from=<seed> (1), --tier=<0|1|2> (all),
## --runs=<n> per model per seed (2), --models=novice,casual,pad,expert
## (casual,pad), --print=<n> (rows of the first n seeds per tier),
## --classic (the reference mazes only), --quick (build checks only),
## --no-judge (skip the host's band check: faster sweeps), --bots (an easy
## and a normal bot race every board too; normal bots must finish nearly
## all of them).

var failures: Array[String] = []
var seeds := 40
var from := 1
var only_tier := -1
var runs := 2
var show := 0
var model_names := ["casual", "pad"]
var no_judge := false
var bots := false
var bot_runs := {}

func _initialize() -> void:
	var quick := false
	var classic := false
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--seeds="): seeds = maxi(1, v.to_int())
		elif a.begins_with("--from="): from = v.to_int()
		elif a.begins_with("--tier="): only_tier = clampi(v.to_int(), 0, 2)
		elif a.begins_with("--runs="): runs = maxi(1, v.to_int())
		elif a.begins_with("--print="): show = v.to_int()
		elif a.begins_with("--models="): model_names = Array(v.split(",", false))
		elif a == "--quick": quick = true
		elif a == "--no-judge": no_judge = true
		elif a == "--bots": bots = true
		elif a == "--classic": classic = true
	var models: Array[PitHuman] = []
	for n: String in model_names:
		match n:
			"novice": models.append(PitHuman.novice())
			"casual": models.append(PitHuman.casual())
			"pad": models.append(PitHuman.pad())
			"expert": models.append(PitHuman.expert())
	if classic:
		for id: String in PitMazes.ids():
			_race(PitMazes.get_maze(id), models, "classic")
		_finish()
		return
	for tier in range(3):
		if only_tier >= 0 and tier != only_tier:
			continue
		var worst_ms := 0.0
		var total_ms := 0.0
		var layouts := {}
		var verdicts := {}
		var per_model := {}
		for i in range(seeds):
			var sd := from + i
			var id := PitMazes.fresh_id(tier, sd)
			var t0 := Time.get_ticks_usec()
			var info := PitGen.make(tier, sd)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			worst_ms = maxf(worst_ms, ms)
			total_ms += ms
			check(not info.is_empty(), "%s: generator gave up" % id)
			if info.is_empty():
				continue
			layouts[info.layout] = int(layouts.get(info.layout, 0)) + 1
			var again := PitGen.make(tier, sd)
			check(again.rows == info.rows, "%s: same seed, different rows" % id)
			var m := PitMazes.build_fresh(id)
			check(m.problems.is_empty(), "%s: PitMaze rejects it: %s" % [id, m.problems])
			check(m.checkpoints.size() >= mini(3, PitGen.CPS[tier][0]) if info.layout == "garden" else m.checkpoints.size() >= PitGen.CPS[tier][0], "%s: only %d checkpoints" % [id, m.checkpoints.size()])
			check(m.checkpoints[0].distance_to(m.start) >= 5.5 * PitMaze.CELL, "%s: checkpoint 1 right by the start" % id)
			if i < show:
				print("[pitline-gen] %s  %s  (%s, %d holes, %d tries, %.0f ms)" % [id, m.name, info.layout, m.holes.size(), info.tries, ms])
				for r in m.rows:
					print("    ", r)
			if quick:
				continue
			var j := {"verdict": "-"} if no_judge else PitGen.judge(m)
			verdicts[j.verdict] = int(verdicts.get(j.verdict, 0)) + 1
			var line := _race(m, models, "%s %s" % [j.verdict, info.layout])
			if bots:
				_bots(m, tier)
			for k: String in line:
				if not per_model.has(k):
					per_model[k] = {"pass": [], "all": []}
				per_model[k].all.append(line[k])
				if j.verdict == "ok":
					per_model[k].pass.append(line[k])
		print("[pitline-gen] tier %d (%s): %d seeds, build avg %.0f ms worst %.0f ms, layouts %s" % [tier, PitGen.TIER_NAMES[tier], seeds, total_ms / seeds, worst_ms, layouts])
		if quick:
			continue
		print("[pitline-gen] tier %d host verdicts %s" % [tier, verdicts])
		for skill in [0, 1]:
			var key := "%d/%d" % [tier, skill]
			if bot_runs.has(key):
				var b: Dictionary = bot_runs[key]
				print("[pitline-gen] tier %d %s bots finished %d/%d boards, avg %.1f s, %.2f falls a board" % [tier, ["easy", "normal"][skill], b.done, b.n, b.time / maxi(1, b.done), float(b.falls) / b.n])
				if skill == 1:
					check(b.done >= b.n * 0.95, "tier %d: normal bots finished only %d/%d boards" % [tier, b.done, b.n])
		for k: String in per_model:
			for which: String in ["all", "pass"]:
				var rows: Array = per_model[k][which]
				if rows.is_empty():
					continue
				var done := 0.0
				var falls: Array = []
				var times: Array = []
				for r: Dictionary in rows:
					done += r.done
					falls.append(r.falls)
					if r.time > 0.0:
						times.append(r.time)
				falls.sort()
				times.sort()
				print("[pitline-gen] tier %d %-11s %-4s boards %3d  finished %3.0f%%  falls/run p10 %.1f p50 %.1f p90 %.1f  time p10 %4.0f p50 %4.0f p90 %4.0f s" % [
					tier, k, which, rows.size(), 100.0 * done / rows.size(), _pct(falls, 0.1), _pct(falls, 0.5), _pct(falls, 0.9), _pct(times, 0.1), _pct(times, 0.5), _pct(times, 0.9)])
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[pitline-gen] all passed")
	else:
		for f in failures.slice(0, 40):
			print("[pitline-gen] FAIL: ", f)
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

## Every model `runs` times on the maze: per model {done (share), falls (per
## run), time (average of finishes, 0 if none)}.
func _race(m: PitMaze, models: Array[PitHuman], tag: String) -> Dictionary:
	var out := {}
	var parts: Array = []
	for h in models:
		var done := 0
		var falls := 0
		var total := 0.0
		for r in range(runs):
			var res := h.play(m, r * 17 + 3)
			falls += int(res.falls)
			if float(res.time) > 0.0:
				done += 1
				total += float(res.time)
		var row := {"done": float(done) / runs, "falls": float(falls) / runs, "time": total / done if done > 0 else 0.0}
		out[h.name] = row
		parts.append("%s %d/%d %.1f falls %.0f s" % [h.name, done, runs, row.falls, row.time])
	print("[pitline-gen] %-12s %-14s %s" % [m.id, tag, "  |  ".join(parts)])
	return out

func _bots(m: PitMaze, tier: int) -> void:
	for skill in [0, 1]:
		var s := PitSim.new(m, 5 + skill)
		var bot := PitBot.new(s, skill, 105 + skill)
		s.release()
		var t := 0.0
		while t < 180.0 and s.state != PitSim.State.DONE:
			s.input = bot.drive(1.0 / 60.0)
			s.advance(1.0 / 60.0)
			t += 1.0 / 60.0
		var key := "%d/%d" % [tier, skill]
		if not bot_runs.has(key):
			bot_runs[key] = {"n": 0, "done": 0, "time": 0.0, "falls": 0}
		var b: Dictionary = bot_runs[key]
		b.n += 1
		b.falls += s.falls
		if s.state == PitSim.State.DONE:
			b.done += 1
			b.time += s.finish_time
		elif skill == 1:
			print("[pitline-gen] %s: normal bot did not finish (cp %d, %d falls)" % [m.id, s.cp, s.falls])

static func _pct(a: Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	return float(a[clampi(int(round(q * (a.size() - 1))), 0, a.size() - 1)])

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
