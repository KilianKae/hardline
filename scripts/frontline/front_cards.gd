class_name FrontCards
extends RefCounted
## Pure Gwent-style fantasy card definitions for Frontline (NO Mana — play any
## 1 card per turn, or Pass!). 4 balanced decks (Suns, Tides, Leaves, Stars),
## 16 cards per deck (7 Core x2 + 2 unique Aces).
##
## Power budget baseline (1 card ≈ 6-7 net Power value; Aces ≈ 9-10 value):
##   All card descriptions use plain English with 6 intuitive abilities:
##   STRIKE (deal dmg) · SHIELD (blocks 1st hit) · RALLY (boost row) ·
##   SPY (plays on enemy side, draw 2) · KEEP (stays next round) · WEATHER.

enum Faction { ORDNANCE, OPTICS, VANGUARD, BASTION }
enum Kind { UNIT, SPELL, HEX }
enum Row { FRONT, BACK, ANY }
enum Tgt { NONE, RIVAL_UNIT, RIVAL_FRONT, RIVAL_ROW, ALLY_UNIT, OWN_ROW, RIVAL_SEAT }
enum Hex { NONE, NAPALM, EMP, HASTE, FORTIFY }

enum Op {
	DEPLOY,
	DEPLOY_SPY,
	STRIKE,
	STRIKE_ROW,
	STRIKE_SPLASH,
	DOUBLE_ALLY,
	DRAW,
	BOUNCE_OR_STRIKE,
	SET_HEX,
	MARK,
	BLACKOUT,
	STEAL_WEAK,
	SUMMON_TOKEN,
	RALLY,
	BUFF_SHIELD_ALLY,
	BOUNTY,
	REVIVE,
	SHIELD_ROW,
}

const FACTION_NAMES := ["SUNS", "TIDES", "LEAVES", "STARS"]
const FACTION_SUBS := [
	"Fire, Knights & Direct Damage",
	"Frost, Spies & Board Control",
	"Beasts, Swarm & Row Buffs",
	"Paladins, Shields & Carryover",
]
const FACTION_COLORS := [
	Color("#e2512b"),  # Suns
	Color("#2577d8"),  # Tides
	Color("#1e9a52"),  # Leaves
	Color("#c98a00"),  # Stars
]
const FACTION_LIGHTS := [
	Color("#ffd9c9"),
	Color("#d3e6ff"),
	Color("#d0f2dc"),
	Color("#fff0b8"),
]
const FACTION_DARKS := [
	Color("#9c2e12"),
	Color("#164c92"),
	Color("#126536"),
	Color("#8a5d00"),
]

const HEX_NAMES := ["", "WILDFIRE", "BLIZZARD", "WILD BLOOM", "SANCTUARY"]
const HEX_DESCS := [
	"",
	"Deals 1 dmg to strongest unit here each turn",
	"Chills all units here (-2 Power, min 1)",
	"Every unit played here gets +1 Power",
	"Shielded units here get +1 Power",
]
const HEX_COLORS := [
	Color.TRANSPARENT,
	Color("#e2512b"),
	Color("#2577d8"),
	Color("#1e9a52"),
	Color("#c98a00"),
]

const KEYWORD_HELP := {
	"STRIKE": "Damages an enemy unit. You pick the target.",
	"SHIELD": "Blocks the first hit or destroy effect.",
	"RALLY": "Boosts the Power of your allies in Front.",
	"SPY": "Plays onto the enemy board so you draw 2 cards!",
	"KEEP": "Stays on the board into the next round.",
	"WEATHER": "Enchants a row for the rest of this round.",
	"SWARM": "Summons extra allies or grows with Front allies.",
	"GROWS": "Gains +1 Power at the end of every turn.",
	"SCORCH": "Destroys the strongest unshielded unit on the table, even yours!",
	"REVIVE": "Brings back your strongest unit from discard.",
	"BOOST": "Increases a friendly unit's Power.",
	"CLEAR": "Ends Blizzard and Wildfire on you, and Bloom and Sanctuary on rivals.",
	"STEAL": "Takes control of an enemy unit (5 Power or less).",
	"EXPLODE": "Deals 3 damage to enemy Front when destroyed or at round end.",
	"TURRET": "Deals 1 damage to a random enemy every turn.",
}

