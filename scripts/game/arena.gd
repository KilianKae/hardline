extends Node2D
## The match scene. Builds the map (maps/<id>.txt, WorldBuilder), then runs the
## same replication code on every peer: it turns host messages (welcome,
## snapshots, events) into players, props, pickups, grenades and effects.
## On the host it also owns a MatchServer, which receives every client
## message (its own player's through the Net loopback).
## Between matches the world is rebuilt in place on the voted map
## (change_map); MatchLoop runs the phases, results, vote, looks and emotes.

## The world was rebuilt for another map (props, pickups, map_features new).
signal map_changed

const MAP_DIR := "res://maps/"
const INTERP_DELAY := 0.1
## Bots hear gunfire and explosions for this long.
const NOISE_MEMORY := 3.0
const AMBIENT := Color(0.46, 0.49, 0.6)

var map: MapData
## Match rules, from Settings on the host and the welcome on clients.
var map_id := "arena"
var mode := "ffa"
var fog_enabled := true
var server: MatchServer
var players := {}
var props: Array[Prop] = []
var pickups: Array[Pickup] = []
## Pads and zones the modes and the arsenal light up (WorldBuilder.build).
var map_features := {}
## `--overview`: the camera shows the whole map (screenshots, map review).
var overview := OS.get_cmdline_user_args().has("--overview")
var local_player: Player
var phase := MatchServer.Phase.PLAYING
var time_left := 0.0
var frag_limit := 20
var winner := -1

var floor_layer: Node2D
var decal_layer: Node2D
var pickup_layer: Node2D
var prop_layer: Node2D
var player_layer: Node2D
var grenade_layer: Node2D
var fx_layer: Node2D
var wall_layer: Node2D
var camera: CameraRig
var hud: Node  # hud.gd
var fog: Fog
## Presentation only: effects, camera juice, callouts (juice.gd).
var juice: Juice
## Phases, results, vote, looks, emotes and soft fog as this peer sees them.
var loop: MatchLoop
## Projectiles, missiles, power pads and power-ups (arsenal.gd).
var arsenal: Arsenal
## The game mode on this peer: teams, scores, hill, markers (mode_view.gd).
var modes: ModeView

var _grenades := {}   # gid -> Grenade
var _predicted := {}  # token -> Grenade (own throws not confirmed yet)
var _clock_offset := 0.0
var _clock_ready := false
var _elapsed := 0.0
var _hits_confirmed := 0
var _kills_seen := 0
var _snaps := 0
var _snap_rows := 0
## Kills per source (weapon id, grenade, barrel) for the test summary.
var _kills_by := {}
## Recent gunfire and explosions bots can hear: [time, pos, source_id].
var _noises: Array = []
var _nav: BotNav
var _ambient: CanvasModulate
## What WorldBuilder added to the arena itself (fog, lamps, lights).
var _world_extras: Array[Node] = []
var _soak_next := 60.0

func _ready() -> void:
	if not Net.active():
		# Started straight from the editor: practice as a LAN host.
		Net.host_lan(Settings.port)
	var rules: Dictionary = Net.welcome_state if Net.is_client() else {}
	map_id = str(rules.get("map", Settings.map_name))
	mode = str(rules.get("mode", Settings.game_mode))
	fog_enabled = bool(rules.get("fog", Settings.fog))
	if not FileAccess.file_exists(MAP_DIR + map_id + ".txt"):
		map_id = "arena"
	map = MapData.load_file(MAP_DIR + map_id + ".txt")
	_build_layers()
	_build_world()
	camera = CameraRig.new()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(map.pixel_size().x)
	camera.limit_bottom = int(map.pixel_size().y)
	camera.position = map.pixel_size() / 2.0
	add_child(camera)
	camera.make_current()
	juice = Juice.new()
	juice.setup(self)
	add_child(juice)
	arsenal = Arsenal.new().setup(self)
	add_child(arsenal)
	hud = preload("res://scripts/ui/hud.gd").new()
	hud.set("arena", self)
	add_child(hud)
	loop = MatchLoop.new()
	loop.setup(self)
	add_child(loop)
	add_child(preload("res://scripts/ui/hints.gd").new(self))
	Audio.play_music(Audio.ARENA_TRACKS.pick_random())
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	modes = ModeView.new()
	modes.setup(self)  # listens to Net after the arena
	add_child(modes)
	if Net.is_host():
		server = MatchServer.new(self, map)
		server.add_local(Net.local_id, Settings.player_name)
	Net.set_dispatch(true)
	_soak_map()

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.set_dispatch(false)

