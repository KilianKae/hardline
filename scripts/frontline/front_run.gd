class_name FrontRun
extends RefCounted
## One Conquest: six duels in a row against named rivals, with a deck that grows after each
## win and two lives. Losing costs a life and the same rival waits again. Pure state; saved
## with Frontline's settings (FrontConfig.run), so a run can be left and resumed.

const LIVES := 2
const MIN_DECK := 12     # no deck may shrink below this
const NEW_CARDS := 2     # choices after a win: this many new cards, one of them a special of my faction,
const UPGRADES := 2      # and this many upgrades

const C := preload("res://scripts/frontline/front_cards.gd")

## skill: FrontBot's; pass_lead: the lead that is enough for them; pass_behind: how far
## behind they give a round up; hand: cards they start with (8 is normal); opening: units
## they start every round with. Tuned so a Hard bot in my seat wins about 94, 83, 70, 65, 63
## and 54 percent of the six, and one run in three (tools/frontline_balance.py --conquest).
const RIVALS := [
	{"name": "Tamsin", "title": "the Squire", "faction": 0, "face": C.C_BREACHER, "skill": 0, "hand": 6,
		"line": "Plays whatever she draws first. Pass once you are safely ahead.",
		"deck": [0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8]},
	{"name": "Old Bramble", "title": "the Ent-Keeper", "faction": 2, "face": C.C_BURST_TROOPER, "skill": 1, "hand": 7,
		"line": "His Briar Ents grow for three turns. Strike them early.",
		"deck": [24, 24, 24, 24, 20, 20, 21, 21, 22, 22, 23, 23, 26, 26, 27, 28]},
	{"name": "Sister Vale", "title": "of the Ravens", "faction": 1, "face": C.C_RECON_DRONE, "skill": 1, "hand": 7,
		"line": "Her spies give you Power and her more cards. Make her spend them.",
		"deck": [10, 10, 10, 10, 11, 11, 12, 12, 12, 13, 13, 15, 16, 16, 17, 18]},
	{"name": "Captain Orsolo", "title": "the Wall", "faction": 3, "face": C.C_HEAVY_GUNNER, "skill": 2, "hand": 8, "pass_lead": 7,
		"line": "Shields first, and he passes on a small lead to save his cards.",
		"deck": [30, 30, 30, 31, 31, 32, 32, 35, 35, 35, 35, 36, 34, 33, 37, 38]},
	{"name": "The Cinder Queen", "title": "", "faction": 0, "face": C.C_ROCKET_TROOPER, "skill": 2, "hand": 7, "pass_behind": 99,
		"line": "Burns everything and never gives up a round. Let her overspend.",
		"deck": [2, 2, 3, 1, 1, 4, 4, 4, 6, 6, 6, 6, 0, 0, 7, 8]},
	{"name": "The Hollow King", "title": "", "faction": 3, "face": FrontCards.FACE + 0, "skill": 2, "hand": 6, "opening": [C.C_RIOT_GUARD],
		"line": "The best of all four decks, and a Shieldbearer guards him at the start of every round.",
		"deck": [37, 38, 7, 28, 18, 17, 27, 35, 35, 35, 4, 4, 34, 6, 12, 34]},
]

var faction := 0
var deck: Array[int] = []
var at := 0                    # the rival to beat next
var lives := LIVES
var reward: Array[int] = []    # won, but not chosen yet
var won: Array[int] = []       # what was taken so far
var over := false

static func start(p_faction: int) -> FrontRun:
	var r := FrontRun.new()
	r.faction = clampi(p_faction, 0, 3)
	r.deck = FrontCards.build_deck(r.faction)
	return r

func rival() -> Dictionary:
	return RIVALS[mini(at, RIVALS.size() - 1)]

func is_won() -> bool:
	return at >= RIVALS.size()

static func full_name(r: Dictionary) -> String:
	return ("%s %s" % [r.name, r.title]).strip_edges()

func make_bot(p_seed := 0) -> FrontBot:
	var r := rival()
	var b := FrontBot.new(int(r.skill), p_seed)
	b.pass_lead = int(r.get("pass_lead", FrontBot.PASS_LEAD))
	b.pass_behind = int(r.get("pass_behind", FrontBot.PASS_BEHIND))
	return b

## Puts both decks and the rival's opening on a fresh table: me in seat 0.
func deal(sim: FrontSim, p_seed: int) -> void:
	var r := rival()
	sim.setup(2, [faction, int(r.faction)], p_seed, [deck, r.deck])
	sim.seats[1].opening.assign(r.get("opening", []))
	while sim.seats[1].hand_insts.size() > int(r.get("hand", FrontSim.START_HAND)):
		sim.seats[1].deck_insts.insert(0, sim.seats[1].hand_insts.pop_back())

