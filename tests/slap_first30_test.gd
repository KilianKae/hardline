extends SceneTree
## Slapline's first minutes against EASY bots (quick play's first table),
## headless and server-only: 3 easy bots and a modelled human, many seeds.
## For each human model (a slow newcomer and a typical player) it reports,
## per game: how soon something happens to the human (their first take, or
## any slap verdict), how many patterns nobody claimed in the first 30 s and
## in sudden death, and how many takes the human gets.
##
##   $GODOT --headless --path . -s res://tests/slap_first30_test.gd [-- --games=40]
## Prints [slap-first30] lines; exits 1 if the start is quiet: the human's
## first slap judged after 10 s on average, their first take after the
## model's limit (10 s for the player, 15 s for the slow newcomer), or more
## than a third of patterns going unclaimed in the first 30 s or in sudden
## death. Before round 4 (tempo down to 0.62 s, no warm-up): the first take
## at 29.6 s / 10.2 s, and 90% / 82% of sudden-death patterns unclaimed.

var t := 0.0
var sent: Array = []
var next_id := 10
var failures: Array[String] = []

func _initialize() -> void:
	var games := 30
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--games="):
			games = a.get_slice("=", 1).to_int()
	# [label, reaction mean s, per-card spread, miss chance, first-take limit s]
	for m: Array in [["newcomer 0.78 s", 0.78, 0.16, 0.22, 15.0], ["player 0.60 s", 0.60, 0.12, 0.10, 10.0]]:
		_measure(m, games)
	if failures.is_empty():
		print("[slap-first30] all passed")
	else:
		for f in failures:
			print("[slap-first30] FAIL: ", f)
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func _table(seed: int) -> SlapServer:
	t = 100.0
	sent.clear()
	next_id = 10
	var s := SlapServer.new(1, {"rules": "classic", "minutes": 3, "skill": SkillLadder.EASY, "bots": 0, "lobby": 0.0, "seed": seed})
	s.quiet = true
	s.clock = func() -> float: return t
	s.bcast = func(msg: Array) -> void: sent.append(msg)
	s.send = func(_id: int, msg: Array, _r: bool) -> void: pass
	s.free_id = func() -> int:
		next_id += 1
		return next_id
	s.add_bot_id = func(_id: int) -> void: pass
	s.remove_bot_id = func(_id: int) -> void: pass
	var me := s._join(1, "You", false)
	me.local = true
	for i in range(3):
		s.bot_target += 1
		s.fill_bots()
	return s

func _measure(m: Array, games: int) -> void:
	var first_take_sum := 0.0
	var first_take_n := 0
	var first_any_sum := 0.0
	var hits30 := 0
	var lost30 := 0
	var hits_sd := 0
	var lost_sd := 0
	var my_takes30 := 0
	var takes30 := 0
	var my_takes := 0
	var never := 0
	for g in range(games):
		var s := _table(500 + g * 13)
		var me := SlapBot.new(0, 900 + g)
		me.mean = float(m[1])
		me.spread = float(m[2])
		me.miss = float(m[3])
		var due := -1.0
		var due_flip := -1
		var start := -1.0
		var first_take := -1.0
		var first_any := -1.0
		var seen := 0
		var hit_flips := {}  # flip -> [time since start, sudden]
		var taken := {}
		while s.stats.games < 1 and t < 100.0 + 600.0:
			t += 1.0 / 60.0
			s.tick(1.0 / 60.0)
			if start < 0.0 and s.phase == SlapServer.Phase.PLAY:
				start = t
			while seen < sent.size():
				var msg: Array = sent[seen]
				seen += 1
				var kind := int(msg[0])
				if kind == Proto.SL_FLIP:
					var k := int(msg[1])
					var up: Array = s.pile_up
					if int(s.flip_hit.get(k, 0)) != 0:
						hit_flips[k] = [t - start, SlapServer.sudden(s.phase)]
					var my_seat := (s.players[1] as SlapServer.Rec).seat
					if not s.out[my_seat]:
						var d := me.react(up, s.rules, SlapServer.sudden(s.phase))
						if d >= 0.0:
							# On screen a frame after the flip, then the reaction.
							due = t + 1.0 / 60.0 + SlapServer.BOT_SEE + d
							due_flip = k
				elif kind == Proto.SL_TAKE:
					taken[int(msg[2])] = true
					var since := t - start
					var mine := int(msg[1]) == (s.players[1] as SlapServer.Rec).seat
					if since <= 30.0:
						takes30 += 1
						if mine:
							my_takes30 += 1
					if mine:
						my_takes += 1
						if first_take < 0.0:
							first_take = since
				if kind == Proto.SL_SLAPPED and int(msg[1]) == (s.players[1] as SlapServer.Rec).seat:
					if first_any < 0.0:
						first_any = t - start
			if due >= 0.0 and t >= due:
				s.slap(1, due_flip, t)
				due = -1.0
		for k: int in hit_flips:
			var at: Array = hit_flips[k]
			if bool(at[1]):
				hits_sd += 1
				lost_sd += 0 if taken.has(k) else 1
			elif float(at[0]) <= 30.0:
				hits30 += 1
				lost30 += 0 if taken.has(k) else 1
		if first_take >= 0.0:
			first_take_sum += first_take
			first_take_n += 1
		else:
			never += 1
		first_any_sum += first_any if first_any >= 0.0 else 60.0
	var ft := first_take_sum / maxf(1.0, first_take_n)
	var q30 := float(lost30) / maxf(1.0, hits30)
	var qsd := float(lost_sd) / maxf(1.0, hits_sd)
	print("[slap-first30] %s x%d: first slap of yours judged at %.1f s, first take %.1f s (never in %d); first 30 s: %.1f patterns, %.0f%% unclaimed, %.1f takes (%.1f yours); sudden death: %.1f patterns, %.0f%% unclaimed; %.1f takes of yours a game" % [
		m[0], games, first_any_sum / games, ft, never, hits30 / float(games), 100.0 * q30, takes30 / float(games),
		my_takes30 / float(games), hits_sd / float(games), 100.0 * qsd, my_takes / float(games)])
	if first_any_sum / games > 10.0:
		failures.append("%s: your first slap is judged at %.1f s on average" % [m[0], first_any_sum / games])
	if ft > float(m[4]):
		failures.append("%s: the first take comes at %.1f s on average" % [m[0], ft])
	if q30 > 0.34:
		failures.append("%s: %.0f%% of patterns go unclaimed in the first 30 s" % [m[0], 100.0 * q30])
	if qsd > 0.34:
		failures.append("%s: %.0f%% of patterns go unclaimed in sudden death" % [m[0], 100.0 * qsd])
