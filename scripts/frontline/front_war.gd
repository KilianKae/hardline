class_name FrontWar
extends RefCounted
## A co-op Conquest: up to four heroes march against Conquest's six rivals, here Warlords
## with a power each, sharing two lives. Between battles every hero takes a reward of their
## own and the warband votes on the road ahead. Pure state on the host, saved with
## Frontline's settings (FrontConfig.war), so a war can be left and picked up again, even
## with more or fewer friends.

enum Road { CAMP, FORGE, SHRINE, WARPATH, MUSTER }

const MAX_HEROES := 4
const GRADES := ["Story", "Normal", "Heroic"]
const GRADE_LIVES := [3, 2, 2]
const GRADE_EDGE := [-1, 0, 1]

const ROADS := [
	{"name": "Campfire", "icon": "heart", "text": "Rest. The warband wins back a lost life."},
	{"name": "Forge", "icon": "blades", "text": "Every hero upgrades one more card."},
	{"name": "Shrine", "icon": "spell", "text": "Choose a relic together. It lasts for the whole war."},
	{"name": "Warpath", "icon": "skull", "text": "The next Warlord's units get +1 Power. Every hero takes a second reward."},
	{"name": "Supply Train", "icon": "cards", "text": "Every hero starts the next battle with 2 more cards."},
]

## How each rival fights a warband, in the order of FrontRun.RIVALS. `last` is the power of
## its last stand, once it has lost a round. `edge` is extra Power
## for each of its units, `cards` its starting hand per card it plays in a turn.
const WARLORDS := [
	{"power": FrontWarband.Power.LEVY, "last": FrontWarband.Power.BANNER, "edge": 0, "cards": 6.0},
	{"power": FrontWarband.Power.ROOTS, "last": FrontWarband.Power.VINES, "edge": 0, "cards": 8.3},
	{"power": FrontWarband.Power.CROWS, "last": FrontWarband.Power.TALONS, "edge": 0, "cards": 6.2},
	{"power": FrontWarband.Power.WALL, "last": FrontWarband.Power.VERDICT, "edge": 0, "cards": 9.2},
	{"power": FrontWarband.Power.CINDER, "last": FrontWarband.Power.COMETS, "edge": 0, "cards": 7.0},
	{"power": FrontWarband.Power.CROWN, "last": FrontWarband.Power.CROWN, "edge": 0, "cards": 7.0},
]
## What each further hero adds, for 1 to 4: the Warlord's cards a turn, Power on each of its
## units, the damage that breaks its power, and how full its starting hand is.
const PLAYS := [1, 2, 2, 3]
const EDGE := [0, 0, 2, 1]
const NEED := [5, 9, 13, 17]
const HAND := [0.84, 0.92, 1.12, 1.28]

const ALLY_NAMES := ["Isolde", "Bram", "Wren", "Corvin"]

## {name, bot, run: FrontRun, deeds: what they did in the whole war}. A hero's FrontRun holds only faction, deck and rewards here.
var heroes: Array[Dictionary] = []
var grade := 1
var at := 0
var lives := 2
var relics: Array[int] = []
var warpath := false        # the next battle is harder
var supplies := false       # and starts with more cards
var begun := false
var over := false
var roads: Array[int] = []      # to vote on now
var shrine: Array[int] = []     # relics to vote on now
var path: Array[int] = []       # the road taken after each win, for the map
var battles := 0
var oath := 0               # FrontWarband.Oath of the battle ahead
var morale := false         # the last oath was kept: the Warcry starts ready
var oaths := 0              # kept so far

static func create(p_grade := 1) -> FrontWar:
	var w := FrontWar.new()
	w.set_grade(p_grade)
	w.oath = randi() % FrontWarband.OATHS.size()
	return w

func set_grade(g: int) -> void:
	grade = clampi(g, 0, 2)
	lives = GRADE_LIVES[grade]

func max_lives() -> int:
	return GRADE_LIVES[grade]

