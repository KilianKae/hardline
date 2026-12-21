class_name SlapServer
extends RefCounted
## Host-only Slapline authority: the deck, every hand, the pile, the flips
## and the verdict on every slap. Peers only ever see face-up cards and
## hand counts (SL_FLIP, SL_TAKE, SL_BURN...), so nobody can peek.
##
## Fairness. A slap names the flip it reacted to (`flip`, the card that was
## on top of that player's screen) and the moment of the slap on the host's
## clock (`at`: a client's estimate through SlapClock; the host's own players
## and bots are exact). The host:
##   1. clamps `at` into what is physically possible: no earlier than the
##      card reached that player (flip time + half its round trip), no
##      earlier than arrival minus its round trip (+ slack), never later than
##      arrival. Round trips are capped (COMP_MAX), so a lying client gains
##      at most half of that;
##   2. judges it: no pattern on that card -> wrong slap (penalty); the next
##      card had already reached that player -> too late; the pile is gone ->
##      too late; else a claim, ranked by its moment minus that player's
##      one-way delay (so a laggy player is not behind by their ping);
##   3. on the first claim of a pile it holds the flips and waits a short
##      window (the largest seated round trip + 30 ms, 50-330 ms) for slower
##      packets, then gives the pile to the best-ranked claim.
##
## Flow: lobby (people drop in) -> deal -> play (round timer, the flips speed
## up) -> sudden death (the lowest stack is cut every CUT_EVERY s, penalties
## double) -> once two are left, the cut is replaced by the final slap (the
## next pile taken wins the game, so a slap always decides it) -> results
## podium -> the next deal (rematch, same table).

## FINAL is last only to keep the older values: it comes after SUDDEN.
enum Phase { LOBBY, DEAL, PLAY, SUDDEN, RESULTS, FINAL }
## SL_SLAPPED results.
enum Res { IN, LATE, WRONG }
## SL_BURN reasons: a wrong slap's penalty, a sudden-death cut, a player who left.
enum Burn { WRONG, CUT, LEFT }
## SL_OUT reasons: out of cards when someone else took a pile; a wrong slap
## with no card to pay; cut in sudden death; left the game; lost the final slap.
enum Out { EMPTY, BROKE, CUT, LEFT, BEATEN }

const LOBBY := 9.0
const LOBBY_SOLO := 0.8
const JOIN_EXTEND := 6.0
const DEAL := 1.8
const RESULTS := 11.0
const FIRST_FLIP := 0.7
## The first game at a table: this flip (1-based) is a jack, so the first
## slap comes within seconds of sitting down, not after a lucky run of cards.
const FIRST_JACK_AT := 3
## Seconds a card. Even sudden death leaves a 0.6 s player time to slap a
## pattern before the next card buries it (0.62 s left 82% of sudden-death
## patterns unclaimed, nobody at an easy table could keep up).
const TEMPO_START := 1.15
const TEMPO_END := 0.92
const TEMPO_SUDDEN := 0.85
## Easy bots warm up: on a table's first WARM_PATTERNS patterns they are
## this much slower and the card stays this much longer, so a newcomer who
## sees it gets the first take (and its +N) in seconds; if they miss it, a
## bot still takes it (it is never left lying).
const WARM_UP := 0.35
const WARM_PATTERNS := 2
const TAKE_PAUSE := 1.45
const CUT_EVERY := 20.0
const PENALTY := 1
const PENALTY_SUDDEN := 2
const WINDOW_MIN := 0.05
const WINDOW_MAX := 0.33
const WINDOW_EXTRA := 0.03
## The most round trip the host credits a claim with (s).
const COMP_MAX := 0.3
const SLACK := 0.03
## Host-side players see a flip one physics frame after it (the loopback).
const LOCAL_DELAY := 1.0 / 60.0
const LOCAL_COMP := 0.05
## When a bot "sees" a flip: when a player could first read it on screen.
## Measured with the human model (--slap-human, real key events at 60 fps):
## from the host's flip to the key event is 141 ms plus the reaction (the
## card's flight shows its face half way through, then a frame each to draw,
## display and read the key); less LOCAL_DELAY that is 124 ms. Without this
## an equal-skill human took 0 of 95 piles from three bots.
const BOT_SEE := 0.125
const MAX_SEATS := 8
## People (not bots) a table takes in all: eight seated, the rest watch
## until the next deal. Bots never count, since they give their seats up.
const MAX_PEOPLE := MAX_SEATS + 4

