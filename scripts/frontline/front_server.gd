class_name FrontServer
extends RefCounted
## Host-authoritative Frontline server (pure RefCounted, no nodes).
## A table is one or more duels side by side (FrontSim.foes), each with its own clock.
## Phases: WARMUP -> MULLIGAN -> PLAY -> ROUND_END -> DRAFT -> PLAY ... -> RESULTS -> next match.

enum Phase { WARMUP, MULLIGAN, PLAY, ROUND_END, RESULTS, DRAFT,
	CAMP, SPOILS, ROAD, SHRINE, REST, MARKET, EVENT }  # from CAMP on: between a campaign's battles (FrontWarServer)

const WARMUP_TIME := 7.0
const WARMUP_SOLO := 0.5
const JOIN_EXTEND := 5.0
const MULLIGAN_TIME := 12.0
const ROUND_END_TIME := 5.5
const RESULTS_TIME := 14.0
const DRAFT_TIME := 18.0
const INTRO := 1.4      # the round's title is read before the first turn's clock runs
const INTRO_RUN := 2.8  # with a rival's line under it
const FLOW_INTERVAL := 0.8

const HAND_DEAL := 0
const HAND_MULLIGAN := 1
const HAND_PLAY := 2
const HAND_DRAW := 3
const HAND_SYNC := 4

