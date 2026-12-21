extends Node
## Bluffline checks (run by tests/dice_rules_test.gd):
##   - bids: raises, the smallest raise, wild 1s, counting, the odds
##   - the reveal timeline
##   - whole bot matches for 2-8 players, every skill, every rule set: each
##     ends with one winner, dice only ever leave the table (except a right
##     SPOT ON), no seat ever moves out of turn
##   - privacy: before a reveal no peer is ever sent another player's dice
##   - forged and stale moves are refused and change nothing
##   - every message the host sends passes Proto's schema; the client moves
##     pass the host's byte-layout check
##   - hard bots beat easy ones
##   - a newcomer takes a bot's seat (dice and all) mid-match

var _fails := 0
var _checks := 0
var _sections := 0

class FakeNet:
	extends RefCounted
	var local_id := 1
	var members := {}
	var bots := {}
	var log: Array = []  # [to (-1 = everyone), msg]
	func free_bot_id() -> int:
		var id := 2
		while id == local_id or members.has(id) or bots.has(id):
			id += 1
		return id
	func add_bot(id: int) -> void:
		bots[id] = true
	func remove_bot(id: int) -> void:
		bots.erase(id)
	func accept(id: int) -> void:
		members[id] = true
	func refuse(_id: int, _why: String) -> void:
		pass
	func send_to(id: int, msg: Array, _reliable := true) -> void:
		log.append([id, bytes_to_var(var_to_bytes(msg))])
	func broadcast(msg: Array, _reliable := true, _except := 0) -> void:
		log.append([-1, bytes_to_var(var_to_bytes(msg))])

