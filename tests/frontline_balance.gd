extends SceneTree
## Frontline's balance lab: plays every faction against every other and prints one JSON line
## of raw counts. `tools/frontline_balance.py` runs many of these side by side and reports.
##   --pilot=easy|normal|hard|expert   who plays both seats
##   --games=<n>                       matches per ordered pair of factions
##   --seed=<n>
##   --only=<faction>                  only the pairs with this faction in them
##   --draft=random                    take any offered card, to measure what each is worth
## Expert is not in the game: it plays each promising move out to the end of the match many
## times against hands it can only guess, and shows what a deck can do in good hands.

const ROLLOUTS := 8
const WIDTH := 4

var pilot := "hard"
var games := 20
var seed_n := 1
var only := -1
var random_draft := false

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--pilot": pilot = v
			"--games": games = int(v)
			"--seed": seed_n = int(v)
			"--only": only = int(v)
			"--draft": random_draft = v == "random"
	var out := {"wins": {}, "games": {}, "first": 0, "total": 0, "rounds": 0, "plays": 0, "won3": 0,
		"draft": {}, "draft_won": {}, "scores": [{}, {}, {}, {}], "played": {}, "played_won": {}, "power": [0, 0, 0, 0], "power_n": [0, 0, 0, 0], "peak": [0, 0, 0, 0]}
	var n := seed_n * 1000003
	for fa in range(4):
		for fb in range(4):
			if fa == fb or (only >= 0 and fa != only and fb != only):
				continue
			var key := "%d%d" % [fa, fb]
			out.wins[key] = 0
			out.games[key] = games
			for _g in range(games):
				n += 1
				_match(fa, fb, n, key, out)
	print("LAB ", JSON.stringify(out))
	quit(0)

func _match(fa: int, fb: int, n: int, key: String, out: Dictionary) -> void:
	var level: int = {"easy": 0, "normal": 1, "hard": 2, "expert": 2}[pilot]
	var sim := FrontSim.new()
	sim.setup(2, [fa, fb], n)
	var bots := [FrontBot.new(level, n * 3), FrontBot.new(level, n * 3 + 1)]
	for i in range(2):
		sim.apply_mulligan(i, bots[i].pick_mulligan(sim.seats[i].hand))
	var used := [{}, {}]
	while not sim.match_over:
		var took := _draft(sim, bots, random_draft)
		sim.start_round()
		while not sim.round_over:
			var c := sim.turn_seat
			var act: Dictionary = _expert(sim, c, bots[c], n) if pilot == "expert" else bots[c].choose_action(sim, c)
			if int(act.card_idx) >= 0:
				used[c][sim.seats[c].hand[int(act.card_idx)]] = true
				out.plays += 1
			sim.submit_action(c, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
		for i in range(took.size()):
			var id := str(took[i])
			out.draft[id] = int(out.draft.get(id, 0)) + 1
			out.draft_won[id] = int(out.draft_won.get(id, 0)) + int(sim.seats[i].round_powers[-1] > sim.seats[1 - i].round_powers[-1])
	var won := int(sim.standings()[0])
	out.wins[key] += int(won == 0)
	out.first += int(won == 0)
	out.total += 1
	out.rounds += sim.round_no
	for i in range(2):
		var f: int = [fa, fb][i]
		for cid: int in used[i]:
			if int(FrontCards.get_card(cid).faction) != f:
				continue
			out.played[str(cid)] = int(out.played.get(str(cid), 0)) + 1
			out.played_won[str(cid)] = int(out.played_won.get(str(cid), 0)) + int(won == i)
		for p: int in sim.seats[i].round_powers:
			out.power[f] += p
			out.power_n[f] += 1
			out.peak[f] = maxi(out.peak[f], p)
			out.scores[f][str(p)] = int(out.scores[f].get(str(p), 0)) + 1

## The cards both seats took, none before the first round.
func _draft(sim: FrontSim, bots: Array, at_random := false) -> Array:
	var took := []
	if sim.round_no > 0:
		sim.make_offers()
		for i in range(2):
			var pick: int = randi() % sim.seats[i].offer.size() if at_random else bots[i].pick_draft(sim, i)
			took.append(sim.seats[i].offer[pick])
			sim.pick_draft(i, pick)
	return took

func _expert(sim: FrontSim, me: int, bot: FrontBot, n: int) -> Dictionary:
	var hand := sim.seats[me].hand
	if hand.is_empty():
		return bot._pass()
	var plays := bot._score_plays(sim, me, hand, sim.foes[me])
	plays.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.score) > float(b.score))
	var tries: Array = plays.slice(0, WIDTH).map(func(p: Dictionary) -> Dictionary: return p.act)
	tries.append(bot._pass())
	var best: Dictionary = tries[0]
	var best_v := -INF
	for act: Dictionary in tries:
		var v := 0.0
		for k in range(ROLLOUTS):
			v += _rollout(sim, me, act, n * 7919 + sim.step_no * 101 + k)
		if v > best_v:
			best_v = v
			best = act
	return best

## The rival's hand is reshuffled with their deck first: a guess, never a peek.
func _rollout(sim: FrontSim, me: int, act: Dictionary, s: int) -> float:
	var c := sim.clone()
	c._rng.seed = s
	var foe := c.seats[c.foes[me]]
	var size := foe.hand_insts.size()
	var pool := foe.hand_insts + foe.deck_insts
	FrontSim.shuffle_array(pool, c._rng)
	foe.hand_insts.assign(pool.slice(0, size))
	foe.deck_insts.assign(pool.slice(size))
	FrontSim.shuffle_array(c.seats[me].deck_insts, c._rng)
	c.submit_action(me, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
	var b := [FrontBot.new(2, s + 1), FrontBot.new(2, s + 2)]
	while true:
		while not c.round_over:
			var t := c.turn_seat
			var a: Dictionary = b[t].choose_action(c, t)
			c.submit_action(t, int(a.card_idx), int(a.row), int(a.target_seat), int(a.target_uid))
		if c.match_over:
			break
		_draft(c, b)
		c.start_round()
	return float(c.standings()[0] == me)
