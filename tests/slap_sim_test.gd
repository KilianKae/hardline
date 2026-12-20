extends SceneTree
## Slapline's rules, slap verdicts and fairness, and whole bot games, headless
## (no scene, no network: a fake clock and captured messages):
##   $GODOT --headless --path . -s res://tests/slap_sim_test.gd
##   $GODOT --headless --path . -s res://tests/slap_sim_test.gd -- --games=40   # more bot games per table size
## Prints `[slap-test]` lines (game lengths per table size) and exits 1 on
## any failure.

var failures: Array[String] = []
var t := 0.0
var sent: Array = []
var next_id := 10

func _initialize() -> void:
	_patterns()
	_verdicts()
	_fairness()
	_anti_cheat()
	_window()
	_sudden_death()
	_hidden_cards()
	_left_alone()
	_steam_ids()
	_full_table()
	_early_jack()
	var games := 12
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--games="):
			games = a.get_slice("=", 1).to_int()
	_bot_games(games)
	if failures.is_empty():
		print("[slap-test] all passed")
	else:
		for f in failures:
			print("[slap-test] FAIL: ", f)
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

func card(rank: int, suit := 0) -> int:
	return suit * 13 + rank - 1

# --- Rules ----------------------------------------------------------------------

func _patterns() -> void:
	var R := SlapRules
	var all := int(R.SETS.wild)
	check(R.matches([card(11)], all) & R.JACK != 0, "a jack on top")
	check(R.matches([card(7), card(7, 2)], all) & R.PAIR != 0, "pair")
	check(R.matches([card(5), card(9), card(5, 3)], all) & R.SANDWICH != 0, "sandwich")
	check(R.matches([card(3), card(7)], all) & R.TENS != 0, "tens")
	check(R.matches([card(10), card(1)], all) & R.TENS == 0, "10 + ace is not tens")
	check(R.matches([card(4), card(5), card(6)], all) & R.RUN != 0, "run up")
	check(R.matches([card(9), card(8), card(7)], all) & R.RUN != 0, "run down")
	check(R.matches([card(4), card(5), card(4)], all) & R.RUN == 0, "4 5 4 is no run")
	check(R.matches([card(12), card(13)], all) & R.ROYALS != 0, "royals")
	check(R.matches([card(2), card(9)], all) == 0, "2 9 is nothing")
	check(R.matches([card(7), card(7)], int(R.SETS.jacks)) == 0, "jacks only ignores pairs")
	check(R.headline(R.PAIR | R.JACK) == R.PAIR, "a pair of jacks is called PAIR")
	check(R.lookalike([card(12)], int(R.SETS.classic)) > 0.0, "a queen looks like a jack")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var d := R.deck(2, rng)
	check(d.size() == 104, "two decks")
	var seen := {}
	for c: int in R.deck(1, rng):
		seen[c] = true
	check(seen.size() == 52, "one deck has every card once")
	# How often a flip is slappable (one deck, classic): a sanity range.
	var hits := 0
	var flips := 0
	for g in range(200):
		var up: Array = []
		for c: int in R.deck(1, rng):
			up.append(c)
			flips += 1
			if R.matches(up, int(R.SETS.classic)) != 0:
				hits += 1
				up.clear()
	var rate := float(hits) / flips
	print("[slap-test] classic: %.1f%% of flips are slappable" % (rate * 100.0))
	check(rate > 0.14 and rate < 0.24, "classic slap rate %.3f" % rate)

# --- A table with a fake clock ---------------------------------------------------------

