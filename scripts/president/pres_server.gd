class_name PresServer
extends RefCounted
## The Crownline host's authority (lives on the host's table scene). Seats
## players, deals, runs the card swaps and every trick, drives bots, keeps
## the turn timer and the score: WARMUP (seats fill, people join) -> DEAL ->
## SWAP (taxes, then gifts back; skipped in round one) -> PLAY -> ROUND_END
## -> ... after the last round -> RESULTS -> the next match.
##
## Everything a client does is a message (the host's own player too, through
## Net's loopback): PR_PLAY names the move it answers, so a late click never
## plays into the next turn. Each human is sent only its own hand (PR_HAND);
## the public table (PR_TABLE) carries hand sizes, the trick and the timer.

enum Phase { WARMUP, DEAL, SWAP, PLAY, ROUND_END, RESULTS }

const WARMUP_TIME := 8.0
## Alone with bots there is no one to wait for: deal almost at once.
const WARMUP_SOLO := 0.6
const JOIN_EXTEND := 6.0
## The deal animation takes 1.63 s (52 cards, 26 ms apart).
const DEAL_TIME := 1.8
## Swap steps: the taxes fly, the President / Vice pick, the gifts fly. Each
## swap is shown on its own for SHOW_EACH (clients queue them).
const SHOW_EACH := 2.0
const GIVE_TIME := 15.0
const ROUND_END_TIME := 6.5
const RESULTS_TIME := 16.0
## A human with nothing that beats the pile passes by itself after this.
const AUTO_PASS := 0.22
## Once only bots still hold cards (every human is out), the table plays
## PresConfig.fast_finish times faster: nobody is waiting on them to think.
## Bots think this much faster until a human has made a first play.
const FIRST_TRICK_THINK := 0.55
## The pile stays on the table this long after everyone passed.
const CLEAR_PAUSE := 0.85
## After someone goes out, a beat for the callout.
const OUT_PAUSE := 1.2
## The table stops for a dethroning.
const DETHRONE_PAUSE := 2.2
const FLOW_INTERVAL := 1.0
const TAUNT_GAP := 1.2

## PR_HAND reasons.
const HAND_DEAL := 0
const HAND_TAX := 1
const HAND_GIFT := 2
const HAND_PLAY := 3
const HAND_SYNC := 4
## PR_EVENT kinds beyond PresRound.Ev (0-5).
const EV_TAX := 10      # seat gives `cards` (its best) to arg
const EV_GIFT := 11     # seat gives `cards` back to arg
const EV_TIMEOUT := 12  # seat's clock ran out (arg 1 lead: it played its lowest)
const EV_DEAL := 13     # arg: the round
const EV_TAKEOVER := 14 # a bot took a seat (arg 1) or a human took over a bot's (arg 0)
const EV_AUTO := 15     # seat cannot beat the pile (passes by itself)

