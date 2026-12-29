class_name FrontWarServer
extends FrontServer
## Host of a co-op Conquest (FrontWar, FrontWarband): one to four heroes, people or bots,
## at one shared board.
## Phases: CAMP (gather, choose decks) -> PLAY <-> ROUND_END, DRAFT -> RESULTS -> SPOILS
## (everyone takes a reward) -> ROAD (vote) -> SHRINE (vote) or SPOILS again -> PLAY ...
## All heroes act during the same turn, so there is one clock for the whole warband.

## What FR_ASK asks for; [a, b] in brackets.
enum Ask { GRADE, ALLIES, PICK, VOTE, CRY, GIVE, PING, NEW, PLAN }

const PICK_TIME := 30.0
const VOTE_TIME := 25.0
const TURN_MUL := 2.0         # there is more to talk about than in a duel
const PING_GAP := 0.35
const PLAN_GAP := 0.05
const NOWHERE := -9           # a plan without a target yet
const BOT_SHOWS := 0.8        # seconds a bot's card is shown before it plays it
const CATCH_UP := 0.15        # seconds of play still on screens when the next move may come

var war: FrontWar
var hero_of := {}             # peer or bot id -> index in war.heroes
var votes := {}               # peer id -> choice
var stories := 0              # battles seen by this table, for `match_no`
var _screen := 0.0            # seconds of events the slowest screen still has to act out
var _enemy_in := 0.0
var _boss_id := 0
var _turn_seen := [-1, -1, false]
var _full_turns := 0          # turns that began with the Warcry ready and unused
var _sent := {}               # peer id -> the hand last sent
var _pinged := {}
var _planned := {}            # peer id -> when it last told its plan
var _shown := {}              # peer id -> the hands of all heroes last sent
var _intents := {}            # bot seat -> {act, step}: what it has shown it will play
var _t := 0.0

func _init(p_table: Node = null) -> void:
	super(p_table)
	run = null
	if FrontConfig.war == null or FrontConfig.war.over:
		FrontConfig.war = FrontWar.create(FrontConfig.grade)
	war = FrontConfig.war
	turn_total = FrontConfig.turn_seconds() * TURN_MUL
	phase = Phase.CAMP
	seats = FrontWar.MAX_HEROES
	left = -1.0
	_set_allies(FrontConfig.allies)

func band() -> FrontWarband:
	return sim as FrontWarband

func in_battle() -> bool:
	return phase in [Phase.PLAY, Phase.ROUND_END, Phase.DRAFT, Phase.RESULTS]

# --- Who is here ------------------------------------------------------------------------------

func humans() -> Array[Rec]:
	var out: Array[Rec] = []
	for r: Rec in players.values():
		if not r.bot:
			out.append(r)
	return out

func ally_bots() -> Array[Rec]:
	var out: Array[Rec] = []
	for r: Rec in players.values():
		if r.bot and r.id != _boss_id:
			out.append(r)
	return out

func warband_size() -> int:
	return humans().size() + ally_bots().size()

func _set_allies(n: int) -> void:
	n = clampi(n, 0, FrontWar.MAX_HEROES - maxi(1, humans().size()))
	var bots_now := ally_bots()
	while bots_now.size() > n:
		var r: Rec = bots_now.pop_back()
		players.erase(r.id)
		hero_of.erase(r.id)
	while bots_now.size() < n:
		var used := players.values().map(func(r: Rec) -> String: return r.name)
		var names := FrontWar.ALLY_NAMES.filter(func(s: String) -> bool: return not used.has(s))
		var b := _make_rec(_next_bot_id, str(names[0]), true, false)
		_next_bot_id -= 1
		b.color = _assign_color(-1)
		# Bots bring what the warband lacks.
		var seen := players.values().map(func(r: Rec) -> int: return r.deck_pref)
		var free: Array = range(4).filter(func(f: int) -> bool: return not seen.has(f) and f != FrontConfig.deck)
		b.deck_pref = free[0] if not free.is_empty() else _rng.randi_range(0, 3)
		players[b.id] = b
		bots_now.append(b)

