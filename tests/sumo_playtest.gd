extends SceneTree
## Edgeline playtest harness (headless, no network): plays rounds on
## generated rings with HUMAN MODELS beside bots and reports what a person
## would feel: how long rounds last, why marbles go out (knocked off the
## edge, knocked into a crumbled gap, caught by the crumble, or rolling off
## alone), how often a human model falls by itself, whether it can beat an
## easy bot, and (with --fair) whether any start spot wins more often.
##
## A human model is a SumoBot seen through human hands: it acts on the
## world as it was `reaction` ticks ago, presses keys (8 directions, all or
## nothing) or a stick with jitter, pushes greedier than is safe, and
## sometimes fumbles a dash (late, or off line).
##   $GODOT --headless --path . -s res://tests/sumo_playtest.gd -- --config=party --seeds=200
##   configs: party (2 humans + 2 bots), duel (human vs easy bot), full (3 humans + 5 bots),
##            classic (party on the five hand-made rings); --fair (start-spot fairness)
##   ... --from=<seed> --verbose (one line per round) --csv=<path>

const P := preload("res://scripts/sumo/sumo_physics.gd")
const DT := 1.0 / 60.0
const COUNTDOWN := 3.0

## name, reaction ticks, keys (else stick), greed, bot skill, hand jitter, dash fumble chance
var MODELS := {
	"kid-keys": [15, true, 1.2, 0, 0.12, 0.3],
	"casual-keys": [12, true, 1.1, 1, 0.08, 0.2],
	"casual-pad": [12, false, 1.1, 1, 0.08, 0.2],
	"good-pad": [9, false, 1.03, 2, 0.05, 0.1],
}

## A human: the bot's wishes through delay, keys or stick, and fumbles.
class Hand:
	var name := ""
	var bot: SumoBot
	var delay := 12
	var keys := true
	var greed := 1.1
	var jitter := 0.08
	var fumble := 0.2
	var rng := RandomNumberGenerator.new()
	var hist: Array = []

	func _init(model: String, seed_v: int, models: Dictionary) -> void:
		name = model
		var m: Array = models[model]
		delay = int(m[0])
		keys = bool(m[1])
		greed = float(m[2])
		bot = SumoBot.new(int(m[3]), seed_v)
		bot.lag = 0.0
		bot.wild = false
		bot.floor_read = 0.8
		jitter = float(m[4])
		fumble = float(m[5])
		rng.seed = seed_v * 31 + 7

	## This tick's [push, buttons] for marble `me` among `all` (id -> state).
	func act(me: int, all: Dictionary, arena: SumoArena, t: float) -> Array:
		var snap := {}
		for id: int in all:
			var c := P.SumoState.new()
			c.copy_from(all[id])
			snap[id] = c
		hist.append(snap)
		if hist.size() > delay + 1:
			hist.pop_front()
		var seen: Dictionary = hist[0]
		var mine: P.SumoState = seen[me]
		var now: P.SumoState = all[me]
		if not now.alive() or now.frozen:
			return [Vector2.ZERO, 0]
		mine.vel *= 1.0 / greed
		mine.frozen = false
		mine.dash_cd = now.dash_cd
		var rivals := {}
		for id: int in seen:
			if id != me:
				rivals[id] = seen[id]
		var out: Array = bot.think(mine, arena, rivals, t - delay * DT, DT)
		var push: Vector2 = out[0]
		var buttons: int = out[1]
		if buttons & P.BTN_DASH and rng.randf() < fumble:
			# A fumbled dash: late (dropped this time) or off line.
			if rng.randf() < 0.5:
				buttons = 0
			else:
				push = push.rotated(rng.randf_range(-0.5, 0.5))
		if keys:
			push = _keys(push)
		push = (push + Vector2(rng.randf_range(-jitter, jitter), rng.randf_range(-jitter, jitter))).limit_length(1.0)
		return [push, buttons]

	## Edgeline's camera looks straight down the world axes: keys push along
	## them and the diagonals, at full strength or not at all. A player
	## feathers for a gentle push: tapping, held about as often as wanted
	## (decided every 5 ticks, about 12 taps a second at most).
	var _duty := 0.0
	var _tap := 0
	var _on := false
	func _keys(push: Vector2) -> Vector2:
		if push.length() < 0.2:
			return Vector2.ZERO
		_tap -= 1
		if _tap <= 0:
			_tap = 5
			_duty += push.length()
			_on = _duty >= 1.0
			if _on:
				_duty -= 1.0
		if not _on:
			return Vector2.ZERO
		var a := roundi(push.angle() / (PI / 4.0)) * PI / 4.0
		return Vector2.from_angle(a)

