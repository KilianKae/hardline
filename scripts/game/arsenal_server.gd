class_name ArsenalServer
extends RefCounted
## Host-only authority for the arsenal, driven by MatchServer (messages and
## its tick). Like the rest of the host it trusts no number a client sends:
##
## - **Shots** (Proto.SHOT): life, weapon, pellet count and spread, origin
##   near the player and not through a wall, a per-weapon rate bucket, the
##   magazine, and for the sniper a charge the host saw in the STATE flags.
##   A bullet shot is recorded (time, origin, angles, used pellets, damage
##   multiplier) and relayed as SHOT_FX; a missile (rocket, launcher grenade)
##   is flown here and its SHOT_FX names it for the EXPLODE.
## - **Bullet hits** (Proto.HIT, the shooter's own simulation): the recorded
##   shot must exist, the pellet be unused and not expired, the hit point lie
##   on the pellet's line at a distance its speed could cover in the time
##   since the shot (with slack for latency), walls must not stand between
##   origin and hit, and the target's position history (last second) must
##   pass near the hit point, which also says when the shooter saw it there.
##   Then spawn shields and dash i-frames may still turn it away ("blocked",
##   not a rejection: honest shooters see others dodge).
## - **Missiles**: the same deterministic flight as every peer's Missile; the
##   host alone decides impact (walls and props by its physics, players by
##   its positions with a generous radius) and broadcasts EXPLODE.
## - **Spawn shield** (1.5 s after a respawn, ends when the player fires),
##   **dash i-frames** (first 0.12 s from a FLAG_DASH rising edge, at most
##   once per dash cooldown), **power-ups** (U pads) and the **power weapon**
##   (P pad: the rocket launcher), with PAD/POWER events for every peer and a
##   catch-up for players who join later.

const LINE_SLACK := 6.0
const HIT_SLACK := 30.0
## A hit may come this much sooner than the bullet's speed allows (s, px):
## the shot and its hit travel separately, jitter and resends bunch them.
const TIME_SLACK := 0.3
const DIST_SLACK := 64.0
## Hits on a shot older than its flight time plus this are refused (s).
const EXPIRE_SLACK := 1.5
## The shooter saw targets up to this long before the shot reached the host
## (interpolation delay + latency, s).
const HISTORY_BACK := 0.8
## Pellet angles may spread this much more than the weapon's spread.
const SPREAD_SLACK := 1.3
const SPAWN_SHIELD := 1.5
const IFRAME := 0.12
## Tolerance around the i-frame window on the target's history times (s).
const IFRAME_EARLY := 0.04
const IFRAME_LATE := 0.05
## A sniper shot needs a charge seen this recently (s) that lasted this
## share of the charge time (lost or late states).
const CHARGE_RECENT := 0.5
const CHARGE_SHARE := 0.4
## The charge is measured in the client's own time, from the STATE sequence
## numbers (30 a second), not from when the states arrived: on a jittery link
## the first charged states come late or out of order (on_late_state may move
## the start back this many states), and the shot (reliable) can overtake the
## last ones, so up to CHARGE_TAIL seconds since the last charged state count
## too. QA net koth-sim250 refused an honest shot under the arrival clock.
const CHARGE_LATE_STATES := 4
const CHARGE_TAIL := 0.12
## Haste keeps the larger movement budget this long after it ends (s).
const HASTE_GRACE := 0.6
## Missile ids sit above hand grenade ids (both name EXPLODEs).
const MISSILE_GID0 := 1000000

class Shot:
	var life := 0
	var weapon := 0
	var t := 0.0
	var origin := Vector2.ZERO
	var angles := PackedFloat32Array()
	var used := PackedByteArray()
	var mult := 1.0

