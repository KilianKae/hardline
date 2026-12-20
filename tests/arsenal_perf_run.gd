extends Node
## `--perf` mode of tests/arsenal_showcase.gd: 8 players carrying only SMGs;
## 10 s of bots fighting, then 10 s of everyone holding the trigger and
## sweeping their aim (the worst case: ~100 rounds a second in the air).

const SECONDS := 10

var _lives := {}  # player id -> life seen by the previous _arm

## Holds the trigger, sweeps the aim, reloads when empty.
class Spray extends RefCounted:
	var turn := 0.0

	func think(me: Player, delta: float) -> Dictionary:
		turn += delta * 1.7
		var empty := me.clip[me.weapon] == 0
		return {"move": Vector2.ZERO, "aim": me.global_position + Vector2.RIGHT.rotated(turn + me.id) * 300.0,
			"fire": not empty, "dash": false, "grenade": false, "slot": -1, "cycle": 0, "last": false,
			"reload": empty}

func _ready() -> void:
	_run()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _run() -> void:
	var arena: Node
	while true:
		arena = get_tree().current_scene
		if arena != null and arena.get("local_player") != null and (arena.get("local_player") as Player).alive \
				and (arena.get("players") as Dictionary).size() >= 8 and arena.get("server") != null \
				and (arena.get("server") as MatchServer).phase == MatchServer.Phase.PLAYING:
			break  # after the 3-2-1 countdown (MatchFlow)
		await _wait(0.1)
	await _wait(1.0)
	var server: MatchServer = arena.get("server")
	await _phase(arena, server, "fight")
	for p: Player in (arena.get("players") as Dictionary).values():
		p.bot = Spray.new()
	await _phase(arena, server, "spray")
	Net.leave()
	await get_tree().process_frame
	preload("res://tests/test_quit.gd").now(get_tree())

func _phase(arena: Node, server: MatchServer, label: String) -> void:
	var arsenal: Arsenal = arena.get("arsenal")
	var samples := PackedFloat32Array()
	var bullets_max := 0
	var fired0 := arsenal.fired_by_weapon[Weapons.SMG]
	for i in range(SECONDS * 4):
		_arm(arena, server)
		await _wait(0.25)
		bullets_max = maxi(bullets_max, arsenal.projectiles.count())
		if i % 4 == 3:
			samples.append(Engine.get_frames_per_second())
	var total := 0.0
	var low := INF
	for f in samples:
		total += f
		low = minf(low, f)
	print("[perf] %s players=%d smg_rounds=%d bullets_live_max=%d fps_avg=%.0f fps_min=%.0f rejected=%d" % [label,
		(arena.get("players") as Dictionary).size(), arsenal.fired_by_weapon[Weapons.SMG] - fired0, bullets_max,
		total / samples.size(), low, server.rejected])

## Everyone alive carries an SMG (with rounds to spare) and nothing else;
## magazines are left alone (the host validates reloads). A player that just
## respawned waits a round: its respawn LOADOUT may still be on the way.
func _arm(arena: Node, server: MatchServer) -> void:
	for p: Player in (arena.get("players") as Dictionary).values():
		var rec: MatchServer.Rec = server.players.get(p.id)
		if rec == null or not p.alive or not p.owned:
			continue
		if int(_lives.get(p.id, -1)) != p.life:
			_lives[p.id] = p.life
			continue
		for w in range(Weapons.COUNT):
			if w == Weapons.SMG:
				continue
			rec.clip[w] = 0
			rec.ammo[w] = 0
			p.clip[w] = 0
			p.ammo[w] = 0
		rec.ammo[Weapons.SMG] = 180
		p.ammo[Weapons.SMG] = 180
		if p.weapon != Weapons.SMG:
			rec.clip[Weapons.SMG] = 30
			p.clip[Weapons.SMG] = 30
			p.switch_weapon(Weapons.SMG)
