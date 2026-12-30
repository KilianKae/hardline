extends "res://tests/frontline_warband.gd"
## The campaign around the battles: maps, roads, gold, camps, events, saves, and whole wars.
##
##   $GODOT --headless --path . -s res://tests/frontline_campaign.gd [-- --seed=7]

const Stop := FrontCampaign.Stop
const SEEDS := 1500

func _initialize() -> void:
	_who = "frontline_campaign"
	OS.add_logger(_ears)
	_rng.seed = 7
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			_rng.seed = int(a.get_slice("=", 1))
	_check_maps()
	_check_content()
	_check_battles()
	_check_gold()
	_check_camp()
	_check_events()
	_check_saves()
	_check_broken_saves()
	_check_wars()
	_check(_ears.heard == 0, "%d script errors" % _ears.heard)
	print("[%s] %s" % [_who, "ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails])
	OS.remove_logger(_ears)
	quit(1 if _fails > 0 else 0)

# --- Maps -------------------------------------------------------------------------------------

func _check_maps() -> void:
	var kinds_seen := {}
	for s in range(1, SEEDS + 1):
		var bosses := {}
		var tales := {}
		for act in range(FrontCampaign.ACTS.size()):
			var bad := _map_fault(FrontCampaign.act_map(s, act), act, tales, kinds_seen)
			if bad != "":
				_check(false, "seed %d act %d: %s" % [s, act, bad])
				return
			var boss: int = FrontCampaign.act_map(s, act)[-1].foe
			_check(not bosses.has(boss) and boss == FrontCampaign.boss_of(s, act), "seed %d meets a Warlord twice" % s)
			bosses[boss] = true
		_check(bosses.has(5) and FrontCampaign.act_map(s, 2)[-1].foe == 5, "the Hollow King ends the war")
	_check(kinds_seen.size() == Stop.size(), "some kinds of stop never appear")
	var first := var_to_str([FrontCampaign.act_map(5, 0), FrontCampaign.act_map(5, 1), FrontCampaign.act_map(5, 2)])
	FrontCampaign._cache.clear()
	var again := [FrontCampaign.act_map(5, 2), FrontCampaign.act_map(5, 1), FrontCampaign.act_map(5, 0)]
	again.reverse()
	_check(var_to_str(again) == first, "a map follows from its seed alone")

func _map_fault(map: Array, act: int, tales: Dictionary, kinds_seen: Dictionary) -> String:
	var layers: Array = []
	for i in range(map.size()):
		var s: Dictionary = map[i]
		if int(s.id) != i:
			return "ids out of order"
		if int(s.layer) == layers.size():
			layers.append([])
		(layers[s.layer] as Array).append(s)
		kinds_seen[int(s.kind)] = true
		if not int(s.kind) in FrontCampaign.LAYERS[s.layer]:
			return "stop %d does not belong on its layer" % i
		if FrontCampaign.is_battle(s.kind):
			if FrontCampaign.foe_info(s.kind, s.foe).is_empty() or int(s.kind) != Stop.BOSS and not act in FrontCampaign.foe_info(s.kind, s.foe).acts:
				return "nobody fit to fight at stop %d" % i
		elif int(s.foe) != -1:
			return "a foe at a quiet stop"
		if int(s.kind) == Stop.EVENT:
			if s.event < 0 or s.event >= FrontCampaign.EVENTS.size() or tales.has(s.event):
				return "event %d is told twice" % s.event
			tales[s.event] = true
		elif int(s.event) != -1:
			return "an event at another stop"
	if layers.size() != FrontCampaign.LAYERS.size() or layers[-1].size() != 1 or int(layers[-1][0].kind) != Stop.BOSS:
		return "the Warlord does not stand at the end"
	for l in range(layers.size()):
		var row: Array = layers[l]
		if row.size() < FrontCampaign.WIDTHS[l][0] or row.size() > FrontCampaign.WIDTHS[l][1]:
			return "layer %d is %d wide" % [l, row.size()]
		if l in [0, 4] and not row.all(func(s: Dictionary) -> bool: return FrontCampaign.is_battle(s.kind)):
			return "a way without a fight on layer %d" % l
		if l == layers.size() - 1:
			break
		var reached := {}
		var far := -1
		for s: Dictionary in row:
			if (s.next as Array).is_empty():
				return "a dead end at %d" % s.id
			for id: int in s.next:
				if int(map[id].layer) != l + 1:
					return "a road skips a layer"
				reached[id] = true
			# Going along the layer, nobody's roads may begin before the last one's end.
			if s.next.min() < far:
				return "roads cross after %d" % s.id
			far = s.next.max()
		if reached.size() != layers[l + 1].size():
			return "a stop on layer %d cannot be reached" % (l + 1)
	return ""

# --- What is written ----------------------------------------------------------------------------

func _check_content() -> void:
	var names := {}
	for list: Array in [FrontCampaign.CAPTAINS, FrontCampaign.LIEUTENANTS]:
		var per_act := [0, 0, 0]
		var factions := {}
		for f: Dictionary in list:
			_check(not names.has(f.name) and (f.deck as Array).size() == 16 and (f.deck as Array).all(FrontRun.is_deck_card), "%s has no proper deck" % f.name)
			names[f.name] = true
			factions[f.faction] = true
			for a: int in f.acts:
				per_act[a] += 1
			_check((list == FrontCampaign.LIEUTENANTS) == f.has("power"), "%s: only lieutenants have powers" % f.name)
			_check(str(f.line).length() <= 90, "%s talks too long" % f.name)
		# As many as a map can hold (layers 0, 1, 2 and 4), so nobody stands on it twice.
		_check(per_act.min() >= (7 if list == FrontCampaign.CAPTAINS else 3) and factions.size() == 4, "too few foes: %s" % str(per_act))
	_check(FrontCampaign.CAPTAINS.size() >= 14 and FrontCampaign.LIEUTENANTS.size() >= 8 and FrontCampaign.EVENTS.size() >= 15, "too little to meet")
	# Read, not loaded: FrontArt needs the game's autoloads.
	var art := FileAccess.get_file_as_string("res://scripts/frontline/front_art.gd")
	var icons := art.substr(art.find("const ICONS"), art.find("]", art.find("[", art.find("const ICONS") + 30)) - art.find("const ICONS"))
	for list: Array in [FrontWarband.RELICS, FrontCampaign.STOPS, FrontWar.CAMPS, FrontWarband.OATHS]:
		for d: Dictionary in list:
			_check(icons.contains("\"%s\"" % d.icon), "%s has no icon" % d.name)
	_check(FrontWarband.RELICS.size() == FrontWarband.Relic.size(), "every relic is described")

# --- Battles and roads -----------------------------------------------------------------------------

## A war of `n` heroes standing at the first stop of this kind.
func _at(kind: int, n := 2, act := -1) -> FrontWar:
	for s in range(1, 500):
		for a in range(3):
			if act >= 0 and a != act:
				continue
			for stop: Dictionary in FrontCampaign.act_map(s, a):
				if int(stop.kind) == kind:
					var war := FrontWar.create(1, s)
					war.act = a
					for i in range(n):
						war.enlist("h%d" % i, i % 4, false, [], _rng)
					war.trail.assign(_way_to(s, a, int(stop.id)))
					war.here = -1 if war.trail.is_empty() else war.trail[-1]
					war.cleared = war.here >= 0
					war.open_roads()
					war.travel(int(stop.id), range(n), _rng)
					return war
	_check(false, "no stop of kind %d" % kind)
	return null

func _way_to(s: int, act: int, id: int) -> Array:
	var way: Array = []
	var map := FrontCampaign.act_map(s, act)
	while int(map[id].layer) > 0:
		id = map.filter(func(x: Dictionary) -> bool: return (x.next as Array).has(id))[0].id
		way.push_front(id)
	return way

func _check_battles() -> void:
	var war := _new_war(2)
	_check(war.here == -1 and war.stop().is_empty() and war.rival().is_empty() and war.foe(2).is_empty(), "nobody waits before the first stop")
	_check(war.roads.size() >= 2 and war.todo([0, 1]) == FrontWar.Step.ROAD, "a war begins with a choice")
	war.travel(99, [0, 1], _rng)
	_check(war.here == -1, "only the open roads can be taken")
	war.travel(war.roads[0], [0, 1], _rng)
	_check(war.todo([0, 1]) == FrontWar.Step.BATTLE and war.roads.is_empty() and war.foe(2).power == -1 and war.foe(2).last == -1, "a skirmish has no power")
	war.warpath = true
	_check(war.foe(2).edge == FrontWar.size_up(Stop.FIGHT, war.stop().foe, 0, 2, 1, false).edge + 1, "a warned foe is stronger")
	war.supplies = true
	war.report(false, _rng)
	_check(war.lives == 1 and war.todo([0, 1]) == FrontWar.Step.BATTLE and not war.warpath and not war.supplies and war.battles == 1, "a defeat costs a life and the same foe waits")
	war.report(true, _rng)
	_check(war.at == 1 and war.cleared and not war.warpath and not war.supplies and war.shrine.is_empty() and war.roads == war.stop().next, "a win opens the roads")
	_check(war.heroes.all(func(h: Dictionary) -> bool: return h.gold == FrontWar.START_GOLD + FrontWar.PAY[Stop.FIGHT]), "and pays every hero")
	war.report(true, _rng)
	_check(war.at == 1 and war.battles == 2, "a battle is won only once")
	war.make_rewards([0, 1], _rng)
	_check(war.todo([0, 1]) == FrontWar.Step.SPOILS, "rewards come first")
	_check(war.skip(0) and not war.skip(0) and war.heroes[0].gold == war.heroes[1].gold + FrontWar.SKIP_GOLD, "a reward left behind pays once")
	war.take(1, 0)
	_check(war.todo([0, 1]) == FrontWar.Step.ROAD, "then the road")
	var late := war.enlist("late", 3, false, [0, 1], _rng)
	_check((war.heroes[late].run as FrontRun).won.size() == war.at and war.heroes[late].gold == (war.heroes[0].gold + war.heroes[1].gold) / 2, "a latecomer catches up")
	_check(war.enlist("h1", 0, false, [0], _rng) == 1, "a returning hero keeps their deck")

	war = _at(Stop.ELITE)
	_check(war.foe(2).power >= 0, "a lieutenant has a power")
	war.report(true, _rng)
	_check(war.shrine.size() == 2 and war.todo([0, 1]) == FrontWar.Step.SHRINE, "a lieutenant leaves two relics")
	war.take_relic(-3)
	_check(war.relics.is_empty(), "only a relic on offer can be taken")
	var pick := war.shrine[1]
	war.take_relic(pick)
	_check(war.relics == [pick] and war.shrine.is_empty() and war.todo([0, 1]) == FrontWar.Step.ROAD, "one of them can be taken")

	for act in range(2):
		war = _at(Stop.BOSS, 2, act)
		war.lives = 1
		war.report(true, _rng)
		_check(war.shrine.size() == 3 and war.act == act and not war.over, "a Warlord leaves three relics")
		war.take_relic(war.shrine[0])
		_check(war.act == act + 1 and war.here == -1 and war.trail.is_empty() and war.lives == 2 and war.todo([0, 1]) == FrontWar.Step.ROAD, "the next act begins, with a life more")
	war = _at(Stop.BOSS, 2, 0)
	war.relics.assign(range(FrontWarband.RELICS.size()))
	war.report(true, _rng)
	_check(war.act == 1, "no relic left to find must not hold up the war")
	war = _at(Stop.BOSS, 1, 2)
	war.report(true, _rng)
	_check(war.is_won() and war.over and war.todo([0]) == FrontWar.Step.OVER, "the Hollow King's fall wins the war")

	war = _at(Stop.FIGHT)
	war.relics.assign([FrontWarband.Relic.FEATHER])
	war.report(false, _rng)
	_check(war.lives == 2 and war.relics.is_empty(), "the feather saves a life once")
	war.report(false, _rng)
	war.report(false, _rng)
	_check(war.over and not war.is_won() and war.todo([0, 1]) == FrontWar.Step.OVER, "without lives the war is lost")
	for _i in range(60):
		_check(_at(Stop.FIGHT).oath != FrontWarband.Oath.BREAK, "an oath nobody can keep")

	war = _at(Stop.FORGE)
	_check(war.cleared and war.heroes.all(func(h: Dictionary) -> bool:
		return h.run.reward.size() == 3 and h.run.reward.all(func(id: int) -> bool: return id >= FrontCards.UP)), "the forge upgrades")
	war = _at(Stop.SHRINE)
	_check(war.cleared and war.shrine.size() == 3, "a shrine holds three relics")
	war = _new_war(1)
	_check(war.relics_left().size() == FrontWarband.RELICS.size() - 2, "a hero alone finds nothing that needs friends")

	# What breaks a power depends on who is there to break it, on the map as at the table.
	war = _at(Stop.ELITE, 4)
	_check(war.foe(1, [2]).need < war.foe(1, [0]).need and war.foe(1).need == war.foe(1, [0]).need and war.foe(4).need == FrontWar.size_up(Stop.ELITE, war.stop().foe, war.act, 4, 1, false).need, "need follows the heroes")
	var table := FrontWarband.new()
	war.deal(table, [2, 3], 5)
	_check(table.need == war.foe(2, [2, 3]).need, "and is the same at the table")
	for x: Dictionary in FrontCampaign.CAPTAINS + FrontCampaign.LIEUTENANTS + FrontRun.RIVALS:
		_check(ResourceLoader.exists(FrontCards.picture(x.face)), "no picture of %s" % x.name)
	# The last battle is the biggest, and on Normal no foe leans on Power alone.
	for n in range(1, 5):
		var king := FrontWar.size_up(Stop.BOSS, 5, 2, n, 1, false)
		for list: Array in [[Stop.FIGHT, FrontCampaign.CAPTAINS], [Stop.ELITE, FrontCampaign.LIEUTENANTS], [Stop.BOSS, FrontRun.RIVALS]]:
			for f in range(list[1].size()):
				for act: int in (list[1][f].acts if list[1][f].has("acts") else range(3).filter(func(a: int) -> bool: return f in FrontCampaign.BOSSES[a])):
					var x := FrontWar.size_up(list[0], f, act, n, 1, false)
					_check(x.edge <= 2 and x.hand <= x.deck.size() and (list[0] != Stop.FIGHT or x.hand <= king.hand), "%s for %d heroes: %d cards, +%d; the King has %d" % [list[1][f].name, n, x.hand, x.edge, king.hand])

	# The strength of a foe only ever grows with the grade.
	for kind: int in [Stop.FIGHT, Stop.ELITE, Stop.BOSS]:
		for n in range(1, 5):
			for g in range(1, 3):
				var a := FrontWar.size_up(kind, 0, 0, n, g - 1, false)
				var b := FrontWar.size_up(kind, 0, 0, n, g, false)
				_check(b.edge >= a.edge and b.hand >= a.hand and b.edge + b.hand > a.edge + a.hand, "grade %d is no harder" % g)

# --- Gold, merchants and camps -------------------------------------------------------------------------

func _check_gold() -> void:
	for s in range(12):
		var war := _at(Stop.MERCHANT, 1 + s % 4)
		war.lives = 1
		var who: Array = range(war.heroes.size())
		_check(war.todo(who) == FrontWar.Step.MARKET, "the merchant waits")
		for i: int in who:
			war._open_stall(i, _rng)
		for i: int in who:
			var kinds: Array = war.heroes[i].stall.items.map(func(it: Dictionary) -> String: return it.kind)
			_check(kinds.count("card") >= 2 and kinds.has("drop") and kinds.has("relic"), "a stall sells %s" % str(kinds))
			war.heroes[i].gold = 0
			for k in range(kinds.size()):
				_check(not war.buy(i, k, _rng), "nothing is free")
			for k in [-1, 99]:
				_check(not war.buy(i, k, _rng), "nothing is not for sale")
		for i: int in who:
			war.heroes[i].gold = 1000
			var items: Array = war.heroes[i].stall.items
			for k in range(items.size()):
				var it: Dictionary = items[k]
				var had := [int(war.heroes[i].gold), war.relics.size(), war.lives, int(war.heroes[i].drops), (war.heroes[i].run as FrontRun).deck.duplicate(), bool(it.sold)]
				var ok := war.buy(i, k, _rng)
				_check(ok != bool(had[5]), "%s is sold once" % it.kind)
				if not ok:
					continue
				_check(war.heroes[i].gold == had[0] - it.price and it.sold and not war.buy(i, k, _rng), "%s costs its price, once" % it.kind)
				match str(it.kind):
					"relic": _check(war.relics[-1] == it.id and war.relics.size() == had[1] + 1, "the relic is ours")
					"life": _check(war.lives == had[2] + 1, "the life is ours")
					"drop": _check(war.heroes[i].drops == had[3] + 1, "a card may go")
					"card": _check(war.heroes[i].run.deck != had[4] and war.heroes[i].run.has(FrontCards.base(it.id)), "the card is mine")
			_check(war.relics.size() == 1, "the relic is sold to the whole warband")
		war.finish_stop()
		_check(war.todo(who) == FrontWar.Step.ROAD and war.heroes.all(func(h: Dictionary) -> bool: return h.stall.is_empty()), "the stalls close")
	var war := _at(Stop.MERCHANT)
	var full: int = war.heroes[0].stall.items[0].price
	_check(not war.heroes[0].stall.items.any(func(it: Dictionary) -> bool: return it.kind == "life"), "no life for sale when none is missing")
	war.relics.assign([FrontWarband.Relic.LEDGER])
	_check(war._item("card", 0, full).price == ceili(full * 2 / 3.0), "the ledger saves a third")
	var i := war.enlist("late", 1, false, [0, 1], _rng)
	_check(not war.heroes[i].stall.is_empty() and war.heroes[i].stall.items[-1].id == war.heroes[0].stall.items[-1].id, "a latecomer finds the same relic")

	# Removing cards.
	var r: FrontRun = war.heroes[0].run
	_check(not war.drop_card(0, 0), "a card stays without a removal")
	war.heroes[0].drops = 50
	_check(not war.drop_card(0, -1) and not war.drop_card(0, 99) and not war.drop_card(-1, 0) and not war.drop_card(9, 0), "only cards of the deck")
	var second := r.deck[1]
	_check(war.drop_card(0, 0) and r.deck[0] == second and war.heroes[0].drops == 49, "the chosen card goes")
	while war.drop_card(0, 0):
		pass
	_check(r.deck.size() == FrontWar.MIN_DECK, "twelve cards stay")
	_check(FrontWarBot.pick_drop(war, 0) == -1, "bots know it")

	war = _at(Stop.FIGHT)
	war.relics.assign([FrontWarband.Relic.STONE])
	var sim := _battle(war, [0, 1], 1)
	sim.oath = FrontWarband.Oath.QUIET
	sim.cries = 0
	sim.seats[0].crowns = 2
	sim.seats[2].crowns = 0
	war.record([0, 1], sim)
	_check(war.morale and war.heroes[1].gold == FrontWar.START_GOLD + FrontWar.OATH_PAY + FrontWar.OATH_GOLD, "the stone pays for an oath")

func _check_camp() -> void:
	const CAMP := FrontWar.Camp
	for c: Array in [[[CAMP.REST], 2], [[CAMP.TRAIN], 1], [[CAMP.REST, CAMP.PART], 2], [[CAMP.REST, CAMP.PART, CAMP.TRAIN], 1], [[CAMP.REST, CAMP.REST, CAMP.PART, CAMP.TRAIN], 2]]:
		var war := _at(Stop.CAMP, (c[0] as Array).size())
		war.lives = 1
		_check(war.todo(range(c[0].size())) == FrontWar.Step.REST, "the fire burns")
		var choice := {}
		for i in range(c[0].size()):
			choice[i] = c[0][i]
		war.rest(choice, _rng)
		_check(war.lives == c[1] and war.cleared, "camp %s left %d lives" % [str(c[0]), war.lives])
		for i in range(c[0].size()):
			_check(war.heroes[i].run.reward.is_empty() == (c[0][i] != CAMP.TRAIN) and war.heroes[i].drops == int(c[0][i] == CAMP.PART), "everybody gets what they chose")

# --- Events ---------------------------------------------------------------------------------------------

## The effects a text promises, read from its words alone.
func _promise(text: String) -> Dictionary:
	if text.contains("Even odds: "):
		var parts := text.split("Even odds: ")
		var out := _promise(parts[0])
		out["odds"] = Array(parts[1].split(", or ")).map(_promise)
		return out
	var d := {}
	var t := text.to_lower()
	var find := func(pattern: String) -> String:
		var m := RegEx.create_from_string(pattern).search(t)
		return m.get_string(1) if m != null else ""
	for rule: Array in [["(?:loses|bets) (\\d+) gold", "gold", -1], ["gains (\\d+) gold", "gold", 1], ["all win (\\d+) back", "gold", 1],
			["choose one of (\\d+)", "shrine", 1], ["may remove (\\d+) cards", "drops", 1]]:
		var n: String = find.call(rule[0])
		if n != "":
			d[rule[1]] = int(n) * int(rule[2])
	for rule: Array in [["start the next battle with 2 more cards", "supplies", 1], ["foe's units get +1 power", "warpath", 1], ["battle begins with your warcry ready", "morale", 1],
			["win back a life", "life", 1], ["lose a life", "life", -1], ["gain a random relic", "relic", 1], ["lose a random relic", "lose_relic", 1],
			["may remove a card", "drops", 1], ["upgrades a card", "forge", 1], ["takes a reward", "reward", 1], ["a random card in every deck is upgraded", "upgrade", 1]]:
		if t.contains(rule[0]):
			d[rule[1]] = rule[2]
	var card: String = find.call("an? ([\\w' +]+) joins every deck")
	if card != "":
		for id in range(200):
			if str(FrontCards.get_card(id).get("name", "")).to_lower() == card:
				d["card"] = id
	return d

func _plain(what: Dictionary) -> Dictionary:
	var out := what.duplicate(true)
	out.erase("tell")
	if out.has("odds"):
		out.odds = (out.odds as Array).map(_plain)
	return out

func _check_events() -> void:
	for e in range(FrontCampaign.EVENTS.size()):
		var tale: Dictionary = FrontCampaign.EVENTS[e]
		_check(tale.options.size() in [2, 3] and ResourceLoader.exists(FrontCards.picture(tale.card)), "%s: options" % tale.title)
		for o in range(tale.options.size()):
			var opt: Dictionary = tale.options[o]
			var what := "%s, %s" % [tale.title, opt.label]
			_check(_promise(opt.text) == _plain(opt.do), "%s says %s and does %s" % [what, _promise(opt.text), _plain(opt.do)])
			_check(str(opt.text).length() <= 115 and str(opt.label).length() <= 24, "%s is too long" % what)
			var fates := {}
			for n: int in [1, 3]:
				for _k in range(12 if opt.do.has("odds") else 1):
					var war := _event_war(e, n)
					fates[_play_event(war, o, what)] = true
			if opt.do.has("odds"):
				_check(fates.size() == opt.do.odds.size(), "%s: only one end was ever seen" % what)
			# Who has nothing.
			var poor := _event_war(e, 2)
			poor.lives = 1
			poor.relics.clear()
			poor.heroes[1].gold = 0
			var can := poor.can_choose(o, [0, 1])
			var costs := func(d: Dictionary) -> bool: return int(d.get("gold", 0)) < 0 or int(d.get("life", 0)) < 0 or d.has("lose_relic")
			_check(can != ([opt.do] + opt.do.get("odds", [])).any(costs), "%s: can the poor choose it?" % what)
			_check(can or o < tale.options.size() - 1, "%s: the last way out must be open" % what)
			if not can:
				var before := var_to_str(poor.to_dict())
				_check(poor.choose_event(o, [0, 1], _rng) == "" and var_to_str(poor.to_dict()) == before, "%s: refused, yet something happened" % what)
			var hale := _event_war(e, 1)
			hale.lives = hale.max_lives()
			if int(opt.do.get("life", 0)) > 0:
				_check(not hale.can_choose(o, [0]), "%s: nobody pays for a life that is not lost" % what)
			_check(not hale.can_choose(-1, [0]) and not hale.can_choose(9, [0]), "only real answers count")

func _event_war(e: int, n: int) -> FrontWar:
	var war := _at(Stop.EVENT, n)
	war.tale = e
	war.grade = 0
	war.lives = 2
	war.relics.assign([3, 1])
	for h in war.heroes:
		h.gold = 200
	return war

## Takes the option and compares the whole war with what should have changed. Returns which end chance chose.
func _play_event(war: FrontWar, o: int, what: String) -> int:
	var who: Array = range(war.heroes.size())
	var opt: Dictionary = war.options()[o].do
	var before := war.to_dict()
	_check(war.todo(who) == FrontWar.Step.EVENT and war.can_choose(o, who), "%s should be possible" % what)
	var news := war.choose_event(o, who, _rng)
	var fate := 0
	var all := [opt]
	if opt.has("odds"):
		for k in range(opt.odds.size()):
			if news.begins_with(str(opt.odds[k].tell)):
				fate = k
		all.append(opt.odds[fate])
	var sum := func(key: String) -> int: return all.reduce(func(s: int, d: Dictionary) -> int: return s + int(d.get(key, 0)), 0)
	_check(war.cleared and war.tale == -1 and war.roads == war.stop().next, "%s ends the event" % what)
	_check(war.lives == 2 + sum.call("life"), "%s: lives" % what)
	_check(war.relics.size() == 2 + sum.call("relic") - sum.call("lose_relic"), "%s: relics" % what)
	_check((sum.call("relic") + sum.call("lose_relic") > 0) == news.contains("the "+ "") or opt.has("odds") or opt.has("upgrade"), "%s: news of a relic: %s" % [what, news])
	_check(war.shrine.size() == sum.call("shrine") and not war.shrine.any(func(r: int) -> bool: return war.relics.has(r)), "%s: shrine" % what)
	for key: String in ["warpath", "supplies", "morale"]:
		_check(bool(war.get(key)) == (sum.call(key) > 0), "%s: %s" % [what, key])
	for i: int in who:
		var h := war.heroes[i]
		var old: Array = before.heroes[i].run.deck
		var now: Array = Array(h.run.deck)
		_check(h.gold == 200 + sum.call("gold"), "%s: gold" % what)
		_check(h.drops == sum.call("drops"), "%s: removals" % what)
		_check(h.run.reward.size() == (3 if sum.call("forge") > 0 else 4 if sum.call("reward") > 0 else 0), "%s: rewards" % what)
		if sum.call("card") > 0:
			_check(now == old + [sum.call("card")], "%s: the new card" % what)
		elif sum.call("upgrade") > 0:
			var changed: Array = range(old.size()).filter(func(k: int) -> bool: return old[k] != now[k])
			_check(now.size() == old.size() and not changed.is_empty() and changed.size() == old.count(old[changed[0]])
				and changed.all(func(k: int) -> bool: return now[k] == old[changed[0]] + FrontCards.UP), "%s: the upgrade" % what)
		else:
			_check(now == old, "%s: the deck should stay" % what)
	return fate

# --- Saves ----------------------------------------------------------------------------------------------

## Out to a settings file and back, as FrontConfig does it.
func _reload(war: FrontWar) -> FrontWar:
	var cfg := ConfigFile.new()
	cfg.set_value("war", "war", war.to_dict())
	var back := ConfigFile.new()
	_check(back.parse(cfg.encode_to_text()) == OK, "a save cannot be read")
	return FrontWar.from_dict(back.get_value("war", "war"))

func _check_saves() -> void:
	var seen := {}
	for k in range(120):
		var war := FrontWar.create(k % 3, _rng.randi_range(1, 0x7fffffff))
		for i in range(1 + k % 4):
			war.enlist("h%d" % i, i, true, [], _rng)
		var end: Array[FrontWar] = [war]
		_march(war, -1, ["greedy", "safe", "random"][k % 3], Callable(), {}, func(w: FrontWar) -> FrontWar:
			end[0] = w
			if w.over:
				return w
			var step := w.todo(range(w.heroes.size()))
			var copy := _reload(w)
			_check(copy != null, "a save at %s was refused" % FrontWar.Step.keys()[step])
			if copy == null:
				return w
			_check(copy.to_dict() == w.to_dict() and var_to_str(copy.to_dict()) == var_to_str(w.to_dict()), "a save at %s changed" % FrontWar.Step.keys()[step])
			_check(copy.todo(range(copy.heroes.size())) == step, "a war comes back at another step")
			seen[step] = true
			end[0] = copy
			return copy)
		_check(end[0].over and FrontWar.from_dict(end[0].to_dict()) == null, "a war that is over is not taken up again")
	_check(seen.size() == FrontWar.Step.size() - 1, "steps never saved: %s" % str(seen.keys()))

	# From before the campaign.
	for at in range(6):
		var run := FrontRun.start(at % 4)
		var old := {"heroes": [{"name": "Ada", "bot": false, "run": run.to_dict(), "deeds": {"kills": 4}}], "grade": 2, "at": at, "lives": 1, "relics": [2, 7],
			"warpath": true, "supplies": false, "begun": true, "over": false, "roads": [0, 3], "shrine": [1], "path": [4], "battles": at + 1, "oath": 3, "oaths": 1, "morale": true}
		var war := FrontWar.from_dict(old)
		_check(war != null and war.act == at / 2 and war.lives == 1 and war.relics == [2, 7] and war.heroes[0].name == "Ada" and war.heroes[0].deeds == {"kills": 4}
			and war.heroes[0].run.deck == run.deck and war.here == -1 and war.todo([0]) == FrontWar.Step.ROAD and war.seed > 0, "an old war goes on")
		_check(_reload(war).to_dict() == war.to_dict(), "and can be saved again")

func _check_broken_saves() -> void:
	for broken: Dictionary in [{}, {"heroes": [3]}, {"heroes": [], "at": 2}, {"heroes": "x"}, {"seed": 5}]:
		_check(FrontWar.from_dict(broken) == null, "a broken save is refused")
	# Every kind of step, damaged in one place at a time: null, or a war that can be played to its end.
	const JUNK := [null, true, -1, 0, 3, 7, 1000000, 2.5, "x", [], [1, 1], [null], {}, {"items": 4}, {"items": [{}]}, {"items": [{"kind": "card", "id": 9999, "price": 1, "sold": false}]}]
	var refused := 0
	var tried := 0
	for kind: int in Stop.values():
		var war := _at(kind)
		if kind == Stop.ELITE:
			war.report(true, _rng)
		war.make_rewards([0], _rng)
		var spots: Array = []
		_spots(war.to_dict(), [], spots)
		for spot: Array in spots:
			for junk: Variant in JUNK:
				var d := war.to_dict()
				var at: Variant = d
				for key: Variant in spot.slice(0, -1):
					at = at[key]
				if at is Array and (at as Array).is_typed():
					continue
				at[spot[-1]] = junk
				tried += 1
				var got := FrontWar.from_dict(d)
				if got == null:
					refused += 1
					continue
				if tried % 7 == 0:
					_march(got, -1, "random")
	_check(refused > tried / 2, "only %d of %d damaged saves refused" % [refused, tried])
	var base := _at(Stop.FIGHT)
	for bad: Array in [["here", 5], ["trail", [0, 0]], ["trail", []], ["relics", [1, 1]], ["relics", [99]], ["lives", 0], ["lives", 9], ["act", 3], ["act", -1], ["shrine", [1]], ["tale", 2], ["seed", "a"], ["roads", [1]], ["at", -1]]:
		var d := base.to_dict()
		d[bad[0]] = bad[1]
		_check(FrontWar.from_dict(d) == null, "%s = %s should be refused" % bad)
	for bad: Array in [["gold", -5], ["gold", "9"], ["drops", -1], ["run", {}], ["stall", {"items": []}], ["name", 4]]:
		var d := base.to_dict()
		d.heroes[0][bad[0]] = bad[1]
		_check(FrontWar.from_dict(d) == null, "a hero with %s = %s should be refused" % bad)
	for bad: Array in [["deck", range(11)], ["deck", [90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90, 90]], ["deck", 4], ["reward", ["x"]], ["faction", null], ["lives", 99]]:
		var d := FrontRun.start(0).to_dict()
		d[bad[0]] = bad[1]
		_check(FrontRun.from_dict(d) == null, "a run with %s = %s should be refused" % bad)

## Every place in a nested value, as paths of keys.
func _spots(v: Variant, path: Array, out: Array) -> void:
	if not path.is_empty():
		out.append(path)
	if v is Dictionary:
		for key: Variant in v:
			_spots(v[key], path + [key], out)
	elif v is Array and not v.is_empty():
		_spots(v[0], path + [0], out)

# --- Whole wars -------------------------------------------------------------------------------------------

func _check_wars() -> void:
	for n in range(1, 5):
		for policy: String in ["greedy", "safe", "random"]:
			var war := FrontWar.create(0, _rng.randi_range(1, 0x7fffffff))
			for i in range(n):
				war.enlist("h%d" % i, _rng.randi_range(0, 3), true, [], _rng)
			var fights := [0, 0]
			_march(war, 0 if n > 2 else 1, policy, func(sim: FrontWarband, _act: int, _kind: int, _had: Array) -> void:
				fights[0] += 1
				fights[1] += int(sim.heroes_won())
				_check(sim.check_invariants() == "", sim.check_invariants()))
			_check(war.over and war.battles == fights[0] and war.at == fights[1], "%d heroes, %s: the war ends and counts its battles" % [n, policy])
			_check(war.heroes.all(func(h: Dictionary) -> bool: return h.run.deck.size() >= FrontWar.MIN_DECK and h.gold >= 0), "decks and purses stay whole")
