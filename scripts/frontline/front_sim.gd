class_name FrontSim
extends RefCounted
## Pure deterministic card-game rules engine for Frontline (2-8 players).
## Architecture (per card-game skill):
## - Every card instance has a unique `iid` and lives in EXACTLY ONE zone
##   (DECK, HAND, LIMBO, BOARD_FRONT, BOARD_BACK, DISCARD).
## - Playing a card validates cost & legality FIRST, moves it to LIMBO while
##   resolving its data-driven `ops` through ONE FIFO resolution queue capped
##   at MAX_QUEUE_DEPTH (100), then moves remaining non-board cards to DISCARD.
## - Dedicated seeded Fisher-Yates RNG; deterministic `state_hash()` for replays.

const START_HAND := 8
const HAND_CAP := 10
const ROUND_DRAW := 2
const MAX_MULLIGAN := 2
const START_ENERGY := 0
const MAX_ENERGY := 0
const MAX_ROUNDS := 3
const DUEL_WIN_CROWNS := 2
const BRAWL_PTS := [3, 2, 1]
const MAX_QUEUE_DEPTH := 100
const HARMFUL_HEXES := [FrontCards.Hex.NAPALM, FrontCards.Hex.EMP]
const HELPFUL_HEXES := [FrontCards.Hex.HASTE, FrontCards.Hex.FORTIFY]

## Kept for backward-compatible state dict; pure Gwent mode uses NONE (no hidden rule surprises).
enum Mod { NONE }
const MOD_NAMES := [""]
const MOD_DESCS := [""]

enum Ev {
	PLAY, PASS, DAMAGE, DESTROY, BUFF, SHIELD, HEX, SUMMON,
	DRAW, BOUNCE, STEAL, CANCEL, MARK, BURN, ROUND_END, MATCH_END,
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
		return c

	func to_dict() -> Dictionary:
		return {
			"uid": uid, "iid": inst.iid if inst != null else 0,
			"id": card_id, "owner": owner, "row": row,
			"base": base_power, "power": power, "shield": shield,
			"carry": carryover, "marked": marked, "ward": ward,
		}

class Seat:
	var idx := 0
	var faction := 0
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
	var points := 0
	var total_power := 0
	var round_powers: Array[int] = []
	var pending: Variant = null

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
var simultaneous := false
var seats: Array[Seat] = []
var round_no := 0
var round_mod := Mod.NONE
var step_no := 0
var turn_seat := 0
var turn_in_round := 0
var match_over := false
var round_over := false
var depth_cap_hits := 0
var last_depth_log := ""
## Optional test hook for verifying trigger-loop depth capping: Array of Callables(seat_idx, card_id, sim, queue)
var on_draw_hooks: Array[Callable] = []

## Why the next effect happens and which unit causes it, stamped on the events so the
## table can show it: card, bloom, wildfire, turret, grow, druid, explode, decoy, acorn.
var _why := "card"
var _src := -1
var _next_iid := 1
var _initial_card_count := 0
var _next_token_iid := 100000
var _next_uid := 1
var _rng := RandomNumberGenerator.new()

func setup(p_seats: int, factions: Array, p_simultaneous: bool, p_seed: int = 0) -> void:
	seat_count = clampi(p_seats, 2, 8)
	simultaneous = p_simultaneous
	_rng.seed = p_seed if p_seed != 0 else randi()
	seats.clear()
	round_no = 0
	step_no = 0
	turn_seat = 0
	turn_in_round = 0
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
		for cid in FrontCards.build_deck(s.faction):
			s.deck_insts.append(CardInst.new(_next_iid, cid, i, false))
			_next_iid += 1
		shuffle_array(s.deck_insts, _rng)
		_draw_cards(s, START_HAND, [])
		seats.append(s)
	_initial_card_count = _next_iid - 1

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
	for _i in range(count):
		if s.deck_insts.is_empty():
			if s.discard_insts.is_empty():
				break
			while not s.discard_insts.is_empty():
				s.deck_insts.append(s.discard_insts.pop_back())
			shuffle_array(s.deck_insts, _rng)
		var inst: CardInst = s.deck_insts.pop_back()
		if s.hand_insts.size() >= HAND_CAP:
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

## Begin next round (1..3): keep Carryover (KEEP) units, return others to home discard,
## draw +2 cards before Rounds 2 & 3 (pure Gwent card economy — NO Mana!).
func start_round() -> Array:
	var events: Array = []
	round_no += 1
	round_over = false
	turn_in_round = 0
	step_no += 1
	round_mod = Mod.NONE
	for s in seats:
		s.passed = false
		s.pending = null
		s.energy = 0
		s.hexes = [FrontCards.Hex.NONE, FrontCards.Hex.NONE]
		if round_no > 1:
			var keep_buffs := _has_aegis_core(s)
			for r in range(2):
				var kept: Array = []
				for u: Unit in s.rows[r]:
					if u.carryover:
						if not keep_buffs:
							u.power = u.base_power
						u.carryover = false  # Resilience lasts one round transition
						u.marked = false
						kept.append(u)
					else:
						_retire_unit_inst(u)
				s.rows[r] = kept
			var drawn := _draw_cards(s, ROUND_DRAW, events)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn})
	turn_seat = (round_no - 1) % seat_count
	return events

