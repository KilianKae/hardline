class_name FrontWar
extends RefCounted
## The campaign: one to four heroes march through three acts (FrontCampaign), sharing lives
## and relics, each with a deck and a purse of their own. Pure state on the host, saved with
## Frontline's settings (FrontConfig.war) after every step, so a war can be left and picked up
## again, even with more or fewer friends.
##
## The loop: `todo(who)` says what the war waits for, and one call answers it:
##   SPOILS  take(hero, i) or skip(hero), until no hero in `who` holds a reward
##   SHRINE  take_relic(relic)            REST   rest({hero: Camp}, rng)
##   EVENT   choose_event(i, who, rng)    MARKET buy(hero, item, rng) ..., then finish_stop()
##   BATTLE  deal(), record(), report(), and make_rewards() after a win
##   ROAD    travel(id, who, rng)         OVER   won or lost
## drop_card() may be called at any time between battles while the hero has `drops`.

## What the war waits for.
enum Step { SPOILS, SHRINE, REST, MARKET, EVENT, BATTLE, ROAD, OVER }
enum Camp { REST, TRAIN, PART }

const Stop := FrontCampaign.Stop
const MAX_HEROES := 4
const GRADES := ["Story", "Normal", "Heroic"]
const GRADE_LIVES := [3, 2, 2]
const GRADE_EDGE := [-1, 0, 1]

const CAMPS := [
	{"name": "Rest", "icon": "campfire", "text": "A lost life returns if at least half of the warband rests."},
	{"name": "Train", "icon": "anvil", "text": "Upgrade a card. Choose one of three."},
	{"name": "Part ways", "icon": "boot", "text": "Remove a card from your deck."},
]

# --- Gold: one good thing at each merchant, not two. ---
const START_GOLD := 40
const SKIP_GOLD := 15
## By FrontCampaign.Stop: what every hero earns for a FIGHT, an ELITE, a BOSS. A lieutenant
## leaves a relic and little gold, so the gentler roads can buy what the hard ones win.
const PAY := [40, 10, 40]
const PRICE_CARD := 40
const PRICE_RARE := 50       # an Ace or a special card
const PRICE_UPGRADE := 45
const PRICE_DROP := 30
const PRICE_RELIC := 75
const PRICE_LIFE := 60
const OATH_PAY := 15         # for each hero, with the Warcry
const OATH_GOLD := 20        # Relic.STONE, on top
const MAX_GOLD := 9999
const MIN_DECK := FrontRun.MIN_DECK
const MAX_DECK := 200        # of a save that can be believed
const MAX_WON := 60          # likewise, battles

## How each rival fights a warband, in the order of FrontRun.RIVALS. `last` is the power of
## its last stand, once it has lost a round. `edge` is extra Power
## for each of its units, `cards` its starting hand per card it plays in a turn.
## `skill` replaces the one of a rival who would be too kind for a Warlord.
## Captains and lieutenants may have `edge` and `cards` of their own (FrontCampaign).
const WARLORDS := [
	{"power": FrontWarband.Power.LEVY, "last": FrontWarband.Power.BANNER, "edge": 0, "cards": 8.3, "skill": 1},
	{"power": FrontWarband.Power.ROOTS, "last": FrontWarband.Power.VINES, "edge": 0, "cards": 7.2},
	{"power": FrontWarband.Power.CROWS, "last": FrontWarband.Power.TALONS, "edge": 0, "cards": 6.0},
	{"power": FrontWarband.Power.WALL, "last": FrontWarband.Power.VERDICT, "edge": 0, "cards": 8.6},
	{"power": FrontWarband.Power.CINDER, "last": FrontWarband.Power.COMETS, "edge": 0, "cards": 7.0},
	{"power": FrontWarband.Power.CROWN, "last": FrontWarband.Power.CROWN, "edge": 0, "cards": 7.0},
]
const FOE_CARDS := 7.0
## By kind of battle (FIGHT, ELITE, BOSS), then by act: how full the foe's hand is, how much of
## its deck is upgraded as the heroes' cards are, and Power on each of its units. The last one
## shows on every card and makes small units pointless: at most 2 in all on Normal.
const ACT_HAND := [[1.05, 1.15, 1.25], [1.16, 1.3, 1.48], [1.3, 1.18, 1.63]]
const ACT_VETERANS := [[0.0, 0.34, 0.67], [0.0, 0.5, 0.75], [0.0, 0.5, 0.55]]
const ACT_EDGE := [[0, 1, 1], [0, 1, 1], [0, 1, 0]]
## What each further hero adds, for 1 to 4: the foe's cards a turn, Power on each of its
## units, the damage that breaks its power, and how full its starting hand is.
const PLAYS := [1, 2, 2, 3]
const EDGE := [0, 0, 1, 1]
const NEED := [9, 13, 22, 27]
## NEED is for a warband that hits as hard as all four factions do on average. Herds and shield
## walls deal far less damage than fire, and must be able to break a power too.
const REACH := [1.35, 1.35, 0.6, 0.7]
const HAND := [0.88, 0.95, 1.08, 0.95]
## By kind of battle: a big warband breaks a lieutenant's power more easily, and suffers more from a Warlord's.
const KIND_HAND := [[1.0, 1.0, 1.0, 1.0], [1.0, 0.98, 1.04, 1.1], [1.0, 0.96, 0.98, 1.02]]