func is_won() -> bool:
	return at >= FrontRun.RIVALS.size()

func rival() -> Dictionary:
	return FrontRun.RIVALS[mini(at, FrontRun.RIVALS.size() - 1)]

## Index of this player's hero, making one if there is none. Someone new to a war that is
## under way gets what the others have already won.
func enlist(hero_name: String, faction: int, bot: bool, taken: Array, rng: RandomNumberGenerator) -> int:
	for pass_no in range(2):
		for i in range(heroes.size()):
			# First my own hero, then one left behind by somebody who is not here.
			if not taken.has(i) and (str(heroes[i].name) == hero_name if pass_no == 0 else heroes.size() >= MAX_HEROES):
				# A bot only looks after somebody's hero: the name stays for their return.
				if not bot:
					heroes[i].name = hero_name
				heroes[i].bot = bot
				return i
	var r := FrontRun.start(faction)
	for _i in range(at):
		r._make_reward(rng)
		r.take(best_reward(r))
	heroes.append({"name": hero_name, "bot": bot, "run": r, "deeds": {}})
	return heroes.size() - 1

## The strongest of a hero's rewards, for bots and for whoever does not choose in time.
static func best_reward(r: FrontRun) -> int:
	var best := 0
	var best_v := -INF
	for i in range(r.reward.size()):
		var id := r.reward[i]
		var v := (60.0 if id >= FrontCards.UP else float(FrontBot.DRAFT_WORTH.get(id, 50))) * r.copies(id)
		if v > best_v:
			best_v = v
			best = i
	return best

## The Warlord ahead, sized for `n` heroes: what FrontWarband.muster takes.
static func foe(p_at: int, n: int, p_grade: int, harder: bool) -> Dictionary:
	var r: Dictionary = FrontRun.RIVALS[p_at]
	var w: Dictionary = WARLORDS[p_at]
	var k := clampi(n, 1, MAX_HEROES) - 1
	var deck: Array = []
	for _i in range(PLAYS[k]):
		deck.append_array(r.deck)
	var opening: Array = []
	for _i in range(PLAYS[k]):
		opening.append_array(r.get("opening", []))
	return {"faction": r.faction, "deck": deck, "hand": roundi(float(w.cards) * PLAYS[k] * HAND[k]), "plays": PLAYS[k],
		"edge": int(w.edge) + EDGE[k] + GRADE_EDGE[p_grade] + int(harder), "power": w.power, "last": w.last, "need": NEED[k], "opening": opening}

## Sets the table for these heroes (indices into `heroes`).
func deal(sim: FrontWarband, who: Array, p_seed: int) -> void:
	var factions: Array = []
	var decks: Array = []
	for i: int in who:
		factions.append((heroes[i].run as FrontRun).faction)
		decks.append((heroes[i].run as FrontRun).deck)
	sim.muster(factions, decks, foe(at, who.size(), grade, warpath), relics, p_seed, 2 if supplies else 0)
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

func make_bot(p_seed := 0) -> FrontWarBot:
	var r := rival()
	var b := FrontWarBot.new(int(r.skill), p_seed)
	b.pass_lead = int(r.get("pass_lead", FrontBot.PASS_LEAD))
	b.pass_behind = int(r.get("pass_behind", FrontBot.PASS_BEHIND))
	return b

## The battle is decided. After a win `roads` holds the ways on.
func report(victory: bool, rng: RandomNumberGenerator) -> void:
	battles += 1
	if not victory:
		if relics.has(FrontWarband.Relic.FEATHER):
			relics.erase(FrontWarband.Relic.FEATHER)
			return
		lives -= 1
		over = lives <= 0
		return
	at += 1
	oath = (oath + rng.randi_range(1, FrontWarband.OATHS.size() - 1)) % FrontWarband.OATHS.size()
	warpath = false
	supplies = false
	over = is_won()
	if over:
		return
	var ways: Array = [Road.FORGE, Road.SHRINE, Road.WARPATH, Road.MUSTER]
	if relics.size() >= FrontWarband.RELICS.size():
		ways.erase(Road.SHRINE)
	FrontSim.shuffle_array(ways, rng)
	ways = ways.slice(0, 3)
	if lives < max_lives():
		ways[0] = Road.CAMP
	roads.assign(ways)

