class_name FeudData
extends RefCounted
## Every number of Feudline's core (docs/research/medieval_rts_design.md): companies,
## buildings, farms, spoils and upkeep. Distances are metres, times seconds.
## Costs drain while the work is done; `work` is labour-seconds.

enum Unit { LORD, MASONS, SPEARS, ARCHERS, RIDERS, ARMS, CROSSBOWS, KNIGHTS, TREBUCHET, BASTION, ELEPHANTS, WARWOLF }
enum Build { KEEP, MINE, FARM, YARD, TOWER, CASTLE, DEEP, SMITHY, MANOR, WORKS, MARKET }

## charge: extra damage of a hit at a run. volley: seconds between shots. splash: metres round the shot.
## hold: it cannot shoot closer than this.
## great: a Great Work. Everybody hears of it. guns: how many it shoots at, also while it moves.
## trample: metres round its foe where the rest is hit half as hard. wheels: keeps out of woods.
## men: soldiers in a full company. dps is the whole company's, at full strength.
## range 0 is melee. raze: damage factor against buildings.
const UNITS := {
	Unit.LORD: {"sight": 36.0, "name": "Your Lord", "short": "LORD", "iron": 500, "food": 0, "work": 1, "men": 1, "hp": 2200.0,
		"dps": 60.0, "range": 0.0, "speed": 5.2, "radius": 1.4, "labour": 10.0, "raze": 0.6, "horse": false,
		"tip": "Builds twice as fast as masons and fights well. If he falls, you lose."},
	Unit.MASONS: {"sight": 22.0, "name": "Masons", "short": "MASONS", "iron": 60, "food": 250, "work": 130, "men": 4, "hp": 160.0,
		"dps": 4.0, "range": 0.0, "speed": 4.8, "radius": 1.7, "labour": 5.0, "raze": 0.2, "horse": false,
		"tip": "Build, repair, and carry spoils home."},
	Unit.SPEARS: {"name": "Spearmen", "short": "SPEARS", "iron": 50, "food": 220, "work": 120, "men": 10, "hp": 420.0,
		"dps": 22.0, "range": 0.0, "speed": 4.4, "radius": 2.4, "labour": 0.0, "raze": 0.6, "horse": false,
		"tip": "Hold the line. Beat riders, suffer under arrows."},
	Unit.ARCHERS: {"name": "Archers", "short": "ARCHERS", "iron": 60, "food": 200, "work": 120, "men": 8, "hp": 200.0,
		"dps": 21.0, "range": 20.0, "speed": 4.5, "radius": 2.3, "labour": 0.0, "raze": 0.2, "horse": false,
		"tip": "Shoot far. Beat spearmen, die to riders. Weak against woods and walls."},
	Unit.RIDERS: {"sight": 44.0, "name": "Riders", "short": "RIDERS", "iron": 80, "food": 250, "work": 150, "men": 6, "hp": 430.0,
		"dps": 27.0, "range": 0.0, "speed": 8.6, "radius": 2.6, "labour": 0.0, "raze": 0.35, "horse": true,
		"charge": 70.0, "tip": "Fast. Charge archers, burn fields. Never charge spears."},
	Unit.ARMS: {"name": "Men-at-arms", "short": "ARMS", "iron": 200, "food": 650, "work": 300, "men": 8, "hp": 1350.0,
		"dps": 58.0, "range": 0.0, "speed": 3.9, "radius": 2.4, "labour": 0.0, "raze": 0.8, "horse": false,
		"tip": "In full mail: arrows hardly hurt them. Crossbows do."},
	Unit.CROSSBOWS: {"name": "Crossbowmen", "short": "BOLTS", "iron": 210, "food": 650, "work": 300, "men": 8, "hp": 480.0,
		"dps": 58.0, "range": 23.0, "speed": 4.0, "radius": 2.3, "labour": 0.0, "raze": 0.25, "horse": false, "volley": 3.0,
		"tip": "Pierce mail. Helpless when riders or knights reach them."},
	Unit.KNIGHTS: {"sight": 36.0, "name": "Knights", "short": "KNIGHTS", "iron": 340, "food": 1050, "work": 460, "men": 6, "hp": 1650.0,
		"dps": 82.0, "range": 0.0, "speed": 8.0, "radius": 2.7, "labour": 0.0, "raze": 0.4, "horse": true,
		"charge": 280.0, "tip": "The charge breaks any line but spears. Give them room to run, and keep them out of woods."},
	Unit.TREBUCHET: {"sight": 24.0, "name": "Trebuchet", "short": "TREBUCHET", "iron": 380, "food": 1000, "work": 480, "men": 1, "hp": 650.0,
		"dps": 34.0, "range": 46.0, "speed": 2.7, "radius": 2.5, "labour": 0.0, "raze": 3.2, "horse": false, "volley": 7.0, "splash": 4.5, "hold": 12.0,
		"tip": "Outranges every wall and tower. Slow, and lost without guards."},
	Unit.BASTION: {"sight": 42.0, "name": "Walking Keep", "short": "WALKING KEEP", "iron": 2400, "food": 6500, "work": 2800, "men": 1, "hp": 10500.0,
		"dps": 215.0, "range": 15.0, "speed": 2.1, "radius": 4.6, "labour": 0.0, "raze": 1.0, "horse": false, "wheels": true, "volley": 1.6, "guns": 5, "great": true, "tall": 11.0,
		"tip": "A fortress on wheels that shoots all round as it rolls. Trebuchets break it, and so do many men at its foot."},
	Unit.ELEPHANTS: {"name": "War Elephants", "short": "ELEPHANTS", "iron": 1600, "food": 5500, "work": 2200, "men": 3, "hp": 7000.0,
		"dps": 240.0, "range": 0.0, "speed": 5.4, "radius": 4.2, "labour": 0.0, "raze": 1.6, "horse": true, "charge": 600.0, "trample": 5.0, "great": true, "tall": 6.0,
		"tip": "Trample whole companies. Spears hurt them most, and near death they run wild among friend and foe."},
	Unit.WARWOLF: {"sight": 24.0, "name": "The Warwolf", "short": "WARWOLF", "iron": 2000, "food": 5500, "work": 2500, "men": 1, "hp": 1700.0,
		"dps": 68.0, "range": 105.0, "speed": 1.7, "radius": 4.0, "labour": 0.0, "raze": 2.6, "horse": false, "wheels": true, "volley": 13.0, "splash": 8.0, "hold": 22.0, "great": true, "tall": 9.0, "scale": 1.9,
		"tip": "Throws houses half across the valley. Riders reach it: guard it well."},
}