## A server whose players are given by `kinds` ("bot", "local", "remote:<rtt>").
func table(kinds: Array, cfg := {}) -> SlapServer:
	t = 100.0
	sent.clear()
	next_id = 10
	var c := {"rules": "classic", "minutes": 3, "skill": 1, "bots": 0, "lobby": 0.0, "seed": 7}
	c.merge(cfg, true)
	var s := SlapServer.new(1, c)
	s.quiet = true
	s.clock = func() -> float: return t
	s.bcast = func(msg: Array) -> void: sent.append(msg)
	s.send = func(_id: int, msg: Array, _r: bool) -> void:
		if int(msg[0]) != Proto.WELCOME:
			sent.append(msg)
	s.free_id = func() -> int:
		next_id += 1
		return next_id
	s.add_bot_id = func(_id: int) -> void: pass
	s.remove_bot_id = func(_id: int) -> void: pass
	var i := 0
	for k: String in kinds:
		i += 1
		if k == "bot":
			s.bot_target += 1
			s.fill_bots()
		else:
			var r := s._join(i, "P%d" % i, false)
			r.local = k == "local"
			if k.begins_with("remote:"):
				r.rtt = k.get_slice(":", 1).to_float()
	return s

func run(s: SlapServer, seconds: float, dt := 1.0 / 60.0) -> void:
	var end := t + seconds
	while t < end:
		t += dt
		s.tick(dt)

## Deals and goes to play (no flip yet), with the hands replaced by
## `hands` (player id -> cards, top first).
func start(s: SlapServer, hands: Dictionary) -> void:
	s.tick(0.01)  # lobby 0 -> deal
	run(s, SlapServer.DEAL + 0.05)
	check(s.phase == SlapServer.Phase.PLAY, "in play after the deal")
	for id: int in hands:
		s.hands[seat_of(s, id)] = (hands[id] as Array).duplicate()
	s.next_flip = INF
	s.bot_slaps.clear()
	sent.clear()

func seat_of(s: SlapServer, id: int) -> int:
	return (s.players[id] as SlapServer.Rec).seat

## Flips the next card now.
func flip(s: SlapServer) -> void:
	s.next_flip = t
	s._play_tick()
	s.next_flip = INF

func last(kind: int) -> Array:
	for i in range(sent.size() - 1, -1, -1):
		if int(sent[i][0]) == kind:
			return sent[i]
	return []

func count(kind: int) -> int:
	var n := 0
	for m: Array in sent:
		if int(m[0]) == kind:
			n += 1
	return n

# --- Verdicts -----------------------------------------------------------------------

func _verdicts() -> void:
	var s := table(["local", "local"])
	var a := 1
	var b := 2
	var hands := {}
	hands[a] = [card(3), card(5), card(9), card(2)]
	hands[b] = [card(11), card(8), card(4), card(6)]
	start(s, hands)
	var sa := seat_of(s, a)
	var sb := seat_of(s, b)
	s.turn = sa
	flip(s)  # A's 3: nothing
	t += 0.3
	s.slap(b, s.flip_no, t)
	check(last(Proto.SL_SLAPPED).size() > 0 and int(last(Proto.SL_SLAPPED)[3]) == SlapServer.Res.WRONG, "slap on nothing is wrong")
	check((s.hands[sb] as Array).size() == 3 and s.pile_down.size() == 1, "a wrong slap pays one card under the pile")
	s.slap(b, s.flip_no, t + 0.05)
	check((s.hands[sb] as Array).size() == 3, "a second slap on the same card costs nothing")
	# Two slaps on a jack, 20 ms apart: the first takes it.
	s = table(["local", "local"])
	hands = {}
	hands[a] = [card(3), card(5), card(9)]
	hands[b] = [card(11), card(8), card(4)]
	start(s, hands)
	sa = seat_of(s, a)
	sb = seat_of(s, b)
	s.turn = sa
	flip(s)
	t += 0.9
	flip(s)  # B's jack
	var jack_flip := s.flip_no
	t += 0.35
	s.slap(a, jack_flip, t)
	t += 0.02
	s.slap(b, jack_flip, t)
	run(s, 0.2)
	var take := last(Proto.SL_TAKE)
	check(take.size() > 0 and int(take[1]) == sa, "the first to slap the jack takes the pile")
	check(take.size() > 0 and int(take[3]) == SlapRules.JACK, "the take says JACK")
	check(take.size() > 0 and int(take[6]) >= 15 and int(take[6]) <= 25, "the margin is the 20 ms between the slaps (%s)" % str(take))
	check((s.hands[sa] as Array).size() == 4 and s.pile_up.is_empty(), "the pile went into A's hand")
	check(s.turn == sa, "the taker flips next")
	# Late: a slap on a card of a pile that is gone.
	sent.clear()
	s.slap(b, jack_flip, t)  # already slapped that flip: ignored
	check(count(Proto.SL_SLAPPED) == 0, "a repeat is ignored")
	# Covered: the next card had reached the slapper.
	t += 2.0
	flip(s)  # A's 3
	var f1 := s.flip_no
	t += 0.8
	flip(s)  # B's 8
	sent.clear()
	t += 0.1
	s.slap(a, f1, t)  # A names the 3, which had no pattern: wrong
	check(int(last(Proto.SL_SLAPPED)[3]) == SlapServer.Res.WRONG, "a slap naming a plain card is wrong")
	# Out of cards: one last chance, then out when someone else takes a pile.
	s = table(["local", "local", "local"])
	var ids := [1, 2, 3]
	hands = {}
	hands[1] = [card(7)]
	hands[2] = [card(7, 1), card(2), card(3)]
	hands[3] = [card(4), card(5), card(6)]
	start(s, hands)
	s.turn = seat_of(s, 1)
	flip(s)  # P1's last card
	check(not s.out[seat_of(s, 1)], "an empty hand is not out yet")
	s.turn = seat_of(s, 2)
	t += 0.8
	flip(s)  # the pair
	t += 0.3
	s.slap(3, s.flip_no, t)
	run(s, 0.2)
	check(s.out[seat_of(s, 1)], "an empty hand is out once someone else takes the pile")
	check(int(last(Proto.SL_OUT)[2]) == s.seats.size(), "the first out takes last place")
	check(ids.size() == 3, "")

