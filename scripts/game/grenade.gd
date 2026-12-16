class_name Grenade
extends Node2D
## A thrown grenade. Every peer simulates the same deterministic flight
## from the host's GRENADE event (fixed 60 Hz steps, bounces off walls and
## props). Only the host decides when and where it explodes (EXPLODE).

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
