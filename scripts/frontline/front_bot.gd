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
## At a bigger table every round counts, so it holds on longer.
const PASS_BEHIND_PARTY := 22
## The lead at which one more card rarely saves the rival: time to ring the Last Bell.
const BELL_LEAD := 7

## How often a drafted card's round is won, in percent, over 19,000 Hard duels with random
## picks (tools/frontline_balance.py --pilots hard --games 200 --draft).
const DRAFT_WORTH := {
	FrontCards.C_AEGIS_CORE: 62, FrontCards.C_REPAIR_BAY: 59, FrontCards.C_DROP_POD: 57,
	FrontCards.C_RECON_DRONE: 55, FrontCards.C_BARREL: 55, FrontCards.C_ROCKET_TROOPER: 54,
	FrontCards.C_HEAVY_GUNNER: 54, FrontCards.C_LASER_SNIPER: 54, FrontCards.C_DEMOLITIONIST: 53,
	FrontCards.C_FLAK_TURRET: 53, FrontCards.C_JUGGERNAUT: 53, FrontCards.C_ARMOR_TECH: 49,
	FrontCards.C_BURST_TROOPER: 49, FrontCards.C_BLACKOUT: 49, FrontCards.C_JAMMER: 49,
	FrontCards.C_GHOST_OP: 48, FrontCards.C_BOUNTY: 47, FrontCards.C_HILL_COMMANDER: 47,
	FrontCards.C_SQUAD_CAPTAIN: 47, FrontCards.C_HOLO_DECOY: 47, FrontCards.C_FIELD_MEDIC: 45,
	FrontCards.C_JUMP_SQUAD: 44, FrontCards.C_SHOTGUNNER: 44, FrontCards.C_SPOTTER: 44,
	FrontCards.C_BREACHER: 44, FrontCards.C_RIOT_GUARD: 43, FrontCards.C_SUPPLY_CRATE: 43,
	FrontCards.C_TELEPORTER: 43, FrontCards.C_OVERCHARGE: 42, FrontCards.C_SMG_RUNNER: 42,
	FrontCards.C_EMP_PULSE: 41, FrontCards.C_BUNKER_WALL: 40, FrontCards.C_FORTIFY: 39,
	FrontCards.C_FRAG: 38,
	# Specials only meet their own faction, so these compare them with its normal cards.
	FrontCards.C_THIEF: 52, FrontCards.C_MIRROR: 50, FrontCards.C_PHOENIX: 49, FrontCards.C_KEEPER: 49,
	FrontCards.C_RIPTIDE: 48, FrontCards.C_FISHER: 48, FrontCards.C_BEAR: 48, FrontCards.C_DRUMMER: 47,
	FrontCards.C_ECHO: 47, FrontCards.C_BLESSING: 47, FrontCards.C_SENTINEL: 46, FrontCards.C_TRIAL: 46,
	FrontCards.C_COLOSSUS: 45, FrontCards.C_PRIEST: 44, FrontCards.C_SEED: 44, FrontCards.C_BELL: 40,
}  # the rest: 50

## How sloppy Normal is: Power it misjudges a play by, and how often it aims carelessly.
var noise := 5.0
var aim_miss := 0.7

## Style, for Conquest's rivals: the lead it stops at, and how far behind it gives up.
var pass_lead := PASS_LEAD
var pass_behind := PASS_BEHIND

var skill := 1
var _rng := RandomNumberGenerator.new()
var _sketch: FrontSim   # the table plays are tried on

## Cards that are worth more than their Power, see _side_value.
static var _busy := PackedByteArray()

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
		if swaps < FrontSim.MAX_MULLIGAN and FrontCards.base(hand[i]) in weak:
			mask |= 1 << i
			swaps += 1
	return mask

## Which offered card to take between rounds.
func pick_draft(sim: FrontSim, seat_idx: int) -> int:
	var offer := sim.seats[seat_idx].offer
	var best := 0
	var best_v := -INF
	for i in range(offer.size()):
		var v := float(DRAFT_WORTH.get(offer[i], 50)) + _rng.randf_range(0.0, [100.0, 14.0, 2.0][skill])
		if v > best_v:
			best_v = v
			best = i
	return best

## Returns {card_idx, row, target_seat, target_uid} where card_idx == -1 means PASS.
func choose_action(sim: FrontSim, seat_idx: int) -> Dictionary:
	var s := sim.seats[seat_idx]
	var hand := s.hand
	if s.passed or hand.is_empty():
		return _pass()
	var rival := sim.foes[seat_idx]

	# Easy plays any card at the default target, and only passes on a won round.
	if skill == 0:
		if sim.seats[rival].passed and sim.lead(seat_idx) + sim.pass_gain(seat_idx) > 0:
			return _pass()
		var pick := _rng.randi_range(0, hand.size() - 1)
		return _act(pick, sim.play_options(seat_idx, hand[pick], rival)[0])

	var plays := _score_plays(sim, seat_idx, hand, rival)
	if _should_pass(sim, seat_idx, rival, plays):
		# Ringing the Last Bell is a pass that also holds the rival back.
		for p: Dictionary in plays:
			if FrontCards.base(hand[int(p.act.card_idx)]) == FrontCards.C_BELL and sim.lead(seat_idx) > 0 and not sim.seats[rival].passed:
				return p.act
		return _pass()
	# Everyone else is done: win with the least, keep the rest for later rounds.
	if skill == 2 and sim.seats[rival].passed:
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
			_sketch = sim.what_if(_sketch)
			var c := _sketch
			c.try_play(seat_idx, i, int(o.row), int(o.seat), int(o.uid))
			var v := _board_value(c, seat_idx, rival) - before
			var drawn := c.seats[seat_idx].hand_insts.size() - (hand_before - 1)
			v += float(drawn) * _draw_value(sim, seat_idx)
			if v > best_v:
				best_v = v
				best_o = o
				best_gap = c.lead(seat_idx)
		if FrontCards.base(cid) == FrontCards.C_BELL:
			# Worth nothing on the board: it wins the round now, or it is thrown away.
			best_v = 20.0 if best_gap >= BELL_LEAD and not sim.seats[rival].passed else -20.0
		var keep := best_v + (4.0 if bool(d.ace) or FrontCards.is_special(cid) else 0.0)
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
	return _side_value(sim, seat_idx, rival) - _side_value(sim, rival, seat_idx)