## Plain first names: no titles (the game's own words are President, Vice,
## Citizen, Scum) and nothing that reads as a card ("Jack") or a verb ("Count").
const BOT_NAMES := ["Rosa", "Otto", "Mabel", "Hugo", "Greta", "Felix", "Wanda", "Bruno", "Pip", "Lola", "Ingrid", "Moe"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var local := false
	var color := -1
	var color_pref := -1
	var seat := -1
	var score := 0
	## Role this round (PresRound.ROLE_NAMES), -1 before the first round.
	var role := -1
	var presidencies := 0
	var places: Array = []
	var ready := false
	var last_taunt := -10.0
	var timeouts := 0

var table: Node
var players := {}
var seat_ids: Array[int] = []
var brains := {}  # seat -> PresBot
var round: PresRound
var phase := Phase.WARMUP
var left := WARMUP_TIME
var round_no := 0
var rounds := 5
var match_no := 1
var seats := 5
var move := 0
var turn_total := 15.0
var turn_left := 15.0
## Seconds before the current turn may be taken (a bot thinking, a pause).
var _act_in := 0.0
var _hold := 0.0
## Time to first fun: when the table opened, and whether a human has played yet.
var _born := 0
var _first_play := false
## Round one, for the log: the first time a bot beats a person's play, and
## the first trick a person takes (how soon something happens to you).
var _top_seat := -1
var _first_beaten := false
var _first_trick := false
## [low seat, high seat, count, tax cards, gift cards (empty until chosen)]
var swaps: Array = []
var swap_step := 0
var _flow_in := 0.0
var _rng := RandomNumberGenerator.new()
var stats := {"rounds": 0, "matches": 0, "plays": 0, "passes": 0, "tricks": 0, "timeouts": 0, "rejected": 0, "swaps": 0, "dethroned": 0}

func _init(t: Node) -> void:
	table = t
	_born = Time.get_ticks_msec()
	PresConfig.ensure()
	if PresConfig.seed != 0:
		_rng.seed = PresConfig.seed
	else:
		_rng.randomize()
	rounds = PresConfig.QUICK_ROUNDS if PresConfig.quick_match and not PresConfig.rounds_forced else PresConfig.rounds
	seats = PresConfig.seats
	turn_total = PresConfig.turn_seconds()
	left = PresConfig.warmup if PresConfig.warmup >= 0.0 else WARMUP_TIME
	round = PresRound.new(3)
	round.over = true

static func now() -> float:
	return Net.now()

# --- Roster -----------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.PR_PLAY: _on_play(from, int(msg[1]), int(msg[2]))
		Proto.PR_GIVE: _on_give(from, int(msg[1]), int(msg[2]))
		Proto.PR_LOOK: _on_look(from, int(msg[1]))
		Proto.PR_READY: _on_ready(from)
		Proto.PR_TAUNT: _on_taunt(from, int(msg[1]))

func add_local(id: int, pname: String) -> void:
	_join(id, pname, false, true, Settings.color_pref)
	_fill_bots()
	_arrange()
	_send_setup()
	_send_table()

func humans() -> int:
	var k := 0
	for r: Rec in players.values():
		if not r.bot:
			k += 1
	return k

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if humans() >= 8:
		Net.refuse(from, "The table is full")
		return
	Net.accept(from)
	var rec := _join(from, Settings.clean_name(pname), false, false, -1)
	if phase == Phase.WARMUP:
		_fill_bots()
		_arrange()
		left = maxf(left, JOIN_EXTEND)
	else:
		# Take over a bot's seat at once (its hand, score and rank too).
		var bot := _a_bot_seat()
		if bot != null:
			_hand_over(bot, rec)
	_send_setup()
	_send_table()
	_send_flow()
	_send_hand(rec, HAND_SYNC)

func _join(id: int, pname: String, bot: bool, local: bool, color_pref: int) -> Rec:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.local = local
	rec.color_pref = color_pref
	players[id] = rec
	_assign_color(rec)
	if not bot and not local:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	print("[pres-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _full_state(id: int) -> Dictionary:
	return {"game": "president", "setup": setup(), "table": table_state(), "phase": phase, "left": left, "you": id}

func _a_bot_seat() -> Rec:
	for s in range(seat_ids.size()):
		var r: Rec = players.get(seat_ids[s])
		if r != null and r.bot:
			return r
	return null

## `to` takes `from`'s seat, hand, score and rank; `from` leaves.
func _hand_over(from: Rec, to: Rec) -> void:
	var seat := from.seat
	to.seat = seat
	to.score = from.score
	to.role = from.role
	to.presidencies = from.presidencies
	to.places = from.places.duplicate()
	seat_ids[seat] = to.id
	from.seat = -1
	if to.bot:
		brains[seat] = PresBot.new(PresConfig.bot_skill(), _rng.randi())
	else:
		brains.erase(seat)
	_emit(EV_TAKEOVER, seat, [], 1 if to.bot else 0)
	if from.bot:
		_remove(from.id)
	print("[pres-host] %s takes seat %d from %s" % [to.name, seat, from.name])

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	var seat := rec.seat
	if seat >= 0 and phase != Phase.WARMUP:
		var b := _add_bot()
		_hand_over(rec, b)
		_remove(id)
	else:
		_remove(id)
		if phase == Phase.WARMUP:
			_fill_bots()
			_arrange()
	_send_setup()
	_send_table()

func _remove(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	players.erase(id)
	if rec.seat >= 0 and rec.seat < seat_ids.size() and seat_ids[rec.seat] == id:
		seat_ids[rec.seat] = 0
	if rec.bot:
		Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])

## Bots fill the table up to `seats` (never below three players).
func _fill_bots() -> void:
	var h := humans()
	var want := clampi(maxi(seats, 3) - h, 0, 8 - h)
	var bots: Array = []
	for r: Rec in players.values():
		if r.bot:
			bots.append(r)
	while bots.size() > want:
		var b: Rec = bots.pop_back()
		_remove(b.id)
	while bots.size() < want:
		bots.append(_add_bot())

func _add_bot() -> Rec:
	var id := Net.free_bot_id()
	Net.add_bot(id)
	return _join(id, _bot_name(), true, false, -1)

func _bot_name() -> String:
	var used := {}
	for r: Rec in players.values():
		used[r.name.to_lower()] = true
	var names: Array = BOT_NAMES.duplicate()
	names.shuffle()
	for nm: String in names:
		if not used.has(nm.to_lower()):
			return nm
	return "Bot%d" % (players.size() + 1)

func _assign_color(rec: Rec) -> void:
	var used := {}
	for r: Rec in players.values():
		if r != rec and r.color >= 0:
			used[r.color] = r
	var count := Player.COLORS.size()
	var want := rec.color_pref
	if want >= 0 and want < count:
		var holder: Rec = used.get(want)
		if holder == null:
			rec.color = want
			return
		if holder.bot and not rec.bot:
			rec.color = want
			holder.color = -1
			_assign_color(holder)
			return
	if rec.color >= 0 and not used.has(rec.color):
		return
	for i in range(count):
		if not used.has(i):
			rec.color = i
			return
	rec.color = players.size() % count

func _on_look(from: int, color: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	rec.color_pref = clampi(color, -1, Player.COLORS.size() - 1)
	if rec.color_pref >= 0 and rec.color != rec.color_pref:
		rec.color = -1
	_assign_color(rec)
	_send_setup()

## Seats for everyone: the seated keep their order, newcomers sit after them.
func _arrange() -> void:
	var list: Array = []
	for id: int in seat_ids:
		var r: Rec = players.get(id)
		if r != null and not list.has(r):
			list.append(r)
	var rest: Array = []
	for r: Rec in players.values():
		if not list.has(r):
			rest.append(r)
	rest.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.bot != b.bot:
			return not a.bot
		return a.id < b.id)
	list.append_array(rest)
	list = list.slice(0, 8)
	seat_ids.clear()
	brains.clear()
	for r: Rec in players.values():
		r.seat = -1
	for i in range(list.size()):
		var r: Rec = list[i]
		r.seat = i
		seat_ids.append(r.id)
		if r.bot:
			brains[i] = PresBot.new(PresConfig.bot_skill(), _rng.randi())

func rec_at(seat: int) -> Rec:
	if seat < 0 or seat >= seat_ids.size():
		return null
	return players.get(seat_ids[seat])

func setup() -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.score, r.role, r.presidencies, r.seat])
	return {"round": round_no, "rounds": rounds, "match": match_no, "seats": PackedInt64Array(seat_ids),
		"roster": roster, "turn_total": turn_total, "twos_clear": PresConfig.twos_clear, "revolution": PresConfig.revolution}

