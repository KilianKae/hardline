class_name FrontWarServer
extends FrontServer
## Host of the campaign (FrontWar, FrontWarband): one to four heroes, people or bots, at one
## shared board.
## Phases: CAMP (gather, choose decks) -> ROAD (vote on the map) -> what waits there: a battle
## (PLAY <-> ROUND_END, DRAFT -> RESULTS -> SPOILS, everyone takes a reward -> SHRINE, vote),
## SPOILS (forge), SHRINE, REST, MARKET or EVENT -> ROAD ... FrontWar.todo() says which.
## All heroes act during the same turn, so there is one clock for the whole warband.

## What FR_ASK asks for; [a, b] in brackets. Append only.
##   PICK, SKIP: the reward [index]. VOTE [index into roads, shrine or the event's options].
##   REST [FrontWar.Camp]. BUY [index into my stall]. DROP [index into my deck].
##   LEAVE: done at the merchant, or no card goes home from the camp after all.
enum Ask { GRADE, ALLIES, PICK, VOTE, CRY, GIVE, PING, NEW, PLAN, SKIP, REST, BUY, DROP, LEAVE }

const PICK_TIME := 30.0
const VOTE_TIME := 25.0
const ROAD_TIME := 40.0       # a map to read, not three cards
const EVENT_TIME := 40.0
const REST_TIME := 30.0
const PART_TIME := 30.0       # choosing the card that goes home
const MARKET_TIME := 60.0
const SETTLE := 0.9           # the last vote is seen before it counts; until then minds may change
const TURN_MUL := 2.0         # there is more to talk about than in a duel
const PING_GAP := 0.35
const PLAN_GAP := 0.05
const NOWHERE := -9           # a plan without a target yet
const BOT_SHOWS := 0.8        # seconds a bot's card is shown before it plays it
const CATCH_UP := 0.15        # seconds of play still on screens when the next move may come

var war: FrontWar
var hero_of := {}             # peer or bot id -> index in war.heroes
var _lent := {}              # player -> true: leads another's hero until this battle is over
var _decided := false        # the battle on the table is written into the war
var votes := {}               # peer id -> choice
var camps := {}               # peer id -> FrontWar.Camp, at the campfire
var gone := {}                # peer id -> true: done at the merchant, or with sending cards home
var news := ""                # what the last stop did that nobody chose, to be told
var _settle := 0.0            # seconds until the votes count, once everyone has voted
var _walking := false         # the way over the map is still to be watched
var _fight := {}              # the foe of the battle on the table, for FR_WAR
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
		FrontConfig.new_war()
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
		# A bot's hero from before goes on under its name; a new one brings what the warband lacks.
		var old: Array = war.heroes.filter(func(h: Dictionary) -> bool: return bool(h.bot) and not used.has(str(h.name)))
		var seen := players.values().map(func(r: Rec) -> int: return r.deck_pref)
		var free: Array = range(4).filter(func(f: int) -> bool: return not seen.has(f) and f != FrontConfig.deck)
		var pref: int = (old[0].run as FrontRun).faction if not old.is_empty() else (free[0] if not free.is_empty() else _rng.randi_range(0, 3))
		var names: Array = FrontWar.ALLY_NAMES[pref].filter(func(s: String) -> bool: return not used.has(s))
		var b := _make_rec(_next_bot_id, str(old[0].name) if not old.is_empty() else str(names[0]) if not names.is_empty() else "Ally %d" % used.size(), true, false)
		_next_bot_id -= 1
		b.color = _assign_color(-1)
		b.deck_pref = pref
		players[b.id] = b
		bots_now.append(b)

## Gives this player a hero of the war. Before the first battle nobody has one yet.
func _enlist(r: Rec) -> void:
	if not war.begun or hero_of.has(r.id):
		return
	var pref := r.deck_pref if r.deck_pref >= 0 else _rng.randi_range(0, 3)
	hero_of[r.id] = war.enlist(r.name, pref, r.bot, hero_of.values(), _rng, r.id == Net.local_id)

func faction_of(r: Rec) -> int:
	if hero_of.has(r.id):
		return (war.heroes[hero_of[r.id]].run as FrontRun).faction
	return maxi(0, r.deck_pref)