## Damage factor, attacker -> defender (1 when missing).
const VERSUS := {
	Unit.SPEARS: {Unit.RIDERS: 1.6, Unit.KNIGHTS: 1.7, Unit.ARMS: 0.75, Unit.ELEPHANTS: 2.6, Unit.BASTION: 1.0},
	Unit.BASTION: {Unit.ARMS: 0.55, Unit.KNIGHTS: 0.6, Unit.ELEPHANTS: 0.6, Unit.LORD: 0.6},
	Unit.WARWOLF: {Unit.LORD: 0.5, Unit.BASTION: 1.8},
	Unit.ARCHERS: {Unit.BASTION: 0.3, Unit.ELEPHANTS: 0.7, Unit.WARWOLF: 0.3, Unit.RIDERS: 0.7, Unit.LORD: 0.5, Unit.ARMS: 0.45, Unit.KNIGHTS: 0.5, Unit.TREBUCHET: 0.3},
	Unit.RIDERS: {Unit.ARCHERS: 1.35, Unit.MASONS: 1.6, Unit.SPEARS: 0.8, Unit.CROSSBOWS: 1.35, Unit.ARMS: 0.7, Unit.TREBUCHET: 1.8, Unit.WARWOLF: 1.8, Unit.ELEPHANTS: 0.7, Unit.BASTION: 0.6},
	Unit.ARMS: {Unit.SPEARS: 1.15, Unit.KNIGHTS: 0.9},
	Unit.CROSSBOWS: {Unit.ARMS: 1.45, Unit.KNIGHTS: 1.1, Unit.LORD: 0.7, Unit.TREBUCHET: 0.4, Unit.WARWOLF: 0.4, Unit.BASTION: 0.45},
	Unit.KNIGHTS: {Unit.ARCHERS: 1.3, Unit.CROSSBOWS: 1.4, Unit.MASONS: 1.6, Unit.SPEARS: 0.7, Unit.TREBUCHET: 1.8, Unit.WARWOLF: 1.8, Unit.BASTION: 0.6},
	Unit.TREBUCHET: {Unit.LORD: 0.5, Unit.RIDERS: 0.7, Unit.KNIGHTS: 0.7, Unit.BASTION: 4.5, Unit.ELEPHANTS: 1.3},
}

