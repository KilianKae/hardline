class_name FrontBot
extends RefCounted
## Tactical AI for Frontline (0 = Easy, 1 = Normal, 2 = Hard).
## Normal and Hard try each play on a copy of the table (`FrontSim.clone`) and score
## the board it leaves, using only what a player in that seat can see: never rival
## hands or deck order. Hard also aims precisely and plans which rounds to fight for.

## What an average card is worth in Power; used to weigh drawing, saving and catching up.
const CARD_VALUE := 6.5
## Hard's duel plan: stop at this lead, or give the round up this far behind.
const PASS_LEAD := 11
const PASS_BEHIND := 15

## How sloppy Normal is: Power it misjudges a play by, and how often it aims carelessly.
var noise := 5.0
var aim_miss := 0.7

var skill := 1
var _rng := RandomNumberGenerator.new()

func _init(p_skill: int = 1, p_seed: int = 0) -> void:
	skill = clampi(p_skill, 0, 2)
	_rng.seed = p_seed if p_seed != 0 else randi()

## Returns a bitmask of up to 2 hand indices to mulligan.
func pick_mulligan(hand: Array[int]) -> int:
	if skill == 0:
		return 0
	# Situational cards are weak openers, and a second copy of one is worse.
	var weak := [FrontCards.C_REPAIR_BAY, FrontCards.C_BOUNTY, FrontCards.C_OVERCHARGE]
	if skill == 2:
		weak.append_array([FrontCards.C_SPOTTER, FrontCards.C_FORTIFY])
	var mask := 0
	var swaps := 0
	for i in range(hand.size()):
		if swaps < FrontSim.MAX_MULLIGAN and hand[i] in weak:
			mask |= 1 << i
			swaps += 1
	return mask

## Returns {card_idx, row, target_seat, target_uid} where card_idx == -1 means PASS.
func choose_action(sim: FrontSim, seat_idx: int) -> Dictionary:
	var s := sim.seats[seat_idx]
	var hand := s.hand
	if s.passed or hand.is_empty():
		return _pass()
	var rival := _best_rival(sim, seat_idx)

	# Easy plays any card at the default target, and only passes on a won round.
	if skill == 0:
		if _rivals_done(sim, seat_idx) and sim.seat_power(seat_idx) > sim.seat_power(rival):
			return _pass()
		var pick := _rng.randi_range(0, hand.size() - 1)
		return _act(pick, sim.play_options(seat_idx, hand[pick], rival)[0])

	var plays := _score_plays(sim, seat_idx, hand, rival)
	if _should_pass(sim, seat_idx, rival, plays):
		return _pass()
	# Everyone else is done: win with the least, keep the rest for later rounds.
	if skill == 2 and _rivals_done(sim, seat_idx):
		var cheapest := {}
		for p: Dictionary in plays:
			if int(p.gap) > 0 and (cheapest.is_empty() or float(p.keep) < float(cheapest.keep)):
				cheapest = p
		if not cheapest.is_empty():
			return cheapest.act
	var best: Dictionary = plays[0]
	for p: Dictionary in plays:
		if float(p.score) > float(best.score):
			best = p
	# Nothing helps: better to stop than to throw a card away.
	if float(best.score) < -1.0 and not _must_win(sim, seat_idx) and sim.seat_power(seat_idx) > 0:
		return _pass()
	return best.act

func _pass() -> Dictionary:
	return {"card_idx": -1, "row": 0, "target_seat": -1, "target_uid": -1}

func _act(card_idx: int, opt: Dictionary) -> Dictionary:
	return {"card_idx": card_idx, "row": int(opt.row), "target_seat": int(opt.seat), "target_uid": int(opt.uid)}

## Tries every distinct card (and aim) and returns [{act, score, gap, keep}]:
## `gap` is my lead over the rival right after it, `keep` what the card is worth saving.
func _score_plays(sim: FrontSim, seat_idx: int, hand: Array[int], rival: int) -> Array:
	var before := _board_value(sim, seat_idx, rival)
	var hand_before := hand.size()
	var out: Array = []
	var seen := {}
	for i in range(hand.size()):
		var cid := hand[i]
		if seen.has(cid):
			continue
		seen[cid] = true
		var d := FrontCards.get_card(cid)
		var opts := sim.play_options(seat_idx, cid, rival)
		if skill == 1 and _rng.randf() < aim_miss:
			opts = [opts[_rng.randi_range(0, opts.size() - 1)]]
		var best_v := -INF
		var best_o: Dictionary = opts[0]
		var best_gap := 0
		for o: Dictionary in opts:
			var c := sim.clone()
			c.try_play(seat_idx, i, int(o.row), int(o.seat), int(o.uid))
			var v := _board_value(c, seat_idx, rival) - before
			var drawn := c.seats[seat_idx].hand_insts.size() - (hand_before - 1)
			v += float(drawn) * _draw_value(sim, seat_idx)
			if v > best_v:
				best_v = v
				best_o = o
				best_gap = c.seat_power(seat_idx) - _top_rival_power(c, seat_idx)
		var keep := best_v + (4.0 if bool(d.ace) else 0.0)
		if skill == 1:
			best_v += _rng.randf_range(-noise, noise)
		elif sim.round_no == 1 and bool(d.ace):
			best_v -= 2.0
		out.append({"act": _act(i, best_o), "score": best_v, "gap": best_gap, "keep": keep})
	return out