## By act: friends make an easy start easier still, and the last battle harder.
const SIZE_HAND := [[0.97, 1.0, 1.17, 1.19], [1.0, 1.0, 1.15, 1.09], [1.02, 0.95, 0.98, 0.88]]

## Bot heroes by faction: names that go with the face they get (FrontWarHud.FACES).
const ALLY_NAMES := [["Isolde", "Rhea", "Maren"], ["Corvin", "Halvard", "Osric"], ["Wren", "Linnet", "Hazel"], ["Bram", "Alden", "Cedric"]]

## {name, bot, run: FrontRun, deeds: what they did in the whole war, gold, drops: cards they
## may still remove, stall: {} or {items: [{kind, id, price, sold}]}}.
## A hero's FrontRun holds only faction, deck and rewards here.
var heroes: Array[Dictionary] = []
var grade := 1
var seed := 0
var act := 0
var here := -1                  # the stop the warband stands on, -1 before the act's first
var trail: Array[int] = []      # stops taken this act, `here` last
var cleared := false            # nothing more happens at `here`
var tale := -1                  # the event to decide now
var at := 0                     # battles won
var lives := 2
var relics: Array[int] = []
var warpath := false            # the next foe is stronger
var supplies := false           # the next battle starts with more cards
var begun := false
var over := false
var roads: Array[int] = []      # stops to vote on now
var shrine: Array[int] = []     # relics to vote on now
var battles := 0
var oath := 0                   # FrontWarband.Oath of the battle ahead
var morale := false             # the Warcry starts ready: the last oath was kept
var oaths := 0                  # kept so far
var company := 0                # heroes here now, 0: all of them. Not saved, the server knows.

static func create(p_grade := 1, p_seed := 0) -> FrontWar:
	var w := FrontWar.new()
	w.set_grade(p_grade)
	w.seed = p_seed if p_seed != 0 else randi_range(1, 0x7fffffff)
	w.oath = posmod(w.seed, FrontWarband.OATHS.size())
	w.open_roads()
	return w

func set_grade(g: int) -> void:
	grade = clampi(g, 0, 2)
	lives = GRADE_LIVES[grade]

func max_lives() -> int:
	return GRADE_LIVES[grade]

func is_last_act() -> bool:
	return act >= FrontCampaign.ACTS.size() - 1

func is_won() -> bool:
	return is_last_act() and cleared and int(stop().get("kind", -1)) == Stop.BOSS

# --- The road ----------------------------------------------------------------------------------

## The map's entry for where the warband stands, {} before the first stop.
func stop() -> Dictionary:
	return {} if here < 0 else FrontCampaign.act_map(seed, act)[here]

func todo(who: Array) -> Step:
	if over:
		return Step.OVER
	if who.any(func(i: int) -> bool: return not (heroes[i].run as FrontRun).reward.is_empty()):
		return Step.SPOILS
	if not shrine.is_empty():
		return Step.SHRINE
	if here < 0 or cleared:
		return Step.ROAD
	match int(stop().kind):
		Stop.CAMP: return Step.REST
		Stop.MERCHANT: return Step.MARKET
		Stop.EVENT: return Step.EVENT
	return Step.BATTLE

func open_roads() -> void:
	roads.clear()
	if here >= 0:
		roads.assign(stop().next)
		return
	for s: Dictionary in FrontCampaign.act_map(seed, act):
		if int(s.layer) == 0:
			roads.append(int(s.id))

## Goes to one of `roads` and prepares it for the heroes in `who`. A FORGE and a SHRINE are
## `cleared` at once: what is left of them are the rewards and the relics to choose.
func travel(id: int, who: Array, rng: RandomNumberGenerator) -> void:
	if not roads.has(id):
		return
	here = id
	trail.append(id)
	cleared = false
	roads.clear()
	match int(stop().kind):
		Stop.FORGE:
			make_rewards(who, rng, true)
			finish_stop()
		Stop.SHRINE:
			_open_shrine(3, rng)
			finish_stop()
		Stop.MERCHANT:
			for h in heroes:
				h.stall = {}
			for i: int in who:
				_open_stall(i, rng)
		Stop.EVENT:
			tale = int(stop().event)
		Stop.FIGHT, Stop.ELITE, Stop.BOSS:
			_swear(rng)

