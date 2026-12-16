class_name Juice
extends Node2D
## Game feel for a match: presentation only. It never changes gameplay
## state, damage, netcode or messages; arena.gd calls it from its message
## handlers, players call it for footsteps, dashes and spawns.
##
## Feedback about "you" (camera kick and shake, callouts, hit pips, damage
## numbers, damage direction, heartbeat) reacts to the local human player
## only. Hit flashes, knockback, kill bursts, tracers, casings and spawn
## effects show for every player you can see.
##
## Budget (8 players firing SMGs at 60 fps): particles live in a few
## ParticleBatch canvas items with hard caps, tracers and flashes in two
## GlowBatches, casings in a CasingBatch (150 resting), muzzle lights in a
## small pool, and effects far off screen are skipped. Tuning follows
## docs/research/game_feel.md (W = 1280 px).

# --- Tuning (per weapon: pistol, SMG, shotgun, rifle) -------------------------
const GUN_KICK := [7.0, 4.5, 11.0, 13.0]  # gun sprite kick, px (~0.6 % W)
const CAM_KICK := [11.0, 5.0, 24.0, 26.0]  # view push opposite the aim, px (<= ~2 % W)
const SHOT_TRAUMA := [0.06, 0.03, 0.12, 0.12]
const CROSS_KICK := [7.0, 3.5, 14.0, 12.0]  # crosshair opening, px
const TRACER_WIDTH := [4.0, 3.5, 3.0, 6.0]
const TRACER_LIFE := [0.1, 0.08, 0.09, 0.3]
const FLASH_SIZE := [0.8, 0.65, 1.15, 1.05]  # one-frame muzzle disc scale (64 px texture)
const CASING_KIND := [0, 0, 1, 0]  # 0 brass casing, 1 shotgun shell
const CASING_SCALE := [1.0, 0.9, 1.0, 1.3]
# Shake trauma, 0..1 (the visible shake grows with trauma²).
const TRAUMA_HIT := 0.22  # when you are hit, + damage / 150
const TRAUMA_HIT_MAX := 0.55
const TRAUMA_BLAST := 0.6  # at the blast centre, falling off linearly
const BLAST_FALLOFF := 1000.0
const TRAUMA_DEATH := 0.8
const KILL_ZOOM := 0.06  # zoom punch on your kills
const HITSTOP := 0.07  # visual-only freeze-flash of a kill
const PIP_RESET := 0.6  # pip pitch climbs while hits come faster
const NUMBER_HOLD := 0.9  # a damage number keeps stacking this long
const MULTI_WINDOW := 4.0
const LOW_HP := 25
const MAX_SPLATS := 48
const MAX_LIGHTS := 10
const SLOWMO_SCALE := 0.3
const SLOWMO_TIME := 1.0  # real seconds
const MULTI := {2: ["DOUBLE KILL", Color("#ffc93a")], 3: ["TRIPLE KILL", Color("#ff9a3a")],
	4: ["MULTI KILL", Color("#ff5ad0")]}
const STREAKS := {3: ["ON FIRE", Color("#ff8a3a")], 5: ["RAMPAGE", Color("#ff4a3a")],
	8: ["UNSTOPPABLE", Color("#c46bff")], 12: ["LEGENDARY", Color("#ffd34a")]}
const FIRST_BLOOD := Color("#ff5a4a")

var arena: Node  # arena.gd
## Tracers and muzzle flashes, over walls and fog (gunfire gives you away).
var glow: GlowBatch
## Kill and spawn flashes, rings and afterimages, under walls and fog.
var glow_low: GlowBatch
var sparks: ParticleBatch
var dust: ParticleBatch
var blood: ParticleBatch
var chips: ParticleBatch
var confetti: ParticleBatch
var gibs: ParticleBatch
var puffs: ParticleBatch
var casings: CasingBatch
## 0..1, peaks on each low-health heartbeat (the HUD pulses with it).
var heart_pulse := 0.0
## Lowest frames-per-second seen after the first seconds (test summary).
var fps_min := 0
var _fps_clock := 0.0

var _splats: Node2D
var _numbers_layer: Node2D
var _lights: Array[PointLight2D] = []
var _light_decay := PackedFloat32Array()
var _next_light := 0
var _view := Rect2()
var _point := PhysicsPointQueryParameters2D.new()
var _ray := PhysicsRayQueryParameters2D.new()
var _tex_flash: Texture2D
var _tex_muzzle: Texture2D
var _tex_ring: Texture2D
var _tex_body: Texture2D

