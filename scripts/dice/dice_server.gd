class_name DiceServer
extends RefCounted
## Host-only Bluffline authority. It rolls every die, keeps them secret and
## runs the turns. Each player is sent only its own dice (D_ROLL, D_STATE)
## until a call lifts every cup (D_REVEAL carries them all). Moves arrive as
## D_BID / D_CALL with the round number, so a late or repeated message from
## a laggy client can never act on the wrong round, and only the player in
## turn may move. Turn-based: any latency is fine.
##
## Flow: WAIT (seats fill; the host may start at once) -> ROLL (cups shake
## and slam) -> BID (turns until someone calls) -> REVEAL (the count, the
## lost die) -> ROLL again, until one player has dice -> RESULTS (podium)
## -> a new match. When no human at the table has dice left, everything
## runs faster.
##
## Bots and pass-the-pad players are host-owned ids (net.add_bot): the
## server treats them like anyone else and sends them their dice through
## the loopback.

enum Phase { WAIT, ROLL, BID, REVEAL, RESULTS }

const WAIT_TIME := 10.0
## A table with nobody else on the network: just long enough to see it.
const WAIT_SOLO := 1.0
const WAIT_REMATCH := 2.5
const JOIN_EXTEND := 6.0
const ROLL_TIME := 2.4
const TURN_TIME := 40.0
## A seat that timed out once plays fast after that (it is likely away).
const TURN_AWAY := 8.0
const RESULTS_TIME := 14.0
const FAST := 2.5
const MAX_PLAYERS := 8
## Notes (D_NOTE kinds).
const NOTE_TIMEOUT := 0
const NOTE_REROLL := 1
const NOTE_TAKEOVER := 2
## A bot sat down in a leaver's seat, dice and all (id = the bot).
const NOTE_BOT_SEAT := 3

class Rec:
	var id := 0
	var name := ""
	var color := 0
	var color_pref := -1
	var bot := false
	var guest := false
	var seated := false
	var dice := PackedInt32Array()
	var count := 0
	var out := false
	var place := 0
	var wins := 0
	# This match: bids made, liar calls that caught a bluff, bluffs caught.
	var bids := 0
	var good_calls := 0
	var caught := 0
	var away := false

var game: Object
## The session layer: the `Net` autoload, or a stand-in in tests.
var net: Object
var players := {}  # id -> Rec, seated or watching
var seats: Array[int] = []  # seat order (ids)
var phase := Phase.WAIT
var left := WAIT_TIME
var round_no := 0
var match_no := 1
var turn := 0
var bid_q := 0
var bid_f := 0
var bidder := 0
var history: Array = []  # [[id, q, f], ...] this round
var starter := 0
var speed := 1.0
var rules := {}
var last_reveal := {}
var results: Array = []
var _rng := RandomNumberGenerator.new()
var _auto: DiceBot
var _out_order: Array[int] = []
var matches_done := 0
var rounds_done := 0
var _match_round0 := 0
var bad_moves := 0

func _init(g: Object, seed_value := 0, p_net: Object = null) -> void:
	game = g
	net = p_net if p_net != null else Net
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_auto = DiceBot.new(0, _rng.randi() | 1)
	DiceConfig.ensure()
	rules = {"wild": DiceConfig.wild, "exact": DiceConfig.exact, "start": DiceConfig.dice_for(1), "skill": DiceConfig.bot_skill()}
	left = _wait_time()

func _wait_time() -> float:
	if DiceConfig.warmup >= 0.0:
		return DiceConfig.warmup
	return WAIT_SOLO if net.members.is_empty() else WAIT_TIME

func wild() -> bool:
	return bool(rules.wild)

# --- Players ------------------------------------------------------------------------

## The host's own player, its pass-the-pad guests (returns their ids) and the bots.
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	_join(id, pname, false)
	var ids: Array = []
	for n in guest_names:
		if players.size() >= MAX_PLAYERS:
			break
		var gid: int = net.free_bot_id()
		net.add_bot(gid)
		_join(gid, n, false, true)
		ids.append(gid)
	fill_bots()
	return ids