func finish_stop() -> void:
	cleared = true
	tale = -1
	for h in heroes:
		h.stall = {}
	open_roads()

## A Warlord fell and another act follows.
func next_act() -> void:
	act += 1
	here = -1
	trail.clear()
	cleared = false
	lives = mini(lives + 1, max_lives())
	open_roads()

## A lost battle teaches something: these heroes each upgrade a card, and swear anew. The same
## foe then meets a warband that has changed.
func learn(who: Array, rng: RandomNumberGenerator) -> void:
	if over or cleared:
		return
	make_rewards(who, rng, true)
	_swear(rng)

## The same battle is dealt the same cards again: leaving it is no way to better ones.
func deal_seed() -> int:
	return absi(hash([seed, act, here, battles])) + 1

## An oath for the battle at `here`, another than the last. Nobody can break a power that is not
## there, and after the last battle nothing is left to swear for.
func _swear(rng: RandomNumberGenerator) -> void:
	if is_last_act() and int(stop().kind) == Stop.BOSS:
		oath = -1
		return
	var pool: Array = range(FrontWarband.OATHS.size()).filter(func(o: int) -> bool:
		return o != oath and (o != FrontWarband.Oath.BREAK or int(foe(1).power) >= 0))
	oath = pool[rng.randi_range(0, pool.size() - 1)]

# --- Heroes ------------------------------------------------------------------------------------

## Index of this player's hero, making one if there is none. Someone new to a war that is
## under way gets what the others have already won. `host`: whose save this is; their hero
## stays theirs under any name.
func enlist(hero_name: String, faction: int, bot: bool, taken: Array, rng: RandomNumberGenerator, host := false) -> int:
	var i := _find_hero(hero_name, taken, host)
	if i >= 0:
		# A bot only looks after somebody's hero: the name stays for their return.
		if not bot:
			heroes[i].name = hero_name
			heroes[i].bot = false
		if host:
			for h in heroes:
				h.host = false
			heroes[i].host = true
		_catch_up(i, rng)
		return i
	var r := FrontRun.start(faction)
	for _i in range(at):
		r._make_reward(rng)
		r.take(best_reward(r))
	var gold := START_GOLD
	if not heroes.is_empty():
		gold = heroes.reduce(func(sum: int, h: Dictionary) -> int: return sum + int(h.gold), 0) / heroes.size()
	heroes.append({"name": hero_name, "bot": bot, "host": host, "run": r, "deeds": {}, "gold": gold, "drops": 0, "stall": {}})
	_catch_up(heroes.size() - 1, rng)
	return heroes.size() - 1

## The hero of `heroes` this player should lead, -1 to make a new one.
func _find_hero(hero_name: String, taken: Array, host: bool) -> int:
	var free: Array = range(heroes.size()).filter(func(i: int) -> bool: return not taken.has(i))
	if host:
		for i: int in free:
			if bool(heroes[i].host):
				return i
	for i: int in free:
		if str(heroes[i].name) == hero_name:
			return i
	# A war from before heroes were marked, continued under a new name: the only one that is no bot's.
	var people: Array = free.filter(func(i: int) -> bool: return not bool(heroes[i].bot))
	if host and people.size() == 1 and not heroes.any(func(h: Dictionary) -> bool: return bool(h.host)):
		return people[0]
	if heroes.size() < MAX_HEROES or free.is_empty():
		return -1
	# No room for another: one left behind, a bot's before a person's.
	for i: int in free:
		if bool(heroes[i].bot):
			return i
	return free[0]

## Whoever joins at a merchant finds a stall too.
func _catch_up(hero: int, rng: RandomNumberGenerator) -> void:
	if not cleared and int(stop().get("kind", -1)) == Stop.MERCHANT and (heroes[hero].stall as Dictionary).is_empty():
		_open_stall(hero, rng)

func earn(hero: int, amount: int) -> void:
	heroes[hero].gold = clampi(int(heroes[hero].gold) + amount, 0, MAX_GOLD)

## The strongest of a hero's rewards, for bots and for whoever does not choose in time.
static func best_reward(r: FrontRun) -> int:
	var best := 0
	var best_v := -INF
	for i in range(r.reward.size()):
		var v := worth(r, r.reward[i])
		if v > best_v:
			best_v = v
			best = i
	return best

static func worth(r: FrontRun, id: int) -> float:
	if r.is_upgrade(id):
		return 60.0 * r.copies(id)
	return (float(FrontBot.DRAFT_WORTH.get(FrontCards.base(id), 50)) + (6.0 if id >= FrontCards.UP else 0.0)) * r.copies(id)

