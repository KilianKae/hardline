class_name FrontCampaign
extends RefCounted
## The campaign's world: three acts, each a branching map of stops with a Warlord at its end.
## Pure data and one generator. A map follows from (seed, act), so host, clients and saves
## only need those two numbers and the ids of the stops taken (FrontWar.trail).

enum Stop { FIGHT, ELITE, BOSS, CAMP, FORGE, SHRINE, MERCHANT, EVENT }

const ACTS := [
	{"name": "The Border Marches", "text": "Four banners, one crown. The Hollow King took it, and his Warlords hold the roads."},
	{"name": "The Broken Crownlands", "text": "The King's own provinces. Those who serve him here chose to."},
	{"name": "The Hollow Throne", "text": "Nothing grows here. The crown knows you are coming."},
]
const STOPS := [
	{"name": "Skirmish", "icon": "blades", "text": "A captain and a small host."},
	{"name": "Lieutenant", "icon": "skull", "text": "A hard fight with a power of its own. Win a relic."},
	{"name": "Warlord", "icon": "crown", "text": "The act ends here."},
	{"name": "Campfire", "icon": "campfire", "text": "Rest, train, or send a card home."},
	{"name": "Forge", "icon": "anvil", "text": "Every hero upgrades a card."},
	{"name": "Shrine", "icon": "spell", "text": "Choose a relic together."},
	{"name": "Merchant", "icon": "coin", "text": "Spend your gold."},
	{"name": "Unknown", "icon": "unknown", "text": "Nobody came back to tell."},
]

## What may stand on each layer. A layer deals its list before anything repeats. Every way
## through an act has at least a fight on layers 0 and 4, and the Warlord on the last.
const LAYERS := [
	[Stop.FIGHT],
	[Stop.EVENT, Stop.MERCHANT, Stop.FIGHT, Stop.EVENT],
	[Stop.ELITE, Stop.FIGHT, Stop.EVENT],
	[Stop.FORGE, Stop.SHRINE, Stop.MERCHANT, Stop.EVENT],
	[Stop.FIGHT, Stop.ELITE, Stop.FIGHT],
	[Stop.CAMP, Stop.CAMP, Stop.MERCHANT],
	[Stop.BOSS],
]
const WIDTHS := [[2, 3], [3, 4], [3, 3], [3, 4], [2, 3], [2, 3], [1, 1]]

## Warlords (indices into FrontRun.RIVALS) an act may end with. Nobody is met twice.
const BOSSES := [[0, 1, 2], [2, 3, 4], [5]]

static var _cache := {}

## [{id, layer, slot, of, kind, foe, event, next: [ids], jitter: Vector2 -1..1}], ordered by id.
## `slot` of `of` stops on that layer. `foe` indexes FrontRun.RIVALS for a BOSS, CAPTAINS for
## a FIGHT and LIEUTENANTS for an ELITE, else -1. `event` indexes EVENTS, else -1.
static func act_map(p_seed: int, act: int) -> Array:
	var key := "%d/%d" % [p_seed, act]
	if not _cache.has(key):
		if _cache.size() > 32:
			_cache.clear()
		_cache[key] = _make(p_seed, act)
	return _cache[key]