func add_local(id: int, player_name: String) -> void:
	super.add_local(id, player_name)
	_set_allies(ally_bots().size())
	_enlist(players[id])
	for r in ally_bots():
		_enlist(r)  # the camp shows their decks and gold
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
			# A bot with a hero of its own, before one that keeps a friend's place.
			var own: Array = free.filter(_own_hero)
			stand_in = own[0] if not own.is_empty() else free[0]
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
			var hero: Dictionary = war.heroes[hero_of[from]]
			if str(hero.name) != hero_name and (not _own_hero(stand_in) or war.heroes.any(func(h: Dictionary) -> bool: return str(h.name) == hero_name)):
				_lent[from] = true  # only until this battle is over
			else:
				hero.name = hero_name
				hero.bot = false
			hero_of.erase(stand_in.id)
		if rec.seat >= 0 and rec.seat < seat_ids.size():
			seat_ids[rec.seat] = from
			brains.erase(rec.seat)
			_bot_timers.erase(rec.seat)
	else:
		rec.color = _assign_color(-1)
	players[from] = rec
	_enlist(rec)
	if phase == Phase.EVENT:
		# What everybody could pay for may be too much for the one who has just come.
		for id: int in votes.keys():
			if not war.can_choose(votes[id], _fielded()):
				votes.erase(id)
	_send_welcome(from)
	_send_setup()
	_send_war()

## This bot leads a hero that was a bot's from the start.
func _own_hero(r: Rec) -> bool:
	return hero_of.has(r.id) and str(war.heroes[hero_of[r.id]].name) == r.name

## Whoever took a seat in the middle of a battle now gets a hero of their own.
func _return_lent() -> void:
	var back: Array = _lent.keys().filter(func(id: int) -> bool: return players.has(id) and not (players[id] as Rec).bot)
	_lent.clear()
	for id: int in back:
		hero_of.erase(id)
	for id: int in back:
		_enlist(players[id])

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
	camps.erase(id)
	gone.erase(id)
	_sent.erase(id)
	_shown.erase(id)
	if in_battle() and rec.seat >= 0:
		_hand_to_bot(rec)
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

func _hand_to_bot(rec: Rec) -> void:
	var was := rec.id
	super._hand_to_bot(rec)
	if hero_of.has(was):
		hero_of[rec.id] = hero_of[was]
		hero_of.erase(was)
	_lent.erase(was)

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
		Ask.PICK, Ask.SKIP:
			if phase == Phase.SPOILS:
				_pick(from, a if what == Ask.PICK else -1)
			return
		Ask.VOTE:
			# `b`: the phase this answers, 0 if unsaid. A late one is no answer to the next question.
			if (b == 0 or b == phase) and _can_vote(a):
				votes[from] = a
				_send_war()
				_check_choices()
			return
		Ask.REST:
			if phase == Phase.REST and not war.cleared and _can_camp(rec, a):
				camps[from] = a
				_send_war()
				_check_choices()
			return
		Ask.BUY:
			if phase == Phase.MARKET and not gone.has(from) and hero_of.has(from) and war.buy(hero_of[from], a, _rng):
				FrontConfig.save()
				_send_war()
			return
		Ask.DROP:
			if phase >= Phase.CAMP and hero_of.has(from) and war.drop_card(hero_of[from], a):
				FrontConfig.save()
				_send_war()
				_check_choices()
			return
		Ask.LEAVE:
			if phase == Phase.MARKET or phase == Phase.REST and war.cleared:
				gone[from] = true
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
		Phase.SPOILS, Phase.ROAD, Phase.SHRINE, Phase.REST, Phase.MARKET, Phase.EVENT:
			if not solo:
				left -= dt
			if _settle > 0.0:
				_settle -= dt
				if _settle <= 0.0:
					_count_votes()
			elif left <= 0.0:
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
	if _full_turns <= patience or band().oath == FrontWarband.Oath.QUIET and band().cries == 1:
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
	_forget_choices()
	news = ""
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
	_decided = false
	_fight = _foe_dict(who.size())
	sim = FrontWarband.new()
	war.deal(band(), who, war.deal_seed())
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
	_screen = INTRO_RUN + _walk() if sim.round_no == 1 else INTRO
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
		if sim.match_over:
			_decide()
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
	_decide()
	_return_lent()
	_clear_ready()
	_broadcast([Proto.FR_RESULTS, _results_rows(), true])
	_send_war()
	_send_flow()