## Per-player arsenal state.
class Arms:
	var tokens := PackedFloat32Array()
	var token_time := Weapons.per_weapon(0.0)
	var shots := {}  # shot id -> Shot
	var charge_since := -10.0
	var charge_seen := -10.0
	var charge_since_seq := 0  # first charged STATE seq of the current charge
	var charge_seen_seq := 0  # latest charged STATE seq
	var dash_rises: Array[float] = []
	var prev_flags := 0
	var life := -1
	var alive := false
	var shield_until := 0.0
	var power := -1
	var power_until := 0.0
	var overshield := 0.0
	var haste_until := -10.0

	func _init() -> void:
		refill()

	func refill() -> void:
		tokens = PackedFloat32Array()
		for w in range(Weapons.COUNT):
			tokens.append(ArsenalServer.bucket(w))

class Flight:
	var gid := 0
	var shooter := 0
	var weapon := 0
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var age := 0.0
	var mult := 1.0

## A pad slot: the power weapon (P pads) or the power-up (U pads).
class Slot:
	var pads: Array[Vector2] = []
	var pad := -1
	var item := -1
	var ready := false
	## Host time it spawns; -1 while none is due.
	var due := -1.0
	## Due, but a rocket launcher is still held: the countdown starts once
	## nobody has rockets left.
	var waiting := false

var server: MatchServer
var arena: Node
## Hits turned away by a spawn shield or dash i-frames (not rejections).
var blocked := 0
## Hits on shots the host never accepted (the shooter died first...).
var ignored := 0
## Bullet hits reported on a teammate (owners' bullets pass through them, so
## only a team change mid-flight explains one): dropped, test counter.
var friendly := 0
## Rounds that bunch up in transit (jitter on the ordered channel, a resend
## after a lost packet) arrive together: a weapon's rate bucket holds this
## much fire, at least (the SMG's 3 rounds tripped it at 250 ms, 8% loss).
const BUNCH_WINDOW := 0.3
var arms := {}  # player id -> Arms
## Shooter of missiles whose shooter left (no player has this id).
const LEFT_SHOOTER := -2
var slots: Array[Slot] = []
var _flights: Array[Flight] = []
var _next_gid := MISSILE_GID0
var _query := PhysicsRayQueryParameters2D.new()
var _phase := -1
var _synced := {}
var _prune := 0.0
var _rng := RandomNumberGenerator.new()

func _init(match_server: MatchServer, arena_node: Node, map: MapData) -> void:
	server = match_server
	arena = arena_node
	_rng.randomize()
	var weapon := Slot.new()
	weapon.pads = map.power_pads
	weapon.item = Weapons.ROCKET
	var power := Slot.new()
	power.pads = map.powerup_pads
	slots = [weapon, power]

static func now() -> float:
	return Net.now()

func _arms(id: int) -> Arms:
	var a: Arms = arms.get(id)
	if a == null:
		a = Arms.new()
		arms[id] = a
	return a

func _reject(reason: String) -> void:
	server._reject(reason)

# --- Queries from MatchServer -------------------------------------------------

## Snapshot flags the host adds for `r`: spawn shield and power-up.
func flags_of(r: MatchServer.Rec) -> int:
	var a: Arms = arms.get(r.id)
	if a == null or not r.alive:
		return 0
	var f := 0
	if now() < a.shield_until:
		f |= Proto.FLAG_SHIELD
	if a.power >= 0:
		f |= Proto.FLAG_POWER
	return f

## Power-up holders show up in every snapshot (fog of war interest).
func always_seen(r: MatchServer.Rec) -> bool:
	var a: Arms = arms.get(r.id)
	return a != null and r.alive and a.power >= 0

## Movement budget scale (Haste, with a grace period after it ends).
func move_scale(r: MatchServer.Rec) -> float:
	var a: Arms = arms.get(r.id)
	if a != null and (a.power == Powerups.Kind.HASTE or now() - a.haste_until < HASTE_GRACE):
		return Powerups.HASTE_SPEED
	return 1.0