## size: tiles. labour: what a yard works at by itself.
const BUILDS := {
	Build.KEEP: {"sight": 46.0, "name": "Keep", "iron": 0, "food": 0, "work": 1, "hp": 6500.0, "size": Vector2i(5, 5), "dps": 80.0, "range": 26.0,
		"tip": "Your seat. The Lord can shelter in it (right click): nobody touches him while it stands."},
	Build.MINE: {"name": "Mine", "iron": 60, "food": 150, "work": 150, "hp": 420.0, "size": Vector2i(2, 2), "dps": 0.0, "range": 0.0,
		"tip": "On an ore vein. +1.5 iron a second, at once."},
	Build.FARM: {"name": "Farm", "iron": 100, "food": 0, "work": 150, "hp": 650.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0,
		"tip": "Ploughs a new field every 20 s, up to 8, best soil first. Give it room."},
	Build.YARD: {"name": "Muster Yard", "iron": 250, "food": 300, "work": 350, "hp": 1600.0, "size": Vector2i(4, 4), "dps": 0.0, "range": 0.0,
		"labour": 10.0, "tip": "Trains companies. Masons can help it work faster."},
	Build.TOWER: {"sight": 56.0, "name": "Watchtower", "iron": 120, "food": 200, "work": 240, "hp": 1100.0, "size": Vector2i(2, 2), "dps": 40.0, "range": 24.0,
		"tip": "Archers on a platform. Guards a mine or a farm."},
	Build.CASTLE: {"sight": 46.0, "name": "Castle", "iron": 900, "food": 2800, "work": 1300, "hp": 4200.0, "size": Vector2i(6, 6), "dps": 60.0, "range": 26.0,
		"labour": 14.0, "tip": "Tier 2: men-at-arms, crossbowmen, knights, trebuchets, and deep mines. Let several builders raise it."},
	Build.DEEP: {"name": "Deep mine", "iron": 300, "food": 1200, "work": 500, "hp": 900.0, "size": Vector2i(2, 2), "dps": 0.0, "range": 0.0, "needs": Build.CASTLE,
		"on": Build.MINE, "tip": "Digs one of your mines deeper: +5 iron a second in place of 1.5."},
	Build.SMITHY: {"name": "Smithy", "iron": 200, "food": 400, "work": 350, "hp": 1100.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0,
		"labour": 8.0, "tip": "Better blades, arrows and mail for every soldier you have, and all to come."},
	Build.MANOR: {"name": "Manor", "iron": 200, "food": 700, "work": 450, "hp": 1500.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0, "needs": Build.CASTLE,
		"on": Build.FARM, "tip": "Turns a farm into a manor: up to 12 fields, and each gives 1.6 times as much."},
	Build.WORKS: {"name": "Great Yard", "iron": 1200, "food": 4000, "work": 1500, "hp": 3200.0, "size": Vector2i(6, 6), "dps": 0.0, "range": 0.0, "needs": Build.CASTLE,
		"labour": 22.0, "tip": "Tier 3: one Great Work at a time. A bell tells the whole valley when you begin one."},
	Build.MARKET: {"name": "Market", "iron": 120, "food": 500, "work": 300, "hp": 900.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0,
		"tip": "Trades by itself, at a loss, when one store is much fuller than the other: iron for food or food for iron."},
}
const BUILDABLE := [Build.MINE, Build.FARM, Build.YARD, Build.TOWER, Build.CASTLE, Build.DEEP, Build.SMITHY, Build.MANOR, Build.WORKS, Build.MARKET]
## What each house trains.
const TRAINS := {
	Build.YARD: [Unit.SPEARS, Unit.ARCHERS, Unit.RIDERS, Unit.MASONS],
	Build.CASTLE: [Unit.ARMS, Unit.CROSSBOWS, Unit.KNIGHTS, Unit.TREBUCHET],
	Build.WORKS: [Unit.BASTION, Unit.ELEPHANTS, Unit.WARWOLF],
}

## What the smith works on, bought level by level like companies. Orders for him are SMITH + the line.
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
const KEEP_IRON := 0.5
const KEEP_FOOD := 5.0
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
const VOLLEY := 2.0                 # seconds between volleys
const ARROW_SPEED := 30.0
const SIGHT := 30.0               # metres a company sees; a building sees SIGHT_HOUSE
const SIGHT_HOUSE := 24.0
const SIGHT_SITE := 10.0          # while it is being built
## Veterans: iron felled, as a multiple of their own price, for each rank. A rank adds RANK_GAIN to
## what they deal and takes as much off what they suffer.
const RANK_AT := [1.0, 2.5, 5.0]
const RANK_GAIN := 0.08
## Beside a yard, a Castle or a Great Yard a resting company fills its ranks again.
const REFILL := 0.035              # share of its strength a second
const REFILL_NEAR := 9.0           # metres from the walls
const REFILL_COST := 0.7           # of the price of the men who come back
const WILD := 0.22                 # elephants run wild below this share of their health
const CHARGE_RUN := 9.0             # metres at a run before a charge counts

## The Lord's great blow (as BAR's commander has his): strikes everyone in a circle close by, eats
## into the food, and then needs a while.
const BLOW_FOOD := 300.0
const BLOW_REST := 14.0
const BLOW_REACH := 9.0
const BLOW_RADIUS := 5.0
const BLOW_WIND := 0.6              # seconds he raises the sword: time to get away
const BLOW_HIT := 420.0
const BLOW_LORD := 0.5              # less against another Lord
const BLOW_WALLS := 0.8

static func is_farm(type: int) -> bool:
	return type == Build.FARM or type == Build.MANOR

static func field_max(type: int) -> int:
	return MANOR_MAX if type == Build.MANOR else FIELD_MAX

## Name, short, iron, food and work of what stands in a house's list: a company or a smith's craft.
static func order(what: int, level := 0) -> Dictionary:
	if what < SMITH:
		return UNITS[what]
	var c: Array = CRAFT_COST[clampi(level, 0, 2)]
	var name: String = CRAFTS[what - SMITH].name
	return {"name": "%s %s" % [name, NUMERALS[clampi(level + 1, 1, 3)]], "short": name.to_upper(), "iron": c[0], "food": c[1], "work": c[2], "tip": CRAFTS[what - SMITH].tip}

static func versus(a: int, b: int) -> float:
	return float((VERSUS.get(a, {}) as Dictionary).get(b, 1.0))

static func is_soldier(type: int) -> bool:
	return type >= Unit.SPEARS