## Gives this player a hero of the war. Before the first battle nobody has one yet.
func _enlist(r: Rec) -> void:
	if not war.begun or hero_of.has(r.id):
		return
	var pref := r.deck_pref if r.deck_pref >= 0 else _rng.randi_range(0, 3)
	hero_of[r.id] = war.enlist(r.name, pref, r.bot, hero_of.values(), _rng)

func faction_of(r: Rec) -> int:
	if hero_of.has(r.id):
		return (war.heroes[hero_of[r.id]].run as FrontRun).faction
	return maxi(0, r.deck_pref)

func add_local(id: int, player_name: String) -> void:
	super.add_local(id, player_name)
	_set_allies(ally_bots().size())
	_enlist(players[id])
	_send_war()

func _on_hello(from: int, proto_ver: int, pname: String) -> void:
	if proto_ver != Proto.PROTOCOL:
		Net.refuse(from, "Version mismatch (host %d)" % Proto.PROTOCOL)
		return
	if players.has(from):
		_send_welcome(from)
		return
	var hero_name := Settings.clean_name(pname)
	# Back after a lost connection: the bot that stood in hands everything over.
	var stand_in: Rec = null
	for r in ally_bots():
		if hero_of.has(r.id) and str(war.heroes[hero_of[r.id]].name) == hero_name:
			stand_in = r
	if stand_in == null and (in_battle() or warband_size() >= FrontWar.MAX_HEROES):
		var free := ally_bots()
		if not free.is_empty():
			stand_in = free[0]
		else:
			Net.refuse(from, "The warband is full" if warband_size() >= FrontWar.MAX_HEROES else "The warband is in battle. Join when it is over")
			return
	if stand_in != null and not in_battle() and _waiting_hero(hero_name):
		# Their own hero is still here, looked after by nobody: that bot just makes room.
		players.erase(stand_in.id)
		hero_of.erase(stand_in.id)
		stand_in = null
	Net.accept(from)
	var rec := _make_rec(from, hero_name, false, false)
	rec.deck_pref = _rng.randi_range(0, 3)
	if stand_in != null:
		rec.color = stand_in.color
		rec.deck_pref = stand_in.deck_pref
		rec.seat = stand_in.seat
		players.erase(stand_in.id)
		if hero_of.has(stand_in.id):
			hero_of[from] = hero_of[stand_in.id]
			war.heroes[hero_of[from]].name = hero_name
			war.heroes[hero_of[from]].bot = false
			hero_of.erase(stand_in.id)
		if rec.seat >= 0 and rec.seat < seat_ids.size():
			seat_ids[rec.seat] = from
			brains.erase(rec.seat)
			_bot_timers.erase(rec.seat)
	else:
		rec.color = _assign_color(-1)
	players[from] = rec
	_enlist(rec)
	_send_welcome(from)
	_send_setup()
	_send_war()

func _waiting_hero(hero_name: String) -> bool:
	for i in range(war.heroes.size()):
		if str(war.heroes[i].name) == hero_name and not hero_of.values().has(i):
			return true
	return false

func peer_gone(id: int) -> void:
	if not players.has(id):
		return
	var rec: Rec = players[id]
	votes.erase(id)
	_sent.erase(id)
	_shown.erase(id)
	if in_battle() and rec.seat >= 0:
		rec.bot = true
		rec.local = false
		rec.name = "%s (Bot)" % rec.name
		brains[rec.seat] = FrontWarBot.new(2, _rng.randi())
		if phase == Phase.PLAY and _on_turn(rec.seat):
			_bot_timers[rec.seat] = 1.0
		if phase == Phase.DRAFT and not sim.seats[rec.seat].offer.is_empty():
			_draft(rec.seat, (brains[rec.seat] as FrontBot).pick_draft(sim, rec.seat))
	else:
		players.erase(id)
		hero_of.erase(id)
	_send_setup()
	_send_war()
	# It may have been the one everybody was waiting for.
	_check_ready_skip()
	_check_choices()

