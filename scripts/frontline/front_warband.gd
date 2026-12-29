class_name FrontWarband
extends FrontSim
## The rules of a co-op Conquest battle: one to four heroes share ONE side of the table
## against a Warlord. Seats 0..heroes-1 are the heroes, each with an own hand and deck but
## all standing on the same two rows (the same arrays); the last seat is the Warlord.
##
## A war turn: every hero still standing plays one card, in any order they like, then the
## Warlord answers with `plays` cards. On top of FrontSim's cards there are three things
## that only a team can do well:
##   POWER    the Warlord announces a power and lets it loose after POWER_EVERY turns,
##            unless the heroes together deal `need` damage first (BREAK).
##   WARCRY   helping each other fills `charge`; any hero may spend it, and the hero's own
##            faction decides what happens. It costs no card and no turn.
##   GIFT     once a round a hero may hand a card to another, even after passing.

enum Power { LEVY, ROOTS, CROWS, WALL, CINDER, CROWN }
enum Relic { DRUM, KITCHEN, TOTEM, RINGS, HAMMER, STANDARD, PIGEON, FEATHER }

const POWER_EVERY := 2
const POWER_NAMES := ["Call the Levy", "Deep Roots", "Murder of Crows", "Shield Wall", "Cinderfall", "Hollow Crown"]
const POWER_ICONS := ["blades", "seed", "bird", "shield", "flame", "crown"]
const CRY_NAMES := ["Burning Charge", "High Tide", "Call of the Wild", "Starlit Oath"]
const CRY_ICONS := ["flame", "wave", "paw", "shield"]
## A blocked hit still wears the Warlord down by this much.
const BLOCK_BREAKS := 2

const RELICS := [
	{"name": "War Drum", "icon": "drum", "text": "The Warcry needs 1 less help."},
	{"name": "Field Kitchen", "icon": "cards", "text": "Every hero starts each battle with 1 more card."},
	{"name": "Wolf Totem", "icon": "paw", "text": "The first unit you play each round arrives with +3."},
	{"name": "Twin Rings", "icon": "merge", "text": "Boosting another hero's unit gives it 1 more."},
	{"name": "Breaker's Hammer", "icon": "blades", "text": "Enemy powers break with a quarter less damage."},
	{"name": "Old Standard", "icon": "shield", "text": "A Shieldbearer holds your Front as each round begins."},
	{"name": "Carrier Pigeon", "icon": "bird", "text": "Every hero may hand over 2 cards each round."},
	{"name": "Phoenix Feather", "icon": "flame", "text": "Your next defeat costs no life. Then it burns up."},
]

var heroes := 1
var plays := 1               # the Warlord's cards each turn
var edge := 0                # extra Power of every unit the Warlord plays
var power := -1              # Power it is gathering, or -1
var power_in := 0            # enemy turns until it goes off
var need := 0                # damage that breaks it
var got := 0
var charge := 0
var enemy_turn := false
var enemy_left := 0          # cards it still plays this turn
var war_turn := 0
var acted: Array[bool] = []
var gifts: Array[int] = []   # cards each hero may still hand over this round
var relics: Array[int] = []
## Per hero, for the end of the battle: what each one did.
var deeds: Array[Dictionary] = []
var _actor := -1
var _powers_seen := 0
var _hit_by := {}            # enemy uid -> {hero: true}, this turn
var _totem := false
var _played := false         # a card was played by the side whose turn it is

func warlord() -> int:
	return heroes

func is_hero(seat_idx: int) -> bool:
	return seat_idx >= 0 and seat_idx < heroes

func has_relic(r: int) -> bool:
	return relics.has(r)

func cry_cost() -> int:
	return maxi(3, 1 + heroes) - int(has_relic(Relic.DRUM))

func standing() -> int:
	var n := 0
	for i in range(heroes):
		n += int(not seats[i].passed)
	return n

func _has_board(seat_idx: int) -> bool:
	return seat_idx == 0 or seat_idx == heroes

func best_of() -> bool:
	return true