## Damage about to land on `victim`: -1 when a spawn shield turns it away,
## else what is left after the overshield took its share.
func absorb(victim: MatchServer.Rec, amount: int) -> int:
	var a: Arms = arms.get(victim.id)
	if a == null:
		return amount
	if now() < a.shield_until:
		blocked += 1
		return -1
	if a.power == Powerups.Kind.SHIELD and a.overshield > 0.0:
		var take := mini(amount, ceili(a.overshield))
		a.overshield = maxf(0.0, a.overshield - take)
		amount -= take
		if a.overshield <= 0.0:
			_end_power(victim.id, a)
		else:
			_send_power(victim.id, a)
	return amount

## A STATE the host accepted: sniper charge and dash rising edges.
func on_state(r: MatchServer.Rec, flags: int, t: float, seq: int) -> void:
	var a := _arms(r.id)
	if flags & Proto.FLAG_CHARGE:
		if not (a.prev_flags & Proto.FLAG_CHARGE):
			a.charge_since = t
			a.charge_since_seq = seq
		a.charge_seen = t
		a.charge_seen_seq = maxi(a.charge_seen_seq, seq)
	if flags & Proto.FLAG_DASH and not (a.prev_flags & Proto.FLAG_DASH):
		# At most one dash per cooldown earns i-frames (Haste halves it).
		var gap := Player.DASH_COOLDOWN * _dash_scale(a) * 0.75
		if a.dash_rises.is_empty() or t - a.dash_rises[-1] >= gap:
			a.dash_rises.append(t)
			if a.dash_rises.size() > 4:
				a.dash_rises.pop_front()
	a.prev_flags = flags

## A STATE that came after a newer one (dropped for movement): a charged one a
## little older than the charge's first seen state moves the start back.
func on_late_state(r: MatchServer.Rec, flags: int, seq: int) -> void:
	var a := _arms(r.id)
	if flags & Proto.FLAG_CHARGE and a.prev_flags & Proto.FLAG_CHARGE \
			and seq < a.charge_since_seq and seq >= a.charge_since_seq - CHARGE_LATE_STATES:
		a.charge_since_seq = seq

## How long the current (or just finished) charge lasted, in the client's time.
func charge_held(a: Arms, t: float) -> float:
	return (a.charge_seen_seq - a.charge_since_seq) * Player.STATE_INTERVAL + clampf(t - a.charge_seen, 0.0, CHARGE_TAIL)

func _dash_scale(a: Arms) -> float:
	return Powerups.HASTE_DASH if a.power == Powerups.Kind.HASTE else 1.0

# --- Shots ------------------------------------------------------------------------