# Local player feedback.
var _pip_count := 0
var _pip_time := -10.0
var _pip_frame := -1
var _numbers := {}  # victim id -> [label, total, hold, anchor, final]
var _multi := 0
var _last_kill := -10.0
var _streak := 0
var _first_blood_done := false
var _heart := 0.0
var _low := false
var _slowmo := false
# Where hits came from (damage direction, knockback, corpse slide).
var _shot_from := {}  # shooter id -> [origin, time]
var _blast_pos := Vector2.ZERO
var _blast_radius := 0.0
var _blast_time := -10.0
var _kill_pos := Vector2.ZERO
var _kill_time := -10.0

func setup(arena_node: Node) -> void:
	arena = arena_node
	name = "Juice"
	_tex_flash = Fx.tex("flash_disc")
	_tex_muzzle = Fx.tex("muzzle")
	_tex_ring = Fx.tex("ring")
	_tex_body = Fx.tex("player_body")
	# Floor cosmetics first (darker, under everything that matters).
	_splats = Node2D.new()
	_splats.z_index = -16
	add_child(_splats)
	var casing_tex: Array[Texture2D] = [Fx.tex("casing"), Fx.tex("shell")]
	casings = CasingBatch.new().setup(casing_tex, -13)
	casings.landed.connect(_on_casing_landed)
	add_child(casings)
	puffs = _batch("smoke", 96, 3)
	confetti = _batch("confetti", 320, 3)
	gibs = _batch("gib", 96, 3)
	glow_low = GlowBatch.new().setup(6)
	add_child(glow_low)
	blood = _batch("soft_dot", 220, 6)
	chips = _batch("splinter", 140, 6)
	dust = _batch("smoke", 140, 12)
	sparks = _batch("spark", 320, 12, true, true)
	glow = GlowBatch.new().setup(12)
	add_child(glow)
	_numbers_layer = Node2D.new()
	_numbers_layer.z_index = 60
	add_child(_numbers_layer)
	_light_decay.resize(MAX_LIGHTS)
	for i in range(MAX_LIGHTS):
		var l := PointLight2D.new()
		l.texture = Fx.tex("light")
		l.enabled = false
		add_child(l)
		_lights.append(l)
	_point.collision_mask = 1 | 2 | 4
	_ray.collision_mask = 1 | 2

func _batch(tex_name: String, cap: int, z: int, additive := false, unshaded := false) -> ParticleBatch:
	var b := ParticleBatch.new().setup(Fx.tex(tex_name), cap, z, additive, unshaded)
	add_child(b)
	return b

func _exit_tree() -> void:
	if _slowmo or Engine.time_scale != 1.0:
		_restore_time()
	Audio.muffle_music(0.0)

static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

## Event log for visual test runs (--screenshot), to pick the right shots.
static func _log(text: String) -> void:
	if Settings.screenshot_path != "":
		print("[juice] t=%.2f %s" % [_now(), text])

func _rand(a: float, b: float) -> float:
	return Fx.rng.randf_range(a, b)

func _cam() -> CameraRig:
	return arena.camera as CameraRig

func _me() -> Player:
	return arena.local_player

## Within the camera view grown by `margin` (effects outside are skipped).
func on_screen(pos: Vector2, margin := 120.0) -> bool:
	return _view.grow(margin).has_point(pos)

func _segment_on_screen(a: Vector2, b: Vector2) -> bool:
	return Rect2(a, Vector2.ZERO).expand(b).grow(40.0).intersects(_view)

# --- Frame -------------------------------------------------------------------

func _process(delta: float) -> void:
	var cam := _cam()
	if cam != null:
		var size := get_viewport_rect().size / cam.zoom
		_view = Rect2(cam.get_screen_center_position() - size / 2.0, size)
	for i in range(MAX_LIGHTS):
		var l := _lights[i]
		if l.enabled:
			l.energy -= _light_decay[i] * delta
			if l.energy <= 0.0:
				l.enabled = false
	_update_numbers(delta)
	_update_heart(delta)
	_fps_clock += delta
	if _fps_clock > 5.0 and fmod(_fps_clock, 1.0) < delta:
		var fps := int(Engine.get_frames_per_second())
		fps_min = fps if fps_min == 0 else mini(fps_min, fps)