func make_rewards(who: Array, rng: RandomNumberGenerator, upgrades_only := false) -> void:
	for i: int in who:
		var r: FrontRun = heroes[i].run
		r._make_reward(rng, act > 0)
		if upgrades_only:
			var ups := _upgrades(r)
			FrontSim.shuffle_array(ups, rng)
			if not ups.is_empty():
				r.reward.assign(ups.slice(0, 3))

static func _upgrades(r: FrontRun) -> Array[int]:
	var ups: Array[int] = []
	for id in r.deck:
		if id < FrontCards.UP and FrontCards.can_upgrade(id) and not ups.has(id + FrontCards.UP):
			ups.append(id + FrontCards.UP)
	return ups

func take(hero: int, i: int) -> void:
	(heroes[hero].run as FrontRun).take(i)

## Leaves the reward for SKIP_GOLD: a small deck is worth something too.
func skip(hero: int) -> bool:
	if not (heroes[hero].run as FrontRun).skip():
		return false
	earn(hero, SKIP_GOLD)
	return true

## Removes a card for good, using up one of the hero's `drops`.
func drop_card(hero: int, deck_index: int) -> bool:
	if hero < 0 or hero >= heroes.size():
		return false
	var r: FrontRun = heroes[hero].run
	if int(heroes[hero].drops) < 1 or deck_index < 0 or deck_index >= r.deck.size() or r.deck.size() <= MIN_DECK:
		return false
	r.deck.remove_at(deck_index)
	heroes[hero].drops -= 1
	return true

# --- Battles -----------------------------------------------------------------------------------

## Who waits at `here`: an entry of FrontRun.RIVALS, FrontCampaign.CAPTAINS or LIEUTENANTS. {} if nobody does.
func rival() -> Dictionary:
	var s := stop()
	return {} if s.is_empty() else FrontCampaign.foe_info(int(s.kind), int(s.foe))

## The foe at `here`, sized for `n` heroes: what FrontWarband.muster takes. {} if nobody is there.
## `who` are these heroes, the first `n` of the war if left out.
func foe(n: int, who: Array = []) -> Dictionary:
	return foe_at(here, n, who)

## The same for any stop of this act, so the map can tell what waits there.
func foe_at(id: int, n: int, who: Array = []) -> Dictionary:
	if id < 0:
		return {}
	var s: Dictionary = FrontCampaign.act_map(seed, act)[id]
	var kind := int(s.kind)
	if not FrontCampaign.is_battle(kind):
		return {}
	var out := size_up(kind, int(s.foe), act, n, grade, warpath)
	if who.is_empty():
		who = range(mini(n, heroes.size()))
	out.need = need_for(out.need, who.map(func(i: int) -> int: return (heroes[i].run as FrontRun).faction))
	return out

## The damage that breaks a power, for a warband of these factions.
static func need_for(need: int, factions: Array) -> int:
	var reach := 0.0
	for f: int in factions:
		reach += REACH[f] / factions.size()
	return need if factions.is_empty() else roundi(need * reach)

static func size_up(kind: int, who: int, p_act: int, n: int, p_grade: int, harder: bool) -> Dictionary:
	var r := FrontCampaign.foe_info(kind, who)
	var w: Dictionary = WARLORDS[who] if kind == Stop.BOSS else r
	var power := int(w.get("power", -1))
	var k := clampi(n, 1, MAX_HEROES) - 1
	var deck: Array = []
	var opening: Array = []
	for _i in range(PLAYS[k]):
		deck.append_array(_veterans(r.deck, ACT_VETERANS[kind][p_act]))
		opening.append_array(r.get("opening", []))
	return {"faction": r.faction, "deck": deck, "hand": clampi(roundi(float(w.get("cards", FOE_CARDS)) * PLAYS[k] * HAND[k] * ACT_HAND[kind][p_act] * KIND_HAND[kind][k] * SIZE_HAND[p_act][k]), 1, deck.size()),
		"plays": PLAYS[k], "edge": int(w.get("edge", 0)) + EDGE[k] + ACT_EDGE[kind][p_act] + GRADE_EDGE[p_grade] + int(harder),
		"power": power, "last": int(w.get("last", power)), "need": NEED[k] if power >= 0 else 0, "opening": opening}

## The deck with this share of its cards upgraded, spread evenly over it and always the same ones.
static func _veterans(deck: Array, share: float) -> Array:
	var out: Array = []
	for i in range(deck.size()):
		var id: int = deck[i]
		var up := floori((i + 1) * share + 0.001) > floori(i * share + 0.001)
		out.append(id + FrontCards.UP if up and id < FrontCards.UP and FrontCards.can_upgrade(id) else id)
	return out

