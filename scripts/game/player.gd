class_name Player
extends CharacterBody2D
## One combatant. An owned player (the local one, or a bot the host
## simulates) reads input (or its BotBrain), moves itself, fires its rounds
## (bursts, the sniper's charge) and reports them; its bullets fly here and
## report their own hits (owner authority over movement and aim, as in
## Dunewatch; the host validates, see arsenal_server.gd).
## Remote players are drawn from the host's snapshots, interpolated
## INTERP_DELAY behind the host clock.

const RADIUS := 18.0
const SPEED := 290.0
const ACCEL := 2600.0
const FRICTION := 2200.0
const DASH_SPEED := 1050.0
const DASH_TIME := 0.14
const DASH_COOLDOWN := 1.4
const GRENADE_COOLDOWN := 0.6
const STATE_INTERVAL := 1.0 / 30.0
const MAX_HP := 100
const MAX_ARMOR := 100
const COLORS := [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a"), Color("#ffc93a"),
	Color("#c46bff"), Color("#3ae0d8"), Color("#ff8fd0"), Color("#f2f2f2")]
## Hats hat_1..hat_12 (0 = none), drawn on the head.
const HATS := 12

var arena: Node  # arena.gd
var id := 0
var player_name := ""
## The tag over your own soldier and your rows in the kill feed say YOU (in
## this colour over the soldier); everyone else goes by name.
const YOU_COLOR := Color(1.0, 0.86, 0.36)
var color_index := 0
var color := Color.WHITE
## Cosmetic hat (0 none), granted by the host (LOOK_SET).
var hat := 0
## The human at this machine: camera, HUD, input, fog viewer, own sounds.
var is_local := false
## Simulated on this machine (the local player or a host bot): physics,
## prediction, and the STATE/SHOT/THROW/RELOAD reports.
var owned := false
## An AI player (shown with a BOT tag).
var is_bot := false
var alive := false
var life := 0
var hp := MAX_HP
var armor := 0
var kills := 0
var deaths := 0
var weapon := Weapons.PISTOL
var flags := 0

# Local-only state. `ammo` is the carried reserve per weapon (-1 endless),
# `clip` the loaded magazine.
var ammo := Weapons.start_ammo()
var clip := Weapons.start_clips()
var reload_left := 0.0
var reload_total := 0.0
var grenades := Weapons.GRENADE_START
var last_weapon := Weapons.PISTOL
var aim := 0.0
var dash_cooldown := 0.0
## Full dash cooldown right now (Haste halves it).
var dash_cooldown_max := DASH_COOLDOWN
## Seconds the sniper trigger has been held (FLAG_CHARGE while > 0).
var charge := 0.0
var _dash_time := 0.0
var _dash_dir := Vector2.ZERO
var _fire_cooldown := 0.0
var _grenade_cooldown := 0.0
var _burst_left := 0
var _burst_timer := 0.0
## Counts every round this player fires (never reused, the host keys shots by it).
var _shot_id := 0
var _state_timer := 0.0
var _seq := 0
var _ghost_timer := 0.0
var _token := 0
var bot: RefCounted  # BotBrain when driven by AI
## Teleporters and jump pads (the owner flies itself; others only look).
var travel := Traversal.new()

# Fog of war: the arena decides what the local player can see.
## The host sent this player in the latest snapshot (it may see us).
var host_hidden := false
## In the local player's line of sight.
var fog_visible := true
## Soft fog: shown through the fog without line of sight (it just fired, or
## it is very close); drawn as a dim silhouette above the dark.
var fog_reveal := false
var _fog_a := 1.0
var _spawn_a := 1.0
var _remote_reloading := false

# Remote interpolation buffer: [time, pos, aim, weapon, flags]
var _buffer: Array = []
var _step_timer := 0.0
var _last_pos := Vector2.ZERO

# Visuals.
var _visual: Node2D
var _body: Sprite2D
var _head: Sprite2D
var _hat: Sprite2D
var _reveal: Node2D
var _gun: Sprite2D
var _shadow: Sprite2D
var _light: PointLight2D
var _overlay: Node2D
var _name_label: Label
var _hp_back: ColorRect
var _hp_fill: ColorRect
var _armor_fill: ColorRect
var _recoil := 0.0
var _shape: CollisionShape2D