func light_pulse(pos: Vector2, color: Color, energy: float, scale: float, time: float) -> void:
	var i := _next_light
	_next_light = (_next_light + 1) % MAX_LIGHTS
	var l := _lights[i]
	l.position = pos
	l.color = color
	l.energy = energy
	l.texture_scale = scale
	l.enabled = true
	_light_decay[i] = energy / maxf(0.01, time)

# --- Shots -------------------------------------------------------------------

## A visible shooter's shot: tracers, muzzle flash and light, a casing, the
## gun kick; for your own shots also the camera kick, a touch of trauma and
## the crosshair opening.
func shot(p: Player, weapon: int, angles: PackedFloat32Array, ends: PackedFloat32Array) -> void:
	var origin := p.global_position
	_shot_from[p.id] = [origin, _now()]
	var w := clampi(weapon, 0, Weapons.COUNT - 1)
	var mine := p == _me()
	var muzzle := p.muzzle_position()
	_tracers(p.color, w, muzzle, origin, angles, ends)
	if not mine and not on_screen(origin, 160.0):
		return
	var dir := Vector2.RIGHT.rotated(p.aim)
	_muzzle_flash(muzzle, p.aim, w)
	p.fire_kick(GUN_KICK[w])
	var eject := p.aim + deg_to_rad(_rand(100.0, 150.0))
	var speed := _rand(256.0, 512.0) * (0.7 if w == Weapons.SHOTGUN else 1.0)
	casings.eject(origin + dir * 10.0, Vector2.RIGHT.rotated(eject) * speed, CASING_KIND[w], CASING_SCALE[w])
	if mine:
		var cam := _cam()
		cam.kick(-dir, CAM_KICK[w])
		cam.add_trauma(SHOT_TRAUMA[w])
		arena.hud.call("crosshair_kick", CROSS_KICK[w])

## A shot by a player hidden in the fog: tracers and a flash from where the
## host says it came from (gunfire gives a shooter away), no casing.
func shot_from(p: Player, origin: Vector2, weapon: int, angles: PackedFloat32Array, ends: PackedFloat32Array) -> void:
	if angles.is_empty():
		return
	_shot_from[p.id] = [origin, _now()]
	var w := clampi(weapon, 0, Weapons.COUNT - 1)
	var muzzle := origin + Vector2.RIGHT.rotated(angles[0]) * float(Weapons.def(w).length)
	_tracers(p.color, w, muzzle, origin, angles, ends)
	if on_screen(origin, 160.0):
		_muzzle_flash(muzzle, angles[0], w)

func _tracers(color: Color, w: int, muzzle: Vector2, origin: Vector2, angles: PackedFloat32Array,
		ends: PackedFloat32Array) -> void:
	var trail := Color(color.lerp(Color.WHITE, 0.15), 0.95)
	var reach := origin.distance_to(muzzle) + 4.0
	for i in range(mini(angles.size(), ends.size())):
		var end := origin + Vector2.RIGHT.rotated(angles[i]) * ends[i]
		var from := muzzle if ends[i] > reach else origin
		if not _segment_on_screen(from, end):
			continue
		if w == Weapons.RIFLE:
			glow.tracer(from, end, Color(0.45, 0.8, 1.0, 0.4), 16.0, 0.45)
		glow.tracer(from, end, trail, TRACER_WIDTH[w], TRACER_LIFE[w])

func _muzzle_flash(pos: Vector2, angle: float, w: int) -> void:
	var k: float = FLASH_SIZE[w]
	# One frame (two at most) of a big bright disc, then the star fades.
	glow.sprite(_tex_flash, pos, 0.0, k, k, Color(1.0, 0.93, 0.78), 0.034, false)
	glow.sprite(_tex_muzzle, pos, angle + _rand(-0.12, 0.12), k * 1.3, k * 1.45, Color(1.0, 0.85, 0.55), 0.06,
		true, Vector2(18, 0))
	light_pulse(pos + Vector2.RIGHT.rotated(angle) * 14.0, Color(1.0, 0.8, 0.45), 1.8, 1.1 + k * 0.6, 0.07)