func handle(from: int, msg: Array) -> void:
	if int(msg[0]) == Proto.FR_ASK:
		if players.has(from) and not (players[from] as Rec).bot:
			_ask(from, int(msg[1]), int(msg[2]), int(msg[3]))
		return
	super.handle(from, msg)
	if int(msg[0]) == Proto.FR_DECK and players.has(from) and phase == Phase.CAMP and not war.begun:
		var rec: Rec = players[from]
		if rec.deck_pref < 0:
			rec.deck_pref = _rng.randi_range(0, 3)
		_send_war()
	elif int(msg[0]) in [Proto.FR_READY, Proto.FR_LOOK]:
		_send_war()

func _ask(from: int, what: int, a: int, b: int) -> void:
	var rec: Rec = players[from]
	var boss := from == Net.local_id
	match what:
		Ask.GRADE:
			if boss and phase == Phase.CAMP and not war.begun:
				FrontConfig.grade = clampi(a, 0, 2)
				war.set_grade(FrontConfig.grade)
		Ask.ALLIES:
			if boss and phase == Phase.CAMP:
				_set_allies(a)
				FrontConfig.allies = ally_bots().size()
				for r in ally_bots():
					_enlist(r)
				_send_setup()
		Ask.NEW:
			if boss and phase == Phase.CAMP and war.begun:
				_new_war()
		Ask.PICK:
			if phase == Phase.SPOILS:
				_pick(from, a)
		Ask.VOTE:
			if phase in [Phase.ROAD, Phase.SHRINE] and a >= 0 and a < _ballot().size():
				votes[from] = a
				_send_war()
				_check_choices()
			return
		Ask.CRY:
			if phase == Phase.PLAY and rec.seat >= 0:
				_after_team(rec.seat, band().warcry(rec.seat))
			return
		Ask.GIVE:
			if phase == Phase.PLAY and rec.seat >= 0:
				_after_team(rec.seat, band().give(rec.seat, a, b))
			return
		Ask.PING:
			# a: the unit, or -1 - (side * 2 + row) for a whole row.
			if phase == Phase.PLAY and rec.seat >= 0 and _t - float(_pinged.get(from, -9.0)) > PING_GAP:
				_pinged[from] = _t
				var side := 0 if a >= 0 else clampi(-1 - a, 0, 3) / 2
				if a >= 0 and sim._find_unit(0, a) == null:
					side = 1
				_broadcast([Proto.FR_PING, rec.seat, sim.seat_count - 1 if side == 1 else 0, maxi(a, -1), 0 if a >= 0 else clampi(-1 - a, 0, 3) % 2])
			return
		Ask.PLAN:
			# a: a card in hand or -1, b: a unit, a row as for PING, or NOWHERE.
			if phase == Phase.PLAY and rec.seat >= 0 and _t - float(_planned.get(from, -9.0)) > PLAN_GAP:
				_planned[from] = _t
				_tell_plan(rec.seat, a, b)
			return
	_send_war()

## Shows the others which card this hero is about to play, and at what.
func _tell_plan(seat_idx: int, card_idx: int, where: int) -> void:
	var hand := sim.seats[seat_idx].hand
	var card: int = hand[card_idx] if card_idx >= 0 and card_idx < hand.size() else -1
	var side := 0
	var row := -1
	if where >= 0:
		row = 0
		side = 0 if sim._find_unit(0, where) != null else 1
	elif where > NOWHERE:
		row = clampi(-1 - where, 0, 3) % 2
		side = clampi(-1 - where, 0, 3) / 2
	_broadcast([Proto.FR_PLAN, seat_idx, card, sim.seat_count - 1 if side == 1 else 0, maxi(where, -1), row])