var _custom := ""
var _no_sudden := false
var _seeds := 200
var _from := 1
var _verbose := false
var _csv := ""
var _rows: PackedStringArray = []

func _init() -> void:
	var config := "party"
	var fair := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--config="):
			config = arg.substr(9)
		elif arg.begins_with("--seeds="):
			_seeds = arg.substr(8).to_int()
		elif arg.begins_with("--from="):
			_from = arg.substr(7).to_int()
		elif arg.begins_with("--csv="):
			_csv = arg.substr(6)
		elif arg == "--verbose":
			_verbose = true
		elif arg.begins_with("--model="):
			# name:delay:keys(0/1):greed:skill:jitter:fumble, replaces the duel's human.
			var f := arg.substr(8).split(":")
			MODELS[f[0]] = [f[1].to_int(), f[2] == "1", f[3].to_float(), f[4].to_int(), f[5].to_float(), f[6].to_float()]
			_custom = f[0]
		elif arg == "--no-sudden":
			_no_sudden = true
		elif arg == "--fair":
			fair = true
	if fair:
		_fairness()
	else:
		_config(config)
	if _csv != "":
		var f := FileAccess.open(_csv, FileAccess.WRITE)
		f.store_string("\n".join(_rows) + "\n")
	preload("res://tests/test_quit.gd").now(self, 0)

## Who plays in each config: ["human", model] or ["bot", skill].
func _entrants(config: String) -> Array:
	match config:
		"duel":
			return [["human", _custom if _custom != "" else "casual-keys"], ["bot", 0]]
		"bots":
			return [["bot", 2], ["bot", 0]]
		# QUICK PLAY at each SkillLadder level: one person against bots.
		"q7-easy":
			return [["human", "casual-keys"]] + _n_bots(7, 0)
		"q3-easy":
			return [["human", "casual-keys"]] + _n_bots(3, 0)
		"q3-normal":
			return [["human", "casual-keys"]] + _n_bots(3, 1)
		"q3-good-normal":
			return [["human", "good-pad"]] + _n_bots(3, 1)
		"q3-good-hard":
			return [["human", "good-pad"]] + _n_bots(3, 2)
		# SumoConfig.QUICK_LADDER's rungs.
		"rung0-casual":
			return [["human", "casual-keys"]] + _n_bots(2, SumoBot.ROOKIE)
		"rung0-kid":
			return [["human", "kid-keys"]] + _n_bots(2, SumoBot.ROOKIE)
		"rung1-casual":
			return [["human", "casual-keys"]] + _n_bots(2, 0)
		"rung1-good":
			return [["human", "good-pad"]] + _n_bots(2, 0)
		"rung2-casual":
			return [["human", "casual-keys"]] + _n_bots(3, 1)
		"rung2-good":
			return [["human", "good-pad"]] + _n_bots(3, 1)
		"duel-pad":
			return [["human", "good-pad"], ["bot", 1]]
		"full":
			return [["human", "casual-keys"], ["human", "casual-pad"], ["human", "kid-keys"],
				["bot", 0], ["bot", 1], ["bot", 1], ["bot", 2], ["bot", 1]]
	return [["human", "casual-keys"], ["human", "good-pad"], ["bot", 0], ["bot", 1]]

static func _n_bots(n: int, skill: int) -> Array:
	var out := []
	for i in range(n):
		out.append(["bot", skill])
	return out