## `foe`: {faction, deck, hand, plays, edge, power, need, opening}, from FrontWar.foe().
func muster(factions: Array, decks: Array, foe: Dictionary, p_relics: Array, p_seed: int, extra_cards := 0) -> void:
	heroes = clampi(factions.size(), 1, 4)
	seat_count = heroes + 1
	relics.assign(p_relics)
	plays = int(foe.plays)
	edge = int(foe.edge)
	power = int(foe.power)
	need = int(foe.need)
	if has_relic(Relic.HAMMER):
		need = ceili(need * 0.75)
	_rng.seed = p_seed if p_seed != 0 else randi()
	seats.clear()
	for i in range(seat_count):
		var s := Seat.new()
		s.idx = i
		s.faction = int(factions[i] if i < heroes else foe.faction)
		for cid: int in (decks[i] if i < heroes else foe.deck):
			s.deck_insts.append(CardInst.new(_next_iid, cid, i, false))
			_next_iid += 1
		shuffle_array(s.deck_insts, _rng)
		if i == heroes:
			s.hand_cap = 99
			s.opening.assign(foe.get("opening", []))
			s.mulligan_done = true
		_draw_cards(s, int(foe.hand) if i == heroes else START_HAND + extra_cards + int(has_relic(Relic.KITCHEN)), [])
		seats.append(s)
	if has_relic(Relic.STANDARD):
		seats[0].opening.assign([FrontCards.C_RIOT_GUARD])
	_initial_card_count = _next_iid - 1
	acted.resize(heroes)
	gifts.resize(heroes)
	deeds.clear()
	foes.clear()
	turns.clear()
	for i in range(seat_count):
		foes.append(heroes if i < heroes else 0)
		turns.append(heroes)
		if i < heroes:
			deeds.append({"damage": 0, "kills": 0, "power": 0, "helped": 0, "broke": 0})
	_link()

## The heroes' seats all point at the first one's rows and weather.
func _link() -> void:
	for i in range(1, heroes):
		seats[i].rows = seats[0].rows
		seats[i].hexes = seats[0].hexes

# --- Turns -------------------------------------------------------------------------------

func start_round() -> Array:
	var events: Array = []
	round_no += 1
	round_over = false
	step_no += 1
	war_turn = 0
	power_in = POWER_EVERY
	got = 0
	_totem = has_relic(Relic.TOTEM)
	seats[0].hexes = [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
	seats[heroes].hexes = [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
	_link()
	for s in seats:
		s.passed = false
		s.done = false
		s.again = false
		s.snared = false
		s.plays_left = -1
	if round_no > 1:
		for s: Seat in [seats[0], seats[heroes]]:
			for r in range(2):
				var kept: Array = []
				for u: Unit in s.rows[r]:
					if u.carryover:
						u.power = u.keep if u.keep > 0 else u.base_power
						u.keep = 0
						u.carryover = false
						u.marked = false
						kept.append(u)
					else:
						_retire_unit_inst(u)
				s.rows[r] = kept
		for s in seats:
			# The Warlord's extra card stands for the one each hero drafts.
			var drawn := _draw_cards(s, ROUND_DRAW if is_hero(s.idx) else 2 * plays, events)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn})
	for s: Seat in [seats[0], seats[heroes]]:
		for id in s.opening:
			var d := FrontCards.get_card(id)
			_actor = -1
			_spawn_unit(s, int(d.row), CardInst.new(_next_token_iid, id, s.idx, true), int(d.power), bool((d.ops as Array)[0].get("shield", false)), false, [])
			_next_token_iid += 1
	for i in range(heroes):
		gifts[i] = 2 if has_relic(Relic.PIGEON) else 1
	_begin_side(false)
	return events

## Opens the turn of one side. Everybody's `step` moves: plays made for before are stale.
func _begin_side(enemy: bool) -> void:
	enemy_turn = enemy
	enemy_left = plays
	_played = false
	_hit_by.clear()
	if not enemy:
		war_turn += 1
	for i in range(heroes):
		acted[i] = false
	for s in seats:
		s.step += 1
	_set_turns()