func _send_setup() -> void:
	Net.broadcast([Proto.PR_SETUP, setup()])

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.PR_FLOW, phase, maxf(left, 0.0)])

func table_state() -> Dictionary:
	var sizes := PackedInt32Array()
	var passed := PackedInt32Array()
	for i in range(seat_ids.size()):
		sizes.append((round.hands[i] as Array).size() if i < round.n else 0)
		passed.append(1 if i < round.n and round.passed[i] else 0)
	var pile: Array = []
	for p: Array in round.pile.slice(maxi(0, round.pile.size() - 6)):
		pile.append([int(p[0]), PackedInt32Array(p[1])])
	var sw: Array = []
	for s: Array in swaps:
		sw.append([s[0], s[1], s[2], PackedInt32Array(s[3]), PackedInt32Array(s[4])])
	return {
		"turn": round.turn if phase == Phase.PLAY else -1, "move": move, "lead_count": round.lead_count,
		"lead_rank": round.lead_rank, "last": round.last_player, "pile": pile, "sizes": sizes, "passed": passed,
		"finished": PackedInt32Array(round.finished), "trick": round.trick_no, "turn_left": turn_left,
		"turn_total": turn_total, "gone": round.gone, "swaps": sw, "swap_step": swap_step, "round": round_no,
		"hold": _hold, "reversed": round.reversed, "twos_clear": round.twos_clear, "revolution": round.revolution_rule,
	}