## Writes the battle into the war and saves, as soon as the last round is over: leaving
## before the results must not undo a defeat.
func _decide() -> void:
	if _decided:
		return
	_decided = true
	var won := band().heroes_won()
	var who: Array = []
	for i in range(band().heroes):
		who.append(hero_of[seat_ids[i]])
	war.record(who, band())
	_return_lent()
	war.company = _fielded().size()
	war.report(won, _rng)
	if won and not war.over:
		war.make_rewards(_fielded(), _rng)
	elif not won:
		war.learn(_fielded(), _rng)
	if war.is_won():
		FrontConfig.wars_won += 1
		FrontConfig.war_best = maxi(FrontConfig.war_best, war.grade)
	FrontConfig.save()

func _fielded() -> Array:
	return (humans() + ally_bots()).filter(func(r: Rec) -> bool: return hero_of.has(r.id)).map(func(r: Rec) -> int: return hero_of[r.id])

func _results_rows() -> Array:
	var rows := super._results_rows()
	for r: Dictionary in rows:
		if band().is_hero(int(r.seat)):
			r["deeds"] = band().deeds[int(r.seat)].duplicate()
	return rows

# --- Between battles -----------------------------------------------------------------------------

func _forget_choices() -> void:
	_clear_ready()
	votes.clear()
	camps.clear()
	gone.clear()
	_settle = 0.0

## The next thing the war waits for (FrontWar.todo): a choice, a vote, a battle, or a new war.
func _onward() -> void:
	_forget_choices()
	if war.over:
		_new_war()
		return
	war.begun = true
	for r: Rec in humans() + ally_bots():
		_enlist(r)
	_bots_choose()
	match war.todo(_fielded()):
		FrontWar.Step.SPOILS: _enter(Phase.SPOILS, PICK_TIME)
		FrontWar.Step.SHRINE: _enter(Phase.SHRINE, VOTE_TIME)
		FrontWar.Step.REST: _enter(Phase.REST, REST_TIME)
		FrontWar.Step.MARKET: _enter(Phase.MARKET, MARKET_TIME)
		FrontWar.Step.EVENT: _enter(Phase.EVENT, EVENT_TIME)
		FrontWar.Step.BATTLE: _start_match()
		_: _enter(Phase.ROAD, ROAD_TIME)

## Seconds the screens show the banner moving over the map before anything else, once.
func _walk() -> float:
	var walk := FrontMap.TRAVEL if _walking else 0.0
	_walking = false
	return walk

func _enter(p: int, time: float) -> void:
	phase = p as Phase
	left = time + _walk()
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
	_fight = {}
	for r: Rec in players.values():
		r.seat = -1

func _new_war() -> void:
	war = FrontConfig.new_war()
	hero_of.clear()
	news = ""
	_forget_choices()
	_enter(Phase.CAMP, -1.0)

func _run_of(r: Rec) -> FrontRun:
	return war.heroes[hero_of[r.id]].run

## Takes a reward, or leaves it (-1) for a little gold.
func _pick(from: int, idx: int) -> void:
	var r := _run_of(players[from]) if hero_of.has(from) else null
	if r == null or r.reward.is_empty() or idx < -1 or idx >= r.reward.size():
		return
	if idx < 0:
		war.skip(hero_of[from])
	else:
		war.take(hero_of[from], idx)
	FrontConfig.save()
	_send_war()  # shows this reward as taken, before the next one
	_check_choices()

func _can_vote(i: int) -> bool:
	match phase:
		Phase.ROAD: return i >= 0 and i < war.roads.size()
		Phase.SHRINE: return i >= 0 and i < war.shrine.size()
		Phase.EVENT: return war.can_choose(i, _fielded())
	return false

func _can_camp(r: Rec, camp: int) -> bool:
	if not hero_of.has(r.id) or camp < 0 or camp >= FrontWar.CAMPS.size():
		return false
	return camp != FrontWar.Camp.PART or _run_of(r).deck.size() - int(war.heroes[hero_of[r.id]].drops) > FrontWar.MIN_DECK

## This hero chose to part with a card and has not said yet with which.
func _parting(r: Rec) -> bool:
	return war.cleared and camps.get(r.id, -1) == FrontWar.Camp.PART and not gone.has(r.id) \
		and int(war.heroes[hero_of[r.id]].drops) > 0 and _run_of(r).deck.size() > FrontWar.MIN_DECK

