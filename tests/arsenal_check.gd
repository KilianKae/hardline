extends Node
## The checks of tests/arsenal_test.gd (see there), loaded at run time once
## the autoloads exist.

const TIMEOUT := 60.0
const LINE_TILES := 4

## Scripted input: stands still, never fires, dashes once when asked.
class Brain extends RefCounted:
	var dash := false
	var dash_dir := Vector2.UP

	func think(me: Player, _delta: float) -> Dictionary:
		var out := {"move": Vector2.ZERO, "aim": me.global_position + Vector2.RIGHT * 100.0, "fire": false,
			"dash": false, "grenade": false, "slot": -1, "cycle": 0, "last": false, "reload": false}
		if dash:
			dash = false
			out.move = dash_dir
			out.dash = true
		return out

var arena  # arena.gd (untyped: its fields are read dynamically)
var server: MatchServer
var shooter: Player
var target: Player
var shooter_brain := Brain.new()
var target_brain := Brain.new()
var failures: Array[String] = []
var passed: Array[String] = []
var _shot := 100000
var _elapsed := 0.0
var _done := false

func _ready() -> void:
	_run()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > TIMEOUT and not _done:
		_fail("timed out")
		_finish()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _run() -> void:
	while true:
		arena = get_tree().current_scene
		if arena != null and arena.get("local_player") != null and (arena.get("local_player") as Player).alive \
				and _other() != null and arena.get("server") != null \
				and (arena.get("server") as MatchServer).phase == MatchServer.Phase.PLAYING:
			break  # matches open with a 3-2-1 countdown (MatchFlow): no shots before GO
		await _wait(0.1)
	server = arena.get("server")
	shooter = arena.get("local_player")
	target = _other()
	shooter.bot = shooter_brain
	target.bot = target_brain
	var map: MapData = arena.get("map")
	var line := _open_line(map)
	if line.is_empty():
		_fail("no open line on this map")
		_finish()
		return
	var a: Vector2 = line[0]
	var b: Vector2 = line[1]
	target_brain.dash_dir = line[2]
	await _place(shooter, a)
	await _place(target, b)
	_calm()
	await _bullet_cases(a, b)
	await _wall_case(map, a)
	await _teleport_cases(map, a)
	await _sniper_cases(a, b)
	await _shield_cases(b)
	await _iframe_cases(a)
	_finish()

func _other() -> Player:
	var me: Player = arena.get("local_player")
	for p: Player in (arena.get("players") as Dictionary).values():
		if p != me and p.alive:
			return p
	return null

func _rec(p: Player) -> MatchServer.Rec:
	return server.players[p.id]

## Puts a player (and the host's record of it) at `pos`, like a respawn.
func _place(p: Player, pos: Vector2) -> void:
	var rec := _rec(p)
	p.correct(pos)
	rec.pos = pos
	rec.history.clear()
	rec.budget = MatchServer.MOVE_CAP
	rec.air_link = -1
	rec.last_state_time = MatchServer.now()
	rec.last_seq = int(p.get("_seq"))
	await _wait(0.25)

## Full health, no spawn shields, no i-frames on record.
func _calm() -> void:
	for p: Player in [shooter, target]:
		var rec := _rec(p)
		rec.hp = Player.MAX_HP
		rec.armor = 0
		var arms: ArsenalServer.Arms = server.arsenal._arms(p.id)
		arms.shield_until = 0.0
		arms.dash_rises.clear()

## Two floor points LINE_TILES apart with a clear line (walls, props), away
## from pickups and pads, and room beside the far one to dash into:
## [a, b, dash direction].
func _open_line(map: MapData) -> Array:
	var space: PhysicsDirectSpaceState2D = arena.get_world_2d().direct_space_state
	for y in range(1, map.height - 1):
		for x in range(1, map.width - LINE_TILES - 1):
			var a := (Vector2(x, y) + Vector2(0.5, 0.5)) * MapData.TILE
			var b := a + Vector2(LINE_TILES * MapData.TILE, 0)
			if not (_free_tile(map, a) and _free_tile(map, b)):
				continue
			if not (_ray_clear(space, a, b, 1 | 2 | 8) and _ray_clear(space, a + Vector2(0, 20), b + Vector2(0, 20), 1 | 2)
					and _ray_clear(space, a - Vector2(0, 20), b - Vector2(0, 20), 1 | 2)):
				continue
			for d: Vector2 in [Vector2.UP, Vector2.DOWN]:
				var end := b + d * 170.0
				if _ray_clear(space, b, end, 1 | 2 | 8) and _ray_clear(space, a, end, 1 | 2) and _free_tile(map, end):
					return [a, b, d]
	return []