# --- World -------------------------------------------------------------------

func _layer(z: int) -> Node2D:
	var n := Node2D.new()
	n.z_index = z
	add_child(n)
	return n

func _build_layers() -> void:
	_ambient = CanvasModulate.new()
	_ambient.color = map.ambient
	add_child(_ambient)
	floor_layer = _layer(-20)
	decal_layer = _layer(-15)
	pickup_layer = _layer(-10)
	prop_layer = _layer(0)
	player_layer = _layer(5)
	grenade_layer = _layer(6)
	wall_layer = _layer(10)
	fx_layer = _layer(12)

func _build_world() -> void:
	var before := {}
	for c in get_children():
		before[c] = true
	map_features = WorldBuilder.build(self, map)
	_world_extras.clear()
	for c in get_children():
		if not before.has(c):
			_world_extras.append(c)

## Rebuilds the world in place for the next match (host: MatchServer.change_map;
## clients: the MAP message): frees walls, props, pickups, features, lamps,
## decals, corpses, grenades and the fog, builds `id` with WorldBuilder and
## resets the camera limits and the bots' navigation. Players stay; the host
## respawns them right after. False when the map file is missing.
func change_map(id: String, new_mode: String) -> bool:
	if not FileAccess.file_exists(MAP_DIR + id + ".txt"):
		push_warning("change_map: no map '%s'" % id)
		return false
	for layer: Node2D in [floor_layer, decal_layer, pickup_layer, prop_layer, wall_layer, grenade_layer, fx_layer]:
		for c in layer.get_children():
			layer.remove_child(c)  # out of the physics space now, not at the end of the frame
			c.queue_free()
	for n in _world_extras:
		if is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_world_extras.clear()
	props.clear()
	pickups.clear()
	map_features = {}
	_grenades.clear()
	_predicted.clear()
	_noises.clear()
	_nav = null
	map_id = id
	mode = new_mode
	map = MapData.load_file(MAP_DIR + id + ".txt")
	_ambient.color = map.ambient
	_build_world()
	camera.limit_right = int(map.pixel_size().x)
	camera.limit_bottom = int(map.pixel_size().y)
	camera.position = map.pixel_size() / 2.0
	camera.reset_smoothing()
	# Fresh brains: no paths, props or pickups of the old map.
	for p: Player in players.values():
		if p.bot != null:
			# Quick play: the ladder may have moved the level at the last match's end.
			p.bot = BotBrain.new(Settings.bot_skill if MatchServer.ladder_match and not p.is_local else (p.bot as BotBrain).skill)
	print("[loop] id=%d map %s (%s) props=%d pickups=%d" % [Net.local_id, map_id, map.name, props.size(), pickups.size()])
	map_changed.emit()
	_soak_map()
	return true

# --- Queries used by players, bots and the server ------------------------------

func clock_now() -> float:
	return Net.now() if Net.is_host() else Net.now() + _clock_offset

func render_time() -> float:
	return clock_now() - INTERP_DELAY

func match_running() -> bool:
	return phase == MatchServer.Phase.PLAYING

func input_blocked() -> bool:
	return hud != null and bool(hud.call("blocks_input"))

func all_players() -> Array:
	return players.values()

func goal_points() -> Array:
	var out: Array = map.spawns.duplicate()
	for p: Pickup in pickups:
		if p.available:
			out.append(p.global_position)
	return out

func grenade_position(gid: int, fallback: Vector2) -> Vector2:
	var g: Grenade = _grenades.get(gid)
	return g.global_position if g != null and is_instance_valid(g) else fallback

func player_name(id: int) -> String:
	var p: Player = players.get(id)
	return p.player_name if p != null else "?"

## The shared pathfinding grid for bots (built on first use).
func bot_nav() -> BotNav:
	if _nav == null:
		_nav = BotNav.new(map)
	return _nav