## A duel is decided.
func report(victory: bool, rng: RandomNumberGenerator) -> void:
	if over:
		return
	if not victory:
		lives -= 1
		over = lives <= 0
		return
	at += 1
	over = is_won()
	if not over:
		_make_reward(rng)

## `veterans`: cards that are new to the deck come upgraded.
func _make_reward(rng: RandomNumberGenerator, veterans := false) -> void:
	reward.clear()
	var fresh := FrontCards.all_ids().filter(func(id: int) -> bool: return not id in FrontSim.DRAFT_NEVER and not FrontCards.is_special(id))
	FrontSim.shuffle_array(fresh, rng)
	var special := FrontCards.specials(faction).filter(func(id: int) -> bool: return not has(id))
	FrontSim.shuffle_array(special, rng)
	var cards := (special.slice(0, 1) + fresh).map(func(id: int) -> int: return id + FrontCards.UP if veterans and not has(id) and FrontCards.can_upgrade(id) else id)
	reward.append_array(cards.slice(0, NEW_CARDS))
	var mine: Array[int] = []
	for id in deck:
		if id < FrontCards.UP and FrontCards.can_upgrade(id) and not mine.has(id):
			mine.append(id)
	FrontSim.shuffle_array(mine, rng)
	for id: int in mine.slice(0, UPGRADES):
		reward.append(id + FrontCards.UP)
	# Late in a war little is left to upgrade: more veterans offer to join instead.
	if veterans:
		reward.append_array(cards.slice(NEW_CARDS, NEW_CARDS + UPGRADES - mini(UPGRADES, mine.size())))

## True if the deck holds this card, upgraded or not.
func has(id: int) -> bool:
	return deck.has(id) or deck.has(id + FrontCards.UP)

## True if this would change cards of the deck, false if it joins them.
func is_upgrade(id: int) -> bool:
	return id >= FrontCards.UP and deck.has(FrontCards.base(id))

## How many cards a reward touches: an upgrade every copy, a new card two (Aces and specials one).
func copies(id: int) -> int:
	if is_upgrade(id):
		return deck.count(FrontCards.base(id))
	id = FrontCards.base(id)
	return 1 if bool(FrontCards.get_card(id).ace) or FrontCards.is_special(id) else 2

func badge(id: int) -> String:
	var n := copies(id)
	if is_upgrade(id):
		return "Upgrade" if n == 1 else "Upgrade all %d" % n
	if FrontCards.is_special(FrontCards.base(id)):
		return "Special card"
	return "New card" if n == 1 else "%d new cards" % n

func take(idx: int) -> void:
	if idx < 0 or idx >= reward.size():
		return
	gain(reward[idx])
	reward.clear()

## Leaves the reward: a card less to draw. False if there was none.
func skip() -> bool:
	var had := not reward.is_empty()
	reward.clear()
	return had

## An upgrade changes every copy, a new card joins the deck (`copies` of it).
func gain(id: int) -> void:
	if is_upgrade(id):
		for i in range(deck.size()):
			if deck[i] == FrontCards.base(id):
				deck[i] = id
	else:
		# More of a card that is already upgraded comes upgraded.
		var up := id < FrontCards.UP and deck.has(id + FrontCards.UP)
		for _i in range(copies(id)):
			deck.append(id + FrontCards.UP if up else id)
	won.append(id)

func to_dict() -> Dictionary:
	return {"faction": faction, "deck": deck.duplicate(), "at": at, "lives": lives, "reward": reward.duplicate(), "won": won.duplicate(), "over": over}

static func is_deck_card(id: Variant) -> bool:
	return typeof(id) == TYPE_INT and id != FrontCards.C_TROOPER_TOKEN and not FrontCards.get_card(id).is_empty()

## Null if it is not a run that can be played.
static func from_dict(d: Dictionary) -> FrontRun:
	var r := FrontRun.new()
	for key: String in ["faction", "at", "lives", "over"]:
		if d.has(key) and typeof(d[key]) != typeof(r.get(key)):
			return null
		r.set(key, d.get(key, 0 if key == "lives" else r.get(key)))
	r.faction = clampi(r.faction, 0, 3)
	for key: String in ["deck", "reward", "won"]:
		if not d.get(key, []) is Array:
			return null
		for id: Variant in d.get(key, []):
			if not is_deck_card(id):
				return null
			(r.get(key) as Array).append(int(id))
	if r.deck.size() < MIN_DECK or r.at < 0 or r.at > RIVALS.size() or r.lives > LIVES:
		return null
	return r