func _free_tile(map: MapData, pos: Vector2) -> bool:
	var t := map.tile_of(pos)
	if not map.walkable(t.x, t.y) or map.has_prop(t.x, t.y) or map.tile_code(t.x, t.y) != MapData.FLOOR:
		return false
	for k: Array in map.pickups:
		if (k[1] as Vector2).distance_to(pos) < 120.0:
			return false
	for p: Vector2 in map.power_pads + map.powerup_pads:
		if p.distance_to(pos) < 120.0:
			return false
	return map.jump_near(pos, 150.0) < 0 and map.teleporter_near(pos, 150.0) < 0

func _ray_clear(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2, mask: int) -> bool:
	return space.intersect_ray(PhysicsRayQueryParameters2D.create(from, to, mask)).is_empty()

# --- Forging --------------------------------------------------------------------

## A shot by `p` (magazine and rate bucket topped up first); its id.
func _fire(p: Player, weapon: int, origin: Vector2, angle: float) -> int:
	var rec := _rec(p)
	rec.clip[weapon] = int(Weapons.def(weapon).mag)
	server.arsenal._arms(p.id).refill()
	_shot += 1
	var angles := PackedFloat32Array()
	for i in range(int(Weapons.def(weapon).pellets)):
		angles.append(angle)
	server.handle(p.id, [Proto.SHOT, rec.life, weapon, _shot, origin, angles])
	return _shot

func _hit(shot: int, pellet: int, at: Vector2, life := -1) -> void:
	var rec := _rec(shooter)
	server.handle(shooter.id, [Proto.HIT, rec.life if life < 0 else life, shot, pellet, 0, target.id, at])

## Runs `forge` and checks what the host did: "land" (damage, no reject),
## "reject" (one rejection, no damage), "block" (turned away by a shield or
## i-frames), "ignore" (an unknown shot: nothing at all), "accept" (a shot
## the host recorded, nothing hit).
func _expect(label: String, want: String, forge: Callable) -> void:
	var trec := _rec(target)
	var rej := server.rejected
	var blocked := server.arsenal.blocked
	var ignored := server.arsenal.ignored
	var hp := trec.hp
	forge.call()
	var got := "?"
	if server.rejected == rej + 1 and trec.hp == hp:
		got = "reject"
	elif server.rejected == rej and trec.hp < hp:
		got = "land"
	elif server.rejected == rej and trec.hp == hp and server.arsenal.blocked > blocked:
		got = "block"
	elif server.rejected == rej and trec.hp == hp and server.arsenal.ignored > ignored:
		got = "ignore"
	elif server.rejected == rej and trec.hp == hp:
		got = "accept"  # a shot the host took (no hit forged)
	if got == want:
		passed.append("%s: %s" % [label, want])
	else:
		_fail("%s: wanted %s, got %s (rejected %+d, hp %d->%d, blocked %+d)" % [label, want, got,
			server.rejected - rej, hp, trec.hp, server.arsenal.blocked - blocked])
	trec.hp = Player.MAX_HP
	trec.armor = 0

# --- Cases ----------------------------------------------------------------------