## Power now, plus what the pieces on this side should still earn.
func _side_value(sim: FrontSim, seat_idx: int, foe: int) -> float:
	var s := sim.seats[seat_idx]
	var v := float(sim.seat_power(seat_idx))
	var turns := 0.0 if s.passed else float(mini(4, s.hand_insts.size()))
	if s.plays_left >= 0:
		turns = minf(turns, s.plays_left)
	if s.snared and turns > 0.0:
		v -= 3.5
	var later := not _is_last_round(sim, seat_idx)
	var front: int = s.rows[0].size()
	var foe_units: int = sim.seats[foe].rows[0].size() + sim.seats[foe].rows[1].size()
	if _busy.is_empty():
		_busy.resize(2 * FrontCards.UP)
		for id: int in [FrontCards.C_FLAK_TURRET, FrontCards.C_BURST_TROOPER, FrontCards.C_HILL_COMMANDER, FrontCards.C_BARREL, FrontCards.C_HOLO_DECOY,
				FrontCards.C_PHOENIX, FrontCards.C_SENTINEL, FrontCards.C_BEAR, FrontCards.C_SEED]:
			_busy[id] = 1
			_busy[id + FrontCards.UP] = 1
	for r in range(2):
		for u: FrontSim.Unit in s.rows[r]:
			if u.shield or u.ward or u.marked:
				v += (1.4 if u.shield else 0.0) + (1.2 if u.ward else 0.0) - (1.3 if u.marked else 0.0)
			if u.carryover and later:
				v += 0.7 * float(u.keep if u.keep > 0 else u.base_power)
			if _busy[u.card_id] == 0:
				continue
			match FrontCards.base(u.card_id):
				FrontCards.C_FLAK_TURRET: v += 0.8 * turns
				FrontCards.C_BURST_TROOPER: v += minf(turns, float(maxi(0, u.base_power + FrontSim.ENT_GROWTH - u.power)))
				FrontCards.C_HILL_COMMANDER: v += minf(turns * float(clampi(front, 1, FrontSim.DRUID_ALLIES)), float(FrontSim.DRUID_TOTAL - u.given)) * 0.9
				FrontCards.C_BARREL: v += 2.6 if foe_units > 0 else 1.5
				FrontCards.C_HOLO_DECOY: v += 0.8 * CARD_VALUE if later else 0.0
				FrontCards.C_PHOENIX: v += 2.0
				FrontCards.C_SENTINEL: v += 1.5 if front > 1 else 0.0
				FrontCards.C_BEAR: v += 0.6 * minf(FrontSim.REST_MAX, s.hand_insts.size()) if turns > 0.0 else 0.0
				FrontCards.C_SEED: v += 0.65 * FrontSim.SEED_GROWTH if u.timer > 0 and turns + 1.0 >= u.timer else 0.0
		match int(s.hexes[r]):
			FrontCards.Hex.NAPALM: v -= turns * 0.8 * FrontSim.WILDFIRE_DMG
			FrontCards.Hex.EMP: v -= turns * 0.6
			FrontCards.Hex.HASTE: v += turns * (0.8 if r == 0 else 0.3)
			FrontCards.Hex.FORTIFY: v += turns * 0.25
	return v

func _should_pass(sim: FrontSim, seat_idx: int, rival: int, plays: Array) -> bool:
	var s := sim.seats[seat_idx]
	var my_p := sim.seat_power(seat_idx)
	var lead := sim.lead(seat_idx) + sim.pass_gain(seat_idx)
	# Everyone else is done and I lead: the round is already mine.
	if sim.seats[rival].passed:
		if lead > 0:
			return true
		if _must_win(sim, seat_idx):
			return false
		# Chase only when a card or two gets there.
		for p: Dictionary in plays:
			if int(p.gap) > 0:
				return false
		if s.plays_left == 1:
			return true
		var reach := 1.0 if skill == 1 else 2.0
		return float(-lead) > reach * CARD_VALUE or s.hand_insts.size() < 3
	if _must_win(sim, seat_idx):
		return false
	var rival_hand := sim.seats[rival].hand_insts.size()
	if skill == 1:
		return my_p > 0 and lead >= 15 and s.hand_insts.size() <= 5
	# Lead by about two cards and stop: the rival overspends or gives up the round.
	if lead >= pass_lead and s.hand_insts.size() >= rival_hand - 1:
		return true
	# Hopeless: cut losses and win the next two with more cards.
	return lead <= -(pass_behind if sim.best_of() else PASS_BEHIND_PARTY) and s.hand_insts.size() >= 2

func _is_last_round(sim: FrontSim, seat_idx: int) -> bool:
	return sim.round_no >= FrontSim.MAX_ROUNDS or (sim.best_of()
		and sim.seats[seat_idx].crowns >= 1 and sim.seats[sim.foes[seat_idx]].crowns >= 1)

func _must_win(sim: FrontSim, seat_idx: int) -> bool:
	if sim.round_no >= FrontSim.MAX_ROUNDS:
		return true
	return sim.best_of() and sim.seats[sim.foes[seat_idx]].crowns >= FrontSim.DUEL_WIN_CROWNS - 1