func _set_turns() -> void:
	for i in range(heroes):
		turns[i] = i if not enemy_turn and not round_over and not acted[i] and not seats[i].passed else heroes
	turns[heroes] = heroes if enemy_turn and not round_over and not seats[heroes].passed else 0
	# Whom the Warlord robs or snares: someone still in the round.
	var prey: Array = range(heroes).filter(func(i: int) -> bool: return not seats[i].passed)
	foes[heroes] = prey[_rng.randi_range(0, prey.size() - 1)] if not prey.is_empty() else 0

func submit_action(seat_idx: int, card_idx: int, row: int, target_seat: int, target_uid: int) -> Dictionary:
	if not is_legal_action(seat_idx, card_idx, row, target_seat, target_uid):
		return {"ok": false, "events": []}
	var events: Array = []
	var s := seats[seat_idx]
	var again := false
	if card_idx == -1:
		_pass(s, events)
	else:
		_played = true
		s.again = false
		_execute_play({"seat": seat_idx, "row": clampi(row, 0, 1), "target_seat": target_seat,
			"target_uid": target_uid, "inst": s.hand_insts[card_idx]}, events)
		s.plays_left = maxi(-1, s.plays_left - 1)
		_share(seat_idx, events)
		if is_hero(seat_idx):
			_tally(seat_idx, events)
		again = s.again and not s.passed and s.plays_left != 0 and not s.hand_insts.is_empty()
		if not s.passed and (s.plays_left == 0 or s.hand_insts.is_empty()):
			_pass(s, events)
	s.again = again
	step_no += 1
	s.step += 1
	if is_hero(seat_idx):
		acted[seat_idx] = not again
	elif not again:
		enemy_left -= 1
	_set_turns()
	_advance(events)
	return {"ok": true, "events": events}

## Snares and the Last Bell work on a whole side, not on the one hero they were aimed at.
func _share(seat_idx: int, events: Array) -> void:
	var caught := seats[seat_idx].snared if is_hero(seat_idx) else false
	if not is_hero(seat_idx):
		for i in range(heroes):
			caught = caught or seats[i].snared
	for i in range(heroes):
		seats[i].snared = caught
	for ev: Dictionary in events:
		if int(ev.ev) != Ev.BELL:
			continue
		if int(ev.seat) == heroes:
			seats[heroes].plays_left = plays
		else:
			for i in range(heroes):
				if not seats[i].passed:
					seats[i].plays_left = 1

## Moves on to the other side, or ends the round, once nobody on this one can act.
func _advance(events: Array) -> void:
	while not round_over:
		if enemy_turn:
			if enemy_left > 0 and not seats[heroes].passed:
				return
			if _played:
				_end_of_turn_triggers(seats[heroes], events)
		else:
			for i in range(heroes):
				if turns[i] == i:
					return
			if _played:
				var at := events.size()
				_end_of_turn_triggers(seats[0], events)
				_wear_down(-1, events.slice(at), events)
		if standing() == 0 and seats[heroes].passed:
			_finish_round(events)
		elif enemy_turn and standing() > 0 or seats[heroes].passed:
			_begin_side(false)
		else:
			_begin_side(true)
			if standing() > 0 and power >= 0:
				power_in -= 1
				if power_in <= 0:
					_unleash(events)

func _pass(s: Seat, events: Array) -> void:
	_actor = s.idx
	super._pass(s, events)

func _resting(s: Seat) -> Array:
	return super._resting(s).filter(func(u: Unit) -> bool: return u.owner == s.idx or not is_hero(s.idx))

func _finish_round(events: Array) -> void:
	var q: Array = []
	for s: Seat in [seats[0], seats[heroes]]:
		for r in range(2):
			for u: Unit in s.rows[r].duplicate():
				if FrontCards.base(u.card_id) in [FrontCards.C_BARREL, FrontCards.C_HOLO_DECOY]:
					_trigger_last_wish(s, u, q, events)
	if not q.is_empty():
		_drain_queue(q, events)
	var ours := seat_power(0)
	var theirs := seat_power(heroes)
	var scores := {}
	for s in seats:
		var mine := ours if is_hero(s.idx) else theirs
		var other := theirs if is_hero(s.idx) else ours
		scores[s.idx] = mine
		s.round_powers.append(mine)
		s.margin += mine - other
		s.done = true
		if mine >= other:
			s.crowns += 1
			s.late_wins |= 1 << round_no
	round_over = true
	_set_turns()
	match_over = round_no >= MAX_ROUNDS or seats[0].crowns >= DUEL_WIN_CROWNS or seats[heroes].crowns >= DUEL_WIN_CROWNS
	events.append({"ev": Ev.ROUND_END, "seat": 0, "to_seat": heroes, "round": round_no, "scores": scores})
	if match_over:
		events.append({"ev": Ev.MATCH_END, "standings": standings()})

