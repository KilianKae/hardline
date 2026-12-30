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
##            unless the heroes together deal `need` damage first (BREAK). A Warlord that
##            has lost a round makes its LAST STAND: from then on it gathers its other power.
##   WARCRY   helping each other fills `charge`; any hero may spend it, and the hero's own
##            faction decides what happens. It costs no card and no turn.
##   GIFT     once a round a hero may hand a card to another, even after passing.

enum Power { LEVY, ROOTS, CROWS, WALL, CINDER, CROWN, BANNER, VINES, TALONS, VERDICT, COMETS }
## Saved by number: append only.
enum Relic { DRUM, KITCHEN, TOTEM, RINGS, HAMMER, STANDARD, PIGEON, FEATHER,
	WHETSTONE, EMBER, SEAL, PENNANT, RIM, POUCH, HEARTH, LEDGER, STONE }

## A goal for the whole warband in one battle. Kept, it readies the Warcry for the next one.
enum Oath { BREAK, SWIFT, HELP, CRUSH, QUIET, SPARE }

const OATHS := [
	{"name": "Oath of the Hammer", "icon": "bomb"}, {"name": "Oath of Haste", "icon": "hourglass"}, {"name": "Oath of Friends", "icon": "hand"},
	{"name": "Oath of Thunder", "icon": "weather"}, {"name": "Oath of Silence", "icon": "moon"}, {"name": "Oath of Thrift", "icon": "lock"},
]
const POWER_EVERY := 3
## The cards each hero may play in a round, by the size of the warband (-1: any number). In a
## big one a round both sides must win would otherwise go on until every hand is empty.
const ROUND_CARDS := [-1, -1, 6, 5]
const POWER_NAMES := ["Call the Levy", "Deep Roots", "Murder of Crows", "Shield Wall", "Cinderfall", "Hollow Crown",
	"Raise the Banner", "Strangling Vines", "Silver Talons", "Iron Verdict", "Falling Comets"]
const POWER_ICONS := ["blades", "seed", "bird", "shield", "flame", "crown", "up", "seed", "hand", "scales", "flame"]
const CRY_NAMES := ["Burning Charge", "High Tide", "Call of the Wild", "Starlit Oath"]
const CRY_ICONS := ["flame", "wave", "paw", "shield"]
## A blocked hit still wears the Warlord down by this much.
const BLOCK_BREAKS := 2

const RELICS := [
	{"name": "War Drum", "icon": "drum", "text": "The Warcry needs 1 less help."},
	{"name": "Field Kitchen", "icon": "cup", "text": "Every hero starts each battle with 1 more card."},
	{"name": "Wolf Totem", "icon": "paw", "text": "The first unit you play each round arrives with +3."},
	{"name": "Twin Rings", "icon": "merge", "text": "Boosting another hero's unit gives it 1 more."},
	{"name": "Breaker's Hammer", "icon": "anvil", "text": "Enemy powers break with a quarter less damage."},
	{"name": "Old Standard", "icon": "tower", "text": "A Shieldbearer holds your Front as each round begins."},
	{"name": "Carrier Pigeon", "icon": "bird", "text": "Every hero may hand over 2 cards each round."},
	{"name": "Phoenix Feather", "icon": "feather", "text": "Your next defeat costs no life. Then it burns up."},
	{"name": "Whetstone", "icon": "sword", "text": "The first hit your cards deal each turn is 2 harder."},
	{"name": "Ember Urn", "icon": "flame", "text": "When a unit of yours falls, the strongest enemy takes 2."},
	{"name": "Broken Seal", "icon": "lock", "text": "Breaking an enemy power draws every hero a card."},
	{"name": "Black Pennant", "icon": "flag", "text": "After a round you lose, the Warcry is ready."},
	{"name": "Iron Rim", "icon": "shield", "text": "When a Shield of yours blocks a hit, its unit gains 2."},
	{"name": "Acorn Pouch", "icon": "seed", "text": "A Sprout stands in each of your rows as every round begins."},
	{"name": "Warm Hearth", "icon": "campfire", "text": "Your strongest unit stays for the next round, at its printed Power."},
	{"name": "Merchant's Ledger", "icon": "book", "text": "Merchants ask a third less."},
	{"name": "Oath Stone", "icon": "star", "text": "Every oath you keep pays each hero 20 gold."},
]