## Your own predicted impacts: [pos, angle, kind 0 wall / 1 player / 2 prop].
func impacts(list: Array) -> void:
	for imp: Array in list:
		var pos: Vector2 = imp[0]
		if not on_screen(pos, 60.0):
			continue
		match int(imp[2]):
			0:
				_wall_hit(pos, float(imp[1]))
				Audio.at("hit_wall", pos, -16.0, 0.12)
			1: _flesh(pos, float(imp[1]), 4)  # the host's DAMAGE adds the rest
			2: _prop_hit(pos, float(imp[1]))

## Others' shots: what each pellet ended on decides the impact effect.
func remote_impacts(origin: Vector2, angles: PackedFloat32Array, ends: PackedFloat32Array, range_px: float) -> void:
	var space := get_world_2d().direct_space_state
	for i in range(mini(angles.size(), ends.size())):
		if ends[i] >= range_px - 1.0:
			continue
		var dir := Vector2.RIGHT.rotated(angles[i])
		var pos := origin + dir * ends[i]
		if not on_screen(pos, 60.0):
			continue
		_point.position = pos + dir * 4.0
		var hits := space.intersect_point(_point, 1)
		var col: Object = null if hits.is_empty() else hits[0].collider
		if col is Player:
			continue  # the DAMAGE event shows flesh hits
		if col is Prop:
			_prop_hit(pos, angles[i] + PI)
		else:
			_wall_hit(pos, angles[i] + PI)

func _wall_hit(pos: Vector2, normal: float) -> void:
	for k in range(5):
		sparks.emit(pos, Vector2.RIGHT.rotated(normal + _rand(-0.8, 0.8)) * _rand(160.0, 420.0), _rand(0.12, 0.22),
			_rand(0.45, 0.8), Color(1.0, 0.85, 0.5), 0.0, 9.0, ParticleBatch.ALIGN)
	for k in range(2):
		dust.emit(pos + Vector2.RIGHT.rotated(normal) * 3.0, Vector2.RIGHT.rotated(normal + _rand(-0.5, 0.5)) * _rand(15.0, 50.0),
			_rand(0.45, 0.7), _rand(0.22, 0.36), Color(0.72, 0.72, 0.76, 0.3), _rand(-1.0, 1.0), 2.5, ParticleBatch.GROW)
	if Fx.rng.randf() < 0.4:
		Fx.decal(arena.decal_layer, "bullet_hole", pos, 1.0)

func _prop_hit(pos: Vector2, normal: float) -> void:
	var prop := _prop_at(pos)
	if prop != null and prop.kind == Prop.BARREL:
		for k in range(6):
			sparks.emit(pos, Vector2.RIGHT.rotated(normal + _rand(-0.9, 0.9)) * _rand(200.0, 480.0), _rand(0.12, 0.2),
				_rand(0.5, 0.85), Color(1.0, 0.9, 0.65), 0.0, 9.0, ParticleBatch.ALIGN)
		for k in range(2):
			chips.emit(pos, Vector2.RIGHT.rotated(normal + _rand(-0.7, 0.7)) * _rand(100.0, 220.0), _rand(0.4, 0.6),
				_rand(0.4, 0.6), Color(0.75, 0.2, 0.12), _rand(-15.0, 15.0), 6.0, ParticleBatch.LATE_FADE)
		return
	for k in range(5):
		chips.emit(pos, Vector2.RIGHT.rotated(normal + _rand(-0.9, 0.9)) * _rand(120.0, 320.0), _rand(0.5, 0.8),
			_rand(0.45, 0.8), Color(0.85, 0.62, 0.35), _rand(-18.0, 18.0), 6.0, ParticleBatch.LATE_FADE)
	dust.emit(pos, Vector2.RIGHT.rotated(normal) * _rand(15.0, 40.0), _rand(0.5, 0.7), _rand(0.28, 0.4),
		Color(0.6, 0.5, 0.38, 0.35), _rand(-1.0, 1.0), 2.5, ParticleBatch.GROW)

func _prop_at(pos: Vector2) -> Prop:
	for p: Prop in arena.props:
		if p.alive and p.global_position.distance_to(pos) <= p.radius() + 14.0:
			return p
	return null