func _bullet_cases(a: Vector2, b: Vector2) -> void:
	var dir := (b - a).normalized()
	var ang := dir.angle()
	var surface := b - dir * Player.RADIUS
	var honest := _fire(shooter, Weapons.PISTOL, a, ang)
	_expect("honest pistol hit", "land", func() -> void: _hit(honest, 0, surface))
	_expect("reused pellet", "reject", func() -> void: _hit(honest, 0, surface))
	var s2 := _fire(shooter, Weapons.PISTOL, a, ang)
	_expect("pellet out of range", "reject", func() -> void: _hit(s2, 1, surface))
	var s3 := _fire(shooter, Weapons.PISTOL, a, ang + 0.4)
	_expect("hit off the pellet's line", "reject", func() -> void: _hit(s3, 0, surface))
	var s4 := _fire(shooter, Weapons.PISTOL, a, ang)
	_expect("hit sooner than the bullet flies", "reject", func() -> void: _hit(s4, 0, a + dir * 1000.0))
	var s5 := _fire(shooter, Weapons.PISTOL, a, ang)
	(server.arsenal._arms(shooter.id).shots[s5] as ArsenalServer.Shot).t -= Weapons.flight_time(Weapons.PISTOL) + 1.7
	_expect("hit after the shot expired", "reject", func() -> void: _hit(s5, 0, surface))
	var s6 := _fire(shooter, Weapons.PISTOL, a, ang)
	_expect("target was not there", "reject", func() -> void: _hit(s6, 0, a + dir * 110.0))
	var s7 := _fire(shooter, Weapons.PISTOL, a, ang)
	_expect("stale life", "reject", func() -> void: _hit(s7, 0, surface, _rec(shooter).life - 1))
	_expect("unknown shot", "ignore", func() -> void: _hit(987654321, 0, surface))
	_expect("shot from far off", "reject", func() -> void:
		_fire(shooter, Weapons.PISTOL, a + dir.orthogonal() * 300.0, ang))
	var s8 := _fire(shooter, Weapons.PISTOL, a, ang)
	_expect("second honest hit", "land", func() -> void: _hit(s8, 0, surface))

## A shot along a wall's face is fine; a hit beyond the wall is not.
func _wall_case(map: MapData, home: Vector2) -> void:
	var spot := Vector2.INF
	for y in range(1, map.height - 1):
		for x in range(1, map.width - 3):
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) * MapData.TILE
			if _free_tile(map, p) and map.is_wall(x + 1, y) and map.walkable(x + 2, y) and not map.has_prop(x + 2, y):
				spot = p
				break
		if spot != Vector2.INF:
			break
	if spot == Vector2.INF:
		_fail("no wall to test on")
		return
	await _place(shooter, spot)
	var s := _fire(shooter, Weapons.PISTOL, spot, 0.0)
	_expect("hit behind a wall", "reject", func() -> void: _hit(s, 0, spot + Vector2(2.0 * MapData.TILE, 0)))
	await _place(shooter, home)

## Maps with teleporters (reactor): a shot fired right after a hop can reach
## the host before the hop's state, so the host still has the player on the
## near pad. A shot from beside the far pad must count then; the same shot with
## the player nowhere near a pad must not.
func _teleport_cases(map: MapData, home: Vector2) -> void:
	if map.teleporters.is_empty():
		return
	var rec := _rec(shooter)
	var pad: Vector2 = map.teleporters[0]
	var far: Vector2 = map.teleporters[map.teleport_partner(0)]
	var out := map.teleport_exit(0, Vector2.RIGHT, Traversal.EXIT)
	for case: Array in [["shot just after a teleport hop", pad, "accept"], ["teleport-side shot far from any pad", home, "reject"]]:
		var rej := server.rejected
		rec.pos = case[1]  # what the host saw last (states run next frame)
		rec.budget = 0.0
		rec.last_state_time = MatchServer.now()
		_fire(shooter, Weapons.PISTOL, out + (out - far).normalized() * 22.0, 0.0)
		var got := "reject" if server.rejected == rej + 1 else ("accept" if server.rejected == rej else "?")
		if got == case[2]:
			passed.append("%s: %s" % [case[0], got])
		else:
			_fail("%s: wanted %s, got %s" % [case[0], case[2], got])
	await _place(shooter, home)

