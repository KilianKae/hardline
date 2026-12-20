extends SceneTree
## The first 30 s of a quick race against EASY bots, as a newcomer meets it:
## model players (PitHuman novice and casual, keyboard) race three easy
## PitBots on fresh easy mazes, lock-stepped at 60 Hz, with every
## checkpoint jolting the other boards as in the game. For each race it
## notes when something first happens to the player (a rival's checkpoint
## jolts their board, a rival passes them or they pass one), who wins and
## by how much.
##
##   $GODOT --headless --path . -s res://tests/pitline_first30_test.gd [-- --races=24 --from=5000 --pace=k,min,max,end --no-pace --no-watch]
## Also the expert model and the game's autopilot (a hard bot, as the
## audits play), for how far behind easy bots fall, and an idle player, for
## whether the bots get on with it (PitBot.Watch). Prints
## [pit-first30] lines; exits 1 if, on average, nothing happens to the
## player in the first 10 s, if the novice or casual model never beats easy
## bots, or if they are within 3 s of the bots in under a quarter of races,
## if the autopilot wins by more than AUTO_GAP, or if easy bots dawdle
## behind an idle player.

const DT := 1.0 / 60.0
const LIMIT := 75.0
const BOTS := 3
## Something must happen this soon (s).
const FIRST := 10.0
## A pass only counts once held this long (the HUD's PLACE_HOLD).
const HOLD := 0.6
## Bots pace themselves against the player as in the game (--no-pace: off).
var pace := true
## First maze seed (--from=<n>): another set of mazes.
var from := 5000
## The non-PitHuman players: the autopilot (a hard bot) and nobody at the knobs.
const AUTO := "autopilot"
const IDLE := "idle"
## The autopilot may beat easy bots by at most this (median, s).
const AUTO_GAP := 4.0
## With an idle player, the best easy bot finishes within this (median, s).
const IDLE_FINISH := 40.0
## The host's idle watch, as in the game (--no-watch: off).
var _watch: PitBot.Watch
var watch_on := true

class Driver:
	## PitHuman.play's loop, one frame at a time.
	var h: PitHuman
	var sim: PitSim
	var rng := RandomNumberGenerator.new()
	var knob := Vector2.ZERO
	var down := Vector2.ZERO
	var held := Vector2.ZERO
	var plan: Array = []
	var next_think := 0.0
	var t := 0.0

	func _init(p_h: PitHuman, p_sim: PitSim, seed: int) -> void:
		h = p_h
		sim = p_sim
		rng.seed = 77 + seed * 13

	func drive(dt: float) -> Vector2:
		if t >= next_think:
			next_think = t + h.think * rng.randf_range(0.8, 1.2)
			plan.append([t + h.react * rng.randf_range(0.8, 1.25), h.decide(sim, rng)])
		while not plan.is_empty() and float(plan[0][0]) <= t:
			var want: Vector2 = plan.pop_front()[1]
			for k in range(2):
				var w := signf(want[k]) if absf(want[k]) > h.dead else 0.0
				if w != down[k] and held[k] >= h.min_press:
					if down[k] != 0.0 and rng.randf() < h.overhold:
						continue
					down[k] = w
					held[k] = 0.0
		held += Vector2(dt, dt)
		knob = PitLocal.key_knobs(knob, down, false, dt)
		if sim.state != PitSim.State.ROLL:
			knob = Vector2.ZERO
			down = Vector2.ZERO
			plan.clear()
		t += dt
		return knob

