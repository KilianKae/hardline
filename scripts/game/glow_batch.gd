class_name GlowBatch
extends Node2D
## Additive, unshaded flashes drawn by one canvas item (no node per effect):
## textured flashes (one-frame muzzle discs, muzzle stars, shockwave rings,
## afterimages). Capped; purely visual. Bullets draw themselves
## (projectiles.gd).

const MAX_SPRITES := 160

# Sprites: [texture, pos, rot, scale_from, scale_to, color, age, life, fade, offset]
var _sprites: Array = []
var _drawn := false

func setup(z: int) -> GlowBatch:
	z_index = z
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	return self

## A textured flash. `offset` moves the texture's centre (e.g. a muzzle
## star whose origin is its left edge); `fade` false keeps it opaque.
func sprite(tex: Texture2D, pos: Vector2, rot: float, scale_from: float, scale_to: float, color: Color,
		life: float, fade := true, offset := Vector2.ZERO, stretch := 1.0) -> void:
	if _sprites.size() >= MAX_SPRITES:
		_sprites.pop_front()
	_sprites.append([tex, pos, rot, scale_from, scale_to, color, 0.0, life, fade, offset, stretch])

func _process(delta: float) -> void:
	if _sprites.is_empty():
		if _drawn:
			_drawn = false
			queue_redraw()
		return
	_age(_sprites, 6, delta)
	_drawn = true
	queue_redraw()

## Ages every entry (age at `age_i`, life right after) and drops dead ones.
static func _age(list: Array, age_i: int, delta: float) -> void:
	var i := 0
	while i < list.size():
		var e: Array = list[i]
		e[age_i] = float(e[age_i]) + delta
		if float(e[age_i]) >= float(e[age_i + 1]):
			list.remove_at(i)
		else:
			i += 1

func _draw() -> void:
	for e: Array in _sprites:
		var tex: Texture2D = e[0]
		var t := float(e[6]) / float(e[7])
		var ease_t := 1.0 - pow(1.0 - t, 3.0)
		var s := lerpf(float(e[3]), float(e[4]), ease_t)
		var c: Color = e[5]
		if bool(e[8]):
			c.a *= 1.0 - t
		draw_set_transform(e[1], float(e[2]), Vector2(s * float(e[10]), s))
		draw_texture(tex, -tex.get_size() / 2.0 + (e[9] as Vector2), c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
