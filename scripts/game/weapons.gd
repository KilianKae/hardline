class_name Weapons
extends RefCounted
## Weapon table, shared by every peer. The host only trusts its own copy
## (damage, rate, pellets, speed, range), never numbers a client sends.
##
## Every gun fires visible projectiles (scripts/game/projectiles.gd): fast
## bullets whose hits the shooter reports and the host validates, or slow
## missiles (rocket, launcher grenade, scripts/game/missile.gd) whose impact
## the host decides. Ids are fixed (DESIGN.md); per-weapon arrays anywhere in
## the code have COUNT entries.

const PISTOL := 0
const SMG := 1
const SHOTGUN := 2
const RIFLE := 3  ## shown as SNIPER
const BURST := 4
const LAUNCHER := 5
const ROCKET := 6
const COUNT := 7
## Kill-feed sources that are not guns.
const GRENADE := 100
const BARREL := 101
const DASH := 102

## Seconds between the rounds of a burst.
const BURST_GAP := 0.07
## Sniper: hold this long (laser shown to everyone), then it fires.
const CHARGE_TIME := 0.35
## Movement while charging the sniper.
const CHARGE_SLOW := 0.5

## Per weapon: `rate` is the cooldown after a trigger pull (after the last
## round of a burst); `speed` px/s; `range` px a bullet flies; `length` the
## muzzle's distance from the player's centre; `size` and `trail` (seconds of
## flight shown behind it) style the bullet. Missiles carry `fuse`, `radius`,
## `edge` (damage at the blast edge), `self` (share the shooter takes) and
## optionally `contact` (px beyond a player's radius that bursts it on the
## host, default Missile.CONTACT).
const DEFS := [
	{"name": "PISTOL", "short": "PISTOL", "sprite": "gun_pistol", "item": "item_pistol", "sound": "shot_pistol",
		"damage": 20, "rate": 0.32, "pellets": 1, "spread": 4.0, "range": 1000.0, "speed": 2200.0,
		"ammo": -1, "pickup": 0, "max": -1, "mag": 12, "reload": 1.0,
		"kick": 2.5, "length": 34.0, "slow": 1.0, "size": 1.0, "trail": 0.03},
	{"name": "SMG", "short": "SMG", "sprite": "gun_smg", "item": "item_smg", "sound": "shot_smg",
		"damage": 9, "rate": 0.075, "pellets": 1, "spread": 7.0, "range": 1000.0, "speed": 2000.0,
		"ammo": 0, "pickup": 90, "max": 180, "mag": 30, "reload": 1.6,
		"kick": 1.5, "length": 48.0, "slow": 0.95, "size": 0.85, "trail": 0.025,
		"falloff_from": 300.0, "falloff_to": 600.0, "falloff_min": 0.6},
	{"name": "SHOTGUN", "short": "SHOTGUN", "sprite": "gun_shotgun", "item": "item_shotgun", "sound": "shot_shotgun",
		"damage": 12, "rate": 0.9, "pellets": 9, "spread": 22.0, "range": 650.0, "speed": 1800.0,
		"ammo": 0, "pickup": 14, "max": 28, "mag": 6, "reload": 2.1,
		"kick": 7.0, "length": 58.0, "slow": 0.9, "size": 0.75, "trail": 0.02,
		"falloff_from": 150.0, "falloff_to": 400.0, "falloff_min": 0.5},
	{"name": "SNIPER", "short": "SNIPER", "sprite": "gun_rifle", "item": "item_rifle", "sound": "shot_rifle",
		"damage": 95, "rate": 1.1, "pellets": 1, "spread": 0.3, "range": 2600.0, "speed": 4200.0,
		"ammo": 0, "pickup": 8, "max": 16, "mag": 4, "reload": 1.9, "charge": CHARGE_TIME,
		"kick": 9.0, "length": 74.0, "slow": 0.85, "size": 1.6, "trail": 0.05},
	{"name": "BURST RIFLE", "short": "BURST", "sprite": "gun_burst", "item": "item_burst", "sound": "shot_burst",
		"damage": 16, "rate": 0.45, "pellets": 1, "spread": 3.0, "range": 1500.0, "speed": 2400.0,
		"ammo": 0, "pickup": 48, "max": 96, "mag": 24, "reload": 1.7, "burst": 3,
		"kick": 3.0, "length": 63.0, "slow": 0.92, "size": 1.0, "trail": 0.03},
	{"name": "GRENADE LAUNCHER", "short": "LAUNCHER", "sprite": "gun_launcher", "item": "item_launcher",
		"sound": "shot_launcher",
		"damage": 70, "rate": 0.6, "pellets": 1, "spread": 1.0, "range": 900.0, "speed": 900.0,
		"ammo": 0, "pickup": 8, "max": 16, "mag": 4, "reload": 2.0,
		"kick": 6.0, "length": 56.0, "slow": 0.88, "missile": true,
		"fuse": 1.0, "radius": 130.0, "edge": 20, "self": 0.6, "drag": 1.2, "bounce": 0.6},
	{"name": "ROCKET LAUNCHER", "short": "ROCKET", "sprite": "gun_rocket", "item": "item_rocket", "sound": "shot_rocket",
		"damage": 120, "rate": 0.8, "pellets": 1, "spread": 0.0, "range": 2800.0, "speed": 950.0,
		"ammo": 0, "pickup": 4, "max": 0, "mag": 4, "reload": 0.0, "power": true,
		"kick": 10.0, "length": 66.0, "slow": 0.8, "missile": true,
		"fuse": 4.0, "radius": 160.0, "edge": 50, "self": 0.5, "contact": 60.0},
]

