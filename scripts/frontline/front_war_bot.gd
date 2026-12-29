class_name FrontWarBot
extends FrontBot
## FrontBot at a co-op Conquest table: fills an empty hero's place, or leads the Warlord's
## side. Plays cards the same way; what differs is when a whole side has done enough.

## A bigger table swings further, so leads have to be bigger too.
static func scale_of(n: int) -> float:
	return 0.5 + 0.5 * n

func _should_pass(sim: FrontSim, seat_idx: int, rival: int, plays: Array) -> bool:
	var w := sim as FrontWarband
	var s := sim.seats[seat_idx]
	var k := scale_of(w.heroes)
	var lead := sim.lead(seat_idx) + sim.pass_gain(seat_idx)
	var boss := not w.is_hero(seat_idx)
	var foe_done := w.standing() == 0 if boss else sim.seats[rival].passed
	if foe_done:
		if lead > 0:
			return true
		if _must_win(sim, seat_idx):
			return false
		for p: Dictionary in plays:
			if int(p.gap) > 0:
				return false
		var hands := w.plays if boss else maxi(1, w.standing())
		return float(-lead) > 2.0 * CARD_VALUE * hands or s.hand_insts.size() < 3
	if _must_win(sim, seat_idx):
		return false
	# Cards left per card played in a turn, on both sides.
	var team := 0.0
	for i in range(w.heroes):
		team += sim.seats[i].hand_insts.size()
	team /= w.heroes
	var enemy := float(sim.seats[w.heroes].hand_insts.size()) / w.plays
	var mine := enemy if boss else team
	var theirs := team if boss else enemy
	if skill == 1:
		return lead >= 13.0 * k and mine <= 5.0
	if lead >= pass_lead * k and mine >= theirs - 1.0:
		return true
	return lead <= -pass_behind * k and s.hand_insts.size() >= 2

## Calls the Warcry when it pays, else -1 for no: the hero of these whose faction fits best.
static func pick_cry(sim: FrontWarband, who: Array) -> int:
	var best := -1
	var best_v := 5.0
	for h: int in who:
		if not sim.can_cry(h):
			return -1
		var n := 2 + sim.heroes
		var v := 0.0
		match sim.seats[h].faction:
			0: v = 2.6 * mini(n, sim.seats[sim.heroes].rows[0].size() + sim.seats[sim.heroes].rows[1].size())
			1: v = 5.0 * sim.standing()
			2: v = 3.0 * mini(n, sim.seats[0].rows[0].size() + sim.seats[0].rows[1].size())
			3: v = 3.2 * mini(n, sim.seats[0].rows[0].size() + sim.seats[0].rows[1].size())
		if v >= 0.7 * 3.0 * n and v > best_v:
			best_v = v
			best = h
	return best
