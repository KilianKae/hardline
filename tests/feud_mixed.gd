extends RefCounted
## Two like armies of every kind for the same money, in ranks: what each kind fells for its price.
## (feud_balance_test.gd; the same count in the simulation of BAR's units gives its figures.)

const D = preload("res://scripts/feud/feud_data.gd")
const U := D.Unit
const RANKS := {false: [U.RIDERS, U.SPEARS, U.AXES, U.ARCHERS], true: [U.RIDERS, U.KNIGHTS, U.ARMS, U.SPEARS, U.AXES, U.ARCHERS, U.CROSSBOWS]}
const PURSE := 2400.0
const FIGHTS := 10

## Kind -> iron felled for each iron spent.
static func kills(castle: bool) -> Dictionary:
	var spent := {}
	var felled := {}
	for f in FIGHTS:
		var sim := FeudSim.new()
		sim.start(f + 1)
		for s in sim.sides:
			s.food = 1e6
			for t: int in s.auto:
				s.auto[t] = true
		var all := []
		var mid := Vector2(82, 98)
		var kinds: Array = RANKS[castle]
		for side in 2:
			var out := -1.0 if side == 0 else 1.0
			var ids := []
			var back := 16.0
			for t: int in kinds:
				var n := maxi(1, roundi(PURSE / kinds.size() / (float(D.UNITS[t].iron) + float(D.UNITS[t].food) * 0.25)))
				for i in n:
					var c := sim.add_unit(side, t, mid + Vector2(out * (back + i / 16 * 2.3), (i % 16 - (mini(n, 16) - 1) * 0.5) * 2.3 + (f % 5) * 0.1))
					all.append(c)
					ids.append(c.id)
					spent[t] = float(spent.get(t, 0.0)) + float(D.UNITS[t].iron)
				back += (n - 1) / 16 * 2.3 + 2.6
			sim.order_move(ids, mid + Vector2(-out * 20, 0), true)
		for i in 900:
			sim.step()
			if i % 20 == 0 and (sim.side_units(0).size() < 2 or sim.side_units(1).size() < 2):   # the Lord alone
				break
		for c: FeudSim.Unit in all:
			felled[c.type] = float(felled.get(c.type, 0.0)) + c.felled
	for t: int in felled:
		felled[t] /= spent[t]
	return felled