class Rec:
	var id := 0
	var name := ""
	var color := 0
	var color_pref := -1
	var bot := false
	var guest := false
	var local := false
	var seat := -1
	var wins := 0
	var takes := 0
	var wrong := 0
	var late := 0
	var react_sum := 0.0
	var react_n := 0
	var best_ms := 0
	## Across games (the --quit-after summary).
	var takes_total := 0
	var wrong_total := 0
	var rtt := 0.0
	var last_flip := 0
	var brain: SlapBot

var players := {}  # id -> Rec
## This game's table, by seat (turn order): ids, hands (front = top), out, place.
var seats: Array = []
var hands: Array = []
var out: Array = []
var places: Array = []
var pile_up: Array = []
var pile_down: Array = []
var pile_from := 1
var flip_no := 0
var flip_t := {}
var flip_hit := {}
var last_flipper := -1
var turn := 0
var challenge_owner := -1
var challenge_target := -1
var challenge_left := 0
var next_flip := INF
var claims: Array = []  # [rank, arrival, id, flip, bits, react]
var window_end := -1.0
var phase := Phase.LOBBY
var left := LOBBY_SOLO
var play_t := 0.0
var next_place := 0
var rules := SlapRules.SETS.classic
var round_time := 180.0
var match_no := 0
var setup := {}
var host_id := 1
## No log lines (tests).
var quiet := false
var rng := RandomNumberGenerator.new()
var bot_slaps: Array = []  # [due, id, flip]
var _warm_left := WARM_PATTERNS  # easy tables: first patterns still to warm up on
## Lobby time comes from SlapConfig.lobby when >= 0.
var lobby_override := -1.0
var bot_skill := 3
var bot_target := 0
# Wiring: the scene points these at Net (`use_net`); tests plug in a fake
# clock and capture the messages. (No autoload names here, so the headless
# tests compile this file without the autoloads.)
var clock: Callable = func() -> float: return Time.get_ticks_usec() / 1000000.0
var bcast: Callable = func(_msg: Array) -> void: pass
var send: Callable = func(_id: int, _msg: Array, _reliable: bool) -> void: pass
var transport_rtt: Callable = func(_id: int) -> float: return -1.0
var free_id: Callable = func() -> int: return 100 + players.size()
var add_bot_id: Callable = func(_id: int) -> void: pass
var remove_bot_id: Callable = func(_id: int) -> void: pass
var accept: Callable = func(_id: int) -> void: pass
var refuse: Callable = func(_id: int, _why: String) -> void: pass
var clean_name: Callable = func(n: String) -> String: return n.strip_edges().left(16)
# Counters for tests and the --quit-after summary.
## The last podium (a peer joining during RESULTS gets it in its welcome).
var last_results: Array = []
var stats := {"flips": 0, "takes": 0, "wrong": 0, "late": 0, "cuts": 0, "games": 0, "contested": 0, "kept": 0, "finals": 0}
var game_started_at := 0.0
var last_game_time := 0.0

func _init(p_host := 1, cfg := {}) -> void:
	host_id = p_host
	rng.seed = int(cfg.get("seed", 0)) if int(cfg.get("seed", 0)) != 0 else int(Time.get_ticks_usec())
	rules = SlapRules.rules_of(str(cfg.get("rules", "classic")))
	round_time = float(cfg.get("minutes", 3)) * 60.0
	bot_skill = int(cfg.get("skill", 3))
	bot_target = int(cfg.get("bots", 0))
	lobby_override = float(cfg.get("lobby", -1.0))
	setup = {"rules": rules, "minutes": float(cfg.get("minutes", 3)), "match": 0, "seats": [], "counts": [], "decks": 1}
	# A table hosted for others (LAN, Steam) waits for them; solo and quick
	# play deal at once.
	left = _lobby_time(not bool(cfg.get("open", false)))

