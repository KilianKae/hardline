extends SceneTree
## The rules of a warband's battles, and how hard the campaign is.
##
##   $GODOT --headless --path . -s res://tests/frontline_warband.gd            # checks the rules
##   ... -- --lab --heroes=3 --seconds=40 --seed=5 --path=safe                        # Hard bots play whole wars
##   ... -- --lab --heroes=1 --wars=16 --seed=9    # a fixed number of wars, their time, and a
##       fingerprint of every move: work on the simulator's speed must leave it as it is
## `tools/frontline_balance.py --war` runs many labs side by side.

const MAX_ACTIONS := 900

var _who := "frontline_warband"
var _fails := 0
var _rng := RandomNumberGenerator.new()
var _broke := 0
var _fired := 0
var _cries := 0
var _bench := _opt("--wars", "0") != "0"
var _print := 0             # over every move and its events: a faster simulator must leave it as it is
var _length := [0, 0, 0]  # of the battle just played: turns, cards its foe had left, rounds in which a side ran dry within two turns

## Script errors print and let a test go on, so they are counted here.
class Ears extends Logger:
	var heard := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor: bool, type: int, _traces: Array[ScriptBacktrace]) -> void:
		heard += int(type == Logger.ERROR_TYPE_SCRIPT)

var _ears := Ears.new()

