extends SceneTree
## Full verification suite for Frontline (implements all 5 checks from the
## `card-game` skill plus protocol, mechanics, and 4-faction balance math):
##   1. 10,000+ legal turns with strict zone/iid invariant check after EVERY turn.
##   2. Shuffle uniformity: 4-card deck shuffled 24,000 times -> chi-square < 41.6.
##   3. Determinism: same seed + same inputs replay to identical `state_hash()`.
##   4. Trigger loop depth cap: A draws when B drawn, B when A -> stops at 100 with log.
##   5. Balance & skill audit: 4-faction round-robin win rates + Easy/Normal/Hard ladder.

const C := preload("res://scripts/frontline/front_cards.gd")
const Rate := preload("res://tests/frontline_rate.gd")

## Cards that may go on for as long as they stand. Any other must stop: the Archdruid did not,
## and won rounds by itself. Rate a card before adding it (tools/frontline_balance.py --rate).
const ENDLESS := [C.C_FLAK_TURRET, C.C_NAPALM]

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		printerr("[FAIL] ", msg)

func _initialize() -> void:
	# --part=rules, turns, balance or ladder runs one part; several can run side by side.
	var part := "all"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = a.substr(7)
	if part in ["all", "rules"]:
		_test_decks()
		_test_proto()
		_test_mechanics()
		_test_nothing_grows_forever()
		_test_aiming_and_weather()
		_test_forecast_matches_play()
		_test_effects()
		_test_identities()
		_test_duels()
		_test_draft()
		_test_upgrades()
		_test_specials()
		_test_special_supply()
		_test_run()
		_test_lead()
		_test_shuffle_uniformity()
		_test_replay_determinism()
		_test_trigger_loop_cap()
	if part in ["all", "turns"]:
		_test_10k_turns_invariants()
	if part in ["all", "balance"]:
		_test_balance()
	if part in ["all", "ladder"]:
		_test_ladder()
	if _fails == 0:
		print("[frontline_sim_test] ALL PASSED")
		quit(0)
	else:
		printerr("[frontline_sim_test] %d FAILURES" % _fails)
		quit(1)

func _test_decks() -> void:
	var all := FrontCards.all_ids()
	_check(all.size() == 52, "Expected 36 cards and 16 specials, got %d" % all.size())
	for f in range(4):
		var deck := FrontCards.build_deck(f)
		_check(deck.size() == 16, "Faction %d deck size %d != 16" % [f, deck.size()])
		for cid in deck:
			var d := FrontCards.get_card(cid)
			_check(not d.is_empty(), "Missing card def %d" % cid)
			_check(int(d.faction) == f, "Card %d faction mismatch" % cid)
			_check(not (d.ops as Array).is_empty(), "Card %d has empty ops" % cid)

func _test_proto() -> void:
	var client_msgs := [
		[Proto.FR_PLAY, 1, 0, 0, 1, -1],
		[Proto.FR_MULLIGAN, 3],
		[Proto.FR_DECK, 2],
		[Proto.FR_LOOK, 0],
		[Proto.FR_READY],
	]
	for m in client_msgs:
		_check(Proto.valid(m), "Proto.valid failed for %s" % str(m))
		_check(Proto.client_layout(Proto.encode(m)), "Proto.client_layout failed for %s" % str(m))
	var host_msgs := [
		[Proto.FR_SETUP, {"seats": 4}],
		[Proto.FR_FLOW, 2, 14.0],
		[Proto.FR_HAND, [0, 1, 2], 8, [], 0],
		[Proto.FR_STATE, {"round": 1}],
		[Proto.FR_EVENT, []],
		[Proto.FR_RESULTS, [], true],
	]
	for m in host_msgs:
		_check(Proto.valid(m), "Proto.valid failed for host msg %s" % str(m))

func _test_mechanics() -> void:
	var sim := FrontSim.new()
	sim.setup(2, [FrontCards.Faction.ORDNANCE, FrontCards.Faction.OPTICS], 42)
	sim.apply_mulligan(0, 0)
	sim.apply_mulligan(1, 0)
	sim.start_round()
	sim.turn_seat = 0  # who leads is chance

	sim.force_hand_for_test(0, [FrontCards.C_BREACHER, FrontCards.C_FRAG, FrontCards.C_NAPALM, FrontCards.C_OVERCHARGE])
	sim.force_hand_for_test(1, [FrontCards.C_JAMMER, FrontCards.C_RECON_DRONE, FrontCards.C_EMP_PULSE, FrontCards.C_HOLO_DECOY])

	var r0 := sim.submit_action(0, 0, 0, 1, -1)
	_check(bool(r0.ok) and sim.seat_power(0) == 5, "Flame Squire should deploy with 5 power")
	_check(sim.check_invariants() == "", "Invariant failed after Flame Squire: %s" % sim.check_invariants())

	var r1 := sim.submit_action(1, 0, 1, 0, -1)
	_check(bool(r1.ok) and sim.seat_power(1) == 4, "Rune Guard should deploy with 4 power")

	var r2 := sim.submit_action(0, 0, 1, 1, -1)
	var cancelled := false
	for ev: Dictionary in r2.events:
		if int(ev.ev) == FrontSim.Ev.CANCEL:
			cancelled = true
	_check(cancelled and sim.seat_power(1) == 4, "Rune Guard should cancel Fireball")
	_check(sim.check_invariants() == "", "Invariant failed after cancel: %s" % sim.check_invariants())

	var hand_before := sim.seats[1].hand.size()
	var r3 := sim.submit_action(1, 0, 1, 0, -1)
	_check(bool(r3.ok) and sim.seat_power(0) == 11, "Raven Spy should add 6 power to rival")
	_check(sim.seats[1].hand.size() == hand_before - 1 + 2, "Raven Spy should draw 2 cards")
	_check(sim.check_invariants() == "", "Invariant failed after Spy: %s" % sim.check_invariants())

	# Carryover test
	var sim2 := FrontSim.new()
	sim2.setup(2, [FrontCards.Faction.BASTION, FrontCards.Faction.VANGUARD], 99)
	sim2.apply_mulligan(0, 0)
	sim2.apply_mulligan(1, 0)
	sim2.start_round()
	sim2.turn_seat = 0
	sim2.force_hand_for_test(0, [FrontCards.C_BUNKER_WALL, FrontCards.C_AEGIS_CORE])
	sim2.force_hand_for_test(1, [FrontCards.C_SMG_RUNNER])
	sim2.submit_action(0, 0, 0, 1, -1)
	sim2.submit_action(1, 0, 0, 0, -1)
	sim2.submit_action(0, -1, 0, -1, -1)
	sim2.submit_action(1, -1, 0, -1, -1)
	_check(sim2.round_over, "Round 1 should end when both pass")
	sim2.start_round()
	_check(sim2.seat_power(0) == int(FrontCards.get_card(FrontCards.C_BUNKER_WALL).power), "Stone Keep Carryover should persist (got %d)" % sim2.seat_power(0))
	_check(sim2.seat_power(1) == 0, "Non-carryover unit should clear")
	_check(sim2.check_invariants() == "", "Invariant failed after carryover: %s" % sim2.check_invariants())

