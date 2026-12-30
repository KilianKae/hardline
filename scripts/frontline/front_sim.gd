class_name FrontSim
extends RefCounted
## Pure deterministic card-game rules engine for Frontline (2, 4, 6 or 8 players).
## Every round is a set of separate 1v1 duels: each seat faces one foe (`foes`), with a new
## foe every round at a bigger table. Duels run side by side, each with its own turns; a
## card never reaches past the duel it is played in.
## Architecture (per card-game skill):
## - Every card instance has a unique `iid` and lives in EXACTLY ONE zone
##   (DECK, HAND, LIMBO, BOARD_FRONT, BOARD_BACK, DISCARD).
## - Playing a card validates cost & legality FIRST, moves it to LIMBO while
##   resolving its data-driven `ops` through ONE FIFO resolution queue capped
##   at MAX_QUEUE_DEPTH (100), then moves remaining non-board cards to DISCARD.
## - Dedicated seeded Fisher-Yates RNG; deterministic `state_hash()` for replays.

const START_HAND := 8
const HAND_CAP := 10
const ROUND_DRAW := 1
## Between rounds everyone also takes one of these cards; whoever lost the round sees more.
const DRAFT_CARDS := 3
const DRAFT_CARDS_LOSER := 4
## Too slow to be worth a pick: they pay off over a whole round, and late rounds are short.
const DRAFT_NEVER := [FrontCards.C_NAPALM, FrontCards.C_HASTE_PAD]
const MAX_MULLIGAN := 2
const START_ENERGY := 0
const MAX_ENERGY := 0
const MAX_ROUNDS := 3
const DUEL_WIN_CROWNS := 2
const MAX_QUEUE_DEPTH := 100
## Limits on what grows every turn.
const ENT_GROWTH := 3
const DRUID_ALLIES := 2
const DRUID_TOTAL := 6  # and this much in all: it gave 2 a turn for as long as it stood
const SEED_GROWTH := 11
const REST_MAX := 6
const WILDFIRE_DMG := 1
const HARMFUL_HEXES := [FrontCards.Hex.NAPALM, FrontCards.Hex.EMP]
const HELPFUL_HEXES := [FrontCards.Hex.HASTE, FrontCards.Hex.FORTIFY]

## Kept for backward-compatible state dict; pure Gwent mode uses NONE (no hidden rule surprises).
enum Mod { NONE }
const MOD_NAMES := [""]
const MOD_DESCS := [""]

enum Ev {
	PLAY, PASS, DAMAGE, DESTROY, BUFF, SHIELD, HEX, SUMMON,
	DRAW, BOUNCE, STEAL, CANCEL, MARK, BURN, ROUND_END, MATCH_END,
	MORPH, MOVE, MERGE, TAKE, SNARE, KEEP, BELL,
	POWER, BREAK, CRY, GIFT,  # co-op Conquest (FrontWarband)
}

## Unique card instance (lives in exactly one zone at all times).
class CardInst:
	var iid := 0        # unique across the whole match
	var card_id := 0    # FrontCards definition id
	var home_seat := 0  # original deck owner (for discard/bounce conservation)
	var is_token := false

	func _init(p_iid: int, p_cid: int, p_home: int, p_token: bool = false) -> void:
		iid = p_iid
		card_id = p_cid
		home_seat = p_home
		is_token = p_token

class Unit:
	var uid := 0
	var inst: CardInst
	var card_id := 0
	var owner := 0       # current board controller
	var row := 0
	var base_power := 0
	var power := 0
	var shield := false
	var carryover := false
	var marked := false
	var ward := false
	var timer := 0       # my turns until it hatches
	var given := 0       # Power it has handed out so far (Archdruid)
	var keep := 0        # Power it starts the next round with (0: its printed Power)

	func copy() -> Unit:
		var c := Unit.new()
		c.uid = uid
		c.inst = inst
		c.card_id = card_id
		c.owner = owner
		c.row = row
		c.base_power = base_power
		c.power = power
		c.shield = shield
		c.carryover = carryover
		c.marked = marked
		c.ward = ward
		c.timer = timer
		c.given = given
		c.keep = keep
		return c

	func to_dict() -> Dictionary:
		return {
			"uid": uid, "iid": inst.iid if inst != null else 0,
			"id": card_id, "owner": owner, "row": row,
			"base": base_power, "power": power, "shield": shield,
			"carry": carryover, "marked": marked, "ward": ward, "timer": timer, "given": given, "keep": keep,
		}