func _retire_unit_inst(u: Unit) -> void:
	if u.inst != null and not u.inst.is_token:
		seats[u.inst.home_seat].discard_insts.append(u.inst)

func _turn_energy() -> int:
	return 0

func _has_aegis_core(s: Seat) -> bool:
	for r in range(2):
		for u: Unit in s.rows[r]:
			if u.card_id == FrontCards.C_AEGIS_CORE:
				return true
	return false

# --- Fixed-order Scoring Pipeline --------------------------------------------------------

func unit_effective_power(s: Seat, u: Unit) -> int:
	var p := u.power
	var hex: int = s.hexes[u.row]
	if hex == FrontCards.Hex.EMP:
		p = maxi(1, p - 2)
	elif hex == FrontCards.Hex.FORTIFY and u.shield:
		p += 1
	return maxi(0, p)

func row_power(seat_idx: int, row: int) -> int:
	if seat_idx < 0 or seat_idx >= seat_count:
		return 0
	var s := seats[seat_idx]
	var total := 0
	for u: Unit in s.rows[row]:
		total += unit_effective_power(s, u)
	return total

func seat_power(seat_idx: int) -> int:
	return row_power(seat_idx, 0) + row_power(seat_idx, 1)

func round_leader(exclude_seat: int = -1) -> int:
	var best_s := -1
	var best_p := -1
	for s in seats:
		if s.idx == exclude_seat:
			continue
		var p := seat_power(s.idx)
		if p > best_p:
			best_p = p
			best_s = s.idx
	return best_s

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
	if not simultaneous and seat_idx != turn_seat:
		return false
	if simultaneous and s.pending != null:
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

func submit_action(seat_idx: int, card_idx: int, row: int, target_seat: int, target_uid: int) -> Dictionary:
	if not is_legal_action(seat_idx, card_idx, row, target_seat, target_uid):
		return {"ok": false, "resolved": false, "events": []}
	var act := {
		"seat": seat_idx, "card_idx": card_idx, "row": clampi(row, 0, 1),
		"target_seat": target_seat, "target_uid": target_uid,
	}
	if not simultaneous:
		var evs := _resolve_batch([act])
		return {"ok": true, "resolved": true, "events": evs}
	seats[seat_idx].pending = act
	for s in seats:
		if not s.passed and s.pending == null:
			return {"ok": true, "resolved": false, "events": []}
	return {"ok": true, "resolved": true, "events": resolve_staged()}

func resolve_staged() -> Array:
	var batch: Array = []
	for s in seats:
		if s.passed:
			continue
		if s.pending != null:
			batch.append(s.pending)
			s.pending = null
		else:
			batch.append({"seat": s.idx, "card_idx": -1, "row": 0, "target_seat": -1, "target_uid": -1})
	return _resolve_batch(batch)

