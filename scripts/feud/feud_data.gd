class_name FeudData
extends RefCounted
## Every number of Feudline's core (docs/research/medieval_rts_design.md): units,
## buildings, farms, spoils and upkeep. Distances are metres, times seconds.
## Costs drain while the work is done; `work` is labour-seconds.

enum Unit { LORD, MASONS, SPEARS, ARCHERS, RIDERS, ARMS, CROSSBOWS, KNIGHTS, TREBUCHET, BASTION, ELEPHANTS, WARWOLF, AXES, MONKS }
enum Build { MINE, FARM, YARD, TOWER, CASTLE, DEEP, SMITHY, MANOR, WORKS, MARKET }

## One entry is one man (or one engine). hit: what a blow or shot does. swing: seconds between them.
## range 0 is melee, and `arm` is how far such a man reaches (spears strike from the second rank).
## charge: extra damage of a blow at a run. cleave: how many more in front of him are hit half as hard.
## shield: the share of an arrow it stops when it comes from the front. splash: metres round the shot.
## hold: it cannot shoot closer than this. heal: health a second it gives a wounded friend in `range`.
## great: a Great Work. Everybody hears of it. guns: how many it shoots at, also while it moves.
## trample: metres round its foe where the rest is hit half as hard. wheels: keeps out of woods.
## heavy: nothing throws it off its feet. raze: damage factor against buildings.
const UNITS := {
	Unit.LORD: {"sight": 36.0, "name": "Your Lord", "short": "LORD", "iron": 500, "food": 0, "work": 1, "hp": 2200.0,
		"hit": 55.0, "swing": 0.9, "arm": 1.6, "cleave": 3, "range": 0.0, "speed": 5.6, "radius": 1.3, "labour": 18.0, "raze": 0.6, "horse": false, "heavy": true,
		"tip": "All you start with. Builds nearly four times as fast as a mason, fights well and brings in as much iron as a mine. If he falls, you lose."},
	Unit.MASONS: {"sight": 22.0, "name": "Mason", "many": "Masons", "short": "MASON", "iron": 50, "food": 200, "work": 110, "hp": 110.0,
		"hit": 4.0, "swing": 1.2, "range": 0.0, "speed": 5.0, "radius": 0.8, "labour": 5.0, "raze": 0.2, "horse": false,
		"tip": "Builds, repairs, and collects spoils, stones and trees."},
	Unit.SPEARS: {"name": "Spearman", "many": "Spearmen", "short": "SPEAR", "iron": 15, "food": 55, "work": 36, "hp": 125.0,
		"hit": 10.0, "swing": 1.1, "arm": 2.2, "shield": 0.25, "range": 0.0, "speed": 4.6, "radius": 0.75, "labour": 0.0, "raze": 0.5, "horse": false,
		"beats": "riders and knights", "fears": "axemen", "tip": "Strikes from the second rank. Standing still he is braced: whoever charges him from the front falls on his point."},
	Unit.ARCHERS: {"name": "Archer", "many": "Archers", "short": "ARCHER", "iron": 19, "food": 52, "work": 38, "hp": 135.0,
		"hit": 16.0, "swing": 1.7, "range": 19.0, "speed": 4.8, "radius": 0.75, "labour": 0.0, "raze": 0.15, "horse": false,
		"beats": "axemen", "fears": "riders", "tip": "Shoots far, and dies to whoever reaches him. Shields stop his arrows from the front, so shoot from the side."},
	Unit.RIDERS: {"sight": 44.0, "name": "Rider", "many": "Riders", "short": "RIDER", "iron": 25, "food": 62, "work": 46, "hp": 130.0,
		"hit": 18.5, "swing": 1.0, "arm": 1.2, "range": 0.0, "speed": 8.8, "radius": 1.05, "labour": 0.0, "raze": 0.3, "horse": true,
		"charge": 57.0, "beats": "archers, axemen and crossbowmen", "fears": "spearmen", "tip": "Fast. Knocks men down at a gallop and burns fields. Go round the spears."},
	Unit.AXES: {"name": "Axeman", "many": "Axemen", "short": "AXE", "iron": 21, "food": 56, "work": 40, "hp": 98.0,
		"hit": 16.5, "swing": 1.1, "arm": 1.0, "cleave": 2, "range": 0.0, "speed": 5.1, "radius": 0.8, "labour": 0.0, "raze": 1.3, "horse": false,
		"beats": "spearmen and buildings", "fears": "archers and riders", "tip": "Wide swings that hit three at once. No shield: keep him out of the arrows."},
	Unit.ARMS: {"name": "Man-at-arms", "many": "Men-at-arms", "short": "ARMS", "iron": 68, "food": 170, "work": 100, "hp": 740.0,
		"hit": 21.0, "swing": 1.2, "arm": 1.0, "shield": 0.5, "range": 0.0, "speed": 4.2, "radius": 0.8, "labour": 0.0, "raze": 0.8, "horse": false,
		"beats": "levies on foot", "fears": "crossbowmen and riders", "tip": "In full mail. Holds a ford alone while the others do the killing."},
	Unit.CROSSBOWS: {"name": "Crossbowman", "many": "Crossbowmen", "short": "BOLT", "iron": 70, "food": 165, "work": 100, "hp": 195.0,
		"hit": 76.0, "swing": 3.0, "range": 22.0, "speed": 4.2, "radius": 0.8, "labour": 0.0, "raze": 0.25, "horse": false, "pierce": 6.0,
		"beats": "men-at-arms", "fears": "riders and knights", "tip": "His bolt goes through shield and mail, and into whoever stands behind."},
	Unit.KNIGHTS: {"sight": 36.0, "name": "Knight", "many": "Knights", "short": "KNIGHT", "iron": 112, "food": 270, "work": 150, "hp": 440.0,
		"hit": 46.0, "swing": 1.1, "arm": 1.4, "range": 0.0, "speed": 8.0, "radius": 1.15, "labour": 0.0, "raze": 0.4, "horse": true,
		"charge": 140.0, "beats": "crossbowmen and archers", "fears": "spearmen", "tip": "Send his charge along a line and it is gone. Keep him out of woods, and off braced spears."},
	Unit.MONKS: {"name": "Monk", "many": "Monks", "short": "MONK", "iron": 40, "food": 200, "work": 90, "hp": 110.0,
		"hit": 0.0, "swing": 1.0, "range": 8.0, "heal": 24.0, "speed": 4.8, "radius": 0.75, "labour": 0.0, "raze": 0.0, "horse": false,
		"beats": "attrition", "fears": "everybody", "tip": "Heals the wounded close by. Does not fight: keep him behind the line."},
	Unit.TREBUCHET: {"sight": 24.0, "name": "Trebuchet", "many": "Trebuchets", "short": "TREBUCHET", "iron": 340, "food": 700, "work": 430, "hp": 600.0,
		"hit": 150.0, "swing": 7.0, "range": 46.0, "speed": 2.9, "radius": 2.2, "labour": 0.0, "raze": 4.8, "horse": false, "splash": 4.0, "hold": 12.0, "heavy": true,
		"beats": "walls and crowds", "fears": "riders", "tip": "Outranges every wall and tower. Slow, and lost without guards."},
	Unit.BASTION: {"sight": 42.0, "name": "Walking Keep", "many": "Walking Keeps", "short": "WALKING KEEP", "iron": 2400, "food": 4000, "work": 2800, "hp": 9800.0,
		"hit": 58.0, "swing": 1.3, "range": 15.0, "speed": 2.1, "radius": 4.6, "labour": 0.0, "raze": 1.0, "horse": false, "wheels": true, "guns": 10, "great": true, "heavy": true, "tall": 11.0,
		"beats": "small bands", "fears": "trebuchets and a crowd on foot", "tip": "A fortress on wheels that shoots all round as it rolls. What it costs in men breaks it, so bring your army along."},
	Unit.ELEPHANTS: {"name": "War Elephant", "many": "War Elephants", "short": "ELEPHANT", "iron": 1600, "food": 3500, "work": 2200, "hp": 5600.0,
		"hit": 93.0, "swing": 1.0, "arm": 1.6, "range": 0.0, "speed": 5.4, "radius": 2.7, "labour": 0.0, "raze": 1.6, "horse": true, "charge": 176.0, "trample": 4.6, "great": true, "heavy": true, "tall": 8.0, "scale": 1.6,
		"beats": "small bands", "fears": "a crowd of spearmen", "tip": "Throws whole ranks aside. Near death it runs wild among friend and foe."},
	Unit.WARWOLF: {"sight": 24.0, "name": "The Warwolf", "many": "Warwolves", "short": "WARWOLF", "iron": 2000, "food": 3500, "work": 2500, "hp": 1700.0,
		"hit": 500.0, "swing": 13.0, "range": 105.0, "speed": 1.7, "radius": 4.0, "labour": 0.0, "raze": 4.6, "horse": false, "wheels": true, "splash": 8.0, "hold": 22.0, "great": true, "heavy": true, "tall": 9.0, "scale": 1.9,
		"beats": "towns", "fears": "riders", "tip": "Throws houses half across the valley. Guard it well."},
}