## Friends hold their cards open to each other.
func _send_state() -> void:
	super._send_state()
	if sim == null:
		return
	var all: Array = []
	for i in range(band().heroes):
		all.append(sim.seats[i].hand.duplicate())
	for r in humans():
		if r.seat >= 0 and _shown.get(r.id) != all:
			_shown[r.id] = all
			Net.send_to(r.id, [Proto.FR_BAND, all])

# --- The tick ----------------------------------------------------------------------------------

func step(delta: float) -> void:
	var dt := delta * FrontConfig.speed
	_flow_acc += dt
	_t += dt
	_screen = maxf(0.0, _screen - dt)
	var solo := is_solo_bots()
	match phase:
		Phase.PLAY:
			_step_play(dt * (2.5 if _all_humans_done_in_round() else 1.0), solo)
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
						_draft(i, FrontWarBot.new(2, _rng.randi()).pick_draft(sim, i))
		Phase.RESULTS:
			if not solo or _all_humans_ready():
				left -= dt
			if left <= 0.0:
				_onward()
		Phase.SPOILS, Phase.ROAD, Phase.SHRINE:
			if not solo:
				left -= dt
			if left <= 0.0:
				_time_is_up()
	if _flow_acc >= FLOW_INTERVAL:
		_flow_acc = 0.0
		_send_flow()