func heroes_won() -> bool:
	var a := seats[0]
	var b := seats[heroes]
	if a.crowns != b.crowns:
		return a.crowns > b.crowns
	if a.late_wins != b.late_wins:
		return a.late_wins > b.late_wins
	return a.margin >= 0

func standings() -> Array[int]:
	var order: Array[int] = []
	order.assign(range(heroes))
	order.insert(heroes if heroes_won() else 0, heroes)
	return order

func make_offers() -> void:
	super.make_offers()
	seats[heroes].offer.clear()

# --- What the cards need to know about a shared side ---------------------------------------

func _execute_play(act: Dictionary, events: Array) -> void:
	_actor = int(act.seat)
	super._execute_play(act, events)

func _spawn_unit(s: Seat, row: int, inst: CardInst, p_power: int, shield: bool, carry: bool, events: Array, ward := false) -> Unit:
	var p := p_power
	if s.idx == heroes and inst.home_seat == heroes:
		p += edge if not inst.is_token else floori(edge / 2.0)
	var u := super._spawn_unit(s, row, inst, p, shield, carry, events, ward)
	if _totem and is_hero(s.idx) and is_hero(_actor) and not inst.is_token:
		_totem = false
		_buff_unit(s, u, 3, events)
	return u

func _buff_unit(s: Seat, u: Unit, amount: int, events: Array) -> void:
	if amount > 0 and _why == "card" and is_hero(_actor) and is_hero(s.idx) and u.owner != _actor and has_relic(Relic.RINGS):
		amount += 1
	super._buff_unit(s, u, amount, events)

## A unit's last effect belongs to the hero who played it.
func _trigger_last_wish(s: Seat, u: Unit, queue: Array, events: Array) -> void:
	super._trigger_last_wish(seats[u.owner] if is_hero(s.idx) and is_hero(u.owner) else s, u, queue, events)

# --- Working together ----------------------------------------------------------------------

## What a hero's card did for the team: deeds, Warcry charge, and wear on the Warlord.
func _tally(hero: int, events: Array) -> void:
	var deed := deeds[hero]
	var helped := 0
	for ev: Dictionary in events.duplicate():
		var uid := int(ev.get("uid", -1))
		var on_foe := int(ev.get("seat", -1)) == heroes
		match int(ev.ev):
			Ev.DAMAGE:
				if on_foe:
					deed.damage += int(ev.amount)
					if not _hit_by.has(uid):
						_hit_by[uid] = {}
					_hit_by[uid][hero] = true
			Ev.DESTROY:
				if on_foe:
					deed.kills += 1
					var by: Dictionary = _hit_by.get(uid, {})
					# Alone there is nobody to help: a kill has to do.
					if heroes == 1 or by.keys().any(func(h: int) -> bool: return h != hero):
						helped = 1
			Ev.BUFF, Ev.SHIELD:
				if not on_foe:
					deed.power += int(ev.get("amount", 2))
					var u := _find_unit(0, uid)
					if u != null and u.owner != hero:
						helped = 1
			Ev.SUMMON:
				if not on_foe:
					deed.power += int(ev.power)
	if helped > 0:
		deed.helped += 1
		_gain(1)
	_wear_down(hero, events, events)

func _gain(n: int) -> void:
	charge = mini(charge + n, cry_cost())