## Sets the table for these heroes (indices into `heroes`).
func deal(sim: FrontWarband, who: Array, p_seed: int) -> void:
	var factions: Array = []
	var decks: Array = []
	for i: int in who:
		factions.append((heroes[i].run as FrontRun).faction)
		decks.append((heroes[i].run as FrontRun).deck)
	sim.muster(factions, decks, foe(who.size(), who), relics, p_seed, 2 if supplies else 0)
	sim.oath = oath
	if morale:
		sim.charge = sim.cry_cost()

## Adds a battle to the chronicle: what each of these heroes did, and whether they kept the oath.
func record(who: Array, sim: FrontWarband) -> void:
	for i in range(who.size()):
		var all: Dictionary = heroes[who[i]].deeds
		for key: String in sim.deeds[i]:
			all[key] = int(all.get(key, 0)) + int(sim.deeds[i][key])
	morale = sim.oath_kept()
	oaths += int(morale)
	if morale:
		for i: int in who:
			earn(i, OATH_PAY + (OATH_GOLD if relics.has(FrontWarband.Relic.STONE) else 0))

func make_bot(p_seed := 0) -> FrontWarBot:
	var r := rival()
	var skill := int(r.skill)
	if int(stop().kind) == Stop.BOSS:
		skill = int(WARLORDS[int(stop().foe)].get("skill", skill))
	var b := FrontWarBot.new(skill, p_seed)
	b.pass_lead = int(r.get("pass_lead", FrontBot.PASS_LEAD))
	b.pass_behind = int(r.get("pass_behind", FrontBot.PASS_BEHIND))
	return b

## The battle at `here` is decided. A win pays every hero and opens the roads; an ELITE also
## leaves two relics to choose from and a BOSS three, with the next act behind them.
## Rewards are the caller's: make_rewards(who, rng) after a win that is not the last.
func report(victory: bool, rng: RandomNumberGenerator) -> void:
	if over or cleared or not FrontCampaign.is_battle(int(stop().get("kind", -1))):
		return
	battles += 1
	# These were for this battle, however it ended.
	warpath = false
	supplies = false
	if not victory:
		if relics.has(FrontWarband.Relic.FEATHER):
			relics.erase(FrontWarband.Relic.FEATHER)
			return
		lives -= 1
		over = lives <= 0
		return
	var kind := int(stop().kind)
	at += 1
	for i in range(heroes.size()):
		earn(i, PAY[kind])
	finish_stop()
	over = is_won()
	if over or kind == Stop.FIGHT:
		return
	_open_shrine(3 if kind == Stop.BOSS else 2, rng)
	if kind == Stop.BOSS and shrine.is_empty():
		next_act()

# --- Relics, camps, merchants, events ------------------------------------------------------------

## Relics still to be found. A hero alone is spared those that only work between friends.
func relics_left() -> Array:
	return range(FrontWarband.RELICS.size()).filter(func(r: int) -> bool:
		return not relics.has(r) and ((company if company > 0 else heroes.size()) > 1 or not r in [FrontWarband.Relic.RINGS, FrontWarband.Relic.PIGEON]))

func _free_relics(rng: RandomNumberGenerator) -> Array:
	var free := relics_left()
	FrontSim.shuffle_array(free, rng)
	return free

func _open_shrine(n: int, rng: RandomNumberGenerator) -> void:
	shrine.assign(_free_relics(rng).slice(0, n))

func take_relic(relic: int) -> void:
	if not shrine.has(relic):
		return
	shrine.clear()
	relics.append(relic)
	if cleared and int(stop().kind) == Stop.BOSS:
		next_act()

## Everybody at the CAMP has chosen: hero index -> Camp.
func rest(who_choice: Dictionary, rng: RandomNumberGenerator) -> void:
	if cleared or int(stop().get("kind", -1)) != Stop.CAMP:
		return
	var resting := 0
	for i: int in who_choice:
		match int(who_choice[i]):
			Camp.REST: resting += 1
			Camp.TRAIN: make_rewards([i], rng, true)
			Camp.PART: heroes[i].drops += 1
	if resting > 0 and resting * 2 >= who_choice.size():
		lives = mini(lives + 1, max_lives())
	finish_stop()