# Game feel (visual only, see juice.gd): outline + hit flash shader, foot
# ring, gun kick spring, knockback spring, dash stretch, spawn effect.
const SPRITE_FX := preload("res://assets/shaders/sprite_fx.gdshader")
const OUTLINE_PX := 3.5
var _fx_mat: ShaderMaterial
var _flash_tween: Tween
var _ring: Sprite2D
var _arrow: Sprite2D
var _recoil_v := 0.0
var _knock := Vector2.ZERO
var _knock_v := Vector2.ZERO
var _stretch := 0.0
var _stretch_dir := Vector2.RIGHT
var _ghosts := 0
var _spawned_at := -10.0
var _spawn_fx_pending := false

## "YOU" for the local player, the name for everyone else (in play: the
## tag, the kill feed, the goal line).
func shown_name() -> String:
	return "YOU" if is_local else player_name

func setup(player_id: int, pname: String, color_idx: int, local: bool, arena_node: Node, host_bot := false) -> void:
	id = player_id
	player_name = pname
	color_index = color_idx
	color = COLORS[color_idx % COLORS.size()]
	is_local = local
	owned = local or host_bot
	arena = arena_node
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_layer = 4
	collision_mask = (1 | 2 | 8) if owned else 0
	_shape = CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	_shape.shape = circle
	add_child(_shape)
	_build_visuals()
	visible = false
	_shape.disabled = true

func _build_visuals() -> void:
	_shadow = Sprite2D.new()
	_shadow.texture = Fx.tex("soft_dot")
	_shadow.modulate = Color(0, 0, 0, 0.45)
	_shadow.scale = Vector2(2.2, 2.2)
	_shadow.position = Vector2(4, 6)
	_shadow.z_index = -1
	add_child(_shadow)
	_build_ring()
	_visual = Node2D.new()
	add_child(_visual)
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = SPRITE_FX
	_fx_mat.set_shader_parameter("outline_px", OUTLINE_PX)
	_gun = Sprite2D.new()
	_gun.centered = false
	_gun.material = _fx_mat
	_visual.add_child(_gun)
	_body = Sprite2D.new()
	_body.texture = Fx.tex("player_body")
	_body.modulate = color
	_body.scale = Vector2.ONE * 0.85
	_body.material = _fx_mat
	_visual.add_child(_body)
	_head = Sprite2D.new()
	_head.texture = Fx.tex("player_head")
	_head.position = Vector2(3, 0)
	_head.scale = Vector2.ONE * 0.85
	_head.material = _fx_mat
	_visual.add_child(_head)
	# Same transform as the head, drawn above it.
	_hat = Sprite2D.new()
	_hat.position = _head.position
	_hat.scale = _head.scale
	_hat.material = _fx_mat
	_hat.visible = false
	_visual.add_child(_hat)
	_light = PointLight2D.new()
	_light.texture = Fx.tex("light")
	_light.texture_scale = 2.6 if is_local else 1.6
	_light.energy = 0.75 if is_local else 0.45
	_light.color = color.lerp(Color.WHITE, 0.65)
	_light.shadow_enabled = is_local
	_light.shadow_filter = PointLight2D.SHADOW_FILTER_PCF5
	_light.shadow_filter_smooth = 3.0
	add_child(_light)
	_overlay = Node2D.new()
	_overlay.z_index = 40
	add_child(_overlay)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	var mark := RevealMark.new()
	mark.color = color
	_reveal = mark
	_reveal.material = unshaded
	_reveal.visible = false
	_overlay.add_child(_reveal)
	_name_label = Label.new()
	_name_label.text = shown_name()
	_name_label.material = unshaded
	_name_label.add_theme_font_size_override("font_size", 16 if is_local else 14)
	_name_label.add_theme_color_override("font_color", YOU_COLOR if is_local else color.lerp(Color.WHITE, 0.4))
	_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_name_label.add_theme_constant_override("outline_size", 5 if is_local else 4)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.size = Vector2(160, 20)
	_name_label.position = Vector2(-80, -54)
	_overlay.add_child(_name_label)
	_hp_back = ColorRect.new()
	_hp_back.color = Color(0, 0, 0, 0.6)
	_hp_back.size = Vector2(44, 6)
	_hp_back.position = Vector2(-22, -34)
	_hp_back.material = unshaded
	_overlay.add_child(_hp_back)
	_hp_fill = ColorRect.new()
	_hp_fill.color = Color("#5ee06a")
	_hp_fill.position = Vector2(1, 1)
	_hp_fill.size = Vector2(42, 4)
	_hp_fill.material = unshaded
	_hp_back.add_child(_hp_fill)
	_armor_fill = ColorRect.new()
	_armor_fill.color = Color("#4aa8ff")
	_armor_fill.position = Vector2(1, 6)
	_armor_fill.size = Vector2(0, 2)
	_armor_fill.material = unshaded
	_hp_back.add_child(_armor_fill)
	_hp_back.visible = not is_local
	_set_gun_visual()