## Wires the server to the `Net` session (host side).
func use_net(net: Node, settings: Node) -> void:
	clock = Callable(net, "now")
	bcast = func(msg: Array) -> void: net.call("broadcast", msg)
	send = func(id: int, msg: Array, reliable: bool) -> void: net.call("send_to", id, msg, reliable)
	transport_rtt = func(id: int) -> float:
		var tr: Variant = net.get("transport")
		return float((tr as RefCounted).call("rtt", id)) if tr != null else -1.0
	free_id = Callable(net, "free_bot_id")
	add_bot_id = Callable(net, "add_bot")
	remove_bot_id = Callable(net, "remove_bot")
	accept = Callable(net, "accept")
	refuse = Callable(net, "refuse")
	clean_name = Callable(settings, "clean_name")

func now() -> float:
	return float(clock.call())

func _lobby_time(solo: bool) -> float:
	if lobby_override >= 0.0:
		return lobby_override
	return LOBBY_SOLO if solo else LOBBY

# --- Players --------------------------------------------------------------------

## The host's own player and its couch guests (their ids are returned).
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	_join(id, pname, false).local = true
	var ids: Array = []
	for n in guest_names:
		if players.size() >= MAX_SEATS:
			break
		var gid: int = free_id.call()
		add_bot_id.call(gid)
		var r := _join(gid, n, false, true)
		r.local = true
		ids.append(gid)
	fill_bots()
	return ids

## Every bot plays at `skill` from now on (quick play's ladder between games).
func set_bot_skill(skill: int) -> void:
	bot_skill = skill
	for r: Rec in players.values():
		if r.bot:
			r.brain = SlapBot.new(skill, r.id * 31 + rng.randi() % 1000)

func fill_bots() -> void:
	var have := 0
	for r: Rec in players.values():
		if r.bot:
			have += 1
	while have < bot_target and players.size() < MAX_SEATS:
		var id: int = free_id.call()
		add_bot_id.call(id)
		_join(id, _bot_name(), true)
		have += 1

func _bot_name() -> String:
	var used := {}
	for r: Rec in players.values():
		used[r.name] = true
	var start := rng.randi() % SlapBot.NAMES.size()
	for i in range(SlapBot.NAMES.size()):
		var n := SlapBot.bot_name(start + i)
		if not used.has(n):
			return n
	return "Bot %d" % players.size()

func _join(id: int, pname: String, bot: bool, guest := false) -> Rec:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.guest = guest
	if bot:
		rec.brain = SlapBot.new(bot_skill, id * 31 + rng.randi() % 1000)
	_assign_color(rec)
	players[id] = rec
	if not bot and not guest:
		send.call(id, [Proto.WELCOME, id, Proto.PROTOCOL, full_state(id)], true)
	bcast.call([Proto.JOINED, id, rec.name, rec.color, bot])
	if not quiet:
		print("[slap-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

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

func full_state(id: int) -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.wins, r.seat])
	return {"game": "slap", "setup": setup, "phase": phase, "left": left, "roster": roster, "you": id,
		"table": table_state(), "results": last_results if phase == Phase.RESULTS else []}

## What every peer may know about the table: no hidden card is in it.
func table_state() -> Dictionary:
	var counts: Array = []
	for h: Array in hands:
		counts.append(h.size())
	return {"seats": seats.duplicate(), "counts": counts, "out": out.duplicate(), "places": places.duplicate(),
		"up": pile_up.duplicate(), "down": pile_down.size(), "flip": flip_no, "turn": turn}

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	if rec.seat >= 0 and _running() and not out[rec.seat]:
		var s := rec.seat
		var n: int = hands[s].size()
		pile_down.append_array(hands[s])
		hands[s] = []
		if n > 0:
			bcast.call([Proto.SL_BURN, s, n, 0, Burn.LEFT])
		_knock(s, Out.LEFT)
	players.erase(id)
	bcast.call([Proto.LEFT, id])
	if _running():
		_check_end()