var heroes := 1
var plays := 1               # the Warlord's cards each turn
var edge := 0                # extra Power of every unit the Warlord plays
var power := -1              # Power it is gathering, or -1 for a foe without any, last stand included
var last_power := -1         # and the one of its last stand
var rage := false            # it makes its last stand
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
var oath := -1
var breaks := 0
var cries := 0
var best_margin := 0         # the heroes' widest lead at the end of a round
var _actor := -1
var _powers_seen := 0
var _hit_by := {}            # enemy uid -> {hero: true}, this turn
var _totem := false
var _whet := false           # the Whetstone has not struck yet this turn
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

## The damage that breaks a power, with what the relics take off.
static func needed(full: int, p_relics: Array) -> int:
	return ceili(full * 0.75) if p_relics.has(Relic.HAMMER) else full

## `foe`: {faction, deck, hand, plays, edge, power, last, need, opening}, from FrontWar.foe().
func muster(factions: Array, decks: Array, foe: Dictionary, p_relics: Array, p_seed: int, extra_cards := 0) -> void:
	heroes = clampi(factions.size(), 1, 4)
	seat_count = heroes + 1
	relics.assign(p_relics)
	plays = int(foe.plays)
	edge = int(foe.edge)
	power = int(foe.power)
	last_power = int(foe.get("last", power))
	if last_power < 0:
		last_power = power
	rage = false
	need = needed(int(foe.need), relics)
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
		var deal := int(foe.hand) if i == heroes else START_HAND + extra_cards + int(has_relic(Relic.KITCHEN))
		var cap := s.hand_cap
		s.hand_cap = maxi(cap, deal)  # what was promised is dealt, even one card too many
		_draw_cards(s, deal, [])
		s.hand_cap = cap
		seats.append(s)
	if has_relic(Relic.STANDARD):
		seats[0].opening.append(FrontCards.C_RIOT_GUARD)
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
	rage = power >= 0 and seats[0].crowns > 0
	power_in = POWER_EVERY
	got = 0
	_totem = has_relic(Relic.TOTEM)
	if has_relic(Relic.PENNANT) and round_no > 1 and int(seats[0].round_powers[-1]) < int(seats[heroes].round_powers[-1]):
		charge = cry_cost()
	seats[0].hexes = [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
	seats[heroes].hexes = [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
	_link()
	for s in seats:
		s.passed = false
		s.done = false
		s.again = false
		s.snared = false
		s.plays_left = ROUND_CARDS[heroes - 1] * (1 if is_hero(s.idx) else heroes) if ROUND_CARDS[heroes - 1] > 0 else -1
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
	if has_relic(Relic.POUCH):
		for r in range(2):
			_actor = -1
			_spawn_unit(seats[0], r, CardInst.new(_next_token_iid, FrontCards.C_TROOPER_TOKEN, 0, true), 3, false, false, [])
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
		_whet = has_relic(Relic.WHETSTONE)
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
			seats[heroes].plays_left = plays if seats[heroes].plays_left < 0 else mini(plays, seats[heroes].plays_left)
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
	if has_relic(Relic.HEARTH):
		for u: Unit in _ranked(0):
			if not u.carryover:
				u.carryover = true
				break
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
	best_margin = maxi(best_margin, ours - theirs)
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

static func oath_goal(o: int, n: int) -> int:
	return [2, 2, 2 * n, [15, 25, 50, 65][clampi(n, 1, 4) - 1], 0, 2 * n][o]

## Alone there are no friends to help.
static func oath_name(o: int, n: int) -> String:
	return "Oath of the Blade" if o == Oath.HELP and n == 1 else str(OATHS[o].name)

static func oath_text(o: int, n: int) -> String:
	var g := oath_goal(o, n)
	return ["Break %d enemy powers" % g, "Win in two rounds", ("Help each other %d times" if n > 1 else "Finish off %d units") % g,
		"Win a round by %d or more" % g, "Win with a single Warcry, or none", ("Win with %d cards left between you" if n > 1 else "Win with %d cards left in hand") % g][o]

func oath_have() -> int:
	match oath:
		Oath.BREAK: return breaks
		Oath.SWIFT: return seats[0].crowns
		Oath.HELP: return int(deeds[0].kills) if heroes == 1 else deeds.reduce(func(sum: int, d: Dictionary) -> int: return sum + int(d.helped), 0)
		Oath.CRUSH: return best_margin
		Oath.SPARE: return range(heroes).map(func(i: int) -> int: return seats[i].hand_insts.size()).reduce(func(a: int, b: int) -> int: return a + b, 0)
	return 0

## It can no longer be kept in this battle.
func oath_lost() -> bool:
	return oath == Oath.SWIFT and (round_no > 2 or round_over and seats[0].crowns < round_no) or oath == Oath.QUIET and cries > 1

func oath_kept() -> bool:
	return oath >= 0 and match_over and heroes_won() and not oath_lost() and oath_have() >= oath_goal(oath, heroes)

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

func _strike_unit(by_seat: int, target_seat: int, u: Unit, amount: int, queue: Array, events: Array) -> bool:
	if _whet and u != null and _why == "card" and is_hero(_actor) and target_seat == heroes:
		_whet = false
		amount += 2
	var held := u != null and u.shield
	var fell := super._strike_unit(by_seat, target_seat, u, amount, queue, events)
	if held and is_hero(target_seat) and has_relic(Relic.RIM):
		_from_relic(func() -> void: _buff_unit(seats[target_seat], u, 2, events))
	return fell

func _destroy_unit(seat_idx: int, u: Unit, by_seat: int, queue: Array, events: Array) -> void:
	var stood: bool = u in seats[seat_idx].rows[u.row]
	super._destroy_unit(seat_idx, u, by_seat, queue, events)
	if stood and is_hero(seat_idx) and has_relic(Relic.EMBER):
		var top := _ranked(heroes)
		if not top.is_empty():
			_from_relic(func() -> void: _strike_unit(0, heroes, top[0], 2, queue, events))

## What a relic does is nobody's card: no other relic adds to it.
func _from_relic(what: Callable) -> void:
	var why := _why
	var src := _src
	_why = "relic"
	_src = -1
	what.call()
	_why = why
	_src = src

## A unit's last effect belongs to the hero who played it.
func _trigger_last_wish(s: Seat, u: Unit, queue: Array, events: Array) -> void:
	super._trigger_last_wish(seats[u.owner] if is_hero(s.idx) and is_hero(u.owner) else s, u, queue, events)

# --- Working together ----------------------------------------------------------------------

## What a hero's card did for the team: deeds, Warcry charge, and wear on the Warlord.
func _tally(hero: int, events: Array) -> void:
	var deed := deeds[hero]
	var helped := 0
	var cared := false
	var fresh := {}  # what this card brought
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
					# Alone there is nobody to help: a kill has to do, or looking after another unit.
					if heroes == 1 or by.keys().any(func(h: int) -> bool: return h != hero):
						helped = 1
			Ev.BUFF, Ev.SHIELD:
				if not on_foe:
					deed.power += int(ev.get("amount", 2))
					var u := _find_unit(0, uid)
					if u != null and u.owner != hero:
						helped = 1
					cared = cared or not fresh.has(uid) and str(ev.get("why", "card")) == "card"
			Ev.SUMMON:
				if not on_foe:
					deed.power += int(ev.power)
					fresh[uid] = true
	if helped > 0:
		deed.helped += 1
	if helped > 0 or heroes == 1 and cared:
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
		events.append({"ev": Ev.BREAK, "seat": heroes, "by_seat": hero, "power": next_power()})
		got = 0
		power_in = POWER_EVERY + (0 if enemy_turn else 1)
		_powers_seen += 1
		breaks += 1
		_gain(mini(2, heroes))  # alone, two would nearly fill it
		if has_relic(Relic.SEAL):
			for i in range(heroes):
				var drawn := _draw_cards(seats[i], 1, events)
				if drawn > 0:
					events.append({"ev": Ev.DRAW, "seat": i, "count": drawn})
		if is_hero(hero):
			deeds[hero].broke += 1

func can_cry(hero: int) -> bool:
	return is_hero(hero) and not enemy_turn and not round_over and not match_over and charge >= cry_cost()

static func cry_text(faction: int, n: int) -> String:
	return ["Deal 3 to the %d strongest enemies." % (2 + n), "Every hero draws a card." if n > 1 else "Draw 2 cards.",
		"+4 to your %d weakest units." % (3 + n), "Shield and +3 to %d of your units." % (2 + n)][faction]

## A hero spends the charge. No card, no turn: whoever fits the moment calls it.
func warcry(hero: int) -> Dictionary:
	if not can_cry(hero):
		return {"ok": false, "events": []}
	var s := seats[hero]
	var events: Array = [{"ev": Ev.CRY, "seat": hero, "faction": s.faction}]
	charge = 0
	cries += 1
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
				var drawn := _draw_cards(seats[i], 1 if heroes > 1 else 2, events)
				if drawn > 0:
					events.append({"ev": Ev.DRAW, "seat": i, "count": drawn})
		2:
			var list := _ranked(0)
			list.reverse()
			for u: Unit in list.slice(0, n + 1):
				_buff_unit(s, u, 4, events)
		3:
			var list := _ranked(0)
			list.sort_custom(func(a: Unit, b: Unit) -> bool: return not a.shield and b.shield)
			for u: Unit in list.slice(0, n):
				if not u.shield:
					u.shield = true
					events.append({"ev": Ev.SHIELD, "seat": hero, "uid": u.uid, "why": "cry"})
				_buff_unit(s, u, 3, events)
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
	if power < 0:
		return -1
	var p := last_power if rage else power
	if p != Power.CROWN:
		return p
	return ([Power.VERDICT, Power.COMETS, Power.TALONS] if rage else [Power.WALL, Power.CINDER, Power.LEVY])[_powers_seen % 3]

static func power_text(p: int, n: int) -> String:
	if p < 0:
		return ""
	return ["%d Squire%s the enemy Front" % [levy(n), " joins" if levy(n) == 1 else "s join"], "+4 to %d enemy units" % (1 + n),
		"3 damage to your %d strongest units" % (1 + n), "Shield and +2 for %d enemy units" % (1 + n),
		"3 damage to every unit in your fullest row", "",
		"+2 to every enemy unit", "Halves your strongest unit in each row",
		"Takes %d Power from your strongest unit" % talons(n), "2 damage to every unit you have, and it breaks Shields",
		"6 damage to your %d strongest units" % comets(n)][p]

static func levy(n: int) -> int:
	return [2, 3, 4, 5][clampi(n, 1, 4) - 1]

static func talons(n: int) -> int:
	return 3 + 2 * n

static func comets(n: int) -> int:
	return 1 + ceili(n / 2.0)

## The heroes' units the gathering power will hit as things stand: uid -> damage.
func threatened() -> Dictionary:
	var out := {}
	if power < 0 or seats[heroes].passed:
		return out
	match next_power():
		Power.CROWS:
			for u: Unit in _ranked(0).slice(0, 1 + heroes):
				out[u.uid] = 3
		Power.CINDER:
			for u: Unit in seats[0].rows[fullest_row()]:
				out[u.uid] = 3
		Power.VINES:
			for row: Array in seats[0].rows:
				var top: Unit = null
				for u: Unit in row:
					if top == null or u.power > top.power:
						top = u
				if top != null:
					out[top.uid] = ceili(top.power / 2.0)
		Power.TALONS:
			for u: Unit in _ranked(0).slice(0, 1):
				out[u.uid] = talons(heroes)
		Power.VERDICT:
			for u: Unit in _ranked(0):
				out[u.uid] = 2
		Power.COMETS:
			for u: Unit in _ranked(0).slice(0, comets(heroes)):
				out[u.uid] = 6
	return out

## The heroes' row with the most units: Cinderfall goes there.
func fullest_row() -> int:
	var a: int = seats[0].rows[0].size()
	var b: int = seats[0].rows[1].size()
	return (0 if row_power(0, 0) >= row_power(0, 1) else 1) if a == b else (0 if a > b else 1)

func _unleash(events: Array) -> void:
	var p := next_power()
	var hits := threatened()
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
				_buff_unit(s, u, 4, events)
		Power.BANNER:
			for u: Unit in _ranked(heroes):
				_buff_unit(s, u, 2, events)
		Power.WALL:
			var list := _ranked(heroes)
			list.sort_custom(func(a: Unit, b: Unit) -> bool: return not a.shield and b.shield)
			for u: Unit in list.slice(0, n):
				if not u.shield:
					u.shield = true
					events.append({"ev": Ev.SHIELD, "seat": heroes, "uid": u.uid, "why": "power"})
				_buff_unit(s, u, 2, events)
		_:
			for uid: int in hits:
				var u := _find_unit(0, uid)
				if u == null:
					continue
				var had := u.power
				_strike_unit(heroes, 0, u, hits[uid], q, events)
				var best := _ranked(heroes)
				if p == Power.TALONS and u.power < had and not best.is_empty():
					_buff_unit(s, best[0], had - u.power, events)
	if not q.is_empty():
		_drain_queue(q, events)
	_why = "card"

# --- Copies and the wire -----------------------------------------------------------------------

func _blank() -> FrontSim:
	return FrontWarband.new()

func clone() -> FrontSim:
	return _hand_on(super.clone())

func what_if(c: FrontSim) -> FrontSim:
	return _hand_on(super.what_if(c))

func _hand_on(to: FrontSim) -> FrontSim:
	var c := to as FrontWarband
	c.heroes = heroes
	c.plays = plays
	c.edge = edge
	c.relics = relics
	c._totem = _totem
	c._whet = _whet
	c._actor = _actor
	c._link()
	return c

func public_state() -> Dictionary:
	var st := super.public_state()
	for i in range(1, heroes):
		st.seats[i].rows = [[], []]  # the first hero's row says it all
	st["war"] = {
		"heroes": heroes, "enemy_turn": enemy_turn, "enemy_left": enemy_left, "turn": war_turn,
		"plays": plays, "edge": edge, "power": next_power(), "power_in": power_in, "need": need, "got": got,
		"charge": charge, "cry_cost": cry_cost(), "acted": acted.duplicate(), "gifts": gifts.duplicate(),
		"relics": relics.duplicate(), "totem": _totem, "whet": _whet, "rage": rage, "oath": oath, "oath_have": oath_have(), "oath_lost": oath_lost(), "oath_kept": oath_kept(), "threat": threatened(), "deeds": deeds.duplicate(true),
	}
	return st

func read_public(state: Dictionary, my_seat: int, hand_ids: Array, discard_ids: Array) -> void:
	super.read_public(state, my_seat, hand_ids, discard_ids)
	var w: Dictionary = state.war
	heroes = int(w.heroes)
	relics.assign(w.relics)
	_totem = bool(w.totem)
	_whet = bool(w.whet)
	# Who played each unit matters to the Twin Rings and to resting bears.
	for ud: Dictionary in state.seats[0].rows[0] + state.seats[0].rows[1]:
		_find_unit(0, int(ud.uid)).owner = int(ud.owner)
	_link()