## Two new cards (the first one a special or an Ace where there is one to have), an upgrade and
## a removal for this hero, and what the whole warband shares: a relic, and a life if one is lost.
func _open_stall(hero: int, rng: RandomNumberGenerator) -> void:
	var r: FrontRun = heroes[hero].run
	var rare: Array = []
	var plain: Array = []
	for id in FrontCards.all_ids():
		if id in FrontSim.DRAFT_NEVER or FrontCards.is_special(id) and int(FrontCards.get_card(id).faction) != r.faction:
			continue
		if not FrontCards.is_special(id) and not bool(FrontCards.get_card(id).ace):
			plain.append(id)
		elif not r.has(id):
			rare.append(id)
	FrontSim.shuffle_array(rare, rng)
	FrontSim.shuffle_array(plain, rng)
	var items: Array = []
	for id: int in (rare.slice(0, 1) + plain).slice(0, 2):
		items.append(_item("card", id, PRICE_CARD if plain.has(id) else PRICE_RARE))
	var ups := _upgrades(r)
	if not ups.is_empty():
		items.append(_item("card", ups[rng.randi_range(0, ups.size() - 1)], PRICE_UPGRADE))
	items.append(_item("drop", -1, PRICE_DROP))
	# Everybody sees the same shared goods.
	var shared: Array = []
	for h in heroes:
		if shared.is_empty():
			for it: Dictionary in (h.stall as Dictionary).get("items", []):
				if _is_shared(it):
					shared.append(it.duplicate())
	if shared.is_empty():
		for id: int in _free_relics(rng).slice(0, 1):
			shared.append(_item("relic", id, PRICE_RELIC))
		if lives < max_lives():
			shared.append(_item("life", -1, PRICE_LIFE))
	heroes[hero].stall = {"items": items + shared}

func _item(kind: String, id: int, price: int) -> Dictionary:
	return {"kind": kind, "id": id, "price": _price(price), "sold": false}

func _price(full: int) -> int:
	return ceili(full * 2 / 3.0) if relics.has(FrontWarband.Relic.LEDGER) else full

static func _is_shared(item: Dictionary) -> bool:
	return str(item.kind) in ["relic", "life"]

func can_buy(hero: int, item: int) -> bool:
	if hero < 0 or hero >= heroes.size() or cleared or int(stop().get("kind", -1)) != Stop.MERCHANT:
		return false
	var items: Array = (heroes[hero].stall as Dictionary).get("items", [])
	if item < 0 or item >= items.size():
		return false
	var it: Dictionary = items[item]
	if str(it.kind) == "card" and int(it.id) >= FrontCards.UP and not (heroes[hero].run as FrontRun).is_upgrade(int(it.id)):
		return false  # the last one has been sent home meanwhile
	return not bool(it.sold) and int(heroes[hero].gold) >= int(it.price) \
		and (str(it.kind) != "drop" or (heroes[hero].run as FrontRun).deck.size() - int(heroes[hero].drops) > MIN_DECK)

func buy(hero: int, item: int, _rng: RandomNumberGenerator) -> bool:
	if not can_buy(hero, item):
		return false
	var it: Dictionary = heroes[hero].stall.items[item]
	earn(hero, -int(it.price))
	it.sold = true
	match str(it.kind):
		"card": (heroes[hero].run as FrontRun).gain(int(it.id))
		"drop": heroes[hero].drops += 1
		"relic":
			relics.append(int(it.id))
			if int(it.id) == FrontWarband.Relic.LEDGER:
				for h in heroes:
					for other: Dictionary in (h.stall as Dictionary).get("items", []):
						if not bool(other.sold):
							other.price = _price(int(other.price))
		"life": lives = mini(lives + 1, max_lives())
	if _is_shared(it):
		for h in heroes:
			for other: Dictionary in (h.stall as Dictionary).get("items", []):
				if other.kind == it.kind:
					other.sold = true
	return true

func options() -> Array:
	return [] if tale < 0 else FrontCampaign.EVENTS[tale].options

## Everybody in `who` can pay for this answer to the event, and it is no wasted cure.
func can_choose(option: int, who: Array) -> bool:
	return option >= 0 and option < options().size() and _can_bear(options()[option].do, who)

func _can_bear(what: Dictionary, who: Array) -> bool:
	if int(what.get("life", 0)) > 0 and lives >= max_lives():
		return false
	if lives + int(what.get("life", 0)) < 1 or what.has("lose_relic") and relics.is_empty():
		return false
	if (what.has("relic") or what.has("shrine")) and relics_left().is_empty():
		return false
	if who.any(func(i: int) -> bool: return int(heroes[i].gold) + int(what.get("gold", 0)) < 0):
		return false
	return (what.get("odds", []) as Array).all(func(d: Dictionary) -> bool: return _can_bear(d, who))

## Does what the option says and ends the event. Returns what chance decided, to be told, or "".
func choose_event(option: int, who: Array, rng: RandomNumberGenerator) -> String:
	if not can_choose(option, who):
		return ""
	var what: Dictionary = options()[option].do
	var news := _befall(what, who, rng)
	finish_stop()
	return news