func _initialize() -> void:
	var races := 24
	pace = not "--no-pace" in OS.get_cmdline_user_args()
	watch_on = not "--no-watch" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--from="):
			from = a.get_slice("=", 1).to_int()
		if a.begins_with("--races="):
			races = maxi(1, a.get_slice("=", 1).to_int())
		# Easy's pacing, to try values: --pace=k,min,max,end
		if a.begins_with("--pace="):
			var v := a.get_slice("=", 1).split(",")
			PitBot.PACE_K[0] = v[0].to_float()
			PitBot.PACE_MIN[0] = v[1].to_float()
			PitBot.PACE_MAX[0] = v[2].to_float()
			PitBot.PACE_END[0] = v[3].to_float()
	print("[pit-first30] easy pacing k %.1f, %.2f..%.2f, end %.3f m%s" % [PitBot.PACE_K[0], PitBot.PACE_MIN[0], PitBot.PACE_MAX[0], PitBot.PACE_END[0], "" if pace else " (off)"])
	var total := {}
	var models: Array = [PitHuman.novice(), PitHuman.casual(), PitHuman.expert(), AUTO]
	for who: Variant in models:
		var firsts: Array[float] = []
		var won := 0
		var close := 0
		var gaps: Array[float] = []
		var bot_falls := 0
		for r in range(races):
			var res := _race(who, from + r * 37)
			firsts.append(float(res.first))
			if bool(res.won):
				won += 1
			if absf(float(res.gap)) <= 3.0:
				close += 1
			gaps.append(float(res.gap))
			bot_falls += int(res.bot_falls)
			print("[pit-first30] %-11s %-22s first event %4.1f s (%s)  you %s  best bot %s  %s by %.1f s" % [_who(who), res.maze, res.first, res.what,
				_tt(float(res.you)), _tt(float(res.bot)), "won" if bool(res.won) else "lost", absf(float(res.gap))])
		firsts.sort()
		gaps.sort()
		var med_first := firsts[firsts.size() / 2]
		var late := 0
		for f in firsts:
			if f > FIRST:
				late += 1
		print("[pit-first30] %s: first event median %.1f s, after %.0f s in %d of %d; won %d of %d; within 3 s %d; median gap %+.1f s (+: you behind); bot falls %.1f per race" % [
			_who(who), med_first, FIRST, late, races, won, races, close, gaps[gaps.size() / 2], float(bot_falls) / races])
		total[_who(who)] = {"first": med_first, "won": won, "close": close, "races": races, "gap": gaps[gaps.size() / 2]}
	# Idle: the player never touches the knobs; the bots must still get on
	# with it (each race: how far the best bot is at 15 s and 30 s, and
	# when it finishes).
	var idle_cp := 0
	var idle_fin: Array[float] = []
	for r in range(races):
		var res := _race(IDLE, from + r * 37)
		idle_cp += int(res.cp15)
		idle_fin.append(float(res.bot) if float(res.bot) > 0.0 else LIMIT)
		print("[pit-first30] idle        %-22s best bot at 15 s: %d checkpoints, %3.0f%% round; finishes %s" % [res.maze, res.cp15, float(res.done30) * 100.0, _tt(float(res.bot))])
	idle_fin.sort()
	var idle_med := idle_fin[idle_fin.size() / 2]
	print("[pit-first30] idle: best bot passes %.1f checkpoints by 15 s on average; finishes in a median %.1f s" % [float(idle_cp) / races, idle_med])
	var ok := true
	for k: String in total:
		var s: Dictionary = total[k]
		if float(s.first) > FIRST:
			print("[pit-first30] FAIL %s: nothing happens in the first %.0f s" % [k, FIRST])
			ok = false
		if k in [PitHuman.novice().name, PitHuman.casual().name] and int(s.close) * 4 < int(s.races):
			print("[pit-first30] FAIL %s: easy bots are close in under a quarter of the races" % k)
			ok = false
	if int(total[PitHuman.casual().name].won) == 0 or int(total[PitHuman.novice().name].won) == 0:
		print("[pit-first30] FAIL: a newcomer or a casual player never beats easy bots")
		ok = false
	if float(total[AUTO].gap) < -AUTO_GAP:
		print("[pit-first30] FAIL: the autopilot beats easy bots by a median %.1f s (more than %.0f s)" % [-float(total[AUTO].gap), AUTO_GAP])
		ok = false
	if float(idle_cp) / races < 1.0 or idle_med > IDLE_FINISH:
		print("[pit-first30] FAIL: easy bots dawdle when the player is idle")
		ok = false
	print("[pit-first30] %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

static func _who(who: Variant) -> String:
	return (who as PitHuman).name if who is PitHuman else str(who)

static func _tt(t: float) -> String:
	return "%5.1f s" % t if t > 0.0 else "  --   "

func _race(who: Variant, seed: int) -> Dictionary:
	var m := PitMazes.build_fresh(PitMazes.fresh_id(0, seed))
	var me := PitSim.new(m, 1000 + seed)
	var drv: Driver = Driver.new(who, me, seed) if who is PitHuman else null
	# The game's own autopilot (--bot, as the audits play): a hard bot.
	var auto: PitBot = PitBot.new(me, 2, 900 + seed) if str(who) == AUTO else null
	var cp15 := 0
	var done30 := 0.0
	var sims: Array[PitSim] = [me]
	var bots: Array[PitBot] = []
	for i in range(BOTS):
		var s := PitSim.new(m, seed + 11 * (i + 1))
		sims.append(s)
		bots.append(PitBot.new(s, 0, seed * 3 + i))
	for s in sims:
		s.release()
	_watch = PitBot.Watch.new()
	var t := 0.0
	var first := INF
	var what := "nothing"
	var place := 0
	var place_next := 0
	var since := 0.0
	var done_t := {}
	while t < LIMIT and done_t.size() < sims.size():
		me.input = drv.drive(DT) if drv != null else (auto.drive(DT) if auto != null else Vector2.ZERO)
		var human := me.progress() * m.length if me.state != PitSim.State.DONE and pace else -1.0
		_watch.see(human, DT)
		for i in range(BOTS):
			bots[i].pace = 1.0 if human < 0.0 else PitBot.pace_for(0, bots[i].sim.progress() * m.length - (_watch.target(human) if watch_on else human), bots[i].sim.progress())
			bots[i].sim.input = bots[i].drive(DT)
		for i in range(sims.size()):
			var s := sims[i]
			s.advance(DT)
			for e: Array in s.events:
				match str(e[0]):
					"cp":
						for j in range(sims.size()):
							if j != i:
								sims[j].jolt()
						if i != 0 and first == INF:
							first = t
							what = "jolted"
					"finish":
						done_t[i] = float(e[1])
			s.events.clear()
		if absf(t - 15.0) < DT * 0.5 or absf(t - 30.0) < DT * 0.5:
			var bp := 0.0
			var bc := 0
			for b in bots:
				bp = maxf(bp, b.sim.progress())
				bc = maxi(bc, b.sim.cp)
			if t < 20.0:
				cp15 = bc
			else:
				done30 = bp
		# Places by progress, finishers first.
		var mine := 1
		for i in range(1, sims.size()):
			var s := sims[i]
			if (done_t.has(i) and not done_t.has(0)) or (not done_t.has(0) and not done_t.has(i) and s.progress() > me.progress()):
				mine += 1
		if mine != place_next:
			place_next = mine
			since = t
		if place_next != place and t - since >= HOLD:
			if place != 0 and first == INF:
				first = t
				what = "passed" if place_next > place else "passes"
			place = place_next
		t += DT
	var bot_best := INF
	var bot_falls := 0
	for i in range(1, sims.size()):
		if done_t.has(i):
			bot_best = minf(bot_best, float(done_t[i]))
		bot_falls += sims[i].falls
	var you := float(done_t.get(0, 0.0))
	var won := you > 0.0 and you < bot_best
	var gap := (you if you > 0.0 else LIMIT) - (bot_best if bot_best < INF else LIMIT)
	return {"maze": m.name, "first": first if first < INF else LIMIT, "what": what, "you": you, "bot": bot_best if bot_best < INF else 0.0,
		"won": won, "gap": gap, "bot_falls": bot_falls, "cp15": cp15, "done30": done30}