# --- Fairness -----------------------------------------------------------------------

func _fairness() -> void:
	# A remote player with 200 ms round trip slaps earlier (in reaction time)
	# than a local player, but its packet lands later: it must still win.
	var s := table(["remote:0.2", "local"])
	var r := 1
	var l := 2
	var hands := {}
	hands[r] = [card(4), card(6)]
	hands[l] = [card(4, 1), card(9)]
	start(s, hands)
	s.turn = seat_of(s, r)
	flip(s)
	t += 0.9
	flip(s)  # a pair at T
	var T := t
	var k := s.flip_no
	# Remote: sees it at T + 0.1, reacts in 0.25 s, so slaps at T + 0.35 (host
	# clock); its packet arrives 0.1 s later, at T + 0.45.
	# Local: sees it at T + 1/60, reacts in 0.30 s, slaps at T + 0.317.
	t = T + 0.317
	s.slap(l, k, t)
	check(s.window_end > 0.0, "the first claim opens the window")
	check(absf(s.window() - 0.23) < 0.001, "window = largest round trip + 30 ms (%.3f)" % s.window())
	t = T + 0.45
	s._play_tick()
	s.slap(r, k, T + 0.35)
	run(s, 0.3)
	var take := last(Proto.SL_TAKE)
	check(take.size() > 0 and int(take[1]) == seat_of(s, r), "the faster reaction wins although its packet came later")
	check(take.size() > 0 and absi(int(take[5]) - 250) <= 2, "its reaction is measured from when the card reached it (%s)" % str(take))
	# No window compensation: the same remote slap landing after the window lost.
	s = table(["remote:0.2", "local"])
	hands = {}
	hands[1] = [card(4), card(6)]
	hands[2] = [card(4, 1), card(9)]
	start(s, hands)
	s.turn = seat_of(s, 1)
	flip(s)
	t += 0.9
	flip(s)
	T = t
	k = s.flip_no
	t = T + 0.3
	s.slap(2, k, t)
	t = T + 0.3 + 0.3  # past the 0.23 s window
	s._play_tick()
	s.slap(1, k, T + 0.29)
	take = last(Proto.SL_TAKE)
	check(take.size() > 0 and int(take[1]) == seat_of(s, 2), "a claim after the window is too late")

