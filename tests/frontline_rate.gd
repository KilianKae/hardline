extends SceneTree
## Rates single cards and pairs, to catch the ones that are too strong. Two ways:
## 1. On paper (`swing`, `tail`): no game, only what cards do on a test board and whether they
##    ever stop. Takes a moment; frontline_sim_test.gd runs it over every card and pair.
## 2. In play: the same must-win rounds with and without the cards in the opening hand. Whole
##    matches hide a card that wins its round, as a bot far behind gives that round up and wins
##    the next two; here nobody can. `tools/frontline_balance.py --rate` runs it and reports.
##      --f=<faction> --sets=<id>.<id>/<id>/... --games=<n per foe> --seed=<n> --pilot=hard|normal
##    The foes are all four factions: a mirror match starts near 50%, where a change shows best.

const ALLY := 4      # Power of the test board's own units
const RIVAL := 5
const TOUGH := 60    # rivals that outlast every strike, to see what never stops
const TURNS := 12
const DRAWN := 6.5   # a card in hand, as FrontBot counts it

## The lead the cards bring by the end of each turn, played one a turn on a board with two
## units in every row and then left alone.
static func swing(ids: Array, rival_power := RIVAL) -> Array[float]:
	var sim := FrontSim.new()
	sim.setup(2, [FrontCards.Faction.VANGUARD, FrontCards.Faction.ORDNANCE], 7)
	sim.start_round()
	for i in range(2):
		for r: int in [0, 0, 1, 1]:
			sim._spawn_unit(sim.seats[i], r, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, i, true), [ALLY, rival_power][i], false, false, [])
	var s := sim.seats[0]
	var bot := FrontBot.new(2, 1)
	var out: Array[float] = []
	var before := sim.lead(0)
	var drawn := 0
	s.hand_insts.clear()
	for t in range(TURNS):
		if t < ids.size():
			s.hand_insts.append(FrontSim.CardInst.new(9000 + t, int(ids[t]), 0, true))
			var act: Dictionary = bot._score_plays(sim, 0, s.hand, 1)[0].act
			sim.try_play(0, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
			drawn += s.hand_insts.size()
			s.hand_insts.clear()
		for x in sim.seats:
			sim._end_of_turn_triggers(x, [])
		out.append(sim.lead(0) - before + DRAWN * drawn)
	return out

## What the cards still gain each turn, long after they were played.
static func tail(ids: Array) -> float:
	var w := swing(ids, TOUGH)
	return (w[TURNS - 1] - w[TURNS - 5]) / 4.0

func _initialize() -> void:
	var o := {"f": "0", "sets": "", "games": "50", "seed": "1", "pilot": "hard"}
	for a in OS.get_cmdline_user_args():
		o[a.get_slice("=", 0).trim_prefix("--")] = a.get_slice("=", 1)
	var f := int(o.f)
	var out := {}
	for name: String in ["none"] + Array(str(o.sets).split("/", false)):
		var ids: Array = [] if name == "none" else Array(name.split("."))
		out[name] = {}
		for foe in range(4):
			var won := 0
			for k in range(int(o.games)):
				# The same deals for every set, so only the cards differ.
				won += _round(f, foe, int(o.seed) * 1000003 + foe * 100000 + k, ids, 1 if o.pilot == "normal" else 2)
			out[name][str(foe)] = [won, 2 * int(o.games)]
	print("LAB ", JSON.stringify(out))
	quit(0)

## One must-win round: 2 for a win, 1 for a tie, 0 for a loss.
func _round(f: int, foe: int, n: int, ids: Array, skill: int) -> int:
	var sim := FrontSim.new()
	sim.setup(2, [f, foe], n)
	for i in range(ids.size()):
		sim.seats[0].hand_insts[i].card_id = int(ids[i])
	for s in sim.seats:
		sim.apply_mulligan(s.idx, 0)
		s.crowns = 1
		s.round_powers.append(0)
	sim.round_no = FrontSim.MAX_ROUNDS - 1
	sim.start_round()
	var bots := [FrontBot.new(2, n * 3), FrontBot.new(skill, n * 3 + 1)]
	while not sim.round_over:
		var c := sim.turn_seat
		var act: Dictionary = bots[c].choose_action(sim, c)
		sim.submit_action(c, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
	return 1 + signi(sim.seats[0].round_powers[-1] - sim.seats[1].round_powers[-1])