const BOT_NAMES := ["Vex", "Kora", "Rook", "Nyx", "Jett", "Sable", "Dex", "Mina", "Taro", "Zed"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var local := false
	var color := -1
	var color_pref := -1
	var deck_pref := -1
	var seat := -1
	var ready := false
	var wins := 0
	var timeouts := 0  # missed turns in a row

var table: Node
var players := {}       # peer_id -> Rec
var seat_ids: Array[int] = []
var brains := {}        # seat -> FrontBot
var sim: FrontSim
var phase := Phase.WARMUP
var left := WARMUP_TIME
var match_no := 1
var seats := 4
var turn_total := 14.0
var clocks: Array[float] = []  # seat -> seconds left for the turn in its duel
var run: FrontRun       # set when this table plays Classic Duels
var lesson: FrontLesson # set when this table is the tutorial
var _bot_timers := {}   # seat -> float seconds until bot acts
var _flow_acc := 0.0
var _rng := RandomNumberGenerator.new()
var _next_bot_id := -100
var stats := {"rounds": 0, "plays": 0, "passes": 0, "rejected": 0}

func _init(p_table: Node = null) -> void:
	table = p_table
	FrontConfig.ensure()
	run = FrontConfig.run if FrontConfig.conquest else null
	lesson = FrontLesson.new() if FrontConfig.lesson else null
	seats = FrontConfig.table_seats()
	turn_total = FrontConfig.turn_seconds()
	_rng.seed = FrontConfig.seed if FrontConfig.seed != 0 else randi()
	left = FrontConfig.warmup if FrontConfig.warmup >= 0.0 else (WARMUP_SOLO if _is_solo_quick() else WARMUP_TIME)

func _is_solo_quick() -> bool:
	return run != null or lesson != null or not Party.active() and (FrontConfig.quick or Settings.quick_play)

func add_local(id: int, player_name: String) -> void:
	var rec := _make_rec(id, player_name, false, true)
	rec.color_pref = Settings.color_pref
	rec.deck_pref = FrontConfig.deck
	rec.color = _assign_color(rec.color_pref)
	players[id] = rec
	_send_welcome(id)

func _make_rec(id: int, player_name: String, is_bot: bool, is_local: bool) -> Rec:
	var r := Rec.new()
	r.id = id
	r.name = player_name
	r.bot = is_bot
	r.local = is_local
	return r

func _assign_color(pref: int) -> int:
	var used := {}
	for r: Rec in players.values():
		if r.color >= 0:
			used[r.color] = true
	if pref >= 0 and pref < Player.COLORS.size() and not used.has(pref):
		return pref
	for i in range(Player.COLORS.size()):
		if not used.has(i):
			return i
	return players.size() % Player.COLORS.size()

# --- Net hooks ---------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	match kind:
		Proto.HELLO:
			_on_hello(from, int(msg[1]), str(msg[2]))
		Proto.FR_LOOK:
			if players.has(from):
				var rec: Rec = players[from]
				rec.color_pref = int(msg[1])
				rec.color = -1  # its own old colour is free to pick again
				rec.color = _assign_color(rec.color_pref)
				_send_setup()
		Proto.FR_DECK:
			if players.has(from):
				var rec: Rec = players[from]
				rec.deck_pref = clampi(int(msg[1]), -1, 3)
				if phase == Phase.WARMUP:
					_send_setup()
		Proto.FR_READY:
			if players.has(from):
				(players[from] as Rec).ready = true
				_check_ready_skip()
		Proto.FR_MULLIGAN:
			_on_mulligan(from, int(msg[1]))
		Proto.FR_DRAFT:
			if phase == Phase.DRAFT and players.has(from) and (players[from] as Rec).seat >= 0:
				_draft((players[from] as Rec).seat, int(msg[1]))
		Proto.FR_PLAY:
			_on_play(from, int(msg[1]), int(msg[2]), int(msg[3]), int(msg[4]), int(msg[5]))

func peer_gone(id: int) -> void:
	if not players.has(id):
		return
	var rec: Rec = players[id]
	if phase == Phase.WARMUP:
		players.erase(id)
		_send_setup()
	elif rec.seat >= 0 and sim != null:
		# Replace departed human with a bot in the same seat.
		_hand_to_bot(rec)
		brains[rec.seat] = FrontBot.new(FrontConfig.bot_skill(), _rng.randi())
		if phase == Phase.PLAY and _on_turn(rec.seat):
			_schedule_bot(rec.seat)
		_send_setup()
		if phase == Phase.DRAFT and not sim.seats[rec.seat].offer.is_empty():
			_draft(rec.seat, (brains[rec.seat] as FrontBot).pick_draft(sim, rec.seat))

## A bot takes over this player's seat, under an id of its own: on Steam a friend who comes
## back has the same id as before, and must not be taken for someone already at the table.
func _hand_to_bot(rec: Rec) -> void:
	players.erase(rec.id)
	rec.id = _next_bot_id
	_next_bot_id -= 1
	rec.bot = true
	rec.local = false
	rec.name = _stand_in_name(rec.name)
	players[rec.id] = rec
	seat_ids[rec.seat] = rec.id

func _stand_in_name(pname: String) -> String:
	return "%s (Bot)" % pname

func _on_hello(from: int, proto_ver: int, pname: String) -> void:
	if proto_ver != Proto.PROTOCOL:
		Net.refuse(from, "Version mismatch (host %d)" % Proto.PROTOCOL)
		return
	if players.has(from):
		_send_welcome(from)
		return
	if run != null:
		Net.refuse(from, "This table plays Classic Duels, alone")
		return
	if lesson != null:
		Net.refuse(from, "This table is a tutorial, for one player")
		return
	if phase == Phase.WARMUP:
		if players.size() >= 8:
			Net.refuse(from, "The table is full")
			return
		# Without this the player gets no broadcasts and is dropped after a few seconds.
		Net.accept(from)
		var rec := _make_rec(from, Settings.clean_name(pname), false, false)
		rec.color = _assign_color(-1)
		players[from] = rec
		if players.size() > seats:
			seats = FrontSim.even_seats(players.size())
		if left < JOIN_EXTEND and FrontConfig.warmup < 0.0:
			left = JOIN_EXTEND
		_send_welcome(from)
		_send_setup()
		return
	# Mid-match join: take over a bot seat if available, first the one left behind.
	var own := _stand_in_name(Settings.clean_name(pname))
	var order := seat_ids.filter(func(sid: int) -> bool: return players.has(sid) and (players[sid] as Rec).name == own)
	order.append_array(seat_ids)
	for sid: int in order:
		var r: Rec = players.get(sid)
		if r != null and r.bot:
			var seat := r.seat
			Net.accept(from)
			players.erase(sid)
			var rec := _make_rec(from, Settings.clean_name(pname), false, false)
			rec.seat = seat
			rec.color = r.color
			rec.deck_pref = sim.seats[seat].faction if sim != null else 0
			players[from] = rec
			seat_ids[seat] = from
			brains.erase(seat)
			_bot_timers.erase(seat)
			_send_welcome(from)
			_send_setup()
			_send_hand(from, HAND_SYNC)
			_send_state()
			return
	Net.refuse(from, "The table is full")

func _send_welcome(to: int) -> void:
	var state := {"game": "frontline", "setup": _setup_dict()}
	Net.send_to(to, [Proto.WELCOME, to, Proto.PROTOCOL, state])
	if sim != null and players.has(to):
		_send_hand(to, HAND_SYNC)
		Net.send_to(to, [Proto.FR_STATE, _state_dict()])
		if phase == Phase.DRAFT and (players[to] as Rec).seat >= 0:
			Net.send_to(to, [Proto.FR_OFFER, sim.seats[(players[to] as Rec).seat].offer.duplicate()])
		_send_flow()

# --- Tick loop ---------------------------------------------------------------------------

func _human_count() -> int:
	var c := 0
	for r: Rec in players.values():
		if not r.bot:
			c += 1
	return c

## True when playing solo against bots (no countdown timer — take your time!).
func is_solo_bots() -> bool:
	return _human_count() <= 1

func step(delta: float) -> void:
	var dt := delta * FrontConfig.speed
	_flow_acc += dt
	var solo := is_solo_bots()
	match phase:
		Phase.WARMUP:
			left -= dt
			if left <= 0.0 and (run == null or run.reward.is_empty()):
				_start_match()
		Phase.MULLIGAN:
			left -= dt
			_step_bot_mulligans(dt)
			if sim.all_mulligan_done() or left <= 0.0:
				for i in range(sim.seat_count):
					if not sim.seats[i].mulligan_done:
						sim.apply_mulligan(i, 0)
				_begin_round()
		Phase.PLAY:
			var speed_mul := 2.5 if _all_humans_done_in_round() else 1.0
			var eff_dt := dt * speed_mul
			_step_bot_plays(eff_dt)
			if not solo and phase == Phase.PLAY:
				for i in range(sim.seat_count):
					clocks[i] -= eff_dt
				for i in range(sim.seat_count):
					if phase == Phase.PLAY and clocks[i] <= 0.0 and _on_turn(i):
						_on_turn_timeout(i)
		Phase.ROUND_END:
			if not solo or _all_humans_ready():
				left -= dt
			if left <= 0.0:
				if sim.match_over:
					_enter_results()
				else:
					_begin_draft()
		Phase.DRAFT:
			if not solo:
				left -= dt
			if left <= 0.0:
				for i in range(sim.seat_count):
					if phase == Phase.DRAFT and not sim.seats[i].offer.is_empty():
						_draft(i, FrontBot.new(2, _rng.randi()).pick_draft(sim, i))
		Phase.RESULTS:
			if not solo or _all_humans_ready():
				left -= dt
			if left <= 0.0 and (run == null or (not run.over and run.reward.is_empty())):
				match_no += 1
				_start_match()
	if _flow_acc >= FLOW_INTERVAL:
		_flow_acc = 0.0
		_send_flow()

## This seat's duel waits for it.
func _on_turn(seat_idx: int) -> bool:
	return sim != null and not sim.round_over and not sim.seats[seat_idx].done and sim.turns[seat_idx] == seat_idx

## The phase and its seconds left; during play, each player's own duel's clock.
func _send_flow() -> void:
	var solo := is_solo_bots()
	for r: Rec in players.values():
		if r.bot:
			continue
		var t := left
		if solo and phase not in [Phase.WARMUP, Phase.MULLIGAN] or phase == Phase.CAMP:
			t = -1.0
		elif phase == Phase.PLAY and r.seat >= 0:
			t = clocks[r.seat]
		Net.send_to(r.id, [Proto.FR_FLOW, phase, t])

func _all_humans_ready() -> bool:
	for r: Rec in players.values():
		if not r.bot and not r.ready:
			return false
	return true

func _all_humans_done_in_round() -> bool:
	if sim == null:
		return false
	for sid in seat_ids:
		var r: Rec = players.get(sid)
		if r != null and not r.bot and not sim.seats[r.seat].passed:
			return false
	return true

func _check_ready_skip() -> void:
	for r: Rec in players.values():
		if not r.bot and not r.ready:
			return
	if phase == Phase.WARMUP:
		left = minf(left, 0.05)
	elif phase == Phase.ROUND_END or phase == Phase.RESULTS:
		left = 0.0

func _clear_ready() -> void:
	for r: Rec in players.values():
		r.ready = false

# --- Match & Round lifecycle -------------------------------------------------------------

func _start_match() -> void:
	_clear_ready()
	# Build seat list: all humans first, then bots up to `seats`.
	var humans: Array[Rec] = []
	for r: Rec in players.values():
		if not r.bot:
			humans.append(r)
	seats = maxi(seats, humans.size())
	seats = FrontSim.even_seats(seats)

	# Remove old bots.
	for k in players.keys().duplicate():
		if (players[k] as Rec).bot:
			players.erase(k)
	seat_ids.clear()
	brains.clear()
	_bot_timers.clear()

	for h in humans:
		h.seat = seat_ids.size()
		seat_ids.append(h.id)

	var bot_skill := FrontConfig.bot_skill()
	var used_names := {}
	for h in humans:
		used_names[h.name] = true
	var ni := 0
	var bot_names := BOT_NAMES.duplicate()
	FrontSim.shuffle_array(bot_names, _rng)
	while seat_ids.size() < seats:
		var bid := _next_bot_id
		_next_bot_id -= 1
		var bname: String = str(run.rival().name) if run != null else FrontLesson.RIVAL if lesson != null else bot_names[ni % bot_names.size()]
		ni += 1
		if used_names.has(bname):
			bname += " %d" % ni
		used_names[bname] = true
		var b := _make_rec(bid, bname, true, false)
		b.color = _assign_color(-1)
		b.seat = seat_ids.size()
		players[bid] = b
		seat_ids.append(bid)
		brains[b.seat] = run.make_bot(_rng.randi()) if run != null else lesson.make_bot(_rng.randi()) if lesson != null else FrontBot.new(bot_skill, _rng.randi())

	# Assign factions (humans get their choice; bots spread across all 4 factions).
	var factions: Array = []
	var f_counts := [0, 0, 0, 0]
	for sid in seat_ids:
		var r: Rec = players[sid]
		if not r.bot and r.deck_pref >= 0 and r.deck_pref < 4:
			factions.append(r.deck_pref)
			f_counts[r.deck_pref] += 1
		else:
			# A random one of the factions least seen at this table: against one player,
			# any of the other three.
			var free: Array = []
			for f in range(4):
				if f_counts[f] == f_counts.min():
					free.append(f)
			var best_f: int = free[_rng.randi_range(0, free.size() - 1)]
			factions.append(best_f)
			f_counts[best_f] += 1

	sim = FrontSim.new()
	if run != null:
		run.deal(sim, _rng.randi())
	elif lesson != null:
		lesson.deal(sim, _rng.randi())
	else:
		sim.setup(seats, factions, _rng.randi())
	# Bots do their smart mulligan immediately; humans get 2 instant Turn-1 rerolls inline!
	for i in range(seats):
		if brains.has(i):
			var bot: FrontBot = brains[i]
			sim.apply_mulligan(i, bot.pick_mulligan(sim.seats[i].hand))
		else:
			sim.seats[i].mulligan_done = true
	_send_setup()
	_begin_round()

## Between rounds everyone takes one card of a few. Bots choose at once.
func _begin_draft() -> void:
	_clear_ready()
	phase = Phase.DRAFT
	left = DRAFT_TIME
	sim.make_offers()
	if lesson != null:
		lesson.offer(sim)
	for i: int in brains:
		sim.pick_draft(i, (brains[i] as FrontBot).pick_draft(sim, i))
	_send_state()
	for r: Rec in players.values():
		if not r.bot and r.seat >= 0:
			Net.send_to(r.id, [Proto.FR_OFFER, sim.seats[r.seat].offer.duplicate()])
	_send_flow()

func _draft(seat_idx: int, idx: int) -> void:
	if not sim.pick_draft(seat_idx, idx):
		return
	var rec: Rec = players[seat_ids[seat_idx]]
	if not rec.bot:
		Net.send_to(rec.id, [Proto.FR_OFFER, []])
		_send_hand(rec.id, HAND_DRAW)
	if sim.all_drafted():
		_begin_round()
	else:
		_send_state()

func _begin_round() -> void:
	_clear_ready()
	var evs := sim.start_round()
	if lesson != null:
		lesson.open_round(sim)
	phase = Phase.PLAY
	clocks.clear()
	for i in range(sim.seat_count):
		clocks.append(turn_total + (INTRO_RUN if run != null and sim.round_no == 1 else INTRO))
	_bot_timers.clear()
	for i in range(sim.seat_count):
		if brains.has(i) and _on_turn(i):
			_schedule_bot(i)
	_send_all_hands(HAND_DRAW)
	_send_state()
	_send_flow()  # before the events: it closes the draft, which would cover them
	if not evs.is_empty():
		_broadcast([Proto.FR_EVENT, evs])

func _on_mulligan(from: int, mask: int) -> void:
	if not players.has(from) or sim == null:
		return
	var rec: Rec = players[from]
	if rec.seat < 0:
		return
	if phase == Phase.PLAY:
		# Inline Turn-1 single-card reroll (mask = hand index).
		if sim.reroll_card(rec.seat, mask):
			_send_hand(from, HAND_MULLIGAN)
			_send_state()
		return
	if phase != Phase.MULLIGAN:
		return
	if sim.apply_mulligan(rec.seat, mask):
		_send_hand(from, HAND_MULLIGAN)
		_send_state()
		if sim.all_mulligan_done():
			_begin_round()

func _on_play(from: int, step_id: int, card_idx: int, row: int, target_seat: int, target_uid: int) -> void:
	if phase != Phase.PLAY or not players.has(from):
		stats.rejected += 1
		return
	var rec: Rec = players[from]
	if rec.seat < 0 or step_id != sim.seats[rec.seat].step:
		stats.rejected += 1
		_send_hand(from, HAND_SYNC)
		Net.send_to(from, [Proto.FR_STATE, _state_dict()])
		return
	rec.timeouts = 0
	_apply_action(rec.seat, card_idx, row, target_seat, target_uid)

func _apply_action(seat_idx: int, card_idx: int, row: int, target_seat: int, target_uid: int) -> void:
	var res := sim.submit_action(seat_idx, card_idx, row, target_seat, target_uid)
	if not bool(res.ok):
		stats.rejected += 1
		# The player already sees the card as played: put their hand back in step.
		var rec: Rec = players.get(seat_ids[seat_idx])
		if rec != null and not rec.bot:
			_send_hand(rec.id, HAND_SYNC)
			Net.send_to(rec.id, [Proto.FR_STATE, _state_dict()])
		return
	if card_idx == -1:
		stats.passes += 1
	else:
		stats.plays += 1
	_after_resolution(seat_idx, res.events)

## The longest either player of this duel takes to see these events acted out.
func _watch_time(seat_idx: int, evs: Array) -> float:
	var longest := 0.0
	for s: int in [seat_idx, sim.foes[seat_idx]]:
		if not (players[seat_ids[s]] as Rec).bot:
			longest = maxf(longest, float(FrontBeats.plan(evs, s, sim.foes[s]).total))
	return longest

## Events go out first: clients act them out on the old board, then take the new one.
func _after_resolution(seat_idx: int, evs: Array) -> void:
	# Watching the turn play out must not eat into the next player's clock.
	var watch := _watch_time(seat_idx, evs)
	var foe := sim.foes[seat_idx]
	_broadcast([Proto.FR_EVENT, evs])
	for s: int in [seat_idx, foe]:
		clocks[s] = turn_total + watch
		_send_hand(seat_ids[s], HAND_PLAY)
	_send_state()
	if sim.round_over:
		stats.rounds += 1
		phase = Phase.ROUND_END
		left = ROUND_END_TIME + watch
		_bot_timers.clear()
		_broadcast([Proto.FR_RESULTS, _results_rows(), sim.match_over])
	else:
		for s: int in [seat_idx, foe]:
			_bot_timers.erase(s)
			if brains.has(s) and _on_turn(s):
				_schedule_bot(s)
	_send_flow()

## Out of time: the first miss plays a card for the player (passing would cost the whole
## round); a second miss in a row means nobody is there, so the seat passes.
func _on_turn_timeout(seat_idx: int) -> void:
	var rec: Rec = players[seat_ids[seat_idx]]
	rec.timeouts += 1
	var act := {"card_idx": -1, "row": 0, "target_seat": -1, "target_uid": -1}
	if rec.timeouts < 2 or rec.bot:
		act = FrontBot.new(1, _rng.randi()).choose_action(sim, seat_idx)
	_apply_action(seat_idx, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))