func fill_bots() -> void:
	var have := 0
	for r: Rec in players.values():
		if r.bot:
			have += 1
	var used := {}
	for r: Rec in players.values():
		used[r.name] = true
	# The table seats this machine's players plus the bots asked for; a
	# network player who took a bot's seat and left gets it back to a bot.
	var mine := 0
	for r: Rec in players.values():
		if r.id == net.local_id or r.guest:
			mine += 1
	var target := mini(MAX_PLAYERS, mine + DiceConfig.bots)
	while players.size() < target:
		var id: int = net.free_bot_id()
		net.add_bot(id)
		var nm := DiceBot.bot_name(_rng.randi())
		for k in range(DiceBot.NAMES.size()):
			if not used.has(nm):
				break
			nm = DiceBot.bot_name(DiceBot.NAMES.find(nm) + 1)
		used[nm] = true
		_join(id, nm, true)
		have += 1

func _join(id: int, pname: String, bot: bool, guest := false) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.guest = guest
	if id == net.local_id:
		rec.color_pref = Settings.color_pref
	_assign_color(rec)
	players[id] = rec
	if phase == Phase.WAIT and seats.size() < MAX_PLAYERS:
		rec.seated = true
		seats.append(id)
	print("[dice-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	_sync_all()

func _assign_color(rec: Rec) -> void:
	var used := {}
	for r: Rec in players.values():
		if r.id != rec.id:
			used[r.color] = true
	if rec.color_pref >= 0 and not used.has(rec.color_pref):
		rec.color = rec.color_pref
		return
	for c in range(8):
		if not used.has(c):
			rec.color = c
			return
	rec.color = rec.id % 8

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	var bot := _bot_to_replace() if phase != Phase.RESULTS else null
	if bot == null and players.size() >= MAX_PLAYERS and (phase != Phase.RESULTS or not _any_bot()):
		net.refuse(from, "The table is full")
		return
	net.accept(from)
	if bot != null:
		_take_over(bot, from, Settings.clean_name(pname))
	else:
		_join(from, Settings.clean_name(pname), false)
		net.send_to(from, [Proto.WELCOME, from, Proto.PROTOCOL, state_for(from)])
	if phase == Phase.WAIT:
		left = maxf(left, JOIN_EXTEND)
		_send_flow()

func _any_bot() -> bool:
	for r: Rec in players.values():
		if r.bot:
			return true
	return false

## A bot whose seat a newcomer takes: one still in the match (with the most
## dice), or any bot while the table waits.
func _bot_to_replace() -> Rec:
	var best: Rec = null
	for id: int in seats:
		var r: Rec = players[id]
		if r.bot and not r.out and (best == null or r.count > best.count):
			best = r
	if best == null and phase != Phase.WAIT:
		return null
	if best == null:
		for r: Rec in players.values():
			if r.bot:
				return r
	return best

## A joining player sits down in a bot's seat, dice and all.
func _take_over(bot: Rec, id: int, pname: String) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.color = bot.color
	rec.seated = bot.seated
	rec.dice = bot.dice
	rec.count = bot.count
	rec.out = bot.out
	rec.place = bot.place
	rec.wins = bot.wins
	rec.bids = bot.bids
	rec.good_calls = bot.good_calls
	rec.caught = bot.caught
	players.erase(bot.id)
	net.remove_bot(bot.id)
	players[id] = rec
	var i := seats.find(bot.id)
	if i >= 0:
		seats[i] = id
	if turn == bot.id:
		turn = id
	if bidder == bot.id:
		bidder = id
	if starter == bot.id:
		starter = id
	for h: Array in history:
		if int(h[0]) == bot.id:
			h[0] = id
	var j := _out_order.find(bot.id)
	if j >= 0:
		_out_order[j] = id
	print("[dice-host] %s takes %s's seat" % [pname, bot.name])
	net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, state_for(id)])
	_sync_all(id)
	net.broadcast([Proto.D_NOTE, NOTE_TAKEOVER, id, bot.name])
	if turn == id and phase == Phase.BID:
		_send_turn()

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	if seats.has(id) and not rec.out and not rec.bot \
			and (phase == Phase.ROLL or phase == Phase.BID or phase == Phase.REVEAL):
		_bot_takes_seat(rec)
		return
	players.erase(id)
	var was_seated := seats.has(id)
	seats.erase(id)
	_out_order.erase(id)
	print("[dice-host] %s left" % rec.name)
	if not was_seated or rec.out or phase == Phase.WAIT or phase == Phase.RESULTS:
		if (phase == Phase.WAIT or phase == Phase.RESULTS) and not rec.bot:
			fill_bots()  # the seat they took from a bot goes back to one (at the podium: for the rematch)
		_sync_all()
		return
	if _alive().size() < 2:
		_sync_all()
		_finish_match()
		return
	if phase == Phase.BID or phase == Phase.ROLL:
		# Their dice leave the table: the round starts over.
		if starter == id or not seats.has(starter):
			starter = _alive()[0]
		_sync_all()
		net.broadcast([Proto.D_NOTE, NOTE_REROLL, id, rec.name])
		_start_roll()
	else:
		_sync_all()