func _people() -> int:
	var n := 0
	for r: Rec in players.values():
		if not r.bot:
			n += 1
	return n

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if players.size() >= MAX_SEATS:
		# A bot gives up its seat (it keeps playing this game if seated).
		for r: Rec in players.values():
			if r.bot and (r.seat < 0 or not _running()):
				players.erase(r.id)
				remove_bot_id.call(r.id)
				bcast.call([Proto.LEFT, r.id])
				break
	# Only people count: a bot seated in this game leaves at the next deal.
	if _people() >= MAX_PEOPLE:
		refuse.call(from, "The table is full")
		return
	accept.call(from)
	_join(from, str(clean_name.call(pname)), false)
	if phase == Phase.LOBBY:
		left = maxf(left, JOIN_EXTEND if lobby_override < 0.0 else lobby_override)
		_send_flow()

# --- Messages ---------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if kind == Proto.HELLO:
		_on_hello(from, str(msg[2]))
		return
	var rec: Rec = players.get(from)
	if rec == null:
		return
	match kind:
		Proto.SL_SLAP:
			slap(from, int(msg[1]), float(msg[2]))
		Proto.SL_SYNC:
			rec.rtt = clampf(float(msg[2]), 0.0, COMP_MAX)
			send.call(from, [Proto.SL_CLOCK, float(msg[1]), now()], false)
		Proto.LOOK:
			rec.color_pref = clampi(int(msg[1]), -1, 7)
			_assign_color(rec)
			bcast.call([Proto.LOOK_SET, rec.id, rec.color, 0])

func _rtt(rec: Rec) -> float:
	var t: float = transport_rtt.call(rec.id)
	return clampf(maxf(rec.rtt, t), 0.0, COMP_MAX)

## How long a flip takes to reach this player's screen.
func one_way(rec: Rec) -> float:
	if rec.bot:
		return 0.0
	if rec.local:
		return LOCAL_DELAY
	return _rtt(rec) * 0.5

func _remote(rec: Rec) -> bool:
	return not rec.bot and not rec.local

func window() -> float:
	var w := 0.0
	for r: Rec in players.values():
		if r.seat >= 0 and _remote(r) and not out[r.seat]:
			w = maxf(w, _rtt(r))
	return clampf(w + WINDOW_EXTRA, WINDOW_MIN, WINDOW_MAX)

## A slap by player `id` on flip `flip` at host time `at` (see the top).
func slap(id: int, flip: int, at: float) -> void:
	var rec: Rec = players.get(id)
	if rec == null or rec.seat < 0 or not _running() or phase == Phase.DEAL:
		return
	var s := rec.seat
	if out[s] or flip < 1 or flip > flip_no or flip <= rec.last_flip:
		return  # out, nonsense, or a second slap on the same card
	rec.last_flip = flip
	var t_now := now()
	if flip < pile_from:
		_late(rec, flip, 0)
		return
	var ow := one_way(rec)
	var comp := LOCAL_COMP if not _remote(rec) else _rtt(rec) + SLACK
	var seen := float(flip_t[flip]) + ow
	var t := clampf(at, maxf(seen, t_now - comp), t_now)
	var react := t - seen
	var ms := int(round(react * 1000.0))
	var bits := int(flip_hit[flip])
	if bits == 0:
		_wrong(rec, flip)
		return
	if flip_t.has(flip + 1) and t >= float(flip_t[flip + 1]) + ow:
		_late(rec, flip, ms)
		return
	claims.append([t - ow, t_now, id, flip, bits, react])
	bcast.call([Proto.SL_SLAPPED, s, flip, Res.IN, ms])
	if window_end < 0.0:
		window_end = t_now + window()

func _late(rec: Rec, flip: int, ms: int) -> void:
	rec.late += 1
	stats.late += 1
	bcast.call([Proto.SL_SLAPPED, rec.seat, flip, Res.LATE, ms])

