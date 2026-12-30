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
			1: v = 3.4 * n * sim.standing() / sim.heroes  # a card for everybody, or most of them
			2: v = 4.0 * mini(n + 1, sim.seats[0].rows[0].size() + sim.seats[0].rows[1].size())
			3: v = 3.2 * mini(n, sim.seats[0].rows[0].size() + sim.seats[0].rows[1].size())
		if v >= 0.7 * 3.0 * n and v > best_v:
			best_v = v
			best = h
	return best

# --- Between battles: what a bot hero picks, and what is picked for whoever runs out of time ---

## Its next card out: the plainest one that was never upgraded, or -1 to keep them all.
static func pick_drop(war: FrontWar, hero: int) -> int:
	var h := war.heroes[hero]
	var deck := (h.run as FrontRun).deck
	if int(h.drops) < 1 or deck.size() <= FrontWar.MIN_DECK:
		return -1
	var worst := 0
	for i in range(deck.size()):
		if _keep_worth(deck[i]) < _keep_worth(deck[worst]):
			worst = i
	return worst

static func _keep_worth(id: int) -> float:
	return float(FrontBot.DRAFT_WORTH.get(FrontCards.base(id), 30)) + (20.0 if id >= FrontCards.UP else 0.0)

## One of war.roads. `greedy` goes where relics and rewards are, `safe` round every lieutenant
## it can avoid, `random` anywhere. Looks two stops ahead, as a player with the map would.
static func pick_road(war: FrontWar, policy := "greedy", rng: RandomNumberGenerator = null) -> int:
	if policy == "random" and rng != null:
		return war.roads[rng.randi_range(0, war.roads.size() - 1)]
	var best := war.roads[0]
	for id in war.roads:
		if _road_worth(war, id, policy, 2) > _road_worth(war, best, policy, 2):
			best = id
	return best

static func _road_worth(war: FrontWar, id: int, policy: String, ahead: int) -> float:
	const GREEDY := {FrontCampaign.Stop.ELITE: 6.0, FrontCampaign.Stop.SHRINE: 5.0, FrontCampaign.Stop.FORGE: 4.0, FrontCampaign.Stop.FIGHT: 3.0,
		FrontCampaign.Stop.EVENT: 2.0, FrontCampaign.Stop.MERCHANT: 2.0, FrontCampaign.Stop.CAMP: 2.0}
	const SAFE := {FrontCampaign.Stop.ELITE: -4.0, FrontCampaign.Stop.SHRINE: 5.0, FrontCampaign.Stop.FORGE: 4.0, FrontCampaign.Stop.FIGHT: 3.0,
		FrontCampaign.Stop.EVENT: 2.5, FrontCampaign.Stop.MERCHANT: 2.0, FrontCampaign.Stop.CAMP: 2.0}
	var s: Dictionary = FrontCampaign.act_map(war.seed, war.act)[id]
	var v := float((SAFE if policy == "safe" else GREEDY).get(int(s.kind), 0.0))
	if int(s.kind) == FrontCampaign.Stop.CAMP and war.lives < war.max_lives():
		v += 6.0
	if int(s.kind) == FrontCampaign.Stop.MERCHANT:
		v += minf(5.0, war.heroes.reduce(func(sum: int, h: Dictionary) -> int: return sum + int(h.gold), 0) / 25.0 / war.heroes.size())
	if ahead > 0:
		var on := -INF
		for next: int in s.next:
			on = maxf(on, _road_worth(war, next, policy, ahead - 1))
		v += 0.8 * maxf(on, -99.0)
	return v

static func pick_relic(war: FrontWar) -> int:
	return war.shrine[0]

static func pick_camp(war: FrontWar, _hero: int) -> FrontWar.Camp:
	return FrontWar.Camp.REST if war.lives < war.max_lives() else FrontWar.Camp.TRAIN

## The index of what to buy next, or -1 when there is nothing left worth its gold.
static func pick_buy(war: FrontWar, hero: int) -> int:
	var h := war.heroes[hero]
	var items: Array = (h.stall as Dictionary).get("items", [])
	var best := -1
	var best_v := 0.0
	for i in range(items.size()):
		if not war.can_buy(hero, i):
			continue
		var it: Dictionary = items[i]
		var v := 0.0
		match str(it.kind):
			"life": v = 1000.0
			"relic": v = 500.0
			"card": v = FrontWar.worth(h.run, int(it.id))
			"drop": v = 45.0
		if v > best_v:
			best_v = v
			best = i
	return best

## The first answer the warband can bear whose promise is worth most.
static func pick_event(war: FrontWar, who: Array) -> int:
	var best := -1
	var best_v := -INF
	for i in range(war.options().size()):
		if war.can_choose(i, who):
			var v := _event_worth(war, war.options()[i].do)
			if v > best_v:
				best_v = v
				best = i
	return best

static func _event_worth(war: FrontWar, what: Dictionary) -> float:
	const WORTH := {"gold": 1.0, "drops": 25.0, "reward": 40.0, "forge": 45.0, "upgrade": 35.0, "supplies": 40.0, "warpath": -45.0,
		"morale": 25.0, "relic": 80.0, "shrine": 45.0, "lose_relic": -75.0}
	var v := 0.0
	for key: String in what:
		match key:
			"life": v += (90.0 if war.lives < war.max_lives() else 0.0) if int(what.life) > 0 else -120.0 * -int(what.life) - (80.0 if war.lives <= 2 else 0.0)
			"card": v += float(FrontBot.DRAFT_WORTH.get(int(what.card), 30)) - 45.0
			"odds":
				for d: Dictionary in what.odds:
					v += _event_worth(war, d) / (what.odds as Array).size()
			_: v += float(WORTH.get(key, 0.0)) * int(what[key]) if WORTH.has(key) else 0.0
	return v