func _send_table() -> void:
	Net.broadcast([Proto.PR_TABLE, table_state()])

func _send_hand(rec: Rec, why: int) -> void:
	if rec == null or rec.bot:
		return
	var cards: Array = round.hands[rec.seat] if rec.seat >= 0 and rec.seat < round.n else []
	Net.send_to(rec.id, [Proto.PR_HAND, PresCards.mask_of(cards), why])

func _send_hands(why: int) -> void:
	for r: Rec in players.values():
		_send_hand(r, why)

func _emit(kind: int, seat: int, cards: Array, arg: int) -> void:
	Net.broadcast([Proto.PR_EVENT, kind, seat, PackedInt32Array(cards), arg])

func _flush_round_events() -> void:
	for e: Array in round.drain_events():
		var kind := int(e[0])
		_emit(kind, int(e[1]), e[2], int(e[3]))
		match kind:
			PresRound.Ev.PLAY:
				var top: Rec = rec_at(_top_seat)
				var by: Rec = rec_at(int(e[1]))
				if round_no == 1 and not _first_beaten and top != null and not top.bot and by != null and by.bot:
					_first_beaten = true
					print("[pres-host] first time a bot beats a person: %.1f s after the table opened" % ((Time.get_ticks_msec() - _born) / 1000.0))
				_top_seat = int(e[1])
			PresRound.Ev.CLEAR:
				_top_seat = -1
				var won: Rec = rec_at(int(e[1]))
				if round_no == 1 and not _first_trick and won != null and not won.bot:
					_first_trick = true
					print("[pres-host] first trick a person takes: %.1f s after the table opened" % ((Time.get_ticks_msec() - _born) / 1000.0))
				stats.tricks += 1
				_hold = maxf(_hold, CLEAR_PAUSE / _pace())
			PresRound.Ev.OUT:
				_hold = maxf(_hold, OUT_PAUSE / _pace())
				var who := rec_at(int(e[1]))
				if who != null and not who.bot:
					print("[pres-host] human out %s at %.1fs (bots only now: %s)" % [_ordinal(int(e[3])), Time.get_ticks_msec() / 1000.0, bots_only()])
			PresRound.Ev.DETHRONE:
				stats.dethroned += 1
				print("[pres-host] seat %d dethroned in round %d at %.1fs" % [int(e[1]), round_no, Time.get_ticks_msec() / 1000.0])
				_hold = maxf(_hold, DETHRONE_PAUSE / PresConfig.speed)
				var fallen := rec_at(int(e[1]))
				if fallen != null:
					_send_hand(fallen, HAND_SYNC)
			PresRound.Ev.REVOLUTION:
				_hold = maxf(_hold, 1.4 / _pace())