func _enter_results() -> void:
	phase = Phase.RESULTS
	left = RESULTS_TIME
	var order := sim.standings()
	if not order.is_empty():
		var win_sid := seat_ids[order[0]]
		if players.has(win_sid):
			(players[win_sid] as Rec).wins += 1
	# Update solo quick play SkillLadder & local records.
	var local_rec: Rec = players.get(Net.local_id)
	if local_rec != null and local_rec.seat >= 0:
		var won := not order.is_empty() and order[0] == local_rec.seat
		if lesson != null:
			FrontConfig.lesson_done = FrontConfig.lesson_done or won  # no match for the records
		else:
			FrontConfig.rounds_won += sim.seats[local_rec.seat].crowns
			FrontConfig.matches_won += int(won)
		if run != null:
			run.report(won, _rng)
			FrontConfig.conquests_won += int(run.is_won())
		FrontConfig.save()
		if FrontConfig.quick and not Party.active():
			SkillLadder.report(FrontConfig.LADDER_ID, won)
	_broadcast([Proto.FR_RESULTS, _results_rows(), true])
	_broadcast([Proto.FR_FLOW, phase, left])

# --- Bot scheduling ----------------------------------------------------------------------

func _step_bot_mulligans(dt: float) -> void:
	for s_idx in _bot_timers.keys().duplicate():
		_bot_timers[s_idx] = float(_bot_timers[s_idx]) - dt
		if float(_bot_timers[s_idx]) <= 0.0:
			_bot_timers.erase(s_idx)
			var bot: FrontBot = brains.get(s_idx)
			if bot != null and not sim.seats[s_idx].mulligan_done:
				sim.apply_mulligan(s_idx, bot.pick_mulligan(sim.seats[s_idx].hand))
				_send_state()

