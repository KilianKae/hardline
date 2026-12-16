extends Node2D
## The match scene. Builds the arena from maps/arena.txt, then runs the
## same replication code on every peer: it turns host messages (welcome,
## snapshots, events) into players, props, pickups, grenades and effects.
## On the host it also owns a MatchServer, which receives every client
## message (its own player's through the Net loopback).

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
var camera: Camera2D
var hud: Node  # hud.gd
var fog: Fog

var _grenades := {}   # gid -> Grenade
var _predicted := {}  # token -> Grenade (own throws not confirmed yet)
var _clock_offset := 0.0
var _clock_ready := false
var _shake := 0.0
var _elapsed := 0.0
var _shots_fired := 0
var _hits_confirmed := 0
var _kills_seen := 0
var _snaps := 0
var _snap_rows := 0
## Recent gunfire and explosions bots can hear: [time, pos, source_id].
var _noises: Array = []
var _nav: BotNav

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
	camera = Camera2D.new()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(map.pixel_size().x)
	camera.limit_bottom = int(map.pixel_size().y)
	camera.position = map.pixel_size() / 2.0
	add_child(camera)
	camera.make_current()
	hud = preload("res://scripts/ui/hud.gd").new()
	hud.set("arena", self)
	add_child(hud)
	Audio.music(true)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Net.message.connect(_on_message)
	Net.bot_message.connect(_on_bot_message)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_gone.connect(_on_peer_gone)
	if Net.is_host():
		server = MatchServer.new(self, map)
		server.add_local(Net.local_id, Settings.player_name)
	Net.set_dispatch(true)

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
	var ambient := CanvasModulate.new()
	ambient.color = AMBIENT
	add_child(ambient)
	floor_layer = _layer(-20)
	decal_layer = _layer(-15)
	pickup_layer = _layer(-10)
	prop_layer = _layer(0)
	player_layer = _layer(5)
	grenade_layer = _layer(6)
	wall_layer = _layer(10)
	fx_layer = _layer(12)

func _build_world() -> void:
	var size := map.pixel_size()
	var floor_sprite := Sprite2D.new()
	floor_sprite.texture = Fx.tex("floor")
	floor_sprite.centered = false
	floor_sprite.region_enabled = true
	floor_sprite.region_rect = Rect2(Vector2.ZERO, size)
	floor_sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	floor_layer.add_child(floor_sprite)
	var wall_tex := Fx.tex("wall")
	for r: Rect2 in map.wall_rects():
		var body := StaticBody2D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = r.get_center()
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = r.size
		shape.shape = rect
		body.add_child(shape)
		wall_layer.add_child(body)
		var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		var shadow := Polygon2D.new()
		shadow.polygon = pts
		shadow.position = Vector2(7, 9)
		shadow.color = Color(0, 0, 0, 0.4)
		shadow.z_index = -1
		shadow.light_mask = 2
		wall_layer.add_child(shadow)
		var top := Polygon2D.new()
		top.polygon = pts
		top.texture = wall_tex
		top.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		top.light_mask = 2  # lit, but never shadowed by its own occluder
		wall_layer.add_child(top)
		var edge := Line2D.new()
		edge.points = pts
		edge.closed = true
		edge.width = 2.0
		edge.default_color = Color("#79839a")
		edge.light_mask = 2
		wall_layer.add_child(edge)
		var occ := LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		poly.polygon = pts
		occ.occluder = poly
		wall_layer.add_child(occ)
	fog = Fog.new()
	fog.setup(map)
	add_child(fog)
	for i in range(map.props.size()):
		var p := Prop.new()
		p.setup(i, map.props[i][0], map.props[i][1])
		prop_layer.add_child(p)
		props.append(p)
	for i in range(map.pickups.size()):
		var k := Pickup.new()
		k.setup(i, map.pickups[i][0], map.pickups[i][1])
		pickup_layer.add_child(k)
		pickups.append(k)
	for pos: Vector2 in map.lamps:
		var lamp := Sprite2D.new()
		lamp.texture = Fx.tex("lamp")
		lamp.position = pos
		lamp.z_index = 11
		lamp.light_mask = 2
		add_child(lamp)
		var light := PointLight2D.new()
		light.texture = Fx.tex("light")
		light.texture_scale = 3.2
		light.color = Color(1.0, 0.86, 0.62)
		light.energy = 0.85
		light.shadow_enabled = true
		light.shadow_filter = PointLight2D.SHADOW_FILTER_PCF5
		light.shadow_filter_smooth = 4.0
		light.position = pos
		add_child(light)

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