func _flesh(pos: Vector2, angle: float, amount: int) -> void:
	for k in range(amount):
		blood.emit(pos, Vector2.RIGHT.rotated(angle + _rand(-0.6, 0.6)) * _rand(90.0, 320.0), _rand(0.25, 0.4),
			_rand(0.25, 0.5), Color(0.62, 0.05, 0.08), 0.0, 7.0)

# --- Hits ------------------------------------------------------------------

## A DAMAGE event. Your hits: rising pip, stacked number, hitmarker. Any
## visible victim: white flash, a small visual knockback, blood. You as
## the victim: shake, red edge pulse and an arrow toward the attacker.
func damage(victim: Player, attacker: int, amount: int) -> void:
	var me := _me()
	if me != null and attacker == me.id and victim != me:
		_pip()
		_add_number(victim, amount)
		arena.hud.call("hitmarker", false)
	if not victim.seen():
		return
	var at := victim.global_position
	var src := _damage_source(victim, attacker)
	var dir := (at - src).normalized() if src.is_finite() and src.distance_to(at) > 1.0 \
		else Vector2.RIGHT.rotated(Fx.rng.randf() * TAU)
	victim.flash()
	victim.hit_react(dir, amount)
	if victim == me or on_screen(at, 80.0):
		_flesh(at + dir * 6.0, dir.angle(), clampi(4 + amount / 6, 4, 14))
		if Fx.rng.randf() < 0.3 + amount / 100.0:
			Fx.decal(arena.decal_layer, "blood", at + dir * _rand(14.0, 40.0), _rand(0.45, 0.9))
	Audio.at("hit_flesh", at, -4.0)
	if victim == me:
		_cam().add_trauma(minf(TRAUMA_HIT_MAX, TRAUMA_HIT + amount / 150.0))
		arena.hud.call("damage_flash", amount)
		if src.is_finite() and src.distance_to(at) > 4.0:
			arena.hud.call("damage_from", (src - at).angle())

## Best guess of where damage to `victim` came from (INF when unknown): a
## fresh blast, the attacker's last shot origin, or the attacker if seen.
func _damage_source(victim: Player, attacker: int) -> Vector2:
	var now := _now()
	if now - _blast_time < 0.3 and victim.global_position.distance_to(_blast_pos) <= _blast_radius + 60.0:
		return _blast_pos
	var s: Array = _shot_from.get(attacker, [])
	if not s.is_empty() and now - float(s[1]) < 0.6:
		return s[0]
	var ap: Player = arena.players.get(attacker)
	if ap != null and ap != victim and ap.seen():
		return ap.global_position
	return Vector2.INF

func _pip() -> void:
	var frame := Engine.get_process_frames()
	if frame == _pip_frame:
		return
	_pip_frame = frame
	var now := _now()
	if now - _pip_time > PIP_RESET:
		_pip_count = 0
	_pip_time = now
	Audio.flat("hit_pip", -5.0, 0.0, pow(2.0, mini(_pip_count, 12) / 12.0))
	_pip_count += 1

## Your damage on one target stacks into a single number that grows.
func _add_number(victim: Player, amount: int) -> void:
	var e: Array = _numbers.get(victim.id, [])
	if e.is_empty() or not is_instance_valid(e[0]):
		var l := Label.new()
		var mat := CanvasItemMaterial.new()
		mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		l.material = mat
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		l.add_theme_constant_override("outline_size", 6)
		_numbers_layer.add_child(l)
		e = [l, 0, 0.0, victim.global_position, false]
		_numbers[victim.id] = e
	e[1] = int(e[1]) + amount
	e[2] = NUMBER_HOLD
	if victim.seen():
		e[3] = victim.global_position
	_style_number(e)

func _style_number(e: Array) -> void:
	var l: Label = e[0]
	var total: int = e[1]
	var final: bool = e[4]
	var color := Color(1.0, 0.93, 0.55) if total < 30 else (Color(1.0, 0.68, 0.3) if total < 60 else Color(1.0, 0.4, 0.3))
	if final:
		color = Color(1.0, 0.25, 0.22)
	l.text = str(total)
	l.add_theme_font_size_override("font_size", (20 + mini(total, 100) / 8) + (6 if final else 0))
	l.add_theme_color_override("font_color", color)
	l.reset_size()
	l.pivot_offset = l.size / 2.0
	l.scale = Vector2.ONE * (1.7 if final else 1.4)

