extends Node
## The setup of tests/arsenal_showcase.gd (see there).

func _ready() -> void:
	_run()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _run() -> void:
	var arena: Node
	while true:
		arena = get_tree().current_scene
		if arena != null and arena.get("local_player") != null and (arena.get("local_player") as Player).alive \
				and arena.get("server") != null and (arena.get("server") as MatchServer).phase == MatchServer.Phase.PLAYING:
			break  # after the 3-2-1 countdown: GO takes power-ups back (ArsenalServer._start_match)
		await _wait(0.1)
	await _wait(2.0)
	var server: MatchServer = arena.get("server")
	var me: Player = arena.get("local_player")
	var kinds := [Powerups.Kind.DAMAGE, Powerups.Kind.HASTE, Powerups.Kind.SHIELD]
	var given := 0
	for rec: MatchServer.Rec in server.players.values():
		if rec.alive and given < kinds.size() and (rec.id == me.id or given > 0):
			server.arsenal._give_power(rec, kinds[given])
			given += 1
	var mine: MatchServer.Rec = server.players[me.id]
	mine.clip[Weapons.ROCKET] = 4
	me.take_weapon(Weapons.ROCKET)
	var t := MatchServer.now()
	server.arsenal._schedule(server.arsenal.slots[Powerups.SLOT_POWERUP], t + 3.0)
	server.arsenal._send_slot(Powerups.SLOT_POWERUP)
	server.arsenal._schedule(server.arsenal.slots[Powerups.SLOT_WEAPON], t + 8.0)
	server.arsenal._send_slot(Powerups.SLOT_WEAPON)
	print("[showcase] powers given to %d players, rockets to %s" % [given, me.player_name])
	# A rocket in flight: fired along the longest clear line once the local
	# player is alive 9 s in, saved 0.25 s later (test-output/showcase_rocket.png).
	while Time.get_ticks_msec() < 9000 or not me.alive:
		await get_tree().process_frame
	var space := me.get_world_2d().direct_space_state
	var best := 0.0
	var best_len := 0.0
	for i in range(16):
		var a := TAU * i / 16.0
		var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(me.global_position,
			me.global_position + Vector2.RIGHT.rotated(a) * 1500.0, 1 | 2))
		var length := 1500.0 if hit.is_empty() else me.global_position.distance_to(hit.position)
		if length > best_len:
			best_len = length
			best = a
	mine = server.players[me.id]
	mine.clip[Weapons.ROCKET] = maxi(1, mine.clip[Weapons.ROCKET])
	me.clip[Weapons.ROCKET] = maxi(1, me.clip[Weapons.ROCKET])
	me.weapon = Weapons.ROCKET
	me.aim = best
	me.call("_fire_round")
	await _wait(0.25)
	get_viewport().get_texture().get_image().save_png("res://test-output/showcase_rocket.png")
	print("[showcase] rocket fired along a %d px clear line, saved test-output/showcase_rocket.png" % best_len)