func _wrong(rec: Rec, flip: int) -> void:
	var s := rec.seat
	rec.wrong += 1
	rec.wrong_total += 1
	stats.wrong += 1
	bcast.call([Proto.SL_SLAPPED, s, flip, Res.WRONG, 0])
	var owe := PENALTY_SUDDEN if sudden(phase) else PENALTY
	var paid := 0
	while paid < owe and not hands[s].is_empty():
		pile_down.append(hands[s].pop_front())
		paid += 1
	if paid > 0:
		bcast.call([Proto.SL_BURN, s, paid, hands[s].size(), Burn.WRONG])
	else:
		_knock(s, Out.BROKE)
		_check_end()

# --- Flow ----------------------------------------------------------------------------

func _running() -> bool:
	return phase == Phase.DEAL or phase == Phase.PLAY or sudden(phase)

## Sudden death or the final slap: fast flips, double penalties.
static func sudden(ph: int) -> bool:
	return ph == Phase.SUDDEN or ph == Phase.FINAL

func tick(dt: float) -> void:
	left -= dt
	match phase:
		Phase.LOBBY:
			if left <= 0.0:
				if players.size() >= 2:
					_deal()
				else:
					left = 1.0
		Phase.DEAL:
			if left <= 0.0:
				phase = Phase.PLAY
				left = round_time
				play_t = 0.0
				next_flip = now() + FIRST_FLIP
				game_started_at = now()
				_send_flow()
		Phase.PLAY, Phase.SUDDEN, Phase.FINAL:
			play_t += dt
			_play_tick()
			if phase == Phase.PLAY and left <= 0.0:
				phase = Phase.SUDDEN
				left = CUT_EVERY
				_send_flow()
			elif phase == Phase.SUDDEN and left <= 0.0:
				if _alive_seats().size() <= 2:
					# Cutting one of two would end the game with no slap.
					phase = Phase.FINAL
					left = 0.0
					stats.finals += 1
					_send_flow()
				else:
					left = CUT_EVERY
					_cut()
					if phase == Phase.SUDDEN:
						_send_flow()
			elif phase == Phase.FINAL:
				left = 0.0
		Phase.RESULTS:
			if left <= 0.0:
				if players.size() >= 2:
					_deal()
				else:
					# Everyone else left: wait in the lobby, no game of one.
					phase = Phase.LOBBY
					left = 1.0
					_send_flow()

func _play_tick() -> void:
	var t := now()
	if not bot_slaps.is_empty():
		var due: Array = []
		var keep: Array = []
		for b: Array in bot_slaps:
			(due if float(b[0]) <= t else keep).append(b)
		bot_slaps = keep
		due.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		for b: Array in due:
			slap(int(b[1]), int(b[2]), float(b[0]))
			if not (phase == Phase.PLAY or sudden(phase)):
				return
	if window_end >= 0.0:
		if t >= window_end:
			_decide()
		return
	if t >= next_flip:
		_flip()

func tempo() -> float:
	if sudden(phase):
		return TEMPO_SUDDEN
	return lerpf(TEMPO_START, TEMPO_END, clampf(play_t / maxf(1.0, round_time), 0.0, 1.0))

func _alive_seats() -> Array:
	var a: Array = []
	for s in range(seats.size()):
		if not out[s]:
			a.append(s)
	return a

## The first seat from `from` (in turn order) still in with cards to flip.
func _next_with_cards(from: int) -> int:
	var n := seats.size()
	for i in range(n):
		var s := (from + i) % n
		if not out[s] and not (hands[s] as Array).is_empty():
			return s
	return -1