# Stable card IDs.
const C_BREACHER := 0
const C_BARREL := 1
const C_SHOTGUNNER := 2
const C_FRAG := 3
const C_FLAK_TURRET := 4
const C_NAPALM := 5
const C_DEMOLITIONIST := 6
const C_ROCKET_TROOPER := 7
const C_OVERCHARGE := 8

const C_RECON_DRONE := 10
const C_JAMMER := 11
const C_LASER_SNIPER := 12
const C_TELEPORTER := 13
const C_EMP_PULSE := 14
const C_HOLO_DECOY := 15
const C_SPOTTER := 16
const C_BLACKOUT := 17
const C_GHOST_OP := 18

const C_SMG_RUNNER := 20
const C_JUMP_SQUAD := 21
const C_FIELD_MEDIC := 22
const C_SUPPLY_CRATE := 23
const C_BURST_TROOPER := 24
const C_HASTE_PAD := 25
const C_SQUAD_CAPTAIN := 26
const C_DROP_POD := 27
const C_HILL_COMMANDER := 28

const C_RIOT_GUARD := 30
const C_BUNKER_WALL := 31
const C_ARMOR_TECH := 32
const C_BOUNTY := 33
const C_REPAIR_BAY := 34
const C_HEAVY_GUNNER := 35
const C_FORTIFY := 36
const C_JUGGERNAUT := 37
const C_AEGIS_CORE := 38

const C_TROOPER_TOKEN := 90

## A Conquest upgrade is a card of its own: the same id plus UP, one step stronger.
const UP := 100
const UP_POWER := 2
## What else changes on upgraded cards that leave no unit: [op field, value, new text].
const UP_SPELLS := {
	C_FRAG: ["dmg", 4, "Deal 4 to up to 3 enemies in one row."],
	C_OVERCHARGE: ["cap", 12, "Double an ally's Power (max +12)."],
	C_TELEPORTER: ["dmg", 6, "Deal 6 to an enemy."],
	C_BLACKOUT: ["dmg", 3, "Clear Weather against you. Deal 3 to 3 in a row."],
	C_DROP_POD: ["power", 4, "Summons three 4-Power Sprouts!"],
	C_FORTIFY: ["count", 4, "Shield 4 allies in a row (+1 while Shielded)."],
}

static var _defs: Dictionary = {}

## The card an upgraded one came from; any other card is its own.
static func base(id: int) -> int:
	return id - UP if id >= UP else id

static func can_upgrade(id: int) -> bool:
	return get_card(id + UP).size() > 0