func on_shot(from: int, msg: Array) -> void:
	var rec: MatchServer.Rec = server.players.get(from)
	if rec == null or not rec.alive or int(msg[1]) != rec.life or server.phase != MatchServer.Phase.PLAYING:
		return
	var w: int = msg[2]
	if not Weapons.valid_id(w):
		_reject("shot: unknown weapon")
		return
	var shot_id: int = msg[3]
	var origin: Vector2 = msg[4]
	var angles: PackedFloat32Array = msg[5]
	var d := Weapons.def(w)
	if angles.size() != int(d.pellets):
		_reject("shot: pellet count")
		return
	var anchor := server.origin_anchor(rec, origin)
	if anchor == Vector2.INF or not _origin_clear(rec, origin, anchor):
		_reject("shot: " + server.origin_why(rec, origin) + ("" if anchor == Vector2.INF else " behind a wall"))
		return
	if not _spread_ok(angles, float(d.spread)):
		_reject("shot: pellets spread too wide")
		return
	var a := _arms(from)
	if a.shots.has(shot_id):
		_reject("shot: id used twice")
		return
	# Rate: a bucket refilled at the weapon's long-run rate (network jitter
	# bunches shots up: see bucket()).
	var t := now()
	a.tokens[w] = minf(bucket(w), a.tokens[w] + (t - a.token_time[w]) / Weapons.round_interval(w))
	a.token_time[w] = t
	if a.tokens[w] < 0.9:
		_reject("shot: faster than fire rate (w%d)" % w)
		return
	if rec.clip[w] <= 0:
		_reject("shot: empty magazine")
		server._resync(rec)
		return
	if Weapons.charge(w) > 0.0 and (t - a.charge_seen > CHARGE_RECENT
			or charge_held(a, t) < Weapons.charge(w) * CHARGE_SHARE):
		_reject("shot: sniper fired without a charge (held %.2fs, last seen %.2fs ago)" % [
			charge_held(a, t) if t - a.charge_seen <= CHARGE_RECENT else 0.0, t - a.charge_seen])
		return
	a.tokens[w] -= 1.0
	rec.clip[w] -= 1
	rec.last_shot[w] = t
	a.shield_until = 0.0  # firing drops the spawn shield
	rec.fired_at = t  # soft fog: the shooter shows through the fog for a moment
	server.balance.fired(w)
	var mult := Powerups.DAMAGE_MULT if a.power == Powerups.Kind.DAMAGE else 1.0
	if Weapons.is_missile(w):
		var f := Flight.new()
		f.gid = _next_gid
		_next_gid += 1
		f.shooter = from
		f.weapon = w
		f.pos = origin
		f.vel = Vector2.RIGHT.rotated(angles[0]) * float(d.speed)
		f.mult = mult
		_flights.append(f)
		# Reliable and to everyone: the shooter adopts its predicted missile.
		Net.broadcast([Proto.SHOT_FX, from, w, shot_id, origin, angles, f.gid])
		return
	server.stats.fired(from)  # awards: bullet rounds behind the accuracy
	var s := Shot.new()
	s.life = rec.life
	s.weapon = w
	s.t = t
	s.origin = origin
	s.angles = angles
	s.used.resize(angles.size())
	s.mult = mult
	a.shots[shot_id] = s
	Net.broadcast([Proto.SHOT_FX, from, w, shot_id, origin, angles, -1], false, from)

## The origin may not be across a wall from where the host has the player
## (its latest or previous position: a shot between two states round a corner).
func _origin_clear(rec: MatchServer.Rec, origin: Vector2, anchor: Vector2) -> bool:
	if _clear(anchor, origin):
		return true
	if anchor != rec.pos:
		return false  # through a teleporter: only the far pad counts
	var h: Array = rec.history
	return h.size() >= 2 and _clear(h[-2][1], origin)

func _spread_ok(angles: PackedFloat32Array, spread_deg: float) -> bool:
	if angles.size() < 2:
		return true
	var lo := 0.0
	var hi := 0.0
	for i in range(1, angles.size()):
		var off := angle_difference(angles[0], angles[i])
		lo = minf(lo, off)
		hi = maxf(hi, off)
	return hi - lo <= deg_to_rad(spread_deg) * SPREAD_SLACK + 0.02

