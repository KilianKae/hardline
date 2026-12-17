extends Node
## The checks of tests/traversal_test.gd (see there), loaded at run time once
## the autoloads exist.

const TIMEOUT := 90.0

## Scripted input for the local player (Player.bot calls think() each frame).
class Brain extends RefCounted:
	var target := Vector2.INF

	func think(me: Player, _delta: float) -> Dictionary:
		var move := Vector2.ZERO
		if target != Vector2.INF and me.global_position.distance_to(target) > 4.0:
			move = (target - me.global_position).normalized()
		return {"move": move, "aim": me.global_position + Vector2.RIGHT * 100.0, "fire": false, "dash": false,
			"grenade": false, "slot": -1, "cycle": 0, "last": false, "reload": false}

var arena  # arena.gd (untyped: its fields are read dynamically)
var player: Player
var server: MatchServer
var brain := Brain.new()
var corrections := 0
var failures: Array[String] = []
var passed: Array[String] = []
var _elapsed := 0.0
var _saw_air := false
var _done := false

func _ready() -> void:
	Net.message.connect(_on_message)
	_run()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > TIMEOUT and not _done:
		_fail("timed out")
		_finish()
	if server != null and player != null and server.players.has(player.id):
		var rec: MatchServer.Rec = server.players[player.id]
		if rec.flags & Proto.FLAG_AIR and rec.air_link >= 0:
			_saw_air = true

func _on_message(_from: int, msg: Array) -> void:
	if int(msg[0]) == Proto.CORRECT:
		corrections += 1

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _run() -> void:
	while true:
		arena = get_tree().current_scene
		if arena != null and arena.get("local_player") != null and (arena.get("local_player") as Player).alive:
			break
		await _wait(0.1)
	player = arena.get("local_player")
	server = arena.get("server")
	player.bot = brain
	await _wait(0.3)
	var map: MapData = arena.get("map")
	for i in range(map.teleporters.size()):
		if map.teleport_partner(i) >= 0:
			await _teleport_run(map, i)
	for j in range(map.jumps.size()):
		await _jump_run(map, j)
	await _forged(map)
	_finish()

## Puts the player (and the host's record of it) at `pos`, like a respawn.
func _place(pos: Vector2) -> void:
	brain.target = Vector2.INF
	var rec: MatchServer.Rec = server.players[player.id]
	player.correct(pos)
	rec.pos = pos
	rec.history.clear()
	rec.budget = MatchServer.MOVE_CAP
	rec.air_link = -1
	rec.last_state_time = MatchServer.now()
	rec.last_seq = int(player.get("_seq"))  # drop states still queued from before
	await _wait(0.25)

## A walkable neighbour tile of the tile at `centre` that holds no pad,
## prop, landing or teleporter.
func _approach(map: MapData, centre: Vector2) -> Vector2:
	var t := map.tile_of(centre)
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var n := t + d
		var spot := (Vector2(n) + Vector2(0.5, 0.5)) * MapData.TILE
		if map.walkable(n.x, n.y) and not map.has_prop(n.x, n.y) and map.jump_near(spot, 1.0) < 0 \
				and map.teleporter_near(spot, 1.0) < 0 and map.landings.find(spot) < 0:
			return spot
	return Vector2.INF

func _teleport_run(map: MapData, i: int) -> void:
	var label := "teleport %d->%d" % [i, map.teleport_partner(i)]
	var start := _approach(map, map.teleporters[i])
	if start == Vector2.INF:
		_fail("%s: no free tile beside it" % label)
		return
	await _place(start)
	var before_rej := server.rejected
	var before_cor := corrections
	brain.target = map.teleporters[i]
	var partner := map.teleporters[map.teleport_partner(i)]
	var t := 0.0
	while player.global_position.distance_to(partner) > 80.0 and t < 2.0:
		await _wait(0.05)
		t += 0.05
	brain.target = Vector2.INF
	await _wait(0.5)
	var rec: MatchServer.Rec = server.players[player.id]
	if player.global_position.distance_to(partner) > 80.0:
		_fail("%s: never arrived (at %s)" % [label, player.global_position])
	elif rec.pos.distance_to(player.global_position) > 20.0:
		_fail("%s: host has %s, player %s" % [label, rec.pos, player.global_position])
	elif server.rejected != before_rej or corrections != before_cor:
		_fail("%s: host rejected %d state(s), %d correction(s)" % [label, server.rejected - before_rej,
			corrections - before_cor])
	else:
		passed.append(label)