## Gunfire and explosions of the last NOISE_MEMORY seconds: [time, pos, source_id].
func recent_noises() -> Array:
	var t := Net.now()
	while not _noises.is_empty() and t - float(_noises[0][0]) > NOISE_MEMORY:
		_noises.pop_front()
	return _noises

## Gunfire (source: the shooter) or an explosion (-1) bots can hear.
func noise(pos: Vector2, source: int) -> void:
	_noises.append([Net.now(), pos, source])
	if loop != null and players.has(source):
		loop.shot_heard(players[source], pos)  # soft fog: shooter revealed, gunfire marker
	if _noises.size() > 64:
		_noises.pop_front()

## Adds camera shake trauma (0..1, shake grows with trauma²; scaled by the
## shake settings in the camera rig).
func shake(trauma: float) -> void:
	camera.add_trauma(trauma)

# --- Frame -------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if server != null:
		server.tick(delta)
	if phase == MatchServer.Phase.PLAYING and not Net.is_host():
		time_left = maxf(0.0, time_left - delta)

func _process(delta: float) -> void:
	_elapsed += delta
	_update_camera(delta)
	_update_fog()
	if Settings.soak and _elapsed >= _soak_next:
		_soak_next += 60.0
		print("[soak] t=%.0f %s fps=%d" % [_elapsed, _soak_counts(), Engine.get_frames_per_second()])
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		Settings.quit_after = 0.0
		_print_summary()
		Audio.quit_game()

func _update_camera(delta: float) -> void:
	if overview:
		var fit := get_viewport_rect().size / map.pixel_size()
		camera.zoom = Vector2.ONE * minf(fit.x, fit.y)
		camera.position = map.pixel_size() / 2.0
		camera.limit_left = -100000
		camera.limit_top = -100000
		camera.limit_right = 100000
		camera.limit_bottom = 100000
		return
	camera.follow(local_player if local_player != null and local_player.alive else null, delta)

## Fog of war: rebuild the visible area and fade remote players in or out
## by line of sight from the local player (or where it fell).
func _update_fog() -> void:
	fog.visible = fog_enabled
	if local_player == null:
		return
	if not fog_enabled:
		for p: Player in players.values():
			p.fog_visible = p.alive and not p.host_hidden
			p.fog_reveal = false
		return
	var eye := local_player.global_position
	var view_size := get_viewport_rect().size / camera.zoom
	fog.update_view(eye, Rect2(camera.get_screen_center_position() - view_size / 2.0, view_size))
	var space := get_world_2d().direct_space_state
	for p: Player in players.values():
		if p == local_player or not p.alive or p.host_hidden:
			p.fog_visible = false
			p.fog_reveal = false
			continue
		p.fog_visible = _line_of_sight(space, eye, p.global_position) or modes.seen_through_fog(p)
		# Soft fog: shooters for a moment and very close enemies show through.
		p.fog_reveal = not p.fog_visible and loop.revealed(p, eye)

func _line_of_sight(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2) -> bool:
	var side := (to - from).orthogonal().normalized() * Player.RADIUS
	for target: Vector2 in [to, to + side, to - side]:
		var q := PhysicsRayQueryParameters2D.create(from, target, 1)
		if space.intersect_ray(q).is_empty():
			return true
	return false

## --soak: node and object counts once a fresh world has settled (the same
## map must count the same every time it comes back).
func _soak_map() -> void:
	if Settings.soak:
		loop._later(1.5, func() -> void: print("[soak] map %s %s" % [map_id, _soak_counts()]))

static func _soak_counts() -> String:
	return "nodes=%d objects=%d orphans=%d resources=%d mem_mb=%.1f" % [
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0]