func _step_play(dt: float, solo: bool) -> void:
	var b := band()
	if b.enemy_turn:
		_enemy_in -= dt
		if _enemy_in <= 0.0 and _screen <= CATCH_UP:
			var seat := b.warlord()
			var act := (brains[seat] as FrontBot).choose_action(sim, seat)
			_apply_action(seat, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
		return
	for s_idx: int in _bot_timers.keys():
		_bot_timers[s_idx] = float(_bot_timers[s_idx]) - dt
		if float(_bot_timers[s_idx]) < BOT_SHOWS and not _intents.has(s_idx) and brains.has(s_idx) and _on_turn(s_idx):
			_intend(s_idx)
		if float(_bot_timers[s_idx]) > 0.0 or _screen > 0.5:
			continue
		_bot_timers.erase(s_idx)
		if not brains.has(s_idx) or not _on_turn(s_idx):
			continue
		if _bot_cry():
			_bot_timers[s_idx] = 0.6
			return
		if not _intents.has(s_idx) or int(_intents[s_idx].step) != sim.step_no:
			_intend(s_idx)  # the table has changed since: think again
		var act: Dictionary = _intents[s_idx].act
		_intents.erase(s_idx)
		_apply_action(s_idx, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
		return
	if solo:
		return
	for i in range(clocks.size()):
		clocks[i] -= dt
	for i in range(b.heroes):
		if phase == Phase.PLAY and not b.enemy_turn and _on_turn(i) and clocks[i] <= 0.0:
			_on_turn_timeout(i)

func _intend(s_idx: int) -> void:
	var act := (brains[s_idx] as FrontBot).choose_action(sim, s_idx)
	_intents[s_idx] = {"act": act, "step": sim.step_no}
	var uid := int(act.target_uid)
	_tell_plan(s_idx, int(act.card_idx), uid if uid >= 0 else NOWHERE)

## Bots leave the Warcry to people for a turn before they call it themselves.
func _bot_cry() -> bool:
	var patience := 0 if humans().all(func(r: Rec) -> bool: return sim.seats[r.seat].passed) else 1
	if _full_turns <= patience:
		return false
	var who := FrontWarBot.pick_cry(band(), brains.keys().filter(func(i: int) -> bool: return band().is_hero(i)))
	if who < 0:
		return false
	_after_team(who, band().warcry(who))
	return true

func _on_turn_timeout(seat_idx: int) -> void:
	var rec: Rec = players[seat_ids[seat_idx]]
	rec.timeouts += 1
	var act := {"card_idx": -1, "row": 0, "target_seat": -1, "target_uid": -1}
	if rec.timeouts < 2:
		act = FrontWarBot.new(1, _rng.randi()).choose_action(sim, seat_idx)
	_apply_action(seat_idx, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))

# --- A battle -----------------------------------------------------------------------------------

func _start_match() -> void:
	_clear_ready()
	votes.clear()
	war.begun = true
	players.erase(_boss_id)
	seat_ids.clear()
	brains.clear()
	_bot_timers.clear()
	_sent.clear()
	var who: Array = []
	for r: Rec in humans() + ally_bots():
		_enlist(r)
		r.seat = seat_ids.size()
		r.timeouts = 0
		seat_ids.append(r.id)
		who.append(hero_of[r.id])
		if r.bot:
			brains[r.seat] = FrontWarBot.new(2, _rng.randi())
	var boss := _make_rec(_next_bot_id, FrontRun.full_name(war.rival()), true, false)
	_boss_id = boss.id
	_next_bot_id -= 1
	boss.color = 0
	boss.seat = seat_ids.size()
	boss.deck_pref = int(war.rival().faction)
	players[boss.id] = boss
	seat_ids.append(boss.id)
	brains[boss.seat] = war.make_bot(_rng.randi())
	seats = seat_ids.size()
	sim = FrontWarband.new()
	war.deal(band(), who, _rng.randi())
	for i in range(band().heroes):
		if brains.has(i):
			sim.apply_mulligan(i, (brains[i] as FrontBot).pick_mulligan(sim.seats[i].hand))
		else:
			sim.seats[i].mulligan_done = true
	FrontConfig.save()
	_send_setup()
	_send_war()
	_begin_round()

func _begin_round() -> void:
	_clear_ready()
	var evs := sim.start_round()
	phase = Phase.PLAY
	clocks.clear()
	for i in range(sim.seat_count):
		clocks.append(0.0)
	_turn_seen = [-1, -1, false]
	_full_turns = 0
	_intents.clear()
	_shown.clear()
	_screen = INTRO_RUN if sim.round_no == 1 else INTRO
	_sent.clear()
	_schedule()
	_send_hands(HAND_DRAW)
	_send_state()
	_send_flow()
	if not evs.is_empty():
		_broadcast([Proto.FR_EVENT, evs])

## Sets clocks and bot timers when a new turn has begun.
func _schedule() -> void:
	var b := band()
	var now := [b.round_no, b.war_turn, b.enemy_turn]
	if b.enemy_turn:
		_enemy_in = _rng.randf_range(0.35, 0.7) + (0.4 if now != _turn_seen else 0.0)
	elif now != _turn_seen:
		_full_turns = _full_turns + 1 if b.charge >= b.cry_cost() else 0
		for i in range(clocks.size()):
			clocks[i] = turn_total + _screen
		var wait := _screen
		for i: int in brains:
			if b.is_hero(i) and _on_turn(i):
				wait += _rng.randf_range(0.7, 1.5)
				_bot_timers[i] = wait
	for i: int in brains:
		if b.is_hero(i) and _on_turn(i) and not _bot_timers.has(i):
			_bot_timers[i] = _rng.randf_range(0.6, 1.0)  # plays again
	_turn_seen = now

func _after_resolution(seat_idx: int, evs: Array) -> void:
	_screen += _watch_time(seat_idx, evs)
	if band().is_hero(seat_idx):
		_intents.erase(seat_idx)
		_tell_plan(seat_idx, -1, NOWHERE)
	_broadcast([Proto.FR_EVENT, evs])
	_send_hands(HAND_PLAY)
	if sim.round_over:
		stats.rounds += 1
		phase = Phase.ROUND_END
		left = ROUND_END_TIME + _screen
		_bot_timers.clear()
		_send_state()
		_broadcast([Proto.FR_RESULTS, _results_rows(), sim.match_over])
	else:
		_schedule()
		_send_state()
	_send_flow()

func _after_team(seat_idx: int, res: Dictionary) -> void:
	if bool(res.ok):
		_after_resolution(seat_idx, res.events)
	else:
		stats.rejected += 1
		_sent.erase(seat_ids[seat_idx])
		_send_hands(HAND_SYNC)

func _watch_time(_seat_idx: int, evs: Array) -> float:
	var longest := 0.0
	var b := band()
	for i in range(b.heroes):
		if not (players[seat_ids[i]] as Rec).bot:
			longest = maxf(longest, float(FrontBeats.plan(FrontBeats.for_hero(evs, i, b.heroes), i, b.warlord()).total))
	return longest

## Only hands that changed: another hero's move must not disturb the card I just let go of.
func _send_hands(why: int) -> void:
	for r in humans():
		if r.seat < 0:
			continue
		var s := sim.seats[r.seat]
		var now := [s.hand.duplicate(), s.deck_insts.size(), s.discard_insts.size()]
		if _sent.get(r.id) != now:
			_sent[r.id] = now
			_send_hand(r.id, why)

func _draft(seat_idx: int, idx: int) -> void:
	_sent.erase(seat_ids[seat_idx])
	super._draft(seat_idx, idx)

func _enter_results() -> void:
	phase = Phase.RESULTS
	left = RESULTS_TIME
	match_no += 1
	var won := band().heroes_won()
	var who: Array = []
	for i in range(band().heroes):
		who.append(hero_of[seat_ids[i]])
	war.record(who, band())
	war.report(won, _rng)
	if won and not war.over:
		war.make_rewards(_fielded(), _rng)
	if war.is_won():
		FrontConfig.wars_won += 1
		FrontConfig.war_best = maxi(FrontConfig.war_best, war.grade)
	FrontConfig.save()
	_clear_ready()
	_broadcast([Proto.FR_RESULTS, _results_rows(), true])
	_send_war()
	_send_flow()

func _fielded() -> Array:
	return (humans() + ally_bots()).filter(func(r: Rec) -> bool: return hero_of.has(r.id)).map(func(r: Rec) -> int: return hero_of[r.id])

func _results_rows() -> Array:
	var rows := super._results_rows()
	for r: Dictionary in rows:
		if band().is_hero(int(r.seat)):
			r["deeds"] = band().deeds[int(r.seat)].duplicate()
	return rows

# --- Between battles -----------------------------------------------------------------------------

## The next thing the war needs: a new war, rewards, a vote, or a battle.
func _onward() -> void:
	_clear_ready()
	votes.clear()
	if war.over:
		_new_war()
		return
	war.begun = true
	for r: Rec in humans() + ally_bots():
		_enlist(r)
	for r in ally_bots():
		var mine := _run_of(r)
		if not mine.reward.is_empty():
			mine.take(FrontWar.best_reward(mine))
	if humans().any(func(r: Rec) -> bool: return not _run_of(r).reward.is_empty()):
		_enter(Phase.SPOILS, PICK_TIME)
	elif not war.shrine.is_empty():
		_enter(Phase.SHRINE, VOTE_TIME)
	elif not war.roads.is_empty():
		_enter(Phase.ROAD, VOTE_TIME)
	else:
		_start_match()

func _enter(p: int, time: float) -> void:
	phase = p as Phase
	left = time
	_clear_table()
	FrontConfig.save()
	_send_setup()
	_send_war()
	_send_flow()

## The battle is over: nobody sits anywhere until the next one.
func _clear_table() -> void:
	players.erase(_boss_id)
	_boss_id = 0
	seat_ids.clear()
	brains.clear()
	sim = null
	for r: Rec in players.values():
		r.seat = -1

func _new_war() -> void:
	FrontConfig.war = FrontWar.create(FrontConfig.grade)
	war = FrontConfig.war
	hero_of.clear()
	_enter(Phase.CAMP, -1.0)

func _run_of(r: Rec) -> FrontRun:
	return war.heroes[hero_of[r.id]].run

func _pick(from: int, idx: int) -> void:
	var r := _run_of(players[from]) if hero_of.has(from) else null
	if r == null or idx < 0 or idx >= r.reward.size():
		return
	r.take(idx)
	FrontConfig.save()
	_send_war()  # shows this reward as taken, before the next one
	_check_choices()

func _ballot() -> Array:
	return war.roads if phase == Phase.ROAD else war.shrine

func _check_choices() -> void:
	if humans().is_empty():
		return
	if phase == Phase.SPOILS and humans().all(func(r: Rec) -> bool: return _run_of(r).reward.is_empty()):
		_onward()
	elif phase in [Phase.ROAD, Phase.SHRINE] and humans().all(func(r: Rec) -> bool: return votes.has(r.id)):
		_count_votes()

func _time_is_up() -> void:
	if phase == Phase.SPOILS:
		for r in humans():
			var mine := _run_of(r)
			if not mine.reward.is_empty():
				mine.take(FrontWar.best_reward(mine))
		_onward()
	else:
		_count_votes()

## Most votes win; chance decides a tie.
func _count_votes() -> void:
	var list := _ballot()
	var tally: Array = list.map(func(_x: int) -> int: return 0)
	for v: int in votes.values():
		tally[v] += 1
	var best: Array = range(list.size()).filter(func(i: int) -> bool: return tally[i] == tally.max())
	var pick: int = list[best[_rng.randi_range(0, best.size() - 1)]]
	if phase == Phase.ROAD:
		war.take_road(pick, _fielded(), _rng)
	else:
		war.take_relic(pick)
	_onward()

func _check_ready_skip() -> void:
	if phase == Phase.CAMP:
		if not humans().is_empty() and _all_humans_ready():
			_onward()
		return
	super._check_ready_skip()

# --- On the wire -----------------------------------------------------------------------------------

func _setup_dict() -> Dictionary:
	var d := super._setup_dict()
	d["war"] = true
	for row: Dictionary in d.roster:
		if int(row.id) == _boss_id:
			row.faction = int(war.rival().faction) if sim == null else sim.seats[sim.seat_count - 1].faction
	return d

func _send_welcome(to: int) -> void:
	super._send_welcome(to)
	_send_war()

func _send_war() -> void:
	if not Net.active():
		return
	var who: Array = []
	for r: Rec in humans() + ally_bots():
		var h := {"id": r.id, "name": r.name, "bot": r.bot, "color": r.color, "faction": faction_of(r), "ready": r.ready,
			"cards": 16, "won": [], "busy": false, "deeds": {}}
		if hero_of.has(r.id):
			var mine := _run_of(r)
			h.cards = mine.deck.size()
			h.won = mine.won.duplicate()
			h.deeds = (war.heroes[hero_of[r.id]].deeds as Dictionary).duplicate()
			h.busy = not mine.reward.is_empty()
		who.append(h)
	var n := clampi(who.size(), 1, FrontWar.MAX_HEROES)
	var at := mini(war.at, FrontRun.RIVALS.size() - 1)
	var foe := FrontWar.foe(at, n, war.grade, war.warpath)
	var all := {"phase": phase, "host": Net.local_id, "grade": war.grade, "at": war.at, "lives": war.lives, "max_lives": war.max_lives(),
		"relics": war.relics.duplicate(), "warpath": war.warpath, "supplies": war.supplies, "begun": war.begun, "over": war.over,
		"won": war.is_won(), "roads": war.roads.duplicate(), "shrine": war.shrine.duplicate(), "path": war.path.duplicate(),
		"battles": war.battles, "oath": war.oath, "oaths": war.oaths, "morale": war.morale, "votes": votes.duplicate(), "who": who, "allies": ally_bots().size(),
		"foe": {"plays": foe.plays, "edge": foe.edge, "hand": foe.hand, "power": foe.power, "last": foe.last, "need": foe.need}}
	for r in humans():
		var mine := all.duplicate()
		mine["reward"] = []
		mine["badges"] = []
		mine["deck"] = []
		if hero_of.has(r.id):
			var rr := _run_of(r)
			mine.reward = rr.reward.duplicate()
			mine.badges = rr.reward.map(rr.badge)
			mine.deck = rr.deck.duplicate()
		Net.send_to(r.id, [Proto.FR_WAR, mine])