## A drawn card counts nearly in full while later rounds remain to play it in.
func _draw_value(sim: FrontSim, seat_idx: int) -> float:
	if _is_last_round(sim, seat_idx):
		return 0.75 * CARD_VALUE
	return 0.9 * CARD_VALUE

func _board_value(sim: FrontSim, seat_idx: int, rival: int) -> float:
	var v := _side_value(sim, seat_idx, rival)
	if sim.seat_count == 2:
		return v - _side_value(sim, rival, seat_idx)
	# At a full table hurting one rival helps everybody else too.
	var mine := sim.seat_power(seat_idx)
	for other in sim.seats:
		if other.idx != seat_idx:
			var near := absi(sim.seat_power(other.idx) - mine) <= 12
			v -= (0.7 if near else 0.4) * _side_value(sim, other.idx, seat_idx)
	return v

## Power now, plus what the pieces on this side should still earn.
func _side_value(sim: FrontSim, seat_idx: int, foe: int) -> float:
	var s := sim.seats[seat_idx]
	var v := float(sim.seat_power(seat_idx))
	var turns := 0.0 if s.passed else float(mini(4, s.hand_insts.size()))
	var later := not _is_last_round(sim, seat_idx)
	var front: int = s.rows[0].size()
	var n: int = front + s.rows[1].size()
	var foe_units: int = sim.seats[foe].rows[0].size() + sim.seats[foe].rows[1].size()
	for r in range(2):
		for u: FrontSim.Unit in s.rows[r]:
			v += (1.4 if u.shield else 0.0) + (1.2 if u.ward else 0.0) - (1.3 if u.marked else 0.0)
			if u.carryover and later:
				v += 0.7 * float(u.base_power)
			match u.card_id:
				FrontCards.C_FLAK_TURRET: v += 0.8 * turns
				FrontCards.C_BURST_TROOPER: v += turns
				FrontCards.C_HILL_COMMANDER: v += turns * float(maxi(1, front)) * 0.9
				FrontCards.C_SUPPLY_CRATE: v += 2.0 * float(mini(2, n))
				FrontCards.C_BARREL: v += 2.6 if foe_units > 0 else 1.5
				FrontCards.C_HOLO_DECOY: v += 0.8 * CARD_VALUE if later else 0.0
		match int(s.hexes[r]):
			FrontCards.Hex.NAPALM: v -= turns * 0.9
			FrontCards.Hex.EMP: v -= turns * 0.6
			FrontCards.Hex.HASTE: v += turns * (0.8 if r == 0 else 0.3)
			FrontCards.Hex.FORTIFY: v += turns * 0.25
	return v

func _should_pass(sim: FrontSim, seat_idx: int, rival: int, plays: Array) -> bool:
	var s := sim.seats[seat_idx]
	var my_p := sim.seat_power(seat_idx)
	var lead := my_p - _top_rival_power(sim, seat_idx)
	# Everyone else is done and I lead: the round is already mine.
	if _rivals_done(sim, seat_idx):
		if lead > 0:
			return true
		if _must_win(sim, seat_idx):
			return false
		# Chase only when a card or two gets there.
		for p: Dictionary in plays:
			if int(p.gap) > 0:
				return false
		var reach := 1.0 if skill == 1 else 2.0
		return float(-lead) > reach * CARD_VALUE or s.hand_insts.size() < 3
	if _must_win(sim, seat_idx):
		return false
	if sim.seat_count > 2:
		return my_p > 0 and lead >= 16 and s.hand_insts.size() <= 4
	var rival_hand := sim.seats[rival].hand_insts.size()
	if skill == 1:
		return my_p > 0 and lead >= 15 and s.hand_insts.size() <= 5
	# Lead by about two cards and stop: the rival overspends or gives up the round.
	if lead >= PASS_LEAD and s.hand_insts.size() >= rival_hand - 1:
		return true
	# Hopeless: cut losses and win the next two with more cards.
	return lead <= -PASS_BEHIND and s.hand_insts.size() >= 2

func _is_last_round(sim: FrontSim, seat_idx: int) -> bool:
	return sim.round_no >= FrontSim.MAX_ROUNDS or (sim.seat_count == 2
		and sim.seats[0].crowns >= 1 and sim.seats[1].crowns >= 1 and seat_idx >= 0)

func _must_win(sim: FrontSim, seat_idx: int) -> bool:
	if sim.round_no >= FrontSim.MAX_ROUNDS:
		return true
	return sim.seat_count == 2 and sim.seats[1 - seat_idx].crowns >= FrontSim.DUEL_WIN_CROWNS - 1

func _rivals_done(sim: FrontSim, seat_idx: int) -> bool:
	for other in sim.seats:
		if other.idx != seat_idx and not other.passed:
			return false
	return true

func _top_rival_power(sim: FrontSim, seat_idx: int) -> int:
	return sim.seat_power(sim.round_leader(seat_idx))

func _best_rival(sim: FrontSim, seat_idx: int) -> int:
	var ldr := sim.round_leader(seat_idx)
	return ldr if ldr >= 0 else (seat_idx + 1) % sim.seat_count