class Seat:
	var idx := 0
	var faction := 0
	var hand_cap := HAND_CAP
	var deck_insts: Array[CardInst] = []
	var hand_insts: Array[CardInst] = []
	var limbo_insts: Array[CardInst] = []
	var discard_insts: Array[CardInst] = []
	var rows: Array = [[], []]  # Array of Unit per row (0 Front, 1 Back)
	var hexes := [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
	var energy := START_ENERGY
	var passed := false
	var mulligan_done := false
	var rerolls_left := MAX_MULLIGAN
	var crowns := 0
	var margin := 0      # own Power minus the foes', over the match
	var round_powers: Array[int] = []
	var late_wins := 0   # rounds won as bits, later rounds worth more
	var opening: Array[int] = []  # units that stand on the board as every round begins
	var offer: Array[int] = []  # card ids to pick one from, between rounds
	var step := 0     # counts this seat's duel's actions, to refuse stale plays
	var done := false # its duel this round is decided
	var again := false    # plays another card before the foe's turn
	var snared := false   # its next own unit arrives with 1 Power
	var plays_left := -1  # cards it may still play this round (-1: any number)
	var lent := false     # both piles are another table's (what_if): copy before changing them

	## Compatibility getters returning card_id arrays (for UI/bots/wire).
	var hand: Array[int]:
		get:
			var out: Array[int] = []
			for c in hand_insts:
				out.append(c.card_id)
			return out
	var deck: Array[int]:
		get:
			var out: Array[int] = []
			for c in deck_insts:
				out.append(c.card_id)
			return out
	var discard: Array[int]:
		get:
			var out: Array[int] = []
			for c in discard_insts:
				out.append(c.card_id)
			return out

var seat_count := 2
var seats: Array[Seat] = []
var round_no := 0
var round_mod := Mod.NONE
var step_no := 0
## Seat -> the seat it fights this round, and the seat to act in that duel.
var foes: Array[int] = []
var turns: Array[int] = []
var pairings: Array = []   # one `foes` list per round
## The seat to act in seat 0's duel (the only one at a table for two).
var turn_seat: int:
	get:
		return turns[0] if not turns.is_empty() else 0
	set(v):
		turns[0] = v
		turns[foes[0]] = v
var match_over := false
var round_over := false
var depth_cap_hits := 0
var last_depth_log := ""
## Optional test hook for verifying trigger-loop depth capping: Array of Callables(seat_idx, card_id, sim, queue)
var on_draw_hooks: Array[Callable] = []

## Why the next effect happens and which unit causes it, stamped on the events so the
## table can show it: card, bloom, wildfire, turret, grow, druid, explode, decoy.
var _why := "card"
var _src := -1
var _next_iid := 1
var _initial_card_count := 0
var _next_token_iid := 100000
var _next_uid := 1
var _rng := RandomNumberGenerator.new()
var _spare: Array[Unit] = []   # units of a what_if table, used again for the next try

## `decks` replaces a seat's standard deck with a list of card ids (Conquest).
func setup(p_seats: int, factions: Array, p_seed: int = 0, decks: Array = []) -> void:
	seat_count = even_seats(p_seats)
	_rng.seed = p_seed if p_seed != 0 else randi()
	seats.clear()
	round_no = 0
	step_no = 0
	match_over = false
	round_over = false
	depth_cap_hits = 0
	last_depth_log = ""
	_next_iid = 1
	_next_token_iid = 100000
	_next_uid = 1
	for i in range(seat_count):
		var s := Seat.new()
		s.idx = i
		s.faction = clampi(int(factions[i]) if i < factions.size() else (i % 4), 0, 3)
		for cid: int in (decks[i] if i < decks.size() else FrontCards.build_deck(s.faction)):
			s.deck_insts.append(CardInst.new(_next_iid, cid, i, false))
			_next_iid += 1
		shuffle_array(s.deck_insts, _rng)
		_draw_cards(s, START_HAND, [])
		seats.append(s)
	_initial_card_count = _next_iid - 1
	_make_pairings()
	foes.assign(pairings[0])
	turns.clear()
	for i in range(seat_count):
		turns.append(mini(i, foes[i]))

## Everyone needs a foe: an odd table gets one more seat.
static func even_seats(n: int) -> int:
	n = clampi(n, 2, 8)
	return n + n % 2

## A round robin over shuffled seats: nobody meets the same foe twice in a match of
## MAX_ROUNDS rounds (from four seats up).
func _make_pairings() -> void:
	pairings.clear()
	var ring: Array = range(seat_count)
	if seat_count > 2:
		shuffle_array(ring, _rng)
	for _r in range(MAX_ROUNDS):
		var f := []
		f.resize(seat_count)
		for i in range(seat_count / 2):
			f[ring[i]] = ring[seat_count - 1 - i]
			f[ring[seat_count - 1 - i]] = ring[i]
		pairings.append(f)
		ring.insert(1, ring.pop_back())  # the first stays, the rest move round

## Seeded Fisher-Yates shuffle (inclusive upper bound 0..i).
static func shuffle_array(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

## Test helper: directly set a seat's hand to specific card_ids while conserving all deck iids.
func force_hand_for_test(seat_idx: int, desired_cids: Array[int]) -> void:
	var s := seats[seat_idx]
	# Return current hand to deck first
	while not s.hand_insts.is_empty():
		s.deck_insts.append(s.hand_insts.pop_back())
	for cid in desired_cids:
		var found := -1
		for i in range(s.deck_insts.size()):
			if s.deck_insts[i].card_id == cid:
				found = i
				break
		if found >= 0:
			var inst := s.deck_insts[found]
			s.deck_insts.remove_at(found)
			s.hand_insts.append(inst)

## Draws `count` cards for `s` (reshuffling discard if draw pile empty, burning over HAND_CAP).
func _draw_cards(s: Seat, count: int, events: Array, queue: Array = []) -> int:
	var drawn := 0
	_own_piles(s)
	for _i in range(count):
		if s.deck_insts.is_empty():
			if s.discard_insts.is_empty():
				break
			while not s.discard_insts.is_empty():
				s.deck_insts.append(s.discard_insts.pop_back())
			shuffle_array(s.deck_insts, _rng)
		var inst: CardInst = s.deck_insts.pop_back()
		if s.hand_insts.size() >= s.hand_cap:
			s.discard_insts.append(inst)
			events.append({"ev": Ev.BURN, "seat": s.idx, "card_id": inst.card_id})
			for hook in on_draw_hooks:
				hook.call(s.idx, inst.card_id, self, queue)
		else:
			s.hand_insts.append(inst)
			drawn += 1
			for hook in on_draw_hooks:
				hook.call(s.idx, inst.card_id, self, queue)
	return drawn

## Inline Turn-1 Reroll: swap one card at `hand_idx` back into deck and draw a new one.
func reroll_card(seat_idx: int, hand_idx: int) -> bool:
	if round_no != 1 or round_over or match_over:
		return false
	if seat_idx < 0 or seat_idx >= seat_count:
		return false
	var s := seats[seat_idx]
	if s.passed or s.rerolls_left <= 0 or hand_idx < 0 or hand_idx >= s.hand_insts.size() or s.deck_insts.is_empty():
		return false
	var inst := s.hand_insts[hand_idx]
	s.hand_insts.remove_at(hand_idx)
	s.deck_insts.append(inst)
	shuffle_array(s.deck_insts, _rng)
	s.hand_insts.insert(hand_idx, s.deck_insts.pop_back())
	s.rerolls_left -= 1
	return true

## Opening Mulligan: swap up to MAX_MULLIGAN cards back into deck and redraw.
func apply_mulligan(seat_idx: int, mask: int) -> bool:
	if seat_idx < 0 or seat_idx >= seat_count:
		return false
	var s := seats[seat_idx]
	if s.mulligan_done:
		return false
	var indices: Array[int] = []
	for i in range(s.hand_insts.size()):
		if (mask & (1 << i)) != 0 and indices.size() < MAX_MULLIGAN:
			indices.append(i)
	if not indices.is_empty():
		var returned: Array[CardInst] = []
		for i in range(indices.size() - 1, -1, -1):
			var idx := indices[i]
			returned.append(s.hand_insts[idx])
			s.hand_insts.remove_at(idx)
		for inst in returned:
			s.deck_insts.append(inst)
		shuffle_array(s.deck_insts, _rng)
		_draw_cards(s, returned.size(), [])
	s.mulligan_done = true
	return true

func all_mulligan_done() -> bool:
	for s in seats:
		if not s.mulligan_done:
			return false
	return true

## The round is over and another follows: puts cards from all four decks in front of every
## seat: always one of its own faction, and one of its faction's specials it does not have.
func make_offers() -> void:
	var all := FrontCards.all_ids().filter(func(id: int) -> bool: return not id in DRAFT_NEVER)
	for s in seats:
		var lost := int(s.round_powers[-1]) < int(seats[foes[s.idx]].round_powers[-1])
		var own := all.filter(func(id: int) -> bool: return int(FrontCards.get_card(id).faction) == s.faction and not FrontCards.is_special(id))
		s.offer.assign([own[_rng.randi_range(0, own.size() - 1)]])
		var special := FrontCards.specials(s.faction).filter(func(id: int) -> bool: return not _owns(s, id))
		if not special.is_empty():
			s.offer.append(special[_rng.randi_range(0, special.size() - 1)])
		var pool := all.duplicate()
		shuffle_array(pool, _rng)
		for id: int in pool:
			if s.offer.size() >= (DRAFT_CARDS_LOSER if lost else DRAFT_CARDS):
				break
			if not s.offer.has(id) and not FrontCards.is_special(id):
				s.offer.append(id)
		shuffle_array(s.offer, _rng)

## True if this card, upgraded or not, came from the seat's own deck, wherever it is now.
func _owns(s: Seat, id: int) -> bool:
	var insts: Array = []
	for x in seats:
		insts += x.deck_insts + x.hand_insts + x.discard_insts
		for u: Unit in (x.rows[0] + x.rows[1] if _has_board(x.idx) else []):
			insts.append(u.inst)
	return insts.any(func(c: CardInst) -> bool: return c.home_seat == s.idx and FrontCards.base(c.card_id) == id)

## Takes one offered card for the rest of the match: a new card in hand, or at the bottom
## of the deck if the hand is full.
func pick_draft(seat_idx: int, idx: int) -> bool:
	var s := seats[seat_idx]
	if idx < 0 or idx >= s.offer.size():
		return false
	_initial_card_count += 1
	var inst := CardInst.new(_initial_card_count, s.offer[idx], seat_idx)
	if s.hand_insts.size() < s.hand_cap:
		s.hand_insts.append(inst)
	else:
		s.deck_insts.insert(0, inst)
	s.offer.clear()
	return true

func all_drafted() -> bool:
	return seats.all(func(s: Seat) -> bool: return s.offer.is_empty())

## Begin next round (1..3): keep Carryover (KEEP) units, return others to home discard,
## draw ROUND_DRAW before Rounds 2 & 3 (pure Gwent card economy — NO Mana!). Having the last
## word is worth a lot, so chance decides who leads, and in a 1v1 the last round's winner.
func start_round() -> Array:
	var events: Array = []
	round_no += 1
	round_over = false
	step_no += 1
	foes.assign(pairings[(round_no - 1) % pairings.size()])
	round_mod = Mod.NONE
	for s in seats:
		s.passed = false
		s.done = false
		s.again = false
		s.snared = false
		s.plays_left = -1
		s.step += 1
		s.energy = 0
		s.hexes = [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
		if round_no > 1:
			for r in range(2):
				var kept: Array = []
				for u: Unit in s.rows[r]:
					if u.carryover:
						u.power = u.keep if u.keep > 0 else u.base_power
						u.keep = 0
						u.carryover = false  # Resilience lasts one round transition
						u.marked = false
						kept.append(u)
					else:
						_retire_unit_inst(u)
				s.rows[r] = kept
			var drawn := _draw_cards(s, ROUND_DRAW, events)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn})
	for s in seats:
		for id in s.opening:
			var d := FrontCards.get_card(id)
			_spawn_unit(s, int(d.row), CardInst.new(_next_token_iid, id, s.idx, true), int(d.power), bool((d.ops as Array)[0].get("shield", false)), false, [])
			_next_token_iid += 1
	for i in range(seat_count):
		if i < foes[i]:
			var first: int = [i, foes[i]][_rng.randi_range(0, 1)]
			if seat_count == 2 and round_no > 1 and seats[0].round_powers[-1] != seats[1].round_powers[-1]:
				first = 0 if seats[0].round_powers[-1] > seats[1].round_powers[-1] else 1
			turns[i] = first
			turns[foes[i]] = first
	return events

func _retire_unit_inst(u: Unit) -> void:
	if u.inst != null and not u.inst.is_token:
		_own_piles(seats[u.inst.home_seat])
		seats[u.inst.home_seat].discard_insts.append(u.inst)

func _turn_energy() -> int:
	return 0

# --- Fixed-order Scoring Pipeline --------------------------------------------------------

func unit_effective_power(s: Seat, u: Unit) -> int:
	var p := u.power
	var hex: int = s.hexes[u.row]
	if hex == FrontCards.Hex.EMP:
		p = maxi(1, p - 2)
	elif hex == FrontCards.Hex.FORTIFY and u.shield:
		p += 2
	return maxi(0, p)

func row_power(seat_idx: int, row: int) -> int:
	if seat_idx < 0 or seat_idx >= seat_count:
		return 0
	var s := seats[seat_idx]
	var total := 0
	var hex: int = s.hexes[row]
	if hex != FrontCards.Hex.EMP and hex != FrontCards.Hex.FORTIFY:
		for u: Unit in s.rows[row]:
			if u.power > 0:
				total += u.power
		return total
	for u: Unit in s.rows[row]:
		total += unit_effective_power(s, u)
	return total

func seat_power(seat_idx: int) -> int:
	return row_power(seat_idx, 0) + row_power(seat_idx, 1)

## My lead over my foe.
func lead(seat_idx: int) -> int:
	return seat_power(seat_idx) - seat_power(foes[seat_idx])

## The two seats of `seat_idx`'s duel, in seat order.
func _duel(seat_idx: int) -> Array[Seat]:
	var a := mini(seat_idx, foes[seat_idx])
	return [seats[a], seats[foes[a]]]

## False for a seat that stands on another seat's rows (FrontWarband), so that walks over
## every board count each unit once.
func _has_board(_seat_idx: int) -> bool:
	return true

## True if two rounds win: two sides, however many play on them.
func best_of() -> bool:
	return seat_count == 2

func all_passed() -> bool:
	for s in seats:
		if not s.passed:
			return false
	return true

func can_play_any(seat_idx: int) -> bool:
	var s := seats[seat_idx]
	if s.passed:
		return false
	for inst in s.hand_insts:
		var def := FrontCards.get_card(inst.card_id)
		if not def.is_empty() and int(def.cost) <= s.energy:
			return true
	return false

func is_legal_action(seat_idx: int, card_idx: int, row: int, target_seat: int, _target_uid: int) -> bool:
	if round_over or match_over or seat_idx < 0 or seat_idx >= seat_count:
		return false
	var s := seats[seat_idx]
	if s.passed:
		return false
	if s.done or turns[seat_idx] != seat_idx:
		return false
	if card_idx == -1:
		return true
	if card_idx < 0 or card_idx >= s.hand_insts.size():
		return false
	var def := FrontCards.get_card(s.hand_insts[card_idx].card_id)
	if def.is_empty() or int(def.cost) > s.energy:
		return false
	if row < 0 or row > 1:
		return false
	if int(def.kind) == FrontCards.Kind.UNIT and int(def.row) != FrontCards.Row.ANY and int(def.row) != row:
		return false
	if target_seat >= seat_count:
		return false
	return true

# --- Action Submission & Data-Driven Queue Resolution ------------------------------------

## One action in `seat_idx`'s duel; the other duels do not notice.
func submit_action(seat_idx: int, card_idx: int, row: int, target_seat: int, target_uid: int) -> Dictionary:
	if not is_legal_action(seat_idx, card_idx, row, target_seat, target_uid):
		return {"ok": false, "events": []}
	var events: Array = []
	var s := seats[seat_idx]
	var foe := seats[foes[seat_idx]]
	var again := false
	if card_idx == -1:
		_pass(s, events)
	else:
		s.again = false
		_execute_play({
			"seat": seat_idx, "row": clampi(row, 0, 1), "target_seat": target_seat,
			"target_uid": target_uid, "inst": s.hand_insts[card_idx],
		}, events)
		s.plays_left = maxi(-1, s.plays_left - 1)
		again = s.again and not s.passed and s.plays_left != 0 and not s.hand_insts.is_empty()
		if not again:
			_end_of_turn_triggers(s, events)
		if not s.passed and (s.plays_left == 0 or s.hand_insts.is_empty()):
			_pass(s, events)
	s.again = again
	var next := s.idx if foe.passed or again else foe.idx
	step_no += 1
	for x: Seat in [s, foe]:
		x.step += 1
		turns[x.idx] = next
	if s.passed and foe.passed:
		_finish_duel(seat_idx, events)
	return {"ok": true, "events": events}

## No more cards from this seat this round. Resting units grow with the cards it saved.
func _pass(s: Seat, events: Array) -> void:
	s.passed = true
	events.append({"ev": Ev.PASS, "seat": s.idx})
	for u: Unit in _resting(s):
		_why = "rest"
		_src = u.uid
		_buff_unit(s, u, mini(REST_MAX, s.hand_insts.size()), events)

func _resting(s: Seat) -> Array:
	return (s.rows[0] + s.rows[1]).filter(func(u: Unit) -> bool: return FrontCards.base(u.card_id) == FrontCards.C_BEAR)

## The Power this seat gains by passing now.
func pass_gain(seat_idx: int) -> int:
	var s := seats[seat_idx]
	return 0 if s.passed else _resting(s).size() * mini(REST_MAX, s.hand_insts.size())

## Pattern 1: Pay cost, move exact instance from HAND -> LIMBO, run op queue,
## then move remaining LIMBO instance -> owner DISCARD.
func _execute_play(act: Dictionary, events: Array) -> void:
	var s := seats[int(act.seat)]
	var inst: CardInst = act.inst
	var hand_pos := s.hand_insts.find(inst)
	if hand_pos == -1:
		return
	var def := FrontCards.get_card(inst.card_id)
	if int(def.cost) > s.energy:
		return
	s.energy -= int(def.cost)
	# Move HAND -> LIMBO (prevents draw ops from reshuffling the resolving card).
	s.hand_insts.remove_at(hand_pos)
	s.limbo_insts.append(inst)

	var row := int(act.row)
	var t_seat := foes[s.idx]
	var t_uid := int(act.target_uid)
	events.append({
		"ev": Ev.PLAY, "seat": s.idx, "card_id": inst.card_id, "row": row,
		"target_seat": t_seat, "target_uid": t_uid,
	})

	# Jammer / Rune Ward check on hostile spells.
	if int(def.kind) == FrontCards.Kind.SPELL and int(def.target) in [FrontCards.Tgt.RIVAL_UNIT, FrontCards.Tgt.RIVAL_FRONT, FrontCards.Tgt.RIVAL_ROW]:
		var target_r := row
		if int(def.target) in [FrontCards.Tgt.RIVAL_UNIT, FrontCards.Tgt.RIVAL_FRONT]:
			# No pick (or a stale one) falls back to the same unit the strike will hit.
			var tu := _aim(t_seat, t_uid, FrontCards.Row.FRONT if int(def.target) == FrontCards.Tgt.RIVAL_FRONT else -1)
			if tu != null:
				target_r = tu.row
		if _consume_jammer(t_seat, target_r, s.idx, inst.card_id, events):
			_finish_limbo(s, inst)
			return

	# Push card's data-driven ops into the FIFO resolution queue and drain it.
	var ctx := {
		"seat": s.idx, "inst": inst, "def": def, "row": row,
		"t_seat": t_seat, "t_uid": t_uid, "deployed_unit": null,
	}
	var queue: Array = []
	for op_dict: Dictionary in (def.ops as Array):
		queue.append({"op": op_dict, "ctx": ctx})
	_drain_queue(queue, events)
	_finish_limbo(s, inst)

## Drains the FIFO resolution queue with MAX_QUEUE_DEPTH protection against infinite loops.
func _drain_queue(queue: Array, events: Array) -> void:
	var steps := 0
	while not queue.is_empty():
		steps += 1
		if steps > MAX_QUEUE_DEPTH:
			depth_cap_hits += 1
			last_depth_log = "[FrontSim] resolution depth cap (%d) reached; halting trigger loop" % MAX_QUEUE_DEPTH
			print(last_depth_log)
			queue.clear()
			return
		var item: Dictionary = queue.pop_front()
		_exec_op(item.op, item.ctx, queue, events)

func _finish_limbo(s: Seat, inst: CardInst) -> void:
	var idx := s.limbo_insts.find(inst)
	if idx >= 0:
		s.limbo_insts.remove_at(idx)
		_own_piles(seats[inst.home_seat])
		seats[inst.home_seat].discard_insts.append(inst)

## Single data-driven effect op interpreter.
func _exec_op(op_d: Dictionary, ctx: Dictionary, queue: Array, events: Array) -> void:
	var s := seats[int(ctx.seat)]
	var inst: CardInst = ctx.inst
	var def: Dictionary = ctx.def
	var t_seat := int(ctx.t_seat)
	var t_uid := int(ctx.t_uid)
	var row := int(ctx.row)
	_why = "card"
	_src = (ctx.deployed_unit as Unit).uid if ctx.deployed_unit != null else -1

	match int(op_d.op):
		FrontCards.Op.DEPLOY:
			var r := int(op_d.get("row", row))
			var had_front: bool = not (s.rows[FrontCards.Row.FRONT] as Array).is_empty()
			s.limbo_insts.erase(inst)
			var u := _spawn_unit(s, r, inst, int(def.power),
				bool(op_d.get("shield", false)), bool(op_d.get("carryover", false)), events, bool(op_d.get("ward", false)))
			ctx.deployed_unit = u
			u.timer = int(op_d.get("timer", 0))
			if s.snared:
				s.snared = false
				_why = "snare"
				_src = -1
				var lost := maxi(0, u.base_power - 1)
				u.power -= lost
				if lost > 0:
					events.append({"ev": Ev.DAMAGE, "seat": s.idx, "uid": u.uid, "amount": lost, "by_seat": t_seat, "blocked": false, "why": _why, "src": -1})
				_why = "card"
			var fb := int(op_d.get("if_front_ally_buff", 0))
			if fb > 0 and had_front:
				_buff_unit(s, u, fb, events)

		FrontCards.Op.DEPLOY_SPY:
			if t_seat >= 0:
				s.limbo_insts.erase(inst)
				var u := _spawn_unit(seats[t_seat], int(op_d.get("row", FrontCards.Row.BACK)), inst, int(def.power), false, false, events)
				ctx.deployed_unit = u

		FrontCards.Op.STRIKE:
			var pref_r := FrontCards.Row.FRONT if str(op_d.get("scope", "any")) == "front" else -1
			var target := _aim(t_seat, t_uid, pref_r)
			var dmg := int(op_d.dmg)
			if bool(op_d.get("per_front", false)):
				dmg = mini(dmg, (s.rows[FrontCards.Row.FRONT] as Array).size())
			var before := target.power if target != null else 0
			var killed := _strike_unit(s.idx, t_seat, target, dmg, queue, events)
			if bool(op_d.get("drain", false)) and target != null and ctx.deployed_unit != null:
				_buff_unit(s, ctx.deployed_unit, before - target.power, events)
			if killed and op_d.has("on_kill_draw"):
				queue.append({"op": {"op": FrontCards.Op.DRAW, "count": int(op_d.on_kill_draw)}, "ctx": ctx})

		FrontCards.Op.STRIKE_ROW:
			var targets := _top_units_in_row(t_seat, row, int(op_d.count))
			if targets.is_empty():
				targets = _top_units_in_row(t_seat, 1 - row, int(op_d.count))
			for u: Unit in targets:
				_strike_unit(s.idx, t_seat, u, int(op_d.dmg), queue, events)

		FrontCards.Op.STRIKE_SPLASH:
			var target := _aim(t_seat, t_uid, -1)
			if target != null:
				var splash_row := target.row
				var others: Array = []
				for o: Unit in seats[t_seat].rows[splash_row]:
					if o.uid != target.uid:
						others.append(o)
				_strike_unit(s.idx, t_seat, target, int(op_d.dmg), queue, events)
				for o: Unit in others:
					_strike_unit(s.idx, t_seat, o, int(op_d.splash), queue, events)

		FrontCards.Op.DOUBLE_ALLY:
			var ally := _pick_unit(s.idx, t_uid, -1, true)
			if ally != null:
				var gain := mini(int(op_d.cap), ally.power)
				if gain > 0:
					_buff_unit(s, ally, gain, events)
				if bool(op_d.get("shield", false)):
					ally.shield = true
					events.append({"ev": Ev.SHIELD, "seat": s.idx, "uid": ally.uid})

		FrontCards.Op.DRAW:
			var ready: bool = (s.rows[FrontCards.Row.FRONT] as Array).size() >= int(op_d.get("min_front", 0))
			var drawn := _draw_cards(s, int(op_d.count), events, queue) if ready else 0
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn})

		FrontCards.Op.BOUNCE_OR_STRIKE:
			var target := _aim(t_seat, t_uid, -1)
			if target != null:
				var tdef := FrontCards.get_card(target.card_id)
				if int(tdef.get("cost", 99)) <= int(op_d.max_cost) and not target.inst.is_token:
					_bounce_unit(t_seat, target, events)
				else:
					_strike_unit(s.idx, t_seat, target, int(op_d.fallback_dmg), queue, events)

		FrontCards.Op.SET_HEX:
			var dst_seat := s.idx if bool(op_d.own) else t_seat
			_apply_hex(dst_seat, row, int(op_d.hex), s.idx, events)

		FrontCards.Op.MARK:
			var target := _aim(t_seat, t_uid, -1)
			if target != null:
				target.marked = true
				events.append({"ev": Ev.MARK, "seat": t_seat, "uid": target.uid, "by_seat": s.idx})

		FrontCards.Op.BLACKOUT:
			# Ends only the Weather working against the caster.
			for other in _duel(s.idx):
				var bad := HARMFUL_HEXES if other.idx == s.idx else HELPFUL_HEXES
				for r in range(2):
					if int(other.hexes[r]) in bad:
						other.hexes[r] = FrontCards.Hex.NONE
						events.append({"ev": Ev.HEX, "seat": other.idx, "row": r, "hex": FrontCards.Hex.NONE, "by_seat": s.idx})

		FrontCards.Op.STEAL_WEAK:
			if t_seat >= 0:
				var best: Unit = null
				for r in range(2):
					for u: Unit in seats[t_seat].rows[r]:
						if FrontCards.base(u.card_id) != FrontCards.C_GHOST_OP and u != ctx.deployed_unit and u.power <= int(op_d.max_pwr):
							if best == null or u.power > best.power:
								best = u
				if best != null:
					seats[t_seat].rows[best.row].erase(best)
					best.owner = s.idx
					s.rows[best.row].append(best)
					events.append({"ev": Ev.STEAL, "from_seat": t_seat, "to_seat": s.idx, "uid": best.uid, "card_id": best.card_id})

		FrontCards.Op.SUMMON_TOKEN:
			var r := int(op_d.get("row", FrontCards.Row.FRONT))
			for _i in range(int(op_d.count)):
				var t_inst := CardInst.new(_next_token_iid, FrontCards.C_TROOPER_TOKEN, s.idx, true)
				_next_token_iid += 1
				_spawn_unit(s, r, t_inst, int(op_d.power), false, false, events)

		FrontCards.Op.RALLY:
			var r := row if int(op_d.row) == FrontCards.Row.ANY else int(op_d.row)
			for ally: Unit in (s.rows[r] as Array).slice(0, int(op_d.get("count", 99))):
				_buff_unit(s, ally, int(op_d.amount), events)

		FrontCards.Op.BUFF_SHIELD_ALLY, FrontCards.Op.BUFF_ALLY:
			var excl_uid := (ctx.deployed_unit as Unit).uid if ctx.deployed_unit != null else -1
			var ally := _pick_unit(s.idx, t_uid, -1, true, excl_uid)
			if ally != null:
				if int(op_d.op) == FrontCards.Op.BUFF_SHIELD_ALLY:
					ally.shield = true
					events.append({"ev": Ev.SHIELD, "seat": s.idx, "uid": ally.uid})
				_buff_unit(s, ally, int(op_d.amount), events)

		FrontCards.Op.BOUNTY:
			var foe := seats[t_seat]
			var victim: Unit = null
			for u: Unit in foe.rows[0] + foe.rows[1]:
				if not u.shield and (victim == null or unit_effective_power(foe, u) > unit_effective_power(foe, victim)):
					victim = u
			if victim != null:
				_destroy_unit(t_seat, victim, s.idx, queue, events)

		FrontCards.Op.REVIVE:
			var best_i := -1
			var best_p := -1
			for i in range(s.discard_insts.size()):
				var d := FrontCards.get_card(s.discard_insts[i].card_id)
				if int(d.get("kind", -1)) == FrontCards.Kind.UNIT and int(d.get("power", 0)) > best_p:
					best_p = int(d.power)
					best_i = i
			if best_i >= 0:
				var rev_inst := s.discard_insts[best_i]
				_own_piles(s)
				s.discard_insts.remove_at(best_i)
				var rd := FrontCards.get_card(rev_inst.card_id)
				var born: Dictionary = (rd.ops as Array)[0]
				var back := _spawn_unit(s, int(op_d.row), rev_inst, int(rd.power), bool(born.get("shield", false)),
					bool(born.get("carryover", false)), events)
				back.timer = int(born.get("timer", 0))
				_buff_unit(s, back, int(op_d.get("amount", 0)), events)

		FrontCards.Op.SHIELD_ROW:
			var shielded := 0
			for ally: Unit in s.rows[row]:
				if not ally.shield and shielded < int(op_d.count):
					ally.shield = true
					shielded += 1
					events.append({"ev": Ev.SHIELD, "seat": s.idx, "uid": ally.uid})

		FrontCards.Op.AGAIN:
			s.again = true

		FrontCards.Op.SACRIFICE:
			var me: Unit = ctx.deployed_unit
			var ally := _pick_unit(s.idx, t_uid, -1, false, me.uid if me != null else -1)
			var foe_units: Array = seats[t_seat].rows[0] + seats[t_seat].rows[1]
			if ally != null and not foe_units.is_empty():
				_src = ally.uid
				foe_units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.power > b.power if a.power != b.power else a.uid < b.uid)
				_destroy_unit(s.idx, ally, s.idx, queue, events)
				for u: Unit in foe_units.slice(0, int(op_d.count)):
					if u in seats[t_seat].rows[u.row]:  # the ally's own last effect may have taken it
						_strike_unit(s.idx, t_seat, u, int(op_d.dmg), queue, events)

		FrontCards.Op.DUEL:
			var mine := _pick_unit(s.idx, -1, -1, true)
			var target := _aim(t_seat, t_uid, -1)
			if mine != null and target != null:
				_src = mine.uid
				_buff_unit(s, mine, int(op_d.boost), events)
				if not _strike_unit(s.idx, t_seat, target, mine.power, queue, events):
					_src = target.uid
					_strike_unit(t_seat, s.idx, mine, target.power, queue, events)

		FrontCards.Op.PUSH_ROW:
			var r := row if not (seats[t_seat].rows[row] as Array).is_empty() else 1 - row
			for u: Unit in (seats[t_seat].rows[r] as Array).duplicate():
				if u in seats[t_seat].rows[r] and not _strike_unit(s.idx, t_seat, u, int(op_d.dmg), queue, events):
					seats[t_seat].rows[r].erase(u)
					u.row = 1 - r
					seats[t_seat].rows[u.row].append(u)
					events.append({"ev": Ev.MOVE, "seat": t_seat, "uid": u.uid, "row": u.row, "by_seat": s.idx})

		FrontCards.Op.COPY:
			var target := _aim(t_seat, t_uid, -1)
			var me: Unit = ctx.deployed_unit
			if target != null and me != null:
				# An upgraded copier adds its own extra Power to what it copies.
				var extra := FrontCards.UP_POWER if int(def.id) >= FrontCards.UP else 0
				me.card_id = target.card_id
				me.base_power = target.base_power
				me.power = mini(int(op_d.cap), target.power) + extra
				me.shield = target.shield
				me.carryover = target.carryover
				me.keep = target.keep
				me.ward = target.ward
				me.timer = target.timer
				me.given = target.given
				events.append({"ev": Ev.MORPH, "seat": s.idx, "uid": me.uid, "of": target.uid, "unit": me.to_dict()})

		FrontCards.Op.TAKE_CARD:
			var foe := seats[t_seat]
			if not foe.hand_insts.is_empty() and s.hand_insts.size() < s.hand_cap:
				s.hand_insts.append(foe.hand_insts.pop_at(_rng.randi_range(0, foe.hand_insts.size() - 1)))
				# Everyone sees the events: which card it was stays between the two hands.
				events.append({"ev": Ev.TAKE, "seat": s.idx, "from_seat": t_seat})
				if _draw_cards(foe, 1, events, queue) > 0:
					events.append({"ev": Ev.DRAW, "seat": t_seat, "count": 1})

		FrontCards.Op.SNARE:
			if not seats[t_seat].passed:
				seats[t_seat].snared = true
				events.append({"ev": Ev.SNARE, "seat": t_seat, "by_seat": s.idx})

		FrontCards.Op.ECHO:
			var ally := _pick_unit(s.idx, t_uid, -1, true)
			if ally != null:
				_buff_unit(s, ally, int(op_d.amount), events)
				var ad := FrontCards.get_card(ally.card_id)
				var again := {"seat": s.idx, "inst": ally.inst, "def": ad, "row": int(ad.row),
					"t_seat": t_seat, "t_uid": -1, "deployed_unit": ally}
				for o: Dictionary in ad.ops:
					if int(o.op) == FrontCards.Op.DEPLOY:
						_src = ally.uid
						if (s.rows[FrontCards.Row.FRONT] as Array).any(func(u: Unit) -> bool: return u != ally):
							_buff_unit(s, ally, int(o.get("if_front_ally_buff", 0)), events)
					elif int(o.op) != FrontCards.Op.DEPLOY_SPY:
						queue.append({"op": o, "ctx": again})

		FrontCards.Op.MERGE:
			var me: Unit = ctx.deployed_unit
			var food: Array = s.rows[FrontCards.Row.FRONT].filter(func(u: Unit) -> bool: return u != me)
			food.sort_custom(func(a: Unit, b: Unit) -> bool: return a.power < b.power if a.power != b.power else a.uid < b.uid)
			var gain := 0
			for u: Unit in food.slice(0, int(op_d.count)):
				gain += u.power + int(op_d.amount)
				s.rows[u.row].erase(u)
				_retire_unit_inst(u)
				events.append({"ev": Ev.MERGE, "seat": s.idx, "uid": u.uid, "into": me.uid})
			_buff_unit(s, me, gain, events)

		FrontCards.Op.BELL:
			var drawn := _draw_cards(s, int(op_d.draw), events, queue)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn})
			var foe := seats[t_seat]
			if not foe.passed:
				foe.plays_left = 1
				events.append({"ev": Ev.BELL, "seat": t_seat, "by_seat": s.idx})
			_pass(s, events)

		FrontCards.Op.BLESS:
			var ally := _pick_unit(s.idx, t_uid, -1, true)
			if ally != null:
				_buff_unit(s, ally, int(op_d.amount), events)
				ally.carryover = true
				ally.keep = mini(int(op_d.cap), ally.power)
				events.append({"ev": Ev.KEEP, "seat": s.idx, "uid": ally.uid, "keep": ally.keep})

		FrontCards.Op.SWAP_POWER:
			var target := _aim(t_seat, t_uid, -1)
			var me: Unit = ctx.deployed_unit
			if target != null and me != null:
				var d := mini(int(op_d.cap), target.power - me.power)
				if d > 0:
					# Not a hit: Shields and marks do not count.
					_why = "swap"
					target.power -= d
					events.append({"ev": Ev.DAMAGE, "seat": t_seat, "uid": target.uid, "amount": d, "by_seat": s.idx, "blocked": false, "why": _why, "src": _src})
					_src = target.uid
					_buff_unit(s, me, d, events)

		FrontCards.Op.BUFF_SELF:
			_buff_unit(s, ctx.deployed_unit, int(op_d.amount), events)