func _ready() -> void:
	DiceConfig.ensure()
	DiceConfig.warmup = 0.0
	DiceConfig.speed = 1.0
	if "--balance" in OS.get_cmdline_user_args():
		_balance()
		preload("res://tests/test_quit.gd").now(get_tree(), 0)
		return
	if "--bot-stats" in OS.get_cmdline_user_args():
		_bot_stats()
		preload("res://tests/test_quit.gd").now(get_tree(), 0)
		return
	# A section a script error cuts short never counts itself done.
	for section: Callable in [_rules, _timeline, _matches, _forged, _skill, _takeover, _round2, _steam_ids, _quick_ladder, _round4]:
		var before := _sections
		section.call()
		_check(_sections == before + 1, "section %s ran to the end" % section.get_method())
	print("[dice-test] %d checks, %s" % [_checks, "all passed" if _fails == 0 else "%d FAILED" % _fails])
	preload("res://tests/test_quit.gd").now(get_tree(), 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		if _fails < 30:
			print("[dice-test] FAIL: " + what)

# --- Rules ---------------------------------------------------------------------------

func _rules() -> void:
	_check(DiceRules.is_raise(1, 1, 0, 0, false, 10), "any first bid")
	_check(not DiceRules.is_raise(1, 1, 0, 0, true, 10), "no bids on 1s when they are wild")
	_check(DiceRules.is_raise(3, 4, 3, 3, false, 10), "same count, higher face")
	_check(DiceRules.is_raise(4, 2, 3, 6, false, 10), "more dice, any face")
	_check(not DiceRules.is_raise(3, 3, 3, 3, false, 10), "the same bid is no raise")
	_check(not DiceRules.is_raise(3, 2, 3, 5, false, 10), "lower face, same count")
	_check(not DiceRules.is_raise(11, 2, 3, 5, false, 10), "more dice than the table holds")
	_check(DiceRules.min_raise(0, 0, false, 10) == Vector2i(1, 1), "smallest opening")
	_check(DiceRules.min_raise(0, 0, true, 10) == Vector2i(1, 2), "smallest opening, wild")
	_check(DiceRules.min_raise(3, 6, true, 10) == Vector2i(4, 2), "after sixes: one more, lowest face")
	_check(DiceRules.min_raise(10, 6, false, 10) == Vector2i.ZERO, "no raise left")
	_check(DiceRules.min_qty_for(2, 3, 5) == 4 and DiceRules.min_qty_for(6, 3, 5) == 3, "smallest count per face")
	var d := PackedInt32Array([1, 1, 3, 5, 5])
	_check(DiceRules.count_in(d, 5, false) == 2 and DiceRules.count_in(d, 5, true) == 4, "wild 1s count")
	_check(DiceRules.count_in(d, 1, true) == 2, "1s count as themselves")
	var s := 0.0
	for k in range(11):
		s += DiceRules.p_exactly(10, 1.0 / 6.0, k)
	_check(absf(s - 1.0) < 1e-6, "binomial sums to 1")
	_check(absf(DiceRules.p_at_least(10, 0.5, 5) - 0.623046875) < 1e-6, "binomial tail")
	_check(DiceRules.p_at_least(4, 0.3, 0) == 1.0 and DiceRules.p_at_least(4, 0.3, 5) == 0.0, "tail edges")
	_check(DiceRules.bid_text(4, 5) == "four 5s" and DiceRules.bid_text(1, 6) == "one 6", "bid words")
	_sections += 1

func _timeline() -> void:
	var sch := DiceRules.count_schedule(6, 4)
	_check(sch.size() == 6, "a tick per counted die")
	var ok := true
	for i in range(1, sch.size()):
		ok = ok and sch[i] > sch[i - 1]
	_check(ok, "ticks in order")
	_check(sch[3] - sch[2] > sch[4] - sch[3], "suspense before the die that makes the bid")
	_check(DiceRules.reveal_time(0, 3) > 4.0 and DiceRules.reveal_time(12, 10) < 14.0, "reveal length (%.1f, %.1f)" % [DiceRules.reveal_time(0, 3), DiceRules.reveal_time(12, 10)])

# --- Matches ------------------------------------------------------------------------------

## Runs one host with `n` players (all bots; the host's own seat is driven
## by a bot brain too) until `matches` matches finish. Returns stats.
	_sections += 1

func _play(n: int, skills: Array, wild: bool, exact: bool, start: int, seed_value: int, matches := 1) -> Dictionary:
	DiceConfig.bots = n - 1
	DiceConfig.skill = 1
	DiceConfig.wild = wild
	DiceConfig.exact = exact
	DiceConfig.start_dice = start
	var net := FakeNet.new()
	var srv := DiceServer.new(null, seed_value, net)
	srv.add_local(1, "Host")
	var brains := {}
	var i := 0
	for id: int in srv.seats:
		var sk := int(skills[i % skills.size()])
		# 10-12: a model of a person (newcomer, casual, sharp), not a bot.
		brains[id] = DiceHuman.Brain.new(sk - 10, seed_value * 31 + id) if sk >= 10 else DiceBot.new(sk, seed_value * 31 + id)
		i += 1
	var mine := {}  # id -> its dice, as the host told it
	var seen := 0
	var stats := {"rounds": 0, "privacy": 0, "schema": 0, "dice_up": 0, "out_of_turn": 0, "wins": {}, "exact": 0, "bids": 0}
	var last_total := -1
	var steps := 0
	var dt := 0.25
	while srv.matches_done < matches and steps < 200000:
		steps += 1
		srv.tick(dt)
		# Read what the host sent since the last step.
		while seen < net.log.size():
			var item: Array = net.log[seen]
			seen += 1
			var to: int = item[0]
			var msg: Array = item[1]
			if not Proto.valid(msg):
				stats.schema += 1
			var kind: int = msg[0]
			if kind == Proto.D_ROLL:
				if to < 0:
					stats.privacy += 1
				elif srv.players.has(to):
					var r: DiceServer.Rec = srv.players[to]
					if msg[3] != (r.dice if r.seated and not r.out else PackedInt32Array()):
						stats.privacy += 1
					mine[to] = msg[3]
			elif kind == Proto.D_STATE:
				var st: Dictionary = msg[1]
				if to < 0 or (srv.players.has(to) and st.mine.size() > 0 and st.mine != (srv.players[to] as DiceServer.Rec).dice):
					stats.privacy += 1
				for row: Array in st.seats:
					for v: Variant in row:
						if v is PackedInt32Array:
							stats.privacy += 1
			elif kind == Proto.D_REVEAL:
				stats.rounds += 1
				var rv: Dictionary = msg[1]
				if int(rv.kind) == DiceRules.Call.EXACT:
					stats.exact += 1
			elif kind == Proto.D_BIDDED:
				stats.bids += 1
		if srv.phase == DiceServer.Phase.ROLL:
			var t := srv.total_dice()
			if last_total >= 0 and t > last_total and srv.last_reveal.get("change", -1) != 1:
				stats.dice_up += 1
			last_total = t
		if srv.phase == DiceServer.Phase.WAIT:
			last_total = -1
		if srv.phase == DiceServer.Phase.BID and srv.turn != 0:
			var id := srv.turn
			# A seat out of turn tries to move first: always refused.
			var other := srv._next_after(id)
			if other != id:
				var before := srv.history.size()
				srv.bid(other, srv.round_no, srv.total_dice(), 6)
				if srv.history.size() != before:
					stats.out_of_turn += 1
			var b: RefCounted = brains[id]
			var dmine: PackedInt32Array = mine.get(id, PackedInt32Array())
			var dec: Dictionary = b.call("decide", id, dmine, srv.total_dice(), srv.bid_q, srv.bid_f, srv.history, srv.wild(), bool(srv.rules.exact))
			var ok := false
			match str(dec.kind):
				"bid": ok = srv.bid(id, srv.round_no, int(dec.q), int(dec.f))
				"liar": ok = srv.call_bid(id, srv.round_no, DiceRules.Call.LIAR)
				"exact": ok = srv.call_bid(id, srv.round_no, DiceRules.Call.EXACT)
			if not ok:
				# A bot that picked an illegal move: the host's own fallback plays.
				srv.left = 0.0
				srv.tick(0.0)
				stats.bot_illegal = int(stats.get("bot_illegal", 0)) + 1
		if srv.phase == DiceServer.Phase.RESULTS and not srv.results.is_empty():
			var w: int = int(srv.results[0][0])
			var sk: int = int(brains[w].get("skill")) if brains.has(w) else -1
			stats.wins[sk] = int(stats.wins.get(sk, 0)) + 1
			for row: Array in srv.results:
				if brains.has(int(row[0])) and int(brains[int(row[0])].get("skill")) >= 10:
					stats.places = stats.get("places", []) + [int(row[4])]
			stats.winner_dice = int(srv.results[0][9])
			srv.results = []
	stats.steps = steps
	stats.matches = srv.matches_done
	stats.bad_moves = srv.bad_moves
	return stats

func _matches() -> void:
	var total_rounds := 0
	for n in range(2, 9):
		for skill in range(3):
			for rules in [[false, false], [true, true], [false, true]]:
				var st := _play(n, [skill], rules[0], rules[1], 5, 1000 + n * 37 + skill * 7 + int(rules[0]) * 3)
				var tag := "%d players, skill %d, wild %s, exact %s" % [n, skill, rules[0], rules[1]]
				_check(int(st.matches) == 1, "%s: the match ends (%d steps)" % [tag, int(st.steps)])
				_check(int(st.privacy) == 0, "%s: no dice leak (%d)" % [tag, int(st.privacy)])
				_check(int(st.schema) == 0, "%s: every message fits the schema (%d)" % [tag, int(st.schema)])
				_check(int(st.dice_up) == 0, "%s: dice only leave the table" % tag)
				_check(int(st.out_of_turn) == 0, "%s: nobody moves out of turn" % tag)
				_check(int(st.get("bot_illegal", 0)) == 0, "%s: bots only make legal moves (%d)" % [tag, int(st.get("bot_illegal", 0))])
				_check(int(st.get("winner_dice", 0)) >= 1, "%s: the winner has dice" % tag)
				var min_rounds := (n - 1) * 5 * (1 if not rules[1] else 0)
				_check(int(st.rounds) >= min_rounds, "%s: at least %d rounds (%d)" % [tag, min_rounds, int(st.rounds)])
				total_rounds += int(st.rounds)
				if n == 4 and skill == 1 and not rules[0]:
					print("[dice-test] 4 normal bots, exact %s: %d rounds, %.1f bids a round, %d spot-on calls" % [
						rules[1], int(st.rounds), float(st.bids) / maxf(1.0, float(st.rounds)), int(st.exact)])
	# Fewer starting dice, and several matches in a row (rematch).
	var st2 := _play(3, [1], false, true, 2, 77, 3)
	_check(int(st2.matches) == 3, "three matches in a row")
	_check(int(st2.privacy) == 0 and int(st2.schema) == 0, "rematches stay private and valid")
	print("[dice-test] %d rounds played over all matches" % total_rounds)
	_sections += 1

func _skill() -> void:
	var games := 120
	var hard := 0
	for g in range(games):
		# Hard and easy alternate the seat order.
		var st := _play(2, [2, 0] if g % 2 == 0 else [0, 2], false, false, 3, 5000 + g)
		hard += int(st.wins.get(2, 0))
	var rate := float(hard) / games
	print("[dice-test] hard beats easy %.0f%% of %d heads-up matches" % [rate * 100.0, games])
	_check(rate > 0.58, "hard bots beat easy ones (%.2f)" % rate)
	var normal := 0
	for g in range(games):
		var st := _play(2, [1, 0] if g % 2 == 0 else [0, 1], false, false, 3, 9000 + g)
		normal += int(st.wins.get(1, 0))
	print("[dice-test] normal beats easy %.0f%%" % (100.0 * normal / games))
	_check(float(normal) / games > 0.55, "normal bots beat easy ones")
	_sections += 1

func _forged() -> void:
	DiceConfig.bots = 2
	DiceConfig.wild = false
	DiceConfig.exact = false
	DiceConfig.start_dice = 5
	var net := FakeNet.new()
	var srv := DiceServer.new(null, 4242, net)
	srv.add_local(1, "Host")
	while srv.phase != DiceServer.Phase.BID:
		srv.tick(0.1)
	var t := srv.turn
	var other := srv._next_after(t)
	var r := srv.round_no
	_check(not srv.call_bid(t, r, DiceRules.Call.LIAR), "no liar call before any bid")
	_check(not srv.bid(other, r, 1, 2), "a bid out of turn")
	_check(not srv.bid(t, r - 1, 1, 2), "a bid for an old round")
	_check(not srv.bid(t, r, 0, 2), "a bid of zero dice")
	_check(not srv.bid(t, r, 2, 7), "a bid on face 7")
	_check(not srv.bid(t, r, 99, 2), "a bid beyond the table")
	_check(not srv.call_bid(t, r, DiceRules.Call.EXACT), "SPOT ON while the rule is off")
	_check(srv.history.is_empty() and srv.turn == t, "refusals change nothing")
	_check(srv.bid(t, r, 2, 3), "an honest bid")
	_check(srv.turn == other, "the turn passes on")
	_check(not srv.bid(other, r, 2, 3), "the same bid again")
	_check(not srv.bid(other, r, 2, 2), "a lower face")
	_check(not srv.call_bid(t, r, DiceRules.Call.LIAR), "the bidder cannot call itself")
	_check(not Proto.valid([Proto.D_BID, r, 2]), "a short D_BID fails the schema")
	_check(srv.call_bid(other, r, DiceRules.Call.LIAR), "an honest liar call")
	_check(srv.phase == DiceServer.Phase.REVEAL, "the call reveals")
	_check(not srv.call_bid(other, r, DiceRules.Call.LIAR), "a repeated call during the reveal")
	for m: Array in [[Proto.D_BID, 3, 4, 5], [Proto.D_CALL, 9, 1], [Proto.D_BID, 4294967296, -1, 2]]:
		var b := var_to_bytes(m)
		_check(Proto.client_layout(b) and Proto.valid(Proto.decode(b)), "client move %s passes the host's checks" % str(m))
		_check(m[0] in Proto.FROM_CLIENT, "kind %d is a client kind" % m[0])
	_sections += 1

func _takeover() -> void:
	DiceConfig.bots = 3
	DiceConfig.exact = true
	var net := FakeNet.new()
	var srv := DiceServer.new(null, 99, net)
	srv.add_local(1, "Host")
	while srv.phase != DiceServer.Phase.BID:
		srv.tick(0.1)
	var bots_before := 0
	for rec: DiceServer.Rec in srv.players.values():
		bots_before += 1 if rec.bot else 0
	var seat_count := srv.seats.size()
	var at := net.log.size()
	srv.handle(50, [Proto.HELLO, Proto.PROTOCOL, "Newcomer"])
	_check(srv.players.has(50) and srv.seats.has(50), "the newcomer sits down")
	_check(srv.seats.size() == seat_count, "in a bot's seat")
	var me: DiceServer.Rec = srv.players[50]
	_check(me.dice.size() == me.count and me.count > 0, "with the bot's dice")
	var welcomed := false
	for k in range(at, net.log.size()):
		var item: Array = net.log[k]
		if int(item[0]) == 50 and int(item[1][0]) == Proto.WELCOME:
			welcomed = true
			_check(str(item[1][3].game) == "dice", "the welcome says game dice")
			_check(item[1][3].mine == me.dice, "the welcome carries its own dice only")
	_check(welcomed, "the newcomer is welcomed")
	var bots_after := 0
	for rec: DiceServer.Rec in srv.players.values():
		bots_after += 1 if rec.bot else 0
	_check(bots_after == bots_before - 1, "one bot fewer")
	var dice_left := me.dice
	var seat_i := srv.seats.find(50)
	srv.remove_player(50)
	_check(not srv.players.has(50) and not srv.seats.has(50), "the leaver is gone")
	_check(srv.seats.size() == seat_count, "the table keeps its size")
	var heir: DiceServer.Rec = srv.players.get(srv.seats[seat_i])
	_check(heir != null and heir.bot and heir.dice == dice_left, "a bot plays on with the leaver's dice")
	_check(srv.phase == DiceServer.Phase.BID, "the round goes on")
	# A player who leaves before the match starts just goes.
	var srv2 := DiceServer.new(null, 98, net)
	srv2.add_local(1, "Host")
	srv2.handle(60, [Proto.HELLO, Proto.PROTOCOL, "Early"])
	var n2 := srv2.seats.size()
	srv2.remove_player(60)
	_check(srv2.phase == DiceServer.Phase.WAIT and not srv2.players.has(60) and srv2.seats.size() == n2, "leaving the waiting table: a bot sits back down")
	_sections += 1

## Round-2 rules and fixes: SPOT ON at full dice, auto dice, refilling bots,
## joining during the podium.
func _round2() -> void:
	DiceConfig.bots = 3
	DiceConfig.wild = false
	DiceConfig.exact = true
	DiceConfig.start_dice = 0
	for full in [true, false]:
		var net := FakeNet.new()
		var srv := DiceServer.new(null, 777 if full else 778, net)
		srv.add_local(1, "Host")
		while srv.phase != DiceServer.Phase.BID:
			srv.tick(0.1)
		_check(int(srv.rules.start) == 5, "auto dice: 5 each at a table of 4")
		var t := srv.turn
		var other := srv._next_after(t)
		var all := PackedInt32Array()
		for id: int in srv.seats:
			all.append_array((srv.players[id] as DiceServer.Rec).dice)
		var best_f := 2
		for f in range(2, 7):
			if DiceRules.count_in(all, f, false) > DiceRules.count_in(all, best_f, false):
				best_f = f
		var n := DiceRules.count_in(all, best_f, false)
		_check(srv.bid(t, srv.round_no, n, best_f), "a bid that is dead right")
		var caller: DiceServer.Rec = srv.players[other]
		var bidder: DiceServer.Rec = srv.players[t]
		if not full:
			caller.count -= 1
		var c0 := caller.count
		var b0 := bidder.count
		_check(srv.call_bid(other, srv.round_no, DiceRules.Call.EXACT), "SPOT ON called")
		if full:
			_check(caller.count == c0 and bidder.count == b0 - 1 and int(srv.last_reveal.loser) == t, "spot on at full dice: the bidder pays a die")
		else:
			_check(caller.count == c0 + 1 and bidder.count == b0 and int(srv.last_reveal.change) == 1, "spot on below full: a die back")
	# Auto dice at a big table.
	DiceConfig.bots = 7
	var net2 := FakeNet.new()
	var big := DiceServer.new(null, 779, net2)
	big.add_local(1, "Host")
	while big.phase != DiceServer.Phase.BID:
		big.tick(0.1)
	_check(big.seats.size() == 8 and int(big.rules.start) == 3, "auto dice: 3 each at a table of 8")
	_check(DiceConfig.dice_for(4) == 5 and DiceConfig.dice_for(5) == 4 and DiceConfig.dice_for(6) == 4 and DiceConfig.dice_for(7) == 3, "auto dice by table size")
	DiceConfig.start_dice = 5
	_check(DiceConfig.dice_for(8) == 5, "a chosen dice count wins over auto")
	DiceConfig.start_dice = 0
	# A joiner who took a bot's seat and leaves the waiting table: one bot back, not two.
	DiceConfig.bots = 3
	DiceConfig.warmup = 100.0
	var net3 := FakeNet.new()
	var w := DiceServer.new(null, 780, net3)
	w.add_local(1, "Host")
	w.handle(51, [Proto.HELLO, Proto.PROTOCOL, "A"])
	w.handle(52, [Proto.HELLO, Proto.PROTOCOL, "B"])
	_check(w.players.size() == 4, "joiners take bot seats in the warm-up")
	w.remove_player(51)
	_check(w.players.size() == 4 and w.seats.size() == 4, "a leaver's seat goes back to one bot")
	# Joining during the podium: watch, then sit down at the rematch.
	w.phase = DiceServer.Phase.RESULTS
	w.handle(53, [Proto.HELLO, Proto.PROTOCOL, "Late"])
	_check(w.players.has(53) and not w.seats.has(53), "a joiner at the podium watches")
	w._rematch()
	_check(w.seats.has(53) and w.seats.size() <= DiceServer.MAX_PLAYERS, "and sits down for the rematch")
	# The table is the host's seat plus the bots asked for (3); a joiner who
	# sat on top of that and leaves at the podium leaves it at that size,
	# one who took a bot's seat gets a bot back.
	w.phase = DiceServer.Phase.RESULTS
	w.remove_player(53)
	w.remove_player(52)
	w._rematch()
	_check(w.seats.size() == 4, "players who leave at the podium get bots in their seats for the rematch (%d of 4)" % w.seats.size())
	DiceConfig.warmup = -1.0
	_sections += 1

## Balance (tests/dice_balance_test.gd): a model of a person (newcomer,
## casual, sharp) against 4 bots of each skill, many matches; prints the
## person's average place (3.0 is fair at a table of 5) and win rate.
func _balance() -> void:
	var games := 80
	for h in range(3):
		var line := "[dice-balance] %-8s" % ["newcomer", "casual", "sharp"][h]
		for k in range(3):
			var places: Array = []
			for g in range(games):
				var st := _play(5, [10 + h, k, k, k, k], false, true, 0, 20000 + h * 1000 + k * 100 + g)
				places.append_array(st.get("places", []))
			var sum := 0.0
			var wins := 0
			for p: int in places:
				sum += p
				wins += 1 if p == 1 else 0
			line += "  vs %s: place %.2f, wins %2.0f%%" % [["easy", "normal", "hard"][k], sum / maxf(1.0, places.size()), 100.0 * wins / maxf(1.0, places.size())]
		print(line)

## Easy bots' LIAR calls, old bot against new: how often they call a bid
## that holds 85 % / 95 % of the time from their own seat (noise-free
## odds), and whether the people models still beat them as often.
func _bot_stats() -> void:
	var games := 80
	for sane: bool in [false, true]:
		DiceBot.sane = sane
		DiceBot.call_log.clear()
		DiceBot.log_calls = true
		var line := "[dice-bot-stats] %s easy bot:" % ("new" if sane else "old")
		var wins_line := ""
		for h in range(3):
			var places: Array = []
			for g in range(games):
				var st := _play(5, [10 + h, 0, 0, 0, 0], false, true, 0, 20000 + h * 1000 + g)
				places.append_array(st.get("places", []))
			var wins := 0
			var sum := 0.0
			for p: int in places:
				sum += p
				wins += 1 if p == 1 else 0
			wins_line += "  %s wins %2.0f%% (place %.2f)" % [["newcomer", "casual", "sharp"][h], 100.0 * wins / maxf(1.0, places.size()), sum / maxf(1.0, places.size())]
		var n := 0
		var sure85 := 0
		var sure95 := 0
		var held := 0.0
		for c: Array in DiceBot.call_log:
			if int(c[0]) != 0 or str(c[2]) != "liar":
				continue
			n += 1
			sure85 += 1 if float(c[1]) >= 0.85 else 0
			sure95 += 1 if float(c[1]) >= 0.95 else 0
			held += float(c[1])
		line += " %d LIAR calls, %.1f%% on bids that hold >= 85%%, %.1f%% on >= 95%%, called bids hold %.0f%% on average;" % [n, 100.0 * sure85 / maxf(1, n), 100.0 * sure95 / maxf(1, n), 100.0 * held / maxf(1, n)]
		print(line + wins_line)
	DiceBot.log_calls = false
	DiceBot.sane = true

## Steam peer ids are 64-bit: one must survive seating, every message (sent
## through var_to_bytes), its own dice, a move, and the bot that takes over.
func _steam_ids() -> void:
	const BIG := 76561198012345679  # above 2^53 too: no float may carry it
	DiceConfig.bots = 2
	DiceConfig.exact = true
	DiceConfig.start_dice = 0
	DiceConfig.warmup = 100.0
	var net := FakeNet.new()
	var srv := DiceServer.new(null, 4321, net)
	srv.add_local(1, "Host")
	srv.handle(BIG, [Proto.HELLO, Proto.PROTOCOL, "Steam"])
	_check(srv.seats.has(BIG) and srv.players.has(BIG), "a 64-bit id takes a seat")
	srv.skip()
	while srv.phase != DiceServer.Phase.BID:
		srv.tick(0.1)
	var rec: DiceServer.Rec = srv.players[BIG]
	var seen_row := false
	var own_dice := false
	for e: Array in net.log:
		var to: int = e[0]
		var msg: Array = e[1]
		if int(msg[0]) == Proto.D_STATE:
			for row: Array in (msg[1] as Dictionary).seats:
				if int(row[0]) == BIG:
					seen_row = true
		if int(msg[0]) == Proto.D_ROLL and to == BIG:
			own_dice = msg[3] == rec.dice and rec.dice.size() > 0
	_check(seen_row, "the 64-bit id arrives whole in the table state")
	_check(own_dice, "the 64-bit player is sent their own dice")
	var guard := 0
	while srv.turn != BIG and guard < 20:
		var t := srv.turn
		var m := DiceRules.min_raise(srv.bid_q, srv.bid_f, srv.wild(), srv.total_dice())
		srv.bid(t, srv.round_no, m.x, m.y)
		guard += 1
	_check(srv.turn == BIG, "the turn reaches the 64-bit id")
	var m2 := DiceRules.min_raise(srv.bid_q, srv.bid_f, srv.wild(), srv.total_dice())
	var bids_before := srv.history.size()
	srv.handle(BIG, [Proto.D_BID, srv.round_no, m2.x, m2.y])
	_check(srv.history.size() == bids_before + 1 and int(srv.history[-1][0]) == BIG, "a bid from the 64-bit id is taken and credited")
	var dice_before := rec.dice
	srv.remove_player(BIG)
	var heir := 0
	for id: int in srv.seats:
		if (srv.players[id] as DiceServer.Rec).dice == dice_before and id != BIG:
			heir = id
	_check(not srv.players.has(BIG) and heir != 0, "a bot sits down with the 64-bit player's dice")
	DiceConfig.warmup = -1.0
	_sections += 1

## QUICK GAME tables: the bots play at the SkillLadder level (re-read at each
## match), and you open the first round. Custom tables keep the chosen skill.
func _quick_ladder() -> void:
	SkillLadder.reset_for_tests()
	DiceConfig.bots = 3
	DiceConfig.skill = 2
	DiceConfig.warmup = 0.0
	DiceConfig.quick = true
	var srv := DiceServer.new(null, 99, FakeNet.new())
	srv.add_local(1, "Host")
	while srv.phase != DiceServer.Phase.BID:
		srv.tick(0.1)
	_check(int(srv.rules.skill) == 0, "a first quick game has easy bots (custom skill was hard)")
	_check(srv.starter == 1 and srv.turn == 1, "you open a quick game's first round")
	SkillLadder.report("dice", true)
	srv._start_match()
	_check(int(srv.rules.skill) == 1, "after a win the next quick match has normal bots")
	DiceConfig.quick = false
	var custom := DiceServer.new(null, 98, FakeNet.new())
	_check(int(custom.rules.skill) == 2, "a custom table keeps the chosen skill")
	DiceConfig.skill = 1
	DiceConfig.warmup = -1.0
	_sections += 1

# --- Round 4: the words of a reveal and the podium, for "you" ------------------------------

func _round4() -> void:
	var names := {1: "Rosa", 2: "Vic", 3: "Mags"}
	var plain := func(id: int) -> String: return names.get(id, "?")
	var me_vic := func(id: int) -> String: return "You" if id == 2 else names.get(id, "?")
	# The audit's case: the count equals the bid.
	var rv := {"q": 3, "f": 4, "count": 3, "kind": DiceRules.Call.LIAR, "caller": 2, "bidder": 1, "loser": 2, "change": -1, "out": false}
	var w: Array = DiceHud.verdict_words(rv, plain)
	_check(w[0] == "THE BID HOLDS", "count = bid holds: %s" % w[0])
	_check(str(w[1]).contains("exactly the 3 bid"), "count = bid reads 'exactly': %s" % w[1])
	_check(not str(w[1]).contains("more than"), "count = bid never says 'more than': %s" % w[1])
	_check(w[2] == "Vic called LIAR and was wrong: loses a die", "third person: %s" % w[2])
	w = DiceHud.verdict_words(rv, me_vic)
	_check(w[2] == "You called LIAR and were wrong: you lose a die", "you: %s" % w[2])
	rv.count = 5
	_check(str(DiceHud.verdict_words(rv, plain)[1]).contains("more than the 3 bid"), "count > bid says 'more than'")
	rv.count = 1
	rv.loser = 1
	w = DiceHud.verdict_words(rv, me_vic)
	_check(w[0] == "CAUGHT BLUFFING" and str(w[1]).begins_with("only 1"), "caught: %s / %s" % [w[0], w[1]])
	_check(w[2] == "Rosa bid too high: loses a die", "caught, third person: %s" % w[2])
	var me_rosa := func(id: int) -> String: return "You" if id == 1 else names.get(id, "?")
	rv.out = true
	_check(DiceHud.verdict_words(rv, me_rosa)[2] == "You bid too high: you're OUT", "caught, you out")
	_check(DiceHud.call_words(rv, me_rosa) == "Vic calls LIAR on your three 4s", "call words, your bid: %s" % DiceHud.call_words(rv, me_rosa))
	_check(DiceHud.call_words(rv, me_vic) == "You call LIAR on Rosa's three 4s", "call words, you call: %s" % DiceHud.call_words(rv, me_vic))
	var ex := {"q": 2, "f": 6, "count": 2, "kind": DiceRules.Call.EXACT, "caller": 3, "bidder": 1, "loser": 3, "change": 1, "out": false}
	var me_mags := func(id: int) -> String: return "You" if id == 3 else names.get(id, "?")
	_check(DiceHud.verdict_words(ex, me_mags)[2] == "You were dead right: you win a die back", "spot on, you: %s" % DiceHud.verdict_words(ex, me_mags)[2])
	# The podium: you win, or how close it was.
	var rows := [[1, "Rosa", 0, true, 1, 1, 3, 0, 9, 1], [2, "Vic", 1, false, 2, 0, 2, 1, 8, 0], [3, "Mags", 2, true, 3, 0, 1, 2, 7, 0]]
	_check(DiceHud.results_words(rows, 1)[0] == "YOU WIN!", "podium: you win")
	var r2: Array = DiceHud.results_words(rows, 2)
	_check(r2[0] == "ROSA WINS" and r2[1] == "SO CLOSE!  YOU FINISHED 2ND" and r2[2] == "one die from the win: Rosa had 1 left", "podium 2nd: %s" % [r2])
	var r3: Array = DiceHud.results_words(rows, 3)
	_check(r3[1] == "YOU FINISHED 3RD" and r3[2] == "2 cups outlasted yours", "podium 3rd: %s" % [r3])
	_check(str(DiceHud.results_words(rows, 0)[1]).contains("1 die left"), "podium, pass the pad")
	# Round 5: how close, and the call that cost it.
	var out_rv := {"q": 4, "f": 3, "count": 4, "kind": DiceRules.Call.LIAR, "caller": 3, "bidder": 1, "loser": 3, "change": -1, "out": true}
	var ex3 := {"round": 5, "rounds": 14, "rv": out_rv, "above_id": 2, "above_round": 6}
	var r5: Array = DiceHud.results_words(rows, 3, ex3, me_mags)
	_check(r5[2] == "out in round 5 of 14  ·  Vic, in 2nd, lasted just one round more", "how close, 3rd: %s" % r5[2])
	_check(r5[3] == "lost it on your LIAR on Rosa's four 3s: there were 4", "lost it, liar: %s" % r5[3])
	out_rv.count = 1
	out_rv.caller = 1
	out_rv.bidder = 3
	_check(DiceHud.lost_it_words(out_rv, me_mags) == "your bid of four 3s: there was only 1", "lost it, caught: %s" % DiceHud.lost_it_words(out_rv, me_mags))
	out_rv.count = 0
	_check(str(DiceHud.verdict_words(out_rv, plain)[1]) == "no threes on the table, the bid was 4", "no dice: %s" % DiceHud.verdict_words(out_rv, plain)[1])
	_sections += 1
