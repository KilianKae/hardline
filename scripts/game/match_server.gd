class_name MatchServer
extends RefCounted
## Host-only authority, fed only by messages (its own player's come through
## the Net loopback). Like Dunewatch: owners move and aim themselves and
## report their shots; the host validates every report at this boundary
## (life, rate, ammo, origin, ray-vs-position history, line of sight),
## then owns damage, kills, respawns, pickups, props, grenades, explosions
## and the match clock, and publishes 20 Hz snapshots.
## Between matches MatchFlow runs results, map vote and countdown; MatchStats
## collects the numbers behind the awards.

## ENDED is the results screen; then the map vote and the next countdown
## (players move, nobody fires until PLAYING).
enum Phase { PLAYING, ENDED, VOTE, COUNTDOWN }

const SNAP_INTERVAL := 0.05
const RESPAWN_DELAY := 3.0
## Results screen length (MatchFlow.RESULTS_TIME).
const END_DELAY := 12.0
const HISTORY := 1.0
const HIT_SLACK := 30.0
const ORIGIN_SLACK := 120.0
const MOVE_RATE := Player.SPEED * 1.3 + 110.0
const MOVE_CAP := 420.0
const PROP_RESPAWN := [45.0, 30.0]
const PROP_DAMAGE_SCALE := 1.0
## A finished reload must come at least this share of the reload time after
## the gun's last shot or the switch to it (network jitter tolerance).
const RELOAD_SLACK := 0.7
const RESYNC_INTERVAL := 0.5
## Fog of war interest: a player seen by a viewer stays in its snapshots
## this long, covering interpolation delay and corner peeks.
const SEEN_GRACE := 0.35
## Host bots: the match holds 1 + Settings.bot_count players while humans
## are fewer; every human who joins takes a bot's seat.
const BOT_NAMES := ["Ziggy", "Bolt", "Mako", "Rook", "Vex", "Nova", "Pip", "Dune", "Jinx", "Echo", "Taz", "Kilo"]

class Rec:
	var id := 0
	var name := ""
	## An AI player simulated by the host (its reports still come as messages).
	var bot := false
	var color := 0
	## Look: the colour asked for (-1 any) and the hat (0 none), see _assign_look.
	var color_pref := -1
	var hat := 0
	## Soft fog: when it last fired (revealed to everyone for a moment).
	var fired_at := -100.0
	var life := 0
	var alive := false
	var hp := Player.MAX_HP
	var armor := 0
	var pos := Vector2.ZERO
	var aim := 0.0
	var weapon := Weapons.PISTOL
	var flags := 0
	var ammo := Weapons.start_ammo()
	var clip := Weapons.start_clips()
	var last_shot := PackedFloat32Array([0, 0, 0, 0])
	var weapon_since := 0.0
	var last_resync := -10.0
	## Fog of war: target id -> last time this player could see it.
	var seen := {}
	var grenades := Weapons.GRENADE_START
	var kills := 0
	var deaths := 0
	var respawn_at := 0.0
	var history: Array = []  # [time, pos]
	var tokens := PackedFloat32Array([3, 3, 3, 3])
	var token_time := PackedFloat32Array([0, 0, 0, 0])
	var last_seq := -1
	var last_state_time := 0.0
	var budget := MOVE_CAP
	## Jump pad being flown (-1 on the ground), see Traversal.host_check.
	var air_link := -1

var arena: Node
var map: MapData
var players := {}
var phase := Phase.COUNTDOWN
var time_left := 0.0
var frag_limit := 20
var winner := -1
## Awards numbers and the loop between matches.
var stats := MatchStats.new()
var flow: MatchFlow
var _props: Array = []     # {hp, alive, respawn_at, attacker}
var _pickups: Array = []   # {available, respawn_at}
var _grenades := {}        # gid -> {thrower, born, origin}
var _next_gid := 1
var _snap_seq := 0
var _snap_timer := 0.0
var _explosions: Array = []  # [due, pos, radius, damage, source, kind, gid]
var rejected := 0
## The game mode's rules (scripts/game/modes/): scoring, teams, spawns...
var mode: GameMode