# --- Helpers & Triggers ------------------------------------------------------------------

func _spawn_unit(s: Seat, row: int, inst: CardInst, power: int, shield: bool, carry: bool, events: Array, ward := false) -> Unit:
	var u := Unit.new()
	u.uid = _next_uid
	_next_uid += 1
	u.inst = inst
	u.card_id = inst.card_id
	u.owner = s.idx
	u.row = row
	u.base_power = power
	u.power = power
	u.shield = shield
	u.carryover = carry
	u.ward = ward
	s.rows[row].append(u)
	events.append({"ev": Ev.SUMMON, "seat": s.idx, "row": row, "card_id": inst.card_id, "uid": u.uid, "power": power,
		"shield": shield, "carry": carry, "ward": ward})
	if s.hexes[row] == FrontCards.Hex.HASTE:
		var why := _why
		_why = "bloom"
		_buff_unit(s, u, 1, events)
		_why = why
	return u

func _buff_unit(s: Seat, u: Unit, amount: int, events: Array) -> void:
	if amount <= 0:
		return
	u.power += amount
	events.append({"ev": Ev.BUFF, "seat": s.idx, "uid": u.uid, "amount": amount, "why": _why, "src": _src})

func _apply_hex(seat_idx: int, row: int, hex: int, by_seat: int, events: Array) -> void:
	if seat_idx < 0 or seat_idx >= seat_count:
		return
	seats[seat_idx].hexes[clampi(row, 0, 1)] = hex
	events.append({"ev": Ev.HEX, "seat": seat_idx, "row": clampi(row, 0, 1), "hex": hex, "by_seat": by_seat})