func _deal(fa: int, fb: int, a: Array[int], b: Array[int]) -> FrontSim:
	var sim := FrontSim.new()
	sim.setup(2, [fa, fb], 5)
	sim.start_round()
	sim.force_hand_for_test(0, a)
	sim.force_hand_for_test(1, b)
	return sim

func _test_aiming_and_weather() -> void:
	# The picked unit is hit, not the strongest; row spells go where they are aimed.
	var sim := _deal(FrontCards.Faction.OPTICS, FrontCards.Faction.BASTION,
		[FrontCards.C_HOLO_DECOY, FrontCards.C_HOLO_DECOY, FrontCards.C_TELEPORTER, FrontCards.C_EMP_PULSE],
		[FrontCards.C_BUNKER_WALL, FrontCards.C_AEGIS_CORE, FrontCards.C_ARMOR_TECH])
	sim.submit_action(0, 0, 0, 1, -1)
	sim.submit_action(1, 0, 0, 0, -1)
	sim.submit_action(0, 0, 0, 1, -1)
	sim.submit_action(1, 0, 1, 0, -1)
	_check(sim.play_options(0, FrontCards.C_TELEPORTER, 1).size() == 2, "Frostbolt should offer both enemy units")
	_check(sim.play_options(0, FrontCards.C_HOLO_DECOY, 1).size() == 1, "Ice Decoy has nothing to choose")
	var weak: FrontSim.Unit = sim.seats[1].rows[0][0]
	var relic: int = FrontCards.get_card(FrontCards.C_AEGIS_CORE).power
	sim.submit_action(0, 0, 0, 1, weak.uid)
	_check(sim.seats[1].rows[0].is_empty() and sim.row_power(1, 1) == relic, "Frostbolt should hit the unit picked")
	sim.submit_action(1, -1, 0, -1, -1)
	sim.submit_action(0, 0, 1, 1, -1)
	_check(int(sim.seats[1].hexes[1]) == FrontCards.Hex.EMP and sim.row_power(1, 1) == relic - 2, "Blizzard should chill the row picked")
	# Eclipse ends what hurts me and helps rivals, and keeps my Blizzard on them.
	var ec := _deal(FrontCards.Faction.OPTICS, FrontCards.Faction.BASTION, [FrontCards.C_BLACKOUT], [])
	ec.seats[0].hexes = [FrontCards.Hex.NAPALM, FrontCards.Hex.HASTE]
	ec.seats[1].hexes = [FrontCards.Hex.EMP, FrontCards.Hex.FORTIFY]
	ec.submit_action(0, 0, 0, 1, -1)
	_check(ec.seats[0].hexes == [FrontCards.Hex.NONE, FrontCards.Hex.HASTE], "Eclipse should clear only bad Weather on me")
	_check(ec.seats[1].hexes == [FrontCards.Hex.EMP, FrontCards.Hex.NONE], "Eclipse should clear only good Weather on rivals")

## The effects that tie a card to the state of the board, and the limits on growth.
func _test_effects() -> void:
	# Frost Mage gains exactly what it takes: 2 from a unit, nothing through a Shield.
	var a := _deal(1, 3, [FrontCards.C_LASER_SNIPER, FrontCards.C_LASER_SNIPER], [FrontCards.C_BUNKER_WALL, FrontCards.C_RIOT_GUARD])
	var mage: int = FrontCards.get_card(FrontCards.C_LASER_SNIPER).power
	a.submit_action(0, 0, 1, 1, -1)
	_check(a.seat_power(0) == mage, "Frost Mage gained Power from an empty board")
	a.submit_action(1, 0, 0, 0, -1)
	a.submit_action(0, 0, 1, 1, -1)
	_check(a.seat_power(0) == mage * 2 + 2 and a.seat_power(1) == FrontCards.get_card(FrontCards.C_BUNKER_WALL).power - 2, "Frost Mage should drain 2")
	var b := _deal(1, 3, [FrontCards.C_FRAG, FrontCards.C_LASER_SNIPER], [FrontCards.C_RIOT_GUARD])
	b.turn_seat = 1
	b.submit_action(1, 0, 0, 0, -1)
	b.submit_action(0, 0, 1, 1, -1)
	_check(b.seat_power(0) == mage, "Frost Mage drained through a Shield")
	# Pyromancer draws only on a kill.
	for kill: bool in [true, false]:
		var p := _deal(0, 2, [FrontCards.C_DEMOLITIONIST, FrontCards.C_FRAG], [FrontCards.C_JUMP_SQUAD])
		p.turn_seat = 1
		p.submit_action(1, 0, 0, 0, -1)
		var victim: FrontSim.Unit = p.seats[1].rows[0][0]
		victim.power = 3 if kill else 4
		p.submit_action(0, 0, 1, 1, victim.uid)
		_check(p.seats[0].hand_insts.size() == (2 if kill else 1), "Pyromancer drew wrongly (kill %s)" % kill)
	# Leaves: Acorn Cache needs two in Front, Pack Alpha hits once per Front unit up to 4.
	for n in range(6):
		var l := _deal(2, 3, [FrontCards.C_SUPPLY_CRATE, FrontCards.C_SQUAD_CAPTAIN, FrontCards.C_FIELD_MEDIC], [])
		for _i in range(n):
			l._spawn_unit(l.seats[0], 0, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, 0, true), 3, false, false, [])
		var foe := l._spawn_unit(l.seats[1], 0, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, 1, true), 9, false, false, [])
		var held := l.seats[0].hand_insts.size()
		l.try_play(0, 0, 1, 1, -1)
		_check(l.seats[0].hand_insts.size() == held - (0 if n >= 2 else 1), "Acorn Cache with %d in Front" % n)
		l.try_play(0, 0, 0, 1, foe.uid)
		_check(foe.power == 9 - mini(4, n + 1), "Pack Alpha with %d others in Front" % n)
	# What grows each turn is limited, however wide the board.
	var g := _deal(2, 3, [], [])
	for i in range(6):
		g._spawn_unit(g.seats[0], 0, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, 0, true), 3, false, false, [])
	g._spawn_unit(g.seats[0], 1, FrontSim.CardInst.new(0, FrontCards.C_HILL_COMMANDER, 0, true), 5, false, false, [])
	var was := g.seat_power(0)
	g._end_of_turn_triggers(g.seats[0], [])
	_check(g.seat_power(0) == was + FrontSim.DRUID_ALLIES, "Archdruid should lift two allies")
	var twin := g.clone()
	for _i in range(9):
		g._end_of_turn_triggers(g.seats[0], [])
		twin._end_of_turn_triggers(twin.seats[0], [])
	_check(g.seat_power(0) == was + FrontSim.DRUID_TOTAL, "Archdruid should give %d in all, gave %d" % [FrontSim.DRUID_TOTAL, g.seat_power(0) - was])
	_check(twin.seat_power(0) == g.seat_power(0), "a cloned Archdruid should remember what it gave")
	var ent := _deal(2, 3, [], [])
	ent._spawn_unit(ent.seats[0], 0, FrontSim.CardInst.new(0, FrontCards.C_BURST_TROOPER, 0, true), 5, false, false, [])
	for _i in range(9):
		ent._end_of_turn_triggers(ent.seats[0], [])
	_check(ent.seat_power(0) == 5 + FrontSim.ENT_GROWTH, "Briar Ent should stop at %d" % (5 + FrontSim.ENT_GROWTH))
	# Royal Guard sweeps the Front only; a revived Armorer brings no Shield it never had.
	var k := _deal(3, 2, [FrontCards.C_HEAVY_GUNNER, FrontCards.C_REPAIR_BAY], [])
	for row: int in [0, 0, 1]:
		k._spawn_unit(k.seats[1], row, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, 1, true), 3, false, false, [])
	k.try_play(0, 0, 0, 1, -1)
	_check(k.row_power(1, 0) == 2 and k.row_power(1, 1) == 3, "Royal Guard should deal 2 to each Front enemy")
	# Royal Scorch takes one enemy, never an own unit, however strong.
	var z := _deal(3, 2, [FrontCards.C_BOUNTY], [])
	z._spawn_unit(z.seats[0], 0, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, 0, true), 9, false, false, [])
	for power: int in [6, 6, 3]:
		z._spawn_unit(z.seats[1], 0, FrontSim.CardInst.new(0, FrontCards.C_TROOPER_TOKEN, 1, true), power, false, false, [])
	z.try_play(0, 0, 0, 1, -1)
	_check(z.seat_power(0) == 9 and z.seat_power(1) == 9, "Royal Scorch should destroy one 6-Power enemy only")
	k.seats[0].discard_insts.append(FrontSim.CardInst.new(0, FrontCards.C_ARMOR_TECH, 0))
	k.try_play(0, 0, 0, 1, -1)
	_check(not (k.seats[0].rows[0][-1] as FrontSim.Unit).shield, "Armorer was revived with a Shield")

