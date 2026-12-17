class_name ModeGun
extends GameMode
## Gun Game: every player holds exactly the gun of their tier, with endless
## reserve. Each kill moves the killer up a tier (its new gun arrives at
## once through LOADOUT, whose last field names the gun to hold); a kill
## with the final gun wins (hand grenades and barrels do not count there);
## a suicide demotes one tier. Weapon pickups are off, the fog of war is off
## and respawns take RESPAWN seconds.

## One lap of the ladder: SMG, burst rifle, shotgun, sniper, grenade
## launcher, pistol (Weapons ids). Players go round it LAPS times, then the
## rocket launcher (FINAL) decides: every kill is a new gun, and a match with
## eight players lasts about three minutes (docs/research/balance_notes.md).
const LAP := [1, 4, 2, 3, 5, 0]
const LAPS := 3
const FINAL := 6
const RESPAWN := 2.0
## Seconds the host still honours the previous gun after a change of tier
## (shots and reloads the owner sent before its new gun arrived).
const GRACE := 1.0

var weapons := PackedInt32Array()
var tiers := {}  # id -> tier index into `weapons`
var winner_id := -1
var _grace := {}  # id -> [weapon, until, life]

## The tier guns of this build: LAP, LAPS times, then FINAL (ids this
## build does not have are skipped).
static func tier_weapons() -> PackedInt32Array:
	var out := PackedInt32Array()
	for _lap in range(LAPS):
		for w: int in LAP:
			if Weapons.valid_id(w):
				out.append(w)
	if Weapons.valid_id(FINAL):
		out.append(FINAL)
	return out

func _setup() -> void:
	id = "gun"
	weapons = tier_weapons()
	server.arena.set("fog_enabled", false)

func score_limit() -> int:
	return weapons.size()

func respawn_delay() -> float:
	return RESPAWN

func score(rec: MatchServer.Rec) -> int:
	return int(tiers.get(rec.id, 0))

## A gun on the floor (MapData pickup letters, the power weapon pad too).
static func weapon_pickup(kind: String) -> bool:
	return Pickup.WEAPON.has(kind) or (kind.length() == 1 and "msrbnP".contains(kind))

## Health, armor and grenades only.
func allows_pickup(kind: String) -> bool:
	return not weapon_pickup(kind)

func goal_reached() -> bool:
	return winner_id >= 0

func weapon_of(pid: int) -> int:
	return weapons[clampi(int(tiers.get(pid, 0)), 0, weapons.size() - 1)]

func on_join(rec: MatchServer.Rec) -> void:
	super(rec)
	tiers[rec.id] = 0

func on_leave(pid: int) -> void:
	super(pid)
	tiers.erase(pid)
	_grace.erase(pid)

func on_respawn(rec: MatchServer.Rec) -> void:
	super(rec)
	_arm(rec, Weapons.PISTOL)  # the owner holds its spawn pistol until the loadout lands

func loadout(rec: MatchServer.Rec) -> Array:
	var w := weapon_of(rec.id)
	var ammo := PackedInt32Array()
	ammo.resize(rec.ammo.size())
	var clip := PackedInt32Array()
	clip.resize(rec.clip.size())
	ammo[w] = -1
	clip[w] = int(Weapons.def(w).mag)
	return [Proto.LOADOUT, ammo, clip, rec.grenades, w]

func _reset_mode() -> void:
	winner_id = -1
	_grace.clear()
	for pid: int in tiers:
		tiers[pid] = 0

func _tick_mode(_delta: float, t: float) -> void:
	for pid: int in _grace.keys():
		var g: Array = _grace[pid]
		if t < float(g[1]):
			continue
		_grace.erase(pid)
		var rec: MatchServer.Rec = server.players.get(pid)
		var w: int = g[0]
		if rec != null and rec.life == int(g[2]) and w != weapon_of(pid):
			rec.clip[w] = 0
			rec.ammo[w] = 0

func _on_scored(victim: MatchServer.Rec, killer: MatchServer.Rec, source: int, _delta: int) -> void:
	if killer == victim:
		var down := score(victim) - 1
		if down >= 0:
			tiers[victim.id] = down
			Net.broadcast([Proto.MODE_EVENT, ME_DEMOTED, victim.id, down])
		return
	var tier := score(killer)
	if tier >= weapons.size() - 1:
		if source != Weapons.GRENADE and source != Weapons.BARREL and winner_id < 0:
			winner_id = killer.id
			end_reason = "final weapon"
		return
	tiers[killer.id] = tier + 1
	Net.broadcast([Proto.MODE_EVENT, ME_LEVEL_UP, killer.id, tier + 1])
	if killer.alive:
		_arm(killer, killer.weapon)
		Net.send_to(killer.id, loadout(killer))

func _winner() -> int:
	return winner_id if winner_id >= 0 else super()

## Hands `rec` its tier gun (loaded, endless reserve), and keeps `previous`
## (the gun the owner still holds) valid on the host for GRACE seconds.
func _arm(rec: MatchServer.Rec, previous: int) -> void:
	var w := weapon_of(rec.id)
	var valid_prev := previous != w and previous >= 0 and previous < rec.clip.size()
	var keep_clip: int = rec.clip[previous] if valid_prev else 0
	var keep_ammo: int = rec.ammo[previous] if valid_prev else 0
	for i in range(rec.ammo.size()):
		rec.ammo[i] = 0
		rec.clip[i] = 0
	rec.ammo[w] = -1
	rec.clip[w] = int(Weapons.def(w).mag)
	rec.weapon = w
	if valid_prev:
		rec.clip[previous] = keep_clip
		rec.ammo[previous] = keep_ammo
		_grace[rec.id] = [previous, MatchServer.now() + GRACE, rec.life]
	else:
		_grace.erase(rec.id)

func _state(d: Dictionary) -> void:
	d["tiers"] = tiers.duplicate()
	d["weapons"] = weapons

func _summary() -> String:
	return "tiers=%s frags=%s" % [_scores(score), _scores(func(r: MatchServer.Rec) -> int: return r.kills)]