func _consume_jammer(seat_idx: int, row: int, by_seat: int, cid: int, events: Array) -> bool:
	if seat_idx < 0 or seat_idx >= seat_count:
		return false
	for u: Unit in seats[seat_idx].rows[clampi(row, 0, 1)]:
		if u.ward:
			u.ward = false
			events.append({"ev": Ev.CANCEL, "seat": seat_idx, "by_seat": by_seat, "card_id": cid, "uid": u.uid})
			return true
	return false

func _strike_unit(by_seat: int, target_seat: int, u: Unit, amount: int, queue: Array, events: Array) -> bool:
	if u == null or target_seat < 0 or target_seat >= seat_count:
		return false
	var dmg := amount + (2 if u.marked else 0)
	if u.shield:
		u.shield = false
		events.append({"ev": Ev.DAMAGE, "seat": target_seat, "uid": u.uid, "amount": 0, "by_seat": by_seat, "blocked": true,
			"why": _why, "src": _src})
		return false
	dmg = mini(dmg, u.power)
	u.power -= dmg
	events.append({"ev": Ev.DAMAGE, "seat": target_seat, "uid": u.uid, "amount": dmg, "by_seat": by_seat, "blocked": false,
		"why": _why, "src": _src, "marked": u.marked})
	if u.power <= 0:
		_destroy_unit(target_seat, u, by_seat, queue, events)
		return true
	return false