static func _ensure() -> void:
	if not _defs.is_empty():
		return
	var list := [
		# --- SUNS (Fire, Knights & Direct Damage) ---
		_c(C_BREACHER, Faction.ORDNANCE, "Flame Squire", 0, Kind.UNIT, Row.FRONT, 5,
			Tgt.RIVAL_FRONT, false, ["STRIKE"], "Deals 2 to enemy Front.", "sword", [
				{"op": Op.DEPLOY, "row": Row.FRONT},
				{"op": Op.STRIKE, "dmg": 2, "scope": "front"},
			]),
		_c(C_BARREL, Faction.ORDNANCE, "Fire Imp", 0, Kind.UNIT, Row.FRONT, 5,
			Tgt.NONE, false, ["EXPLODE"], "When round ends: deal 3 to enemy Front.", "flame", [
				{"op": Op.DEPLOY, "row": Row.FRONT},
			]),
		_c(C_SHOTGUNNER, Faction.ORDNANCE, "Sun Knight", 0, Kind.UNIT, Row.FRONT, 6,
			Tgt.RIVAL_FRONT, false, ["STRIKE"], "Deals 2 to enemy Front.", "sword", [
				{"op": Op.DEPLOY, "row": Row.FRONT},
				{"op": Op.STRIKE, "dmg": 2, "scope": "front"},
			]),
		_c(C_FRAG, Faction.ORDNANCE, "Fireball", 0, Kind.SPELL, Row.ANY, 0,
			Tgt.RIVAL_ROW, false, ["STRIKE"], "Deal 3 to up to 3 enemies in one row.", "flame", [
				{"op": Op.STRIKE_ROW, "dmg": 3, "count": 3},
			]),
		_c(C_FLAK_TURRET, Faction.ORDNANCE, "Flame Tower", 0, Kind.UNIT, Row.BACK, 6,
			Tgt.NONE, false, ["TURRET"], "Every turn: deal 1 to a random enemy.", "tower", [
				{"op": Op.DEPLOY, "row": Row.BACK},
			]),
		_c(C_NAPALM, Faction.ORDNANCE, "Wildfire", 0, Kind.HEX, Row.ANY, 0,
			Tgt.RIVAL_ROW, false, ["WEATHER"], "Burn a row: -1 to its strongest each turn.", "wildfire", [
				{"op": Op.SET_HEX, "hex": Hex.NAPALM, "own": false},
			]),
		_c(C_DEMOLITIONIST, Faction.ORDNANCE, "Pyromancer", 0, Kind.UNIT, Row.BACK, 6,
			Tgt.RIVAL_UNIT, false, ["STRIKE"], "Deal 3 to an enemy. If it dies, +2.", "mage", [
				{"op": Op.DEPLOY, "row": Row.BACK},
				{"op": Op.STRIKE, "dmg": 3, "scope": "any", "on_kill_buff_self": 2},
			]),
		_c(C_ROCKET_TROOPER, Faction.ORDNANCE, "Sun Dragon", 0, Kind.UNIT, Row.BACK, 7,
			Tgt.RIVAL_UNIT, true, ["STRIKE"], "Deal 3 to an enemy and 1 to its row.", "dragon", [
				{"op": Op.DEPLOY, "row": Row.BACK},
				{"op": Op.STRIKE_SPLASH, "dmg": 3, "splash": 1},
			]),
		_c(C_OVERCHARGE, Faction.ORDNANCE, "Solar Fury", 0, Kind.SPELL, Row.ANY, 0,
			Tgt.ALLY_UNIT, true, ["BOOST"], "Double an ally's Power (max +7).", "bolt", [
				{"op": Op.DOUBLE_ALLY, "cap": 7},
			]),

		# --- TIDES (Frost, Spies & Board Control) ---
		_c(C_RECON_DRONE, Faction.OPTICS, "Raven Spy", 0, Kind.UNIT, Row.BACK, 5,
			Tgt.RIVAL_SEAT, false, ["SPY"], "Plays on enemy side. Draw 2 cards!", "raven", [
				{"op": Op.DEPLOY_SPY, "row": Row.BACK},
				{"op": Op.DRAW, "count": 2},
			]),
		_c(C_JAMMER, Faction.OPTICS, "Rune Guard", 0, Kind.UNIT, Row.BACK, 4,
			Tgt.NONE, false, ["SHIELD"], "Blocks 1st hit & cancels 1 enemy spell.", "ward", [
				{"op": Op.DEPLOY, "row": Row.BACK, "shield": true, "ward": true},
			]),
		_c(C_LASER_SNIPER, Faction.OPTICS, "Frost Mage", 0, Kind.UNIT, Row.BACK, 3,
			Tgt.RIVAL_UNIT, false, ["STRIKE"], "Deal 3 to an enemy.", "frost", [
				{"op": Op.DEPLOY, "row": Row.BACK},
				{"op": Op.STRIKE, "dmg": 3, "scope": "any"},
			]),
		_c(C_TELEPORTER, Faction.OPTICS, "Frostbolt", 0, Kind.SPELL, Row.ANY, 0,
			Tgt.RIVAL_UNIT, false, ["STRIKE"], "Deal 4 to an enemy.", "wave", [
				{"op": Op.STRIKE, "dmg": 4, "scope": "any"},
			]),
		_c(C_EMP_PULSE, Faction.OPTICS, "Blizzard", 0, Kind.HEX, Row.ANY, 0,
			Tgt.RIVAL_ROW, false, ["WEATHER"], "Chill an enemy row: all get -2 Power.", "frost", [
				{"op": Op.SET_HEX, "hex": Hex.EMP, "own": false},
			]),
		_c(C_HOLO_DECOY, Faction.OPTICS, "Ice Decoy", 0, Kind.UNIT, Row.FRONT, 3,
			Tgt.NONE, false, ["SHIELD"], "Blocks 1st hit. Draw 1 when gone.", "ward", [
				{"op": Op.DEPLOY, "row": Row.FRONT, "shield": true},
			]),
		_c(C_SPOTTER, Faction.OPTICS, "Hexer", 0, Kind.UNIT, Row.BACK, 4,
			Tgt.RIVAL_UNIT, false, ["STRIKE"], "Mark an enemy (+2 dmg from Strikes).", "eye", [
				{"op": Op.DEPLOY, "row": Row.BACK},
				{"op": Op.MARK},
			]),
		_c(C_BLACKOUT, Faction.OPTICS, "Eclipse", 0, Kind.SPELL, Row.ANY, 0,
			Tgt.RIVAL_ROW, true, ["CLEAR"], "Clear Weather against you. Deal 2 to 3 in a row.", "moon", [
				{"op": Op.BLACKOUT},
				{"op": Op.STRIKE_ROW, "dmg": 2, "count": 3},
			]),
		_c(C_GHOST_OP, Faction.OPTICS, "Phantom", 0, Kind.UNIT, Row.BACK, 4,
			Tgt.RIVAL_SEAT, true, ["STEAL"], "Plays on enemy (4): steal a ≤5 enemy!", "raven", [
				{"op": Op.DEPLOY_SPY, "row": Row.BACK},
				{"op": Op.STEAL_WEAK, "max_pwr": 5},
			]),

		# --- LEAVES (Beasts, Swarm & Row Buffs) ---
		_c(C_SMG_RUNNER, Faction.VANGUARD, "Wolf Pup", 0, Kind.UNIT, Row.FRONT, 5,
			Tgt.NONE, false, ["SWARM"], "+2 Power if you have a Front ally.", "wolf", [
				{"op": Op.DEPLOY, "row": Row.FRONT, "if_front_ally_buff": 2},
			]),
		_c(C_JUMP_SQUAD, Faction.VANGUARD, "Twin Scouts", 0, Kind.UNIT, Row.FRONT, 3,
			Tgt.NONE, false, ["SWARM"], "Summons a 3-Power Sprout beside it.", "wolf", [
				{"op": Op.DEPLOY, "row": Row.FRONT},
				{"op": Op.SUMMON_TOKEN, "row": Row.FRONT, "count": 1, "power": 3},
			]),
		_c(C_FIELD_MEDIC, Faction.VANGUARD, "Grove Healer", 0, Kind.UNIT, Row.BACK, 5,
			Tgt.NONE, false, ["RALLY"], "+1 Power to all allies in Front.", "leaf", [
				{"op": Op.DEPLOY, "row": Row.BACK},
				{"op": Op.RALLY, "row": Row.FRONT, "amount": 1, "exclude_self": false},
			]),
		_c(C_SUPPLY_CRATE, Faction.VANGUARD, "Acorn Cache", 0, Kind.UNIT, Row.BACK, 4,
			Tgt.NONE, false, ["BOOST"], "At round end: +2 to 2 random allies.", "acorn", [
				{"op": Op.DEPLOY, "row": Row.BACK},
			]),
		_c(C_BURST_TROOPER, Faction.VANGUARD, "Briar Ent", 0, Kind.UNIT, Row.FRONT, 4,
			Tgt.NONE, false, ["GROWS"], "Gains +1 Power every turn.", "tree", [
				{"op": Op.DEPLOY, "row": Row.FRONT},
			]),
		_c(C_HASTE_PAD, Faction.VANGUARD, "Wild Bloom", 0, Kind.HEX, Row.ANY, 0,
			Tgt.OWN_ROW, false, ["WEATHER"], "One of your rows: +1 to each unit played.", "leaf", [
				{"op": Op.SET_HEX, "hex": Hex.HASTE, "own": true},
			]),
		_c(C_SQUAD_CAPTAIN, Faction.VANGUARD, "Pack Alpha", 0, Kind.UNIT, Row.FRONT, 5,
			Tgt.NONE, false, ["RALLY"], "+1 Power to all other Front allies.", "crown", [
				{"op": Op.DEPLOY, "row": Row.FRONT},
				{"op": Op.RALLY, "row": Row.FRONT, "amount": 1, "exclude_self": true},
			]),
		_c(C_DROP_POD, Faction.VANGUARD, "Stampede", 0, Kind.SPELL, Row.FRONT, 0,
			Tgt.NONE, true, ["SWARM"], "Summons three 3-Power Sprouts!", "wolf", [
				{"op": Op.SUMMON_TOKEN, "row": Row.FRONT, "count": 3, "power": 3},
			]),
		_c(C_HILL_COMMANDER, Faction.VANGUARD, "Archdruid", 0, Kind.UNIT, Row.BACK, 5,
			Tgt.NONE, true, ["RALLY"], "Every turn: +1 to all Front allies.", "tree", [
				{"op": Op.DEPLOY, "row": Row.BACK},
			]),

		# --- STARS (Paladins, Shields & Carryover) ---
		_c(C_RIOT_GUARD, Faction.BASTION, "Shieldbearer", 0, Kind.UNIT, Row.FRONT, 5,
			Tgt.NONE, false, ["SHIELD"], "Blocks the first hit.", "shield", [
				{"op": Op.DEPLOY, "row": Row.FRONT, "shield": true},
			]),
		_c(C_BUNKER_WALL, Faction.BASTION, "Stone Keep", 0, Kind.UNIT, Row.FRONT, 4,
			Tgt.NONE, false, ["KEEP"], "Stays on board for the next round!", "tower", [
				{"op": Op.DEPLOY, "row": Row.FRONT, "carryover": true},
			]),
		_c(C_ARMOR_TECH, Faction.BASTION, "Armorer", 0, Kind.UNIT, Row.BACK, 4,
			Tgt.ALLY_UNIT, false, ["SHIELD"], "Give an ally Shield and +1.", "shield", [
				{"op": Op.DEPLOY, "row": Row.BACK},
				{"op": Op.BUFF_SHIELD_ALLY, "amount": 1},
			]),
		_c(C_BOUNTY, Faction.BASTION, "Royal Scorch", 0, Kind.SPELL, Row.ANY, 0,
			Tgt.NONE, false, ["SCORCH"], "Destroys strongest unshielded unit!", "crown", [
				{"op": Op.BOUNTY},
			]),
		_c(C_REPAIR_BAY, Faction.BASTION, "Resurrect", 0, Kind.SPELL, Row.FRONT, 0,
			Tgt.NONE, false, ["REVIVE"], "Revives strongest discarded unit.", "star", [
				{"op": Op.REVIVE, "row": Row.FRONT},
			]),
		_c(C_HEAVY_GUNNER, Faction.BASTION, "Royal Guard", 0, Kind.UNIT, Row.FRONT, 6,
			Tgt.RIVAL_FRONT, false, ["SHIELD"], "Blocks 1st hit & deals 2 to Front.", "shield", [
				{"op": Op.DEPLOY, "row": Row.FRONT, "shield": true},
				{"op": Op.STRIKE, "dmg": 2, "scope": "front"},
			]),
		_c(C_FORTIFY, Faction.BASTION, "Sanctuary", 0, Kind.HEX, Row.ANY, 0,
			Tgt.OWN_ROW, false, ["WEATHER"], "Shield 2 allies in a row (+1 while Shielded).", "star", [
				{"op": Op.SET_HEX, "hex": Hex.FORTIFY, "own": true},
				{"op": Op.SHIELD_ROW, "count": 2},
			]),
		_c(C_JUGGERNAUT, Faction.BASTION, "Star Titan", 0, Kind.UNIT, Row.FRONT, 7,
			Tgt.NONE, true, ["KEEP"], "Shield. Stays for the next round!", "titan", [
				{"op": Op.DEPLOY, "row": Row.FRONT, "shield": true, "carryover": true},
			]),
		_c(C_AEGIS_CORE, Faction.BASTION, "Crown Relic", 0, Kind.UNIT, Row.BACK, 5,
			Tgt.NONE, true, ["KEEP"], "Stays next round & keeps ally buffs!", "crown", [
				{"op": Op.DEPLOY, "row": Row.BACK, "carryover": true},
			]),

		# --- TOKEN ---
		_c(C_TROOPER_TOKEN, Faction.VANGUARD, "Sprout", 0, Kind.UNIT, Row.FRONT, 3,
			Tgt.NONE, false, ["SWARM"], "Summoned forest ally.", "leaf", []),
	]
	for d: Dictionary in list:
		_defs[int(d.id)] = d
		if int(d.id) == C_TROOPER_TOKEN or (int(d.kind) != Kind.UNIT and not UP_SPELLS.has(int(d.id))):
			continue
		var u: Dictionary = d.duplicate(true)
		u.id = int(d.id) + UP
		u.name = str(d.name) + "+"
		if int(d.kind) == Kind.UNIT:
			# Spies stand on the rival's side: there, weaker is better.
			u.power = int(d.power) + (-UP_POWER if int(d.target) == Tgt.RIVAL_SEAT else UP_POWER)
			u.desc = str(d.desc).replace("(4)", "(2)")
		else:
			var change: Array = UP_SPELLS[int(d.id)]
			u.desc = change[2]
			for op: Dictionary in u.ops:
				if op.has(change[0]):
					op[change[0]] = change[1]
		_defs[int(u.id)] = u