static func _opt(key: String, otherwise: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return otherwise

func _initialize() -> void:
	var opts := {}
	for a in OS.get_cmdline_user_args():
		opts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	_rng.seed = int(opts.get("--seed", "7"))
	OS.add_logger(_ears)
	if opts.has("--lab"):
		_lab(int(opts.get("--heroes", "4")), float(opts.get("--seconds", "40")), int(opts.get("--skill", "2")), int(opts.get("--grade", "1")), str(opts.get("--path", "greedy")))
	else:
		_check_rules()
		_check(_ears.heard == 0, "%d script errors" % _ears.heard)
		print("[frontline_warband] %s" % ("ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails))
	OS.remove_logger(_ears)
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[%s] FAIL: %s" % [_who, what])

## Plays the battle the war stands at; `each` is called after every action.
func _battle(war: FrontWar, who: Array, skill: int, each := Callable()) -> FrontWarband:
	var sim := FrontWarband.new()
	war.deal(sim, who, _rng.randi())
	return _play(sim, war.make_bot(_rng.randi()), skill, each)

func _play(sim: FrontWarband, boss: FrontWarBot, skill: int, each := Callable()) -> FrontWarband:
	var bots: Array = []
	for i in range(sim.heroes):
		bots.append(FrontWarBot.new(skill, _rng.randi()))
	bots.append(boss)
	for i in range(sim.heroes):
		sim.apply_mulligan(i, bots[i].pick_mulligan(sim.seats[i].hand))
	var n := 0
	_length = [0, 0, 0]
	while not sim.match_over and n < MAX_ACTIONS:
		if sim.round_no > 0:
			sim.make_offers()
			for i in range(sim.heroes):
				sim.pick_draft(i, bots[i].pick_draft(sim, i))
		sim.start_round()
		while not sim.round_over and n < MAX_ACTIONS:
			n += 1
			var order: Array = range(sim.heroes)
			FrontSim.shuffle_array(order, _rng)
			var seat := sim.heroes
			for i: int in order:
				if sim.turns[i] == i:
					seat = i
			if skill > 0 and not sim.enemy_turn:
				var caller := FrontWarBot.pick_cry(sim, range(sim.heroes))
				if caller >= 0:
					var res := sim.warcry(caller)
					_cries += 1
					_count(res.events)
			if sim.turns[seat] != seat:
				_check(false, "nobody can act (enemy turn %s, standing %d)" % [sim.enemy_turn, sim.standing()])
				return sim
			var act: Dictionary = bots[seat].choose_action(sim, seat)
			var res := sim.submit_action(seat, act.card_idx, act.row, act.target_seat, act.target_uid)
			_check(bool(res.ok), "a bot's play was refused")
			_count(res.events)
			if _bench:
				_print = hash([_print, seat, act, res.events, sim.seat_power(0), sim.seat_power(sim.heroes)])
			if each.is_valid():
				each.call(sim)
		_length[0] += sim.war_turn
		var dry: bool = sim.seats[sim.heroes].hand_insts.is_empty() or range(sim.heroes).all(func(i: int) -> bool: return sim.seats[i].hand_insts.is_empty())
		_length[2] += int(dry and sim.war_turn <= 2)
	_length[1] = sim.seats[sim.heroes].hand_insts.size()
	_check(n < MAX_ACTIONS and sim.depth_cap_hits == 0, "a battle never ended")
	return sim

func _count(events: Array) -> void:
	for ev: Dictionary in events:
		_broke += int(int(ev.ev) == FrontSim.Ev.BREAK)
		_fired += int(int(ev.ev) == FrontSim.Ev.POWER)

func _lab(n: int, seconds: float, skill: int, grade: int, policy: String) -> void:
	# [act][kind], kinds as in FrontCampaign.Stop: FIGHT, ELITE, BOSS.
	var grid := func() -> Array: return range(3).map(func(_a: int) -> Array: return [0, 0, 0])
	var out := {"played": grid.call(), "won": grid.call(), "wars": 0, "wars_won": 0, "faction": [0, 0, 0, 0], "faction_won": [0, 0, 0, 0],
		"oaths": [0, 0, 0, 0, 0, 0], "sworn": [0, 0, 0, 0, 0, 0], "turns": 0, "rounds": 0, "earned": 0, "spent": {}, "left": 0,
		"relics": {}, "foes": {}, "cards": 0, "fell": [0, 0, 0],
		"length": range(4).map(func(_k: int) -> Array: return [0, 0, 0, 0, 0, 0, 0]),  # by kind, the Hollow King last; see _length
		"solo": range(4).map(func(_f: int) -> Array: return [0, 0, 0, 0])}  # by faction: battles, won, powers broken, Warcries
	var began := Time.get_ticks_msec()
	var k := _rng.randi_range(0, 3)
	var fixed := int(_opt("--wars", "0"))  # this many instead of a time: the same seed plays the same wars
	while out.wars < fixed if fixed > 0 else Time.get_ticks_msec() - began < seconds * 1000.0:
		var war := FrontWar.create(grade, _rng.randi_range(1, 0x7fffffff))
		for i in range(n):
			war.enlist("h%d" % i, (k + i) % 4, true, [], _rng)
		k += 1
		_march(war, skill, policy, func(sim: FrontWarband, act: int, kind: int, had: Array) -> void:
			var ok := int(sim.heroes_won())
			out.played[act][kind] += 1
			out.won[act][kind] += ok
			out.rounds += sim.round_no
			out.turns += sim.step_no
			out.oaths[sim.oath] += int(sim.oath_kept())
			out.sworn[sim.oath] += 1
			var long: Array = out.length[3 if kind == 2 and act == 2 else kind]
			var add := [1, sim.round_no, _length[0], _length[1], _length[2], sim._powers_seen - sim.breaks, sim.breaks]
			for x in range(add.size()):
				long[x] += add[x]
			if n == 1:
				var row: Array = out.solo[sim.seats[0].faction]
				row[0] += 1
				row[1] += ok
				row[2] += sim.breaks
				row[3] += sim.cries
			for r: int in had:
				var key := "%d/%d" % [r, act]
				out.relics[key] = [int(out.relics.get(key, [0, 0])[0]) + 1, int(out.relics.get(key, [0, 0])[1]) + ok]
			var foe := "%d %d %s" % [act, kind, war.rival().name]
			out.foes[foe] = [int(out.foes.get(foe, [0, 0])[0]) + 1, int(out.foes.get(foe, [0, 0])[1]) + ok], out.spent)
		out.wars += 1
		out.wars_won += int(war.is_won())
		if not war.is_won():
			out.fell[war.act] += 1
		out.faction[(war.heroes[0].run as FrontRun).faction] += 1
		out.faction_won[(war.heroes[0].run as FrontRun).faction] += int(war.is_won())
		for h in war.heroes:
			out.left += int(h.gold)
			out.cards += (h.run as FrontRun).deck.size()
	out["broke"] = _broke
	out["fired"] = _fired
	out["cries"] = _cries
	print("BENCH %d ms, fingerprint %d" % [Time.get_ticks_msec() - began, _print])
	print("LAB ", JSON.stringify(out))

## A whole war played by bots, step by step as the table does it. `fought` is called after every
## battle with (sim, act, kind, relics it was fought with); `spent` sums up gold by what it bought.
## `each` is called before every step.
func _march(war: FrontWar, skill: int, policy: String, fought := Callable(), spent := {}, each := Callable()) -> void:
	var who: Array = range(war.heroes.size())
	for _guard in range(400):
		if each.is_valid():
			war = each.call(war)
		for i: int in who:
			while war.drop_card(i, FrontWarBot.pick_drop(war, i)):
				pass
		match war.todo(who):
			FrontWar.Step.OVER:
				return
			FrontWar.Step.SPOILS: _take(war)
			FrontWar.Step.SHRINE: war.take_relic(FrontWarBot.pick_relic(war))
			FrontWar.Step.REST:
				var choice := {}
				for i: int in who:
					choice[i] = FrontWarBot.pick_camp(war, i)
				war.rest(choice, _rng)
			FrontWar.Step.MARKET:
				for i: int in who:
					var item := FrontWarBot.pick_buy(war, i)
					while item >= 0:
						var it: Dictionary = war.heroes[i].stall.items[item]
						_check(war.buy(i, item, _rng), "a bot could not buy what it picked")
						spent[it.kind] = int(spent.get(it.kind, 0)) + int(it.price)
						item = FrontWarBot.pick_buy(war, i)
				war.finish_stop()
			FrontWar.Step.EVENT:
				var option := FrontWarBot.pick_event(war, who)
				_check(option >= 0, "an event without a way out")
				war.choose_event(option, who, _rng)
			FrontWar.Step.ROAD: war.travel(FrontWarBot.pick_road(war, policy, _rng), who, _rng)
			FrontWar.Step.BATTLE:
				var act := war.act
				var kind := int(war.stop().kind)
				var had := war.relics.duplicate()
				var sim := _battle(war, who, skill) if skill >= 0 else null
				var ok := sim.heroes_won() if sim != null else _rng.randf() < 0.9
				if fought.is_valid():
					fought.call(sim, act, kind, had)
				if sim != null:
					war.record(who, sim)
				war.report(ok, _rng)
				if ok and not war.over:
					war.make_rewards(who, _rng)
				elif not ok:
					war.learn(who, _rng)
	_check(false, "a war got stuck at %s" % str(war.todo(who)))

func _take(war: FrontWar) -> void:
	for h in war.heroes:
		if not (h.run as FrontRun).reward.is_empty():
			(h.run as FrontRun).take(FrontWar.best_reward(h.run))

func _new_war(n: int) -> FrontWar:
	var war := FrontWar.create(1, _rng.randi_range(1, 0x7fffffff))
	for i in range(n):
		war.enlist("h%d" % i, i % 4, false, [], _rng)
	return war

## A table against this foe, wherever the war may stand.
func _table(war: FrontWar, who: Array, foe: Dictionary, p_seed: int) -> FrontWarband:
	var sim := FrontWarband.new()
	sim.muster(who.map(func(i: int) -> int: return war.heroes[i].run.faction), who.map(func(i: int) -> Array: return war.heroes[i].run.deck), foe, war.relics, p_seed)
	sim.oath = war.oath
	return sim

func _boss(at: int, n: int) -> Dictionary:
	return FrontWar.size_up(FrontCampaign.Stop.BOSS, at, mini(at / 2, 2), n, 1, false)

func _token(sim: FrontWarband, seat: int, row: int, power: int, shield := false) -> FrontSim.Unit:
	sim._next_token_iid += 1
	return sim._spawn_unit(sim.seats[seat], row, FrontSim.CardInst.new(sim._next_token_iid, FrontCards.C_TROOPER_TOKEN, seat, true), power, shield, false, [])

func _check_rules() -> void:
	# Whole battles for every size and foe: cards are never lost, copies match, turns are fair.
	var foes: Array = []
	for kind: int in [FrontCampaign.Stop.FIGHT, FrontCampaign.Stop.ELITE, FrontCampaign.Stop.BOSS]:
		for f in range([FrontCampaign.CAPTAINS, FrontCampaign.LIEUTENANTS, FrontRun.RIVALS][kind].size()):
			foes.append([kind, f])
	for k in range(foes.size() * 2):
		var kind: int = foes[k % foes.size()][0]
		var f: int = foes[k % foes.size()][1]
		var n := 1 + (k + k / foes.size() * 2) % 4
		var war := _new_war(n)
		war.relics.assign(range(FrontWarband.RELICS.size()) if k % 2 == 1 else [])
		var bad := [""]
		_play(_table(war, range(n), FrontWar.size_up(kind, f, k % 3, n, 1, false), _rng.randi()), FrontWarBot.new(2, _rng.randi()), 1, func(sim: FrontWarband) -> void:
			if bad[0] == "":
				bad[0] = sim.check_invariants()
			if kind == FrontCampaign.Stop.FIGHT and (sim.next_power() != -1 or sim.rage or int(sim.public_state().war.power) != -1):
				bad[0] = "a captain has a power"
			for i in range(1, n):
				if not is_same(sim.seats[i].rows, sim.seats[0].rows) or not is_same(sim.seats[i].hexes, sim.seats[0].hexes):
					bad[0] = "hero %d left the shared board" % i)
		_check(bad[0] == "", "%d heroes against %s: %s" % [n, FrontCampaign.foe_info(kind, f).name, bad[0]])

	var war := _new_war(3)
	var sim := _table(war, [0, 1, 2], _boss(0, 3), 11)
	sim.start_round()
	_check(sim.turns == [0, 1, 2, 0], "every hero may act at once, got %s" % str(sim.turns))
	_check(not bool(sim.submit_action(3, 0, 0, 0, -1).ok), "the Warlord waits for the heroes")
	sim.submit_action(2, 0, int(FrontCards.get_card(sim.seats[2].hand[0]).row) % 2, 3, -1)
	_check(not bool(sim.submit_action(2, 0, 0, 3, -1).ok), "one card each turn")
	_check(sim.seat_power(0) == sim.seat_power(2), "one hero's units count for all")
	sim.submit_action(0, -1, 0, -1, -1)
	_check(not sim.enemy_turn, "the turn waits for the last hero")
	sim.submit_action(1, -1, 0, -1, -1)
	_check(sim.enemy_turn and sim.turns[3] == 3, "then the Warlord answers")
	var before := sim.seats[3].hand_insts.size()
	for _i in range(sim.plays):
		_check(sim.enemy_turn, "it plays %d cards a turn" % sim.plays)
		sim.submit_action(3, 0, int(FrontCards.get_card(sim.seats[3].hand[0]).row) % 2, 0, -1)
	_check(not sim.enemy_turn and sim.turns[2] == 2 and sim.turns[0] == 3, "back to the one hero still standing")
	_check(before - sim.seats[3].hand_insts.size() <= sim.plays, "cards leave the Warlord's hand")

	# A gift, even from somebody who passed.
	var hand0 := sim.seats[0].hand_insts.size()
	var hand2 := sim.seats[2].hand_insts.size()
	_check(not sim.can_give(0, 1), "nobody hands cards to someone who passed")
	_check(bool(sim.give(0, 0, 2).ok) and sim.seats[0].hand_insts.size() == hand0 - 1 and sim.seats[2].hand_insts.size() == hand2 + 1, "a card changes hands")
	_check(not bool(sim.give(0, 0, 2).ok), "one gift a round")
	_check(sim.check_invariants() == "", sim.check_invariants())

	# Breaking a power, and a power going off.
	for broken in [true, false]:
		sim = _table(war, [0, 1, 2], _boss(0, 3), 12)
		sim.start_round()
		var evs: Array = []
		for t in range(FrontWarband.POWER_EVERY):
			sim.got = sim.need - 1 if broken else 0
			if broken:
				var u := sim._spawn_unit(sim.seats[3], 0, FrontSim.CardInst.new(900 + t, FrontCards.C_TROOPER_TOKEN, 3, true), 9, false, false, [])
				var done: Array = []
				sim._why = "card"
				sim._strike_unit(1, 3, u, 2, [], done)
				sim._tally(1, done)
				evs.append_array(done)
			for i in range(3):
				var id := _harmless(sim, i)
				evs.append_array(sim.submit_action(i, id, int(FrontCards.get_card(sim.seats[i].hand[id]).row) % 2, 3, -1).events)
			for _i in range(sim.plays):
				if sim.enemy_turn:
					evs.append_array(sim.submit_action(3, 0, int(FrontCards.get_card(sim.seats[3].hand[0]).row) % 2, 0, -1).events)
		var kinds := evs.map(func(e: Dictionary) -> int: return int(e.ev))
		_check(kinds.has(FrontSim.Ev.BREAK) == broken and kinds.has(FrontSim.Ev.POWER) != broken, "power %s" % ("should break" if broken else "should go off"))

	# Last stands: every power does what it says to exactly the units it marked.
	for p in range(FrontWarband.POWER_NAMES.size()):
		if p == FrontWarband.Power.CROWN:
			continue
		sim = _table(war, [0, 1, 2], _boss(0, 3), 21)
		sim.seats[0].crowns = 1
		sim.start_round()
		_check(sim.rage, "a Warlord that lost a round makes its last stand")
		sim.last_power = p
		for i in range(6):
			sim._spawn_unit(sim.seats[0], i % 2, FrontSim.CardInst.new(900 + i, FrontCards.C_TROOPER_TOKEN, 0, true), 5 + i, i == 0, false, [])
			sim._spawn_unit(sim.seats[3], i % 2, FrontSim.CardInst.new(950 + i, FrontCards.C_TROOPER_TOKEN, 3, true), 5, false, false, [])
		var marked := sim.threatened()
		var lead := sim.lead(0)
		var evs: Array = []
		sim._unleash(evs)
		var hit := {}
		for ev: Dictionary in evs:
			if int(ev.ev) == FrontSim.Ev.DAMAGE:
				hit[int(ev.uid)] = true
		_check(hit.size() == marked.size() and hit.keys().all(func(u: int) -> bool: return marked.has(u)), "power %d hit other units than it marked" % p)
		_check(sim.lead(0) < lead, "power %d did nothing" % p)
		_check(FrontWarband.power_text(p, 3) != "", "power %d has no text" % p)

	# Oaths.
	for o in range(FrontWarband.OATHS.size()):
		for n in [1, 4]:
			_check(FrontWarband.oath_text(o, n) != "" and not FrontWarband.oath_text(o, n).contains("%"), "oath %d has no text" % o)
	war.travel(war.roads[0], [0, 1, 2], _rng)
	sim = _battle(war, [0, 1, 2], 1)
	for o in range(FrontWarband.OATHS.size()):
		sim.oath = o
		sim.seats[0].crowns = 2
		sim.seats[3].crowns = 0
		sim.round_no = 2
		sim.cries = 0
		sim.breaks = 2
		sim.best_margin = 99
		sim.deeds[0].helped = 99
		for i in range(3):
			while sim.seats[i].hand_insts.size() < 2:
				sim.seats[i].hand_insts.append(FrontSim.CardInst.new(0, FrontCards.C_BREACHER, i))
		_check(sim.oath_kept(), "oath %d should be kept" % o)
		match o:
			FrontWarband.Oath.BREAK: sim.breaks = 1
			FrontWarband.Oath.SWIFT: sim.round_no = 3
			FrontWarband.Oath.HELP: sim.deeds = [{"helped": 1}]
			FrontWarband.Oath.CRUSH: sim.best_margin = 3
			FrontWarband.Oath.QUIET: sim.cries = 2
			FrontWarband.Oath.SPARE: for i in range(3): sim.seats[i].hand_insts.resize(1)
		_check(not sim.oath_kept(), "oath %d should be broken" % o)
		sim.deeds = [{"helped": 99}, {"helped": 0}, {"helped": 0}]
	sim.oath = FrontWarband.Oath.SWIFT
	sim.round_no = 2
	war.record([0, 1, 2], sim)
	_check(war.morale and war.oaths == 1 and int(war.heroes[0].deeds.helped) == 99, "a kept oath and the deeds are written down")
	sim = FrontWarband.new()
	war.deal(sim, [0, 1, 2], 5)
	_check(sim.charge == sim.cry_cost(), "a kept oath readies the Warcry")

	# Each faction's Warcry.
	for f in range(4):
		war = FrontWar.create(1, 1 + f)
		for i in range(2):
			war.enlist("h%d" % i, f, false, [], _rng)
		sim = _table(war, [0, 1], _boss(0, 2), 13)
		sim.start_round()
		for i in range(3):
			sim._spawn_unit(sim.seats[0], 0, FrontSim.CardInst.new(900 + i, FrontCards.C_TROOPER_TOKEN, 0, true), 5, false, false, [])
			sim._spawn_unit(sim.seats[2], 0, FrontSim.CardInst.new(950 + i, FrontCards.C_TROOPER_TOKEN, 2, true), 5, false, false, [])
		_check(not bool(sim.warcry(0).ok), "a Warcry needs a full charge")
		sim.charge = sim.cry_cost()
		var lead := sim.lead(0)
		var cards := sim.seats[1].hand_insts.size()
		_check(bool(sim.warcry(1).ok) and sim.charge == 0, "a full charge can be spent")
		_check(sim.seats[1].hand_insts.size() == cards + 1 if f == 1 else sim.lead(0) >= lead + 6, "Warcry %d did nothing" % f)

	# The bots' quick copy plays every card as a real copy does, and leaves the table alone.
	var tried := 0
	var sketch: FrontSim = null
	for deal in range(12):
		war = _new_war(1 + deal % 4)
		war.relics.assign(range(FrontWarband.RELICS.size()))
		sim = _table(war, range(war.heroes.size()), _boss(deal % 6, war.heroes.size()), 50 + deal)
		sim.start_round()
		var bot := FrontWarBot.new(2, 5)
		for _k in range(40):
			if sim.round_over:
				break
			var seat := range(sim.seat_count).filter(func(i: int) -> bool: return sim.turns[i] == i)[0] as int
			var table := _table_text(sim)
			for h in range(sim.seats[seat].hand_insts.size()):
				for o: Dictionary in sim.play_options(seat, sim.seats[seat].hand_insts[h].card_id, sim.foes[seat]):
					var full := sim.clone()
					sketch = sim.what_if(sketch)
					var a := full.try_play(seat, h, int(o.row), int(o.seat), int(o.uid))
					var b := sketch.try_play(seat, h, int(o.row), int(o.seat), int(o.uid))
					if a != b or _table_text(full) != _table_text(sketch):
						_check(false, "the quick copy played card %d differently" % sim.seats[seat].hand_insts[h].card_id)
					tried += 1
			_check(_table_text(sim) == table, "trying a card changed the table")
			var act := bot.choose_action(sim, seat)
			sim.submit_action(seat, act.card_idx, act.row, act.target_seat, act.target_uid)
	_check(tried > 1000, "too few plays tried: %d" % tried)

	# Forecasts on what one hero sees match the rules, relics included.
	var seen := 0
	for deal in range(12):
		war = _new_war(4)
		war.relics.assign(range(FrontWarband.RELICS.size()))
		sim = _table(war, [0, 1, 2, 3], _boss(deal % 6, 4), 14 + deal)
		sim.start_round()
		var bot := FrontWarBot.new(2, 3)
		for _k in range(60):
			if sim.round_over:
				break
			var seat := range(5).filter(func(i: int) -> bool: return sim.turns[i] == i)[0] as int
			var act := bot.choose_action(sim, seat)
			var guess := FrontWarband.new()
			guess.read_public(bytes_to_var(var_to_bytes(sim.public_state())), seat, sim.seats[seat].hand, sim.seats[seat].discard)
			if act.card_idx >= 0 and seat < 4:
				var truth := sim.clone()
				guess.try_play(seat, act.card_idx, act.row, act.target_seat, act.target_uid)
				truth.try_play(seat, act.card_idx, act.row, act.target_seat, act.target_uid)
				# A revived unit depends on discards of others, a stolen card on a hand: nobody sees those.
				_check(guess.lead(seat) == truth.lead(seat), "forecast %d, truth %d" % [guess.lead(seat), truth.lead(seat)])
				seen += 1
			sim.submit_action(seat, act.card_idx, act.row, act.target_seat, act.target_uid)
	_check(seen > 60, "too few forecasts checked: %d" % seen)
	_check_relics()

## Everything on the table and in every pile, as text.
func _table_text(sim: FrontSim) -> String:
	var ids := func(l: Array) -> Array: return l.map(func(c: FrontSim.CardInst) -> int: return c.card_id)
	var out: Array = []
	for s in sim.seats:
		out.append([ids.call(s.deck_insts), ids.call(s.hand_insts), ids.call(s.discard_insts), ids.call(s.limbo_insts), s.hexes, s.snared, s.again, s.plays_left, s.passed])
		if sim._has_board(s.idx):
			for r in range(2):
				out.append(s.rows[r].map(func(u: FrontSim.Unit) -> Array:
					return [u.uid, u.card_id, u.power, u.base_power, u.owner, u.row, u.shield, u.ward, u.marked, u.carryover, u.timer, u.keep]))
	return str(out)

## What every relic does in a battle. (Ledger, Stone and Feather work in the war: tests/frontline_campaign.gd.)
func _check_relics() -> void:
	const R := FrontWarband.Relic
	var war := _new_war(2)
	var with := func(relics: Array, foe := 0) -> FrontWarband:
		war.relics.assign(relics)
		return _table(war, [0, 1], _boss(foe, 2), 31)
	var plain: FrontWarband = with.call([])
	_check((with.call([R.DRUM]) as FrontWarband).cry_cost() == plain.cry_cost() - 1, "drum")
	_check((with.call([R.KITCHEN]) as FrontWarband).seats[1].hand_insts.size() == plain.seats[1].hand_insts.size() + 1, "kitchen")
	_check((with.call([R.HAMMER]) as FrontWarband).need == ceili(plain.need * 0.75), "hammer")

	var sim: FrontWarband = with.call([R.STANDARD, R.POUCH, R.PIGEON])
	sim.start_round()
	_check(sim.seats[0].rows[0].size() == 2 and sim.seats[0].rows[1].size() == 1 and sim.seat_power(0) == 10, "standard and pouch: %d" % sim.seat_power(0))
	_check(sim.gifts == [2, 2], "pigeon")

	sim = with.call([R.TOTEM, R.RINGS])
	sim.start_round()
	sim._actor = 0
	var u := _token(sim, 0, 0, 3)
	sim._buff_unit(sim.seats[0], u, 1, [])
	_check(u.power == 4, "the rings ignore my own units")
	sim._actor = 1
	sim._buff_unit(sim.seats[1], u, 1, [])
	_check(u.power == 6, "the rings add 1 for a friend's unit")
	sim.force_hand_for_test(0, [FrontCards.C_SHOTGUNNER, FrontCards.C_BREACHER])
	sim.submit_action(0, 0, 0, 2, -1)
	_check((sim.seats[0].rows[0][-1] as FrontSim.Unit).power == 9 and not sim._totem, "totem: +3 on the first unit")

	# Whetstone: the first hit of a turn, and only that one.
	sim = with.call([R.WHETSTONE])
	sim.start_round()
	var a := _token(sim, 2, 0, 20)
	var b := _token(sim, 2, 0, 15)
	sim.force_hand_for_test(0, [FrontCards.C_FRAG, FrontCards.C_FRAG])
	sim.submit_action(0, 0, 0, 2, -1)
	_check(a.power == 14 and b.power == 11, "whetstone: %d and %d" % [a.power, b.power])
	_check(not sim._whet and not (sim.clone() as FrontWarband)._whet, "the whetstone is used up, on a copy as well")
	sim._begin_side(true)
	sim._begin_side(false)
	_check(sim._whet and (sim.clone() as FrontWarband)._whet, "and back the next turn")

	# Ember Urn: a fallen unit burns the strongest enemy.
	sim = with.call([R.EMBER])
	sim.start_round()
	a = _token(sim, 2, 1, 9)
	b = _token(sim, 2, 0, 5)
	u = _token(sim, 0, 0, 2)
	sim._strike_unit(2, 0, u, 2, [], [])
	_check(a.power == 7 and b.power == 5, "ember")

	# Iron Rim: a block makes the unit stronger.
	sim = with.call([R.RIM])
	sim.start_round()
	u = _token(sim, 0, 0, 4, true)
	a = _token(sim, 2, 0, 4, true)
	sim._strike_unit(2, 0, u, 3, [], [])
	sim._strike_unit(0, 2, a, 3, [], [])
	_check(u.power == 6 and not u.shield and a.power == 4, "rim")

	# Broken Seal: a broken power draws everybody a card.
	sim = with.call([R.SEAL])
	sim.start_round()
	for i in range(2):
		sim.force_hand_for_test(i, [])
	sim.got = sim.need
	sim._wear_down(0, [], [])
	_check(sim.breaks == 1 and sim.seats[0].hand_insts.size() == 1 and sim.seats[1].hand_insts.size() == 1, "seal")

	# Black Pennant and Warm Hearth: from one round to the next.
	for lost: bool in [true, false]:
		sim = with.call([R.PENNANT, R.HEARTH])
		sim.start_round()
		a = _token(sim, 0, 0, 9)
		a.power = 12
		b = _token(sim, 0, 1, 5)
		_token(sim, 2, 0, 40 if lost else 1)
		for seat: int in [0, 1, 2]:
			while not sim.seats[seat].passed:
				sim.submit_action(seat, -1, 0, -1, -1)
		_check(sim.round_over, "everybody passed")
		sim.start_round()
		_check(sim.charge == (sim.cry_cost() if lost else 0), "pennant after a round %s" % ("lost" if lost else "won"))
		_check(sim.seats[0].rows[0] == [a] and a.power == 9 and sim.seats[0].rows[1].is_empty(), "hearth")

	# No power at all, and none to break.
	war.relics.assign([R.HAMMER, R.SEAL])
	sim = _table(war, [0, 1], FrontWar.size_up(FrontCampaign.Stop.FIGHT, 0, 0, 2, 1, false), 9)
	sim.seats[0].crowns = 1
	sim.start_round()
	sim._wear_down(0, [{"ev": FrontSim.Ev.DAMAGE, "seat": 2, "amount": 50, "blocked": false}], [])
	_check(sim.next_power() == -1 and not sim.rage and sim.breaks == 0 and sim.threatened().is_empty() and FrontWarband.power_text(-1, 2) == "", "a captain has no power")

func _harmless(sim: FrontWarband, i: int) -> int:
	for k in range(sim.seats[i].hand.size()):
		if int(FrontCards.get_card(sim.seats[i].hand[k]).target) == FrontCards.Tgt.NONE:
			return k
	return 0