func _init(arena_node: Node, map_data: MapData) -> void:
	arena = arena_node
	map = map_data
	frag_limit = Settings.frag_limit
	time_left = Settings.time_limit_min * 60.0
	_init_world_state()
	mode = GameMode.create(str(arena.get("mode")), self)
	flow = MatchFlow.new(self)
	flow.start()

## Host state of the world's props and pickups (and pads), in the arena's
## order; again after every map change.
func _init_world_state() -> void:
	_props.clear()
	_pickups.clear()
	_grenades.clear()
	_explosions.clear()
	for p: Prop in arena.get("props"):
		_props.append({"hp": Prop.MAX_HP[p.kind], "alive": true, "respawn_at": 0.0, "attacker": 0})
	for _p: Pickup in arena.get("pickups"):
		_pickups.append({"available": true, "respawn_at": 0.0})

## The next match runs on `map_id`: the host's arena rebuilds the world in
## place now, the clients when MAP arrives (before the respawns that follow).
func change_map(map_id: String) -> void:
	if not arena.call("change_map", map_id, str(arena.get("mode"))):
		return
	map = arena.get("map")
	_init_world_state()
	mode.map_changed()
	Net.broadcast([Proto.MAP, map_id, str(arena.get("mode"))], true, Net.local_id)

static func now() -> float:
	return Net.now()

# --- Messages ----------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.STATE: _on_state(from, msg)
		Proto.SHOT: _on_shot(from, msg)
		Proto.THROW: _on_throw(from, msg)
		Proto.RELOAD: _on_reload(from, msg)
		Proto.LOOK: _on_look(from, msg)
		Proto.VOTE, Proto.EMOTE: flow.handle(from, msg)

## The host's own player joins without a hello; the bots follow.
func add_local(id: int, pname: String) -> void:
	_join(id, pname)
	fill_bots()

func _on_hello(from: int, pname: String) -> void:
	if Net.is_bot(from):
		_remove_bot(from)  # a peer drew a bot's id: the human wins
	if players.has(from):
		return
	# Humans always replace a bot (when there is one).
	_remove_bot(_last_bot())
	if players.size() >= Net.MAX_PLAYERS:
		Net.refuse(from, "The match is full")
		return
	Net.accept(from)
	_join(from, Settings.clean_name(pname))
	fill_bots()

func _join(id: int, pname: String, bot := false) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.color = -1
	if id == Net.local_id:
		rec.color_pref = Settings.color_pref
		rec.hat = clampi(Settings.hat, 0, Player.HATS)
	elif bot:
		rec.hat = randi_range(1, Player.HATS) if randf() < 0.85 else 0
	_assign_look(rec)
	rec.respawn_at = now() + 0.5
	players[id] = rec
	if not bot:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	if rec.hat > 0:
		Net.broadcast([Proto.LOOK_SET, id, _look_color(rec), rec.hat], true, id)
	print("[host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	mode.on_join(rec)

func remove_player(id: int) -> void:
	if players.erase(id):
		Net.broadcast([Proto.LEFT, id])
		mode.on_leave(id)
		fill_bots()

# --- Bots ----------------------------------------------------------------------

## Bots take the seats humans leave free: 1 + Settings.bot_count players in
## all (at most Net.MAX_PLAYERS). Called when the host starts, after a human
## joins and when one leaves.
func fill_bots() -> void:
	var humans := 0
	var bots := 0
	for r: Rec in players.values():
		if r.bot:
			bots += 1
		else:
			humans += 1
	var total := mini(Net.MAX_PLAYERS, 1 + clampi(Settings.bot_count, 0, Net.MAX_PLAYERS - 1))
	var want := maxi(0, total - humans)
	while bots > want and _remove_bot(_last_bot()):
		bots -= 1
	while bots < want:
		_add_bot()
		bots += 1

func _add_bot() -> void:
	var id := Net.free_bot_id()
	Net.add_bot(id)
	_join(id, _bot_name(), true)

## Removes a bot to free its seat; false when there is none.
func _remove_bot(id: int) -> bool:
	var rec: Rec = players.get(id)
	if rec == null or not rec.bot:
		return false
	players.erase(id)
	Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])
	mode.on_leave(id)
	print("[host] %s (bot) left to free a seat (%d players)" % [rec.name, players.size()])
	return true