func on_hit(from: int, msg: Array) -> void:
	var rec: MatchServer.Rec = server.players.get(from)
	if rec == null or server.phase != MatchServer.Phase.PLAYING:
		return
	var a := _arms(from)
	var s: Shot = a.shots.get(int(msg[2]))
	if s == null:
		ignored += 1  # never accepted (fired as it died, before the match...)
		return
	if int(msg[1]) != s.life:
		_reject("hit: life does not match the shot")
		return
	var pellet: int = msg[3]
	var kind: int = msg[4]
	var target_id: int = msg[5]
	var at: Vector2 = msg[6]
	if pellet < 0 or pellet >= s.angles.size() or s.used[pellet] != 0:
		_reject("hit: pellet unknown or used")
		return
	var t := now()
	var elapsed := t - s.t
	var d := Weapons.def(s.weapon)
	if elapsed > Weapons.flight_time(s.weapon) + EXPIRE_SLACK:
		_reject("hit: shot expired (%.2fs)" % elapsed)
		return
	var dir := Vector2.RIGHT.rotated(s.angles[pellet])
	var rel := at - s.origin
	var along := rel.dot(dir)
	if absf(rel.cross(dir)) > LINE_SLACK or along < -Player.RADIUS or along > float(d.range) + DIST_SLACK:
		_reject("hit: off the pellet's line (off %.1f along %.0f)" % [absf(rel.cross(dir)), along])
		return
	if along > float(d.speed) * (elapsed + TIME_SLACK) + DIST_SLACK:
		_reject("hit: faster than the bullet (%.0f px in %.2fs)" % [along, elapsed])
		return
	if not _clear_line(s.origin, at, dir):
		_reject("hit: through a wall")
		return
	s.used[pellet] = 1
	var dmg := roundi(Weapons.damage_at(s.weapon, along) * s.mult)
	if kind == 0:
		var target: MatchServer.Rec = server.players.get(target_id)
		if target == null:
			ignored += 1  # left the game while the bullet flew
			return
		if target.id == from:
			_reject("hit: on the shooter")
			return
		if not target.alive:
			return  # died to another bullet first
		var seen_t := _seen_at(target, at, s.t - HISTORY_BACK)
		if seen_t < 0.0:
			_reject("hit: target was not there")
			return
		if _immune(_arms(target.id), seen_t, t):
			blocked += 1
			return
		if not server.mode.enemies(from, target.id):
			friendly += 1
			return
		server.stats.landed(from, int(msg[2]))  # awards: a confirmed hit (once per round)
		server.apply_damage(target, from, dmg, s.weapon)
	elif kind == 1:
		var props: Array = arena.get("props")
		if target_id < 0 or target_id >= props.size():
			_reject("hit: no such prop")
			return
		if not server._props[target_id].alive:
			return  # already broken
		var prop: Prop = props[target_id]
		if at.distance_to(prop.global_position) > prop.radius() + HIT_SLACK:
			_reject("hit: prop was not there")
			return
		server.damage_prop(target_id, roundi(dmg * MatchServer.PROP_DAMAGE_SCALE), from)
	else:
		_reject("hit: unknown kind")

## When (host time) the target stood near `at` according to its position
## history since `since` (segments between samples included), or -1.
func _seen_at(target: MatchServer.Rec, at: Vector2, since: float) -> float:
	var reach := Player.RADIUS + HIT_SLACK
	var best_d := INF
	var best_t := -1.0
	var samples: Array = target.history.duplicate()
	samples.append([now(), target.pos])
	var prev: Array = []
	for smp: Array in samples:
		var ts: float = smp[0]
		var p: Vector2 = smp[1]
		if ts < since:
			prev = smp
			continue
		var dist := at.distance_to(p)
		var when := ts
		if not prev.is_empty():
			var q: Vector2 = prev[1]
			var span := q.distance_to(p)
			if span > 0.5 and span <= Traversal.SNAP:
				var c := Geometry2D.get_closest_point_to_segment(at, q, p)
				if c.distance_to(at) < dist:
					dist = c.distance_to(at)
					when = lerpf(float(prev[0]), ts, q.distance_to(c) / span)
		# Ties (a target standing still) go to the latest time: a hit on where
		# a dash ended is not a hit during the dash.
		if dist < best_d + 0.5:
			best_d = minf(best_d, dist)
			best_t = when
		prev = smp
	return best_t if best_d <= reach else -1.0

## Spawn shield up, or the shooter saw the target within a dash's i-frames.
func _immune(a: Arms, seen_t: float, t: float) -> bool:
	if t < a.shield_until:
		return true
	for r: float in a.dash_rises:
		if seen_t >= r - IFRAME_EARLY and seen_t <= r + IFRAME + IFRAME_LATE:
			return true
	return false

func _clear(a: Vector2, b: Vector2) -> bool:
	if a.distance_squared_to(b) < 1.0:
		return true
	var space: PhysicsDirectSpaceState2D = arena.get_world_2d().direct_space_state
	_query.from = a
	_query.to = b
	_query.collision_mask = 1
	_query.exclude = []
	return space.intersect_ray(_query).is_empty()