## Moves on once nobody is left to wait for.
func _check_choices() -> void:
	var who := humans()
	if who.is_empty():
		return
	match phase:
		Phase.SPOILS:
			if who.all(func(r: Rec) -> bool: return _run_of(r).reward.is_empty()):
				_onward()
		Phase.ROAD, Phase.SHRINE, Phase.EVENT:
			if not who.all(func(r: Rec) -> bool: return votes.has(r.id)):
				_settle = 0.0
			elif who.size() == 1:
				_count_votes()
			elif _settle <= 0.0:
				_settle = SETTLE
		Phase.REST:
			if war.cleared:
				if not who.any(_parting):
					_onward()
			elif who.all(func(r: Rec) -> bool: return camps.has(r.id)):
				_break_camp()
		Phase.MARKET:
			if who.all(func(r: Rec) -> bool: return gone.has(r.id)):
				_close_market()

func _time_is_up() -> void:
	match phase:
		Phase.SPOILS:
			for r in humans():
				var mine := _run_of(r)
				if not mine.reward.is_empty():
					war.take(hero_of[r.id], FrontWar.best_reward(mine))
			_onward()
		Phase.REST:
			if war.cleared:
				_onward()  # the card to send home may still be chosen later
			else:
				for r in humans():
					if not camps.has(r.id):
						camps[r.id] = FrontWarBot.pick_camp(war, hero_of[r.id])
				_break_camp()
		Phase.MARKET:
			_close_market()
		_:
			_count_votes()

## Most votes win; chance decides a tie.
func _count_votes() -> void:
	_settle = 0.0
	war.company = _fielded().size()
	var size: int = {Phase.ROAD: war.roads.size(), Phase.SHRINE: war.shrine.size()}.get(phase, war.options().size())
	var list: Array = range(size).filter(_can_vote)
	if list.is_empty():
		war.finish_stop()  # nothing here that this warband could do
		_onward()
		return
	var tally: Array = list.map(func(i: int) -> int: return votes.values().count(i))
	var best: Array = range(list.size()).filter(func(i: int) -> bool: return tally[i] == tally.max())
	var pick: int = list[best[_rng.randi_range(0, best.size() - 1)]]
	if phase == Phase.EVENT and int(tally.max()) == 0:
		pick = FrontWarBot.pick_event(war, _fielded())  # nobody spoke up: nothing rash
	match phase:
		Phase.ROAD:
			news = ""
			war.travel(war.roads[pick], _fielded(), _rng)
			_walking = true
		Phase.SHRINE:
			war.take_relic(war.shrine[pick])
		Phase.EVENT:
			news = war.choose_event(pick, _fielded(), _rng)
	_onward()

## Everybody has said how they spend the night. Whoever parts with a card chooses it now.
func _break_camp() -> void:
	var how := {}
	for r in humans():
		how[hero_of[r.id]] = camps[r.id]
	for r in ally_bots():
		how[hero_of[r.id]] = FrontWarBot.pick_camp(war, hero_of[r.id])
	var before := war.lives
	war.rest(how, _rng)
	news = "Rested. A lost life returns." if war.lives > before else ""
	if not humans().any(_parting):
		_onward()
		return
	left = PART_TIME
	FrontConfig.save()
	_send_war()
	_send_flow()

func _close_market() -> void:
	# Bots shop last, so nothing is gone before people have seen it.
	news = " ".join(ally_bots().map(func(r: Rec) -> String: return _bot_shop(r)).filter(func(s: String) -> bool: return s != ""))
	war.finish_stop()
	_onward()

# --- What bot heroes choose (at votes they follow the people) ------------------------------------

func _bots_choose() -> void:
	for r in ally_bots():
		var mine := _run_of(r)
		if not mine.reward.is_empty():
			war.take(hero_of[r.id], FrontWar.best_reward(mine))
		_bot_drop(hero_of[r.id])

func _bot_drop(hero: int) -> void:
	while war.drop_card(hero, FrontWarBot.pick_drop(war, hero)):
		pass