## The most recently added bot (-1 when there is none).
func _last_bot() -> int:
	var found := -1
	for r: Rec in players.values():
		if r.bot:
			found = r.id
	return found

## A short name no player in the match uses yet.
func _bot_name() -> String:
	var used := {}
	for r: Rec in players.values():
		used[r.name.to_lower()] = true
	var names: Array = BOT_NAMES.duplicate()
	names.shuffle()
	for n: String in names:
		if not used.has(n.to_lower()):
			return n
	return "Bot%d" % (players.size() + 1)

## The one place a player's colour is decided: the colour it asked for if
## nobody has it (a bot that has it gives way), else the free one nearest to
## it; with no wish it keeps its colour or takes the first free one. Team
## modes colour players by team (Proto.TEAM): there the wish is ignored, the
## palette colour is only a stand-in until TEAM, and looks carry the hat.
func _assign_look(rec: Rec) -> void:
	var used := {}
	for r: Rec in players.values():
		if r != rec and r.color >= 0:
			used[r.color] = true
	var n := Player.COLORS.size()
	var want := rec.color_pref if rec.color_pref >= 0 and rec.color_pref < n and not _team_colors() else -1
	if want < 0 and rec.color >= 0 and (not used.has(rec.color) or _team_colors()):
		return
	# A player's wish beats a bot's colour: the bot moves to a free one.
	if want >= 0 and not rec.bot:
		for r: Rec in players.values():
			if r != rec and r.bot and r.color == want:
				rec.color = want
				r.color = -1
				_assign_look(r)
				Net.broadcast([Proto.LOOK_SET, r.id, r.color, r.hat])
				return
	var best := -1
	var best_d := INF
	for i in range(n):
		if used.has(i):
			continue
		var d := 0.0 if want < 0 else _color_distance(Player.COLORS[want], Player.COLORS[i])
		if d < best_d:
			best_d = d
			best = i
	rec.color = best if best >= 0 else players.size() % n

## Team modes colour players by team, not by their looks.
func _team_colors() -> bool:
	return mode != null and mode.id == "tdm"

## The colour a LOOK_SET carries: -1 (keep the team shade) in team modes.
func _look_color(rec: Rec) -> int:
	return -1 if _team_colors() else rec.color

static func _color_distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length() + absf(a.v - b.v) * 0.3