func _resolve_batch(batch: Array) -> Array:
	var events: Array = []
	var plays: Array = []
	for act: Dictionary in batch:
		var s := seats[int(act.seat)]
		if int(act.card_idx) == -1:
			s.passed = true
			events.append({"ev": Ev.PASS, "seat": s.idx})
		else:
			var inst := s.hand_insts[int(act.card_idx)]
			var def := FrontCards.get_card(inst.card_id)
			act["inst"] = inst
			act["card_id"] = inst.card_id
			act["cost"] = int(def.cost)
			plays.append(act)
	# Deterministic order: lowest Mana cost first, then seat index.
	plays.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.cost) != int(b.cost):
			return int(a.cost) < int(b.cost)
		return int(a.seat) < int(b.seat))
	for act: Dictionary in plays:
		_execute_play(act, events)
	# End-of-turn triggers in deterministic seat order.
	if simultaneous:
		for s in seats:
			if not s.passed:
				_end_of_turn_triggers(s, events)
		turn_in_round += 1
		for s in seats:
			if not s.passed:
				s.energy = _turn_energy()
				if s.hand_insts.is_empty():
					s.passed = true
					events.append({"ev": Ev.PASS, "seat": s.idx})
	else:
		for act: Dictionary in batch:
			var s := seats[int(act.seat)]
			if not s.passed:
				_end_of_turn_triggers(s, events)
				if s.hand_insts.is_empty():
					s.passed = true
					events.append({"ev": Ev.PASS, "seat": s.idx})
		if not all_passed():
			var prev := turn_seat
			for offset in range(1, seat_count + 1):
				var nxt := (prev + offset) % seat_count
				if not seats[nxt].passed:
					if nxt <= prev:
						turn_in_round += 1
					turn_seat = nxt
					seats[nxt].energy = _turn_energy()
					break
	step_no += 1
	if all_passed():
		_finish_round(events)
	return events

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
	var t_seat := _pick_rival_seat(s.idx, int(act.target_seat))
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
			var tu := _pick_unit(t_seat, t_uid, FrontCards.Row.FRONT if int(def.target) == FrontCards.Tgt.RIVAL_FRONT else -1, true)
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
			var target := _pick_unit(t_seat, t_uid, pref_r, true)
			var killed := _strike_unit(s.idx, t_seat, target, int(op_d.dmg), queue, events)
			var kill_buff := int(op_d.get("on_kill_buff_self", 0))
			if killed and kill_buff > 0 and ctx.deployed_unit != null:
				_buff_unit(s, ctx.deployed_unit, kill_buff, events)

		FrontCards.Op.STRIKE_ROW:
			var targets := _top_units_in_row(t_seat, row, int(op_d.count))
			if targets.is_empty():
				targets = _top_units_in_row(t_seat, 1 - row, int(op_d.count))
			for u: Unit in targets:
				_strike_unit(s.idx, t_seat, u, int(op_d.dmg), queue, events)

		FrontCards.Op.STRIKE_SPLASH:
			var target := _pick_unit(t_seat, t_uid, -1, true)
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

		FrontCards.Op.DRAW:
			var drawn := _draw_cards(s, int(op_d.count), events, queue)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn})

		FrontCards.Op.BOUNCE_OR_STRIKE:
			var target := _pick_unit(t_seat, t_uid, -1, true)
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
			var target := _pick_unit(t_seat, t_uid, -1, true)
			if target != null:
				target.marked = true
				events.append({"ev": Ev.MARK, "seat": t_seat, "uid": target.uid, "by_seat": s.idx})

		FrontCards.Op.BLACKOUT:
			# Ends only the Weather working against the caster.
			for other in seats:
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
						if u.card_id != FrontCards.C_GHOST_OP and u.power <= int(op_d.max_pwr):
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
			var r := int(op_d.row)
			var excl_uid := (ctx.deployed_unit as Unit).uid if bool(op_d.get("exclude_self", false)) and ctx.deployed_unit != null else -1
			for ally: Unit in s.rows[r]:
				if ally.uid != excl_uid:
					_buff_unit(s, ally, int(op_d.amount), events)

		FrontCards.Op.BUFF_SHIELD_ALLY:
			var excl_uid := (ctx.deployed_unit as Unit).uid if ctx.deployed_unit != null else -1
			var ally := _pick_unit(s.idx, t_uid, -1, true, excl_uid)
			if ally != null:
				ally.shield = true
				events.append({"ev": Ev.SHIELD, "seat": s.idx, "uid": ally.uid})
				_buff_unit(s, ally, int(op_d.amount), events)

		FrontCards.Op.BOUNTY:
			var max_p := 0
			for other in seats:
				for r in range(2):
					for u: Unit in other.rows[r]:
						if not u.shield:
							max_p = maxi(max_p, unit_effective_power(other, u))
			if max_p > 0:
				var victims: Array = []
				for other in seats:
					for r in range(2):
						for u: Unit in other.rows[r]:
							if not u.shield and unit_effective_power(other, u) == max_p:
								victims.append([other.idx, u])
				for v in victims:
					_destroy_unit(int(v[0]), v[1], s.idx, queue, events)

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
				s.discard_insts.remove_at(best_i)
				var rd := FrontCards.get_card(rev_inst.card_id)
				var has_sh: bool = "SHIELD" in (rd.keywords as Array)
				var has_ca: bool = "KEEP" in (rd.keywords as Array)
				_spawn_unit(s, int(op_d.row), rev_inst, int(rd.power), has_sh, has_ca, events)

		FrontCards.Op.SHIELD_ROW:
			var shielded := 0
			for ally: Unit in s.rows[row]:
				if not ally.shield and shielded < int(op_d.count):
					ally.shield = true
					shielded += 1
					events.append({"ev": Ev.SHIELD, "seat": s.idx, "uid": ally.uid})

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
	_retire_unit_inst(u)
	events.append({"ev": Ev.DESTROY, "seat": seat_idx, "uid": u.uid, "card_id": u.card_id, "by_seat": by_seat,
		"why": _why, "src": _src})
	_trigger_last_wish(s, u, queue, events)