## Returns what the others should hear of it.
func _bot_shop(r: Rec) -> String:
	var hero: int = hero_of[r.id]
	var told: Array[String] = []
	var item := FrontWarBot.pick_buy(war, hero)
	while item >= 0:
		var it: Dictionary = war.heroes[hero].stall.items[item]
		if not war.buy(hero, item, _rng):
			break
		if str(it.kind) in ["life", "relic"]:
			told.append("%s bought %s for the warband." % [r.name, "a life" if str(it.kind) == "life" else "the " + str(FrontWarband.RELICS[int(it.id)].name)])
		item = FrontWarBot.pick_buy(war, hero)
	_bot_drop(hero)
	return " ".join(told)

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
			row.faction = int(war.rival().get("faction", 0)) if sim == null else sim.seats[sim.seat_count - 1].faction
	return d

func _send_welcome(to: int) -> void:
	super._send_welcome(to)
	_send_war()

## Who waits at the stop the warband stands on, sized for `n` heroes; {} if nobody does.
func _foe_dict(n: int) -> Dictionary:
	var who := war.rival()
	if who.is_empty():
		return {}
	var foe := war.foe(n, _fielded())
	return {"name": who.name, "title": who.title, "faction": who.faction, "face": who.face, "line": who.line, "kind": int(war.stop().kind), "act": war.act,
		"plays": foe.plays, "edge": foe.edge, "hand": foe.hand, "power": foe.power, "last": foe.last, "need": FrontWarband.needed(foe.need, war.relics)}

## Decided at the campfire or the merchant.
func _chose(r: Rec) -> bool:
	if r.bot:
		return true
	if phase == Phase.REST:
		return not _parting(r) if war.cleared else camps.has(r.id)
	return phase == Phase.MARKET and gone.has(r.id)

func _send_war() -> void:
	if not Net.active():
		return
	var who: Array = []
	for r: Rec in humans() + ally_bots():
		var h := {"id": r.id, "name": r.name, "bot": r.bot, "color": r.color, "faction": faction_of(r), "ready": r.ready,
			"nth": who.filter(func(o: Dictionary) -> bool: return int(o.faction) == faction_of(r)).size(),
			"cards": 16, "won": [], "busy": false, "deeds": {}, "gold": FrontWar.START_GOLD, "drops": 0, "chose": false, "camp": camps.get(r.id, -1)}
		if hero_of.has(r.id):
			var mine := _run_of(r)
			var hero: Dictionary = war.heroes[hero_of[r.id]]
			h.cards = mine.deck.size()
			h.won = mine.won.duplicate()
			h.deeds = (hero.deeds as Dictionary).duplicate()
			h.busy = not mine.reward.is_empty()
			h.gold = hero.gold
			h.drops = hero.drops
			h.chose = _chose(r)
		who.append(h)
	# A battle keeps its foe to the end of the results, when the war has already moved on.
	var foe := _fight if in_battle() else ({} if war.cleared else _foe_dict(clampi(who.size(), 1, FrontWar.MAX_HEROES)))
	var all := {"phase": phase, "host": Net.local_id, "grade": war.grade, "at": war.at, "lives": war.lives, "max_lives": war.max_lives(),
		"relics": war.relics.duplicate(), "warpath": war.warpath, "supplies": war.supplies, "begun": war.begun, "over": war.over,
		"won": war.is_won(), "seed": war.seed, "act": war.act, "here": war.here, "trail": war.trail.duplicate(), "cleared": war.cleared,
		"roads": war.roads.duplicate(), "shrine": war.shrine.duplicate(), "tale": war.tale,
		"can": range(war.options().size()).map(func(i: int) -> bool: return war.can_choose(i, _fielded())),
		"battles": war.battles, "oath": war.oath, "oaths": war.oaths, "morale": war.morale, "votes": votes.duplicate(), "who": who,
		"allies": ally_bots().size(), "foe": foe, "news": news}
	for r in humans():
		var mine := all.duplicate()
		mine.merge({"reward": [], "badges": [], "deck": [], "gold": FrontWar.START_GOLD, "drops": 0, "stall": {}, "camp": camps.get(r.id, -1), "skip_gold": FrontWar.SKIP_GOLD})
		if hero_of.has(r.id):
			var rr := _run_of(r)
			var hero: Dictionary = war.heroes[hero_of[r.id]]
			mine.reward = rr.reward.duplicate()
			mine.badges = rr.reward.map(rr.badge)
			mine.deck = rr.deck.duplicate()
			mine.gold = hero.gold
			mine.drops = hero.drops
			mine.stall = (hero.stall as Dictionary).duplicate(true)
		Net.send_to(r.id, [Proto.FR_WAR, mine])