## The host's LOOK_SET: hat, and colour (body, ring, light, name) unless
## `color_idx` is -1 (team modes keep the team shade).
func set_look(color_idx: int, hat_idx: int) -> void:
	hat = clampi(hat_idx, 0, HATS)
	var tex: Texture2D = Fx.tex("hat_%d" % hat) if hat > 0 else null
	_hat.texture = tex
	_hat.visible = tex != null
	if color_idx < 0:
		return
	color_index = posmod(color_idx, COLORS.size())
	recolor(COLORS[color_index], COLORS[color_index])

## World-space anchor above the player for emote bubbles (over the fog,
## faded with the player).
func overlay() -> Node2D:
	return _overlay

func _set_gun_visual() -> void:
	var d := Weapons.def(weapon)
	_gun.texture = Fx.tex(str(d.sprite))
	_gun.offset = Vector2(4, -_gun.texture.get_height() / 2.0)

func muzzle_position() -> Vector2:
	var d := Weapons.def(weapon)
	return global_position + Vector2.RIGHT.rotated(aim) * (float(d.length) + 4.0)

# --- Life ------------------------------------------------------------------

func respawn(pos: Vector2, new_life: int) -> void:
	life = new_life
	alive = true
	hp = MAX_HP
	armor = 0
	global_position = pos
	_last_pos = pos
	velocity = Vector2.ZERO
	_buffer.clear()
	_dash_time = 0.0
	travel.reset(self)
	visible = true
	_shape.set_deferred("disabled", host_hidden and not owned)
	if owned:
		ammo = Weapons.start_ammo()
		clip = Weapons.start_clips()
		cancel_reload()
		grenades = Weapons.GRENADE_START
		weapon = Weapons.PISTOL
		last_weapon = Weapons.PISTOL
		dash_cooldown = 0.0
		_fire_cooldown = 0.3
		_stop_trigger()
		_state_timer = 0.0
	_set_gun_visual()
	_update_bars()
	_spawn_a = 0.0
	create_tween().tween_property(self, "_spawn_a", 1.0, 0.25)
	_reset_feel()
	_spawned_at = Time.get_ticks_msec() / 1000.0
	_spawn_fx_pending = true

func die() -> void:
	alive = false
	cancel_reload()
	_stop_trigger()
	travel.reset(self)
	visible = false
	_shape.set_deferred("disabled", true)
	velocity = Vector2.ZERO
	_reset_feel()

## Fog of war: the host stopped (or resumed) sending this player to us.
## A hidden player has no collision, so its stale position stops no shots.
func set_host_hidden(on: bool) -> void:
	if on == host_hidden:
		return
	host_hidden = on
	if on:
		_buffer.clear()
	_shape.set_deferred("disabled", on or not alive)

## Visible to the local player right now (fog of war).
func seen() -> bool:
	return is_local or (alive and fog_visible and not host_hidden)

func set_health(new_hp: int, new_armor: int) -> void:
	hp = new_hp
	armor = new_armor
	_update_bars()