## Damage factor, attacker -> defender (1 when missing). BAR has next to none of these: range, speed
## and price decide there. So here too they are few and small, and every fight at equal price comes
## out about as in BAR (tests/feud_balance_test.gd). Change a number, and run that.
const VERSUS := {
	Unit.SPEARS: {Unit.ARMS: 0.9, Unit.ELEPHANTS: 4.0},
	Unit.AXES: {Unit.ARCHERS: 1.45, Unit.ARMS: 0.9, Unit.TREBUCHET: 1.8, Unit.BASTION: 2.05, Unit.ELEPHANTS: 1.3},
	Unit.ARCHERS: {Unit.LORD: 0.6, Unit.RIDERS: 1.35, Unit.CROSSBOWS: 0.75, Unit.KNIGHTS: 0.7, Unit.TREBUCHET: 0.35, Unit.BASTION: 0.45, Unit.ELEPHANTS: 0.65, Unit.WARWOLF: 0.35, Unit.AXES: 1.55},
	Unit.RIDERS: {Unit.MASONS: 1.45, Unit.KNIGHTS: 0.7, Unit.TREBUCHET: 1.8, Unit.BASTION: 0.5, Unit.ELEPHANTS: 0.8, Unit.WARWOLF: 1.8, Unit.MONKS: 1.45, Unit.ARCHERS: 0.8},
	Unit.ARMS: {Unit.ARCHERS: 0.7, Unit.CROSSBOWS: 1.25, Unit.BASTION: 0.65, Unit.ELEPHANTS: 1.3, Unit.AXES: 1.1},
	Unit.CROSSBOWS: {Unit.LORD: 0.55, Unit.SPEARS: 0.6, Unit.TREBUCHET: 0.3, Unit.BASTION: 0.4, Unit.ELEPHANTS: 0.5, Unit.WARWOLF: 0.3, Unit.AXES: 0.75, Unit.ARMS: 1.35},
	Unit.KNIGHTS: {Unit.MASONS: 1.45, Unit.RIDERS: 1.3, Unit.ARMS: 1.2, Unit.TREBUCHET: 1.65, Unit.BASTION: 0.55, Unit.ELEPHANTS: 0.75, Unit.WARWOLF: 1.65, Unit.MONKS: 1.45, Unit.AXES: 0.75},
	Unit.TREBUCHET: {Unit.LORD: 0.5, Unit.RIDERS: 0.8, Unit.ARMS: 1.4, Unit.BASTION: 4.5, Unit.ELEPHANTS: 1.3},
	Unit.BASTION: {Unit.LORD: 0.6, Unit.ARCHERS: 0.9, Unit.RIDERS: 1.1, Unit.ARMS: 1.15, Unit.CROSSBOWS: 0.8, Unit.KNIGHTS: 0.65, Unit.ELEPHANTS: 0.6, Unit.AXES: 0.85},
	Unit.ELEPHANTS: {Unit.SPEARS: 0.65, Unit.ARCHERS: 1.3, Unit.RIDERS: 0.8, Unit.CROSSBOWS: 1.3, Unit.KNIGHTS: 1.35, Unit.AXES: 0.85},
	Unit.WARWOLF: {Unit.LORD: 0.5, Unit.ARMS: 1.4, Unit.BASTION: 1.8},
}