func _update_numbers(delta: float) -> void:
	for id: int in _numbers.keys():
		var e: Array = _numbers[id]
		var l: Label = e[0]
		e[2] = float(e[2]) - delta
		if float(e[2]) <= 0.0 or not is_instance_valid(l):
			if is_instance_valid(l):
				l.queue_free()
			_numbers.erase(id)
			continue
		var p: Player = arena.players.get(id)
		if p != null and p.alive and p.seen() and not bool(e[4]):
			e[3] = p.global_position
		var rise := (NUMBER_HOLD - float(e[2])) * 14.0
		l.scale = l.scale.lerp(Vector2.ONE, 1.0 - exp(-16.0 * delta))
		l.position = (e[3] as Vector2) + Vector2(0, -62.0 - rise) - l.size / 2.0
		l.modulate.a = clampf(float(e[2]) / 0.3, 0.0, 1.0)

# --- Kills -----------------------------------------------------------------

## The kill itself, for every victim: a white freeze-flash (visual hitstop,
## ~70 ms), then confetti and gibs in the victim's colour, a ring shockwave,
## the corpse sliding along the killing direction and a persistent paint
## splat in the killer's colour. `at` is the host's death position.
func kill_burst(victim: Player, killer: Player, at: Vector2) -> void:
	var seen := victim.seen() and on_screen(at, 140.0)
	var dir := _kill_dir(victim, killer, at)
	_kill_pos = at
	_kill_time = _now()
	var corpse := Sprite2D.new()
	corpse.texture = Fx.tex("player_dead")
	corpse.modulate = victim.color.darkened(0.3)
	corpse.position = at
	corpse.rotation = dir.angle() + _rand(-0.35, 0.35)
	arena.decal_layer.add_child(corpse)
	var tw := corpse.create_tween()
	tw.tween_interval(8.0)
	tw.tween_property(corpse, "modulate:a", 0.0, 2.0)
	tw.tween_callback(corpse.queue_free)
	Fx.decal(arena.decal_layer, "blood", at, 1.3)
	_splat(at + dir * 20.0, killer.color if killer != null else victim.color)
	_log("kill %s seen=%s" % [victim.player_name, seen])
	if not seen:
		_slide(corpse, at, dir)
		return
	corpse.visible = false
	glow_low.sprite(_tex_body, at, victim.aim, 0.95, 1.0, Color(1, 1, 1, 0.95), HITSTOP, false)
	glow_low.sprite(_tex_flash, at, 0.0, 1.1, 1.5, Color(victim.color.lerp(Color.WHITE, 0.6), 0.9), HITSTOP + 0.05)
	get_tree().create_timer(HITSTOP, false).timeout.connect(_kill_pop.bind(victim.color, at, dir, corpse))

func _kill_pop(color: Color, at: Vector2, dir: Vector2, corpse: Sprite2D) -> void:
	if is_instance_valid(corpse):
		corpse.visible = true
		_slide(corpse, at, dir)
	for k in range(14):
		var a := dir.angle() + (_rand(-1.1, 1.1) if Fx.rng.randf() < 0.7 else _rand(-PI, PI))
		var c := color.lerp(Color.WHITE, _rand(0.0, 0.35)) if Fx.rng.randf() < 0.5 else color.darkened(_rand(0.0, 0.25))
		var spin := _rand(10.0, 22.0) * (1.0 if Fx.rng.randf() < 0.5 else -1.0)
		confetti.emit(at + Vector2(_rand(-8, 8), _rand(-8, 8)), Vector2.RIGHT.rotated(a) * _rand(160.0, 520.0),
			_rand(2.6, 3.4), _rand(0.9, 1.3), c, spin, 4.5, ParticleBatch.FLUTTER | ParticleBatch.LATE_FADE)
	for k in range(4):
		gibs.emit(at, Vector2.RIGHT.rotated(dir.angle() + _rand(-0.8, 0.8)) * _rand(120.0, 320.0), _rand(2.6, 3.2),
			_rand(0.7, 1.0), color.darkened(0.35), _rand(-8.0, 8.0), 6.0, ParticleBatch.LATE_FADE)
	glow_low.sprite(_tex_ring, at, 0.0, 0.2, 1.5, Color(color.lerp(Color.WHITE, 0.4), 0.95), 0.32)
	light_pulse(at, color.lerp(Color.WHITE, 0.5), 1.6, 2.2, 0.3)
	Audio.at("kill_pop", at, -6.0, 0.08)