func _print_summary() -> void:
	var lp := local_player
	print("[summary] rows_per_snap=%.2f id=%d role=%s players=%d kills=%d deaths=%d shots=%d confirmed_hits=%d kill_events=%d rejected=%d dropped=%d alive=%s" % [
		_snap_rows / maxf(1.0, _snaps), Net.local_id, "host" if Net.is_host() else "client", players.size(),
		lp.kills if lp else -1, lp.deaths if lp else -1, arsenal.shots_fired, _hits_confirmed, _kills_seen,
		server.rejected if server else -1, Net.dropped_messages, str(lp.alive) if lp else "?"])
	print("[summary] fps=%d fps_min=%d" % [Engine.get_frames_per_second(), juice.fps_min])
	var by := []
	for source: int in _kills_by:
		var label := str(Weapons.def(source).short) if Weapons.valid_id(source) else Weapons.source_name(source)
		by.append("%s=%d" % [label, _kills_by[source]])
	print("[arsenal] id=%d kills_by %s" % [Net.local_id, " ".join(by)])
	print("[arsenal] id=%d %s%s" % [Net.local_id, arsenal.summary(), " blocked=%d ignored=%d friendly=%d" % [server.arsenal.blocked,
		server.arsenal.ignored, server.arsenal.friendly] if server else ""])
	var scores := []
	for p: Player in players.values():
		scores.append("%s%s=%d/%d" % [p.player_name, "[bot]" if p.is_bot else "", p.kills, p.deaths])
	print("[scores] id=%d %s" % [Net.local_id, " ".join(scores)])
	print("[mode] id=%d %s" % [Net.local_id, modes.summary()])
	if server != null:
		print("[mode-host] %s" % server.mode.summary())
	loop.print_summary()

# --- Session -----------------------------------------------------------------

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func leave_match() -> void:
	if Party.leave_game():
		return
	Net.leave()
	Settings.menu_notice = ""
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")

# --- Messages ----------------------------------------------------------------