## A network player left mid-match: a bot sits down with their dice, so the
## round goes on and the table keeps its size.
func _bot_takes_seat(rec: Rec) -> void:
	var bid_id: int = net.free_bot_id()
	net.add_bot(bid_id)
	var used := {}
	for r: Rec in players.values():
		used[r.name] = true
	var nm := DiceBot.bot_name(_rng.randi())
	for k in range(DiceBot.NAMES.size()):
		if not used.has(nm):
			break
		nm = DiceBot.bot_name(DiceBot.NAMES.find(nm) + 1)
	var bot := Rec.new()
	bot.id = bid_id
	bot.name = nm
	bot.bot = true
	bot.color = rec.color
	bot.seated = true
	bot.dice = rec.dice
	bot.count = rec.count
	bot.place = rec.place
	bot.wins = rec.wins
	players.erase(rec.id)
	players[bid_id] = bot
	seats[seats.find(rec.id)] = bid_id
	for key in ["turn", "bidder", "starter"]:
		if int(get(key)) == rec.id:
			set(key, bid_id)
	for h: Array in history:
		if int(h[0]) == rec.id:
			h[0] = bid_id
	print("[dice-host] %s left; %s takes the seat" % [rec.name, nm])
	_sync_all()
	net.broadcast([Proto.D_NOTE, NOTE_BOT_SEAT, bid_id, rec.name])
	if turn == bid_id and phase == Phase.BID:
		_send_turn()

func _alive() -> Array[int]:
	var out: Array[int] = []
	for id: int in seats:
		var r: Rec = players[id]
		if not r.out:
			out.append(id)
	return out

func total_dice() -> int:
	var n := 0
	for id: int in _alive():
		n += (players[id] as Rec).count
	return n

func _humans_in() -> bool:
	for id: int in _alive():
		if not (players[id] as Rec).bot:
			return true
	return false

# --- State for peers ------------------------------------------------------------------

func seat_rows() -> Array:
	var rows: Array = []
	for id: int in seats:
		var r: Rec = players[id]
		rows.append([r.id, r.name, r.color, r.bot, r.count, r.out, r.place, r.wins])
	return rows

func watcher_rows() -> Array:
	var rows: Array = []
	for r: Rec in players.values():
		if not r.seated:
			rows.append([r.id, r.name, r.color, r.bot])
	return rows

## Everything a peer needs to draw the table: public, plus its own dice.
func state_for(id: int) -> Dictionary:
	var rec: Rec = players.get(id)
	var mine := PackedInt32Array()
	if rec != null and rec.seated and not rec.out and phase in [Phase.ROLL, Phase.BID]:
		mine = rec.dice
	return {"game": "dice", "rules": rules, "phase": phase, "left": left, "round": round_no, "match": match_no,
		"seats": seat_rows(), "watchers": watcher_rows(), "turn": turn, "bid": [bid_q, bid_f, bidder],
		"history": history.duplicate(true), "mine": mine, "you": id, "speed": speed, "results": results}