func _noise(pos: Vector2, source: int) -> void:
	_noises.append([Net.now(), pos, source])
	if _noises.size() > 64:
		_noises.pop_front()

func shake(amount: float) -> void:
	if Settings.screen_shake:
		_shake = minf(24.0, _shake + amount)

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
	if Settings.quit_after > 0.0 and _elapsed >= Settings.quit_after:
		Settings.quit_after = 0.0
		_print_summary()
		Audio.quit_game()

func _update_camera(delta: float) -> void:
	var target := camera.position
	if local_player != null and local_player.alive:
		var mouse := get_global_mouse_position()
		var look := (mouse - local_player.global_position).limit_length(260.0) * 0.28
		target = local_player.global_position + look
	camera.position = camera.position.lerp(target, 1.0 - exp(-10.0 * delta))
	_shake = move_toward(_shake, 0.0, delta * 40.0)
	camera.offset = Vector2(Fx.rng.randf_range(-1, 1), Fx.rng.randf_range(-1, 1)) * _shake

## Fog of war: rebuild the visible area and fade remote players in or out
## by line of sight from the local player (or where it fell).
func _update_fog() -> void:
	fog.visible = fog_enabled
	if local_player == null:
		return
	if not fog_enabled:
		for p: Player in players.values():
			p.fog_visible = p.alive and not p.host_hidden
		return
	var eye := local_player.global_position
	var view_size := get_viewport_rect().size / camera.zoom
	fog.update_view(eye, Rect2(camera.get_screen_center_position() - view_size / 2.0, view_size))
	var space := get_world_2d().direct_space_state
	for p: Player in players.values():
		if p == local_player or not p.alive or p.host_hidden:
			p.fog_visible = false
			continue
		p.fog_visible = _line_of_sight(space, eye, p.global_position)

func _line_of_sight(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2) -> bool:
	var side := (to - from).orthogonal().normalized() * Player.RADIUS
	for target: Vector2 in [to, to + side, to - side]:
		var q := PhysicsRayQueryParameters2D.create(from, target, 1)
		if space.intersect_ray(q).is_empty():
			return true
	return false

func _print_summary() -> void:
	var lp := local_player
	print("[summary] rows_per_snap=%.2f id=%d role=%s players=%d kills=%d deaths=%d shots=%d confirmed_hits=%d kill_events=%d rejected=%d dropped=%d alive=%s" % [
		_snap_rows / maxf(1.0, _snaps), Net.local_id, "host" if Net.is_host() else "client", players.size(),
		lp.kills if lp else -1, lp.deaths if lp else -1, _shots_fired, _hits_confirmed, _kills_seen,
		server.rejected if server else -1, Net.dropped_messages, str(lp.alive) if lp else "?"])
	var scores := []
	for p: Player in players.values():
		scores.append("%s%s=%d/%d" % [p.player_name, "[bot]" if p.is_bot else "", p.kills, p.deaths])
	print("[scores] id=%d %s" % [Net.local_id, " ".join(scores)])

# --- Session -----------------------------------------------------------------

func _on_session_ended(reason: String) -> void:
	Settings.menu_notice = reason
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")

func _on_peer_gone(id: int) -> void:
	if server != null:
		server.remove_player(id)