## The effects an event may have (FrontCampaign.EVENTS, `do`), for every hero in `who`:
##   gold: n   life: n   drops: n cards to remove   card: a FrontCards id joins the deck
##   reward: 1   forge: 1 (choose one of three upgrades)   upgrade: 1 (a random card, every copy)
## and for the warband:
##   supplies, warpath, morale: 1   relic: 1 at random   shrine: n to choose one from
##   lose_relic: 1 at random   odds: [effects, ...], one of them, all equally likely, each with a `tell`
func _befall(what: Dictionary, who: Array, rng: RandomNumberGenerator) -> String:
	var news: Array[String] = []
	if what.has("odds"):
		var end: Dictionary = what.odds[rng.randi_range(0, (what.odds as Array).size() - 1)]
		news.append(str(end.get("tell", "")))
		news.append(_befall(end, who, rng))
	lives = clampi(lives + int(what.get("life", 0)), 1, max_lives())
	for i: int in who:
		var r: FrontRun = heroes[i].run
		earn(i, int(what.get("gold", 0)))
		heroes[i].drops += int(what.get("drops", 0))
		if what.has("card"):
			r.deck.append(int(what.card))
		if what.has("upgrade"):
			var ups := _upgrades(r)
			if not ups.is_empty():
				var id: int = ups[rng.randi_range(0, ups.size() - 1)]
				r.gain(id)
				news.append("%s: %s." % [heroes[i].name, FrontCards.get_card(id).name])
	if what.has("reward") or what.has("forge"):
		make_rewards(who, rng, what.has("forge"))
	for key: String in ["supplies", "warpath", "morale"]:
		if what.has(key):
			set(key, true)
	if what.has("lose_relic") and not relics.is_empty():
		var gone: int = relics.pop_at(rng.randi_range(0, relics.size() - 1))
		news.append("You lose the %s." % FrontWarband.RELICS[gone].name)
	if what.has("relic"):
		for id: int in _free_relics(rng).slice(0, 1):
			relics.append(id)
			news.append("You gain the %s." % FrontWarband.RELICS[id].name)
	if what.has("shrine"):
		_open_shrine(int(what.shrine), rng)
	return " ".join(news.filter(func(s: String) -> bool: return s != ""))

# --- Saving --------------------------------------------------------------------------------------

const SAVE_TYPES := {"heroes": TYPE_ARRAY, "grade": TYPE_INT, "seed": TYPE_INT, "act": TYPE_INT, "here": TYPE_INT, "trail": TYPE_ARRAY,
	"cleared": TYPE_BOOL, "tale": TYPE_INT, "at": TYPE_INT, "lives": TYPE_INT, "relics": TYPE_ARRAY, "warpath": TYPE_BOOL, "supplies": TYPE_BOOL,
	"begun": TYPE_BOOL, "over": TYPE_BOOL, "roads": TYPE_ARRAY, "shrine": TYPE_ARRAY, "battles": TYPE_INT, "oath": TYPE_INT, "oaths": TYPE_INT, "morale": TYPE_BOOL}
const HERO_TYPES := {"name": TYPE_STRING, "bot": TYPE_BOOL, "host": TYPE_BOOL, "run": TYPE_DICTIONARY, "deeds": TYPE_DICTIONARY, "gold": TYPE_INT, "drops": TYPE_INT, "stall": TYPE_DICTIONARY}
const DEEDS := ["damage", "kills", "power", "helped", "broke"]

func to_dict() -> Dictionary:
	var d := {}
	for key: String in SAVE_TYPES:
		var v: Variant = get(key)
		d[key] = v.duplicate() if v is Array else v
	d.heroes = heroes.map(func(h: Dictionary) -> Dictionary:
		var out := h.duplicate(true)
		out.run = (h.run as FrontRun).to_dict()
		return out)
	return d

## Everything that is there has the type it should have.
static func _typed(d: Dictionary, types: Dictionary) -> bool:
	return types.keys().all(func(key: String) -> bool: return not d.has(key) or typeof(d[key]) == types[key])

## A list of different numbers from 0 to top - 1.
static func _ids(list: Array, top: int) -> bool:
	for i in range(list.size()):
		if typeof(list[i]) != TYPE_INT or list[i] < 0 or list[i] >= top or list.find(list[i]) != i:
			return false
	return true

