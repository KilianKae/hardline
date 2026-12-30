class_name BeltData
extends RefCounted
## Beltline's numbers: items, buildings, bots. Everything the sim uses is a
## whole number (a tile is U sub-units wide, a second is TPS ticks), so every
## peer computes the same war from the same commands (see belt_sim.gd).

const TPS := 20
const DT := 1.0 / TPS
## Sub-units per tile.
const U := 256

const BLUE := 0
const RED := 1
const TEAM_NAMES := ["BLUE", "RED"]
const TEAM_COLORS := [Color("#46aaff"), Color("#ff5f4d")]

# Directions: right, down, left, up.
const DX := [1, 0, -1, 0]
const DY := [0, 1, 0, -1]

enum Item { IRON_ORE, COPPER_ORE, IRON, COPPER, AMMO }
const ITEMS := 5
const ITEM_NAMES := ["iron ore", "copper ore", "iron plates", "copper plates", "ammo"]
const ITEM_COLORS := [Color("#7f95ab"), Color("#c9793f"), Color("#d5e0ea"), Color("#ffa35c"), Color("#ffe14d")]
## What an item is worth to the core, in halves of a build metal.
const ITEM_VALUE := [1, 1, 2, 2, 2]

enum K { CORE, BELT, SPLITTER, JUNCTION, MINER, SMELTER, PRESS, FACTORY, TURRET, TESLA, WALL, MAGNET }
const KINDS := 12
const SIZE := [3, 1, 1, 1, 2, 2, 2, 3, 1, 2, 1, 1]
const COST := [0, 2, 6, 6, 60, 80, 80, 200, 80, 180, 12, 90]
const HP := [3000, 30, 40, 40, 160, 220, 200, 420, 240, 320, 420, 140]
const NAMES := ["CORE", "BELT", "SPLITTER", "CROSSING", "MINER", "SMELTER", "AMMO PRESS", "BOT FACTORY", "GUN TOWER", "ARC TOWER", "WALL", "MAGNET"]
const ABOUT := [
	"Plates that reach it become build metal. Lose it and you lose the war.",
	"Drag from machine to machine: it finds its own way and crosses other belts.",
	"Shares what comes in between every side it can. Tap a running belt with it.",
	"Two belts cross here without mixing.",
	"Digs the ore under it and drops it on any belt beside it.",
	"Turns ore into plates. A belt must lead away from it.",
	"Turns iron plates into ammo for GUN TOWERS.",
	"Turns plates into battle bots. R picks which.",
	"Shoots bots and drones. Needs AMMO by belt (comes with a little).",
	"Zaps three bots at once, armour or not. Runs on COPPER PLATES.",
	"Holds bots up while your towers work.",
	"Pulls in scrap within 5 tiles, so nobody has to fetch it.",
]

const BELT_SPEED := 32          # sub-units a tick: 2.5 tiles a second
const BELT_GAP := 64            # four items to a tile
const MINE_WORK := 80           # ore cells x ticks for one ore (4 cells: one a second)
const SMELT_TICKS := 5
const PRESS_TICKS := 10
const IN_CAP := 8
const OUT_CAP := 4
const AMMO_SHOTS := 8
const TURRET_SHOTS := 48
const TURRET_START := 24
const TESLA_ZAPS := 3
const TESLA_CAP := 18
const TESLA_START := 6

# Bots.
enum B { RUNNER, GUNNER, CRUSHER }
const BOTS := 3
const BOT_NAMES := ["RUNNER", "GUNNER", "CRUSHER"]
const BOT_ABOUT := ["Fast and cheap. Swarms.", "Shoots from 5 tiles.", "Slow, armoured, flattens buildings."]
const BOT_IRON := [4, 3, 10]
const BOT_COPPER := [0, 3, 6]
const BOT_TICKS := [50, 90, 220]
const BOT_HP := [48, 85, 430]
const BOT_SPEED := [33, 24, 15]
const BOT_RANGE := [410, 1280, 560]
const BOT_DMG := [6, 9, 46]
const BOT_CD := [8, 12, 30]
const BOT_ARMOR := [0, 0, 3]
## Damage to buildings, in quarters (4 = the same).
const BOT_SIEGE := [4, 4, 8]
const BOT_R := [70, 80, 120]
const TEAM_CAP := 60

# Towers: range (sub-units), damage, ticks between shots.
const TURRET_RANGE := 1664
const TURRET_DMG := 9
const TURRET_CD := 5
const TESLA_RANGE := 1344
const TESLA_DMG := 26
const TESLA_CD := 24
const CORE_RANGE := 1792
const CORE_DMG := 12
const CORE_CD := 8

# The builder drone.
const DRONE_SPEED := 105
const DRONE_HP := 120
const DRONE_RANGE := 1024
const DRONE_DMG := 8
const DRONE_CD := 9
const DRONE_DOWN := 100         # ticks until it is back
const PICK_R := 400
const MAGNET_R := 1280
const REPAIR_R := 768
const REPAIR_HP := 10
const REACH := 15               # tiles from your drone you can build at

const START_METAL := 420
const TRICKLE := 20             # ticks per free metal
const SCRAP_TICKS := 2400
const OVERDRIVE := 8400         # tick 7:00: bots hit harder from here on
const TIME_LIMIT := 18000       # 15:00: the healthier core wins, then who razed and killed more
const REFUND := 3               # quarters of the cost back

## Bots' damage in percent: from OVERDRIVE on it climbs by half every 90
## seconds, so no wall of towers holds for ever.
static func fury(tick: int) -> int:
	return 100 if tick < OVERDRIVE else 150 + (tick - OVERDRIVE) / 1800 * 50

## The metal a dead bot drops: twice what its plates would have earned.
static func bot_value(kind: int) -> int:
	return (int(BOT_IRON[kind]) + int(BOT_COPPER[kind])) * 2

static func solid(kind: int) -> bool:
	return kind != K.BELT and kind != K.JUNCTION and kind != K.SPLITTER

static func is_line(kind: int) -> bool:
	return kind == K.BELT or kind == K.JUNCTION or kind == K.SPLITTER

static func opposite(d: int) -> int:
	return (d + 2) & 3
