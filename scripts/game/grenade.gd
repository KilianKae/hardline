class_name Grenade
extends Node2D
## A thrown grenade. Every peer simulates the same deterministic flight
## from the host's GRENADE event (fixed 60 Hz steps, bounces off walls and
## props). Only the host decides when and where it explodes (EXPLODE).
## While live it shows its blast radius on the ground and beeps, faster as
## the fuse runs out (presentation only).

const DRAG := 2.0
const BOUNCE := 0.5
const MASK := 1 | 2

var gid := -1
var token := 0
var thrower := 0
var velocity := Vector2.ZERO
var age := 0.0
var exploded := false
var _sprite: Sprite2D
var _light: PointLight2D
var _spin := 0.0
var _telegraph: Node2D
var _beep_left := 0.0
var _pulse := 0.0

func setup(grenade_id: int, owner_id: int, local_token: int, origin: Vector2, vel: Vector2) -> void:
	gid = grenade_id
	thrower = owner_id
	token = local_token
	position = origin
	velocity = vel
	_sprite = Sprite2D.new()
	_sprite.texture = Fx.tex("grenade")
	add_child(_sprite)
	_light = PointLight2D.new()
	_light.texture = Fx.tex("light")
	_light.texture_scale = 0.35
	_light.color = Color(1.0, 0.25, 0.2)
	_light.energy = 1.2
	add_child(_light)
	_telegraph = Node2D.new()
	_telegraph.z_index = -10  # on the ground: under props and players
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_telegraph.material = mat
	_telegraph.draw.connect(_draw_telegraph)
	add_child(_telegraph)

func _physics_process(delta: float) -> void:
	if exploded:
		return
	age += delta
	var motion := velocity * delta
	if motion.length_squared() > 0.01:
		var space := get_world_2d().direct_space_state
		var q := PhysicsRayQueryParameters2D.create(position, position + motion, MASK)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			position += motion
		else:
			var n: Vector2 = hit.normal
			position = (hit.position as Vector2) + n * 3.0
			velocity = velocity.bounce(n) * BOUNCE
			if velocity.length() > 80.0:
				Audio.at("grenade_bounce", position, -6.0)
	velocity *= exp(-DRAG * delta)
	if velocity.length() < 6.0:
		velocity = Vector2.ZERO
	_spin += velocity.length() * delta * 0.05
	_sprite.rotation = _spin
	# Blink faster as the fuse runs out.
	var left := maxf(0.0, Weapons.GRENADE_FUSE - age)
	var rate := 3.0 + (1.0 - left / Weapons.GRENADE_FUSE) * 14.0
	_light.enabled = fmod(age * rate, 1.0) < 0.5
	# A predicted grenade whose explosion never arrived.
	if age > Weapons.GRENADE_FUSE + 1.0:
		queue_free()

# --- Telegraph (visual and audio only) ---------------------------------------

func _process(delta: float) -> void:
	if exploded:
		return
	var k := clampf(age / Weapons.GRENADE_FUSE, 0.0, 1.0)
	_beep_left -= delta
	if _beep_left <= 0.0 and k < 0.98:
		_beep_left = lerpf(0.42, 0.065, pow(k, 1.3))
		_pulse = 1.0
		Audio.at("grenade_beep", global_position, -12.0 + 6.0 * k, 0.0)
	_pulse = maxf(0.0, _pulse - delta * 7.0)
	_telegraph.queue_redraw()

## The danger area (blast radius + a player's radius), filling up and
## flashing with each beep; an inner ring shrinks with the fuse.
func _draw_telegraph() -> void:
	var k := clampf(age / Weapons.GRENADE_FUSE, 0.0, 1.0)
	var r := (Weapons.GRENADE_RADIUS + Player.RADIUS) * clampf(age / 0.12, 0.15, 1.0)
	var col := Color(1.0, 0.32 - 0.17 * k, 0.18)
	_telegraph.draw_circle(Vector2.ZERO, r, Color(col, 0.04 + 0.08 * k + 0.08 * _pulse))
	_telegraph.draw_arc(Vector2.ZERO, r, 0.0, TAU, 72, Color(col, 0.35 + 0.25 * k + 0.35 * _pulse), 2.0 + 2.0 * _pulse, true)
	_telegraph.draw_arc(Vector2.ZERO, r * (1.0 - k), 0.0, TAU, 48, Color(col, 0.22), 1.5, true)