func _jump_run(map: MapData, j: int) -> void:
	var pad: Vector2 = map.jumps[j][0]
	var landing: Vector2 = map.jumps[j][1]
	var label := "jump %d" % j
	var start := _approach(map, pad)
	if start == Vector2.INF:
		_fail("%s: no free tile beside it" % label)
		return
	await _place(start)
	var before_rej := server.rejected
	var before_cor := corrections
	_saw_air = false
	brain.target = pad
	var t := 0.0
	while not player.travel.flying and t < 2.0:
		await _wait(0.02)
		t += 0.02
	brain.target = Vector2.INF
	var client_air := player.flags & Proto.FLAG_AIR != 0
	await _wait(Traversal.FLIGHT_TIME + 0.5)
	var rec: MatchServer.Rec = server.players[player.id]
	if not client_air:
		_fail("%s: never took off" % label)
	elif player.global_position.distance_to(landing) > 40.0:
		_fail("%s: landed at %s, landing is %s" % [label, player.global_position, landing])
	elif not _saw_air:
		_fail("%s: the host never saw the flight (FLAG_AIR)" % label)
	elif rec.air_link != -1 or rec.flags & Proto.FLAG_AIR:
		_fail("%s: the host still thinks it is airborne" % label)
	elif server.rejected != before_rej or corrections != before_cor:
		_fail("%s: host rejected %d state(s), %d correction(s)" % [label, server.rejected - before_rej,
			corrections - before_cor])
	else:
		passed.append(label)

## Forged states the host must refuse: [label, from, to, flags].
func _forged(map: MapData) -> void:
	var cases := []
	var floor_tile := Vector2i(-1, -1)
	var codes_done := {}
	for y in range(map.height):
		for x in range(map.width):
			var spot := (Vector2(x, y) + Vector2(0.5, 0.5)) * MapData.TILE
			if floor_tile.x < 0 and map.walkable(x, y) and not map.has_prop(x, y) and map.is_wall(x + 1, y) \
					and map.jump_near(spot, 200.0) < 0 and map.teleporter_near(spot, 200.0) < 0:
				floor_tile = Vector2i(x, y)
			var code := map.tile_code(x, y)
			if (code == MapData.PIT or code == MapData.LOW) and not codes_done.has(code) \
					and map.jump_near(spot, 200.0) < 0:
				var from := _approach(map, spot)
				if from != Vector2.INF:
					codes_done[code] = true
					cases.append(["standing on %s" % ("a pit" if code == MapData.PIT else "low cover"),
						from, spot, Proto.FLAG_ALIVE])
	if floor_tile.x >= 0:
		var at := (Vector2(floor_tile) + Vector2(0.5, 0.5)) * MapData.TILE
		cases.append(["inside a wall", at, at + Vector2(MapData.TILE, 0), Proto.FLAG_ALIVE])
		cases.append(["airborne without a pad", at, at + Vector2(0, 8), Proto.FLAG_ALIVE | Proto.FLAG_AIR])
		if map.teleporters.size() >= 2:
			cases.append(["teleport hop far from a teleporter", at,
				map.teleporters[1] + Vector2(Traversal.EXIT, 0), Proto.FLAG_ALIVE])
	for c: Array in cases:
		await _place(c[1])
		var rec: MatchServer.Rec = server.players[player.id]
		var before := server.rejected
		rec.last_seq += 1000  # the player's own states (older seq) are now ignored
		server.handle(player.id, [Proto.STATE, rec.life, rec.last_seq + 1, c[2], 0.0, Weapons.PISTOL, c[3]])
		if server.rejected == before + 1 and rec.pos == c[1]:
			passed.append("refused " + str(c[0]))
		else:
			_fail("forged state '%s' was accepted" % c[0])
		await _place(c[1])

func _fail(msg: String) -> void:
	failures.append(msg)

func _finish() -> void:
	if _done:
		return
	_done = true
	var map_id := str(arena.get("map_id")) if arena != null else "?"
	print("[traversal] map=%s passed=%d failed=%d rejected=%d :: %s" % [map_id, passed.size(),
		failures.size(), server.rejected if server != null else -1, ", ".join(passed)])
	for f in failures:
		print("[traversal] FAIL %s" % f)
	Net.leave()
	await get_tree().process_frame
	if failures.is_empty():
		Audio.quit_game()  # stops the music first: nothing left in use at exit
	else:
		get_tree().quit(1)