## The one thing each kind does on order. at: "self", "foe" (his foe or the nearest) or "ground".
## last: seconds it works. rest: seconds before the next. auto: whether men do it of themselves
## until told otherwise: what saves them is automatic, what wins the fight is the player's.
const SKILL := {
	Unit.SPEARS: {"name": "Shield wall", "at": "self", "last": 7.0, "rest": 20.0, "auto": true,
		"tip": "7 s behind the shields: arrows hardly hurt, and no charge breaks them from any side. They walk at half speed."},
	Unit.ARCHERS: {"name": "Rain of arrows", "at": "ground", "reach": 25.0, "radius": 5.0, "last": 2.6, "rest": 18.0, "auto": false,
		"tip": "All shoot high at one circle. Whoever stays in it is hurt badly, whoever walks out is not."},
	Unit.RIDERS: {"name": "Spur", "at": "self", "last": 4.5, "rest": 18.0, "auto": false,
		"tip": "4.5 s at a mad gallop: catch them, or get away. The next blow counts as a charge."},
	Unit.AXES: {"name": "Throw axe", "at": "foe", "reach": 10.0, "last": 0.0, "rest": 13.0, "auto": true,
		"tip": "A thrown axe at whoever is in front, 40 damage. Shields do not stop it."},
	Unit.ARMS: {"name": "Challenge", "at": "self", "radius": 7.0, "last": 4.0, "rest": 20.0, "auto": true,
		"tip": "For 4 s every foe within 7 m must turn on him, and he takes half the harm."},
	Unit.CROSSBOWS: {"name": "Pavise", "at": "self", "last": 9.0, "rest": 20.0, "auto": true,
		"tip": "Plants his great shield for 9 s: he stands still, reloads much faster, and arrows hardly hurt."},
	Unit.KNIGHTS: {"name": "Charge!", "at": "ground", "reach": 28.0, "last": 0.0, "rest": 22.0, "auto": false,
		"tip": "A gallop straight through whatever is on the line. Everyone on it is thrown aside, unless he holds a braced spear."},
	Unit.TREBUCHET: {"name": "Fire pot", "at": "ground", "reach": 46.0, "radius": 5.0, "last": 7.0, "rest": 28.0, "auto": false,
		"tip": "The next shot is burning pitch: 7 s of fire where it lands, for men, houses and fields."},
	Unit.MONKS: {"name": "Sanctuary", "at": "self", "radius": 6.5, "last": 5.0, "rest": 28.0, "auto": true,
		"tip": "For 5 s your men within 6 m of where he stands take half the harm."},
}
## Whose skill has which key: always the same one, whoever else is chosen.
const SKILL_ORDER := [Unit.SPEARS, Unit.ARCHERS, Unit.RIDERS, Unit.AXES, Unit.ARMS, Unit.CROSSBOWS, Unit.KNIGHTS, Unit.TREBUCHET, Unit.MONKS]