func leave_match() -> void:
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
	match kind:
		Proto.WELCOME: _on_welcome(msg[3])
		Proto.SNAP: _on_snap(msg)
		Proto.JOINED: _on_joined(msg)
		Proto.LEFT: _on_left(msg[1])
		Proto.SHOT_FX: _on_shot_fx(msg)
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
			p.bot = BotBrain.new(Settings.bot_skill)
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

func local_shot_fx(p: Player, weapon: int, angles: PackedFloat32Array, ends: PackedFloat32Array, impacts: Array) -> void:
	_shots_fired += 1
	_noise(p.global_position, p.id)
	_draw_shot(p, weapon, angles, ends)
	for imp: Array in impacts:
		match int(imp[2]):
			1: Fx.blood(fx_layer, decal_layer, imp[0], imp[1], 5)
			_:
				Fx.sparks(fx_layer, imp[0], imp[1])
				if int(imp[2]) == 0 and Fx.rng.randf() < 0.5:
					Fx.decal(decal_layer, "bullet_hole", imp[0], 1.0)
	shake(float(Weapons.def(weapon).shake))

func _draw_shot(p: Player, weapon: int, angles: PackedFloat32Array, ends: PackedFloat32Array) -> void:
	var d := Weapons.def(weapon)
	var muzzle := p.muzzle_position()
	var origin := p.global_position
	var color := Color(1.0, 0.92, 0.65, 0.9) if weapon != Weapons.RIFLE else Color(0.6, 0.9, 1.0, 1.0)
	var width := 4.0 if weapon == Weapons.RIFLE else 2.5 if weapon == Weapons.SHOTGUN else 3.0
	for i in range(angles.size()):
		var end := origin + Vector2.RIGHT.rotated(angles[i]) * ends[i]
		Fx.tracer(fx_layer, muzzle, end, color, width, 0.18 if weapon == Weapons.RIFLE else 0.1)
	Fx.muzzle(fx_layer, muzzle, p.aim, weapon == Weapons.SHOTGUN or weapon == Weapons.RIFLE)
	Audio.at(str(d.sound), p.global_position, 0.0 if p == local_player else -2.0)

func _draw_shot_from(origin: Vector2, weapon: int, angles: PackedFloat32Array, ends: PackedFloat32Array) -> void:
	var d := Weapons.def(weapon)
	var color := Color(1.0, 0.92, 0.65, 0.9) if weapon != Weapons.RIFLE else Color(0.6, 0.9, 1.0, 1.0)
	for i in range(angles.size()):
		var muzzle := origin + Vector2.RIGHT.rotated(angles[i]) * float(d.length)
		Fx.tracer(fx_layer, muzzle, origin + Vector2.RIGHT.rotated(angles[i]) * ends[i], color, 3.0, 0.12)
	Fx.muzzle(fx_layer, origin + Vector2.RIGHT.rotated(angles[0]) * float(d.length), angles[0], true)
	Audio.at(str(d.sound), origin, -2.0)

func _on_shot_fx(msg: Array) -> void:
	var p: Player = players.get(msg[1])
	if p == null or p == local_player:
		return
	var weapon: int = msg[2]
	if not Weapons.valid_id(weapon):
		return
	var origin: Vector2 = msg[3]
	var angles: PackedFloat32Array = msg[4]
	var ends: PackedFloat32Array = msg[5]
	if angles.size() != ends.size():
		return
	_noise(origin, p.id)
	if p.seen():
		if not p.owned:
			p.aim = angles[0] if angles.size() == 1 else p.aim
		_draw_shot(p, weapon, angles, ends)
	else:
		# Gunfire gives a hidden shooter away: tracers and flash from where
		# the host says the shot came from.
		_draw_shot_from(origin, weapon, angles, ends)
	var range_px: float = Weapons.def(weapon).range
	for i in range(angles.size()):
		if ends[i] < range_px - 1.0:
			Fx.sparks(fx_layer, origin + Vector2.RIGHT.rotated(angles[i]) * ends[i], angles[i] + PI)