func _config(config: String) -> void:
	var who := _entrants(config)
	var classic := config == "classic"
	if classic:
		who = _entrants("party")
	print("== %s: %s, %d seeds from %d" % [config, str(who), _seeds, _from])
	var lens: Array = []
	var causes := {}
	var decided_by := {}
	var wins := {}
	var plays := {}
	var self_falls := {}
	var alive_time := {}
	var by_feature := {}
	var gen_ms: Array = []
	var first_outs: Array = []
	var first_hits: Array = []
	var duels: Array = []
	for s in range(_from, _from + _seeds):
		var t0 := Time.get_ticks_usec()
		var a: SumoArena
		if classic:
			a = SumoArena.make(SumoArena.ORDER[s % SumoArena.ORDER.size()], s, true)
		else:
			a = SumoArena.make(SumoArena.GEN, s, true, SumoGen.size_for(who.size()))
		gen_ms.append((Time.get_ticks_usec() - t0) / 1000.0)
		var r := _round(a, who, s)
		lens.append(r.time)
		for o: Array in r.outs:
			causes[o[2]] = int(causes.get(o[2], 0)) + 1
		decided_by[r.decider] = int(decided_by.get(r.decider, 0)) + 1
		for i in range(who.size()):
			var key := _label(who[i])
			plays[key] = int(plays.get(key, 0)) + 1
			if r.winner == i:
				wins[key] = int(wins.get(key, 0)) + 1
			if who[i][0] == "human":
				self_falls[key] = int(self_falls.get(key, 0)) + int(r.self_falls[i])
				alive_time[key] = float(alive_time.get(key, 0.0)) + float(r.alive[i])
		for f: String in _features(a):
			if not by_feature.has(f):
				by_feature[f] = {"n": 0, "len": 0.0, "self": 0, "crumble": 0, "outs": 0}
			var bf: Dictionary = by_feature[f]
			bf.n += 1
			bf.len += r.time
			for o: Array in r.outs:
				bf.outs += 1
				if str(o[2]) == "self":
					bf.self += 1
				if str(o[2]) in ["crumble", "knock-gap"]:
					bf.crumble += 1
		if _verbose:
			print("  seed %4d %-26s %5.1f s  winner %-14s outs %s" % [s, a.name, r.time, _label(who[r.winner]) if r.winner >= 0 else "draw",
				", ".join(r.outs.map(func(o: Array) -> String: return "%s@%.0f:%s" % [_label(who[o[0]]), o[1], o[2]]))])
		var sf := 0
		for i in range(who.size()):
			if who[i][0] == "human":
				sf += int(r.self_falls[i])
		_rows.append("%d,%s,%s,%.1f,%s,%s,%s,%d,%.0f,%.1f,%.1f,%.1f" % [s, a.name.replace(",", ""), " ".join(_features(a)), r.time, r.decider,
			_label(who[r.winner]) if r.winner >= 0 else "draw", ";".join(r.outs.map(func(o: Array) -> String: return str(o[2]))), sf, gen_ms[-1],
			r.first_out, r.first_hit, r.duel])
		first_outs.append(r.first_out)
		first_hits.append(r.first_hit)
		if r.duel >= 0.0:
			duels.append(r.duel)
	lens.sort()
	gen_ms.sort()
	var n := lens.size()
	var in_band := lens.filter(func(x: float) -> bool: return x >= 60.0 and x <= 90.0).size()
	var short := lens.filter(func(x: float) -> bool: return x < 40.0).size()
	first_outs = first_outs.filter(func(x: float) -> bool: return x >= 0.0)
	first_outs.sort()
	first_hits.sort()
	if not first_outs.is_empty():
		var hit10 := first_hits.filter(func(x: float) -> bool: return x >= 0.0 and x <= 10.0).size()
		print("  the start: first out at median %.1f s (p10 %.1f, p90 %.1f, by 30 s: %d%%); a human model's first hard knock by 10 s: %d%%" % [
			first_outs[first_outs.size() / 2], first_outs[first_outs.size() / 10], first_outs[first_outs.size() * 9 / 10],
			100 * first_outs.filter(func(x: float) -> bool: return x <= 30.0).size() / first_outs.size(), 100 * hit10 / maxi(1, first_hits.size())])
	duels.sort()
	if not duels.is_empty():
		print("  the final duel: median %.1f s, p75 %.1f, p90 %.1f; over 40 s: %d%%" % [duels[duels.size() / 2], duels[duels.size() * 3 / 4],
			duels[duels.size() * 9 / 10], 100 * duels.filter(func(x: float) -> bool: return x > 40.0).size() / duels.size()])
	print("  round length: median %.1f s, p10 %.1f, p90 %.1f; 60-90 s: %d%%, under 40 s: %d%%" % [
		lens[n / 2], lens[n / 10], lens[n * 9 / 10], 100 * in_band / n, 100 * short / n])
	var total := 0
	for k: String in causes:
		total += int(causes[k])
	var parts := []
	for k: String in causes:
		parts.append("%s %d%%" % [k, 100 * int(causes[k]) / maxi(1, total)])
	print("  outs (%d): %s" % [total, ", ".join(parts)])
	var crumble_part := int(causes.get("crumble", 0)) + int(causes.get("knock-gap", 0))
	print("  crumble involved in %d%% of outs; the deciding out was: %s" % [100 * crumble_part / maxi(1, total), str(decided_by)])
	for k: String in plays:
		var line := "  %-16s wins %3d%% (%d of %d)" % [k, 100 * int(wins.get(k, 0)) / maxi(1, int(plays[k])), int(wins.get(k, 0)), int(plays[k])]
		if self_falls.has(k):
			line += ", rolls off alone %.2f per minute on the ring" % (float(self_falls[k]) / maxf(1.0, float(alive_time[k]) / 60.0))
		print(line)
	var keys: Array = by_feature.keys()
	keys.sort()
	for f: String in keys:
		var bf: Dictionary = by_feature[f]
		print("    %-18s rings %3d  avg %.1f s  self-falls %2d%%  crumble %2d%% of outs" % [f, bf.n, bf.len / bf.n,
			100 * int(bf.self) / maxi(1, int(bf.outs)), 100 * int(bf.crumble) / maxi(1, int(bf.outs))])
	print("  ring build: median %.0f ms, p95 %.0f ms, max %.0f ms" % [gen_ms[gen_ms.size() / 2], gen_ms[gen_ms.size() * 95 / 100], gen_ms[-1]])