func _anti_cheat() -> void:
	# A client claiming an impossible early moment is clamped to arrival - rtt.
	var s := table(["remote:0.1", "local"])
	var hands := {}
	hands[1] = [card(4), card(6)]
	hands[2] = [card(4, 1), card(9)]
	start(s, hands)
	s.turn = seat_of(s, 1)
	flip(s)
	t += 0.9
	flip(s)
	var T := t
	var k := s.flip_no
	t = T + 0.3
	s.slap(2, k, t)  # local, 0.283 s reaction
	t = T + 0.33
	s.slap(1, k, T - 5.0)  # "I slapped five seconds ago"
	var sl := last(Proto.SL_SLAPPED)
	# Clamped to max(seen = T + 0.05, arrival - 0.13 = T + 0.2): reaction 0.15 s.
	check(absi(int(sl[4]) - 150) <= 2, "an early claim is clamped to arrival minus round trip (%s)" % str(sl))
	# A claim from the future is clamped to arrival.
	s = table(["remote:0.1", "local"])
	hands = {}
	hands[1] = [card(4), card(6)]
	hands[2] = [card(4, 1), card(9)]
	start(s, hands)
	s.turn = seat_of(s, 1)
	flip(s)
	t += 0.9
	flip(s)
	T = t
	t = T + 0.4
	s.slap(1, s.flip_no, T + 9.0)
	check(absi(int(last(Proto.SL_SLAPPED)[4]) - 350) <= 2, "a future claim counts as arrival")
	# A lied round trip is capped.
	var rec: SlapServer.Rec = s.players[1]
	rec.rtt = 5.0
	check(s._rtt(rec) <= SlapServer.COMP_MAX, "round trips are capped")
	# Slapping a flip that does not exist yet does nothing.
	sent.clear()
	s.slap(2, s.flip_no + 3, t)
	check(sent.is_empty(), "a flip from the future is ignored")

func _window() -> void:
	var s := table(["local", "bot", "bot"])
	check(absf(s.window() - SlapServer.WINDOW_MIN) < 0.0001, "no remote players: the shortest window")
	var s2 := table(["remote:0.9", "local"])
	start(s2, {1: [card(2)], 2: [card(3)]})
	check(absf(s2.window() - SlapServer.WINDOW_MAX) < 0.0001, "a huge round trip still caps the window")

func _sudden_death() -> void:
	var s := table(["local", "local", "local"], {"minutes": 1})
	var hands := {}
	for i in range(3):
		hands[i + 1] = []
		for j in range(5 + i * 3):
			(hands[i + 1] as Array).append(card(2 + (j % 3) * 3, i))
	start(s, hands)
	s.left = 0.01
	run(s, 0.05)
	check(s.phase == SlapServer.Phase.SUDDEN, "time up starts sudden death")
	var low := seat_of(s, 1)
	run(s, SlapServer.CUT_EVERY + 0.1)
	check(s.out[low], "the lowest stack is cut")
	check(int(last(Proto.SL_BURN)[4]) == SlapServer.Burn.CUT, "a cut burns that stack under the pile")
	# Two left: the next timer starts the final slap instead of a cut.
	for st: int in s._alive_seats():
		for j in range(60):
			(s.hands[st] as Array).append(card(1 + (j * 5 + st) % 13, j % 4))
	run(s, SlapServer.CUT_EVERY + 0.1)
	check(s.phase == SlapServer.Phase.FINAL, "two left: the final slap, not a cut")
	check(s._alive_seats().size() == 2, "the final slap cuts nobody")
	var slapper := -1
	s.next_flip = t  # the test table holds flips until told
	for i in range(600):
		run(s, 1.0 / 60.0)
		if s.flip_no > 0 and int(s.flip_hit.get(s.flip_no, 0)) != 0 and s.window_end < 0.0:
			slapper = int(s.seats[s._alive_seats()[1]])
			s.slap(slapper, s.flip_no, t)
			break
	check(slapper > 0, "a pattern came up in the final slap")
	run(s, 0.6)
	check(s.phase == SlapServer.Phase.RESULTS, "the final pile ends the game")
	check(int(s.places[seat_of(s, slapper)]) == 1, "whoever takes the final pile wins")