func make_rewards(who: Array, rng: RandomNumberGenerator, upgrades_only := false) -> void:
	for i: int in who:
		var r: FrontRun = heroes[i].run
		r._make_reward(rng)
		if upgrades_only:
			var ups: Array[int] = []
			for id in r.deck:
				if id < FrontCards.UP and FrontCards.can_upgrade(id) and not ups.has(id + FrontCards.UP):
					ups.append(id + FrontCards.UP)
			FrontSim.shuffle_array(ups, rng)
			if not ups.is_empty():
				r.reward.assign(ups.slice(0, 3))

## Goes down the chosen road. True if the heroes have rewards to take again.
func take_road(road: int, who: Array, rng: RandomNumberGenerator) -> bool:
	roads.clear()
	path.append(road)
	match road:
		Road.CAMP: lives = mini(lives + 1, max_lives())
		Road.MUSTER: supplies = true
		Road.SHRINE:
			var free: Array = range(FrontWarband.RELICS.size()).filter(func(r: int) -> bool: return not relics.has(r))
			FrontSim.shuffle_array(free, rng)
			shrine.assign(free.slice(0, 3))
		Road.FORGE:
			make_rewards(who, rng, true)
			return true
		Road.WARPATH:
			warpath = true
			make_rewards(who, rng)
			return true
	return false

func take_relic(relic: int) -> void:
	shrine.clear()
	relics.append(relic)

func to_dict() -> Dictionary:
	var hs: Array = []
	for h in heroes:
		hs.append({"name": h.name, "bot": h.bot, "run": (h.run as FrontRun).to_dict(), "deeds": h.deeds})
	return {"heroes": hs, "grade": grade, "at": at, "lives": lives, "relics": relics, "warpath": warpath, "supplies": supplies,
		"begun": begun, "over": over, "roads": roads, "shrine": shrine, "path": path, "battles": battles,
		"oath": oath, "oaths": oaths, "morale": morale}

## Null if it is not a war that can go on.
static func from_dict(d: Dictionary) -> FrontWar:
	var w := FrontWar.new()
	w.set_grade(int(d.get("grade", 1)))
	for h: Variant in d.get("heroes", []):
		if not h is Dictionary or not h.get("run") is Dictionary:
			return null
		var r := FrontRun.from_dict(h.run)
		if r == null:
			return null
		w.heroes.append({"name": str(h.get("name", "Hero")), "bot": bool(h.get("bot", false)), "run": r, "deeds": {}})
		var done: Variant = h.get("deeds", {})
		if done is Dictionary:
			for key: String in ["damage", "kills", "power", "helped", "broke"]:
				if done.has(key):
					w.heroes[-1].deeds[key] = maxi(0, int(done[key]))
	for key: String in ["relics", "roads", "shrine", "path"]:
		var top := FrontWarband.RELICS.size() if key in ["relics", "shrine"] else ROADS.size()
		for v: Variant in d.get(key, []):
			if typeof(v) != TYPE_INT or v < 0 or v >= top:
				return null
			(w.get(key) as Array).append(v)
	w.at = int(d.get("at", 0))
	w.lives = int(d.get("lives", 0))
	w.battles = int(d.get("battles", 0))
	w.oath = posmod(int(d.get("oath", 0)), FrontWarband.OATHS.size())
	w.oaths = int(d.get("oaths", 0))
	for key: String in ["warpath", "supplies", "begun", "morale"]:
		w.set(key, bool(d.get(key, false)))
	if bool(d.get("over", false)) or w.heroes.is_empty() or w.heroes.size() > MAX_HEROES or w.at < 0 or w.at >= FrontRun.RIVALS.size() or w.lives <= 0:
		return null
	return w