## Sends every peer (and host-owned id) its view of the table.
func _sync_all(except := 0) -> void:
	for id: int in players:
		if id != except:
			net.send_to(id, [Proto.D_STATE, state_for(id)])

# --- Messages ---------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if kind == Proto.HELLO:
		_on_hello(from, str(msg[2]))
		return
	var rec: Rec = players.get(from)
	if rec == null:
		return
	match kind:
		Proto.D_BID: bid(from, int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.D_CALL: call_bid(from, int(msg[1]), int(msg[2]))
		Proto.EMOTE:
			net.broadcast([Proto.EMOTED, from, clampi(int(msg[1]), 0, 15)])
		Proto.LOOK:
			rec.color_pref = clampi(int(msg[1]), -1, 7)
			_assign_color(rec)
			net.broadcast([Proto.LOOK_SET, rec.id, rec.color, 0])

func _may_move(id: int, rnd: int) -> bool:
	if phase != Phase.BID or rnd != round_no or id != turn:
		bad_moves += 1
		return false
	return true

func bid(id: int, rnd: int, q: int, f: int) -> bool:
	if not _may_move(id, rnd):
		return false
	if not DiceRules.is_raise(q, f, bid_q, bid_f, wild(), total_dice()):
		bad_moves += 1
		return false
	var rec: Rec = players[id]
	rec.bids += 1
	rec.away = false
	bid_q = q
	bid_f = f
	bidder = id
	history.append([id, q, f])
	net.broadcast([Proto.D_BIDDED, round_no, id, q, f])
	turn = _next_after(id)
	_send_turn()
	return true

func call_bid(id: int, rnd: int, kind: int) -> bool:
	if not _may_move(id, rnd):
		return false
	if bid_q <= 0 or bidder == id or not (kind == DiceRules.Call.LIAR or (kind == DiceRules.Call.EXACT and bool(rules.exact))):
		bad_moves += 1
		return false
	(players[id] as Rec).away = false
	_reveal(id, kind)
	return true

func _next_after(id: int) -> int:
	var alive := _alive()
	if alive.is_empty():
		return 0
	var i := seats.find(id)
	for k in range(1, seats.size() + 1):
		var cand: int = seats[(i + k) % seats.size()]
		if not (players[cand] as Rec).out:
			return cand
	return alive[0]

func _turn_time(id: int) -> float:
	var r: Rec = players.get(id)
	if r == null or r.bot:
		return TURN_TIME
	return TURN_AWAY if r.away else TURN_TIME

func _send_turn() -> void:
	left = _turn_time(turn)
	net.broadcast([Proto.D_TURN, round_no, turn, left])

func _send_flow() -> void:
	net.broadcast([Proto.D_FLOW, int(phase), left, round_no, speed])

# --- Flow ------------------------------------------------------------------------------

func tick(dt: float) -> void:
	left -= dt * (speed if phase != Phase.WAIT and phase != Phase.RESULTS else 1.0) * DiceConfig.speed
	match phase:
		Phase.WAIT:
			if left <= 0.0:
				if seats.size() >= 2:
					_start_match()
				else:
					left = 1.0
		Phase.ROLL:
			if left <= 0.0:
				phase = Phase.BID
				turn = starter
				_send_flow()
				_send_turn()
		Phase.BID:
			if left <= 0.0:
				_auto_move()
		Phase.REVEAL:
			if left <= 0.0:
				if _alive().size() <= 1:
					_finish_match()
				else:
					_start_roll()
		Phase.RESULTS:
			if left <= 0.0:
				_rematch()

## The host skips ahead: start the match now (waiting) or the rematch (results).
func skip() -> void:
	if phase == Phase.WAIT or phase == Phase.RESULTS:
		left = 0.0

## A seat ran out of time: the host plays a careful move for it.
func _auto_move() -> void:
	var r: Rec = players.get(turn)
	if r == null:
		turn = _next_after(turn)
		_send_turn()
		return
	if not r.bot:
		r.away = true
	if Settings.quit_after > 0.0:
		print("[dice-host] %s ran out of time (round %d)" % [r.name, round_no])
	net.broadcast([Proto.D_NOTE, NOTE_TIMEOUT, r.id, r.name])
	var d := _auto.decide(r.id, r.dice, total_dice(), bid_q, bid_f, history, wild(), false)
	if str(d.kind) == "bid" and DiceRules.is_raise(int(d.q), int(d.f), bid_q, bid_f, wild(), total_dice()):
		bid(r.id, round_no, int(d.q), int(d.f))
	elif bid_q > 0 and bidder != r.id:
		call_bid(r.id, round_no, DiceRules.Call.LIAR)
	else:
		var m := DiceRules.min_raise(bid_q, bid_f, wild(), total_dice())
		bid(r.id, round_no, m.x, m.y)

func _start_match() -> void:
	_out_order.clear()
	results = []
	rules.start = DiceConfig.dice_for(seats.size())
	rules.skill = DiceConfig.bot_skill()  # a quick game's ladder may have moved at the podium
	_match_round0 = rounds_done
	for id: int in seats:
		var r: Rec = players[id]
		r.count = int(rules.start)
		r.out = false
		r.place = 0
		r.bids = 0
		r.good_calls = 0
		r.caught = 0
	starter = seats[_rng.randi() % seats.size()]
	if DiceConfig.quick and match_no == 1 and seats.has(net.local_id):
		# A quick game's first round: you open, so the first thing you see
		# after the shake is your own move, not a wait on the bots.
		starter = net.local_id
	print("[dice-host] match %d: %d players, %d dice each%s%s, %s bots" % [match_no, seats.size(), int(rules.start),
		", 1s wild" if wild() else "", ", spot on" if bool(rules.exact) else "", ["easy", "normal", "hard"][clampi(int(rules.skill), 0, 2)]])
	_start_roll()

func _start_roll() -> void:
	phase = Phase.ROLL
	round_no += 1
	speed = 1.0 if _humans_in() else FAST
	left = ROLL_TIME
	bid_q = 0
	bid_f = 0
	bidder = 0
	history.clear()
	turn = 0
	if not seats.has(starter) or (players[starter] as Rec).out:
		starter = _next_after(starter) if seats.has(starter) else _alive()[0]
	for id: int in seats:
		var r: Rec = players[id]
		r.dice = DiceRules.roll(r.count, _rng) if not r.out else PackedInt32Array()
	var counts: Array = []
	for id: int in seats:
		counts.append([id, (players[id] as Rec).count])
	_send_flow()
	for id: int in players:
		var r: Rec = players[id]
		var mine := r.dice if r.seated and not r.out else PackedInt32Array()
		net.send_to(id, [Proto.D_ROLL, round_no, counts, mine, starter])

func _reveal(caller: int, kind: int) -> void:
	var all: Array = []
	var dice_total := PackedInt32Array()
	for id: int in _alive():
		var r: Rec = players[id]
		all.append([id, r.dice])
		dice_total.append_array(r.dice)
	var n := DiceRules.count_in(dice_total, bid_f, wild())
	var loser := 0
	var change := -1
	var c: Rec = players[caller]
	var b: Rec = players[bidder]
	if kind == DiceRules.Call.EXACT:
		loser = caller
		if n == bid_q:
			c.good_calls += 1
			if c.count < int(rules.start):
				change = 1  # dead right: a die back
			else:
				loser = bidder  # already at full dice: the bidder pays one instead
	else:
		if n < bid_q:
			loser = bidder
			c.good_calls += 1
			b.caught += 1
		else:
			loser = caller
	var l: Rec = players[loser]
	l.count = clampi(l.count + change, 0, DiceRules.MAX_DICE)
	var out_now := false
	if l.count == 0:
		l.out = true
		out_now = true
		_out_order.append(loser)
		l.place = _alive().size() + 1
	# The loser starts the next round (if still in; else the next seat).
	starter = loser if not l.out else _next_after(loser)
	phase = Phase.REVEAL
	left = DiceRules.reveal_time(n, bid_q)
	rounds_done += 1
	last_reveal = {"round": round_no, "caller": caller, "kind": kind, "bidder": bidder, "q": bid_q, "f": bid_f,
		"dice": all, "count": n, "loser": loser, "change": change, "out": out_now, "speed": speed,
		"left": left, "wild": wild(), "loser_count": l.count, "place": l.place}
	net.broadcast([Proto.D_REVEAL, last_reveal])
	_send_flow()
	if Settings.bot or OS.is_debug_build():
		print("[dice-host] round %d: %s called %s on %s's %s, %d on the table -> %s %s" % [round_no, c.name,
			"SPOT ON" if kind == DiceRules.Call.EXACT else "LIAR", b.name, DiceRules.bid_text(bid_q, bid_f), n,
			l.name, ("gains a die" if change > 0 else ("is out" if out_now else "loses a die"))])

func _finish_match() -> void:
	phase = Phase.RESULTS
	left = RESULTS_TIME if DiceConfig.podium <= 0.0 else DiceConfig.podium * DiceConfig.speed
	var alive := _alive()
	if alive.size() == 1:
		var w: Rec = players[alive[0]]
		w.place = 1
		w.wins += 1
	var ranked: Array = []
	for id: int in seats:
		ranked.append(players[id])
	ranked.sort_custom(func(a: Rec, b: Rec) -> bool:
		var pa := a.place if a.place > 0 else 99
		var pb := b.place if b.place > 0 else 99
		if pa != pb:
			return pa < pb
		return a.count > b.count)
	results = []
	for i in range(ranked.size()):
		var r: Rec = ranked[i]
		if r.place <= 0:
			r.place = i + 1
		results.append([r.id, r.name, r.color, r.bot, r.place, r.wins, r.good_calls, r.caught, r.bids, r.count])
	matches_done += 1
	net.broadcast([Proto.D_RESULTS, results, match_no])
	_send_flow()
	var top: Rec = ranked[0] if not ranked.is_empty() else null
	print("[dice-host] match %d over after %d rounds: %s wins" % [match_no, rounds_done - _match_round0, top.name if top != null else "nobody"])
	if game != null and game.has_method("match_finished"):
		game.call("match_finished", matches_done)

## A new match at the same table: watchers sit down, bots make room.
func _rematch() -> void:
	match_no += 1
	for r: Rec in players.values():
		if not r.seated:
			if seats.size() >= MAX_PLAYERS:
				# A bot stands up for the watcher (any seated bot: after a
				# match most of them are out).
				var gone: Rec = null
				for sid: int in seats:
					if (players[sid] as Rec).bot:
						gone = players[sid]
						break
				if gone == null:
					continue
				players.erase(gone.id)
				net.remove_bot(gone.id)
				seats.erase(gone.id)
			r.seated = true
			seats.append(r.id)
	phase = Phase.WAIT
	left = WAIT_REMATCH
	speed = 1.0
	bid_q = 0
	bid_f = 0
	bidder = 0
	history.clear()
	turn = 0
	for id: int in seats:
		var r: Rec = players[id]
		r.count = int(rules.start)
		r.out = false
		r.place = 0
		r.dice = PackedInt32Array()
	_sync_all()
	_send_flow()

func summary() -> String:
	var parts: Array = []
	for id: int in seats:
		var r: Rec = players[id]
		parts.append("%s %dd %dW" % [r.name, r.count, r.wins])
	return "match %d, round %d, %s, matches %d, bad moves %d: %s" % [match_no, round_no, Phase.keys()[phase],
		matches_done, bad_moves, ", ".join(parts)]