func _slide(corpse: Sprite2D, at: Vector2, dir: Vector2) -> void:
	var dist := _rand(50.0, 75.0)
	_ray.from = at
	_ray.to = at + dir * (dist + 24.0)
	var hit := get_world_2d().direct_space_state.intersect_ray(_ray)
	if not hit.is_empty():
		dist = maxf(0.0, at.distance_to(hit.position) - 24.0)
	var tw := corpse.create_tween()
	tw.tween_property(corpse, "position", at + dir * dist, 0.4).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(corpse, "rotation", corpse.rotation + _rand(-0.6, 0.6), 0.4) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

func _kill_dir(victim: Player, killer: Player, at: Vector2) -> Vector2:
	var src := Vector2.INF
	if killer != null and killer != victim:
		src = _damage_source(victim, killer.id)
	elif _now() - _blast_time < 0.3:
		src = _blast_pos
	if src.is_finite() and src.distance_to(at) > 4.0:
		return (at - src).normalized()
	return Vector2.RIGHT.rotated(victim.aim + PI)

func _splat(pos: Vector2, color: Color) -> void:
	var s := Sprite2D.new()
	s.texture = Fx.tex("splat")
	s.position = pos
	s.rotation = Fx.rng.randf() * TAU
	s.scale = Vector2.ONE * _rand(0.5, 0.7)
	s.modulate = Color(color.darkened(0.3), 0.7)
	_splats.add_child(s)
	while _splats.get_child_count() > MAX_SPLATS:
		var old := _splats.get_child(0)
		_splats.remove_child(old)
		old.queue_free()

## After the kill feed: what the kill means for you (confirm, zoom punch,
## callouts, streaks), and first blood for everyone.
func kill(victim: Player, killer: Player) -> void:
	var first := false
	if not _first_blood_done and killer != null and victim != null and killer != victim:
		_first_blood_done = true
		var total := 0
		for p: Player in arena.players.values():
			total += maxi(0, p.kills)
		first = total == 1  # not when joining a match already under way
	if victim != null and _numbers.has(victim.id):
		var e: Array = _numbers[victim.id]
		e[4] = true
		e[2] = NUMBER_HOLD
		_style_number(e)
	var me := _me()
	if me == null:
		return
	var hud: Node = arena.hud
	if killer == me and victim != null and victim != me:
		Audio.flat("kill_confirm", -3.0)
		hud.call("hitmarker", true)
		_cam().punch(KILL_ZOOM)
		var now := _now()
		_multi = _multi + 1 if now - _last_kill <= MULTI_WINDOW else 1
		_last_kill = now
		_streak += 1
		_log("my kill streak=%d multi=%d first=%s" % [_streak, _multi, first])
		if first:
			hud.call("callout", "FIRST BLOOD", FIRST_BLOOD, true)
		if _multi >= 2:
			var m: Array = MULTI[mini(_multi, 4)]
			hud.call("callout", m[0], m[1], true)
		if STREAKS.has(_streak):
			var s: Array = STREAKS[_streak]
			hud.call("callout", s[0], s[1], true)
	elif first:
		hud.call("callout", "FIRST BLOOD · %s" % killer.player_name, killer.color.lerp(Color.WHITE, 0.3), false)
	if victim == me:
		_cam().add_trauma(TRAUMA_DEATH)
		_streak = 0
		_multi = 0
		_last_kill = -10.0

# --- World events ------------------------------------------------------------

## A blast: shake for you with distance falloff; remembered for damage
## direction and corpse slides.
func explode(pos: Vector2, radius: float) -> void:
	_blast_pos = pos
	_blast_radius = radius
	_blast_time = _now()
	var me := _me()
	var listen := me.global_position if me != null and me.alive else _cam().get_screen_center_position()
	_cam().add_trauma(TRAUMA_BLAST * clampf(1.0 - listen.distance_to(pos) / BLAST_FALLOFF, 0.0, 1.0))