func _sniper_cases(a: Vector2, b: Vector2) -> void:
	var ang := (b - a).angle()
	var rec := _rec(shooter)
	var arms: ArsenalServer.Arms = server.arsenal._arms(shooter.id)
	arms.charge_seen = -10.0
	arms.charge_since = -10.0
	arms.prev_flags = 0
	_expect("sniper without a charge", "reject", func() -> void: _fire(shooter, Weapons.RIFLE, a, ang))
	# STATE seqs (30 a second): the host measures the charge in the client's time.
	var t := MatchServer.now()
	server.arsenal.on_state(rec, Proto.FLAG_CHARGE, t - Weapons.CHARGE_TIME - 0.02, 1000)
	server.arsenal.on_state(rec, Proto.FLAG_CHARGE, t, 1011)
	var rej := server.rejected
	var s := _fire(shooter, Weapons.RIFLE, a, ang)
	server.arsenal.on_state(rec, 0, t, 1012)
	if server.rejected != rej:
		_fail("charged sniper shot was refused")
		return
	passed.append("charged sniper shot: accept")
	_expect("charged sniper hit", "land", func() -> void: _hit(s, 0, b - (b - a).normalized() * Player.RADIUS))
	# 250 ms with jitter: the charge's first states came late or out of order
	# and the shot overtook its last ones. Seen by arrival it lasted 0.03 s.
	await _wait(Weapons.def(Weapons.RIFLE).rate + 0.1)
	t = MatchServer.now()
	server.arsenal.on_state(rec, Proto.FLAG_CHARGE, t - 0.05, 1105)
	server.arsenal.on_late_state(rec, Proto.FLAG_CHARGE, 1101)
	server.arsenal.on_state(rec, Proto.FLAG_CHARGE, t - 0.02, 1107)
	_expect("sniper shot after a jittery charge", "accept", func() -> void: _fire(shooter, Weapons.RIFLE, a, ang))
	server.arsenal.on_state(rec, 0, t, 1112)
	# A cheat: one charged state, then the shot at once.
	await _wait(Weapons.def(Weapons.RIFLE).rate + 0.1)
	t = MatchServer.now()
	server.arsenal.on_state(rec, Proto.FLAG_CHARGE, t, 1200)
	_expect("sniper shot after one charged state", "reject", func() -> void: _fire(shooter, Weapons.RIFLE, a, ang))
	server.arsenal.on_state(rec, 0, t, 1201)

## A fresh respawn's shield turns hits away until the player fires.
func _shield_cases(b: Vector2) -> void:
	var trec := _rec(target)
	server._respawn(trec)
	await _wait(0.15)
	await _place(target, b)
	var a: Vector2 = _rec(shooter).pos
	var dir := (b - a).normalized()
	if server.arsenal._arms(target.id).shield_until <= MatchServer.now():
		_fail("no spawn shield after a respawn")
		return
	var s := _fire(shooter, Weapons.PISTOL, a, dir.angle())
	_expect("hit on a spawn shield", "block", func() -> void: _hit(s, 0, b - dir * Player.RADIUS))
	# Firing drops it.
	_fire(target, Weapons.PISTOL, b, PI)
	var s2 := _fire(shooter, Weapons.PISTOL, a, dir.angle())
	_expect("hit once the shielded player fired", "land", func() -> void: _hit(s2, 0, b - dir * Player.RADIUS))

## A hit where the target was during the first 0.12 s of a dash is turned
## away; one after the dash lands.
func _iframe_cases(a: Vector2) -> void:
	_calm()
	var trec := _rec(target)
	await _wait(0.3)
	target_brain.dash = true
	var waited := 0.0
	while not (trec.flags & Proto.FLAG_DASH) and waited < 1.0:
		await get_tree().physics_frame
		waited += 1.0 / 60.0
	if not (trec.flags & Proto.FLAG_DASH):
		_fail("the target never dashed")
		return
	var at := trec.pos
	var s := _fire(shooter, Weapons.PISTOL, a, (at - a).angle())
	_expect("hit during dash i-frames", "block", func() -> void: _hit(s, 0, at))
	await _wait(0.6)
	var later := trec.pos
	var s2 := _fire(shooter, Weapons.PISTOL, a, (later - a).angle())
	_expect("hit after the dash", "land", func() -> void: _hit(s2, 0, later))

func _fail(msg: String) -> void:
	failures.append(msg)

func _finish() -> void:
	if _done:
		return
	_done = true
	var map_id := str(arena.get("map_id")) if arena != null else "?"
	print("[arsenal] map=%s passed=%d failed=%d rejected=%d blocked=%d :: %s" % [map_id, passed.size(),
		failures.size(), server.rejected if server != null else -1, server.arsenal.blocked if server != null else -1,
		", ".join(passed)])
	for f in failures:
		print("[arsenal] FAIL %s" % f)
	Net.leave()
	await get_tree().process_frame
	if failures.is_empty():
		Audio.quit_game()  # stops the music first: nothing left in use at exit
	else:
		get_tree().quit(1)