func _bounce_unit(seat_idx: int, u: Unit, events: Array) -> void:
	var s := seats[seat_idx]
	if not (u in s.rows[u.row]):
		return
	s.rows[u.row].erase(u)
	var home := seats[u.inst.home_seat]
	if home.hand_insts.size() >= HAND_CAP:
		home.discard_insts.append(u.inst)
		events.append({"ev": Ev.BURN, "seat": home.idx, "card_id": u.card_id})
	else:
		home.hand_insts.append(u.inst)
		events.append({"ev": Ev.BOUNCE, "seat": home.idx, "uid": u.uid, "card_id": u.card_id})

func _trigger_last_wish(s: Seat, u: Unit, queue: Array, events: Array) -> void:
	var why := _why
	var src := _src
	_why = {FrontCards.C_BARREL: "explode", FrontCards.C_HOLO_DECOY: "decoy", FrontCards.C_SUPPLY_CRATE: "acorn"}.get(u.card_id, _why)
	_src = u.uid
	match u.card_id:
		FrontCards.C_BARREL:
			var rival := round_leader(s.idx)
			if rival >= 0:
				var tgt := _pick_unit(rival, -1, FrontCards.Row.FRONT, true)
				if tgt != null:
					_strike_unit(s.idx, rival, tgt, 3, queue, events)
		FrontCards.C_HOLO_DECOY:
			var drawn := _draw_cards(s, 1, events, queue)
			if drawn > 0:
				events.append({"ev": Ev.DRAW, "seat": s.idx, "count": drawn, "why": _why, "src": _src})
		FrontCards.C_SUPPLY_CRATE:
			var allies: Array = []
			for r in range(2):
				for a: Unit in s.rows[r]:
					allies.append(a)
			for _i in range(mini(2, allies.size())):
				var pick := _rng.randi_range(0, allies.size() - 1)
				_buff_unit(s, allies[pick], 2, events)
				allies.remove_at(pick)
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
				_strike_unit(-1, s.idx, hi, 1, q, events)
	var all_u: Array = []
	for r in range(2):
		all_u.append_array(s.rows[r])
	# Deterministic timestamp order (uid ascending).
	all_u.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	for u: Unit in all_u:
		if not (u in s.rows[u.row]):
			continue
		_src = u.uid
		_why = {FrontCards.C_FLAK_TURRET: "turret", FrontCards.C_BURST_TROOPER: "grow", FrontCards.C_HILL_COMMANDER: "druid"}.get(u.card_id, "card")
		match u.card_id:
			FrontCards.C_FLAK_TURRET:
				var rival := round_leader(s.idx)
				if rival >= 0:
					var pool: Array = []
					pool.append_array(seats[rival].rows[0])
					pool.append_array(seats[rival].rows[1])
					if not pool.is_empty():
						_strike_unit(s.idx, rival, pool[_rng.randi_range(0, pool.size() - 1)], 1, q, events)
			FrontCards.C_BURST_TROOPER:
				_buff_unit(s, u, 1, events)
			FrontCards.C_HILL_COMMANDER:
				for ally: Unit in s.rows[FrontCards.Row.FRONT]:
					_buff_unit(s, ally, 1, events)
	if not q.is_empty():
		_drain_queue(q, events)