## Walls between a shot's origin and its hit, forgiving a graze on a wall
## corner (the shooter flew the bullet in steps, the host casts once).
func _clear_line(origin: Vector2, at: Vector2, dir: Vector2) -> bool:
	var end := at - dir * 2.0
	if _clear(origin, end):
		return true
	var side := dir.orthogonal() * 2.5
	return _clear(origin + side, end + side) or _clear(origin - side, end - side)

# --- Tick ---------------------------------------------------------------------------

func tick(t: float, delta: float) -> void:
	if int(server.phase) != _phase:
		_phase = int(server.phase)
		if server.phase == MatchServer.Phase.PLAYING:
			_start_match(t)
	_track_players(t)
	if server.phase == MatchServer.Phase.PLAYING:
		_tick_powers(t, delta)
		_tick_slots(t)
	_tick_flights(delta)
	_prune -= delta
	if _prune <= 0.0:
		_prune = 0.5
		_prune_shots(t)

## The map vote picked another map (MatchServer.change_map): the pads are
## the new map's P and U pads from now on (reset_match follows).
func map_changed(map: MapData) -> void:
	slots[Powerups.SLOT_WEAPON].pads = map.power_pads
	slots[Powerups.SLOT_POWERUP].pads = map.powerup_pads

## A new match counts down (MatchServer._reset_match): no missiles or
## recorded rounds, power-ups taken back, pads empty until GO (_start_match).
func reset_match() -> void:
	_flights.clear()
	for id: int in arms:
		var a: Arms = arms[id]
		a.shots.clear()
		if a.power >= 0:
			_end_power(id, a, false)
	for slot in range(slots.size()):
		var s := slots[slot]
		s.pad = -1
		s.ready = false
		s.waiting = false
		s.due = -1.0
		_send_slot(slot)

## A fresh match: missiles gone, power-ups taken back, pads count down anew.
func _start_match(t: float) -> void:
	_flights.clear()
	for id: int in arms:
		var a: Arms = arms[id]
		if a.power >= 0:
			_end_power(id, a, false)
	var pace := _pace_scale()
	var weapon := slots[Powerups.SLOT_WEAPON]
	_schedule(weapon, t + Powerups.FIRST_WEAPON * pace)
	var power := slots[Powerups.SLOT_POWERUP]
	_schedule(power, t + Powerups.FIRST_POWERUP * pace)
	for id: int in server.players:
		_synced[id] = true
	_send_slot(Powerups.SLOT_WEAPON)
	_send_slot(Powerups.SLOT_POWERUP)

func _pace_scale() -> float:
	var mode_id := server.mode.id if server.mode != null else "ffa"
	var limit := server.mode.score_limit() if server.mode != null else server.frag_limit
	var match_time := server.time_left if server.time_left > 0.0 else float(Settings.time_limit)
	return Powerups.pace_scale(mode_id, limit, match_time)

## Gun Game hands out its own guns: no power weapon, no power-ups.
func _power_items() -> bool:
	return server.mode == null or (server.mode.id != "gun" and server.mode.allows_pickup("P"))

func _schedule(s: Slot, due: float) -> void:
	s.ready = false
	s.waiting = false
	s.due = due
	if s.pads.is_empty() or not _power_items():
		s.pad = -1
		s.due = -1.0
		return
	s.pad = _rng.randi() % s.pads.size()
	if s != slots[Powerups.SLOT_WEAPON]:
		s.item = _rng.randi() % Powerups.COUNT