## Null if it is not a war that can go on.
static func from_dict(d: Dictionary) -> FrontWar:
	if not _typed(d, SAVE_TYPES) or bool(d.get("over", false)):
		return null
	var w := FrontWar.new()
	w.grade = int(d.get("grade", 1))
	if w.grade < 0 or w.grade > 2:
		return null
	for h: Variant in d.get("heroes", []):
		var hero := _read_hero(h)
		if hero.is_empty():
			return null
		w.heroes.append(hero)
	for key: String in ["at", "lives", "battles", "oath", "oaths", "warpath", "supplies", "begun", "morale"]:
		w.set(key, d.get(key, w.get(key)))
	var known := FrontWarband.RELICS.size()
	if not _ids(d.get("relics", []), known) or not _ids(d.get("shrine", []), known):
		return null
	w.relics.assign(d.get("relics", []))
	for h in w.heroes:
		for it: Dictionary in (h.stall as Dictionary).get("items", []):
			if it.kind == "relic" and w.relics.has(it.id):
				it.sold = true  # nobody can own it twice
	if w.heroes.is_empty() or w.heroes.size() > MAX_HEROES or w.at < 0 or w.at > MAX_WON or w.battles < 0 or w.oaths < 0 \
			or w.lives < 1 or w.lives > w.max_lives() or w.oath < -1 or w.oath >= FrontWarband.OATHS.size():
		return null
	if not d.has("seed"):
		# From before the campaign had a map: the same heroes, two of the old battles to an act.
		w.seed = randi_range(1, 0x7fffffff)
		w.act = mini(w.at / 2, FrontCampaign.ACTS.size() - 1)
		for h in w.heroes:
			h.gold = START_GOLD
		w.open_roads()
		return w
	w.seed = d.seed
	w.act = int(d.get("act", 0))
	w.cleared = bool(d.get("cleared", false))
	if w.act < 0 or w.act >= FrontCampaign.ACTS.size() or not w._walk(d.get("trail", [])) or int(d.get("here", -1)) != w.here:
		return null
	w.shrine.assign(d.get("shrine", []))
	var kind := int(w.stop().get("kind", -1))
	if w.here < 0 and w.cleared or w.is_won() or not w.shrine.is_empty() and not w.cleared \
			or w.shrine.any(func(r: int) -> bool: return w.relics.has(r)) or kind == Stop.BOSS and w.cleared and w.shrine.is_empty() \
			or kind in [Stop.FORGE, Stop.SHRINE] and not w.cleared:
		return null
	var market := kind == Stop.MERCHANT and not w.cleared
	if not market and w.heroes.any(func(h: Dictionary) -> bool: return not (h.stall as Dictionary).is_empty()):
		return null
	# These two follow from the rest.
	if w.here < 0 or w.cleared:
		w.open_roads()
	elif kind == Stop.EVENT:
		w.tale = int(w.stop().event)
	if d.get("roads", w.roads) != Array(w.roads) or int(d.get("tale", w.tale)) != w.tale:
		return null
	return w

## Follows a saved trail over the map. False if no road leads that way.
func _walk(steps: Array) -> bool:
	for id: Variant in steps:
		open_roads()
		if typeof(id) != TYPE_INT or not roads.has(id):
			return false
		here = id
		trail.append(id)
	roads.clear()
	return true

## {} if it is not a hero.
static func _read_hero(h: Variant) -> Dictionary:
	if not h is Dictionary or not _typed(h, HERO_TYPES) or not h.has("run"):
		return {}
	var r := FrontRun.from_dict(h.run)
	if r == null or r.deck.size() > MAX_DECK:
		return {}
	var out := {"name": str(h.get("name", "Hero")), "bot": bool(h.get("bot", false)), "host": bool(h.get("host", false)), "run": r, "deeds": {},
		"gold": int(h.get("gold", 0)), "drops": int(h.get("drops", 0)), "stall": {}}
	if out.gold < 0 or out.gold > MAX_GOLD or out.drops < 0 or out.drops > MAX_WON:
		return {}
	var deeds: Dictionary = h.get("deeds", {})
	for key: String in DEEDS:
		if deeds.has(key):
			if typeof(deeds[key]) != TYPE_INT or deeds[key] < 0:
				return {}
			out.deeds[key] = deeds[key]
	var stall: Dictionary = h.get("stall", {})
	if not stall.is_empty():
		if typeof(stall.get("items")) != TYPE_ARRAY:
			return {}
		var items: Array = []
		for it: Variant in stall.items:
			if not it is Dictionary or not _typed(it, {"kind": TYPE_STRING, "id": TYPE_INT, "price": TYPE_INT, "sold": TYPE_BOOL}) \
					or not it.has_all(["kind", "id", "price", "sold"]) or it.price < 0:
				return {}
			if not (it.kind in ["drop", "life"] or it.kind == "relic" and it.id >= 0 and it.id < FrontWarband.RELICS.size()
					or it.kind == "card" and FrontRun.is_deck_card(it.id)):
				return {}
			items.append({"kind": it.kind, "id": it.id, "price": it.price, "sold": it.sold})
		out.stall = {"items": items}
	return out