const REAR := 1.35                 # a blow or arrow from behind
const BRACE := 0.7                 # seconds a spearman must stand before he is braced
const TOSS := 1.1                  # seconds until a man thrown down is up again
const STURDY := 2.5                # and before he can be thrown again
const RAIN_HIT := 1.2              # of each archer, on everyone in the circle, five times
const RAIN_MOST := 14              # archers that count for one circle
const AXE_HIT := 40.0
const BRACE_BACK := 1.3            # of his own charge, on whoever runs onto a braced spear
const RIDE_SPEED := 17.0           # the knights' charge: metres a second,
const RIDE_HIT := 70.0             # what it does to each it meets,
const RIDE_BACK := 130.0           # and what a braced spear does to the knight
const FIRE_HIT := 9.0              # every half second
const WALLED := 0.4                # what gets through a shield wall or a pavise of an arrow
const GUARDED := 0.5               # and of anything under Challenge or in a Sanctuary

## size: tiles. labour: what a yard works at by itself. bows: how many men it shoots at together.
## frail: every soldier's `raze` counts at least this much against it. In BAR an extractor or a lab has
## about the health of raiders of its price, so a raid that gets through costs its owner something.
## The Watchtower follows BAR's tier 1 towers (unit files, December 2026; energy at 70 to a metal).
## There a tower has about the health of raiders of its price and no armour of its own. One the
## price of 7 raiders falls to 1.1-1.9 times its price in tier 1 units, one the price of 3 to about
## 2.4 times. Ours costs as much as 6 spearmen. It holds off small parties, not an army.
## tests/feud_tower_test.gd measures it.
const BUILDS := {
	Build.MINE: {"name": "Mine", "iron": 60, "food": 150, "work": 150, "hp": 420.0, "size": Vector2i(2, 2), "dps": 0.0, "range": 0.0, "frail": 0.8,
		"tip": "On an ore vein. +1.5 iron a second, at once."},
	Build.FARM: {"name": "Farm", "iron": 100, "food": 0, "work": 150, "hp": 550.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0, "frail": 0.8,
		"tip": "Ploughs a new field every 20 s, up to 8, best soil first. Give it room."},
	Build.YARD: {"name": "Muster Yard", "iron": 250, "food": 300, "work": 350, "hp": 1600.0, "size": Vector2i(4, 4), "dps": 0.0, "range": 0.0, "frail": 0.8,
		"labour": 10.0, "tip": "Trains units. Masons can help it work faster."},
	Build.TOWER: {"sight": 56.0, "name": "Watchtower", "iron": 120, "food": 200, "work": 240, "hp": 950.0, "size": Vector2i(2, 2), "dps": 36.0, "range": 20.0, "bows": 3, "frail": 0.7,
		"tip": "Archers on a platform. Sees far and drives off a few raiders. A real attack brings it down, so back it with men."},
	Build.CASTLE: {"sight": 46.0, "name": "Castle", "iron": 900, "food": 2800, "work": 1300, "hp": 4200.0, "size": Vector2i(6, 6), "dps": 90.0, "range": 26.0, "bows": 5,
		"labour": 14.0, "tip": "Tier 2: men-at-arms, crossbowmen, knights, monks, trebuchets, and deep mines. Let several builders raise it."},
	Build.DEEP: {"name": "Deep mine", "iron": 300, "food": 1200, "work": 500, "hp": 900.0, "size": Vector2i(2, 2), "dps": 0.0, "range": 0.0, "frail": 0.7, "needs": Build.CASTLE,
		"on": Build.MINE, "tip": "Digs one of your mines deeper: +5 iron a second in place of 1.5."},
	Build.SMITHY: {"name": "Smithy", "iron": 200, "food": 400, "work": 350, "hp": 1100.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0, "frail": 0.8,
		"labour": 8.0, "tip": "Better blades, arrows and mail for every soldier you have, and all to come."},
	Build.MANOR: {"name": "Manor", "iron": 200, "food": 700, "work": 450, "hp": 1500.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0, "frail": 0.8, "needs": Build.CASTLE,
		"on": Build.FARM, "tip": "Turns a farm into a manor: up to 12 fields, and each gives 1.6 times as much."},
	Build.WORKS: {"name": "Great Yard", "iron": 1200, "food": 2500, "work": 1500, "hp": 3200.0, "size": Vector2i(6, 6), "dps": 0.0, "range": 0.0, "needs": Build.CASTLE,
		"labour": 22.0, "tip": "Tier 3: one Great Work at a time. A bell tells the whole valley when you begin one."},
	Build.MARKET: {"name": "Market", "iron": 120, "food": 500, "work": 300, "hp": 900.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0, "frail": 0.8,
		"tip": "Trades by itself, at a loss, when one store is much fuller than the other: iron for food or food for iron."},
}
const BUILDABLE := [Build.MINE, Build.FARM, Build.YARD, Build.TOWER, Build.CASTLE, Build.DEEP, Build.SMITHY, Build.MANOR, Build.WORKS, Build.MARKET]
## What each house trains.
const TRAINS := {
	Build.YARD: [Unit.SPEARS, Unit.ARCHERS, Unit.RIDERS, Unit.AXES, Unit.MASONS],
	Build.CASTLE: [Unit.ARMS, Unit.CROSSBOWS, Unit.KNIGHTS, Unit.TREBUCHET, Unit.MONKS],
	Build.WORKS: [Unit.BASTION, Unit.ELEPHANTS, Unit.WARWOLF],
}