func _schedule_bot(s_idx: int) -> void:
	# The clock starts above `turn_total` by the time the last turn takes to watch.
	_bot_timers[s_idx] = maxf(0.0, clocks[s_idx] - turn_total) + _rng.randf_range(0.7, 1.3)

func _step_bot_plays(dt: float) -> void:
	for s_idx in _bot_timers.keys().duplicate():
		if phase != Phase.PLAY:
			return
		_bot_timers[s_idx] = float(_bot_timers[s_idx]) - dt
		if float(_bot_timers[s_idx]) <= 0.0:
			_bot_timers.erase(s_idx)
			var bot: FrontBot = brains.get(s_idx)
			if bot != null and _on_turn(s_idx):
				var act := bot.choose_action(sim, s_idx)
				_apply_action(s_idx, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))

# --- Wire payloads -----------------------------------------------------------------------

func _setup_dict() -> Dictionary:
	var roster: Array = []
	for sid in seat_ids:
		var r: Rec = players[sid]
		roster.append({
			"id": r.id, "name": r.name, "color": r.color, "bot": r.bot,
			"seat": r.seat, "wins": r.wins,
			"faction": sim.seats[r.seat].faction if sim != null and r.seat < sim.seat_count else maxi(0, r.deck_pref),
		})
	if roster.is_empty():
		for r: Rec in players.values():
			roster.append({
				"id": r.id, "name": r.name, "color": r.color, "bot": r.bot,
				"seat": r.seat, "wins": r.wins, "faction": maxi(0, r.deck_pref),
			})
	return {
		"seats": seats, "roster": roster,
		"match": match_no, "turn_total": turn_total, "max_rounds": FrontSim.MAX_ROUNDS,
	}