## Damage done to the Warlord's units counts towards breaking its power.
func _wear_down(hero: int, done: Array, events: Array) -> void:
	if power < 0 or seats[heroes].passed:
		return
	for ev: Dictionary in done.duplicate():
		if int(ev.ev) == Ev.DAMAGE and int(ev.seat) == heroes:
			got += BLOCK_BREAKS if bool(ev.blocked) else int(ev.amount)
	if got >= need:
		events.append({"ev": Ev.BREAK, "seat": heroes, "by_seat": hero, "power": power})
		got = 0
		power_in = POWER_EVERY + (0 if enemy_turn else 1)
		_powers_seen += 1
		_gain(2)
		if is_hero(hero):
			deeds[hero].broke += 1

func can_cry(hero: int) -> bool:
	return is_hero(hero) and not enemy_turn and not round_over and not match_over and charge >= cry_cost()

static func cry_text(faction: int, n: int) -> String:
	return ["Deal 3 to the %d strongest enemies." % (2 + n), "Every hero draws a card.",
		"+3 to your %d weakest units." % (2 + n), "Shield and +2 to %d of your units." % (2 + n)][faction]

## A hero spends the charge. No card, no turn: whoever fits the moment calls it.
func warcry(hero: int) -> Dictionary:
	if not can_cry(hero):
		return {"ok": false, "events": []}
	var s := seats[hero]
	var events: Array = [{"ev": Ev.CRY, "seat": hero, "faction": s.faction}]
	charge = 0
	_actor = -1
	_why = "cry"
	_src = -1
	var q: Array = []
	var n := 2 + heroes
	match s.faction:
		0:
			for u: Unit in _ranked(heroes).slice(0, n):
				if u in seats[heroes].rows[u.row]:
					_strike_unit(hero, heroes, u, 3, q, events)
		1:
			for i in range(heroes):
				var drawn := _draw_cards(seats[i], 1, events)
				if drawn > 0:
					events.append({"ev": Ev.DRAW, "seat": i, "count": drawn})
		2:
			var list := _ranked(0)
			list.reverse()
			for u: Unit in list.slice(0, n):
				_buff_unit(s, u, 3, events)
		3:
			var list := _ranked(0)
			list.sort_custom(func(a: Unit, b: Unit) -> bool: return not a.shield and b.shield)
			for u: Unit in list.slice(0, n):
				if not u.shield:
					u.shield = true
					events.append({"ev": Ev.SHIELD, "seat": hero, "uid": u.uid, "why": "cry"})
				_buff_unit(s, u, 2, events)
	if not q.is_empty():
		_drain_queue(q, events)
	_wear_down(hero, events, events)
	charge = 0  # a Warcry never pays for the next one
	step_no += 1
	return {"ok": true, "events": events}

func _ranked(seat_idx: int) -> Array:
	var list: Array = seats[seat_idx].rows[0] + seats[seat_idx].rows[1]
	list.sort_custom(func(a: Unit, b: Unit) -> bool: return a.power > b.power if a.power != b.power else a.uid < b.uid)
	return list

func can_give(from: int, to: int) -> bool:
	return is_hero(from) and is_hero(to) and from != to and not round_over and not match_over and gifts[from] > 0 \
		and not seats[from].hand_insts.is_empty() and not seats[to].passed and seats[to].hand_insts.size() < seats[to].hand_cap

func give(from: int, card_idx: int, to: int) -> Dictionary:
	if not can_give(from, to) or card_idx < 0 or card_idx >= seats[from].hand_insts.size():
		return {"ok": false, "events": []}
	seats[to].hand_insts.append(seats[from].hand_insts.pop_at(card_idx))
	gifts[from] -= 1
	deeds[from].helped += 1
	seats[from].step += 1
	step_no += 1
	var events: Array = [{"ev": Ev.GIFT, "seat": from, "to": to}]
	if seats[from].hand_insts.is_empty() and not seats[from].passed:
		_pass(seats[from], events)
		_set_turns()
		_advance(events)
	return {"ok": true, "events": events}

# --- The Warlord's powers --------------------------------------------------------------------

## The power that goes off next: the Hollow Crown borrows the others' in turn.
func next_power() -> int:
	return [Power.WALL, Power.CINDER, Power.LEVY][_powers_seen % 3] if power == Power.CROWN else power

