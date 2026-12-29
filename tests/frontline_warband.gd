extends SceneTree
## Co-op Conquest's rules, and how hard it is.
##
##   $GODOT --headless --path . -s res://tests/frontline_warband.gd            # checks the rules
##   ... -- --lab --heroes=3 --seconds=40 --seed=5                             # Hard bots play whole wars
## `tools/frontline_balance.py --war` runs many labs side by side.

const MAX_ACTIONS := 900

var _fails := 0
var _rng := RandomNumberGenerator.new()
var _broke := 0
var _fired := 0
var _cries := 0

func _initialize() -> void:
	var opts := {}
	for a in OS.get_cmdline_user_args():
		opts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	_rng.seed = int(opts.get("--seed", "7"))
	if opts.has("--lab"):
		_lab(int(opts.get("--heroes", "4")), float(opts.get("--seconds", "40")), int(opts.get("--skill", "2")), int(opts.get("--grade", "1")))
	else:
		_check_rules()
		print("[frontline_warband] %s" % ("ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails))
	quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_warband] FAIL: %s" % what)

## Plays one battle; `each` is called after every action.
func _battle(war: FrontWar, who: Array, skill: int, each := Callable()) -> FrontWarband:
	var sim := FrontWarband.new()
	war.deal(sim, who, _rng.randi())
	var bots: Array = []
	for i in range(who.size()):
		bots.append(FrontWarBot.new(skill, _rng.randi()))
	bots.append(war.make_bot(_rng.randi()))
	for i in range(sim.heroes):
		sim.apply_mulligan(i, bots[i].pick_mulligan(sim.seats[i].hand))
	var n := 0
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
			if each.is_valid():
				each.call(sim)
	_check(n < MAX_ACTIONS, "a battle never ended")
	return sim

func _count(events: Array) -> void:
	for ev: Dictionary in events:
		_broke += int(int(ev.ev) == FrontSim.Ev.BREAK)
		_fired += int(int(ev.ev) == FrontSim.Ev.POWER)

func _lab(n: int, seconds: float, skill: int, grade: int) -> void:
	var out := {"played": [0, 0, 0, 0, 0, 0], "won": [0, 0, 0, 0, 0, 0], "oaths": [0, 0, 0, 0, 0, 0], "sworn": [0, 0, 0, 0, 0, 0], "wars": 0, "wars_won": 0, "turns": 0, "rounds": 0}
	var began := Time.get_ticks_msec()
	var k := _rng.randi_range(0, 3)
	while Time.get_ticks_msec() - began < seconds * 1000.0:
		# The way through is played to the end whatever happens, so late rivals get measured
		# too; lives only decide whether the war counts as won.
		var war := FrontWar.create(grade)
		for i in range(n):
			war.enlist("h%d" % i, (k + i) % 4, true, [], _rng)
		k += 1
		var alive := true
		while not war.is_won():
			var sim := _battle(war, range(n), skill)
			var ok := sim.heroes_won()
			out.played[war.at] += 1
			out.won[war.at] += int(ok)
			out.rounds += sim.round_no
			out.turns += sim.step_no
			war.lives = maxi(war.lives, 1)
			out.oaths[sim.oath] += int(sim.oath_kept())
			out.sworn[sim.oath] += 1
			war.record(range(n), sim)
			war.report(ok, _rng)
			if war.lives <= 0:
				alive = false
			if not ok:
				if not alive:
					break
				continue
			if war.is_won():
				break
			war.make_rewards(range(n), _rng)
			_take(war)
			var road: int = war.roads[0] if war.roads[0] == FrontWar.Road.CAMP else war.roads[_rng.randi_range(0, war.roads.size() - 1)]
			if war.take_road(road, range(n), _rng):
				_take(war)
			if not war.shrine.is_empty():
				war.take_relic(war.shrine[0])
		out.wars += 1
		out.wars_won += int(war.is_won())
	out["broke"] = _broke
	out["fired"] = _fired
	out["cries"] = _cries
	print("LAB ", JSON.stringify(out))

func _take(war: FrontWar) -> void:
	for h in war.heroes:
		if not (h.run as FrontRun).reward.is_empty():
			(h.run as FrontRun).take(FrontWar.best_reward(h.run))

func _new_war(n: int) -> FrontWar:
	var war := FrontWar.create()
	for i in range(n):
		war.enlist("h%d" % i, i % 4, false, [], _rng)
	return war

func _check_rules() -> void:
	# Whole battles for every size and Warlord: cards are never lost, copies match, turns are fair.
	for n in range(1, 5):
		for at in range(6):
			var war := _new_war(n)
			war.at = at
			war.relics.assign(range(8) if at % 2 == 1 else [])
			var bad := [""]
			_battle(war, range(n), 1, func(sim: FrontWarband) -> void:
				if bad[0] == "":
					bad[0] = sim.check_invariants()
				for i in range(1, n):
					if not is_same(sim.seats[i].rows, sim.seats[0].rows) or not is_same(sim.seats[i].hexes, sim.seats[0].hexes):
						bad[0] = "hero %d left the shared board" % i)
			_check(bad[0] == "", "%d heroes at %d: %s" % [n, at, bad[0]])

	var war := _new_war(3)
	var sim := FrontWarband.new()
	war.deal(sim, [0, 1, 2], 11)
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
		sim = FrontWarband.new()
		war.deal(sim, [0, 1, 2], 12)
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
		sim = FrontWarband.new()
		war.deal(sim, [0, 1, 2], 21)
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
				sim.seats[i].hand_insts.append(sim.seats[3].deck_insts[0])
		_check(sim.oath_kept(), "oath %d should be kept" % o)
		match o:
			FrontWarband.Oath.BREAK: sim.breaks = 1
			FrontWarband.Oath.SWIFT: sim.round_no = 3
			FrontWarband.Oath.HELP: sim.deeds = [{"helped": 1}]
			FrontWarband.Oath.CRUSH: sim.best_margin = 3
			FrontWarband.Oath.QUIET: sim.cries = 1
			FrontWarband.Oath.SPARE: sim.seats[1].hand_insts.clear()
		_check(not sim.oath_kept(), "oath %d should be broken" % o)
		sim.deeds = [{"helped": 99}, {"helped": 0}, {"helped": 0}]
	sim.oath = FrontWarband.Oath.SWIFT
	sim.round_no = 2
	war.record([0, 1, 2], sim)
	_check(war.morale and war.oaths == 1 and int(war.heroes[0].deeds.helped) == 99, "a kept oath and the deeds are written down")
	sim = FrontWarband.new()
	war.deal(sim, [0, 1, 2], 5)
	_check(sim.charge == sim.cry_cost(), "a kept oath readies the Warcry")
	_check(FrontWar.from_dict(str_to_var(var_to_str(war.to_dict()))).to_dict() == war.to_dict(), "the chronicle survives saving")

	# Each faction's Warcry.
	for f in range(4):
		sim = FrontWarband.new()
		war = FrontWar.create()
		for i in range(2):
			war.enlist("h%d" % i, f, false, [], _rng)
		war.deal(sim, [0, 1], 13)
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

	# Forecasts on what one hero sees match the rules, relics included.
	war = _new_war(4)
	war.relics.assign([FrontWarband.Relic.RINGS, FrontWarband.Relic.TOTEM])
	sim = FrontWarband.new()
	war.deal(sim, [0, 1, 2, 3], 14)
	sim.start_round()
	var bot := FrontWarBot.new(2, 3)
	var seen := 0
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
			_check(guess.lead(seat) == truth.lead(seat), "forecast %d, truth %d" % [guess.lead(seat), truth.lead(seat)])
			seen += 1
		sim.submit_action(seat, act.card_idx, act.row, act.target_seat, act.target_uid)
	_check(seen > 10, "too few forecasts checked: %d" % seen)

	# The war: rewards, roads, saving, coming back with other people.
	war = _new_war(2)
	war.report(true, _rng)
	_check(war.at == 1 and war.roads.size() == 3 and not war.roads.has(FrontWar.Road.CAMP), "three ways on after a win")
	war.make_rewards([0, 1], _rng)
	_check(war.heroes.all(func(h: Dictionary) -> bool: return h.run.reward.size() == 4), "everyone has a reward of their own")
	var copy := FrontWar.from_dict(str_to_var(var_to_str(war.to_dict())))  # as ConfigFile stores it
	_check(copy != null and copy.to_dict() == war.to_dict(), "a war survives saving")
	_take(copy)
	copy.report(false, _rng)
	_check(copy.lives == 1 and not copy.over, "a defeat costs a life")
	copy.report(true, _rng)
	_check(copy.roads[0] == FrontWar.Road.CAMP, "a camp is offered to the wounded")
	copy.take_road(FrontWar.Road.CAMP, [0, 1], _rng)
	_check(copy.lives == 2, "camping heals")
	var size0 := (copy.heroes[0].run as FrontRun).won.size()
	var i := copy.enlist("late", 3, false, [0, 1], _rng)
	_check(i == 2 and (copy.heroes[2].run as FrontRun).won.size() == 2 and size0 == 1, "a latecomer catches up")
	_check(copy.enlist("h1", 0, false, [0], _rng) == 1, "a returning hero keeps their deck")
	_check(copy.take_road(FrontWar.Road.FORGE, [0], _rng) and (copy.heroes[0].run as FrontRun).reward.all(func(id: int) -> bool: return id >= FrontCards.UP), "the forge upgrades")
	copy.relics.assign([FrontWarband.Relic.FEATHER])
	copy.report(false, _rng)
	_check(copy.lives == 2 and copy.relics.is_empty(), "the feather saves a life once")
	for broken: Dictionary in [{}, {"heroes": [3]}, {"heroes": [], "at": 2}]:
		_check(FrontWar.from_dict(broken) == null, "a broken save is refused")

func _harmless(sim: FrontWarband, i: int) -> int:
	for k in range(sim.seats[i].hand.size()):
		if int(FrontCards.get_card(sim.seats[i].hand[k]).target) == FrontCards.Tgt.NONE:
			return k
	return 0