## LOOK: a player's colour wish and hat (sent right after the welcome).
func _on_look(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	rec.color_pref = clampi(int(msg[1]), -1, Player.COLORS.size() - 1)
	rec.hat = clampi(int(msg[2]), 0, Player.HATS)
	_assign_look(rec)
	Net.broadcast([Proto.LOOK_SET, rec.id, _look_color(rec), rec.hat])

func _full_state(for_id: int) -> Dictionary:
	var roster := []
	var looks := []
	for r: Rec in players.values():
		var where := r.pos if r.id == for_id or for_id == Net.local_id else Vector2.ZERO
		roster.append([r.id, r.name, r.color, r.kills, r.deaths, r.alive, r.life, where, r.bot])
		looks.append([r.id, _look_color(r), r.hat])
	var props := []
	for s: Dictionary in _props:
		props.append([s.hp, s.alive])
	var pickups := []
	for s: Dictionary in _pickups:
		pickups.append(s.available)
	return {"phase": phase, "time_left": time_left, "frag_limit": frag_limit, "winner": winner,
		"players": roster, "props": props, "pickups": pickups,
		"map": arena.get("map_id"), "mode": arena.get("mode"), "fog": arena.get("fog_enabled"),
		"mode_state": mode.full_state(), "looks": looks, "flow": flow.welcome_state()}

func _on_state(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or not rec.alive or int(msg[1]) != rec.life:
		return
	var seq: int = msg[2]
	if seq <= rec.last_seq:
		return  # unreliable, out of order
	rec.last_seq = seq
	var t := now()
	var pos: Vector2 = msg[3]
	# Walking, a teleport hop or a jump-pad flight (Traversal); walls are never
	# allowed, pits and low cover only in the air.
	var move := Traversal.host_check(map, rec.pos, pos, (int(msg[6]) & Proto.FLAG_AIR) != 0, rec.air_link)
	var link: int = move[1] if move.size() == 2 else -1
	var rate := maxf(MOVE_RATE, Traversal.air_rate(map, link)) if link >= 0 else MOVE_RATE
	var cap := maxf(MOVE_CAP, Traversal.air_cap(map, link)) if link >= 0 else MOVE_CAP
	rec.budget = minf(cap, rec.budget + (t - rec.last_state_time) * rate)
	rec.last_state_time = t
	var dist: float = move[0] if move.size() == 2 else 0.0
	if move.is_empty() or dist > rec.budget + 24.0:
		rejected += 1
		Net.send_to(from, [Proto.CORRECT, rec.life, rec.pos])
		return
	rec.budget -= dist
	rec.air_link = link
	rec.pos = pos
	rec.aim = wrapf(float(msg[4]), -PI, PI)
	var w: int = msg[5]
	if Weapons.valid_id(w) and w != rec.weapon and Weapons.owns(rec.clip[w], rec.ammo[w]):
		rec.weapon = w
		rec.weapon_since = t
	rec.flags = int(msg[6]) & (Proto.FLAG_DASH | Proto.FLAG_RELOAD) | (Proto.FLAG_AIR if link >= 0 else 0)
	_record(rec, t)

func _record(rec: Rec, t: float) -> void:
	rec.history.append([t, rec.pos])
	while rec.history.size() > 2 and float(rec.history[0][0]) < t - HISTORY:
		rec.history.pop_front()

func _on_shot(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or not rec.alive or int(msg[1]) != rec.life or phase != Phase.PLAYING:
		return
	var w: int = msg[2]
	if not Weapons.valid_id(w):
		_reject("shot: unknown weapon")
		return
	var d := Weapons.def(w)
	var origin: Vector2 = msg[3]
	var angles: PackedFloat32Array = msg[4]
	var ends: PackedFloat32Array = msg[5]
	var hits: Array = msg[6]
	var pellets: int = d.pellets
	if angles.size() != pellets or ends.size() != pellets or hits.size() > pellets:
		_reject("shot: pellet count")
		return
	if origin.distance_to(rec.pos) > ORIGIN_SLACK:
		_reject("shot: origin too far from player")
		return
	# Rate: a bucket of three, refilled at the weapon's rate (network jitter
	# bunches shots up, the long-run rate stays capped).
	var t := now()
	rec.tokens[w] = minf(3.0, rec.tokens[w] + (t - rec.token_time[w]) / float(d.rate))
	rec.token_time[w] = t
	if rec.tokens[w] < 0.9:
		_reject("shot: faster than fire rate")
		return
	rec.tokens[w] -= 1.0
	if rec.clip[w] <= 0:
		_reject("shot: empty magazine")
		_resync(rec)
		return
	rec.clip[w] -= 1
	rec.last_shot[w] = t
	rec.fired_at = t  # soft fog: the shooter shows through the fog for a moment
	stats.fired(from)
	var range_px: float = d.range
	var clean_ends := PackedFloat32Array()
	for e in ends:
		clean_ends.append(clampf(e, 0.0, range_px))
	var player_damage := {}
	var prop_damage := {}
	var used := {}
	for h: Variant in hits:
		if not h is Array or (h as Array).size() != 3:
			continue
		var hit: Array = h
		if typeof(hit[0]) != TYPE_INT or typeof(hit[1]) != TYPE_INT or typeof(hit[2]) != TYPE_INT:
			continue
		var pellet: int = hit[2]
		if pellet < 0 or pellet >= pellets or used.has(pellet):
			continue
		used[pellet] = true
		var dir := Vector2.RIGHT.rotated(angles[pellet])
		var seg_end := origin + dir * minf(range_px, clean_ends[pellet] + Player.RADIUS + HIT_SLACK)
		if int(hit[0]) == 0:
			var target: Rec = players.get(int(hit[1]))
			if target == null or not target.alive or target.id == from:
				continue
			if _ray_meets_history(origin, seg_end, target):
				player_damage[target.id] = int(player_damage.get(target.id, 0)) + int(d.damage)
		elif int(hit[0]) == 1:
			var pid: int = hit[1]
			if pid < 0 or pid >= _props.size() or not _props[pid].alive:
				continue
			var prop: Prop = arena.get("props")[pid]
			var closest := Geometry2D.get_closest_point_to_segment(prop.global_position, origin, seg_end)
			if closest.distance_to(prop.global_position) <= prop.radius() + HIT_SLACK and _clear(origin, closest):
				prop_damage[pid] = int(prop_damage.get(pid, 0)) + int(d.damage)
	Net.broadcast([Proto.SHOT_FX, from, w, origin, angles, clean_ends], false, from)
	for id: int in player_damage:
		apply_damage(players[id], from, player_damage[id], w)
	for pid: int in prop_damage:
		damage_prop(pid, int(prop_damage[pid] * PROP_DAMAGE_SCALE), from)

## Lag tolerance: the shooter saw the target up to ~interp delay + latency
## in the past, so the ray may meet any position of the last second, as
## long as walls do not stand between.
func _ray_meets_history(a: Vector2, b: Vector2, target: Rec) -> bool:
	var samples: Array = target.history.duplicate()
	samples.append([now(), target.pos])
	for s: Array in samples:
		var p: Vector2 = s[1]
		var c := Geometry2D.get_closest_point_to_segment(p, a, b)
		if c.distance_to(p) <= Player.RADIUS + HIT_SLACK and _clear(a, c):
			return true
	return false

func _clear(a: Vector2, b: Vector2) -> bool:
	if a.distance_squared_to(b) < 1.0:
		return true
	var space: PhysicsDirectSpaceState2D = arena.get_world_2d().direct_space_state
	var q := PhysicsRayQueryParameters2D.create(a, b, 1)
	return space.intersect_ray(q).is_empty()

## A report that failed validation (logged: honest clients should never
## trigger one, so each line points at a bug or a cheat).
func _reject(reason := "") -> void:
	rejected += 1
	print("[host] rejected %s" % reason)

## Sends the owner the host's view of its guns (after a refused shot or
## reload), at most every RESYNC_INTERVAL.
func _resync(rec: Rec) -> void:
	var t := now()
	if t - rec.last_resync < RESYNC_INTERVAL:
		return
	rec.last_resync = t
	Net.send_to(rec.id, [Proto.LOADOUT, rec.ammo, rec.clip, rec.grenades, -1])

func _on_reload(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	var w: int = msg[2]
	if rec == null or not rec.alive or int(msg[1]) != rec.life or not Weapons.valid_id(w):
		return
	var n := Weapons.reload_amount(w, rec.clip[w], rec.ammo[w])
	var since := maxf(rec.last_shot[w], rec.weapon_since)
	if n <= 0 or now() - since < float(Weapons.def(w).reload) * RELOAD_SLACK:
		_reject("reload from %d w%d n=%d elapsed=%.2f need=%.2f clip=%d ammo=%d shot=%.2f switch=%.2f" % [from, w, n, now() - since,
			float(Weapons.def(w).reload) * RELOAD_SLACK, rec.clip[w], rec.ammo[w], now() - rec.last_shot[w], now() - rec.weapon_since])
		_resync(rec)
		return
	rec.clip[w] += n
	if rec.ammo[w] >= 0:
		rec.ammo[w] -= n

func _on_throw(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or not rec.alive or int(msg[1]) != rec.life or phase != Phase.PLAYING:
		return
	var origin: Vector2 = msg[3]
	var vel: Vector2 = msg[4]
	if rec.grenades <= 0 or origin.distance_to(rec.pos) > ORIGIN_SLACK or vel.length() > Weapons.GRENADE_THROW_SPEED * 1.05:
		_reject("throw: no grenade, origin or speed")
		return
	if not _clear(rec.pos, origin):
		origin = rec.pos
	rec.grenades -= 1
	var gid := _next_gid
	_next_gid += 1
	_grenades[gid] = {"thrower": from, "born": now(), "origin": origin}
	Net.broadcast([Proto.GRENADE, gid, from, int(msg[2]), origin, vel])

# --- Damage --------------------------------------------------------------------

func apply_damage(victim: Rec, attacker: int, amount: int, source: int) -> void:
	if not victim.alive or phase != Phase.PLAYING or amount <= 0:
		return
	if not mode.can_damage(attacker, victim):
		return  # friendly fire is off
	var absorbed := mini(victim.armor, roundi(amount * 2.0 / 3.0))
	victim.armor -= absorbed
	victim.hp -= amount - absorbed
	stats.hit(victim.id, attacker, source)
	Net.broadcast([Proto.DAMAGE, victim.id, attacker, amount, maxi(0, victim.hp), victim.armor])
	if victim.hp <= 0:
		_kill(victim, attacker, source)

func _kill(victim: Rec, attacker: int, source: int) -> void:
	victim.alive = false
	victim.deaths += 1
	victim.respawn_at = now() + mode.respawn_delay()
	var killer: Rec = players.get(attacker)
	if killer == null or killer == victim:
		victim.kills -= 1
		killer = victim
	else:
		killer.kills += 1
	stats.kill(victim.id, killer.id, source)
	Net.broadcast([Proto.KILL, victim.id, killer.id, source, killer.kills, victim.deaths, victim.pos])
	mode.on_kill(victim, killer, source)  # KILL_EVENT, bonus frags, mode scores
	if mode.goal_reached():
		_end_match()

func damage_prop(pid: int, amount: int, attacker: int) -> void:
	var s: Dictionary = _props[pid]
	if not s.alive:
		return
	s.hp = maxi(0, int(s.hp) - amount)
	s.attacker = attacker
	if s.hp <= 0:
		s.alive = false
		stats.prop_broken(attacker)
		var prop: Prop = arena.get("props")[pid]
		s.respawn_at = now() + PROP_RESPAWN[prop.kind]
		if prop.kind == Prop.BARREL:
			_explosions.append([now() + 0.12, prop.global_position, Weapons.BARREL_RADIUS, Weapons.BARREL_DAMAGE,
				attacker, 1, -1])
	Net.broadcast([Proto.PROP, pid, s.hp, s.alive])

func _explode(pos: Vector2, radius: float, damage: int, source: int, kind: int, gid: int) -> void:
	Net.broadcast([Proto.EXPLODE, pos, radius, gid, kind])
	var weapon := Weapons.GRENADE if kind == 0 else Weapons.BARREL
	for r: Rec in players.values():
		if not r.alive:
			continue
		var d := pos.distance_to(r.pos)
		if d > radius + Player.RADIUS or not _clear(pos, r.pos):
			continue
		var k := clampf(1.0 - maxf(0.0, d - Player.RADIUS) / radius, 0.0, 1.0)
		var dmg := maxi(8, roundi(damage * pow(k, 0.7)))
		if r.id == source:
			dmg = roundi(dmg * 0.6)
		apply_damage(r, source, dmg, weapon)
	var props: Array = arena.get("props")
	for pid in range(props.size()):
		var prop: Prop = props[pid]
		if _props[pid].alive and pos.distance_to(prop.global_position) <= radius + prop.radius():
			damage_prop(pid, damage, source)

# --- Tick --------------------------------------------------------------------

func tick(delta: float) -> void:
	var t := now()
	if phase == Phase.PLAYING:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			_end_match()
	flow.tick(delta)  # results -> vote -> countdown -> playing
	for r: Rec in players.values():
		if not r.alive and r.respawn_at > 0.0 and t >= r.respawn_at and (phase == Phase.PLAYING or phase == Phase.COUNTDOWN):
			_respawn(r)
	_tick_pickups(t)
	_tick_props(t)
	mode.tick(delta)
	if phase == Phase.PLAYING and mode.goal_reached():
		_end_match()  # King of the Hill scores over time
	for gid: int in _grenades.keys():
		var g: Dictionary = _grenades[gid]
		if t - float(g.born) >= Weapons.GRENADE_FUSE:
			_grenades.erase(gid)
			var pos: Vector2 = arena.call("grenade_position", gid, g.origin)
			_explode(pos, Weapons.GRENADE_RADIUS, Weapons.GRENADE_DAMAGE, int(g.thrower), 0, gid)
	var due := []
	for e: Array in _explosions:
		if t >= float(e[0]):
			due.append(e)
	for e: Array in due:
		_explosions.erase(e)
		_explode(e[1], e[2], e[3], e[4], e[5], e[6])
	_snap_timer -= delta
	if _snap_timer <= 0.0:
		_snap_timer += SNAP_INTERVAL
		_snapshot(t)

## Per-client snapshots: each player only receives the players it can see
## (walls block sight), so a modified client cannot reveal hidden enemies.
## The host's own view gets everyone; its arena hides them as clients do.
func _snapshot(t: float) -> void:
	_snap_seq += 1
	var rows := {}
	for r: Rec in players.values():
		rows[r.id] = [r.id, r.pos, r.aim, r.weapon, r.flags | (Proto.FLAG_ALIVE if r.alive else 0) | mode.status_flags(r),
			maxi(0, r.hp), r.armor]
	for viewer: Rec in players.values():
		if viewer.bot:
			continue  # host bots live in the host's world: nothing to send
		var mine := []
		for target: Rec in players.values():
			if viewer.id == Net.local_id or _sees(viewer, target, t):
				mine.append_array(rows[target.id])
		Net.send_to(viewer.id, [Proto.SNAP, _snap_seq, t, mine, time_left], false)

func _sees(viewer: Rec, target: Rec, t: float) -> bool:
	if viewer == target or not target.alive or not arena.get("fog_enabled") or mode.always_visible(target):
		return true
	if _line_of_sight(viewer.pos, target.pos):
		viewer.seen[target.id] = t
		return true
	if SoftFog.host_reveals(viewer.pos, target.pos, target.fired_at, t):
		return true  # soft fog: shooters for a moment, enemies very close
	return t - float(viewer.seen.get(target.id, -100.0)) < SEEN_GRACE

## Sight from `from` to any of the target's centre or shoulders.
func _line_of_sight(from: Vector2, to: Vector2) -> bool:
	var side := (to - from).orthogonal().normalized() * Player.RADIUS
	for p: Vector2 in [to, to + side, to - side]:
		if _clear(from, p):
			return true
	return false

func _respawn(r: Rec) -> void:
	r.life += 1
	r.alive = true
	r.hp = Player.MAX_HP
	r.armor = 0
	r.ammo = Weapons.start_ammo()
	r.clip = Weapons.start_clips()
	r.last_shot = PackedFloat32Array([0, 0, 0, 0])
	r.weapon_since = now()
	r.seen.clear()
	r.grenades = Weapons.GRENADE_START
	r.weapon = Weapons.PISTOL
	r.pos = _spawn_point(r)
	r.history.clear()
	r.budget = MOVE_CAP
	r.air_link = -1
	r.last_state_time = now()
	r.last_seq = -1
	r.respawn_at = 0.0
	r.tokens = PackedFloat32Array([3, 3, 3, 3])
	mode.on_respawn(r)
	stats.spawned(r.id)
	# Only the owner (and the host's own view) learns where it spawned.
	for other: Rec in players.values():
		if other.bot:
			continue  # the host's own copy (with the position) drives its bots
		var where := r.pos if other.id == r.id or other.id == Net.local_id else Vector2.ZERO
		Net.send_to(other.id, [Proto.RESPAWN, r.id, r.life, where])
	Net.send_to(r.id, mode.loadout(r))

## Out of enemy sight, far from enemies and recent fights (SpawnPicker).
func _spawn_point(me: Rec) -> Vector2:
	return mode.spawn_point(me)

func _tick_pickups(t: float) -> void:
	var nodes: Array = arena.get("pickups")
	for i in range(_pickups.size()):
		var s: Dictionary = _pickups[i]
		var node: Pickup = nodes[i]
		if not s.available:
			if t >= float(s.respawn_at):
				s.available = true
				Net.broadcast([Proto.PICKUP, i, true, 0])
			continue
		for r: Rec in players.values():
			if r.alive and r.pos.distance_to(node.global_position) <= Pickup.RADIUS + Player.RADIUS and _give(r, node.kind):
				s.available = false
				s.respawn_at = t + float(Pickup.RESPAWN[node.kind])
				Net.broadcast([Proto.PICKUP, i, false, r.id])
				break

## Applies a pickup to `r` if it wants it; the client mirrors the same rules.
func _give(r: Rec, kind: String) -> bool:
	if not mode.allows_pickup(kind):
		return false
	match kind:
		"h":
			if r.hp >= Player.MAX_HP:
				return false
			r.hp = mini(Player.MAX_HP, r.hp + Pickup.HEALTH)
		"a":
			if r.armor >= Player.MAX_ARMOR:
				return false
			r.armor = mini(Player.MAX_ARMOR, r.armor + Pickup.ARMOR)
		"g":
			if r.grenades >= Weapons.GRENADE_MAX:
				return false
			r.grenades = mini(Weapons.GRENADE_MAX, r.grenades + Pickup.GRENADES)
		_:
			var w: int = Pickup.WEAPON[kind]
			var got := Weapons.give(w, r.clip[w], r.ammo[w])
			if got.x < 0:
				return false
			r.clip[w] = got.x
			r.ammo[w] = got.y
	return true

func _tick_props(t: float) -> void:
	var nodes: Array = arena.get("props")
	for i in range(_props.size()):
		var s: Dictionary = _props[i]
		if s.alive or t < float(s.respawn_at):
			continue
		var prop: Prop = nodes[i]
		var blocked := false
		for r: Rec in players.values():
			if r.alive and r.pos.distance_to(prop.global_position) < prop.radius() + Player.RADIUS + 12.0:
				blocked = true
		if blocked:
			s.respawn_at = t + 2.0
			continue
		s.alive = true
		s.hp = Prop.MAX_HP[prop.kind]
		Net.broadcast([Proto.PROP, i, s.hp, true])

# --- Match flow ----------------------------------------------------------------

func _end_match() -> void:
	if phase != Phase.PLAYING:
		return
	phase = Phase.ENDED
	winner = mode.match_winner()
	Net.broadcast([Proto.MATCH, phase, 0.0, frag_limit, winner])
	print("[host] match over at %.1fs, winner %d" % [Time.get_ticks_msec() / 1000.0, winner])
	flow.match_over()

## A fresh match (MatchFlow, after the vote and the map change): it opens
## with the countdown.
func _reset_match() -> void:
	phase = Phase.COUNTDOWN
	time_left = Settings.time_limit_min * 60.0
	frag_limit = Settings.frag_limit
	winner = -1
	mode.begin_match()  # sets the mode's score limit
	_grenades.clear()
	_explosions.clear()
	stats.reset()
	Net.broadcast([Proto.MATCH, phase, time_left, frag_limit, -1])
	print("[host] new match started at %.1fs" % [Time.get_ticks_msec() / 1000.0])
	for i in range(_props.size()):
		var s: Dictionary = _props[i]
		var full: int = Prop.MAX_HP[(arena.get("props")[i] as Prop).kind]
		if not s.alive or s.hp != full:
			s.alive = true
			s.hp = full
			Net.broadcast([Proto.PROP, i, full, true])
	for i in range(_pickups.size()):
		if not _pickups[i].available:
			_pickups[i].available = true
			Net.broadcast([Proto.PICKUP, i, true, 0])
	for r: Rec in players.values():
		r.kills = 0
		r.deaths = 0
		_respawn(r)
