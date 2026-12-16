class_name GlowBatch
extends Node2D
## Additive, unshaded flashes drawn by one canvas item (no node per effect):
## bullet tracers (a trail in the shooter's colour with a white core, the
## tail chasing the head) and textured flashes (one-frame muzzle discs,
## muzzle stars, shockwave rings, afterimages). Capped; purely visual.

const MAX_TRACERS := 160
const MAX_SPRITES := 160
const CORE := Color(1.0, 1.0, 1.0, 1.0)

# Tracers: [from, to, color, width, age, life]
var _tracers: Array = []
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

func tracer(from: Vector2, to: Vector2, color: Color, width: float, life: float) -> void:
	if _tracers.size() >= MAX_TRACERS:
		_tracers.pop_front()
	_tracers.append([from, to, color, width, 0.0, life])

## A textured flash. `offset` moves the texture's centre (e.g. a muzzle
## star whose origin is its left edge); `fade` false keeps it opaque.
func sprite(tex: Texture2D, pos: Vector2, rot: float, scale_from: float, scale_to: float, color: Color,
		life: float, fade := true, offset := Vector2.ZERO, stretch := 1.0) -> void:
	if _sprites.size() >= MAX_SPRITES:
		_sprites.pop_front()
	_sprites.append([tex, pos, rot, scale_from, scale_to, color, 0.0, life, fade, offset, stretch])

func _process(delta: float) -> void:
	if _tracers.is_empty() and _sprites.is_empty():
		if _drawn:
			_drawn = false
			queue_redraw()
		return
	_age(_tracers, 4, delta)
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
	for e: Array in _tracers:
		var from: Vector2 = e[0]
		var to: Vector2 = e[1]
		var color: Color = e[2]
		var t := float(e[4]) / float(e[5])
		var tail := from.lerp(to, minf(1.0, t * 1.15) * 0.9)
		var span := to - tail
		if span.length_squared() < 1.0:
			continue
		var w := float(e[3]) * (1.0 - t * 0.55)
		var n := span.normalized().orthogonal() * w * 0.5
		var head := Color(color, (1.0 - t) * color.a)
		var fade := Color(color, 0.0)
		draw_primitive(PackedVector2Array([tail + n, to + n, to - n, tail - n]),
			PackedColorArray([fade, head, head, fade]), PackedVector2Array())
		var core_tail := tail.lerp(to, 0.55)
		var nc := n * 0.38
		var core := Color(CORE, 1.0 - t)
		var core_fade := Color(CORE, 0.0)
		draw_primitive(PackedVector2Array([core_tail + nc, to + nc, to - nc, core_tail - nc]),
			PackedColorArray([core_fade, core, core, core_fade]), PackedVector2Array())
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
