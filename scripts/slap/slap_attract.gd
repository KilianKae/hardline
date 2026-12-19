class_name SlapAttract
extends Control
## The menu's backdrop: a felt table under a lamp where cards keep flipping
## onto a pile and, now and then, a hand slaps it (silently) and sweeps it
## away. Purely for show; it plays no rules.

var _faces: Array[Texture2D] = []
var _back: Texture2D
var _hand: Texture2D
var _pile: Array = []  # [card, pos, rot]
var _fly := {}         # the card in the air
var _hands: Array = []
var _next := 0.6
var _t := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	for c in range(52):
		_faces.append(load("res://assets/slap/card_%d.svg" % c))
	_back = load("res://assets/slap/card_back.svg")
	_hand = load("res://assets/slap/hand.svg")

func _centre() -> Vector2:
	return Vector2(size.x * 0.7, size.y * 0.64)

func _process(delta: float) -> void:
	_t += delta
	_next -= delta
	var c := _centre()
	if _next <= 0.0 and _fly.is_empty():
		_next = _rng.randf_range(0.55, 0.9)
		var from := c + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized() * 520.0
		var card := _rng.randi() % 52
		if _rng.randf() < 0.12:
			card = 10 + 13 * (_rng.randi() % 4)
		_fly = {"card": card, "from": from, "to": c + Vector2(_rng.randf_range(-40, 40), _rng.randf_range(-24, 24)),
			"rot": _rng.randf_range(-0.5, 0.5), "t": 0.0}
	if not _fly.is_empty():
		_fly.t = float(_fly.t) + delta
		if float(_fly.t) >= 0.2:
			_pile.append([_fly.card, _fly.to, _fly.rot])
			var r := SlapRules.rank(int(_fly.card))
			var hit := r == 11 or (_pile.size() >= 2 and SlapRules.rank(int(_pile[-2][0])) == r)
			if hit or _pile.size() > 14:
				for i in range(_rng.randi_range(1, 3)):
					var a := _rng.randf() * TAU
					var from := c + Vector2(cos(a), sin(a)) * 640.0
					_hands.append({"from": from, "to": c + Vector2(_rng.randf_range(-30, 30), _rng.randf_range(-20, 20)),
						"t": -0.08 * i, "col": Player.COLORS[_rng.randi() % Player.COLORS.size()],
						"rot": (c - from).angle() + PI * 0.5})
				_next = 1.4
			_fly = {}
	var keep: Array = []
	for h: Dictionary in _hands:
		h.t = float(h.t) + delta
		if float(h.t) < 1.0:
			keep.append(h)
		if float(h.t) >= 0.75 and not _pile.is_empty():
			_pile.clear()
	_hands = keep
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0b0d14"))
	var c := _centre()
	var pts := PackedVector2Array()
	for i in range(48):
		var a := i * TAU / 48.0
		pts.append(c + Vector2(cos(a) * 620.0, sin(a) * 380.0))
	draw_colored_polygon(pts, Color("#3b1e10"))
	var felt := PackedVector2Array()
	for i in range(48):
		var a := i * TAU / 48.0
		felt.append(c + Vector2(cos(a) * 596.0, sin(a) * 360.0))
	draw_colored_polygon(felt, Color("#136052"))
	for i in range(5):
		draw_circle(c, 300.0 - i * 50.0, Color(1, 0.93, 0.75, 0.025))
	for p: Array in _pile:
		_card(int(p[0]), p[1], float(p[2]), 1.0, 1.0)
	if not _fly.is_empty():
		var k := clampf(float(_fly.t) / 0.2, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		_card(int(_fly.card), (_fly.from as Vector2).lerp(_fly.to, e), float(_fly.rot) * e, 1.0 + 0.3 * sin(k * PI), k)
	for h: Dictionary in _hands:
		var t := float(h.t)
		if t < 0.0:
			continue
		var p: Vector2 = (h.from as Vector2).lerp(h.to, minf(1.0, t / 0.07))
		if t > 0.7:
			p = (h.to as Vector2).lerp(h.from, minf(1.0, (t - 0.7) / 0.25))
		var sz := _hand.get_size() * 0.66
		draw_set_transform(p, float(h.rot), Vector2.ONE)
		draw_texture_rect(_hand, Rect2(-sz * 0.5, sz), false, h.col)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _card(card: int, pos: Vector2, rot: float, sc: float, face: float) -> void:
	var sz := Vector2(150, 210) * sc
	var squeeze := maxf(0.06, absf(cos(face * PI)))
	draw_set_transform(pos + Vector2(5, 8), rot, Vector2(squeeze, 1.0))
	draw_rect(Rect2(-sz * 0.5, sz), Color(0, 0, 0, 0.3))
	draw_set_transform(pos, rot, Vector2(squeeze, 1.0))
	draw_texture_rect(_faces[card] if face >= 0.5 else _back, Rect2(-sz * 0.5, sz), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