## No faction may be a one-trick deck: each has the basic tools, in its own amount.
func _test_identities() -> void:
	for f in range(4):
		var has := {}
		for id in FrontCards.all_ids():
			var d := FrontCards.get_card(id)
			if int(d.faction) != f:
				continue
			if int(d.kind) == FrontCards.Kind.HEX:
				has.weather = true
			if id == FrontCards.C_HOLO_DECOY:
				has.cards = true
			for o: Dictionary in d.ops:
				if int(o.op) in [FrontCards.Op.STRIKE, FrontCards.Op.STRIKE_ROW, FrontCards.Op.STRIKE_SPLASH, FrontCards.Op.BOUNTY]:
					has.removal = true
				if int(o.op) in [FrontCards.Op.RALLY, FrontCards.Op.BUFF_ALLY, FrontCards.Op.BUFF_SHIELD_ALLY, FrontCards.Op.DOUBLE_ALLY] or o.has("drain"):
					has.power = true
				if int(o.op) == FrontCards.Op.DRAW or o.has("on_kill_draw"):
					has.cards = true
		for tool: String in ["removal", "power", "cards", "weather"]:
			_check(has.has(tool), "%s has no %s" % [FrontCards.FACTION_NAMES[f], tool])

## One foe a round: everybody has one, never the same twice from four seats up, and
## nothing in one duel touches another.
func _test_duels() -> void:
	for n: int in [2, 4, 6, 8]:
		for k in range(50):
			var sim := FrontSim.new()
			sim.setup(n, [0, 1, 2, 3, 0, 1, 2, 3], 60 + k)
			var met := {}
			for f: Array in sim.pairings:
				for i in range(n):
					_check(int(f[i]) != i and int(f[int(f[i])]) == i, "Bad pairing at %d seats" % n)
					_check(n == 2 or not met.has([i, f[i]]), "Seat %d meets a foe twice at %d seats" % [i, n])
					met[[i, f[i]]] = true
	for k in range(60):
		var sim := FrontSim.new()
		sim.setup(4, [3, 0, 1, 2], 300 + k)
		sim.start_round()
		var bots: Array[FrontBot] = []
		for i in range(4):
			bots.append(FrontBot.new(0, 40 * k + i))
		while not sim.round_over:
			for i in range(4):
				if sim.round_over or sim.seats[i].done or sim.turns[i] != i:
					continue
				var other: Array = range(4).filter(func(s: int) -> bool: return s != i and s != sim.foes[i])
				var before := [sim.seat_power(other[0]), sim.seat_power(other[1]), sim.seats[other[0]].step]
				var act := bots[i].choose_action(sim, i)
				sim.submit_action(i, int(act.card_idx), int(act.row), other[0], int(act.target_uid))
				_check(before == [sim.seat_power(other[0]), sim.seat_power(other[1]), sim.seats[other[0]].step], "A play reached into another duel")
		for i in range(4):
			var f := sim.foes[i]
			_check(sim.seats[i].crowns == int(sim.seats[i].round_powers[0] >= sim.seats[f].round_powers[0]), "Seat %d has the wrong crown" % i)

## Before rounds 2 and 3 every seat takes a card. Returns what each took.
func _draft(sim: FrontSim, bots: Array) -> Array:
	var took := []
	if sim.round_no > 0:
		sim.make_offers()
		for i in range(sim.seat_count):
			took.append(bots[i].pick_draft(sim, i))
			_check(sim.pick_draft(i, took[i]), "Seat %d could not draft" % i)
	return took

## Offers: distinct, one of the own faction, one more for whoever lost. A pick is one new
## card, once.
func _test_draft() -> void:
	for k in range(200):
		var sim := FrontSim.new()
		sim.setup([2, 4][k % 2], [0, 1, 2, 3], 8000 + k)
		sim.start_round()
		for i in range(sim.seat_count):
			sim.seats[i].round_powers.append([20, 9, 14, 14][i])
		sim.round_over = true
		sim.make_offers()
		for s in sim.seats:
			var lost: bool = s.round_powers[0] < sim.seats[sim.foes[s.idx]].round_powers[0]
			_check(s.offer.size() == (4 if lost else 3), "Seat %d was offered %d cards" % [s.idx, s.offer.size()])
			var seen := {}
			for id in s.offer:
				seen[id] = true
				_check(not id in FrontSim.DRAFT_NEVER and id != FrontCards.C_TROOPER_TOKEN, "Offered card %d" % id)
			_check(seen.size() == s.offer.size(), "The same card offered twice")
			_check(s.offer.any(func(id: int) -> bool: return int(FrontCards.get_card(id).faction) == s.faction), "No card of the own faction")
			_check(not sim.pick_draft(s.idx, s.offer.size()) and not sim.pick_draft(s.idx, -1), "Picked past the offer")
			if k % 3 == 0:  # a full hand: the card goes to the deck
				sim._draw_cards(s, 2, [])
			var want := s.offer[k % 3]
			var held := s.hand_insts.size()
			_check(sim.pick_draft(s.idx, k % 3), "Legal pick refused")
			_check((s.hand if held < FrontSim.HAND_CAP else s.deck).count(want) > 0 and s.hand_insts.size() == mini(held + 1, FrontSim.HAND_CAP), "The pick went missing")
			_check(not sim.pick_draft(s.idx, 0), "Picked twice")
		_check(sim.all_drafted() and sim.check_invariants() == "", "After the draft: %s" % sim.check_invariants())

