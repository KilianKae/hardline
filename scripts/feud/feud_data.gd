class_name FeudData
extends RefCounted
## Every number of Feudline's core (docs/research/medieval_rts_design.md): companies,
## buildings, farms, spoils and upkeep. Distances are metres, times seconds.
## Costs drain while the work is done; `work` is labour-seconds.

enum Unit { LORD, MASONS, SPEARS, ARCHERS, RIDERS }
enum Build { KEEP, MINE, FARM, YARD, TOWER }

## men: soldiers in a full company. dps is the whole company's, at full strength.
## range 0 is melee. raze: damage factor against buildings.
const UNITS := {
	Unit.LORD: {"name": "Your Lord", "short": "LORD", "iron": 500, "food": 0, "work": 1, "men": 1, "hp": 2200.0,
		"dps": 60.0, "range": 0.0, "speed": 5.2, "radius": 1.4, "labour": 10.0, "raze": 0.6, "horse": false,
		"tip": "Builds twice as fast as masons and fights well. If he falls, you lose."},
	Unit.MASONS: {"name": "Masons", "short": "MASONS", "iron": 60, "food": 250, "work": 130, "men": 4, "hp": 160.0,
		"dps": 4.0, "range": 0.0, "speed": 4.8, "radius": 1.7, "labour": 5.0, "raze": 0.2, "horse": false,
		"tip": "Build, repair, and carry spoils home."},
	Unit.SPEARS: {"name": "Spearmen", "short": "SPEARS", "iron": 50, "food": 260, "work": 120, "men": 10, "hp": 420.0,
		"dps": 22.0, "range": 0.0, "speed": 4.4, "radius": 2.4, "labour": 0.0, "raze": 0.6, "horse": false,
		"tip": "Hold the line. Beat riders, suffer under arrows."},
	Unit.ARCHERS: {"name": "Archers", "short": "ARCHERS", "iron": 60, "food": 240, "work": 120, "men": 8, "hp": 200.0,
		"dps": 21.0, "range": 20.0, "speed": 4.5, "radius": 2.3, "labour": 0.0, "raze": 0.2, "horse": false,
		"tip": "Shoot far. Beat spearmen, die to riders. Weak against woods and walls."},
	Unit.RIDERS: {"name": "Riders", "short": "RIDERS", "iron": 80, "food": 300, "work": 150, "men": 6, "hp": 430.0,
		"dps": 27.0, "range": 0.0, "speed": 8.6, "radius": 2.6, "labour": 0.0, "raze": 0.35, "horse": true,
		"tip": "Fast. Charge archers, burn fields. Never charge spears."},
}

## Damage factor, attacker -> defender (1 when missing).
const VERSUS := {
	Unit.SPEARS: {Unit.RIDERS: 1.6},
	Unit.ARCHERS: {Unit.RIDERS: 0.7, Unit.LORD: 0.5},
	Unit.RIDERS: {Unit.ARCHERS: 1.35, Unit.MASONS: 1.6, Unit.SPEARS: 0.8},
}

## size: tiles. labour: what a yard works at by itself.
const BUILDS := {
	Build.KEEP: {"name": "Keep", "iron": 0, "food": 0, "work": 1, "hp": 4500.0, "size": Vector2i(5, 5), "dps": 65.0, "range": 26.0,
		"tip": "Your seat. Shoots at attackers and brings in a little iron and food."},
	Build.MINE: {"name": "Mine", "iron": 60, "food": 150, "work": 150, "hp": 420.0, "size": Vector2i(2, 2), "dps": 0.0, "range": 0.0,
		"tip": "On an ore vein. +1.5 iron a second, at once."},
	Build.FARM: {"name": "Farm", "iron": 100, "food": 0, "work": 150, "hp": 650.0, "size": Vector2i(3, 3), "dps": 0.0, "range": 0.0,
		"tip": "Ploughs a new field every 20 s, up to 8, best soil first. Give it room."},
	Build.YARD: {"name": "Muster Yard", "iron": 250, "food": 300, "work": 350, "hp": 1600.0, "size": Vector2i(4, 4), "dps": 0.0, "range": 0.0,
		"labour": 10.0, "tip": "Trains companies. Masons can help it work faster."},
	Build.TOWER: {"name": "Watchtower", "iron": 120, "food": 200, "work": 240, "hp": 1100.0, "size": Vector2i(2, 2), "dps": 40.0, "range": 24.0,
		"tip": "Archers on a platform. Guards a mine or a farm."},
}
const BUILDABLE := [Build.MINE, Build.FARM, Build.YARD, Build.TOWER]
const TRAINABLE := [Unit.SPEARS, Unit.ARCHERS, Unit.RIDERS, Unit.MASONS]

const START_IRON := 600.0
const START_FOOD := 1200.0
const IRON_CAP := 2000.0
const FOOD_CAP := 6000.0
const KEEP_IRON := 0.5
const KEEP_FOOD := 5.0
const MINE_IRON := 1.5

## Farms.
const FIELD_TIME := 20.0
const FIELD_MAX := 8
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
const CHARGE_RUN := 9.0             # metres at a run before a charge counts
const CHARGE_HIT := 70.0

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

static func versus(a: int, b: int) -> float:
	return float((VERSUS.get(a, {}) as Dictionary).get(b, 1.0))

static func is_soldier(type: int) -> bool:
	return type >= Unit.SPEARS