func _finish_round(events: Array) -> void:
	round_over = true
	var q: Array = []
	for s in seats:
		for r in range(2):
			for u: Unit in s.rows[r].duplicate():
				if u.card_id in [FrontCards.C_BARREL, FrontCards.C_HOLO_DECOY, FrontCards.C_SUPPLY_CRATE]:
					_trigger_last_wish(s, u, q, events)
	if not q.is_empty():
		_drain_queue(q, events)
	var scores: Array[int] = []
	for s in seats:
		var p := seat_power(s.idx)
		scores.append(p)
		s.total_power += p
		s.round_powers.append(p)
	var order: Array[int] = []
	for i in range(seat_count):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return scores[a] > scores[b])
	var best_p := scores[order[0]]
	var winners: Array[int] = []
	for i in order:
		if scores[i] == best_p:
			winners.append(i)
			seats[i].crowns += 1
	if seat_count == 2:
		for w in winners:
			seats[w].points += 1
	else:
		var place := 0
		for k in range(order.size()):
			if k > 0 and scores[order[k]] < scores[order[k - 1]]:
				place = k
			if place < BRAWL_PTS.size():
				seats[order[k]].points += BRAWL_PTS[place]
	var crowns: Array[int] = []
	var pts: Array[int] = []
	for s in seats:
		crowns.append(s.crowns)
		pts.append(s.points)
	events.append({
		"ev": Ev.ROUND_END, "round": round_no, "scores": scores,
		"winners": winners, "crowns": crowns, "points": pts,
	})
	var done := round_no >= MAX_ROUNDS
	if seat_count == 2:
		for s in seats:
			if s.crowns >= DUEL_WIN_CROWNS:
				done = true
	if done:
		match_over = true
		events.append({"ev": Ev.MATCH_END, "standings": standings()})

func standings() -> Array[int]:
	var order: Array[int] = []
	for i in range(seat_count):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var sa := seats[a]
		var sb := seats[b]
		if seat_count == 2:
			if sa.crowns != sb.crowns:
				return sa.crowns > sb.crowns
		else:
			if sa.points != sb.points:
				return sa.points > sb.points
			if sa.crowns != sb.crowns:
				return sa.crowns > sb.crowns
		return sa.total_power > sb.total_power)
	return order

# --- What-if copies (bot lookahead, player forecasts) --------------------------------------

## Copy to try plays on. Card instances never change, so only units and lists are copied.
func clone() -> FrontSim:
	var c := FrontSim.new()
	c.seat_count = seat_count
	c.simultaneous = simultaneous
	c.round_no = round_no
	c.step_no = step_no
	c.turn_seat = turn_seat
	c.turn_in_round = turn_in_round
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
		n.crowns = s.crowns
		n.points = s.points
		for r in range(2):
			for u: Unit in s.rows[r]:
				n.rows[r].append(u.copy())
		c.seats.append(n)
	return c

## Rebuilds a table from what one player can see (`public_state()` plus their own hand and
## discard), so a client can forecast its own plays with the real rules.
static func from_public(state: Dictionary, my_seat: int, hand_ids: Array, discard_ids: Array) -> FrontSim:
	var c := FrontSim.new()
	var list: Array = state.get("seats", [])
	c.seat_count = list.size()
	c.simultaneous = bool(state.get("simultaneous", false))
	c.round_no = int(state.get("round", 1))
	for sd: Dictionary in list:
		var n := Seat.new()
		n.idx = int(sd.seat)
		n.faction = int(sd.faction)
		n.hexes = (sd.hexes as Array).duplicate()
		n.passed = bool(sd.passed)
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
				n.rows[r].append(u)
				c._next_uid = maxi(c._next_uid, u.uid + 1)
		c.seats.append(n)
	return c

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
		for r in range(2):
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
	mix.call(turn_seat)
	mix.call(1 if match_over else 0)
	for s in seats:
		mix.call(s.energy)
		mix.call(s.crowns)
		mix.call(s.points)
		mix.call(s.total_power)
		mix.call(1 if s.passed else 0)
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
		for r in range(2):
			for u: Unit in s.rows[r]:
				mix.call(u.uid * 43 + u.card_id * 13 + u.power * 7 + (1 if u.shield else 0))
	return int(st[0])

# --- Target Selection & Public State -----------------------------------------------------

func _pick_rival_seat(self_seat: int, req: int) -> int:
	if req >= 0 and req < seat_count and req != self_seat:
		return req
	var ldr := round_leader(self_seat)
	if ldr >= 0:
		return ldr
	return (self_seat + 1) % seat_count

func _find_unit(seat_idx: int, uid: int) -> Unit:
	if seat_idx < 0 or seat_idx >= seat_count or uid <= 0:
		return null
	for r in range(2):
		for u: Unit in seats[seat_idx].rows[r]:
			if u.uid == uid:
				return u
	return null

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
			"locked": s.pending != null,
			"mulligan_done": s.mulligan_done,
			"rerolls_left": s.rerolls_left,
			"crowns": s.crowns,
			"points": s.points,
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
		"turn_seat": turn_seat,
		"simultaneous": simultaneous,
		"leader": round_leader(),
		"round_over": round_over,
		"match_over": match_over,
		"seats": seat_rows,
	}