static func power_text(p: int, n: int) -> String:
	return ["%d Squire%s join the enemy Front" % [levy(n), "" if levy(n) == 1 else "s"], "+2 to %d enemy units" % (1 + n),
		"2 damage to your %d strongest units" % (1 + n), "Shield and +1 for %d enemy units" % (1 + n),
		"2 damage to every unit in your fullest row", ""][p]

static func levy(n: int) -> int:
	return [1, 2, 2, 3][clampi(n, 1, 4) - 1]

## The heroes' row with the most units: Cinderfall goes there.
func fullest_row() -> int:
	var a: int = seats[0].rows[0].size()
	var b: int = seats[0].rows[1].size()
	return (0 if row_power(0, 0) >= row_power(0, 1) else 1) if a == b else (0 if a > b else 1)

func _unleash(events: Array) -> void:
	var p := next_power()
	var s := seats[heroes]
	var n := 1 + heroes
	events.append({"ev": Ev.POWER, "seat": heroes, "power": p})
	_powers_seen += 1
	power_in = POWER_EVERY
	got = 0
	_actor = heroes
	_why = "power"
	_src = -1
	var q: Array = []
	match p:
		Power.LEVY:
			for _i in range(levy(heroes)):
				_spawn_unit(s, 0, CardInst.new(_next_token_iid, FrontCards.C_BREACHER, heroes, true), 3, false, false, events)
				_next_token_iid += 1
		Power.ROOTS:
			for u: Unit in _ranked(heroes).slice(0, n):
				_buff_unit(s, u, 2, events)
		Power.CROWS:
			for u: Unit in _ranked(0).slice(0, n):
				if u in seats[0].rows[u.row]:
					_strike_unit(heroes, 0, u, 2, q, events)
		Power.WALL:
			var list := _ranked(heroes)
			list.sort_custom(func(a: Unit, b: Unit) -> bool: return not a.shield and b.shield)
			for u: Unit in list.slice(0, n):
				if not u.shield:
					u.shield = true
					events.append({"ev": Ev.SHIELD, "seat": heroes, "uid": u.uid, "why": "power"})
				_buff_unit(s, u, 1, events)
		Power.CINDER:
			for u: Unit in (seats[0].rows[fullest_row()] as Array).duplicate():
				if u in seats[0].rows[u.row]:
					_strike_unit(heroes, 0, u, 2, q, events)
	if not q.is_empty():
		_drain_queue(q, events)
	_why = "card"

# --- Copies and the wire -----------------------------------------------------------------------

func _blank() -> FrontSim:
	return FrontWarband.new()

func clone() -> FrontSim:
	var c := super.clone() as FrontWarband
	c.heroes = heroes
	c.plays = plays
	c.edge = edge
	c.relics = relics
	c._totem = _totem
	c._link()
	return c

func public_state() -> Dictionary:
	var st := super.public_state()
	for i in range(1, heroes):
		st.seats[i].rows = [[], []]  # the first hero's row says it all
	st["war"] = {
		"heroes": heroes, "enemy_turn": enemy_turn, "enemy_left": enemy_left, "turn": war_turn,
		"plays": plays, "edge": edge, "power": next_power() if power >= 0 else -1, "power_in": power_in, "need": need, "got": got,
		"charge": charge, "cry_cost": cry_cost(), "acted": acted.duplicate(), "gifts": gifts.duplicate(),
		"relics": relics.duplicate(), "totem": _totem, "aim_row": fullest_row(), "deeds": deeds.duplicate(true),
	}
	return st

func read_public(state: Dictionary, my_seat: int, hand_ids: Array, discard_ids: Array) -> void:
	super.read_public(state, my_seat, hand_ids, discard_ids)
	var w: Dictionary = state.war
	heroes = int(w.heroes)
	relics.assign(w.relics)
	_totem = bool(w.totem)
	# Who played each unit matters to the Twin Rings and to resting bears.
	for ud: Dictionary in state.seats[0].rows[0] + state.seats[0].rows[1]:
		_find_unit(0, int(ud.uid)).owner = int(ud.owner)
	_link()