## Upgrades: the same card a step stronger, doing the same things.
func _test_upgrades() -> void:
	var n := 0
	for id in FrontCards.all_ids():
		var d := FrontCards.get_card(id)
		if not FrontCards.can_upgrade(id):
			_check(int(d.kind) != FrontCards.Kind.UNIT, "%s has no upgrade" % d.name)
			continue
		n += 1
		var u := FrontCards.get_card(id + FrontCards.UP)
		_check(FrontCards.base(int(u.id)) == id and u.name == d.name + "+", "%s: wrong upgrade" % d.name)
		if id == FrontCards.C_KEEPER:
			continue  # stays weak for the swap and grows after it
		if int(d.kind) == FrontCards.Kind.UNIT:
			_check(int(u.power) == int(d.power) + (-2 if int(d.target) == FrontCards.Tgt.RIVAL_SEAT else 2), "%s: wrong Power" % u.name)
		else:
			_check(str(u.ops) != str(d.ops) and u.desc != d.desc, "%s is no stronger" % u.name)
	_check(n == 47, "47 upgrades expected, got %d" % n)
	_check(not FrontCards.all_ids().any(func(id: int) -> bool: return id >= FrontCards.UP), "Upgrades must stay out of the draft")
	# Triggers still know the upgraded card.
	var sim := FrontSim.new()
	sim.setup(2, [0, 2], 9, [[104, 104, 104, 104, 104, 104, 104, 104, 104], [124, 124, 124, 124, 124, 124, 124, 124, 124]])
	sim.start_round()
	sim.turn_seat = 1
	sim.submit_action(1, 0, 0, 0, -1)
	_check(sim.seat_power(1) == 8, "Briar Ent+ should be 7 and grow to 8, is %d" % sim.seat_power(1))
	sim.submit_action(0, 0, 1, 1, -1)
	_check(sim.seat_power(0) == 8 and sim.seat_power(1) == 7, "Flame Tower+ should hit for 1")

## A board to try one card on: [card, row, power] for each side, `hand` for seat 0.
func _board(mine: Array, theirs: Array, hand: Array, foe_hand: Array = []) -> FrontSim:
	var sim := FrontSim.new()
	sim.setup(2, [0, 3], 5, [hand + [0, 0, 0, 0, 0, 0], foe_hand + [30, 30, 30, 30, 30, 30]])
	sim.start_round()
	sim.turn_seat = 0
	for i in range(2):
		var s := sim.seats[i]
		s.deck_insts.append_array(s.hand_insts)
		s.hand_insts.clear()
		for id: int in [hand, foe_hand][i]:
			for c in s.deck_insts:
				if c.card_id == id:
					s.deck_insts.erase(c)
					s.hand_insts.append(c)
					break
		for e: Array in [mine, theirs][i]:
			# Real cards, so that the zones still add up.
			sim._initial_card_count += 1
			var born: Dictionary = (FrontCards.get_card(e[0]).ops as Array)[0]
			var u := sim._spawn_unit(s, e[1], FrontSim.CardInst.new(sim._initial_card_count, e[0], i), e[2], bool(born.get("shield", false)), false, [])
			u.timer = int(born.get("timer", 0))
	return sim

func _powers(sim: FrontSim, seat: int, row: int) -> Array:
	return sim.seats[seat].rows[row].map(func(u: FrontSim.Unit) -> int: return u.power)

func _uid(sim: FrontSim, seat: int, row: int, i: int) -> int:
	return (sim.seats[seat].rows[row][i] as FrontSim.Unit).uid

func _has(res: Dictionary, ev: int) -> bool:
	return (res.events as Array).any(func(e: Dictionary) -> bool: return int(e.ev) == ev)

