extends GamePreview
## Slapline's start-screen card picture: cards flip onto a pile on the felt;
## when a pattern lands (a jack, a pair, a sandwich) a hand slams it, the
## pattern's name pops, and the pile slides off to the slapper. A scripted
## loop, so the card always shows all three patterns.

## The loop: [card ids flipped in order, the rule that ends it, the hand's colour].
const ROUNDS := [
	[[6, 16, 10], SlapRules.JACK, Color("#ff5a4a")],
	[[3, 21, 47], SlapRules.PAIR, Color("#4aa8ff")],
	[[4, 28, 43], SlapRules.SANDWICH, Color("#5ee06a")],
	[[38, 2, 49], SlapRules.JACK, Color("#ffc93a")],
]
const STEP := 0.55
const HOLD := 1.1
const CARD_H := 0.62  # of the picture's height

var _faces := {}
var _hand: Texture2D
var _back: Texture2D

func _ready() -> void:
	super()
	_hand = load("res://assets/slap/hand.svg")
	_back = load("res://assets/slap/card_back.svg")

func _process(delta: float) -> void:
	# Added by the hub's card as its child: play fast while the card is hovered.
	var card := get_parent() as GamePreview
	if card != null:
		hot = card.hot
	super(delta)

func _face(c: int) -> Texture2D:
	if not _faces.has(c):
		_faces[c] = load("res://assets/slap/card_%d.svg" % c)
	return _faces[c]

func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#0b0d14"))
	# The felt: a wide oval with a rail.
	_oval(s * 0.5 + Vector2(0, 4), Vector2(s.x * 0.62, s.y * 0.62), Color("#3b1e10"))
	_oval(s * 0.5 + Vector2(0, 4), Vector2(s.x * 0.6, s.y * 0.58), Color("#136052"))
	var round_len := STEP * 3.0 + HOLD
	var total := round_len * ROUNDS.size()
	var tt := fmod(_t * 1.6, total)
	var ri := int(tt / round_len)
	var rt := tt - ri * round_len
	var rd: Array = ROUNDS[ri]
	var cards: Array = rd[0]
	var ch := s.y * CARD_H
	var cw := ch * 124.0 / 174.0
	var mid := s * 0.5 + Vector2(0, 4)
	# Face-down stacks at the sides.
	for side in [-1.0, 1.0]:
		for k in range(3):
			var p: Vector2 = Vector2(s.x * 0.5 + side * s.x * 0.36, mid.y + 6.0 - k * 2.0)
			_card_at(_back, p, side * 0.3, cw * 0.7, ch * 0.7)
	var slap_at := STEP * 3.0
	var sweep := clampf((rt - slap_at - 0.6) / 0.3, 0.0, 1.0)
	var away := Vector2(0, s.y * 0.9) if ri % 2 == 0 else Vector2(s.x * 0.5, 0)
	for i in range(cards.size()):
		var land := STEP * i
		if rt < land:
			break
		var k := clampf((rt - land) / 0.16, 0.0, 1.0)
		var from := Vector2(s.x * 0.5 + (-1.0 if i % 2 == 0 else 1.0) * s.x * 0.36, mid.y)
		var to := mid + Vector2((i - 1) * cw * 0.42, -i * 1.5)
		var p := from.lerp(to, 1.0 - pow(1.0 - k, 3.0)) + away * sweep * sweep
		p.y -= sin(k * PI) * 8.0
		var tex: Texture2D = _face(int(cards[i])) if k >= 0.5 else _back
		_card_at(tex, p, (i - 1) * 0.06, cw * (1.0 + 0.25 * sin(k * PI)), ch * (1.0 + 0.25 * sin(k * PI)))
	if rt >= slap_at and sweep < 1.0:
		var h := clampf((rt - slap_at) / 0.07, 0.0, 1.0)
		# From the bottom left: the hub's tag sits over the card's bottom right.
		var hp := (mid + Vector2(-s.x * 0.18, s.y * 0.7)).lerp(mid + Vector2(-cw * 1.05, ch * 0.3), h)
		var hs := ch * 0.95 * (1.2 - 0.2 * h)
		var sz := Vector2(hs * 220.0 / 280.0, hs)
		draw_set_transform(hp + Vector2(3, 4), 0.5, Vector2(-1, 1))
		draw_texture_rect(_hand, Rect2(-sz * 0.5, sz), false, Color(0, 0, 0, 0.3))
		draw_set_transform(hp, 0.5, Vector2(-1, 1))
		draw_texture_rect(_hand, Rect2(-sz * 0.5, sz), false, rd[2])
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if h >= 1.0:
			# The callout pops over the pile.
			var age := rt - slap_at - 0.07
			var pop := 1.0 + 0.6 * maxf(0.0, 1.0 - age / 0.12)
			var word := str(SlapRules.NAMES[int(rd[1])]) + "!"
			var fs := int(s.y * 0.26 * pop)
			var col: Color = SlapRules.COLORS[int(rd[1])]
			var base := Vector2(s.x * 0.12, s.y * 0.27 + fs * 0.36)
			draw_string_outline(_font, base, word, HORIZONTAL_ALIGNMENT_CENTER, s.x, fs, 6, Color(0, 0, 0, 0.85))
			draw_string(_font, base, word, HORIZONTAL_ALIGNMENT_CENTER, s.x, fs, col)
	draw_rect(Rect2(0, s.y - 14, s.x, 14), Color(0, 0, 0, 0.18))
	draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.35), false, 2.0)

func _card_at(tex: Texture2D, p: Vector2, rot: float, w: float, h: float) -> void:
	draw_set_transform(p + Vector2(2, 3), rot, Vector2.ONE)
	draw_rect(Rect2(-w * 0.5, -h * 0.5, w, h), Color(0, 0, 0, 0.3))
	draw_set_transform(p, rot, Vector2.ONE)
	draw_texture_rect(tex, Rect2(-w * 0.5, -h * 0.5, w, h), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _oval(c: Vector2, r: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(40):
		var a := i * TAU / 40.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_colored_polygon(pts, col)