func _on_damage(msg: Array) -> void:
	var victim: Player = players.get(msg[1])
	var attacker: int = msg[2]
	var amount: int = msg[3]
	if victim == null:
		return
	victim.set_health(int(msg[4]), int(msg[5]))
	if not victim.seen():
		if attacker == Net.local_id:
			_hits_confirmed += 1
			hud.call("hitmarker", false)
			Audio.flat("hitmarker", -6.0, 0.05)
		return
	victim.flash()
	var at := victim.global_position
	var from_dir := 0.0
	var ap: Player = players.get(attacker)
	if ap != null and ap != victim:
		from_dir = (at - ap.global_position).angle()
	Fx.blood(fx_layer, decal_layer, at, from_dir, 6 + mini(amount / 5, 10))
	Audio.at("hit_flesh", at, -4.0)
	if attacker == Net.local_id and victim != local_player:
		_hits_confirmed += 1
		hud.call("hitmarker", false)
		Audio.flat("hitmarker", -6.0, 0.05)
		Fx.number(fx_layer, at, amount, Color(1.0, 0.9, 0.5) if amount < 40 else Color(1.0, 0.45, 0.35))
	if victim == local_player:
		hud.call("damage_flash", amount)
		shake(4.0 + amount * 0.12)

func _on_kill(msg: Array) -> void:
	_kills_seen += 1
	var victim: Player = players.get(msg[1])
	var killer: Player = players.get(msg[2])
	var weapon: int = msg[3]
	if killer != null:
		killer.kills = int(msg[4])
	if victim != null:
		victim.deaths = int(msg[5])
		if victim.alive:
			_spawn_corpse(victim, msg[6])
		victim.die()
		Audio.at("death", msg[6], -2.0)
	hud.call("killfeed", killer, victim, weapon)
	if killer == local_player and victim != local_player:
		Audio.flat("kill_confirm", -3.0)
		hud.call("hitmarker", true)
		hud.call("notice", "You fragged %s" % (victim.player_name if victim else "?"), Color(1.0, 0.85, 0.4))
	if victim == local_player:
		hud.call("show_death", killer, weapon)
		shake(10.0)

func _spawn_corpse(p: Player, at: Vector2) -> void:
	var s := Sprite2D.new()
	s.texture = Fx.tex("player_dead")
	s.modulate = p.color.darkened(0.25)
	s.position = at
	s.rotation = p.aim + PI + Fx.rng.randf_range(-0.4, 0.4)
	decal_layer.add_child(s)
	Fx.decal(decal_layer, "blood", at, 1.3)
	if p.seen():
		Fx.blood(fx_layer, decal_layer, at, p.aim + PI, 18)
	var tw := s.create_tween()
	tw.tween_interval(7.0)
	tw.tween_property(s, "modulate:a", 0.0, 2.0)
	tw.tween_callback(s.queue_free)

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
	Audio.at("explosion", pos, 2.0)
	_noise(pos, -1)
	var listen := local_player.global_position if local_player != null else camera.position
	shake(clampf(22.0 - listen.distance_to(pos) / 40.0, 0.0, 18.0))

func _on_match(msg: Array) -> void:
	var new_phase := int(msg[1]) as MatchServer.Phase
	var old := phase
	phase = new_phase
	time_left = float(msg[2])
	frag_limit = int(msg[3])
	winner = int(msg[4])
	if phase == MatchServer.Phase.ENDED:
		Audio.flat("match_end", -2.0)
		hud.call("show_results", winner)
	elif old == MatchServer.Phase.ENDED:
		for p: Player in players.values():
			p.kills = 0
			p.deaths = 0
		Audio.flat("match_start", -4.0)
		hud.call("hide_results")
		hud.call("notice", "New match · first to %d" % frag_limit, Color(1.0, 0.85, 0.4))

func _on_correct(msg: Array) -> void:
	if local_player != null and int(msg[1]) == local_player.life:
		local_player.correct(msg[2])
