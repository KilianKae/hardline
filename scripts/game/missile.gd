class_name Missile
extends Node2D
## A slow explosive projectile: a rocket (straight, bursts on contact) or a
## launcher grenade (bounces with drag, bursts on a player or after its
## fuse). Host-authoritative like hand grenades: every peer flies the same
## deterministic path from the SHOT_FX (fixed 60 Hz steps, `advance` is
## shared with the host's simulation in arsenal_server.gd) and only the
## host's EXPLODE says where and when it bursts; the shooter predicts the
## flight from its own fire. A rocket that meets a wall here stops and waits
## for the EXPLODE.

const MASK := 1 | 2
## A missile touching a player's circle grown by this bursts (host, generous).
const CONTACT := 14.0
## A launcher grenade cannot burst on its own shooter this early (s).
const SELF_SAFE := 0.3
const SMOKE_EVERY := 0.018

var gid := -1
var shooter := 0
var shot := 0
var weapon := Weapons.ROCKET
var velocity := Vector2.ZERO
var age := 0.0
## Met a wall or prop here; waiting for the host's EXPLODE.
var stopped := false
var _query := PhysicsRayQueryParameters2D.new()
var _sprite: Sprite2D
var _light: PointLight2D
var _sound: AudioStreamPlayer2D
var _telegraph: Node2D
var _smoke := 0.0
var _spin := 0.0
var _color := Color.WHITE

func setup(missile_gid: int, shooter_id: int, shot_id: int, weapon_id: int, origin: Vector2, angle: float,
		tint: Color) -> Missile:
	gid = missile_gid
	shooter = shooter_id
	shot = shot_id
	weapon = weapon_id
	position = origin
	velocity = Vector2.RIGHT.rotated(angle) * float(Weapons.def(weapon).speed)
	_color = tint
	_sprite = Sprite2D.new()
	_sprite.texture = Fx.tex("rocket" if weapon == Weapons.ROCKET else "launcher_grenade")
	_sprite.rotation = angle
	_sprite.scale = Vector2.ONE * (1.25 if weapon == Weapons.ROCKET else 1.3)
	add_child(_sprite)
	_light = PointLight2D.new()
	_light.texture = Fx.tex("light")
	_light.texture_scale = 0.7 if weapon == Weapons.ROCKET else 0.4
	_light.color = Color(1.0, 0.6, 0.3) if weapon == Weapons.ROCKET else Color(1.0, 0.35, 0.55)
	_light.energy = 1.3
	add_child(_light)
	if weapon == Weapons.ROCKET:
		_sound = AudioStreamPlayer2D.new()
		_sound.stream = _loop_stream("rocket_fly")
		_sound.bus = "SFX"
		_sound.volume_db = -6.0
		_sound.max_distance = 1600.0
		_sound.attenuation = 1.6
		_sound.autoplay = _sound.stream != null
		add_child(_sound)
	else:
		_telegraph = Node2D.new()
		_telegraph.z_index = -10
		var mat := CanvasItemMaterial.new()
		mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		_telegraph.material = mat
		_telegraph.draw.connect(_draw_telegraph)
		add_child(_telegraph)
	return self

## The rocket loop: a looping copy of the effect (the shared one stays one-shot).
static func _loop_stream(sound: String) -> AudioStream:
	var s: AudioStream = Audio.streams.get(sound)
	var wav := s as AudioStreamWAV
	if wav == null:
		return s
	if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		wav = wav.duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	return wav