## Each special card's own rule, and what happens where it meets the others.
func _test_specials() -> void:
	var tested := {}
	var ok := func(id: int, cond: bool, msg: String) -> void:
		tested[id] = true
		_check(cond, "%s: %s" % [C.get_card(id).name, msg])
	var guard := C.C_RIOT_GUARD
	var squire := C.C_BREACHER

	# War Drummer: the turn goes on once, end-of-turn effects run once, and the last card ends it.
	var s := _board([[C.C_BURST_TROOPER, 0, 5]], [], [C.C_DRUMMER, C.C_BARREL, C.C_BARREL], [guard])
	s.submit_action(0, 0, 0, 1, -1)
	ok.call(C.C_DRUMMER, s.turn_seat == 0 and _powers(s, 0, 0) == [5, 7], "the turn should go on, without its end")
	s.submit_action(0, 0, 0, 1, -1)
	ok.call(C.C_DRUMMER, s.turn_seat == 1 and _powers(s, 0, 0) == [6, 7, 5], "one more card only")
	s = _board([], [], [C.C_DRUMMER], [guard])
	s.submit_action(0, 0, 0, 1, -1)
	ok.call(C.C_DRUMMER, s.seats[0].passed and s.turn_seat == 1, "an empty hand ends the round for its owner")

	# Phoenix: back to its owner's hand however it dies, also as a copy.
	s = _board([[C.C_PHOENIX, 1, 3]], [[squire, 0, 5]], [C.C_BARREL], [C.C_TELEPORTER, guard])
	s.submit_action(0, 0, 0, 1, -1)
	s.submit_action(1, 0, 0, 0, _uid(s, 0, 1, 0))
	ok.call(C.C_PHOENIX, s.seats[0].hand == [C.C_PHOENIX] and s.seats[0].rows[1].is_empty(), "should return to hand")
	ok.call(C.C_PHOENIX, s.check_invariants() == "", s.check_invariants())

	# Ember Priest: 6 to each of the two strongest for one ally, whatever Shield it has.
	s = _board([[guard, 0, 3], [squire, 0, 4]], [[squire, 0, 9], [squire, 1, 8], [squire, 1, 3]], [C.C_PRIEST, C.C_BARREL])
	ok.call(C.C_PRIEST, int(s.play_options(0, C.C_PRIEST, 1)[0].uid) == _uid(s, 0, 0, 0), "should offer the weakest ally first")
	s.submit_action(0, 0, 1, 0, _uid(s, 0, 0, 0))
	ok.call(C.C_PRIEST, _powers(s, 0, 0) == [4] and _powers(s, 1, 0) == [3] and _powers(s, 1, 1) == [2, 3], "wrong hits")
	s = _board([[C.C_PHOENIX, 1, 6]], [[squire, 0, 4]], [C.C_PRIEST, C.C_BARREL])
	s.submit_action(0, 0, 1, 0, _uid(s, 0, 1, 0))
	ok.call(C.C_PRIEST, s.seats[0].hand.has(C.C_PHOENIX) and s.seat_power(1) == 0, "a burnt Phoenix should return")
	for c: Array in [[[], [[squire, 0, 4]]], [[[squire, 0, 4]], []]]:
		s = _board(c[0], c[1], [C.C_PRIEST, C.C_BARREL])
		var had := s.seat_power(0)
		s.submit_action(0, 0, 1, 0, -1)
		ok.call(C.C_PRIEST, s.seat_power(0) == had + C.get_card(C.C_PRIEST).power and s.seat_power(1) in [0, 4], "needs both an ally and an enemy")

	# Trial by Fire: a kill is free; a survivor hits back with what it has left.
	for c: Array in [[7, 6, false, [10], []], [5, 12, false, [4], [4]], [7, 5, true, [5], [5]]]:
		s = _board([[squire, 0, c[0]], [squire, 0, 1]], [[squire, 0, c[1]]], [C.C_TRIAL, C.C_BARREL])
		(s.seats[1].rows[0][0] as FrontSim.Unit).shield = c[2]
		s.submit_action(0, 0, 0, 1, _uid(s, 1, 0, 0))
		ok.call(C.C_TRIAL, _powers(s, 0, 0) == c[3] + [1] and _powers(s, 1, 0) == c[4], "%s gave %s and %s" % [c, _powers(s, 0, 0), _powers(s, 1, 0)])

	# Riptide: survivors change rows, the dead do not, and a Shield takes the hit.
	s = _board([], [[squire, 0, 5], [squire, 0, 4], [guard, 0, 4], [squire, 1, 6]], [C.C_RIPTIDE, C.C_BARREL])
	s.submit_action(0, 0, 0, 1, -1)
	ok.call(C.C_RIPTIDE, _powers(s, 1, 0) == [] and _powers(s, 1, 1) == [6, 1, 4], "washed to %s" % str(_powers(s, 1, 1)))
	ok.call(C.C_RIPTIDE, (s.seats[1].rows[1] as Array).all(func(u: FrontSim.Unit) -> bool: return u.row == 1), "units must know their row")

	# Mirror Shade: Power up to 9, Shield, and what the enemy does every turn.
	s = _board([], [[guard, 0, 12]], [C.C_MIRROR, C.C_BARREL])
	s.submit_action(0, 0, 1, 1, -1)
	ok.call(C.C_MIRROR, _powers(s, 0, 1) == [9] and (s.seats[0].rows[1][0] as FrontSim.Unit).shield, "should copy up to 9 and the Shield")
	s = _board([], [[C.C_BURST_TROOPER, 0, 5]], [C.C_MIRROR, C.C_BARREL])
	s.submit_action(0, 0, 1, 1, -1)
	ok.call(C.C_MIRROR, _powers(s, 0, 1) == [6], "a copied Briar Ent should grow")
	s = _board([], [], [C.C_MIRROR, C.C_BARREL])
	s.submit_action(0, 0, 1, 1, -1)
	ok.call(C.C_MIRROR, s.seat_power(0) == 2, "with nothing to copy it stays itself")

	# Thought Thief: hands stay in balance, the card is named to nobody, and it goes home in the end.
	s = _board([], [], [C.C_THIEF, C.C_BARREL], [C.C_JUGGERNAUT])
	var res := s.submit_action(0, 0, 1, 1, -1)
	ok.call(C.C_THIEF, s.seats[0].hand.has(C.C_JUGGERNAUT) and s.seats[1].hand_insts.size() == 1, "should take the card and give one draw")
	ok.call(C.C_THIEF, not str(res.events).contains(str(C.C_JUGGERNAUT)), "the events must not name the card")
	ok.call(C.C_THIEF, s.check_invariants() == "", s.check_invariants())
	s = _board([], [], [C.C_THIEF, C.C_BARREL], [])
	s.submit_action(0, 0, 1, 1, -1)
	ok.call(C.C_THIEF, s.seats[0].hand_insts.size() == 1 and s.seats[1].hand_insts.is_empty(), "an empty hand has nothing to take")

	# Ice Fisher: the next own unit, once; spells and spies do not spring it.
	s = _board([], [], [C.C_FISHER, C.C_BARREL, C.C_BARREL, C.C_BARREL], [C.C_RECON_DRONE, guard, guard, guard])
	s.submit_action(0, 0, 1, 1, -1)
	s.submit_action(1, 0, 1, 0, -1)
	ok.call(C.C_FISHER, s.seats[1].snared and s.seat_power(0) == 11, "a spy should not spring the snare")
	s.submit_action(0, 0, 0, 1, -1)
	s.submit_action(1, 0, 0, 0, -1)
	s.submit_action(0, 0, 0, 1, -1)
	s.submit_action(1, 0, 0, 0, -1)
	ok.call(C.C_FISHER, _powers(s, 1, 0) == [1, C.get_card(guard).power] and not s.seats[1].snared, "should catch one unit: %s" % str(_powers(s, 1, 0)))

	# Elder Seed: the turn it is played counts; passing stops it.
	s = _board([], [], [C.C_SEED, C.C_BARREL, C.C_BARREL, C.C_BARREL], [guard, guard, guard, guard])
	var grown: Array = []
	for _i in range(3):
		s.submit_action(0, 0, int(C.get_card(s.seats[0].hand[0]).row), 1, -1)
		grown.append(s.row_power(0, 1))
		s.submit_action(1, 0, 0, 0, -1)
	ok.call(C.C_SEED, grown == [3, 3, 14], "grew %s" % str(grown))

	# Old Bear: 1 per card kept, at most 6, however the pass comes about.
	s = _board([[C.C_BEAR, 0, 5]], [], [C.C_BARREL, C.C_BARREL, C.C_BELL])
	_check(s.pass_gain(0) == 3, "Old Bear: 3 cards, %d promised" % s.pass_gain(0))
	s.submit_action(0, 2, 0, 1, -1)
	ok.call(C.C_BEAR, s.seat_power(0) == 8, "Last Bell should let it rest, has %d" % s.seat_power(0))
	s = _board([[C.C_BEAR, 0, 5]], [], [])
	s._draw_cards(s.seats[0], 8, [])
	s.submit_action(0, -1, 0, -1, -1)
	ok.call(C.C_BEAR, s.seat_power(0) == 5 + mini(FrontSim.REST_MAX, s.seats[0].hand_insts.size()), "wrong rest")

	# Echo Grove: the arrival again, but not the deployment; a rival's spy on my side works for me.
	s = _board([[C.C_HEAVY_GUNNER, 0, 6]], [[squire, 0, 5], [squire, 0, 5]], [C.C_ECHO, C.C_BARREL])
	s.submit_action(0, 0, 0, 0, -1)
	ok.call(C.C_ECHO, _powers(s, 0, 0) == [9] and _powers(s, 1, 0) == [3, 3], "Royal Guard should strike again")
	s = _board([[C.C_RECON_DRONE, 1, 5]], [], [C.C_ECHO, C.C_BARREL])
	s.submit_action(0, 0, 0, 0, -1)
	ok.call(C.C_ECHO, s.seats[0].hand_insts.size() == 3 and s.seat_power(0) == 8 and s.seat_power(1) == 0, "the spy should draw for me")
	s = _board([[squire, 0, 9], [C.C_HEAVY_GUNNER, 0, 2], [guard, 0, 12]], [], [C.C_ECHO])
	ok.call(C.C_ECHO, int(s.play_options(0, C.C_ECHO, 1)[0].uid) == _uid(s, 0, 0, 0) and int(s.play_options(0, C.C_ECHO, 1)[2].uid) == _uid(s, 0, 0, 2), "allies with an arrival come first")

	# Grove Colossus: three weakest, their Power and 2 each; nothing lost but the bodies.
	s = _board([[squire, 0, 1], [squire, 0, 4], [squire, 0, 2], [squire, 0, 9], [squire, 1, 1]], [], [C.C_COLOSSUS, C.C_BARREL])
	s.submit_action(0, 0, 0, 1, -1)
	ok.call(C.C_COLOSSUS, _powers(s, 0, 0) == [9, 5 + 7 + 6] and _powers(s, 0, 1) == [1], "merged to %s" % str(_powers(s, 0, 0)))
	ok.call(C.C_COLOSSUS, s.check_invariants() == "", s.check_invariants())

	# Last Bell: I am out, they get one card, and even a War Drummer does not add another.
	s = _board([[squire, 0, 20]], [], [C.C_BELL, C.C_BARREL], [C.C_DRUMMER, guard, guard])
	s.submit_action(0, 0, 0, 1, -1)
	ok.call(C.C_BELL, s.seats[0].passed and s.turn_seat == 1 and not s.round_over, "the rival should move once more")
	s.submit_action(1, 0, 0, 0, -1)
	ok.call(C.C_BELL, s.round_over and s.seats[1].hand_insts.size() == 2 and s.seats[0].crowns == 1, "the round should be over")
	s.start_round()
	ok.call(C.C_BELL, s.seats[1].plays_left == -1, "the next round is free again")

	# Oath Sentinel: every aimed card goes to it, row effects do not.
	s = _board([[squire, 0, 5]], [[squire, 0, 9], [C.C_SENTINEL, 0, 5]], [C.C_TELEPORTER, C.C_BREACHER, C.C_TRIAL, C.C_KEEPER, C.C_SPOTTER, C.C_FRAG])
	for id: int in [C.C_TELEPORTER, C.C_BREACHER, C.C_TRIAL, C.C_KEEPER, C.C_SPOTTER]:
		var opts := s.play_options(0, id, 1)
		ok.call(C.C_SENTINEL, opts.size() == 1 and int(opts[0].uid) == _uid(s, 1, 0, 1), "%s can aim past it" % C.get_card(id).name)
	s.try_play(0, 0, 0, 1, _uid(s, 1, 0, 0))
	ok.call(C.C_SENTINEL, _powers(s, 1, 0) == [9, 5] and not (s.seats[1].rows[0][1] as FrontSim.Unit).shield, "should take the hit aimed at another")
	s.try_play(0, 4, 0, 1, -1)
	ok.call(C.C_SENTINEL, _powers(s, 1, 0) == [5, 1], "Fireball should hit both")

	# Star Blessing: the Power of that moment, up to 12, for one more round.
	for power: int in [6, 11]:
		s = _board([[squire, 0, power]], [], [C.C_BLESSING, C.C_BARREL], [guard])
		s.submit_action(0, 0, 0, 0, -1)
		(s.seats[0].rows[0][0] as FrontSim.Unit).power = 2
		s.submit_action(1, -1, 0, -1, -1)
		s.submit_action(0, -1, 0, -1, -1)
		s.start_round()
		ok.call(C.C_BLESSING, s.seat_power(0) == mini(12, power + 4), "%d came back as %d" % [power, s.seat_power(0)])
		(s.seats[0].rows[0][0] as FrontSim.Unit).power = 1
		s.submit_action(s.turn_seat, -1, 0, -1, -1)
		s.submit_action(s.turn_seat, -1, 0, -1, -1)
		s.start_round()
		ok.call(C.C_BLESSING, s.seat_power(0) == 0, "should stay only once")

	# Fate Keeper: 3 at most, through a Shield, and never to my loss.
	for c: Array in [[6, 6, 3], [12, 6, 9], [2, 3, 2]]:
		for up: int in [0, C.UP]:
			s = _board([], [[guard, 0, c[0]]], [C.C_KEEPER + up, C.C_BARREL])
			s.submit_action(0, 0, 1, 1, -1)
			ok.call(C.C_KEEPER, _powers(s, 0, 1) == [c[1] + (2 if up else 0)] and _powers(s, 1, 0) == [c[2]] and (s.seats[1].rows[0][0] as FrontSim.Unit).shield, "%s gave %s, %s" % [c, _powers(s, 0, 1), _powers(s, 1, 0)])

	# A Rune Ward still stops the spells that aim at the enemy, and all 16 were looked at.
	for id: int in [C.C_TRIAL, C.C_RIPTIDE]:
		s = _board([[squire, 0, 3]], [[C.C_JAMMER, 1, 6]], [id, C.C_BARREL])
		(s.seats[1].rows[1][0] as FrontSim.Unit).ward = true
		res = s.submit_action(0, 0, 1, 1, -1)
		ok.call(id, _has(res, FrontSim.Ev.CANCEL) and _powers(s, 1, 1) == [6], "a Rune Ward should cancel it")
	_check(tested.size() == 16, "Only %d specials tested" % tested.size())
	for f in range(4):
		for id: int in C.specials(f):
			_check(int(C.get_card(id).faction) == f and C.is_special(id) and C.is_special(id + C.UP), "Special %d is in the wrong place" % id)
			for up: int in [id, id + C.UP]:
				var d := C.get_card(up)
				_check(str(d.desc).length() <= 58, "%s: too much text for the card" % d.name)
			for kw: String in C.get_card(id).keywords:
				_check(C.KEYWORD_HELP.has(kw), "%s is not explained" % kw)

