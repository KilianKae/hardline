class_name CasingBatch
extends Node2D
## Spent shell casings: ejected to the gun's side, tumbling and bouncing
## (a fake height), then resting on the floor for the rest of the round.
## Flying ones are drawn by this canvas item; resting ones by a child that
## only redraws when one lands or fades. Past CAP the oldest fade out.
## Purely visual.

const CAP := 150
const FADE_TIME := 0.6
const MAX_FLYING := 64
const GRAVITY := 900.0

## Emitted on a casing's first bounce (for the tink sound).
signal landed(pos: Vector2)

var textures: Array[Texture2D] = []
# Flying: [pos, vel, rot, spin, height, vheight, kind, scale, bounces]
var _flying: Array = []
# Resting, oldest first.
var _rpos := PackedVector2Array()
var _rrot := PackedFloat32Array()
var _rkind := PackedInt32Array()
var _rscale := PackedFloat32Array()
var _ralpha := PackedFloat32Array()
var _rest: Node2D
var _fading := false

func setup(tex: Array[Texture2D], z: int) -> CasingBatch:
	textures = tex
	z_index = z
	_rest = Node2D.new()
	_rest.show_behind_parent = true
	_rest.draw.connect(_draw_rest)
	add_child(_rest)
	return self

## Ejects one casing of `kind` (index into textures) from `pos`.
func eject(pos: Vector2, vel: Vector2, kind: int, scale_k := 1.0) -> void:
	if _flying.size() >= MAX_FLYING:
		_settle(_flying.pop_front())
	_flying.append([pos, vel, Fx.rng.randf() * TAU, Fx.rng.randf_range(-24.0, 24.0), 2.0,
		Fx.rng.randf_range(120.0, 200.0), kind, scale_k, 0])

func resting_count() -> int:
	return _rpos.size()

func clear() -> void:
	_flying.clear()
	_rpos.clear()
	_rrot.clear()
	_rkind.clear()
	_rscale.clear()
	_ralpha.clear()
	_rest.queue_redraw()
	queue_redraw()

func _process(delta: float) -> void:
	if not _flying.is_empty():
		var i := 0
		while i < _flying.size():
			var c: Array = _flying[i]
			var v: Vector2 = c[1]
			var h := float(c[4])
			var vh := float(c[5]) - GRAVITY * delta
			h += vh * delta
			if h <= 0.0:
				h = 0.0
				if int(c[8]) == 0:
					landed.emit(c[0])
				c[8] = int(c[8]) + 1
				vh = -vh * 0.35
				v *= 0.55
				c[3] = float(c[3]) * 0.5
				if vh < 40.0 or int(c[8]) >= 3:
					vh = 0.0
			v *= exp(-2.5 * delta)
			c[0] = (c[0] as Vector2) + v * delta
			c[1] = v
			c[2] = float(c[2]) + float(c[3]) * delta
			c[4] = h
			c[5] = vh
			if h <= 0.0 and vh == 0.0 and v.length() < 25.0:
				_flying.remove_at(i)
				_settle(c)
			else:
				i += 1
		queue_redraw()
	if _fading:
		_fading = false
		var excess := _rpos.size() - CAP
		var gone := 0
		for k in range(maxi(0, excess)):
			_ralpha[k] -= delta / FADE_TIME
			if _ralpha[k] <= 0.0:
				gone += 1
			else:
				_fading = true
		for k in range(gone):
			_rpos.remove_at(0)
			_rrot.remove_at(0)
			_rkind.remove_at(0)
			_rscale.remove_at(0)
			_ralpha.remove_at(0)
		_fading = _fading or _rpos.size() > CAP
		_rest.queue_redraw()

func _settle(c: Array) -> void:
	_rpos.append(c[0])
	_rrot.append(float(c[2]))
	_rkind.append(int(c[6]))
	_rscale.append(float(c[7]))
	_ralpha.append(1.0)
	if _rpos.size() > CAP:
		_fading = true
	_rest.queue_redraw()

func _draw() -> void:
	for c: Array in _flying:
		var tex := textures[int(c[6])]
		var s := float(c[7]) * (1.0 + float(c[4]) * 0.012)
		draw_set_transform(c[0], float(c[2]), Vector2(s, s))
		draw_texture(tex, -tex.get_size() / 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_rest() -> void:
	for k in range(_rpos.size()):
		var tex := textures[_rkind[k]]
		var s := _rscale[k]
		_rest.draw_set_transform(_rpos[k], _rrot[k], Vector2(s, s))
		_rest.draw_texture(tex, -tex.get_size() / 2.0, Color(0.6, 0.6, 0.62, _ralpha[k]))
	_rest.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