## One fixed step of the shared flight model from `pos` with `vel`:
## [new pos, new vel, met a wall or prop (rockets burst there), bounced].
static func advance(weapon_id: int, pos: Vector2, vel: Vector2, delta: float, space: PhysicsDirectSpaceState2D,
		query: PhysicsRayQueryParameters2D) -> Array:
	var motion := vel * delta
	if motion.length_squared() < 0.0001:
		return [pos, Vector2.ZERO, false, false]
	query.from = pos
	query.to = pos + motion
	query.collision_mask = MASK
	var hit := space.intersect_ray(query)
	if weapon_id == Weapons.ROCKET:
		if hit.is_empty():
			return [pos + motion, vel, false, false]
		return [(hit.position as Vector2) - vel.normalized() * 4.0, vel, true, false]
	var d := Weapons.def(weapon_id)
	if hit.is_empty():
		pos += motion
	else:
		var n: Vector2 = hit.normal
		pos = (hit.position as Vector2) + n * 3.0
		vel = vel.bounce(n) * float(d.bounce)
	vel *= exp(-float(d.drag) * delta)
	if vel.length() < 8.0:
		vel = Vector2.ZERO
	return [pos, vel, false, not hit.is_empty()]

func _physics_process(delta: float) -> void:
	age += delta
	if stopped:
		if age > float(Weapons.def(weapon).fuse) + 1.5:
			queue_free()
		return
	var space := get_world_2d().direct_space_state
	var r := advance(weapon, position, velocity, delta, space, _query)
	position = r[0]
	velocity = r[1]
	if bool(r[2]):
		stopped = true
		_sprite.visible = false
		_light.enabled = false
		if _sound != null:
			_sound.stop()
	elif bool(r[3]) and velocity.length() > 80.0:
		Audio.at("grenade_bounce", position, -8.0)
	# A missile whose EXPLODE never came (refused shot, lost peer).
	if age > float(Weapons.def(weapon).fuse) + 1.5:
		queue_free()

func _process(delta: float) -> void:
	if stopped:
		return
	if weapon == Weapons.ROCKET:
		_sprite.rotation = velocity.angle()
		_light.energy = 1.1 + Fx.rng.randf() * 0.4
		_smoke -= delta
		var juice: Juice = _juice()
		if _smoke <= 0.0 and juice != null and juice.on_screen(position, 80.0):
			_smoke = SMOKE_EVERY
			var back := -velocity.normalized()
			juice.puffs.emit(position + back * 16.0, back * Fx.rng.randf_range(20.0, 60.0) + Vector2(Fx.rng.randf_range(-12, 12),
				Fx.rng.randf_range(-12, 12)), Fx.rng.randf_range(0.5, 0.8), Fx.rng.randf_range(0.25, 0.4),
				Color(0.75, 0.74, 0.72, 0.45), Fx.rng.randf_range(-1.0, 1.0), 3.0, ParticleBatch.GROW)
			juice.sparks.emit(position + back * 14.0, back * Fx.rng.randf_range(120.0, 260.0), 0.1, 0.5,
				Color(1.0, 0.7, 0.3), 0.0, 6.0, ParticleBatch.ALIGN)
	else:
		_spin += velocity.length() * delta * 0.06
		_sprite.rotation = _spin
		var k := clampf(age / float(Weapons.def(weapon).fuse), 0.0, 1.0)
		_light.enabled = fmod(age * (4.0 + 14.0 * k), 1.0) < 0.5
		_telegraph.queue_redraw()

func _juice() -> Juice:
	var arena := get_tree().current_scene
	return arena.get("juice") as Juice if arena != null else null

## Launcher grenade: a faint blast ring in the shooter's colour.
func _draw_telegraph() -> void:
	var k := clampf(age / float(Weapons.def(weapon).fuse), 0.0, 1.0)
	var r := (float(Weapons.def(weapon).radius) + Player.RADIUS) * clampf(age / 0.1, 0.2, 1.0)
	var col := _color.lerp(Color(1.0, 0.3, 0.3), 0.5)
	_telegraph.draw_circle(Vector2.ZERO, r, Color(col, 0.04 + 0.06 * k))
	_telegraph.draw_arc(Vector2.ZERO, r, 0.0, TAU, 64, Color(col, 0.3 + 0.3 * k), 2.0, true)
