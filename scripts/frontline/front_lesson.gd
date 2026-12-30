class_name FrontLesson
extends RefCounted
## The tutorial: one duel against a trainer, alone at the real table. Round 1 is dealt and
## played by a script and the player is led through it, one card at a time; from round 2 on
## they play freely against an easy rival. The rules are the usual ones (FrontSim); this only
## deals the cards, speaks for the rival and says what to do next. FrontCoach shows it.

const C := preload("res://scripts/frontline/front_cards.gd")

const RIVAL := "Fern"
const FACTIONS := [C.Faction.ORDNANCE, C.Faction.VANGUARD]
## Round 1: a unit that only adds Power, then one that needs a target.
const FIRST := C.C_SHOTGUNNER
const SECOND := C.C_DEMOLITIONIST
const PASS := -1
const NOTHING := -2
const HAND: Array[int] = [C.C_BREACHER, FIRST, C.C_BARREL, C.C_FRAG, SECOND, C.C_FLAK_TURRET, C.C_OVERCHARGE, C.C_ROCKET_TROOPER]
## The rival plays the first two in round 1, then passes. Fewer cards than usual, so that a
## beginner who saves theirs wins.
const RIVAL_HAND: Array[int] = [C.C_SMG_RUNNER, C.C_JUMP_SQUAD, C.C_FIELD_MEDIC, C.C_BURST_TROOPER, C.C_SMG_RUNNER, C.C_SUPPLY_CRATE]
## Easy to understand, and all of them good on their own.
const DRAFT: Array[int] = [C.C_JUGGERNAUT, C.C_LASER_SNIPER, C.C_FIELD_MEDIC]

## Follows the script in round 1, then plays like an Easy bot.
class Trainer extends FrontBot:
	func choose_action(sim: FrontSim, seat_idx: int) -> Dictionary:
		if sim.round_no > 1:
			return super(sim, seat_idx)
		var played := RIVAL_HAND.size() - sim.seats[seat_idx].hand_insts.size()
		if played >= 2:
			return _pass()
		var idx := sim.seats[seat_idx].hand.find(RIVAL_HAND[played])
		return _act(idx, sim.play_options(seat_idx, RIVAL_HAND[played], sim.foes[seat_idx])[0])

var read := 0    # how many of the pages that only explain were read

func make_bot(p_seed := 0) -> FrontBot:
	return Trainer.new(0, p_seed)

## Puts both decks and both opening hands on a fresh table: the player in seat 0.
func deal(sim: FrontSim, p_seed: int) -> void:
	read = 0
	sim.setup(2, FACTIONS, p_seed)
	sim.force_hand_for_test(0, HAND)
	sim.force_hand_for_test(1, RIVAL_HAND)

## The trainer opens round 1, so that there is something to beat.
func open_round(sim: FrontSim) -> void:
	if sim.round_no == 1:
		sim.turn_seat = 1

func offer(sim: FrontSim) -> void:
	sim.seats[0].offer.assign(DRAFT)

## What to say while it is the player's turn: {title, text, show, want}, or {} when they are on
## their own. `show` is what glows (score, lead, card, hand, pass); `want` the only move allowed:
## a card id, PASS, or NOTHING for a page that is only read.
func page(round_no: int, units: int) -> Dictionary:
	if round_no == 1:
		if units == 0:
			if read < 1:
				return {"title": "Welcome to Frontline", "show": "score", "want": NOTHING,
					"text": "These two numbers are the armies' Power. When both sides have passed, the higher one takes the round. Two rounds win."}
			return {"title": "Play your first card", "show": "card", "want": FIRST,
				"text": "The number in a card's corner is the Power it adds. Click the Sun Knight: it adds 6."}
		if units == 1:
			if read < 2:
				return {"title": "You take turns", "show": "lead", "want": NOTHING,
					"text": "You each play one card a turn, or pass. %s has answered, and here you see who is ahead." % RIVAL}
			return {"title": "Now strike", "show": "card", "want": SECOND,
				"text": "Many cards also do something as they land. Click the Pyromancer, then choose the enemy it should hit for 3."}
		return {"title": "Know when to stop", "show": "pass", "want": PASS,
			"text": "%s has passed, and you are ahead. Another card would be wasted: pass now, and win the round." % RIVAL}
	if round_no == 2 and read < 3:
		return {"title": "One hand for all rounds", "show": "hand", "want": NOTHING,
			"text": "The table is cleared, but your hand stays, and each round brings only 2 more cards. Win this round on your own, and the match is yours!"}
	if round_no == 3 and read < 4:
		return {"title": "The last round", "show": "hand", "want": NOTHING,
			"text": "One round each, so this one decides. There is nothing left to save cards for: play all you need."}
	return {}

## A page that is only read was read.
func turn_page() -> void:
	read += 1