func _left_alone() -> void:
	# The only other player leaves: the game ends, and no rematch of one.
	var s := table(["local", "remote:0.05"])
	var hands := {1: [card(2), card(3)], 2: [card(4), card(5)]}
	start(s, hands)
	s.remove_player(2)
	check(s.phase == SlapServer.Phase.RESULTS, "the last opponent leaving ends the game")
	check(int(s.places[seat_of(s, 1)]) == 1, "the one left wins")
	run(s, SlapServer.RESULTS + 0.2)
	check(s.phase == SlapServer.Phase.LOBBY, "alone after results: back to the lobby, no game of one")
	check(s.full_state(1).has("results"), "a welcome carries the podium field")

func _steam_ids() -> void:
	# Steam peer ids are 64-bit: they survive the wire and the server's arrays.
	var steam := 76561198012345678
	var s := table(["local", "bot", "bot"], {"skill": 1, "minutes": 1})
	s._join(steam, "Steamer", false).rtt = 0.06
	run(s, 6.0)
	check(s.seats.has(steam), "a 64-bit id takes a seat")
	var me := seat_of(s, steam)
	# It slaps every card it sees, right or wrong, until the game ends.
	var slapped := 0
	while s.stats.games < 1 and t < 600.0:
		var flip := s.flip_no
		run(s, 0.3)
		me = seat_of(s, steam)
		if s._running() and s.flip_no == flip and me >= 0 and me < s.out.size() and not s.out[me]:
			s.slap(steam, flip, t - 0.05)
			slapped += 1
	check(slapped > 10 and s.stats.games == 1, "the 64-bit player played a whole game (%d slaps)" % slapped)
	var seen := 0
	for m: Array in sent:
		var back: Variant = Proto.decode(Proto.encode(m))
		check(back is Array and Proto.valid(back) and back == m, "message %d survives encoding" % int(m[0]))
		if int(m[0]) == Proto.SL_SETUP and ((back[1] as Dictionary)["seats"] as Array).has(steam):
			seen += 1
		if int(m[0]) == Proto.SL_RESULTS:
			for row: Array in back[1]:
				if int(row[0]) == steam:
					seen += 1
	check(seen >= 2, "the 64-bit id arrives intact in the setup and the results")
	var st: Variant = Proto.decode(Proto.encode([Proto.WELCOME, s.full_state(steam)]))
	var w: Dictionary = st[1]
	check((w["table"]["seats"] as Array).has(steam) and int(w["you"]) == steam, "a welcome keeps the 64-bit id")
	var in_roster := false
	for row: Array in w["roster"]:
		in_roster = in_roster or int(row[0]) == steam
	check(in_roster, "the welcome roster keeps the 64-bit id")

func _full_table() -> void:
	# A full bot table mid-game still takes people in: they watch, and seated
	# bots make way at the next deal. Only people count toward the limit.
	var s := table(["local"], {"skill": 1})
	s.bot_target = 7
	s.fill_bots()
	run(s, 6.0)
	check(s._running() and s.seats.size() == 8, "eight seated and playing")
	var refused := []
	s.refuse = func(id: int, _why: String) -> void: refused.append(id)
	for i in range(SlapServer.MAX_PEOPLE - 1):
		s.handle(500 + i, [Proto.HELLO, Proto.PROTOCOL, "P%d" % i])
	check(refused.is_empty(), "%d people join a full bot table mid-game (refused %d)" % [SlapServer.MAX_PEOPLE - 1, refused.size()])
	s.handle(900, [Proto.HELLO, Proto.PROTOCOL, "One too many"])
	check(refused == [900], "the 13th person is refused")
	# The next deal seats people first; bots that lost their seat leave.
	s._deal()
	var bots := 0
	for r: SlapServer.Rec in s.players.values():
		bots += int(r.bot)
	check(s.seats.size() == 8 and bots == 0, "the next deal seats eight people, no bot left holding a place (%d bots)" % bots)
	check(s.players.size() == SlapServer.MAX_PEOPLE, "the others watch")