static func _label(e: Array) -> String:
	return str(e[1]) if e[0] == "human" else "bot-%s" % ["easy", "normal", "hard", "rookie"][int(e[1])]

static func _features(a: SumoArena) -> Array:
	var p := a.plan
	if a.variant != SumoArena.GEN:
		return ["classic:" + a.variant]
	var out := ["mid:" + str(p.get("mid", "?")), "field:" + str(p.get("field", "?")), "crumble:" + str(p.get("crumble", {}).get("type", "?"))]
	var sh: Dictionary = p.get("shape", {})
	out.append("shape:" + ("hole" if sh.has("hole") else str(sh.get("type", "?"))))
	if p.has("ice"):
		out.append("ice:" + str(p.ice.type))
	return out

## One round: who (entrants), on ring a. Returns time, winner (index), outs
## [index, time, cause], the cause of the deciding out, self falls and
## seconds on the ring per entrant.
func _round(a: SumoArena, who: Array, seed_v: int) -> Dictionary:
	var n := who.size()
	var order: Array = range(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	# Shuffle the start spots like the host does.
	for i in range(n - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: int = order[i]
		order[i] = order[j]
		order[j] = tmp
	var sts := {}
	var brains: Array = []
	for i in range(n):
		var st := P.SumoState.new()
		P.place(st, a.spawn(order[i], n))
		sts[i] = st
		if who[i][0] == "human":
			brains.append(Hand.new(str(who[i][1]), seed_v * 10 + i, MODELS))
		else:
			brains.append(SumoBot.new(int(who[i][1]), seed_v * 10 + i))
	var hit_by: Array = []
	var hit_at: Array = []
	var self_falls: Array = []
	var alive: Array = []
	for i in range(n):
		hit_by.append(-1)
		hit_at.append(-100.0)
		self_falls.append(0)
		alive.append(0.0)
	var outs: Array = []
	# The start's feel: when the first marble goes out, and when a human
	# model first takes (or gives) a hard knock (s after the countdown).
	var first_hit := -1.0
	# Sudden death, as the host runs it (SumoServer.duel_at).
	var duel_at := COUNTDOWN if n == 2 else -1.0
	var rammed: Array = []
	rammed.resize(n)
	rammed.fill(false)
	var t := 0.0
	var left := n
	var tick := 0
	var states: Array = []
	for i in range(n):
		states.append(sts[i])
	while left > 1 and t < a.end_time + 8.0:
		tick += 1
		t = tick * DT
		for i in range(n):
			var st: P.SumoState = sts[i]
			st.frozen = t < COUNTDOWN
			if not st.alive():
				P.step(st, Vector2.ZERO, DT, a, t)
				continue
			alive[i] = float(alive[i]) + DT
			var out: Array
			if brains[i] is Hand:
				out = (brains[i] as Hand).act(i, sts, a, t)
			else:
				var rivals := {}
				for k in range(n):
					if k != i:
						rivals[k] = sts[k]
				out = (brains[i] as SumoBot).think(st, a, rivals, t, DT)
			P.step(st, out[0], DT, a, t, out[1])
			if st.events & P.EV_FALL:
				st.out = true
				left -= 1
				var p := Vector2(st.pos.x, st.pos.z)
				var back := p - Vector2(st.vel.x, st.vel.z).normalized() * 0.4
				var gap := a.tile_index(p) >= 0 or a.tile_index(back) >= 0
				var cause := ""
				if t - float(hit_at[i]) < 3.0:
					cause = "knock-gap" if gap else "knock-edge"
					if rammed[i]:
						cause += "-rammer"
				elif gap:
					cause = "crumble"
				else:
					cause = "self"
					self_falls[i] = int(self_falls[i]) + 1
				outs.append([i, t, cause])
				if left == 2 and duel_at < 0.0:
					duel_at = t
		var rams := []
		for i in range(n):
			rams.append((sts[i] as P.SumoState).ram > 0.0)
		var extra := P.sudden(t - duel_at) if duel_at >= 0.0 and not _no_sudden else 0.0
		for h: Array in P.knock_all(states, extra):
			if float(h[2]) > 1.5:
				if first_hit < 0.0 and (who[h[0]][0] == "human" or who[h[1]][0] == "human"):
					first_hit = t - COUNTDOWN
				hit_by[h[0]] = h[1]
				hit_at[h[0]] = t
				hit_by[h[1]] = h[0]
				hit_at[h[1]] = t
				rammed[h[0]] = rams[h[0]]
				rammed[h[1]] = rams[h[1]]
	var winner := -1
	for i in range(n):
		if (sts[i] as P.SumoState).alive():
			winner = i
	if winner < 0 and not outs.is_empty():
		winner = int(outs[-1][0])
	var decider := "draw" if outs.is_empty() else str(outs[-1][2])
	if left > 1:
		decider = "timeout"
	var first_out := float(outs[0][1]) - COUNTDOWN if not outs.is_empty() else -1.0
	# The final duel: from when two were left to the round's end (-1: none).
	var duel := -1.0
	if n >= 3 and outs.size() >= n - 2:
		duel = t - float(outs[n - 3][1])
	elif n == 2:
		duel = t - COUNTDOWN
	return {"time": t, "winner": winner, "outs": outs, "decider": decider, "self_falls": self_falls, "alive": alive,
		"first_out": first_out, "first_hit": first_hit, "duel": duel}

## Start-spot fairness: identical normal bots, many rounds per ring; does
## any spot win more than chance would?
func _fairness() -> void:
	var rings := maxi(10, _seeds / 10)
	var per := 12
	var spots := [0, 0, 0, 0]
	var flagged := 0
	print("== fairness: %d rings x %d rounds, 4 normal bots" % [rings, per])
	for s in range(_from, _from + rings):
		var a := SumoArena.make(SumoArena.GEN, s, true, 1)
		var w := [0, 0, 0, 0]
		for k in range(per):
			var b := SumoArena.make(SumoArena.GEN, s, true, 1)
			var r := _round_spots(b, s * 100 + k)
			if r >= 0:
				w[r] += 1
				spots[r] += 1
		var top: int = w.max()
		if top >= 7:
			flagged += 1
			print("  ring %d %s: spot wins %s" % [s, a.name, str(w)])
		elif _verbose:
			print("  ring %d %s: %s" % [s, a.name, str(w)])
	print("  spot wins overall %s; rings where one spot won 7+ of %d: %d of %d" % [str(spots), per, flagged, rings])

## A round of 4 normal bots; the start spot of the winner.
func _round_spots(a: SumoArena, seed_v: int) -> int:
	var who := [["bot", 1], ["bot", 1], ["bot", 1], ["bot", 1]]
	var sts := {}
	var bots: Array = []
	for i in range(4):
		var st := P.SumoState.new()
		P.place(st, a.spawn(i, 4))
		sts[i] = st
		bots.append(SumoBot.new(1, seed_v * 7 + i))
	var states: Array = sts.values()
	var left := 4
	var last := -1
	var tick := 0
	while left > 1 and tick * DT < a.end_time + 8.0:
		tick += 1
		var t := tick * DT
		for i in range(4):
			var st: P.SumoState = sts[i]
			st.frozen = t < COUNTDOWN
			if not st.alive():
				continue
			var rivals := {}
			for k in range(4):
				if k != i:
					rivals[k] = sts[k]
			var out: Array = (bots[i] as SumoBot).think(st, a, rivals, t, DT)
			P.step(st, out[0], DT, a, t, out[1])
			if st.events & P.EV_FALL:
				st.out = true
				left -= 1
				last = i
		P.knock_all(states)
	for i in range(4):
		if (sts[i] as P.SumoState).alive():
			return i
	return last