static func _c(id: int, faction: int, title: String, cost: int, kind: int, row: int,
		power: int, tgt: int, ace: bool, keywords: Array, desc: String, icon: String, ops: Array) -> Dictionary:
	return {
		"id": id, "faction": faction, "name": title, "cost": cost,
		"kind": kind, "row": row, "power": power, "target": tgt,
		"ace": ace, "keywords": keywords, "desc": desc, "icon": icon, "ops": ops,
	}

static func get_card(id: int) -> Dictionary:
	_ensure()
	return _defs.get(id, {})

static func all_ids() -> Array[int]:
	_ensure()
	var out: Array[int] = []
	for k in _defs.keys():
		if int(k) < 90:
			out.append(int(k))
	out.sort()
	return out

static func build_deck(faction: int) -> Array[int]:
	_ensure()
	var f := clampi(faction, 0, 3)
	var base := f * 10
	var out: Array[int] = []
	for i in range(7):
		out.append(base + i)
		out.append(base + i)
	out.append(base + 7)
	out.append(base + 8)
	return out

static func faction_color(faction: int) -> Color:
	return FACTION_COLORS[clampi(faction, 0, FACTION_COLORS.size() - 1)]

static func faction_light(faction: int) -> Color:
	return FACTION_LIGHTS[clampi(faction, 0, FACTION_LIGHTS.size() - 1)]

static func faction_dark(faction: int) -> Color:
	return FACTION_DARKS[clampi(faction, 0, FACTION_DARKS.size() - 1)]

static func faction_name(faction: int) -> String:
	return FACTION_NAMES[clampi(faction, 0, FACTION_NAMES.size() - 1)]