func _early_jack() -> void:
	# The first game at a table: the third card flipped is a jack, none before.
	for n in [2, 3, 4, 8]:
		for seed in range(6):
			var kinds: Array = ["local"]
			for i in range(n - 1):
				kinds.append("bot")
			var s := table(kinds, {"seed": 300 + seed * 7 + n})
			while s.phase != SlapServer.Phase.PLAY and t < 120.0:
				t += 1.0 / 60.0
				s.tick(1.0 / 60.0)
			var total := 0
			for h: Array in s.hands:
				total += h.size()
			check(total == 52 * SlapRules.decks_for(n), "%d players: every card is still dealt (%d)" % [n, total])
			var got := []
			for k in range(SlapServer.FIRST_JACK_AT):
				s.next_flip = t
				s.tick(0.0)
				got.append(SlapRules.rank(int(s.pile_up[-1])))
			check(got[-1] == 11 and not got.slice(0, -1).has(11), "%d players: flips %s, a jack third" % [n, str(got)])

func _hidden_cards() -> void:
	# Nothing a peer receives carries a face-down card's value.
	var s := table(["local", "bot", "bot"], {"skill": 2})
	s.tick(0.01)
	var st := s.table_state()
	check(not st.has("hands"), "the table state has counts, not hands")
	for m: Array in sent:
		if int(m[0]) == Proto.SL_SETUP:
			check(not (m[1] as Dictionary).has("hands"), "setup carries counts only")

# --- Whole games ----------------------------------------------------------------------

func _bot_games(per_size: int) -> void:
	for n in [2, 3, 4, 6, 8]:
		var lengths: Array = []
		var longest := 0.0
		var cuts := 0
		var wrong := 0
		var takes := 0
		var contested := 0
		var flips := 0
		var ended_by_cut := 0
		var finals := 0
		var final_time := 0.0
		for g in range(per_size):
			var kinds: Array = []
			for i in range(n):
				kinds.append("bot")
			var s := table(kinds, {"skill": 3, "seed": 1000 + g * 37 + n})
			var limit := 900.0
			var final_from := -1.0
			while s.stats.games < 1 and t < 100.0 + limit:
				t += 1.0 / 30.0
				s.tick(1.0 / 30.0)
				if s.phase == SlapServer.Phase.FINAL and final_from < 0.0:
					final_from = t
			if final_from >= 0.0:
				finals += 1
				final_time += t - final_from
			check(s.stats.games == 1, "%d bots: the game ended (%.0f s)" % [n, t - 100.0])
			lengths.append(s.last_game_time)
			longest = maxf(longest, s.last_game_time)
			cuts += s.stats.cuts
			wrong += s.stats.wrong
			takes += s.stats.takes
			contested += s.stats.contested
			flips += s.stats.flips
			if s.stats.cuts > 0:
				ended_by_cut += 1
		lengths.sort()
		var mean := 0.0
		for x: float in lengths:
			mean += x
		mean /= lengths.size()
		print("[slap-test] %d bots x%d: mean %.0f s, median %.0f s, range %.0f-%.0f s; per game %.0f flips, %.1f takes (%.0f%% contested), %.1f wrong, %.1f cuts; %d/%d reached a cut; %d final slaps, %.1f s long on average" % [
			n, per_size, mean, lengths[lengths.size() / 2], lengths[0], longest, flips / float(per_size), takes / float(per_size),
			100.0 * contested / maxf(1.0, takes), wrong / float(per_size), cuts / float(per_size), ended_by_cut, per_size, finals, final_time / maxf(1.0, finals)])
		check(longest <= 6.5 * 60.0, "%d bots: a game ran %.0f s" % [n, longest])