# --- Client actions -----------------------------------------------------------------------

func _on_play(from: int, mv: int, mask: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.seat < 0 or phase != Phase.PLAY:
		return
	if mv != move or round.turn != rec.seat or _hold > 0.0:
		_reject(rec)
		return
	if mask == 0:
		if round.lead_count == 0 or not round.pass_turn(rec.seat):
			_reject(rec)
			return
		stats.passes += 1
		_after_move(rec)
		return
	var cards := PresCards.from_mask(mask)
	if not round.play(rec.seat, cards):
		_reject(rec)
		return
	stats.plays += 1
	rec.timeouts = 0
	if not _first_play:
		_first_play = true
		print("[pres-host] first human play %.1f s after the table opened (%.1f s after launch)" % [(Time.get_ticks_msec() - _born) / 1000.0, Time.get_ticks_msec() / 1000.0])
	_after_move(rec)

func _reject(rec: Rec) -> void:
	stats.rejected += 1
	_send_hand(rec, HAND_SYNC)
	Net.send_to(rec.id, [Proto.PR_TABLE, table_state()])

func _after_move(rec: Rec) -> void:
	move += 1
	_flush_round_events()
	_send_hand(rec, HAND_PLAY)
	if round.over:
		_round_end()
		return
	_new_turn()
	_send_table()

func _on_give(from: int, rnd: int, mask: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null or phase != Phase.SWAP or swap_step != 1 or rnd != round_no:
		return
	_give(rec.seat, PresCards.from_mask(mask))

## The high seat of a swap hands `cards` back (must be its own, the right count).
func _give(seat: int, cards: Array) -> bool:
	for s: Array in swaps:
		if int(s[1]) != seat or not (s[4] as Array).is_empty():
			continue
		if cards.size() != int(s[2]):
			return false
		var hand: Array = round.hands[seat]
		for c in cards:
			if not hand.has(int(c)) or cards.count(c) > 1:
				return false
		s[4] = cards.duplicate()
		_send_table()
		return true
	return false

func _on_ready(from: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	if phase == Phase.WARMUP and (rec.local or humans() <= 1):
		left = 0.0
	elif phase == Phase.RESULTS:
		rec.ready = true
		var all := true
		for r: Rec in players.values():
			if not r.bot and not r.ready:
				all = false
		if all or rec.local:
			left = minf(left, 0.5)
		_send_flow()
	elif phase == Phase.ROUND_END:
		# The host, or every human at the table, can move on early.
		rec.ready = true
		var all := true
		for r: Rec in players.values():
			if not r.bot and not r.ready:
				all = false
		if all or rec.local:
			left = minf(left, 0.3)

func _on_taunt(from: int, kind: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.seat < 0 or now() - rec.last_taunt < TAUNT_GAP:
		return
	rec.last_taunt = now()
	Net.broadcast([Proto.PR_TAUNTED, rec.seat, clampi(kind, 0, 7)])

# --- Flow ----------------------------------------------------------------------------------

func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0

func tick(dt: float) -> void:
	_flow_in -= dt
	if _flow_in <= 0.0:
		_send_flow()
	match phase:
		Phase.WARMUP:
			if humans() <= 1 and PresConfig.warmup < 0.0:
				left = minf(left, WARMUP_SOLO)
			left -= dt
			if left <= 0.0:
				_new_match()
		Phase.DEAL:
			left -= dt
			if left <= 0.0:
				_begin_swaps()
		Phase.SWAP:
			_tick_swap(dt)
		Phase.PLAY:
			_tick_play(dt)
		Phase.ROUND_END:
			left -= dt
			if left <= 0.0:
				if round_no >= rounds:
					_results()
				else:
					_start_round()
		Phase.RESULTS:
			left -= dt
			if left <= 0.0:
				_new_match()

func _set_phase(p: Phase, secs: float) -> void:
	phase = p
	left = secs / PresConfig.speed
	_send_flow()

func _new_match() -> void:
	round_no = 0
	for r: Rec in players.values():
		r.score = 0
		r.role = -1
		r.presidencies = 0
		r.places.clear()
		r.ready = false
	for b: PresBot in brains.values():
		b.skill = PresConfig.bot_skill()  # quick play: the ladder may have moved
	_fill_bots()
	_arrange()
	_start_round()

func _start_round() -> void:
	round_no += 1
	# Anyone waiting for a seat (joined when no bot could hand one over) sits now.
	var waiting := false
	for r: Rec in players.values():
		if r.seat < 0:
			waiting = true
	if waiting:
		_arrange()
	for r: Rec in players.values():
		if r.seat >= 0 and r.role < 0 and round_no > 1:
			r.role = 2
	var n := seat_ids.size()
	round = PresRound.new(n)
	var pres := _role_seat(0)
	round.deal(_rng, pres if pres >= 0 else _rng.randi_range(0, n - 1))
	round.drain_events()
	swaps.clear()
	swap_step = 0
	move += 1
	_hold = 0.0
	_set_phase(Phase.DEAL, DEAL_TIME)
	_emit(EV_DEAL, -1, [], round_no)
	_send_setup()
	_send_table()
	_send_hands(HAND_DEAL)
	print("[pres-host] round %d of %d (match %d): %d seats" % [round_no, rounds, match_no, n])

func _role_seat(role: int) -> int:
	for s in range(seat_ids.size()):
		var r := rec_at(s)
		if r != null and r.role == role:
			return s
	return -1

func _roles_by_seat() -> Array:
	var out: Array = []
	for s in range(seat_ids.size()):
		var r := rec_at(s)
		out.append(r.role if r != null else -1)
	return out

## The Scum (and Vice-Scum) hand over their best cards at once.
func _begin_swaps() -> void:
	var pairs := PresRound.swap_pairs(_roles_by_seat())
	if pairs.is_empty():
		swaps.clear()
		_begin_play()
		return
	swaps.clear()
	for p: Array in pairs:
		var low: int = p[0]
		var high: int = p[1]
		var k: int = p[2]
		var tax := PresCards.best(round.hands[low], k)
		for c in tax:
			(round.hands[low] as Array).erase(c)
			(round.hands[high] as Array).append(c)
		(round.hands[high] as Array).sort()
		swaps.append([low, high, k, tax, []])
		_emit(EV_TAX, low, tax, high)
		stats.swaps += 1
	swap_step = 0
	_set_phase(Phase.SWAP, SHOW_EACH * swaps.size() + 0.3)
	_send_table()
	_send_hands(HAND_TAX)

func _tick_swap(dt: float) -> void:
	left -= dt
	match swap_step:
		0:
			if left <= 0.0:
				swap_step = 1
				for s: Array in swaps:
					var b: PresBot = brains.get(int(s[1]))
					if b != null:
						s.append(_rng.randf_range(0.8, 1.8) / PresConfig.speed)
				_set_phase(Phase.SWAP, GIVE_TIME)
				_send_table()
		1:
			var waiting := false
			for s: Array in swaps:
				if not (s[4] as Array).is_empty():
					continue
				if s.size() > 5:
					s[5] = float(s[5]) - dt
					if float(s[5]) <= 0.0:
						var b: PresBot = brains.get(int(s[1]))
						var pick := b.give_back(round.hands[int(s[1])], int(s[2])) if b != null else []
						if pick.is_empty() or not _give(int(s[1]), pick):
							_give(int(s[1]), PresBot.new(1).give_back(round.hands[int(s[1])], int(s[2])))
						continue
				waiting = true
			if not waiting or left <= 0.0:
				_apply_gifts()
		2:
			if left <= 0.0:
				_begin_play()

func _apply_gifts() -> void:
	for s: Array in swaps:
		var low: int = s[0]
		var high: int = s[1]
		if (s[4] as Array).is_empty():
			# Too slow: the lowest cards go back.
			s[4] = PresBot.new(1).give_back(round.hands[high], int(s[2]))
		for c in s[4]:
			(round.hands[high] as Array).erase(c)
			(round.hands[low] as Array).append(c)
		(round.hands[low] as Array).sort()
		_emit(EV_GIFT, high, s[4], low)
	swap_step = 2
	_set_phase(Phase.SWAP, SHOW_EACH * swaps.size() + 0.3)
	_send_table()
	_send_hands(HAND_GIFT)

func _begin_play() -> void:
	swap_step = 0
	var hands: Array = round.hands.duplicate(true)
	round.set_hands(hands)
	round.swapped.clear()
	for s: Array in swaps:
		round.swapped.append([int(s[0]), int(s[1]), (s[3] as Array).duplicate(), (s[4] as Array).duplicate()])
	# Dethroning: the reigning President must go out first or drop to Scum.
	round.crown = _role_seat(0) if PresConfig.dethrone else -1
	round.twos_clear = PresConfig.twos_clear
	round.revolution_rule = PresConfig.revolution
	var scum := _role_seat(4)
	if scum >= 0:
		round.start_with(scum)
	else:
		round.start_with(round.holder_of_lowest())
	_flush_round_events()
	_set_phase(Phase.PLAY, 0.0)
	_new_turn()
	_send_table()

## Timer speed for the play: faster once no human is left holding cards
## (and at least one human is at the table to watch).
func _pace() -> float:
	return PresConfig.speed * (PresConfig.fast_finish if bots_only() else 1.0)

## Every seat still holding cards is a bot, and some human is watching.
func bots_only() -> bool:
	var watcher := false
	for s in range(seat_ids.size()):
		var rec := rec_at(s)
		var human := rec != null and not rec.bot
		if human:
			watcher = true
			if not round.out[s]:
				return false
	return watcher

func _new_turn() -> void:
	turn_left = turn_total
	var seat := round.turn
	var rec := rec_at(seat)
	if rec == null:
		_act_in = 0.3
	elif rec.bot:
		var forced := not round.can_beat(seat)
		var think := AUTO_PASS if forced else _rng.randf_range(0.5, 1.0)
		if round_no == 1 and not _first_play:
			think *= FIRST_TRICK_THINK  # get to the newcomer's first play sooner
		if round.lead_count == 0:
			think += 0.25
		_act_in = think / _pace()
	elif not round.can_beat(seat):
		_act_in = AUTO_PASS / PresConfig.speed
	else:
		_act_in = 0.0

func _tick_play(dt: float) -> void:
	if _hold > 0.0:
		_hold -= dt
		return
	var seat := round.turn
	var rec := rec_at(seat)
	_act_in -= dt
	if rec == null or rec.bot:
		if _act_in <= 0.0:
			_bot_move(seat)
		return
	if not round.can_beat(seat):
		if _act_in <= 0.0:
			_emit(EV_AUTO, seat, [], 0)
			round.pass_turn(seat)
			stats.passes += 1
			_after_move(rec)
		return
	turn_left -= dt
	if turn_left <= 0.0:
		stats.timeouts += 1
		rec.timeouts += 1
		if round.lead_count == 0:
			_emit(EV_TIMEOUT, seat, [], 1)
			round.play(seat, round.lowest_single(seat))
		else:
			_emit(EV_TIMEOUT, seat, [], 0)
			round.pass_turn(seat)
		_after_move(rec)

func _bot_move(seat: int) -> void:
	var brain: PresBot = brains.get(seat)
	if brain == null:
		brain = PresBot.new(PresConfig.bot_skill(), _rng.randi())
		brains[seat] = brain
	var pick := brain.choose(PresBot.view_of(round, seat))
	var ok := false
	if not pick.is_empty():
		ok = round.play(seat, pick)
		if ok:
			stats.plays += 1
	if not ok:
		if round.lead_count == 0:
			round.play(seat, round.lowest_single(seat))
		else:
			round.pass_turn(seat)
			stats.passes += 1
	move += 1
	_flush_round_events()
	if round.over:
		_round_end()
		return
	_new_turn()
	_send_table()

func _round_end() -> void:
	stats.rounds += 1
	var n := seat_ids.size()
	var roles := PresRound.roles(n)
	for p in range(round.finished.size()):
		var r := rec_at(round.finished[p])
		if r == null:
			continue
		r.role = roles[p]
		r.score += PresRound.ROLE_POINTS[r.role]
		r.places.append(p)
		if r.role == 0:
			r.presidencies += 1
	for r: Rec in players.values():
		r.ready = false
	_set_phase(Phase.ROUND_END, ROUND_END_TIME)
	_send_setup()
	_send_table()
	var order := PackedStringArray()
	for s: int in round.finished:
		var r := rec_at(s)
		order.append(r.name if r != null else "?")
	print("[pres-host] round %d: %s (%d tricks, %d plays) at %.1fs" % [round_no, ", ".join(order), round.trick_no, round.plays, Time.get_ticks_msec() / 1000.0])

func standings() -> Array:
	var list: Array = []
	for r: Rec in players.values():
		if r.seat >= 0:
			list.append(r)
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.score != b.score:
			return a.score > b.score
		if a.presidencies != b.presidencies:
			return a.presidencies > b.presidencies
		var la: int = a.places[a.places.size() - 1] if not a.places.is_empty() else 99
		var lb: int = b.places[b.places.size() - 1] if not b.places.is_empty() else 99
		return la < lb)
	return list

func _results() -> void:
	stats.matches += 1
	var rows: Array = []
	for r: Rec in standings():
		rows.append([r.id, r.name, r.color, r.bot, r.score, r.presidencies, r.role, PackedInt32Array(r.places), r.seat])
		r.ready = false
	Net.broadcast([Proto.PR_RESULTS, rows, true])
	print("[pres-host] match over: %d round(s) in %.1f s from the table opening" % [round_no, (Time.get_ticks_msec() - _born) / 1000.0])
	_report_ladder(rows)
	_set_phase(Phase.RESULTS, RESULTS_TIME)
	match_no += 1
	print("[pres-host] match won by %s (%s)" % [rows[0][1] if not rows.is_empty() else "nobody",
		", ".join(rows.map(func(x: Array) -> String: return "%s %d" % [x[1], x[4]]))])

## Quick play against bots only: the local player's result moves the
## SkillLadder (once per match). Never with other people at the table.
func _report_ladder(rows: Array) -> void:
	if not PresConfig.quick or Party.active() or rows.is_empty():
		return
	for r: Rec in players.values():
		if not r.bot and r.id != Net.local_id:
			return
	if not players.has(Net.local_id):
		return
	var won: bool = int(rows[0][0]) == Net.local_id
	var level := SkillLadder.report(PresConfig.LADDER_ID, won)
	print("[pres-host] quick match %s: bots now %s" % ["won" if won else "lost", ["easy", "normal", "hard"][level]])

static func _ordinal(k: int) -> String:
	return "%d%s" % [k, ["th", "st", "nd", "rd"][k] if k < 4 else "th"]

func summary() -> String:
	return "matches %d rounds %d plays %d passes %d tricks %d timeouts %d swaps %d dethroned %d rejected %d players %d" % [
		stats.matches, stats.rounds, stats.plays, stats.passes, stats.tricks, stats.timeouts, stats.swaps,
		stats.dethroned, stats.rejected, players.size()]
