class_name Weapons
extends RefCounted
## Weapon table, shared by every peer. The host only trusts its own copy
## (damage, rate, pellets, range), never numbers a client sends.

const PISTOL := 0
const SMG := 1
const SHOTGUN := 2
const RIFLE := 3
const COUNT := 4
## Kill-feed sources that are not guns.
const GRENADE := 100
const BARREL := 101
const DASH := 102

const DEFS := [
	{"name": "PISTOL", "sprite": "gun_pistol", "sound": "shot_pistol", "damage": 17, "rate": 0.26,
		"pellets": 1, "spread": 2.0, "range": 1400.0, "ammo": -1, "pickup": 0, "max": -1, "mag": 12, "reload": 1.0,
		"kick": 2.5, "length": 34.0, "shake": 2.0, "slow": 1.0},
	{"name": "SMG", "sprite": "gun_smg", "sound": "shot_smg", "damage": 9, "rate": 0.075,
		"pellets": 1, "spread": 7.0, "range": 1100.0, "ammo": 0, "pickup": 90, "max": 180, "mag": 30, "reload": 1.6,
		"kick": 1.5, "length": 48.0, "shake": 1.5, "slow": 0.95},
	{"name": "SHOTGUN", "sprite": "gun_shotgun", "sound": "shot_shotgun", "damage": 9, "rate": 0.85,
		"pellets": 9, "spread": 22.0, "range": 680.0, "ammo": 0, "pickup": 14, "max": 28, "mag": 6, "reload": 2.1,
		"kick": 7.0, "length": 58.0, "shake": 6.0, "slow": 0.9},
	{"name": "RIFLE", "sprite": "gun_rifle", "sound": "shot_rifle", "damage": 60, "rate": 1.05,
		"pellets": 1, "spread": 0.4, "range": 2600.0, "ammo": 0, "pickup": 8, "max": 16, "mag": 4, "reload": 1.9,
		"kick": 9.0, "length": 72.0, "shake": 5.0, "slow": 0.85},
]

const GRENADE_START := 1
const GRENADE_MAX := 3
const GRENADE_FUSE := 1.8
const GRENADE_RADIUS := 170.0
const GRENADE_DAMAGE := 95
const GRENADE_THROW_SPEED := 820.0
const BARREL_RADIUS := 160.0
const BARREL_DAMAGE := 85

static func def(id: int) -> Dictionary:
	return DEFS[clampi(id, 0, COUNT - 1)]

static func valid_id(id: int) -> bool:
	return id >= 0 and id < COUNT

static func start_ammo() -> PackedInt32Array:
	var a := PackedInt32Array()
	a.resize(COUNT)
	for i in range(COUNT):
		a[i] = int(DEFS[i].ammo)
	return a

## Rounds loaded at spawn: a full pistol magazine, nothing else.
static func start_clips() -> PackedInt32Array:
	var c := PackedInt32Array()
	c.resize(COUNT)
	c[PISTOL] = int(DEFS[PISTOL].mag)
	return c

## Ammo model, shared by the client (prediction) and the host (authority):
## `clip` is the loaded magazine, `reserve` the carried rounds (-1 = endless).
static func owns(clip: int, reserve: int) -> bool:
	return clip > 0 or reserve != 0

## Rounds a reload moves from reserve into the magazine.
static func reload_amount(w: int, clip: int, reserve: int) -> int:
	var need := maxi(0, int(def(w).mag) - clip)
	return need if reserve < 0 else mini(need, reserve)

## A weapon pickup: an unowned gun arrives loaded, the rest goes to reserve.
## Returns the new (clip, reserve), or (-1, -1) when the gun is full.
static func give(w: int, clip: int, reserve: int) -> Vector2i:
	var d := def(w)
	var owned := owns(clip, reserve)
	if owned and (reserve < 0 or reserve >= int(d.max)):
		return Vector2i(-1, -1)
	var amount := int(d.pickup)
	if not owned:
		clip = mini(int(d.mag), amount)
		amount -= clip
		reserve = 0
	return Vector2i(clip, mini(int(d.max), reserve + amount))

static func source_name(id: int) -> String:
	match id:
		GRENADE: return "GRENADE"
		BARREL: return "BARREL"
		DASH: return "DASH"
	if valid_id(id):
		return str(def(id).name)
	return "?"
