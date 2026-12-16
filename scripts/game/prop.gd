class_name Prop
extends StaticBody2D
## Destructible cover: wooden crates and explosive barrels. The host owns
## hp and alive; every peer shows the state the PROP events carry.

const CRATE := 0
const BARREL := 1
const MAX_HP := [70, 30]
const RADIUS := [30.0, 25.0]

var id := 0
var kind := CRATE
var hp := 0
var alive := true
var _sprite: Sprite2D
var _cracks: Sprite2D
var _shape: CollisionShape2D
var _occluder: LightOccluder2D
var _shake := 0.0

func setup(prop_id: int, prop_kind: int, pos: Vector2) -> void:
	id = prop_id
	kind = prop_kind
	hp = MAX_HP[kind]
	position = pos
	collision_layer = 2
	collision_mask = 0
	_shape = CollisionShape2D.new()
	if kind == CRATE:
		var r := RectangleShape2D.new()
		r.size = Vector2(56, 56)
		_shape.shape = r
	else:
		var c := CircleShape2D.new()
		c.radius = 24
		_shape.shape = c
	add_child(_shape)
	_sprite = Sprite2D.new()
	_sprite.texture = Fx.tex("crate" if kind == CRATE else "barrel")
	_sprite.rotation = Fx.rng.randf_range(-0.12, 0.12) if kind == CRATE else Fx.rng.randf() * TAU
	if kind == CRATE:
		_sprite.scale = Vector2.ONE * 0.92
		_cracks = Sprite2D.new()
		_cracks.texture = Fx.tex("crate_cracks")
		_cracks.visible = false
		_sprite.add_child(_cracks)
	add_child(_sprite)
	if kind == CRATE:
		_occluder = LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		poly.polygon = PackedVector2Array([Vector2(-26, -26), Vector2(26, -26), Vector2(26, 26), Vector2(-26, 26)])
		_occluder.occluder = poly
		add_child(_occluder)

func radius() -> float:
	return RADIUS[kind]

## Applies the host's state; `fx_layer` gets the break effect.
func apply(new_hp: int, new_alive: bool, fx_layer: Node2D, decals: Node2D) -> void:
	var was_alive := alive
	if new_hp < hp and new_alive:
		_shake = 0.18
	hp = new_hp
	alive = new_alive
	if _cracks != null:
		_cracks.visible = alive and hp < MAX_HP[kind] * 0.55
	if was_alive and not alive:
		if kind == CRATE:
			Fx.debris(fx_layer, global_position)
			Audio.at("crate_break", global_position)
		else:
			Fx.decal(decals, "scorch", global_position, 0.7)
	elif not was_alive and alive:
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, 0.4)
	_sprite.visible = alive
	_shape.set_deferred("disabled", not alive)
	if _occluder != null:
		_occluder.visible = alive

func _process(delta: float) -> void:
	if _shake > 0.0:
		_shake -= delta
		_sprite.position = Vector2(Fx.rng.randf_range(-2, 2), Fx.rng.randf_range(-2, 2)) if _shake > 0.0 else Vector2.ZERO