func _destroy_unit(seat_idx: int, u: Unit, by_seat: int, queue: Array, events: Array) -> void:
	var s := seats[seat_idx]
	if not (u in s.rows[u.row]):
		return
	s.rows[u.row].erase(u)
	events.append({"ev": Ev.DESTROY, "seat": seat_idx, "uid": u.uid, "card_id": u.card_id, "by_seat": by_seat,
		"why": _why, "src": _src})
	var home := seats[u.inst.home_seat]
	if FrontCards.base(u.card_id) == FrontCards.C_PHOENIX and not u.inst.is_token and home.hand_insts.size() < home.hand_cap:
		home.hand_insts.append(u.inst)
		events.append({"ev": Ev.BOUNCE, "seat": home.idx, "uid": u.uid, "card_id": u.inst.card_id})
	else:
		_retire_unit_inst(u)
	_trigger_last_wish(s, u, queue, events)

func _bounce_unit(seat_idx: int, u: Unit, events: Array) -> void:
	var s := seats[seat_idx]
	if not (u in s.rows[u.row]):
		return
	s.rows[u.row].erase(u)
	var home := seats[u.inst.home_seat]
	if home.hand_insts.size() >= home.hand_cap:
		_own_piles(home)
		home.discard_insts.append(u.inst)
		events.append({"ev": Ev.BURN, "seat": home.idx, "card_id": u.card_id})
	else:
		home.hand_insts.append(u.inst)
		events.append({"ev": Ev.BOUNCE, "seat": home.idx, "uid": u.uid, "card_id": u.card_id})