static func boss_of(p_seed: int, act: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([p_seed, "bosses"])
	var met: Array = []
	for a in range(act + 1):
		var pool: Array = (BOSSES[a] as Array).filter(func(b: int) -> bool: return not met.has(b))
		met.append(pool[rng.randi_range(0, pool.size() - 1)])
	return met[act]

static func _make(p_seed: int, act: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([p_seed, act, "map"])
	# Dealt apart from the map, so new foes never move the roads of a war that is saved.
	var foes := {Stop.FIGHT: _deck(CAPTAINS, Stop.FIGHT, p_seed, act), Stop.ELITE: _deck(LIEUTENANTS, Stop.ELITE, p_seed, act)}
	# Events are dealt over the whole campaign, so no act repeats another's.
	var tales: Array = range(EVENTS.size())
	var tale_rng := RandomNumberGenerator.new()
	tale_rng.seed = hash([p_seed, "events"])
	FrontSim.shuffle_array(tales, tale_rng)
	var tale := act * ceili(EVENTS.size() / 3.0)
	var used := {Stop.FIGHT: 0, Stop.ELITE: 0}
	var out: Array = []
	var before: Array = []
	for layer in range(LAYERS.size()):
		var n := rng.randi_range(WIDTHS[layer][0], WIDTHS[layer][1])
		var kinds: Array = []
		while kinds.size() < n:
			var more: Array = (LAYERS[layer] as Array).duplicate()
			FrontSim.shuffle_array(more, rng)
			kinds.append_array(more)
		var here: Array = []
		for slot in range(n):
			var kind: int = kinds[slot]
			var foe := -1
			var event := -1
			if kind == Stop.BOSS:
				foe = boss_of(p_seed, act)
			elif foes.has(kind):
				var pile: Array = foes[kind]
				foe = pile[int(used[kind]) % pile.size()]
				used[kind] += 1
			elif kind == Stop.EVENT and not tales.is_empty():
				event = tales[tale % tales.size()]
				tale += 1
			here.append(out.size())
			out.append({"id": out.size(), "layer": layer, "slot": slot, "of": n, "kind": kind, "foe": foe, "event": event, "next": [],
				"jitter": Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))})
		# Roads never cross: walk along both layers at once, always forward on one of them.
		if not before.is_empty():
			var i := 0
			var j := 0
			while true:
				(out[before[i]].next as Array).append(here[j])
				if i == before.size() - 1 and j == here.size() - 1:
					break
				var a := float(i + 1) / before.size()
				var b := float(j + 1) / here.size()
				if i == before.size() - 1:
					j += 1
				elif j == here.size() - 1:
					i += 1
				elif is_equal_approx(a, b) and rng.randf() < 0.45:
					i += 1
					j += 1
				elif a < b or is_equal_approx(a, b) and rng.randf() < 0.5:
					i += 1
				else:
					j += 1
		before = here
	return out