## What the smith works on, bought level by level like units. Orders for him are SMITH + the line.
enum Craft { BLADES, ARROWS, MAIL }
const SMITH := 100
const CRAFTS := {
	Craft.BLADES: {"name": "Blades", "tip": "All who fight hand to hand strike 10% harder a level."},
	Craft.ARROWS: {"name": "Arrows", "tip": "Archers, crossbows, towers and engines hit 10% harder a level."},
	Craft.MAIL: {"name": "Mail", "tip": "Every soldier takes 10% less a level."},
}
const CRAFT_COST := [[150, 500, 300], [400, 1300, 600], [900, 3000, 1000]]   # iron, food, work
const CRAFT_GAIN := 0.1
const NUMERALS := ["", "I", "II", "III"]

const START_IRON := 600.0
const START_FOOD := 1200.0
const IRON_CAP := 2000.0
const FOOD_CAP := 6000.0
const LORD_IRON := 1.5              # what the Lord brings in while he lives, as BAR's commander does
const LORD_FOOD := 5.0
const MINE_IRON := 1.5
const DEEP_IRON := 5.0

## Each market sells from the fuller store, once it is TRADE_GAP (a share of the store) fuller.
const TRADE_GAP := 0.2
const SELL_IRON := [2.5, 8.0]      # iron a second given, food got
const SELL_FOOD := [16.0, 2.2]     # food given, iron got