func _trigger_last_wish(s: Seat, u: Unit, queue: Array, events: Array) -> void:
	var why := _why
	var src := _src
	_why = {FrontCards.C_BARREL: "explode", FrontCards.C_HOLO_DECOY: "decoy"}.get(FrontCards.base(u.card_id), _why)
	_src = u.uid
	match FrontCards.base(u.card_id):
		FrontCards.C_BARREL:
			var rival := foes[s.idx]
			var tgt := _pick_unit(rival, -1, FrontCards.Row.FRONT, true)
			if tgt != null:
				_strike_unit(s.idx, rival, tgt, 3, queue, events)
		FrontCards.C_HOLO_DECOY:
			var drawn := _draw_cards(s, 1, events, queue)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn, "why": _why, "src": _src})
	_why = why
	_src = src

func _end_of_turn_triggers(s: Seat, events: Array) -> void:
	var q: Array = []
	for r in range(2):
		if s.hexes[r] == FrontCards.Hex.NAPALM:
			var hi := _pick_unit(s.idx, -1, r, true)
			if hi != null:
				_why = "wildfire"
				_src = -1
				_strike_unit(-1, s.idx, hi, WILDFIRE_DMG, q, events)
	var all_u: Array = []
	for r in range(2):
		all_u.append_array(s.rows[r])
	# Deterministic timestamp order (uid ascending).
	all_u.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	for u: Unit in all_u:
		if not (u in s.rows[u.row]):
			continue
		_src = u.uid
		_why = {FrontCards.C_FLAK_TURRET: "turret", FrontCards.C_BURST_TROOPER: "grow", FrontCards.C_HILL_COMMANDER: "druid"}.get(FrontCards.base(u.card_id), "card")
		match FrontCards.base(u.card_id):
			FrontCards.C_FLAK_TURRET:
				var rival := foes[s.idx]
				var pool: Array = []
				pool.append_array(seats[rival].rows[0])
				pool.append_array(seats[rival].rows[1])
				if not pool.is_empty():
					_strike_unit(s.idx, rival, pool[_rng.randi_range(0, pool.size() - 1)], 1, q, events)
			FrontCards.C_BURST_TROOPER:
				if u.power < u.base_power + ENT_GROWTH:
					_buff_unit(s, u, 1, events)
			FrontCards.C_SEED:
				if u.timer > 0:
					u.timer -= 1
					if u.timer == 0:
						_why = "hatch"
						_buff_unit(s, u, SEED_GROWTH, events)
			FrontCards.C_HILL_COMMANDER:
				var weakest: Array = s.rows[FrontCards.Row.FRONT].duplicate()
				weakest.sort_custom(func(a: Unit, b: Unit) -> bool:
					return a.power < b.power if a.power != b.power else a.uid < b.uid)
				for ally: Unit in weakest.slice(0, mini(DRUID_ALLIES, DRUID_TOTAL - u.given)):
					u.given += 1
					_buff_unit(s, ally, 1, events)
	if not q.is_empty():
		_drain_queue(q, events)

## Both have passed: the duel is scored, and with the last duel the round ends.
func _finish_duel(seat_idx: int, events: Array) -> void:
	var pair := _duel(seat_idx)
	var q: Array = []
	for s in pair:
		for r in range(2):
			for u: Unit in s.rows[r].duplicate():
				if FrontCards.base(u.card_id) in [FrontCards.C_BARREL, FrontCards.C_HOLO_DECOY]:
					_trigger_last_wish(s, u, q, events)
	if not q.is_empty():
		_drain_queue(q, events)
	var scores := {}
	for s in pair:
		var p := seat_power(s.idx)
		scores[s.idx] = p
		s.round_powers.append(p)
		s.done = true
	for s in pair:
		s.margin += int(scores[s.idx]) - int(scores[foes[s.idx]])
		if int(scores[s.idx]) >= int(scores[foes[s.idx]]):  # a tie crowns both
			s.crowns += 1
			s.late_wins |= 1 << round_no
	events.append({"ev": Ev.ROUND_END, "seat": pair[0].idx, "to_seat": pair[1].idx, "round": round_no, "scores": scores})
	for s in seats:
		if not s.done:
			return
	round_over = true
	match_over = round_no >= MAX_ROUNDS
	if seat_count == 2:
		for s in seats:
			match_over = match_over or s.crowns >= DUEL_WIN_CROWNS
	if match_over:
		events.append({"ev": Ev.MATCH_END, "standings": standings()})