## Where specials come from: no starting deck, one of the own faction in every offer, never
## one that is already owned.
func _test_special_supply() -> void:
	for f in range(4):
		_check(not FrontCards.build_deck(f).any(FrontCards.is_special), "A starting deck holds a special")
	for k in range(200):
		var sim := FrontSim.new()
		sim.setup(2, [k % 4, (k + 1) % 4], 9100 + k)
		sim.start_round()
		var got := [{}, {}]
		for turn in range(5):
			for i in range(2):
				sim.seats[i].round_powers.append(10 + (i + k + turn) % 3)
			sim.make_offers()
			for i in range(2):
				var sp := sim.seats[i].offer.filter(FrontCards.is_special)
				_check(sp.size() == (1 if turn < 4 else 0), "Offer %d has %d specials" % [turn, sp.size()])
				for id: int in sp:
					_check(int(FrontCards.get_card(id).faction) == sim.seats[i].faction and not got[i].has(id), "Wrong special %d" % id)
					got[i][id] = true
				sim.pick_draft(i, sim.seats[i].offer.find(sp[0]) if not sp.is_empty() else 0)
		_check(sim.check_invariants() == "", sim.check_invariants())

## Chance picks who leads round 1; after that the last round's winner does.
func _test_lead() -> void:
	var led := [0, 0]
	for k in range(400):
		var sim := FrontSim.new()
		sim.setup(2, [k % 4, (k + 1) % 4], 40000 + k)
		sim.start_round()
		led[sim.turn_seat] += 1
		for i in range(2):
			sim.seats[i].round_powers.append(10 + (k + i) % 2)
		sim.start_round()
		_check(sim.turn_seat == (k + 1) % 2, "The round's winner should lead")
	_check(absi(led[0] - led[1]) < 80, "Round 1 is led %d to %d" % led)