## Farms.
const FIELD_TIME := 20.0
const FIELD_MAX := 8
const MANOR_MAX := 12
const MANOR_YIELD := 1.6
const FIELD_REACH := 5              # blocks (4 m) from the farmhouse
const FIELD_YIELD := [0.0, 0.6, 1.6]  # by soil: barren, poor, rich
const BURN_TIME := 3.0
const SCORCH := 30.0                # before burnt land can be ploughed again

## Food a second for every 100 iron of soldiers; an unfed army hits this much weaker.
const UPKEEP := 1.0
const HUNGRY := 0.75

## The share of a fallen man's (or a wrecked building's) iron that stays on the field.
const SPOILS := 0.6
const SPOILS_BUILDING := 0.5
const COLLECT_PER_LABOUR := 1.0     # iron a second for each labour
## What builders can take from the land, as BAR's reclaim: spoils and stones give iron, trees food.
enum Take { SPOILS = 1, STONES = 2, TREES = 4 }
const TAKE_IRON := Take.SPOILS | Take.STONES
const TAKE_ALL := Take.SPOILS | Take.STONES | Take.TREES
const TREE_FOOD := 20.0             # in a tile (2 m) of woods,
const TREE_PER_LABOUR := 0.8        # and how much of it a second for each labour
const STONE_IRON := 24.0            # the same for a tile of rock
const STONE_PER_LABOUR := 0.25
const VOLLEY := 2.0                 # seconds between a tower's volleys
const ARROW_SPEED := 30.0
const SIGHT := 30.0               # metres a man sees; a building sees SIGHT_HOUSE
const SIGHT_HOUSE := 24.0
const SIGHT_SITE := 10.0          # while it is being built
## Veterans: iron felled, as a multiple of their own price, for each rank. A rank adds RANK_GAIN to
## what they deal and takes as much off what they suffer.
const RANK_AT := [3.0, 7.0, 14.0]
const RANK_GAIN := 0.08
## Beside a yard, a Castle or a Great Yard the wounded at rest are patched up, for a price.
const MEND := 0.05                 # of its health a second
const MEND_NEAR := 10.0            # metres from the walls
const MEND_COST := 0.35            # of the price of a whole new one
const WILD := 0.22                 # elephants run wild below this share of their health
const CHARGE_RUN := 8.0             # metres at a run before a charge counts

## The Lord's great blow (as BAR's commander has his): strikes everyone in a circle close by, eats
## into the food, and then needs a while.
const BLOW_FOOD := 300.0
const BLOW_REST := 8.0
const BLOW_REACH := 9.0
const BLOW_RADIUS := 5.0
const BLOW_WIND := 0.6              # seconds he raises the sword: time to get away
const BLOW_HIT := 200.0
const BLOW_LORD := 0.5              # less against another Lord
const BLOW_WALLS := 2.2

static func is_farm(type: int) -> bool:
	return type == Build.FARM or type == Build.MANOR

static func field_max(type: int) -> int:
	return MANOR_MAX if type == Build.MANOR else FIELD_MAX

## Name, short, iron, food and work of what stands in a house's list: a soldier or a smith's craft.
static func order(what: int, level := 0) -> Dictionary:
	if what < SMITH:
		return UNITS[what]
	var c: Array = CRAFT_COST[clampi(level, 0, 2)]
	var name: String = CRAFTS[what - SMITH].name
	return {"name": "%s %s" % [name, NUMERALS[clampi(level + 1, 1, 3)]], "short": name.to_upper(), "iron": c[0], "food": c[1], "work": c[2], "tip": CRAFTS[what - SMITH].tip}

static func versus(a: int, b: int) -> float:
	return float((VERSUS.get(a, {}) as Dictionary).get(b, 1.0))

## "3 Spearmen", "1 Knight".
static func some(type: int, n: int) -> String:
	return "%d %s" % [n, UNITS[type].many if n != 1 else str(UNITS[type].name).trim_prefix("The ")]

static func is_soldier(type: int) -> bool:
	return type >= Unit.SPEARS
