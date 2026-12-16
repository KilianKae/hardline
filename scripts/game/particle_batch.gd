class_name ParticleBatch
extends Node2D
## Pooled cosmetic particles of one texture, simulated and drawn by this one
## canvas item (no node per particle). `capacity` is a hard cap: when full,
## new particles replace old ones. Purely visual.

## Rotate along the velocity and stretch with speed (sparks).
const ALIGN := 1
## Flip like a paper chip: the height follows the spin (confetti).
const FLUTTER := 2
## Grow while fading (dust, smoke) instead of shrinking.
const GROW := 4
## Stay opaque and fade only over the last quarter (debris that lands).
const LATE_FADE := 8

var texture: Texture2D
var capacity := 256
var _n := 0
var _replace := 0
var _half := Vector2.ZERO
var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _size := PackedFloat32Array()
var _drag := PackedFloat32Array()
var _col := PackedColorArray()
var _flags := PackedInt32Array()
var _drawn := false

## Configures the batch; returns itself for chaining.
func setup(tex: Texture2D, cap: int, z: int, additive := false, unshaded := false) -> ParticleBatch:
	texture = tex
	capacity = cap
	z_index = z
	_half = tex.get_size() / 2.0
	_pos.resize(cap)
	_vel.resize(cap)
	_age.resize(cap)
	_life.resize(cap)
	_rot.resize(cap)
	_spin.resize(cap)
	_size.resize(cap)
	_drag.resize(cap)
	_col.resize(cap)
	_flags.resize(cap)
	if additive or unshaded:
		var mat := CanvasItemMaterial.new()
		if additive:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		if unshaded:
			mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = mat
	return self

func count() -> int:
	return _n

## One particle. `drag` is the velocity (and spin) decay rate per second.
func emit(pos: Vector2, vel: Vector2, life: float, size: float, color: Color, spin := 0.0, drag := 4.0,
		flags := 0, rot := -1.0) -> void:
	var i := _n
	if _n >= capacity:
		i = _replace
		_replace = (_replace + 1) % capacity
	else:
		_n += 1
	_pos[i] = pos
	_vel[i] = vel
	_age[i] = 0.0
	_life[i] = maxf(0.01, life)
	_rot[i] = rot if rot >= 0.0 else Fx.rng.randf() * TAU
	_spin[i] = spin
	_size[i] = size
	_drag[i] = drag
	_col[i] = color
	_flags[i] = flags

func clear() -> void:
	_n = 0
	queue_redraw()

func _process(delta: float) -> void:
	if _n == 0:
		if _drawn:
			_drawn = false
			queue_redraw()
		return
	var i := 0
	while i < _n:
		var age := _age[i] + delta
		if age >= _life[i]:
			_n -= 1
			if i != _n:
				_pos[i] = _pos[_n]
				_vel[i] = _vel[_n]
				_age[i] = _age[_n]
				_life[i] = _life[_n]
				_rot[i] = _rot[_n]
				_spin[i] = _spin[_n]
				_size[i] = _size[_n]
				_drag[i] = _drag[_n]
				_col[i] = _col[_n]
				_flags[i] = _flags[_n]
			continue
		_age[i] = age
		var damp := exp(-_drag[i] * delta)
		var v := _vel[i] * damp
		_vel[i] = v
		_pos[i] += v * delta
		_spin[i] *= damp
		_rot[i] += _spin[i] * delta
		i += 1
	_drawn = true
	queue_redraw()

func _draw() -> void:
	for i in range(_n):
		var t := _age[i] / _life[i]
		var f := _flags[i]
		var c := _col[i]
		if f & LATE_FADE:
			c.a *= clampf((1.0 - t) * 4.0, 0.0, 1.0)
		else:
			c.a *= 1.0 - t
		var s := _size[i] * ((1.0 + t * 1.2) if f & GROW else (1.0 - t * 0.4))
		var sc := Vector2(s, s)
		var r := _rot[i]
		if f & ALIGN:
			var v := _vel[i]
			r = v.angle()
			sc.x *= 1.0 + v.length() * 0.004
		if f & FLUTTER:
			sc.y *= maxf(0.2, absf(cos(_rot[i] * 1.7)))
		draw_set_transform(_pos[i], r, sc)
		draw_texture(texture, -_half, c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