func _state_dict() -> Dictionary:
	if sim == null:
		return {}
	var st := sim.public_state()
	var solo := is_solo_bots()
	st["no_timer"] = solo
	for sd: Dictionary in st.seats:
		sd["clock"] = -1.0 if solo or int(sd.seat) >= clocks.size() else clocks[int(sd.seat)]
	st["turn_total"] = turn_total
	return st

func _results_rows() -> Array:
	if sim == null:
		return []
	var rows: Array = []
	var order := sim.standings()
	for place in range(order.size()):
		var s_idx := order[place]
		var sid := seat_ids[s_idx]
		var r: Rec = players[sid]
		var s := sim.seats[s_idx]
		rows.append({
			"place": place + 1, "seat": s_idx, "id": r.id, "name": r.name,
			"color": r.color, "bot": r.bot, "faction": s.faction,
			"crowns": s.crowns, "margin": s.margin,
			"round_powers": s.round_powers.duplicate(), "wins": r.wins,
		})
	return rows

func _send_setup() -> void:
	_broadcast([Proto.FR_SETUP, _setup_dict()])

func _send_state() -> void:
	if sim != null:
		_broadcast([Proto.FR_STATE, _state_dict()])

func _send_all_hands(why: int) -> void:
	if sim == null:
		return
	for sid in seat_ids:
		var r: Rec = players[sid]
		if not r.bot:
			_send_hand(sid, why)

func _send_hand(peer_id: int, why: int) -> void:
	if sim == null or not players.has(peer_id):
		return
	var r: Rec = players[peer_id]
	if r.seat < 0 or r.seat >= sim.seat_count:
		return
	var s := sim.seats[r.seat]
	Net.send_to(peer_id, [Proto.FR_HAND, s.hand.duplicate(), s.deck.size(), s.discard.duplicate(), why])

func _broadcast(msg: Array) -> void:
	if Net.active():
		Net.broadcast(msg)