## Most rounds won; a tie goes to the later win, then to the biggest total lead over the
## foes met. Not to Power: some decks win by keeping both sides low, or by giving up a round.
func standings() -> Array[int]:
	var order: Array[int] = []
	for i in range(seat_count):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var sa := seats[a]
		var sb := seats[b]
		if sa.crowns != sb.crowns:
			return sa.crowns > sb.crowns
		if sa.late_wins != sb.late_wins:
			return sa.late_wins > sb.late_wins
		return sa.margin > sb.margin if sa.margin != sb.margin else a < b)
	return order

# --- What-if copies (bot lookahead, player forecasts) --------------------------------------

func _blank() -> FrontSim:
	return FrontSim.new()

## Copy to try plays on. Card instances never change, so only units and lists are copied.
## A copy good for one try_play and nothing else. It reuses the table `c` that it returned the
## last time (or null), and borrows the piles: bots try thousands of plays, and this is most of it.
func what_if(c: FrontSim) -> FrontSim:
	if c == null or c.seats.size() != seats.size():
		c = _blank()
		for _s in seats:
			c.seats.append(Seat.new())
	c.seat_count = seat_count
	c.foes.assign(foes)
	c.turns.assign(turns)
	c.pairings = pairings
	c.round_no = round_no
	c.step_no = step_no
	c._next_uid = _next_uid
	c._next_token_iid = _next_token_iid
	c._why = "card"
	c._src = -1
	c._rng.seed = 1  # as in clone()
	var pool := c._spare
	var used := 0
	for i in range(seats.size()):
		var s := seats[i]
		var n := c.seats[i]
		n.idx = s.idx
		n.faction = s.faction
		n.deck_insts = s.deck_insts
		n.discard_insts = s.discard_insts
		n.lent = true
		n.hand_insts.assign(s.hand_insts)
		n.limbo_insts.clear()
		n.energy = START_ENERGY
		n.passed = s.passed
		n.done = s.done
		n.again = s.again
		n.snared = s.snared
		n.plays_left = s.plays_left
		n.crowns = s.crowns
		n.margin = s.margin
		n.late_wins = s.late_wins
		n.hand_cap = s.hand_cap
		if not _has_board(s.idx):
			continue
		n.hexes.assign(s.hexes)
		for r in range(2):
			var to: Array = n.rows[r]
			to.clear()
			for u: Unit in s.rows[r]:
				if used == pool.size():
					pool.append(Unit.new())
				var v := pool[used]
				used += 1
				v.uid = u.uid
				v.inst = u.inst
				v.card_id = u.card_id
				v.owner = u.owner
				v.row = u.row
				v.base_power = u.base_power
				v.power = u.power
				v.shield = u.shield
				v.carryover = u.carryover
				v.marked = u.marked
				v.ward = u.ward
				v.timer = u.timer
				v.given = u.given
				v.keep = u.keep
				to.append(v)
	return c

func _own_piles(s: Seat) -> void:
	if s.lent:
		s.lent = false
		s.deck_insts = s.deck_insts.duplicate()
		s.discard_insts = s.discard_insts.duplicate()

func clone() -> FrontSim:
	var c := _blank()
	c.seat_count = seat_count
	c.foes = foes.duplicate()
	c.turns = turns.duplicate()
	c.pairings = pairings
	c.round_no = round_no
	c.step_no = step_no
	c._next_uid = _next_uid
	c._next_token_iid = _next_token_iid
	c._rng.seed = 1  # never the real stream: a what-if must not reveal coming randomness
	for s in seats:
		var n := Seat.new()
		n.idx = s.idx
		n.faction = s.faction
		n.deck_insts = s.deck_insts.duplicate()
		n.hand_insts = s.hand_insts.duplicate()
		n.discard_insts = s.discard_insts.duplicate()
		n.hexes = s.hexes.duplicate()
		n.passed = s.passed
		n.done = s.done
		n.again = s.again
		n.snared = s.snared
		n.plays_left = s.plays_left
		n.crowns = s.crowns
		n.margin = s.margin
		n.late_wins = s.late_wins
		n.hand_cap = s.hand_cap
		for r in range(2 if _has_board(s.idx) else 0):
			for u: Unit in s.rows[r]:
				n.rows[r].append(u.copy())
		c.seats.append(n)
	return c

## Rebuilds a table from what one player can see (`public_state()` plus their own hand and
## discard), so a client can forecast its own plays with the real rules.
static func from_public(state: Dictionary, my_seat: int, hand_ids: Array, discard_ids: Array) -> FrontSim:
	var c := FrontSim.new()
	c.read_public(state, my_seat, hand_ids, discard_ids)
	return c

func read_public(state: Dictionary, my_seat: int, hand_ids: Array, discard_ids: Array) -> void:
	var c := self
	var list: Array = state.get("seats", [])
	c.seat_count = list.size()
	c.round_no = int(state.get("round", 1))
	for sd: Dictionary in list:
		var n := Seat.new()
		n.idx = int(sd.seat)
		n.faction = int(sd.faction)
		n.hexes = (sd.hexes as Array).duplicate()
		n.passed = bool(sd.passed)
		n.snared = bool(sd.snared)
		n.plays_left = int(sd.plays_left)
		c.foes.append(int(sd.foe))
		c.turns.append(int(sd.turn))
		if n.idx == my_seat:
			for cid in hand_ids:
				n.hand_insts.append(CardInst.new(0, int(cid), n.idx))
			for cid in discard_ids:
				n.discard_insts.append(CardInst.new(0, int(cid), n.idx))
		for r in range(2):
			for ud: Dictionary in (sd.rows as Array)[r]:
				var u := Unit.new()
				u.uid = int(ud.uid)
				u.card_id = int(ud.id)
				u.inst = CardInst.new(0, u.card_id, n.idx, u.card_id == FrontCards.C_TROOPER_TOKEN)
				u.owner = n.idx
				u.row = r
				u.base_power = int(ud.base)
				u.power = int(ud.power)
				u.shield = bool(ud.shield)
				u.carryover = bool(ud.carry)
				u.marked = bool(ud.marked)
				u.ward = bool(ud.ward)
				u.timer = int(ud.timer)
				u.given = int(ud.get("given", 0))
				u.keep = int(ud.keep)
				n.rows[r].append(u)
				c._next_uid = maxi(c._next_uid, u.uid + 1)
		c.seats.append(n)

## Resolves one card on this (cloned) table without turn flow; returns its events.
func try_play(seat_idx: int, card_idx: int, row: int, target_seat: int, target_uid: int, with_turn_end := false) -> Array:
	var events: Array = []
	var s := seats[seat_idx]
	if card_idx < 0 or card_idx >= s.hand_insts.size():
		return events
	_execute_play({"seat": seat_idx, "row": row, "target_seat": target_seat, "target_uid": target_uid,
		"inst": s.hand_insts[card_idx]}, events)
	if with_turn_end:
		_end_of_turn_triggers(s, events)
	return events

## Every distinct way to aim a card: [{seat, uid, row}], best default first. Shared by the
## player's aim mode and the bots, so both always have the same choices.
func play_options(seat_idx: int, card_id: int, target_seat: int) -> Array:
	var def := FrontCards.get_card(card_id)
	var out: Array = []
	if def.is_empty():
		return out
	var home := FrontCards.Row.FRONT if int(def.row) == FrontCards.Row.ANY else int(def.row)
	var tgt := int(def.target)
	var side := seat_idx if tgt in [FrontCards.Tgt.ALLY_UNIT, FrontCards.Tgt.OWN_ROW] else target_seat
	if side >= 0 and side < seat_count:
		var rows: Array = seats[side].rows
		match tgt:
			FrontCards.Tgt.RIVAL_UNIT, FrontCards.Tgt.RIVAL_FRONT, FrontCards.Tgt.ALLY_UNIT:
				var pool: Array = rows[0].duplicate()
				# "Front" strikes reach the Back row only when Front is empty.
				if tgt != FrontCards.Tgt.RIVAL_FRONT or pool.is_empty():
					pool.append_array(rows[1])
				pool.sort_custom(func(a: Unit, b: Unit) -> bool:
					return a.power > b.power if a.power != b.power else a.uid < b.uid)
				if tgt != FrontCards.Tgt.ALLY_UNIT and not _guards(side).is_empty():
					pool = _guards(side)
				if FrontCards.base(card_id) == FrontCards.C_PRIEST:
					pool.reverse()  # give up the weakest
				if FrontCards.base(card_id) == FrontCards.C_ECHO:
					# Allies with something to repeat first.
					pool = pool.filter(_has_arrival) + pool.filter(func(u: Unit) -> bool: return not _has_arrival(u))
				for u: Unit in pool:
					out.append({"seat": side, "uid": u.uid, "row": u.row if int(def.kind) != FrontCards.Kind.UNIT else home})
			FrontCards.Tgt.RIVAL_ROW, FrontCards.Tgt.OWN_ROW:
				var order := [0, 1] if row_power(side, 0) >= row_power(side, 1) else [1, 0]
				for r: int in order:
					# Only lasting Weather is worth placing on an empty row.
					if int(def.kind) == FrontCards.Kind.HEX or not (rows[r] as Array).is_empty():
						out.append({"seat": side, "uid": -1, "row": r})
	if out.is_empty():
		out.append({"seat": target_seat, "uid": -1, "row": home})
	return out