func _on_message(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if kind in Proto.FROM_CLIENT:
		if server != null:
			server.handle(from, msg)
		return
	if kind >= Proto.FLOW and kind <= Proto.FLOW + 9:
		loop.handle(msg)  # match loop messages 60-69
		return
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.SNAP: _on_snap(msg)
		Proto.JOINED: _on_joined(msg)
		Proto.LEFT: _on_left(msg[1])
		Proto.DAMAGE: _on_damage(msg)
		Proto.KILL: _on_kill(msg)
		Proto.RESPAWN: _on_respawn(msg)
		Proto.LOADOUT: _on_loadout(msg)
		Proto.PICKUP: _on_pickup(msg)
		Proto.PROP: _on_prop(msg)
		Proto.GRENADE: _on_grenade(msg)
		Proto.EXPLODE: _on_explode(msg)
		Proto.MATCH: _on_match(msg)
		Proto.CORRECT: _on_correct(msg)
	arsenal.on_message(kind, msg)

func _add_player(id: int, pname: String, color: int, is_bot := false) -> Player:
	if players.has(id):
		return players[id]
	var p := Player.new()
	var is_me := id == Net.local_id
	# The host simulates its bots itself: they are owned like its own player.
	var host_bot := Net.is_host() and Net.is_bot(id)
	p.is_bot = is_bot
	p.setup(id, pname, color, is_me, self, host_bot)
	if is_me:
		local_player = p
		if Settings.bot:
			p.bot = BotBrain.new(Settings.self_skill if Settings.self_skill >= 0 else Settings.bot_skill)
	elif host_bot:
		p.bot = BotBrain.new(Settings.bot_skill)
	player_layer.add_child(p)
	players[id] = p
	return p

func _on_welcome(state: Dictionary) -> void:
	phase = int(state.get("phase", 0)) as MatchServer.Phase
	time_left = float(state.get("time_left", 0.0))
	frag_limit = int(state.get("frag_limit", 20))
	winner = int(state.get("winner", -1))
	for row: Variant in state.get("players", []):
		if not row is Array or (row as Array).size() != 9:
			continue
		var r: Array = row
		var p := _add_player(int(r[0]), str(r[1]), int(r[2]), bool(r[8]))
		p.kills = int(r[3])
		p.deaths = int(r[4])
		if bool(r[5]):
			p.respawn(r[7] as Vector2, int(r[6]))
		else:
			p.life = int(r[6])
		if p != local_player:
			p.set_host_hidden(true)
	var prop_rows: Array = state.get("props", [])
	for i in range(mini(prop_rows.size(), props.size())):
		var pr: Variant = prop_rows[i]
		if pr is Array and (pr as Array).size() == 2:
			props[i].apply(int(pr[0]), bool(pr[1]), fx_layer, decal_layer)
	var pickup_rows: Array = state.get("pickups", [])
	for i in range(mini(pickup_rows.size(), pickups.size())):
		pickups[i].set_available(bool(pickup_rows[i]))
	loop.welcome(state)  # looks, phase timer, results or vote under way
	if phase == MatchServer.Phase.ENDED:
		hud.call("show_results", winner)

func _on_snap(msg: Array) -> void:
	var t: float = msg[2]
	_observe_clock(t)
	time_left = float(msg[4])
	var rows: Array = msg[3]
	if rows.size() % Proto.ROW_SIZE != 0:
		return
	var present := {}
	_snaps += 1
	_snap_rows += rows.size() / Proto.ROW_SIZE
	for i in range(0, rows.size(), Proto.ROW_SIZE):
		var p: Player = players.get(rows[i])
		if p == null or typeof(rows[i + 1]) != TYPE_VECTOR2:
			continue
		present[p] = true
		p.set_health(int(rows[i + 5]), int(rows[i + 6]))
		if not p.owned:
			p.set_host_hidden(false)
			p.push_snapshot(t, rows[i + 1], float(rows[i + 2]), int(rows[i + 3]), int(rows[i + 4]))
	# Fog of war: players the host left out are behind walls for us.
	for p: Player in players.values():
		if not p.owned and not present.has(p):
			p.set_host_hidden(true)

func _observe_clock(host_t: float) -> void:
	if Net.is_host():
		return
	var sample := host_t - Net.now()
	if not _clock_ready or absf(sample - _clock_offset) > 0.5:
		_clock_offset = sample
		_clock_ready = true
	elif sample > _clock_offset:
		_clock_offset = lerpf(_clock_offset, sample, 0.2)
	else:
		_clock_offset = lerpf(_clock_offset, sample, 0.02)

func _on_joined(msg: Array) -> void:
	var id: int = msg[1]
	if players.has(id):
		return
	_add_player(id, str(msg[2]), int(msg[3]), bool(msg[4]))
	hud.call("notice", "%s joined" % str(msg[2]), Player.COLORS[int(msg[3]) % Player.COLORS.size()])

func _on_left(id: int) -> void:
	var p: Player = players.get(id)
	if p == null:
		return
	hud.call("notice", "%s left" % p.player_name, Color(0.7, 0.7, 0.75))
	players.erase(id)
	p.queue_free()

func _on_damage(msg: Array) -> void:
	var victim: Player = players.get(msg[1])
	var attacker: int = msg[2]
	var amount: int = msg[3]
	if victim == null:
		return
	victim.set_health(int(msg[4]), int(msg[5]))
	if attacker == Net.local_id and victim != local_player:
		_hits_confirmed += 1
	juice.damage(victim, attacker, amount)

func _on_kill(msg: Array) -> void:
	_kills_seen += 1
	var victim: Player = players.get(msg[1])
	var killer: Player = players.get(msg[2])
	var weapon: int = msg[3]
	_kills_by[weapon] = int(_kills_by.get(weapon, 0)) + 1
	if killer != null:
		killer.kills = int(msg[4])
	if victim != null:
		victim.deaths = int(msg[5])
		if victim.alive:
			juice.kill_burst(victim, killer, msg[6])
		victim.die()
		Audio.at("death", msg[6], -2.0)
	hud.call("killfeed", killer, victim, weapon)
	juice.kill(victim, killer)
	if killer == local_player and victim != local_player:
		hud.call("notice", "You fragged %s" % (victim.player_name if victim else "?"), Color(1.0, 0.85, 0.4))
	if victim == local_player:
		hud.call("show_death", killer, weapon)

func _on_respawn(msg: Array) -> void:
	var p: Player = players.get(msg[1])
	if p == null:
		return
	p.respawn(msg[3], int(msg[2]))
	if not p.owned:
		# Others' spawn points are not sent; it shows once a snapshot does.
		p.set_host_hidden(true)
		return
	if p == local_player:
		Audio.at("respawn", p.global_position, -6.0)
		camera.position = p.global_position
		hud.call("hide_death")

func _on_loadout(msg: Array) -> void:
	if local_player != null:
		local_player.apply_loadout(msg[1], msg[2], int(msg[3]))

## Host: messages the authority addressed to one of its bots.
func _on_bot_message(id: int, msg: Array) -> void:
	var p: Player = players.get(id)
	if p == null or not p.owned or p == local_player:
		return
	match int(msg[0]):
		Proto.LOADOUT: p.apply_loadout(msg[1], msg[2], int(msg[3]))
		Proto.CORRECT:
			if int(msg[1]) == p.life:
				p.correct(msg[2])

func _on_pickup(msg: Array) -> void:
	var i: int = msg[1]
	if i < 0 or i >= pickups.size():
		return
	var k := pickups[i]
	var available: bool = msg[2]
	k.set_available(available)
	if available:
		return
	var by: Player = players.get(msg[3])
	if by != null and by.owned:
		by.apply_pickup(k.kind)
	if by == local_player and by != null:
		Audio.flat("pickup_weapon" if k.is_weapon() else "pickup", -4.0)
		hud.call("notice", k.label(), Pickup.COLORS[k.kind])
	else:
		Audio.at("pickup", k.global_position, -10.0)

func _on_prop(msg: Array) -> void:
	var i: int = msg[1]
	if i >= 0 and i < props.size():
		props[i].apply(int(msg[2]), bool(msg[3]), fx_layer, decal_layer)

func spawn_grenade(gid: int, thrower: int, token: int, origin: Vector2, vel: Vector2) -> Grenade:
	var g := Grenade.new()
	g.setup(gid, thrower, token, origin, vel)
	grenade_layer.add_child(g)
	if gid >= 0:
		_grenades[gid] = g
	else:
		_predicted[token] = g
	return g

func _on_grenade(msg: Array) -> void:
	var gid: int = msg[1]
	var thrower: int = msg[2]
	var token: int = msg[3]
	var tp: Player = players.get(thrower)
	if tp != null and tp.owned and _predicted.has(token):
		var g: Grenade = _predicted[token]
		_predicted.erase(token)
		if is_instance_valid(g):
			g.gid = gid
			_grenades[gid] = g
			if Net.is_host():
				# The host's prediction is the authority: restart it from the
				# accepted throw so its fuse and path match the server's.
				g.queue_free()
				spawn_grenade(gid, thrower, token, msg[4], msg[5])
			return
	spawn_grenade(gid, thrower, token, msg[4], msg[5])
	var p: Player = players.get(thrower)
	if p != null and p != local_player:
		Audio.at("throw", p.global_position, -4.0)

func _on_explode(msg: Array) -> void:
	var pos: Vector2 = msg[1]
	var radius: float = msg[2]
	var gid: int = msg[3]
	if gid >= 0 and _grenades.has(gid):
		var g: Grenade = _grenades[gid]
		_grenades.erase(gid)
		if is_instance_valid(g):
			g.queue_free()
	Fx.explosion(fx_layer, decal_layer, pos, radius)
	Audio.at("explosion_big" if int(msg[4]) == Weapons.BLAST_ROCKET else "explosion", pos, 2.0)
	juice.explode(pos, radius)
	noise(pos, -1)

func _on_match(msg: Array) -> void:
	var new_phase := int(msg[1]) as MatchServer.Phase
	var old := phase
	phase = new_phase
	time_left = float(msg[2])
	frag_limit = int(msg[3])
	winner = int(msg[4])
	if phase == MatchServer.Phase.ENDED:
		Audio.flat("match_end", -2.0)
		if old != MatchServer.Phase.ENDED:
			juice.match_ended(winner)  # slow motion, then the results
		else:
			hud.call("show_results", winner)
	elif old != MatchServer.Phase.PLAYING:
		# A new match after the results and the vote: it counts down first.
		for p: Player in players.values():
			p.kills = 0
			p.deaths = 0
		juice.match_started()
		hud.call("hide_results")
		hud.call("notice", "%s · %s" % [map.name, hud.call("goal_text")], Color(1.0, 0.85, 0.4))
		loop.match_started()

func _on_correct(msg: Array) -> void:
	if local_player != null and int(msg[1]) == local_player.life:
		local_player.correct(msg[2])