## Respawns raise the spawn shield, deaths drop power-ups, leavers are
## forgotten, joiners hear the pads and holders.
func _track_players(t: float) -> void:
	for r: MatchServer.Rec in server.players.values():
		var a := _arms(r.id)
		if r.life != a.life:
			a.life = r.life
			a.refill()
			a.dash_rises.clear()
			a.charge_since = -10.0
			a.charge_seen = -10.0
			a.charge_since_seq = 0
			a.charge_seen_seq = 0
			if r.alive:
				a.shield_until = t + SPAWN_SHIELD
		if a.alive and not r.alive:
			a.shield_until = 0.0
			if a.power >= 0:
				_end_power(r.id, a, false)
		a.alive = r.alive
		if not r.bot and not _synced.has(r.id):
			_synced[r.id] = true
			_sync(r.id)
	for id: int in arms.keys():
		if not server.players.has(id):
			var a: Arms = arms[id]
			if a.power >= 0:
				_end_power(id, a, false)
			arms.erase(id)
			_synced.erase(id)

## Shots a player may fire back to back before the long-run rate applies.
static func bucket(w: int) -> float:
	return maxf(Weapons.bucket_size(w), 1.0 + ceilf(BUNCH_WINDOW / Weapons.round_interval(w)))

## A player left (MatchServer._forget): its power-up ends for everyone and
## its arms go now, before a bot can take the id. Its missiles still in the
## air keep flying but credit nobody (a reused id would get the frag).
func forget(id: int) -> void:
	var a: Arms = arms.get(id)
	if a != null and a.power >= 0:
		_end_power(id, a, false)
	arms.erase(id)
	_synced.erase(id)
	for f in _flights:
		if f.shooter == id:
			f.shooter = LEFT_SHOOTER

## Catch-up for a player who joined mid-match.
func _sync(id: int) -> void:
	for slot in range(slots.size()):
		Net.send_to(id, _slot_msg(slot, 0))
	for other: int in arms:
		var a: Arms = arms[other]
		if a.power >= 0:
			Net.send_to(id, _power_msg(other, a))

func _tick_powers(t: float, delta: float) -> void:
	for id: int in arms:
		var a: Arms = arms[id]
		if a.power < 0:
			continue
		if a.power == Powerups.Kind.SHIELD:
			a.overshield = maxf(0.0, a.overshield - Powerups.SHIELD_DECAY * delta)
			if a.overshield <= 0.0:
				_end_power(id, a)
		elif t >= a.power_until:
			_end_power(id, a)

func _end_power(id: int, a: Arms, expired := true) -> void:
	if a.power == Powerups.Kind.HASTE:
		a.haste_until = now()
	a.power = -1
	a.overshield = 0.0
	Net.broadcast([Proto.POWER, id, -1, 1.0 if expired else 0.0, 0.0])

func _power_msg(id: int, a: Arms) -> Array:
	return [Proto.POWER, id, a.power, maxf(0.0, a.power_until - now()), a.overshield]

func _send_power(id: int, a: Arms) -> void:
	Net.broadcast(_power_msg(id, a))

func _give_power(r: MatchServer.Rec, kind: int) -> void:
	var a := _arms(r.id)
	if a.power == Powerups.Kind.HASTE and kind != Powerups.Kind.HASTE:
		a.haste_until = now()
	a.power = kind
	a.power_until = now() + float(Powerups.DEFS[kind].time)
	a.overshield = Powerups.SHIELD_AMOUNT if kind == Powerups.Kind.SHIELD else 0.0
	_send_power(r.id, a)

func _tick_slots(t: float) -> void:
	for slot in range(slots.size()):
		var s := slots[slot]
		if s.pad < 0:
			continue
		if s.ready:
			var pos := s.pads[s.pad]
			for r: MatchServer.Rec in server.players.values():
				if r.alive and r.pos.distance_to(pos) <= Pickup.RADIUS + Player.RADIUS and _take(slot, r, t):
					break
		elif s.waiting:
			if not _rocket_held():
				s.waiting = false
				s.due = t + Powerups.WARNING
				_send_slot(slot)
		elif s.due > 0.0 and t >= s.due:
			if slot == Powerups.SLOT_WEAPON and _rocket_held():
				s.due = -1.0
				s.waiting = true
			else:
				s.due = -1.0
				s.ready = true
			_send_slot(slot)