# --- Invariant & Determinism Verification (card-game skill §6) ---------------------------

## Returns "" if every non-token card iid appears in EXACTLY ONE zone across all seats
## and all limbo piles are empty; otherwise returns a descriptive failure string.
func check_invariants() -> String:
	var seen := {}
	for s in seats:
		if not s.limbo_insts.is_empty():
			return "Seat %d has %d cards stuck in limbo" % [s.idx, s.limbo_insts.size()]
		for zone_pair in [["deck", s.deck_insts], ["hand", s.hand_insts], ["discard", s.discard_insts]]:
			var zname: String = zone_pair[0]
			for inst: CardInst in (zone_pair[1] as Array):
				if inst.is_token:
					return "Token iid %d leaked into %s" % [inst.iid, zname]
				if seen.has(inst.iid):
					return "Duplicate iid %d in seat %d %s (already in %s)" % [inst.iid, s.idx, zname, str(seen[inst.iid])]
				seen[inst.iid] = "s%d:%s" % [s.idx, zname]
		for r in range(2 if _has_board(s.idx) else 0):
			for u: Unit in s.rows[r]:
				if u.inst == null:
					return "Unit uid %d missing CardInst" % u.uid
				if not u.inst.is_token:
					if seen.has(u.inst.iid):
						return "Duplicate iid %d on seat %d row %d (already in %s)" % [u.inst.iid, s.idx, r, str(seen[u.inst.iid])]
					seen[u.inst.iid] = "s%d:row%d" % [s.idx, r]
	if seen.size() != _initial_card_count:
		return "Card count mismatch: found %d, expected %d" % [seen.size(), _initial_card_count]
	for iid in range(1, _initial_card_count + 1):
		if not seen.has(iid):
			return "Missing card iid %d" % iid
	return ""

## Deterministic hash of the full simulation state (for replay verification).
func state_hash() -> int:
	var st := [1469598103934665603]
	var mix := func(v: int) -> void:
		st[0] = int(((int(st[0]) ^ v) * 1099511628211) & 0x7FFFFFFFFFFFFFFF)
	mix.call(round_no)
	mix.call(round_mod)
	mix.call(step_no)
	mix.call(1 if match_over else 0)
	for s in seats:
		mix.call(s.energy)
		mix.call(s.crowns)
		mix.call(foes[s.idx])
		mix.call(turns[s.idx])
		mix.call(s.margin)
		mix.call(1 if s.passed else 0)
		mix.call((1 if s.snared else 0) + (2 if s.again else 0) + s.plays_left * 4)
		mix.call(s.hexes[0] * 17 + s.hexes[1])
		for inst in s.deck_insts:
			mix.call(inst.iid * 31 + inst.card_id)
		mix.call(991)
		for inst in s.hand_insts:
			mix.call(inst.iid * 37 + inst.card_id)
		mix.call(997)
		for inst in s.discard_insts:
			mix.call(inst.iid * 41 + inst.card_id)
		mix.call(1009)
		for r in range(2 if _has_board(s.idx) else 0):
			for u: Unit in s.rows[r]:
				mix.call(u.uid * 43 + u.card_id * 13 + u.power * 7 + (1 if u.shield else 0))
				mix.call(u.timer * 31 + u.keep + u.given * 1021)
	return int(st[0])

# --- Target Selection & Public State -----------------------------------------------------

func _find_unit(seat_idx: int, uid: int) -> Unit:
	if seat_idx < 0 or seat_idx >= seat_count or uid <= 0:
		return null
	for r in range(2):
		for u: Unit in seats[seat_idx].rows[r]:
			if u.uid == uid:
				return u
	return null

## Who draws all aim on this side.
func _guards(seat_idx: int) -> Array:
	return (seats[seat_idx].rows[0] + seats[seat_idx].rows[1]).filter(func(u: Unit) -> bool:
		return FrontCards.base(u.card_id) == FrontCards.C_SENTINEL)

## The enemy a card hits when it aims at `uid`: `_pick_unit`, unless somebody stands guard.
func _aim(seat_idx: int, uid: int, prefer_row: int) -> Unit:
	var guards := _guards(seat_idx)
	if guards.is_empty():
		return _pick_unit(seat_idx, uid, prefer_row, true)
	var best: Unit = guards[0]
	for u: Unit in guards:
		if u.uid == uid:
			return u
		if u.power > best.power:
			best = u
	return best

func _has_arrival(u: Unit) -> bool:
	return (FrontCards.get_card(u.card_id).ops as Array).any(func(o: Dictionary) -> bool:
		return int(o.op) not in [FrontCards.Op.DEPLOY, FrontCards.Op.DEPLOY_SPY] or o.has("if_front_ally_buff"))

func _pick_unit(seat_idx: int, uid: int, prefer_row: int, highest: bool, exclude_uid: int = -1) -> Unit:
	if seat_idx < 0 or seat_idx >= seat_count:
		return null
	var exact := _find_unit(seat_idx, uid)
	if exact != null and exact.uid != exclude_uid:
		if prefer_row < 0 or exact.row == prefer_row:
			return exact
	var rows_to_check := [prefer_row, 1 - prefer_row] if prefer_row >= 0 else [0, 1]
	for r in rows_to_check:
		var best: Unit = null
		for u: Unit in seats[seat_idx].rows[r]:
			if u.uid == exclude_uid:
				continue
			if best == null or (u.power > best.power if highest else u.power < best.power):
				best = u
		if best != null:
			return best
	return null

func _top_units_in_row(seat_idx: int, row: int, limit: int) -> Array:
	if seat_idx < 0 or seat_idx >= seat_count:
		return []
	var list: Array = seats[seat_idx].rows[clampi(row, 0, 1)].duplicate()
	list.sort_custom(func(a: Unit, b: Unit) -> bool: return a.power > b.power)
	return list.slice(0, mini(limit, list.size()))

func public_state() -> Dictionary:
	var seat_rows: Array = []
	for s in seats:
		var r0: Array = []
		var r1: Array = []
		for u: Unit in s.rows[0]:
			var ud := u.to_dict()
			ud["eff"] = unit_effective_power(s, u)
			r0.append(ud)
		for u: Unit in s.rows[1]:
			var ud := u.to_dict()
			ud["eff"] = unit_effective_power(s, u)
			r1.append(ud)
		seat_rows.append({
			"seat": s.idx,
			"faction": s.faction,
			"hand_count": s.hand_insts.size(),
			"deck_count": s.deck_insts.size(),
			"discard_count": s.discard_insts.size(),
			"energy": s.energy,
			"passed": s.passed,
			"foe": foes[s.idx],
			"turn": turns[s.idx],
			"step": s.step,
			"done": s.done,
			"again": s.again,
			"snared": s.snared,
			"plays_left": s.plays_left,
			"drafting": not s.offer.is_empty(),
			"mulligan_done": s.mulligan_done,
			"rerolls_left": s.rerolls_left,
			"crowns": s.crowns,
			"power": seat_power(s.idx),
			"row_powers": [row_power(s.idx, 0), row_power(s.idx, 1)],
			"hexes": [s.hexes[0], s.hexes[1]],
			"rows": [r0, r1],
		})
	return {
		"round": round_no,
		"max_rounds": MAX_ROUNDS,
		"mod": round_mod,
		"mod_name": MOD_NAMES[round_mod],
		"mod_desc": MOD_DESCS[round_mod],
		"step": step_no,
		"round_over": round_over,
		"match_over": match_over,
		"seats": seat_rows,
	}