func _flip() -> void:
	if SlapRules.has_challenge(rules) and challenge_owner >= 0 and challenge_left == 0:
		var winner: int = challenge_owner if challenge_owner < out.size() and not out[challenge_owner] else int(_alive_seats()[0])
		_award(winner, SlapRules.CHALLENGE, 0, -1)
		return
	var s := -1
	if SlapRules.has_challenge(rules) and challenge_left > 0:
		s = _next_with_cards(challenge_target if challenge_target >= 0 else turn)
		if s < 0 or s == challenge_owner:
			var winner: int = challenge_owner if challenge_owner >= 0 and challenge_owner < out.size() and not out[challenge_owner] else int(_alive_seats()[0])
			_award(winner, SlapRules.CHALLENGE, 0, -1)
			return
		challenge_target = s
	else:
		s = _next_with_cards(turn)
	if s < 0:
		# Nobody has a card to flip: whoever played the last one keeps the pile.
		stats.kept += 1
		_award(last_flipper if last_flipper >= 0 and not out[last_flipper] else _alive_seats()[0], 0, 0, 0)
		return
	var card: int = hands[s].pop_front()
	flip_no += 1
	pile_up.append(card)
	var t := now()
	flip_t[flip_no] = t
	flip_hit[flip_no] = SlapRules.matches(pile_up, rules)
	last_flipper = s
	stats.flips += 1
	bcast.call([Proto.SL_FLIP, flip_no, s, card, t, hands[s].size()])
	if SlapRules.has_challenge(rules):
		var ch := SlapRules.face_chances(card)
		if ch > 0:
			challenge_owner = s
			challenge_left = ch
			var nxt := _next_with_cards((s + 1) % seats.size())
			if nxt < 0 or nxt == s:
				challenge_target = -1
				challenge_left = 0
				turn = s
			else:
				challenge_target = nxt
				turn = nxt
		elif challenge_left > 0:
			challenge_left -= 1
			if challenge_left > 0:
				var nxt := _next_with_cards(challenge_target)
				if nxt < 0 or nxt == challenge_owner:
					challenge_target = -1
					challenge_left = 0
					turn = challenge_owner
				else:
					challenge_target = nxt
					turn = nxt
			else:
				turn = challenge_owner
		else:
			turn = (s + 1) % seats.size()
	else:
		turn = (s + 1) % seats.size()
	next_flip = t + tempo()
	var hot := sudden(phase)
	var warm := match_no == 1 and _warm_left > 0 and bot_skill == 0 and int(flip_hit[flip_no]) != 0 and not hot
	if warm:
		_warm_left -= 1
		next_flip += WARM_UP
	for r: Rec in players.values():
		if r.bot and r.seat >= 0 and not out[r.seat]:
			var d := r.brain.react(pile_up, rules, hot)
			if d >= 0.0:
				if warm:
					d += WARM_UP
				bot_slaps.append([t + BOT_SEE + d, r.id, flip_no])

func _decide() -> void:
	window_end = -1.0
	# Each player's best claim (one may have slapped two flips of this pile).
	var mine := {}
	for c: Array in claims:
		var r: Rec = players.get(int(c[2]))
		if r == null or r.seat < 0 or out[r.seat]:
			continue
		var had: Array = mine.get(r.id, [])
		if had.is_empty() or float(c[0]) < float(had[0]) or (float(c[0]) == float(had[0]) and float(c[1]) < float(had[1])):
			mine[r.id] = c
	var best: Array = []
	var second := INF
	for c: Array in mine.values():
		if best.is_empty() or float(c[0]) < float(best[0]) or (float(c[0]) == float(best[0]) and float(c[1]) < float(best[1])):
			if not best.is_empty():
				second = minf(second, float(best[0]))
			best = c
		else:
			second = minf(second, float(c[0]))
	if best.is_empty():
		claims.clear()
		return
	if second < INF:
		stats.contested += 1
	var rec: Rec = players[int(best[2])]
	var react := float(best[5])
	rec.react_sum += react
	rec.react_n += 1
	var ms := int(round(react * 1000.0))
	if rec.best_ms <= 0 or ms < rec.best_ms:
		rec.best_ms = ms
	var margin := int(round((second - float(best[0])) * 1000.0)) if second < INF else -1
	_award(rec.seat, SlapRules.headline(int(best[4])), ms, margin)