## The foes that may stand in this act, shuffled, those of earlier acts last.
static func _deck(list: Array, kind: int, p_seed: int, act: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([p_seed, act, kind, "foes"])
	var ids: Array = range(list.size()).filter(func(i: int) -> bool: return act in (list[i].acts as Array))
	FrontSim.shuffle_array(ids, rng)
	var met := {}
	for a in range(act):
		for s: Dictionary in act_map(p_seed, a):
			if int(s.kind) == kind:
				met[int(s.foe)] = true
	return ids.filter(func(i: int) -> bool: return not met.has(i)) + ids.filter(func(i: int) -> bool: return met.has(i))

## Who waits at a stop, in the shape of FrontRun.RIVALS: name, title, faction, face, line, deck, ...
static func foe_info(kind: int, foe: int) -> Dictionary:
	match kind:
		Stop.FIGHT: return CAPTAINS[foe]
		Stop.ELITE: return LIEUTENANTS[foe]
		Stop.BOSS: return FrontRun.RIVALS[foe]
	return {}

static func is_battle(kind: int) -> bool:
	return kind in [Stop.FIGHT, Stop.ELITE, Stop.BOSS]

const C := preload("res://scripts/frontline/front_cards.gd")

const P := FrontWarband.Power

## Shaped like FrontRun.RIVALS, plus `acts` they may stand in. `cards` is the starting hand per
## card they play in a turn (FrontWar.FOE_CARDS without it), `edge` extra Power on every unit.
## Saves name them by map seed: a new one changes who waits on the maps of wars under way, no more.
const CAPTAINS := [
	# Suns
	{"name": "Corporal Finch", "title": "of the Toll", "faction": 0, "face": FrontCards.FACE + 8, "skill": 1, "acts": [0], "cards": 7.6,
		"line": "Counts coins better than she counts swords.",
		"deck": [0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8]},
	{"name": "Rook", "title": "the Deserter", "faction": 0, "face": FrontCards.FACE + 9, "skill": 1, "acts": [0], "cards": 6.0, "opening": [C.C_SHOTGUNNER],
		"line": "A knight stands before you play, and there is little behind him. Outlast him.",
		"deck": [0, 0, 0, 0, 2, 2, 2, 2, 3, 3, 1, 1, 6, 6, 43, 8]},
	{"name": "Drum-Major Oake", "title": "the Unpaid", "faction": 0, "face": C.C_DRUMMER, "skill": 1, "acts": [0, 1], "cards": 7.5,
		"line": "Every drum is a second card. He runs dry before you do.",
		"deck": [40, 40, 40, 40, 0, 0, 1, 1, 2, 2, 2, 3, 3, 6, 6, 8]},
	{"name": "Hob Cinderhand", "title": "the Tower-Builder", "faction": 0, "face": FrontCards.FACE + 10, "skill": 2, "acts": [1, 2], "cards": 7.5,
		"line": "Four towers and a slow fire. Long rounds are his.",
		"deck": [4, 4, 4, 4, 5, 5, 3, 3, 0, 0, 2, 2, 6, 6, 7, 1]},
	{"name": "Mother Ash", "title": "of the Pyre", "faction": 0, "face": C.C_PRIEST, "skill": 2, "acts": [1, 2], "cards": 5.4,
		"line": "She burns her own to reach you. The imps thank her for it.",
		"deck": [42, 42, 42, 1, 1, 1, 1, 41, 41, 0, 0, 2, 2, 6, 6, 7]},
	# Tides
	{"name": "Lady Quill", "title": "the Listener", "faction": 1, "face": C.C_THIEF, "skill": 1, "acts": [0, 1], "cards": 7.4,
		"line": "Takes a card and leaves you another. Play your best one early.",
		"deck": [46, 46, 46, 46, 10, 10, 11, 11, 12, 12, 12, 13, 13, 16, 16, 17]},
	{"name": "Netter Crabbe", "title": "of the Flats", "faction": 1, "face": C.C_FISHER, "skill": 1, "acts": [0, 1], "cards": 8.0,
		"line": "The next unit into his net is worth nothing. Send a small one.",
		"deck": [47, 47, 47, 47, 11, 11, 12, 12, 15, 15, 13, 13, 16, 16, 10, 18]},
	{"name": "Pale Wick", "title": "of the Thaw", "faction": 1, "face": FrontCards.FACE + 11, "skill": 2, "acts": [1, 2], "cards": 8.0,
		"line": "Freezes one row and washes the other into it. Keep both short.",
		"deck": [14, 14, 14, 44, 44, 44, 11, 11, 12, 12, 12, 15, 15, 13, 16, 17]},
	{"name": "The Twins of Low Mere", "title": "", "faction": 1, "face": C.C_MIRROR, "skill": 2, "acts": [1, 2], "cards": 7.7,
		"line": "They become your proudest unit. Do not make one too early.",
		"deck": [45, 45, 45, 45, 11, 11, 12, 12, 13, 13, 13, 15, 15, 16, 10, 18]},
	# Leaves
	{"name": "Widow Hazel", "title": "of the Orchard", "faction": 2, "face": C.C_SEED, "skill": 1, "acts": [0, 1], "cards": 8.0, "pass_behind": 99,
		"line": "What she plants takes three turns. End the round in two.",
		"deck": [48, 48, 48, 48, 20, 20, 21, 21, 22, 22, 23, 23, 24, 24, 26, 27]},
	{"name": "Uncle Thistle", "title": "the Sleeper", "faction": 2, "face": C.C_BEAR, "skill": 2, "acts": [0, 1], "cards": 6.6, "pass_lead": 4,
		"line": "Passes early with a full hand, and his bears grow on it.",
		"deck": [49, 49, 49, 49, 20, 20, 21, 21, 22, 22, 23, 23, 24, 24, 26, 28]},
	{"name": "Brannoc", "title": "the Twice-Called", "faction": 2, "face": FrontCards.FACE + 12, "skill": 2, "acts": [1, 2], "cards": 7.6,
		"line": "Whatever arrives with him arrives again.",
		"deck": [50, 50, 50, 26, 26, 26, 21, 21, 22, 22, 20, 20, 20, 24, 24, 28]},
	{"name": "The Moss Giant", "title": "", "faction": 2, "face": C.C_COLOSSUS, "skill": 2, "acts": [2], "cards": 7.3,
		"line": "Eats his own scouts and becomes one thing. Save your hardest hit.",
		"deck": [51, 51, 51, 21, 21, 21, 21, 20, 20, 20, 27, 26, 26, 22, 22, 28]},
	# Stars
	{"name": "Warden Pell", "title": "of the Gate", "faction": 3, "face": C.C_SENTINEL, "skill": 1, "acts": [0, 1], "cards": 8.0,
		"line": "You may only aim at his sentinels. Fire on a whole row does not ask.",
		"deck": [53, 53, 53, 53, 30, 30, 32, 32, 35, 35, 31, 31, 36, 34, 34, 38]},
	{"name": "Brother Toll", "title": "the Bellringer", "faction": 3, "face": FrontCards.FACE + 13, "skill": 2, "acts": [1, 2], "cards": 8.0, "pass_lead": 8,
		"line": "When his bell rings you have one card left. Never fall far behind.",
		"deck": [52, 52, 52, 35, 35, 35, 30, 30, 32, 32, 53, 34, 34, 33, 37, 38]},
	{"name": "Dame Orrin", "title": "of the Long Watch", "faction": 3, "face": FrontCards.FACE + 14, "skill": 2, "acts": [1, 2], "cards": 8.0, "pass_behind": 9,
		"line": "Gives up a round easily. What she left standing wins the next.",
		"deck": [31, 31, 31, 31, 54, 54, 54, 32, 32, 30, 30, 35, 35, 34, 37, 38]},
	{"name": "Judge Sallow", "title": "the Even", "faction": 3, "face": C.C_KEEPER, "skill": 2, "acts": [1, 2],
		"line": "Cuts down whatever stands tallest. Keep your line level.",
		"deck": [55, 55, 55, 33, 33, 33, 30, 30, 32, 32, 35, 35, 35, 53, 37, 38]},
	{"name": "Sergeant Vane", "title": "of the Empty Hall", "faction": 3, "face": FrontCards.FACE + 15, "skill": 2, "acts": [2], "cards": 5.5,
		"line": "Few soldiers, and every one a veteran.",
		"deck": [130, 130, 135, 135, 135, 102, 102, 106, 106, 120, 120, 124, 124, 112, 112, 137]},
]
## As CAPTAINS, plus `power` and `last` (FrontWarband.Power).
const LIEUTENANTS := [
	{"name": "Grey Maud", "title": "the Reeve", "faction": 3, "face": C.C_RIOT_GUARD, "skill": 2, "acts": [0, 1], "cards": 8.8, "power": P.WALL, "last": P.LEVY,
		"line": "Nobody passes her wall for free. Two small hits beat one big one.",
		"deck": [30, 30, 30, 30, 36, 36, 32, 32, 32, 35, 35, 31, 31, 34, 33, 38]},
	{"name": "Old Tam Furrow", "title": "the Muster", "faction": 2, "face": C.C_JUMP_SQUAD, "skill": 2, "acts": [0, 1], "cards": 8.0, "power": P.LEVY, "last": P.LEVY,
		"line": "Calls the fields to arms, and the fields come. Strike whole rows.",
		"deck": [21, 21, 21, 21, 20, 20, 20, 20, 26, 26, 22, 22, 23, 23, 25, 27]},
	{"name": "Captain Merrow", "title": "of the Drowned Bell", "faction": 1, "face": C.C_HOLO_DECOY, "skill": 2, "acts": [0, 1], "power": P.CROWS, "last": P.VINES,
		"line": "Hides behind ice and lets the birds work. Do not lean on one tall unit.",
		"deck": [15, 15, 15, 15, 11, 11, 11, 12, 12, 13, 13, 16, 16, 10, 10, 17]},
	{"name": "Sir Aldous Crane", "title": "the Pyre-Knight", "faction": 0, "face": FrontCards.FACE + 7, "skill": 2, "acts": [0, 1], "cards": 6.5, "power": P.TALONS, "last": P.CINDER,
		"line": "Builds one champion and duels with it. Cut it down before it grows.",
		"deck": [43, 43, 43, 2, 2, 2, 2, 0, 0, 0, 3, 3, 6, 6, 8, 8]},
	{"name": "The Weaver", "title": "of Strangling Wood", "faction": 2, "face": FrontCards.FACE + 6, "skill": 2, "acts": [1, 2], "cards": 8.2, "power": P.VINES, "last": P.ROOTS,
		"line": "Her wood grows while yours is choked. Break the vines in time.",
		"deck": [48, 48, 24, 24, 24, 24, 22, 22, 20, 20, 21, 21, 26, 26, 28, 28]},
	{"name": "Magister Noll", "title": "of Ash Hall", "faction": 0, "face": C.C_DEMOLITIONIST, "skill": 2, "acts": [1, 2], "cards": 5.8, "power": P.COMETS, "last": P.CINDER,
		"line": "More fire than soldiers. Spread out and make him waste it.",
		"deck": [6, 6, 6, 6, 3, 3, 3, 5, 5, 4, 4, 4, 0, 0, 7, 7]},
	{"name": "Abbess Corvane", "title": "the Quiet", "faction": 3, "face": FrontCards.FACE + 5, "skill": 2, "acts": [1, 2], "cards": 7.2, "power": P.VERDICT, "last": P.WALL,
		"line": "Small armies die of her verdict. Bring few, and bring them tall.",
		"deck": [53, 53, 32, 32, 32, 35, 35, 35, 52, 52, 30, 30, 34, 34, 37, 38]},
	{"name": "The Tide-Reader", "title": "", "faction": 1, "face": C.C_SPOTTER, "skill": 2, "acts": [1, 2], "power": P.TALONS, "last": P.CROWS,
		"line": "Knows your hand better than you do. What she cannot take, she copies.",
		"deck": [46, 46, 46, 45, 45, 45, 10, 10, 12, 12, 12, 11, 11, 13, 13, 18]},
	{"name": "Ivo", "title": "the Last Standard", "faction": 3, "face": C.C_BLESSING, "skill": 2, "acts": [2], "cards": 7.8, "power": P.BANNER, "last": P.BANNER, "opening": [C.C_RIOT_GUARD],
		"line": "Everyone near his banner stands a little taller. Leave nobody near it.",
		"deck": [30, 30, 30, 30, 35, 35, 35, 54, 54, 31, 31, 32, 32, 21, 21, 37]},
	{"name": "The King's Falconer", "title": "", "faction": 1, "face": C.C_GHOST_OP, "skill": 2, "acts": [2], "cards": 8.4, "power": P.CROWS, "last": P.TALONS,
		"line": "Frost on the ground and wings above it. Shields hold against both.",
		"deck": [14, 14, 14, 12, 12, 12, 12, 13, 13, 47, 47, 10, 10, 16, 17, 18]},
]
## {title, text, card (picture: a FrontCards id), options: [{label, text (what it does, exactly), do: {effect: amount}}]}
## 2 or 3 options; the last one is always possible. The effects are FrontWar._befall's.
## A text about the whole warband, told to a hero alone.
static func lone(text: String) -> String:
	for a: Array in [["and takes a", "and take a"], ["Every hero loses", "You lose"], ["Every hero gains", "You gain"], ["Every hero bets", "You bet"], ["Every hero starts", "You start"],
			["Every hero may", "You may"], ["Every hero upgrades", "Upgrade"], ["every hero upgrades", "upgrade"], ["and upgrades", "and upgrade"], ["draws every hero", "draws you"],
			["pays each hero", "pays you"], ["every deck", "your deck"], ["all win", "win"]]:
		text = text.replace(a[0], a[1])
	return text

const EVENTS := [
	{"title": "The Toll Bridge", "text": "A rope bridge, and a man who says it is his.", "card": FrontCards.FACE + 23, "options": [
		{"label": "Pay him", "text": "Every hero loses 15 gold. Start the next battle with 2 more cards.", "do": {"gold": -15, "supplies": 1}},
		{"label": "Push past", "text": "Every hero gains 35 gold. The next foe's units get +1 Power.", "do": {"gold": 35, "warpath": 1}},
	]},
	{"title": "Six in a Ditch", "text": "Deserters. They have not eaten, and they still have their swords.", "card": FrontCards.FACE + 22, "options": [
		{"label": "Feed them", "text": "Every hero loses 10 gold. A Sun Knight joins every deck.", "do": {"gold": -10, "card": C.C_SHOTGUNNER}},
		{"label": "Hear them out", "text": "The next battle begins with your Warcry ready.", "do": {"morale": 1}},
		{"label": "Take their pay", "text": "Every hero gains 30 gold.", "do": {"gold": 30}},
	]},
	{"title": "The Reliquary", "text": "A locked chest in a burned chapel. Somebody scratched a warning on the lid.", "card": C.C_AEGIS_CORE, "options": [
		{"label": "Open it", "text": "Even odds: gain a random relic, or lose a life.", "do": {"odds": [
			{"relic": 1, "tell": "The lock gives."}, {"life": -1, "tell": "The warning was honest."}]}},
		{"label": "Sell it closed", "text": "Every hero gains 35 gold.", "do": {"gold": 35}},
	]},
	{"title": "The Surgeon", "text": "She has one clean knife and a long line.", "card": C.C_FIELD_MEDIC, "options": [
		{"label": "Join the line", "text": "Every hero loses 25 gold. You win back a life.", "do": {"gold": -25, "life": 1}},
		{"label": "Hold the lamp", "text": "Every hero may remove a card.", "do": {"drops": 1}},
	]},
	{"title": "The Card Sharp", "text": "He deals from a deck with five suits.", "card": C.C_MIRROR, "options": [
		{"label": "Play a hand", "text": "Every hero bets 20 gold. Even odds: all win 90 back, or nothing.", "do": {"gold": -20, "odds": [
			{"gold": 90, "tell": "He counts it out twice. You win."}, {"tell": "He keeps the fifth suit, and your gold."}]}},
		{"label": "Buy the trick", "text": "Every hero loses 15 gold. A Mirror Shade joins every deck.", "do": {"gold": -15, "card": C.C_MIRROR}},
		{"label": "Search his sleeves", "text": "Every hero gains 25 gold.", "do": {"gold": 25}},
	]},
	{"title": "A Fire in the Cellar", "text": "The smith is gone. Her forge is still hot.", "card": FrontCards.FACE + 16, "options": [
		{"label": "Work all night", "text": "Every hero upgrades a card. The next foe's units get +1 Power.", "do": {"forge": 1, "warpath": 1}},
		{"label": "Carry off the iron", "text": "Every hero gains 35 gold.", "do": {"gold": 35}},
	]},
	{"title": "The Grave", "text": "The stone is old. The name on it is yours.", "card": C.C_REPAIR_BAY, "options": [
		{"label": "Dig", "text": "Every hero loses 15 gold. Gain a random relic. The next foe's units get +1 Power.", "do": {"gold": -15, "relic": 1, "warpath": 1}},
		{"label": "Laugh, all of you", "text": "The next battle begins with your Warcry ready.", "do": {"morale": 1}},
	]},
	{"title": "The Ferryman", "text": "He takes soldiers, not coins. He will not say where to.", "card": C.C_RIPTIDE, "options": [
		{"label": "Insist on coins", "text": "Every hero loses 15 gold and takes a reward from his box.", "do": {"gold": -15, "reward": 1}},
		{"label": "Send one with him", "text": "Every hero may remove a card.", "do": {"drops": 1}},
	]},
	{"title": "One Candle", "text": "The shrine has no roof left. Somebody keeps a candle burning.", "card": C.C_BLESSING, "options": [
		{"label": "Leave a relic", "text": "Lose a random relic. Then choose one of 3.", "do": {"lose_relic": 1, "shrine": 3}},
		{"label": "Leave gold", "text": "Every hero loses 35 gold. Choose one of 2 relics.", "do": {"gold": -35, "shrine": 2}},
		{"label": "Empty the bowl", "text": "Every hero gains 30 gold.", "do": {"gold": 30}},
	]},
	{"title": "The Hungry Village", "text": "They ask for nothing. They look at the wagon.", "card": FrontCards.FACE + 17, "options": [
		{"label": "Unload it", "text": "Every hero loses 20 gold. You win back a life.", "do": {"gold": -20, "life": 1}},
		{"label": "Hire the strong ones", "text": "Every hero loses 10 gold. A Pack Alpha joins every deck.", "do": {"gold": -10, "card": C.C_SQUAD_CAPTAIN}},
		{"label": "March through", "text": "Start the next battle with 2 more cards. Its foe's units get +1 Power.", "do": {"supplies": 1, "warpath": 1}},
	]},
	{"title": "The Still Lake", "text": "The water shows the army behind you. It is larger than yours.", "card": C.C_LASER_SNIPER, "options": [
		{"label": "Throw a coin", "text": "Every hero loses 10 gold. The next battle begins with your Warcry ready.", "do": {"gold": -10, "morale": 1}},
		{"label": "Drink", "text": "Every copy of a random card in every deck is upgraded. The next foe's units get +1 Power.", "do": {"upgrade": 1, "warpath": 1}},
	]},
	{"title": "The Prisoner", "text": "He says he was the King's cook. His hands say otherwise.", "card": C.C_GHOST_OP, "options": [
		{"label": "Let him cook", "text": "Even odds: start the next battle with 2 more cards, or its foe's units get +1 Power.", "do": {"odds": [
			{"supplies": 1, "tell": "The soup is good."}, {"warpath": 1, "tell": "He is gone by morning, with your plans."}]}},
		{"label": "Ransom him", "text": "Every hero gains 30 gold.", "do": {"gold": 30}},
	]},
	{"title": "The Drill Yard", "text": "An old sergeant, an empty yard, and far too much rope.", "card": FrontCards.FACE + 18, "options": [
		{"label": "Do it her way", "text": "Lose a life. Gain a random relic, and every hero upgrades a card.", "do": {"life": -1, "relic": 1, "forge": 1}},
		{"label": "Pay for a lesson", "text": "Every hero loses 20 gold and upgrades a card.", "do": {"gold": -20, "forge": 1}},
		{"label": "Leave her a recruit", "text": "Every hero may remove a card.", "do": {"drops": 1}},
	]},
	{"title": "The Auction", "text": "The King's old things, sold by the King's old servants.", "card": FrontCards.FACE + 19, "options": [
		{"label": "Bid", "text": "Every hero loses 55 gold. Gain a random relic.", "do": {"gold": -55, "relic": 1}},
		{"label": "Put one up", "text": "Lose a random relic. Every hero gains 75 gold.", "do": {"lose_relic": 1, "gold": 75}},
		{"label": "Carry crates", "text": "Every hero gains 30 gold.", "do": {"gold": 30}},
	]},
	{"title": "Fog on the Moor", "text": "Your scouts come back. There is one too many.", "card": C.C_THIEF, "options": [
		{"label": "Say nothing", "text": "A Thought Thief joins every deck.", "do": {"card": C.C_THIEF}},
		{"label": "Send two away", "text": "Every hero loses 10 gold and may remove 2 cards.", "do": {"gold": -10, "drops": 2}},
		{"label": "Follow its tracks", "text": "Every hero gains 40 gold. The next foe's units get +1 Power.", "do": {"gold": 40, "warpath": 1}},
	]},
	{"title": "The Burning Library", "text": "There is time for one armful.", "card": C.C_NAPALM, "options": [
		{"label": "The war books", "text": "A Fireball+ joins every deck.", "do": {"card": C.C_FRAG + C.UP}},
		{"label": "The ledgers", "text": "Every hero gains 35 gold.", "do": {"gold": 35}},
		{"label": "The librarian", "text": "The next battle begins with your Warcry ready.", "do": {"morale": 1}},
	]},
	{"title": "The King's Letter", "text": "He offers terms. The wax is still warm.", "card": FrontCards.FACE + 20, "options": [
		{"label": "Accept a little", "text": "Lose a life. Every hero gains 100 gold.", "do": {"life": -1, "gold": 100}},
		{"label": "Answer in kind", "text": "Every hero takes a reward. The next foe's units get +1 Power.", "do": {"reward": 1, "warpath": 1}},
		{"label": "Burn it", "text": "The next battle begins with your Warcry ready.", "do": {"morale": 1}},
	]},
	{"title": "The Quiet Inn", "text": "Clean beds, warm bread, no other guests.", "card": FrontCards.FACE + 21, "options": [
		{"label": "Sleep", "text": "Even odds: win back a life, or lose a random relic.", "do": {"odds": [
			{"life": 1, "tell": "You sleep until noon."}, {"lose_relic": 1, "tell": "The beds were clean. So are your pockets."}]}},
		{"label": "Take the bread", "text": "Start the next battle with 2 more cards.", "do": {"supplies": 1}},
	]},
]