## A player appeared after respawning: ring, flash and whoosh.
func spawned(p: Player) -> void:
	var pos := p.global_position
	var mine := p == _me()
	if not mine and not on_screen(pos, 100.0):
		return
	glow_low.sprite(_tex_flash, pos, 0.0, 0.6, 1.6, Color(1, 1, 1, 0.8), 0.3)
	glow_low.sprite(_tex_ring, pos, 0.0, 1.5, 0.35, Color(p.color.lerp(Color.WHITE, 0.4), 0.9), 0.26)
	glow_low.sprite(_tex_ring, pos, 0.0, 0.3, 1.2, Color(p.color, 0.8), 0.5)
	light_pulse(pos, p.color.lerp(Color.WHITE, 0.5), 1.4, 1.8, 0.45)
	p.flash(0.3)
	Audio.at("spawn_whoosh", pos, -6.0 if mine else -12.0, 0.03)

func footstep(p: Player, dir: Vector2) -> void:
	var pos := p.global_position
	if not on_screen(pos, 40.0):
		return
	var side := dir.orthogonal() * _rand(-7.0, 7.0)
	puffs.emit(pos - dir * 12.0 + side, -dir * _rand(8.0, 26.0) + side * 0.5, _rand(0.4, 0.55), _rand(0.2, 0.28),
		Color(0.62, 0.64, 0.7, 0.26), _rand(-1.0, 1.0), 2.5, ParticleBatch.GROW)

## One dash afterimage of `p`.
func ghost(p: Player) -> void:
	if not on_screen(p.global_position, 60.0):
		return
	glow_low.sprite(_tex_body, p.global_position, p.aim, 0.85, 0.8, Color(p.color, 0.5), 0.2)

func _on_casing_landed(pos: Vector2) -> void:
	var me := _me()
	if me != null and me.global_position.distance_squared_to(pos) < 520.0 * 520.0:
		Audio.at("casing_tink", pos, -20.0, 0.15)

## Is a visible enemy under the world point (the crosshair turns red)?
func enemy_at(world: Vector2) -> bool:
	var me := _me()
	for p: Player in arena.players.values():
		if p != me and p.alive and p.seen() and p.global_position.distance_to(world) <= Player.RADIUS + 10.0:
			return true
	return false

# --- Low health ------------------------------------------------------------

## Under LOW_HP: heartbeat, the HUD's pulsing vignette, music low-pass.
## Restored when healthy or dead.
func _update_heart(delta: float) -> void:
	var me := _me()
	var low := me != null and me.alive and me.hp > 0 and me.hp < LOW_HP
	if low != _low:
		_low = low
		_log("low hp %s" % low)
		_heart = 0.0
		Audio.muffle_music(1.0 if low else 0.0)
	if low:
		_heart -= delta
		if _heart <= 0.0:
			_heart = lerpf(0.6, 0.9, clampf(float(me.hp) / LOW_HP, 0.0, 1.0))
			heart_pulse = 1.0
			Audio.flat("heartbeat", -2.0)
	heart_pulse = maxf(0.0, heart_pulse - delta * 2.2)

# --- Match flow ------------------------------------------------------------

## The match is over: ~1 s of slow motion (time_scale is allowed only now)
## zooming toward the last kill with a flash, then the results screen.
func match_ended(winner: int) -> void:
	_log("match ended")
	_slowmo = true
	Engine.time_scale = SLOWMO_SCALE
	AudioServer.playback_speed_scale = 0.7
	var me := _me()
	var focus := _cam().get_screen_center_position()
	if _now() - _kill_time < 3.0:
		focus = _kill_pos
	elif me != null and me.alive:
		focus = me.global_position
	_cam().focus(focus, 1.3)
	arena.hud.call("screen_flash", 0.7, 0.5)
	Audio.flat("slowmo", -2.0)
	get_tree().create_timer(SLOWMO_TIME, true, false, true).timeout.connect(_end_slowmo.bind(winner))

func _end_slowmo(winner: int) -> void:
	if not _slowmo:
		return
	_restore_time()
	_cam().release()
	arena.hud.call("show_results", winner, SLOWMO_TIME)

func _restore_time() -> void:
	_slowmo = false
	Engine.time_scale = 1.0
	AudioServer.playback_speed_scale = 1.0

## A fresh match: streaks and first blood reset, the floor is cleaned.
func match_started() -> void:
	if _slowmo:
		_restore_time()
		_cam().release()
	_first_blood_done = false
	_streak = 0
	_multi = 0
	_last_kill = -10.0
	casings.clear()
	for s in _splats.get_children():
		s.queue_free()