func _award(s: int, rule: int, ms: int, margin: int) -> void:
	var won: Array = pile_down + pile_up
	var n := won.size()
	for i in range(n - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = won[i]
		won[i] = won[j]
		won[j] = tmp
	(hands[s] as Array).append_array(won)
	var rec: Rec = players.get(int(seats[s]))
	if rec != null and rule != 0:
		rec.takes += 1
		rec.takes_total += 1
	stats.takes += 1
	pile_up.clear()
	pile_down.clear()
	pile_from = flip_no + 1
	flip_t.clear()
	flip_hit.clear()
	claims.clear()
	window_end = -1.0
	bot_slaps.clear()
	challenge_owner = -1
	challenge_target = -1
	challenge_left = 0
	bcast.call([Proto.SL_TAKE, s, flip_no, rule, (hands[s] as Array).size(), ms, margin, n])
	for o in range(seats.size()):
		if o != s and not out[o] and (phase == Phase.FINAL and rule != 0 or (hands[o] as Array).is_empty()):
			_knock(o, Out.BEATEN if phase == Phase.FINAL and rule != 0 else Out.EMPTY)
	turn = s
	next_flip = now() + TAKE_PAUSE
	_check_end()

func _knock(s: int, reason: int) -> void:
	if out[s]:
		return
	out[s] = true
	places[s] = next_place
	next_place -= 1
	if s == challenge_owner:
		challenge_owner = -1
		challenge_target = -1
		challenge_left = 0
	bcast.call([Proto.SL_OUT, s, int(places[s]), reason])

func _cut() -> void:
	var alive := _alive_seats()
	if alive.size() <= 1:
		_check_end()
		return
	var low := INF
	var pick: Array = []
	for s: int in alive:
		var c := float((hands[s] as Array).size())
		if c < low:
			low = c
			pick = [s]
		elif c == low:
			pick.append(s)
	var s: int = pick[rng.randi() % pick.size()]
	var n: int = hands[s].size()
	pile_down.append_array(hands[s])
	hands[s] = []
	stats.cuts += 1
	if n > 0:
		bcast.call([Proto.SL_BURN, s, n, 0, Burn.CUT])
	_knock(s, Out.CUT)
	_check_end()

func _check_end() -> void:
	if not _running():
		return
	var alive := _alive_seats()
	if alive.size() <= 1:
		_finish()

func _deal() -> void:
	# Everyone at the table now takes a seat (up to eight; the rest watch).
	match_no += 1
	var ids: Array = players.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var ra: Rec = players[a]
		var rb: Rec = players[b]
		if ra.bot != rb.bot:
			return not ra.bot
		return a < b)
	# Bots that lose their seat to people leave the table, so they don't hold a place.
	for id: int in ids.slice(MAX_SEATS):
		var r: Rec = players[id]
		if r.bot:
			players.erase(id)
			remove_bot_id.call(id)
			bcast.call([Proto.LEFT, id])
	ids = ids.slice(0, MAX_SEATS)
	# A shuffled table, so the host is not always first to flip.
	for i in range(ids.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	for r: Rec in players.values():
		r.seat = -1
		r.takes = 0
		r.wrong = 0
		r.late = 0
		r.react_sum = 0.0
		r.react_n = 0
		r.best_ms = 0
		r.last_flip = 0
	seats = ids
	hands = []
	out = []
	places = []
	for i in range(seats.size()):
		(players[seats[i]] as Rec).seat = i
		hands.append([])
		out.append(false)
		places.append(0)
	var decks := SlapRules.decks_for(seats.size())
	var cards := SlapRules.deck(decks, rng)
	for i in range(cards.size()):
		(hands[i % seats.size()] as Array).append(cards[i])
	pile_up.clear()
	pile_down.clear()
	pile_from = flip_no + 1
	flip_t.clear()
	flip_hit.clear()
	claims.clear()
	bot_slaps.clear()
	window_end = -1.0
	last_flipper = -1
	challenge_owner = -1
	challenge_target = -1
	challenge_left = 0
	next_place = seats.size()
	turn = rng.randi() % seats.size()
	if match_no == 1 and FIRST_JACK_AT > 0:
		_early_jack()
	next_flip = INF
	var counts: Array = []
	for h: Array in hands:
		counts.append(h.size())
	setup = {"rules": rules, "minutes": round_time / 60.0, "match": match_no, "seats": seats.duplicate(),
		"counts": counts, "decks": decks, "turn": turn, "flip": flip_no}
	phase = Phase.DEAL
	left = DEAL
	bcast.call([Proto.SL_SETUP, setup.duplicate(true)])
	_send_flow()

## Swaps a jack into the card that flips FIRST_JACK_AT-th (and no jack before
## it), between hands, so every card is still dealt exactly once.
func _early_jack() -> void:
	var n := seats.size()
	var at := []  # [seat, index in its hand] per flip, in order
	var used := {}
	for k in range(FIRST_JACK_AT):
		var s := (turn + k) % n
		at.append([s, int(used.get(s, 0))])
		used[s] = int(used.get(s, 0)) + 1
	var target: Array = at[FIRST_JACK_AT - 1]
	if (hands[target[0]] as Array).size() <= int(target[1]):
		return
	# A jack from a place that does not flip in the first few cards.
	for s in range(n):
		var h: Array = hands[s]
		for i in range(int(used.get(s, 0)), h.size()):
			if SlapRules.rank(int(h[i])) == 11:
				var th: Array = hands[target[0]]
				var tmp: int = th[target[1]]
				th[target[1]] = h[i]
				h[i] = tmp
				# An earlier flip that is a jack would steal the moment: move it back too.
				for e in range(FIRST_JACK_AT - 1):
					var es: Array = hands[at[e][0]]
					if SlapRules.rank(int(es[at[e][1]])) == 11:
						for j in range(es.size() - 1, int(used.get(at[e][0], 0)) - 1, -1):
							if SlapRules.rank(int(es[j])) != 11:
								var t2: int = es[j]
								es[j] = es[at[e][1]]
								es[at[e][1]] = t2
								break
				return

func _finish() -> void:
	var alive := _alive_seats()
	alive.sort_custom(func(a: int, b: int) -> bool: return (hands[a] as Array).size() > (hands[b] as Array).size())
	for s: int in alive:
		places[s] = next_place - alive.size() + 1 + alive.find(s)
	for s: int in alive:
		out[s] = true
	phase = Phase.RESULTS
	left = RESULTS
	stats.games += 1
	last_game_time = now() - game_started_at
	var rows: Array = []
	for s in range(seats.size()):
		var r: Rec = players.get(int(seats[s]))
		if r == null:
			continue
		if int(places[s]) == 1:
			r.wins += 1
		var avg := int(round(r.react_sum / r.react_n * 1000.0)) if r.react_n > 0 else 0
		rows.append([r.id, r.name, r.color, int(places[s]), (hands[s] as Array).size(), r.takes, r.wrong, r.best_ms, avg, r.wins, r.bot, s])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[3]) < int(b[3]))
	last_results = rows
	bcast.call([Proto.SL_RESULTS, rows])
	_send_flow()
	var w: String = str(rows[0][1]) if not rows.is_empty() else "nobody"
	if not quiet:
		print("[slap-host] game %d: %s wins after %.0f s (%d flips, %d takes, %d wrong, %d cuts)" % [match_no, w,
		last_game_time, stats.flips, stats.takes, stats.wrong, stats.cuts])

func _send_flow() -> void:
	bcast.call([Proto.SL_FLOW, int(phase), left])

func skip_lobby() -> void:
	if phase == Phase.LOBBY and players.size() >= 2:
		left = 0.0

func skip_results() -> void:
	if phase == Phase.RESULTS:
		left = 0.0

func summary() -> String:
	var parts: Array = []
	for r: Rec in players.values():
		parts.append("%s %dW %dT %dX" % [r.name, r.wins, r.takes_total, r.wrong_total])
	return "game %d %s, flips %d takes %d contested %d wrong %d late %d cuts %d kept %d: %s" % [match_no,
		Phase.keys()[phase], stats.flips, stats.takes, stats.contested, stats.wrong, stats.late, stats.cuts,
		stats.kept, ", ".join(parts)]