func _take(slot: int, r: MatchServer.Rec, t: float) -> bool:
	var s := slots[slot]
	var label := Powerups.item_name(slot, s.item)
	if slot == Powerups.SLOT_WEAPON:
		var got := Weapons.give(Weapons.ROCKET, r.clip[Weapons.ROCKET], r.ammo[Weapons.ROCKET])
		if got.x < 0:
			return false
		r.clip[Weapons.ROCKET] = got.x
		r.ammo[Weapons.ROCKET] = got.y
		_schedule(s, t + maxf(25.0, Powerups.WEAPON_RESPAWN * _pace_scale()))
	else:
		_give_power(r, s.item)
		_schedule(s, t + maxf(25.0, Powerups.POWERUP_RESPAWN * _pace_scale()))
	_send_slot(slot, r.id)
	server.balance.power_taken(slot, s.item)
	print("[host] %s took the %s at %.1fs" % [r.name, label, Time.get_ticks_msec() / 1000.0])
	return true

## A living player still has rockets.
func _rocket_held() -> bool:
	for r: MatchServer.Rec in server.players.values():
		if r.alive and r.clip[Weapons.ROCKET] > 0:
			return true
	return false

func _slot_msg(slot: int, by: int) -> Array:
	var s := slots[slot]
	var eta := s.due - now() if s.due > 0.0 else -1.0
	return [Proto.PAD, slot, s.pad, s.item, s.ready, eta, by]

func _send_slot(slot: int, by := 0) -> void:
	Net.broadcast(_slot_msg(slot, by))

# --- Missiles -------------------------------------------------------------------------

func _tick_flights(delta: float) -> void:
	if _flights.is_empty():
		return
	var space: PhysicsDirectSpaceState2D = arena.get_world_2d().direct_space_state
	for f: Flight in _flights.duplicate():
		f.age += delta
		var was := f.pos
		var r := Missile.advance(f.weapon, f.pos, f.vel, delta, space, _query)
		f.pos = r[0]
		f.vel = r[1]
		var at := f.pos
		var burst := bool(r[2])
		if not burst:
			var hit := _contact(f, was, f.pos)
			if hit != Vector2.INF:
				burst = true
				at = hit
		var d := Weapons.def(f.weapon)
		if not burst and f.age >= float(d.fuse):
			burst = true
		if burst:
			_flights.erase(f)
			var kind := Weapons.BLAST_ROCKET if f.weapon == Weapons.ROCKET else Weapons.BLAST_LAUNCHER
			server.explode(at, float(d.radius), roundi(float(d.damage) * f.mult), f.shooter, kind, f.gid)

## Where the missile's step from `a` to `b` touches a living player (host
## positions, generous radius), or INF.
func _contact(f: Flight, a: Vector2, b: Vector2) -> Vector2:
	var reach := Player.RADIUS + float(Weapons.def(f.weapon).get("contact", Missile.CONTACT))
	for r: MatchServer.Rec in server.players.values():
		if not r.alive:
			continue
		if r.id == f.shooter and (f.weapon == Weapons.ROCKET or f.age < Missile.SELF_SAFE):
			continue
		if r.id != f.shooter and not server.mode.enemies(f.shooter, r.id):
			continue  # flies through teammates (their blast spares them too)
		var c := Geometry2D.get_closest_point_to_segment(r.pos, a, b)
		if c.distance_to(r.pos) <= reach:
			return c
	return Vector2.INF

func _prune_shots(t: float) -> void:
	for id: int in arms:
		var a: Arms = arms[id]
		for shot_id: int in a.shots.keys():
			var s: Shot = a.shots[shot_id]
			if t - s.t > Weapons.flight_time(s.weapon) + EXPIRE_SLACK + 0.5:
				a.shots.erase(shot_id)