func _update_bars() -> void:
	_hp_fill.size.x = 42.0 * clampf(hp / float(MAX_HP), 0.0, 1.0)
	_hp_fill.color = Color("#5ee06a") if hp > 50 else (Color("#ffc93a") if hp > 25 else Color("#ff5a4a"))
	_armor_fill.size.x = 42.0 * clampf(armor / float(MAX_ARMOR), 0.0, 1.0)

## White hit flash: one frame full white, then fading over `fade` seconds.
func flash(fade := 0.09) -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_set_flash(1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_interval(1.0 / 60.0)
	_flash_tween.tween_method(_set_flash, 1.0, 0.0, fade)

func _set_flash(v: float) -> void:
	_fx_mat.set_shader_parameter("flash", v)

# --- Remote ----------------------------------------------------------------

func push_snapshot(t: float, pos: Vector2, aim_angle: float, weapon_id: int, snap_flags: int) -> void:
	if not _buffer.is_empty() and t <= float(_buffer[-1][0]):
		return
	_buffer.append([t, pos, aim_angle, weapon_id, snap_flags])
	if _buffer.size() > 30:
		_buffer.pop_front()

func _interpolate(render_time: float) -> void:
	if _buffer.is_empty():
		return
	var a: Array = _buffer[0]
	var b: Array = _buffer[0]
	for i in range(_buffer.size()):
		if float(_buffer[i][0]) <= render_time:
			a = _buffer[i]
			b = _buffer[mini(i + 1, _buffer.size() - 1)]
		else:
			break
	var span := float(b[0]) - float(a[0])
	var k := clampf((render_time - float(a[0])) / span, 0.0, 1.0) if span > 0.0001 else 1.0
	var pa: Vector2 = a[1]
	var pb: Vector2 = b[1]
	# Large jumps (respawn, correction) snap instead of sliding.
	global_position = pb if pa.distance_to(pb) > Traversal.SNAP else pa.lerp(pb, k)
	aim = lerp_angle(float(a[2]), float(b[2]), k)
	var w: int = b[3]
	if w != weapon and Weapons.valid_id(w):
		weapon = w
		_set_gun_visual()
	flags = b[4]
	while _buffer.size() > 2 and float(_buffer[1][0]) < render_time - 0.5:
		_buffer.pop_front()

# --- Frame -----------------------------------------------------------------

func _process(delta: float) -> void:
	if not alive:
		return
	if not owned:
		_interpolate(arena.render_time())
		travel.remote(self)
	var shown := is_local or ((fog_visible or fog_reveal) and not host_hidden)
	_fog_a = move_toward(_fog_a, 1.0 if shown else 0.0, delta * 7.0)
	modulate.a = _fog_a * _spawn_a
	_reveal.visible = fog_reveal and not fog_visible and not is_local
	if _reveal.visible:
		_reveal.rotation = aim
	_light.enabled = _fog_a > 0.05
	var reload_now := (flags & Proto.FLAG_RELOAD) != 0
	if not is_local and reload_now and not _remote_reloading and _fog_a > 0.5:
		Audio.at("reload", global_position, -10.0)
	_remote_reloading = reload_now
	_gun.rotation = lerp_angle(_gun.rotation, 0.7 if reload_now else 0.0, minf(1.0, delta * 14.0))
	var step := global_position - _last_pos
	_update_feel(delta, step)
	# Footsteps from actual movement, quieter for others.
	var moved := step.length()
	_last_pos = global_position
	if moved > 0.5 and _fog_a > 0.3:  # nobody hears a player the fog hides
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.3
			Audio.at("step", global_position, -14.0 if is_local else -18.0, 0.15)
			if _fog_a > 0.5:
				arena.juice.footstep(self, step / moved)
	if flags & Proto.FLAG_DASH and _fog_a > 0.3:
		_ghost_timer -= delta
		if _ghost_timer <= 0.0 and _ghosts < 5:
			_ghost_timer = 0.03
			_ghosts += 1
			if _fog_a > 0.5:
				arena.juice.ghost(self)
	else:
		_ghosts = 0

func _physics_process(delta: float) -> void:
	if not owned or not Net.active():
		return  # remote, or the session just ended (the scene is going)
	dash_cooldown = maxf(0.0, dash_cooldown - delta)
	# One frame of credit carries over, so held fire keeps the exact rate.
	_fire_cooldown = maxf(-delta, _fire_cooldown - delta)
	_grenade_cooldown = maxf(0.0, _grenade_cooldown - delta)
	if not alive:
		return
	var input := _read_input(delta)
	_weapon_input(input)
	if reloading():
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
	elif input.get("reload", false):
		start_reload()
	aim = (input.aim as Vector2 - global_position).angle()
	if not travel.fly(self, delta):
		_move(input, delta)
		travel.check_pads(self)
	var can_fight: bool = arena.match_running()
	_trigger(can_fight and input.fire, delta)
	if can_fight and input.grenade:
		_try_grenade(input.aim)
	_state_timer -= delta
	if _state_timer <= 0.0:
		_state_timer += STATE_INTERVAL
		_seq += 1
		_send([Proto.STATE, life, _seq, global_position, aim, weapon, flags | Proto.FLAG_ALIVE], false)

## Reports to the authority: the local player over the network (or the host
## loopback), a host bot through the loopback under its own id.
func _send(msg: Array, reliable := true) -> void:
	if is_local:
		Net.send_to_host(msg, reliable)
	else:
		Net.send_from(id, msg, reliable)

## A reliable report from elsewhere on this machine (its bullets' HITs).
func report(msg: Array) -> void:
	_send(msg, true)

## A sound only the human at this machine hears from its own player (others
## hear a remote player's actions through the replicated events).
func _own_sound(sound: String, db := 0.0) -> void:
	if is_local:
		Audio.at(sound, global_position, db)

## One frame of intent: {move: Vector2, aim: Vector2 (world point), fire,
## dash, grenade, reload, last: bool, slot: int (-1 none), cycle: int}.
func _read_input(delta: float) -> Dictionary:
	if bot != null:
		return bot.call("think", self, delta)
	return PlayerInput.read(self, arena.input_blocked())

func owns(w: int) -> bool:
	return Weapons.owns(clip[w], ammo[w])

func reloading() -> bool:
	return reload_left > 0.0

func start_reload() -> void:
	if reloading() or not alive or Weapons.reload_amount(weapon, clip[weapon], ammo[weapon]) <= 0:
		return
	reload_total = float(Weapons.def(weapon).reload)
	reload_left = reload_total
	flags |= Proto.FLAG_RELOAD
	_own_sound("reload", -6.0)

func cancel_reload() -> void:
	reload_left = 0.0
	flags &= ~Proto.FLAG_RELOAD

func _finish_reload() -> void:
	var n := Weapons.reload_amount(weapon, clip[weapon], ammo[weapon])
	clip[weapon] += n
	if ammo[weapon] >= 0:
		ammo[weapon] -= n
	cancel_reload()
	_own_sound("reload_done", -4.0)
	_send([Proto.RELOAD, life, weapon], true)

func switch_weapon(w: int) -> void:
	if w == weapon or not Weapons.valid_id(w) or not owns(w):
		return
	cancel_reload()
	_stop_trigger()
	last_weapon = weapon
	weapon = w
	_fire_cooldown = maxf(_fire_cooldown, 0.18)
	_set_gun_visual()
	_own_sound("pickup_weapon", -12.0)

func _weapon_input(input: Dictionary) -> void:
	var slot: int = input.get("slot", -1)
	if slot >= 0:
		switch_weapon(slot)
	var cycle: int = input.get("cycle", 0)
	if cycle != 0:
		var w := weapon
		for i in range(Weapons.COUNT):
			w = posmod(w + cycle, Weapons.COUNT)
			if owns(w):
				switch_weapon(w)
				break
	if input.get("last", false):
		switch_weapon(last_weapon)

func _move(input: Dictionary, delta: float) -> void:
	var dir: Vector2 = input.move
	if dir.length() > 1.0:
		dir = dir.normalized()
	if input.dash and dash_cooldown <= 0.0:
		_dash_dir = dir.normalized() if dir.length() > 0.1 else Vector2.RIGHT.rotated(aim)
		_dash_time = DASH_TIME
		dash_cooldown_max = DASH_COOLDOWN * arena.arsenal.dash_scale(self)
		dash_cooldown = dash_cooldown_max
		cancel_reload()  # a dash drops the magazine change
		_own_sound("dash", -4.0)
	if _dash_time > 0.0:
		_dash_time -= delta
		velocity = _dash_dir * DASH_SPEED
		flags |= Proto.FLAG_DASH
		if _dash_time <= 0.0:
			velocity = _dash_dir * SPEED
	else:
		flags &= ~Proto.FLAG_DASH
		var target: Vector2 = dir * SPEED * float(Weapons.def(weapon).slow) * arena.arsenal.speed_scale(self)
		if charge > 0.0:
			target *= Weapons.CHARGE_SLOW
		var rate := ACCEL if dir.length() > 0.1 else FRICTION
		velocity = velocity.move_toward(target, rate * delta)
	move_and_slide()

# --- Combat ----------------------------------------------------------------

## The trigger, once per physics frame: bursts finish on their own, the
## sniper fires when its charge is full (released early, it stops), every
## other gun fires while held.
func _trigger(held: bool, delta: float) -> void:
	var d := Weapons.def(weapon)
	if _burst_left > 0:
		_burst_timer -= delta
		if _burst_timer > 0.0:
			return
		if clip[weapon] > 0:
			_fire_round()
			_burst_left -= 1
			_burst_timer += Weapons.BURST_GAP
		else:
			_burst_left = 0
		if _burst_left == 0:
			_fire_cooldown = float(d.rate)
			_after_round()
		return
	var need := Weapons.charge(weapon)
	if need > 0.0:
		if held and _fire_cooldown <= 0.0 and not reloading() and clip[weapon] > 0:
			charge += delta
			flags |= Proto.FLAG_CHARGE
			if charge >= need:
				_stop_trigger()
				_fire_cooldown = float(d.rate)
				_fire_round()
				_after_round()
			return
		_stop_trigger()
	if held:
		_try_fire()

func _stop_trigger() -> void:
	charge = 0.0
	_burst_left = 0
	flags &= ~Proto.FLAG_CHARGE

func _try_fire() -> void:
	if _fire_cooldown > 0.0 or reloading():
		return
	var d := Weapons.def(weapon)
	if clip[weapon] <= 0:
		_fire_cooldown = 0.3
		if ammo[weapon] != 0:
			start_reload()
		else:
			_own_sound("empty")
			_switch_best()
		return
	if Weapons.charge(weapon) > 0.0:
		return  # the charge fires it (_trigger)
	_fire_round()
	var rounds := Weapons.burst(weapon)
	if rounds > 1:
		_burst_left = rounds - 1
		_burst_timer = Weapons.BURST_GAP
		_fire_cooldown = 0.0
		return
	_fire_cooldown += float(d.rate)
	_after_round()

## One round leaves the gun: the arena flies it (bullets that report their
## own hits, or a predicted missile), the host gets the SHOT.
func _fire_round() -> void:
	var d := Weapons.def(weapon)
	clip[weapon] -= 1
	_shot_id += 1
	var pellets: int = d.pellets
	var spread := deg_to_rad(float(d.spread))
	var angles := PackedFloat32Array()
	for i in range(pellets):
		var a := aim
		if pellets > 1:
			a += (float(i) / (pellets - 1) - 0.5) * spread + Fx.rng.randf_range(-spread, spread) * 0.12
		else:
			a += Fx.rng.randf_range(-spread, spread) * 0.5
		angles.append(a)
	_recoil = float(d.kick)
	arena.arsenal.fire(self, weapon, _shot_id, global_position, angles)
	_send([Proto.SHOT, life, weapon, _shot_id, global_position, angles], true)

## An empty magazine reloads, or the best other gun comes out.
func _after_round() -> void:
	if clip[weapon] == 0:
		if ammo[weapon] != 0:
			start_reload()
		else:
			_switch_best()

func _switch_best() -> void:
	for w in [Weapons.ROCKET, Weapons.RIFLE, Weapons.BURST, Weapons.SHOTGUN, Weapons.SMG, Weapons.LAUNCHER, Weapons.PISTOL]:
		if owns(w):
			switch_weapon(w)
			return

func _try_grenade(target: Vector2) -> void:
	if grenades <= 0 or _grenade_cooldown > 0.0:
		if grenades <= 0 and _grenade_cooldown <= 0.0:
			if is_local:
				Audio.flat("denied", -10.0)
			_grenade_cooldown = 0.4
		return
	grenades -= 1
	_grenade_cooldown = GRENADE_COOLDOWN
	var dir := Vector2.RIGHT.rotated(aim)
	var dist := clampf(global_position.distance_to(target), 80.0, 700.0)
	var vel := dir * minf(dist * Grenade.DRAG, Weapons.GRENADE_THROW_SPEED) + velocity * 0.3
	if vel.length() > Weapons.GRENADE_THROW_SPEED:
		vel = vel.normalized() * Weapons.GRENADE_THROW_SPEED
	var origin := global_position + dir * 22.0
	_token += 1
	var token := (id * 7919 + _token) & 0x7fffffff
	arena.spawn_grenade(-1, id, token, origin, vel)
	Audio.at("throw", global_position, 0.0 if is_local else -4.0)
	_send([Proto.THROW, life, token, origin, vel], true)

## The host's view of this owned player's guns (after a respawn or a refused
## report).
func apply_loadout(new_ammo: PackedInt32Array, new_clip: PackedInt32Array, new_grenades: int) -> void:
	if new_ammo.size() == Weapons.COUNT and new_clip.size() == Weapons.COUNT:
		ammo = new_ammo
		clip = new_clip
		cancel_reload()
	grenades = clampi(new_grenades, 0, Weapons.GRENADE_MAX)

## The host accepted a pickup by this (owned) player.
func apply_pickup(kind: String) -> void:
	if Pickup.WEAPON.has(kind):
		take_weapon(Pickup.WEAPON[kind])
	elif kind == "g":
		grenades = mini(Weapons.GRENADE_MAX, grenades + Pickup.GRENADES)

## A gun the host gave this (owned) player: a new one comes out at once.
func take_weapon(w: int) -> void:
	var had := owns(w)
	var got := Weapons.give(w, clip[w], ammo[w])
	if got.x >= 0:
		clip[w] = got.x
		ammo[w] = got.y
	if not had:
		switch_weapon(w)

func correct(pos: Vector2) -> void:
	global_position = pos
	velocity = Vector2.ZERO
	_dash_time = 0.0
	travel.reset(self)

# --- Game feel (visual only) -------------------------------------------------

## Team colours (game modes): `body` for the body, name, light and trail,
## `ring` (the plain team colour) for the feet ring and aim chevron.
func recolor(body: Color, ring: Color) -> void:
	color = body
	if _reveal != null:
		(_reveal as RevealMark).color = body
	_body.modulate = body
	_light.color = body.lerp(Color.WHITE, 0.65)
	_name_label.add_theme_color_override("font_color", body.lerp(Color.WHITE, 0.4))
	_ring.modulate = Color(ring.lerp(Color.WHITE, 0.3), 0.95) if is_local else Color(ring, 0.75)
	if _arrow != null:
		_arrow.modulate = Color(ring.lerp(Color.WHITE, 0.5), 0.75)

## Coloured ring at the feet (readability with 8 players); the local
## player's is brighter and has a small chevron toward the aim.
func _build_ring() -> void:
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_ring = Sprite2D.new()
	_ring.texture = Fx.tex("foot_ring")
	_ring.scale = Vector2.ONE * 0.95
	_ring.modulate = Color(color.lerp(Color.WHITE, 0.3), 0.95) if is_local else Color(color, 0.6)
	_ring.material = unshaded
	_ring.z_index = -1
	add_child(_ring)
	if is_local:
		_arrow = Sprite2D.new()
		_arrow.texture = Fx.tex("aim_arrow")
		_arrow.modulate = Color(color.lerp(Color.WHITE, 0.5), 0.75)
		_arrow.material = unshaded
		_arrow.z_index = -1
		add_child(_arrow)

## Gun kick of `px` pixels back along the barrel, springing back (~80 ms).
func fire_kick(px: float) -> void:
	_recoil = px
	_recoil_v = 0.0

## Visual-only knockback: the sprite is pushed along `dir` and springs back;
## the body (position, collision) never moves.
func hit_react(dir: Vector2, amount: int) -> void:
	_knock_v += dir.normalized() * (90.0 + minf(float(amount), 60.0) * 4.0)

func _reset_feel() -> void:
	_recoil = 0.0
	_recoil_v = 0.0
	_knock = Vector2.ZERO
	_knock_v = Vector2.ZERO
	_stretch = 0.0
	_ghosts = 0
	if _fx_mat != null:
		_set_flash(0.0)
	if not is_local:
		_fog_a = 0.0  # fade in from the fog once a snapshot places us

func _update_feel(delta: float, step: Vector2) -> void:
	# Springs: gun kick (stiff, a little overshoot) and hit knockback.
	_recoil_v += (-1600.0 * _recoil - 44.0 * _recoil_v) * delta
	_recoil += _recoil_v * delta
	_gun.position = Vector2(-_recoil, 0)
	_body.position = Vector2(-_recoil * 0.3, 0)
	_knock_v += (-900.0 * _knock - 42.0 * _knock_v) * delta
	_knock += _knock_v * delta
	# Dash: stretch along the dash direction, squash across it.
	var dashing := (flags & Proto.FLAG_DASH) != 0
	if dashing:
		var d := _dash_dir if is_local and _dash_dir != Vector2.ZERO else step
		if d.length_squared() > 0.0001:
			_stretch_dir = d.normalized()
	_stretch = move_toward(_stretch, 0.32 if dashing else 0.0, delta * (6.0 if dashing else 3.5))
	var xf := Transform2D(aim, Vector2.ZERO)
	if _stretch > 0.001:
		var a := _stretch_dir.angle()
		var squash := Transform2D(0.0, Vector2(1.0 + _stretch, 1.0 - _stretch * 0.45), 0.0, Vector2.ZERO)
		xf = Transform2D(a, Vector2.ZERO) * squash * Transform2D(-a, Vector2.ZERO) * xf
	xf.origin = _knock
	_visual.transform = xf
	if _arrow != null:
		# Just past the muzzle, so the gun never hides it.
		_arrow.position = Vector2.RIGHT.rotated(aim) * (float(Weapons.def(weapon).length) + 18.0)
		_arrow.rotation = aim
	# Spawn-in effect once the player actually shows (others' spawn points
	# arrive with their first snapshot).
	if _spawn_fx_pending and _fog_a >= 0.5:
		_spawn_fx_pending = false
		if Time.get_ticks_msec() / 1000.0 - _spawned_at < 0.8:
			arena.juice.spawned(self)


## Jump-pad height 0..1: the body rises and grows, its shadow stays on the
## ground and drifts away with the light.
func set_air_height(h: float) -> void:
	_visual.scale = Vector2.ONE * (1.0 + 0.45 * h)
	_shadow.position = Vector2(4, 6) + Vector2(16, 22) * h
	_shadow.scale = Vector2.ONE * 2.2 * (1.0 - 0.25 * h)
	_shadow.modulate.a = 0.45 * (1.0 - 0.45 * h)
	z_index = 6 if h > 0.0 else 0

## Soft fog: a player shown through the dark without line of sight (it just
## fired, or it is very close), as a dim silhouette in its colour inside a
## pulsing ring, drawn above the fog.
class RevealMark extends Node2D:
	var color := Color.WHITE
	var _t := 0.0
	var _body: Texture2D = Fx.tex("player_body")

	func _process(delta: float) -> void:
		if not visible:
			return
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var pulse := 0.5 + 0.5 * sin(_t * 10.0)
		var r := Player.RADIUS + 7.0 + pulse * 3.0
		draw_circle(Vector2.ZERO, r, Color(color, 0.1 + 0.06 * pulse))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 36, Color(color.lerp(Color.WHITE, 0.45), 0.7), 2.0, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * 0.85)
		draw_texture(_body, -_body.get_size() / 2.0, Color(color.lerp(Color.WHITE, 0.3), 0.55))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