## A Conquest's state: rewards, copies, saving, and refusing a broken save.
func _test_run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for d: Dictionary in FrontRun.RIVALS:
		_check((d.deck as Array).size() == 16 and (d.deck as Array).all(func(id: int) -> bool: return not FrontCards.get_card(id).is_empty()), "%s's deck is broken" % d.name)
	for k in range(40):
		var run := FrontRun.start(k % 4)
		while not run.over:
			var was := run.at
			run.report(true, rng)
			_check(run.at == was + 1, "A win should move on")
			if run.over:
				break
			_check(run.reward.size() == 4 or run.reward.size() == 3, "Rewards: %s" % str(run.reward))
			var sp := run.reward.filter(func(i: int) -> bool: return FrontCards.is_special(i) and i < FrontCards.UP)
			_check(sp.size() == (1 if FrontCards.specials(run.faction).any(func(i: int) -> bool: return not run.has(i)) else 0) and sp.all(func(i: int) -> bool: return not run.has(i) and run.copies(i) == 1), "Specials in the reward: %s" % str(run.reward))
			var pick := rng.randi_range(0, run.reward.size() - 1)
			var id := run.reward[pick]
			var n := run.copies(id)
			var size := run.deck.size()
			run.take(pick)
			if id >= FrontCards.UP:
				_check(run.deck.size() == size and run.deck.count(id) >= n and not run.deck.has(FrontCards.base(id)), "Upgrade %d not applied" % id)
			else:
				_check(run.deck.size() == size + n, "New card %d not added" % id)
			var cfg := ConfigFile.new()
			cfg.set_value("conquest", "run", run.to_dict())
			var back := ConfigFile.new()
			_check(back.parse(cfg.encode_to_text()) == OK, "Save does not parse")
			var again := FrontRun.from_dict(back.get_value("conquest", "run"))
			_check(again != null and str(again.to_dict()) == str(run.to_dict()), "Save changed the run")
		_check(run.is_won() and run.at == 6, "Six wins finish a Conquest")
	var lost := FrontRun.start(0)
	lost.report(false, rng)
	_check(not lost.over and lost.lives == 1 and lost.at == 0, "One loss is survivable")
	lost.report(false, rng)
	_check(lost.over and not lost.is_won(), "Two losses are not")
	_check(FrontRun.from_dict({"faction": 1, "deck": [1, 2, 9999], "at": 1, "lives": 2}) == null and FrontRun.from_dict({}) == null, "A broken save must be refused")