const GRENADE_START := 1
const GRENADE_MAX := 3
const GRENADE_FUSE := 1.5
const GRENADE_RADIUS := 170.0
const GRENADE_DAMAGE := 95
const GRENADE_THROW_SPEED := 820.0
const BARREL_RADIUS := 160.0
const BARREL_DAMAGE := 85

## EXPLODE kinds: what blew up.
const BLAST_GRENADE := 0
const BLAST_BARREL := 1
const BLAST_ROCKET := 2
const BLAST_LAUNCHER := 3

static func def(id: int) -> Dictionary:
	return DEFS[clampi(id, 0, COUNT - 1)]

static func valid_id(id: int) -> bool:
	return id >= 0 and id < COUNT

## A COUNT-sized array filled with `value` (per-weapon timers, buckets).
static func per_weapon(value: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(COUNT)
	a.fill(value)
	return a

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

## A slow, host-simulated projectile (rocket, launcher grenade).
static func is_missile(id: int) -> bool:
	return valid_id(id) and bool(def(id).get("missile", false))

## Rounds per trigger pull.
static func burst(id: int) -> int:
	return int(def(id).get("burst", 1))

## Seconds the trigger must be held before the round leaves (sniper).
static func charge(id: int) -> float:
	return float(def(id).get("charge", 0.0))

## Longest a bullet of `id` can fly (s).
static func flight_time(id: int) -> float:
	var d := def(id)
	if is_missile(id):
		return float(d.fuse)
	return float(d.range) / float(d.speed)

## Damage of one pellet that flew `dist` px (shotgun falloff).
static func damage_at(id: int, dist: float) -> int:
	var d := def(id)
	var dmg := float(d.damage)
	if d.has("falloff_from"):
		var k := clampf((dist - float(d.falloff_from)) / (float(d.falloff_to) - float(d.falloff_from)), 0.0, 1.0)
		dmg *= lerpf(1.0, float(d.falloff_min), k)
	return maxi(1, roundi(dmg))

## Host rate limit: a bucket of rounds refilled at the weapon's long-run
## rate (bursts count as their average round interval).
static func round_interval(id: int) -> float:
	var n := burst(id)
	return (float(def(id).rate) + (n - 1) * BURST_GAP) / n

static func bucket_size(id: int) -> float:
	return maxf(3.0, burst(id) + 1.0)

## Blast rules per EXPLODE kind: [kill-feed source, edge damage, self share].
static func blast(kind: int) -> Array:
	match kind:
		BLAST_ROCKET: return [ROCKET, int(DEFS[ROCKET].edge), float(DEFS[ROCKET].self)]
		BLAST_LAUNCHER: return [LAUNCHER, int(DEFS[LAUNCHER].edge), float(DEFS[LAUNCHER].self)]
		BLAST_BARREL: return [BARREL, 8, 0.6]
	return [GRENADE, 8, 0.6]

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