## What a player is shown before a play must be what then happens, and a what-if must not
## touch the real table.
func _test_forecast_matches_play() -> void:
	var checked := 0
	for m in range(40):
		var sim := FrontSim.new()
		sim.setup(2, [m % 4, (m / 4 + 1) % 4], 900 + m)
		var bots := [FrontBot.new(2, m + 1), FrontBot.new(1, m + 2)]
		sim.start_round()
		while not sim.round_over:
			var c := sim.turn_seat
			var act: Dictionary = bots[c].choose_action(sim, c)
			if int(act.card_idx) >= 0:
				var seen := FrontSim.from_public(sim.public_state(), c, sim.seats[c].hand, sim.seats[c].discard)
				var real := sim.clone()
				var hash_before := sim.state_hash()
				seen.try_play(c, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
				real.try_play(c, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
				_check(sim.state_hash() == hash_before, "A what-if changed the real table")
				_check(seen.seat_power(0) == real.seat_power(0) and seen.seat_power(1) == real.seat_power(1),
					"Forecast differs from the play for card %d" % sim.seats[c].hand[int(act.card_idx)])
				checked += 1
			sim.submit_action(c, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
	print("[check:forecast] %d plays forecast exactly" % checked)

## Skill Check #2: Shuffle uniformity (4-card deck shuffled 24,000 times -> chi2 < 41.6 at 23 df).
func _test_shuffle_uniformity() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var counts := {}
	for _i in range(24000):
		var a := [0, 1, 2, 3]
		FrontSim.shuffle_array(a, rng)
		var key := "%d%d%d%d" % [a[0], a[1], a[2], a[3]]
		counts[key] = int(counts.get(key, 0)) + 1
	_check(counts.size() == 24, "Expected 24 permutations, got %d" % counts.size())
	var chi2 := 0.0
	for k in counts.keys():
		var diff := float(int(counts[k])) - 1000.0
		chi2 += (diff * diff) / 1000.0
	print("[check:shuffle] 24000 shuffles, 24 perms, chi2=%.2f (threshold < 41.6)" % chi2)
	_check(chi2 < 41.6, "Shuffle chi-square %.2f >= 41.6 (biased!)" % chi2)

## Skill Check #3: Same seed + same inputs replay to the exact same final state hash.
func _test_replay_determinism() -> void:
	var actions: Array = []
	var sim_a := FrontSim.new()
	sim_a.setup(4, [0, 1, 2, 3], 7777)
	var bots: Array[FrontBot] = []
	for i in range(4):
		bots.append(FrontBot.new(1, 500 + i))
		sim_a.apply_mulligan(i, 0)
	var picks: Array = []
	while not sim_a.match_over:
		picks.append(_draft(sim_a, bots))
		sim_a.start_round()
		while not sim_a.round_over:
			for i in range(4):
				if not sim_a.round_over and not sim_a.seats[i].done and sim_a.turns[i] == i:
					var act := bots[i].choose_action(sim_a, i)
					actions.append([i, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid)])
					sim_a.submit_action(i, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
	var hash_a := sim_a.state_hash()

	# Replay exact same inputs into a fresh sim with the same seed.
	var sim_b := FrontSim.new()
	sim_b.setup(4, [0, 1, 2, 3], 7777)
	for i in range(4):
		sim_b.apply_mulligan(i, 0)
	var ai := 0
	while not sim_b.match_over and ai < actions.size():
		var took: Array = picks.pop_front()
		if not took.is_empty():
			sim_b.make_offers()
			for i in range(4):
				sim_b.pick_draft(i, int(took[i]))
		sim_b.start_round()
		while not sim_b.round_over and ai < actions.size():
			var m: Array = actions[ai]
			ai += 1
			sim_b.submit_action(int(m[0]), int(m[1]), int(m[2]), int(m[3]), int(m[4]))
	var hash_b := sim_b.state_hash()
	print("[check:replay] %d actions replayed; hash_a=%d hash_b=%d match=%s" % [actions.size(), hash_a, hash_b, str(hash_a == hash_b)])
	_check(hash_a == hash_b and ai == actions.size(), "Replay hash mismatch (%d != %d)" % [hash_a, hash_b])

## Skill Check #4: Trigger loop (A draws when B drawn, B draws when A drawn) stops at MAX_QUEUE_DEPTH with a log line.
func _test_trigger_loop_cap() -> void:
	var sim := FrontSim.new()
	sim.setup(2, [FrontCards.Faction.OPTICS, FrontCards.Faction.ORDNANCE], 123)
	sim.apply_mulligan(0, 0)
	sim.apply_mulligan(1, 0)
	sim.start_round()
	sim.seats[0].energy = 6
	sim.force_hand_for_test(0, [FrontCards.C_RECON_DRONE])
	# Hook: whenever ANY card is drawn, push another DRAW op onto the queue -> infinite loop!
	sim.on_draw_hooks.append(func(seat_idx: int, _cid: int, _s: FrontSim, queue: Array) -> void:
		queue.append({
			"op": {"op": FrontCards.Op.DRAW, "count": 1},
			"ctx": {"seat": seat_idx, "inst": null, "def": {}, "row": 0, "t_seat": 1, "t_uid": -1, "deployed_unit": null},
		}))
	sim.submit_action(0, 0, 1, 1, -1)
	print("[check:depth_cap] hits=%d log='%s'" % [sim.depth_cap_hits, sim.last_depth_log])
	_check(sim.depth_cap_hits >= 1 and sim.last_depth_log != "", "Trigger loop did not halt at depth cap!")
	_check(sim.check_invariants() == "", "Invariant failed after depth cap: %s" % sim.check_invariants())

## Skill Check #1: 10,000 random legal turns with zone/iid invariant asserted after EVERY action.
func _test_10k_turns_invariants() -> void:
	var turns := 0
	var matches := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var tables := [2, 4, 6, 8]
	while turns < 10000:
		var n: int = tables[matches % tables.size()]
		matches += 1
		var sim := FrontSim.new()
		var factions: Array = []
		var bots: Array[FrontBot] = []
		for i in range(n):
			factions.append((matches + i) % 4)
			bots.append(FrontBot.new(rng.randi_range(0, 2), matches * 31 + i))
		sim.setup(n, factions, matches * 97 + n)
		for i in range(n):
			sim.apply_mulligan(i, bots[i].pick_mulligan(sim.seats[i].hand))
		var inv := sim.check_invariants()
		if inv != "":
			_check(false, "Post-mulligan invariant failed (match %d): %s" % [matches, inv])
			return
		var guard := 0
		while not sim.match_over and guard < 200:
			guard += 1
			_draft(sim, bots)
			sim.start_round()
			var step_g := 0
			while not sim.round_over and step_g < 100:
				step_g += 1
				for i in range(n):
					if sim.round_over or sim.seats[i].done or sim.turns[i] != i:
						continue
					var act := bots[i].choose_action(sim, i)
					var res := sim.submit_action(i, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
					if not bool(res.ok):
						_check(false, "Illegal move in match %d" % matches)
						return
					turns += 1
					inv = sim.check_invariants()
					if inv != "":
						_check(false, "Zone invariant failed at turn %d: %s" % [turns, inv])
						return
	print("[check:10k_turns] %d turns across %d matches (2p-8p): 0 zone invariant failures" % [turns, matches])

## Skill Check #5: 4-Faction balance & Easy/Normal/Hard skill separation audit.
## Every card, its upgrade and every pair within a faction, on a test board without a game.
func _test_nothing_grows_forever() -> void:
	for f in range(4):
		var ids: Array = range(f * 10, f * 10 + 9) + C.specials(f)
		var tails := {}
		for id: int in ids:
			for v: int in ([id, id + C.UP] if C.can_upgrade(id) else [id]):
				tails[v] = Rate.tail([v])
				_check(tails[v] < 0.1 or id in ENDLESS, "%s never stops: %+.1f every turn" % [C.get_card(v).name, tails[v]])
		for a: int in ids:
			for b: int in ids:
				var t := Rate.tail([a, b])
				_check(t < maxf(0.0, tails[a]) + maxf(0.0, tails[b]) + 0.1, "%s and %s never stop together: %+.1f every turn" % [C.get_card(a).name, C.get_card(b).name, t])

## Between Hard bots and between Normal ones: Stars once looked even among the first and won
## 60% among the second, as Leaves won 41%.
func _test_balance() -> void:
	for level: int in [2, 1]:
		_balance_at(level)

func _balance_at(level: int) -> void:
	# Every faction against every other, 100 matches per ordered pair = 1200 1v1 duels.
	var wins := [0, 0, 0, 0]
	var games := [0, 0, 0, 0]
	var seed_n := 1000
	for fa in range(4):
		for fb in range(4):
			if fa == fb:
				continue
			for _k in range(100):
				seed_n += 1
				var sim := FrontSim.new()
				sim.setup(2, [fa, fb], seed_n)
				var b0 := FrontBot.new(level, seed_n * 3)
				var b1 := FrontBot.new(level, seed_n * 3 + 1)
				sim.apply_mulligan(0, b0.pick_mulligan(sim.seats[0].hand))
				sim.apply_mulligan(1, b1.pick_mulligan(sim.seats[1].hand))
				while not sim.match_over:
					_draft(sim, [b0, b1])
					sim.start_round()
					while not sim.round_over:
						var cur := sim.turn_seat
						var act := (b0 if cur == 0 else b1).choose_action(sim, cur)
						sim.submit_action(cur, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
				var st := sim.standings()
				games[fa] += 1
				games[fb] += 1
				wins[fa if st[0] == 0 else fb] += 1
	var bots: String = ["Easy", "Normal", "Hard"][level]
	var line := "[check:balance] 1200 %s-vs-%s 1v1 Duels:" % [bots, bots]
	for f in range(4):
		var wr := 100.0 * float(wins[f]) / float(maxi(1, games[f]))
		line += "  %s=%.1f%%" % [FrontCards.FACTION_NAMES[f], wr]
		# 600 matches each: wide enough for luck. tools/frontline_balance.py measures closely.
		_check(wr >= 40.0 and wr <= 60.0, "%s wins %.1f%% of its matches between %s bots" % [FrontCards.FACTION_NAMES[f], wr, bots])
	print(line)

func _test_ladder() -> void:
	var seed_n := 1600
	# 2. Bot skill ladder: Hard vs Normal, Normal vs Easy (480 matches each, mirrored decks).
	for pair in [[2, 1, "Hard vs Normal"], [1, 0, "Normal vs Easy"], [2, 0, "Hard vs Easy"]]:
		var hi_w := 0
		var total_m := 480
		for m in range(total_m):
			seed_n += 1
			var fa := m % 4
			var flip := (m % 2) == 1
			var sim := FrontSim.new()
			sim.setup(2, [fa, fa], seed_n)
			var b0 := FrontBot.new(pair[1] if flip else pair[0], seed_n * 5)
			var b1 := FrontBot.new(pair[0] if flip else pair[1], seed_n * 5 + 1)
			sim.apply_mulligan(0, b0.pick_mulligan(sim.seats[0].hand))
			sim.apply_mulligan(1, b1.pick_mulligan(sim.seats[1].hand))
			while not sim.match_over:
				_draft(sim, [b0, b1])
				sim.start_round()
				while not sim.round_over:
					var cur := sim.turn_seat
					var act := (b0 if cur == 0 else b1).choose_action(sim, cur)
					sim.submit_action(cur, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
			var winner := sim.standings()[0]
			if (not flip and winner == 0) or (flip and winner == 1):
				hi_w += 1
		var pct := 100.0 * float(hi_w) / float(total_m)
		print("[check:ladder] %s: %.1f%% (%d/%d)" % [pair[2], pct, hi_w, total_m])
		_check(pct >= 52.0, "Expected %s >= 52%%, got %.1f%%" % [pair[2], pct])
