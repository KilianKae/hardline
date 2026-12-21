class_name SlapTable
extends Node2D
## A flipped card's face is drawn for the first time this frame (the human
## model starts reacting at the next frame on screen).
signal face_shown
## Slapline's table, drawn: felt under a lamp, every seat's face-down stack
## round an ellipse (this machine's player at the bottom), the pile in the
## middle with its last three cards fanned so pairs and sandwiches read at a
## glance, and the loud parts: cards flipped big from a seat onto the pile,
## hands that fly in and smack it (screen shake, a ring, sparks), the pile
## swept to whoever won it, penalty cards slid under, knock-out stamps.
## Everything animates from what SlapGame (slap.gd) tells it; it decides
## nothing.

## Right of the screen centre: the left edge is the rules sidebar.
const CENTER := Vector2(710, 368)
const RX := 400.0
const RY := 222.0
const CARD := Vector2(124, 174)
const STACK := Vector2(56, 78)
const FLIP_TIME := 0.15
const HAND_TRAVEL := 0.065
const HAND_SCALE := 0.6
const SWEEP_DELAY := 0.32
const SWEEP_TIME := 0.42

var game: Node
var faces: Array[Texture2D] = []
var back: Texture2D
var hand_tex: Texture2D
var lamp: Texture2D
var cam: Camera2D
## Cards lying on the pile: {card (-1 face down), pos, rot, scale, tpos, trot, fresh}.
var pile: Array = []
## Cards in the air: {from, to, t, dur, card, rot0, rot1, s0, s1, face0, face1, land (pile entry or null), delay}.
var flying: Array = []
## Hands on their way to, on, or back from the pile.
var hands: Array = []
var texts: Array = []
var rings: Array = []
var sparks: Array = []
var _proof_fx := {}  # {positions, rots, color, t, dur, rule}
var shown := []  # the stack counts as drawn (eased toward the real ones)
var flash := {}  # seat -> seconds of a coloured flash left
var stamps := {}  # seat -> knock-out reason
var _shake := 0.0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _shadow: StyleBoxFlat
var _plate: StyleBoxFlat
var _deal_left := 0.0
var _deal_next := 0.0
var _deal_seat := 0
var _font: Font
var _bold: Font

func _ready() -> void:
	_rng.randomize()
	for c in range(52):
		faces.append(load("res://assets/slap/card_%d.svg" % c))
	back = load("res://assets/slap/card_back.svg")
	hand_tex = load("res://assets/slap/hand.svg")
	_font = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.93, 0.75, 0.22))
	g.set_color(1, Color(1.0, 0.93, 0.75, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 256
	gt.height = 256
	lamp = gt
	_shadow = StyleBoxFlat.new()
	_shadow.bg_color = Color(0, 0, 0, 0.32)
	_shadow.set_corner_radius_all(10)
	_plate = UiTheme.box(Color(0.04, 0.05, 0.07, 0.92), Color(1, 1, 1, 0.1), 9, 1, 0)
	cam = Camera2D.new()
	cam.position = Vector2(640, 360)
	add_child(cam)
	cam.make_current()
	rebuild()

func rebuild() -> void:
	shown.resize(game.seats.size())
	for i in range(shown.size()):
		shown[i] = float(game.counts[i]) if i < game.counts.size() else 0.0
	_rebuild_pile()

## The pile as the game state has it (a joiner's first look).
func _rebuild_pile() -> void:
	pile.clear()
	for i in range(mini(int(game.down), 8)):
		pile.append(_entry(-1))
	for c: int in game.up:
		pile.append(_entry(c))
	_layout()
	for e: Dictionary in pile:
		e.pos = e.tpos
		e.rot = e.trot

func _entry(card: int) -> Dictionary:
	return {"card": card, "pos": CENTER, "rot": 0.0, "scale": 1.0, "tpos": CENTER, "trot": 0.0, "seed": _rng.randi()}

# --- Geometry --------------------------------------------------------------------------

func seat_angle(s: int) -> float:
	var n := maxi(1, game.seats.size())
	return PI * 0.5 + float(s - int(game.home_seat())) * TAU / n

func seat_pos(s: int) -> Vector2:
	var a := seat_angle(s)
	return CENTER + Vector2(cos(a) * RX, sin(a) * RY)

## Where a hand comes from: beyond the seat, off the table's edge.
func _hand_origin(s: int) -> Vector2:
	var a := seat_angle(s)
	return CENTER + Vector2(cos(a) * (RX + 220.0), sin(a) * (RY + 200.0))

## Targets for every pile card: the last three fanned left to right (the
## top one rightmost, each corner index peeking out), older ones in a messy
## heap under them, face-down penalty cards under all of it.
func _layout() -> void:
	var faceup: Array = []
	for e: Dictionary in pile:
		if int(e.card) >= 0:
			faceup.append(e)
	var n := faceup.size()
	var fan := [Vector2(48, 2), Vector2(2, -3), Vector2(-44, -8)]
	if n == 1:
		fan = [Vector2(0, 0)]
	elif n == 2:
		fan = [Vector2(24, 1), Vector2(-22, -4)]
	var k := 0
	for i in range(pile.size()):
		var e: Dictionary = pile[i]
		var r := RandomNumberGenerator.new()
		r.seed = int(e.seed)
		if int(e.card) < 0:
			e.tpos = CENTER + Vector2(r.randf_range(-30, 30), r.randf_range(-18, 22))
			e.trot = r.randf_range(-0.7, 0.7)
			continue
		var from_top := n - 1 - k
		k += 1
		if from_top < fan.size():
			e.tpos = CENTER + fan[from_top]
			e.trot = r.randf_range(-0.07, 0.07) - 0.03 * from_top
		else:
			e.tpos = CENTER + Vector2(r.randf_range(-22, 22), r.randf_range(-14, 14))
			e.trot = r.randf_range(-0.45, 0.45)

# --- Events from the game ---------------------------------------------------------------

func deal() -> void:
	pile.clear()
	flying.clear()
	hands.clear()
	stamps.clear()
	flash.clear()
	_proof_fx = {}
	shown.resize(game.seats.size())
	for i in range(shown.size()):
		shown[i] = 0.0
	_deal_left = SlapServer.DEAL - 0.5
	_deal_next = 0.0
	_deal_seat = int(game.turn)
	Audio.flat("slap_deal", -4.0)

func flip_card(s: int, card: int, _k: int) -> void:
	var e := _entry(card)
	pile.append(e)
	_layout()
	var from := seat_pos(s)
	e.pos = e.tpos
	e.rot = e.trot
	flying.append({"from": from, "to": e.tpos, "t": 0.0, "dur": FLIP_TIME, "card": card, "rot0": seat_angle(s) - PI * 0.5,
		"rot1": e.trot, "s0": STACK.x / CARD.x, "s1": 1.32, "face0": 0.0, "face1": 1.0, "land": e, "delay": 0.0})
	e["hidden"] = true
	if s >= 0 and s < shown.size():
		shown[s] = float(game.counts[s])
	Audio.flat("slap_flip", -3.0, 0.08)

## A hand flies at the pile. result: -1 this machine's own (not judged yet),
## else SlapServer.Res.
func slap_hand(s: int, result: int) -> void:
	# On the slapper's own side of the pile, so the card that triggered it
	# stays visible in the middle.
	var dir := (seat_pos(s) - CENTER).normalized()
	var to := CENTER + dir * _rng.randf_range(58.0, 78.0) + dir.orthogonal() * _rng.randf_range(-30.0, 30.0)
	var from := _hand_origin(s)
	var rot := (to - from).angle() + PI * 0.5 + _rng.randf_range(-0.2, 0.2)
	var id: int = game.id_at(s)
	hands.append({"seat": s, "from": from, "to": to, "t": 0.0, "rot": rot, "result": result, "color": game.color_of(id),
		"hold": 0.75 if result != SlapServer.Res.LATE else 0.3, "landed": false, "local": game.is_local(id), "won": false})

func mark_hand(s: int, result: int) -> void:
	for h: Dictionary in hands:
		if int(h.seat) == s and int(h.result) == -1:
			h.result = result
			if result == SlapServer.Res.WRONG:
				h.hold = minf(float(h.hold), float(h.t) + 0.45)
			return

func take(s: int, n: int, rule := 0) -> void:
	# Capture the triggering cards' positions for a brief post-slap gold highlight.
	if rule != 0 and rule != SlapRules.CHALLENGE:
		var faceup: Array = []
		for e: Dictionary in pile:
			if int(e.card) >= 0:
				faceup.append(e)
		var span := mini(int(SlapRules.SPAN.get(rule, 1)), faceup.size())
		if span > 0:
			var pts: Array = []
			var rots: Array = []
			for idx in range(faceup.size() - span, faceup.size()):
				pts.append((faceup[idx] as Dictionary).pos)
				rots.append(float((faceup[idx] as Dictionary).rot))
			_proof_fx = {"positions": pts, "rots": rots, "color": SlapRules.COLORS.get(rule, UiTheme.ACCENT_2),
				"t": 0.0, "dur": 0.68, "rule": rule}
	# The winning hand goes to the bottom of the heap of hands (it was first).
	var win: Array = []
	var rest: Array = []
	for h: Dictionary in hands:
		if int(h.seat) == s and not win.size():
			h.won = true
			win.append(h)
		else:
			rest.append(h)
	hands = win + rest
	for h: Dictionary in hands:
		h.hold = float(h.t) + SWEEP_DELAY + 0.12
	var to := seat_pos(s)
	var i := 0
	for e: Dictionary in pile:
		flying.append({"from": e.pos, "to": to + Vector2(_rng.randf_range(-8, 8), _rng.randf_range(-6, 6)), "t": 0.0,
			"dur": SWEEP_TIME + 0.01 * i, "card": int(e.card), "rot0": float(e.rot), "rot1": seat_angle(s) - PI * 0.5,
			"s0": float(e.scale), "s1": STACK.x / CARD.x, "face0": 1.0 if int(e.card) >= 0 else 0.0, "face1": 0.0,
			"land": null, "delay": SWEEP_DELAY, "count_to": s})
		i += 1
	for f: Dictionary in flying:
		if f.land != null:
			f.land = null  # a card still in the air just joins the sweep's target
			f.to = to
	pile.clear()
	flash[s] = 0.9
	if s < shown.size():
		_count_later(s, float(game.counts[s]), SWEEP_DELAY + SWEEP_TIME)
	shake(10.0)
	_burst(CENTER, game.color_of(game.id_at(s)), 26, 340.0)
	seat_text(s, "+%d" % n, Color.WHITE)

var _count_queue: Array = []
func _count_later(s: int, v: float, after: float) -> void:
	_count_queue.append([s, v, after])

func burn(s: int, n: int, reason: int) -> void:
	var from := seat_pos(s)
	for i in range(mini(n, 6)):
		var e := _entry(-1)
		e["hidden"] = true
		pile.insert(0, e)
		_layout()
		e.pos = e.tpos
		e.rot = e.trot
		flying.append({"from": from, "to": e.tpos, "t": 0.0, "dur": 0.3, "card": -1, "rot0": seat_angle(s) - PI * 0.5,
			"rot1": e.trot, "s0": STACK.x / CARD.x, "s1": 1.0, "face0": 0.0, "face1": 0.0, "land": e, "delay": 0.06 * i})
	if s < shown.size():
		shown[s] = float(game.counts[s])
	if reason == SlapServer.Burn.WRONG:
		flash[s] = -0.8
		seat_text(s, "-%d" % n, UiTheme.ACCENT, 34.0)
	elif reason == SlapServer.Burn.CUT:
		seat_text(s, "CUT!", UiTheme.ACCENT, 44.0)
		shake(14.0)

func knocked(s: int, reason: int) -> void:
	stamps[s] = reason
	flash[s] = -1.2

func seat_text(s: int, text: String, col: Color, size := 26.0) -> void:
	var p := seat_pos(s) + Vector2(0, -64)
	var dy := (seat_pos(s) - CENTER).y
	if dy > RY * 0.8:
		# The home seat: beside its stack, clear of the callout over the pile.
		p = seat_pos(s) + Vector2(190, -6)
	elif dy < -RY * 0.8:
		# The far seat: beside its stack too (above it, the text and the
		# incoming hand ran off the top of the screen).
		p = seat_pos(s) + Vector2(-200, 4)
	# Stack over a fresh one at the same seat ("WRONG!" then "-1").
	for x: Dictionary in texts:
		if int(x.get("seat", -1)) == s and float(x.t) < 0.6:
			p.y = minf(p.y, (x.pos as Vector2).y - 40.0)
	texts.append({"pos": p, "text": text, "color": col, "t": 0.0, "life": 1.3, "size": size, "seat": s})

func shake(amount: float) -> void:
	if not Settings.screen_shake:
		return
	_shake = maxf(_shake, amount * Settings.shake_strength)

func _burst(at: Vector2, col: Color, count: int, speed: float) -> void:
	rings.append({"pos": at, "t": 0.0, "color": col})
	for i in range(count):
		var a := _rng.randf() * TAU
		var v := Vector2(cos(a), sin(a)) * _rng.randf_range(speed * 0.35, speed)
		sparks.append({"pos": at, "vel": v, "t": 0.0, "life": _rng.randf_range(0.25, 0.55), "color": col.lightened(_rng.randf_range(0.0, 0.5))})

# --- Frame ---------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	_step_deal(delta)
	for e: Dictionary in pile:
		var k := 1.0 - exp(-delta * 16.0)
		e.pos = (e.pos as Vector2).lerp(e.tpos, k)
		e.rot = lerp_angle(float(e.rot), float(e.trot), k)
		e.scale = lerpf(float(e.scale), 1.0, 1.0 - exp(-delta * 10.0))
	var keep: Array = []
	for f: Dictionary in flying:
		if float(f.delay) > 0.0:
			f.delay = float(f.delay) - delta
			keep.append(f)
			continue
		# The frame drawn after this one shows the face (its flip is half way).
		if f.land != null and int(f.card) >= 0 and not f.has("seen") and float(f.t) / float(f.dur) >= 0.5:
			f["seen"] = true
			face_shown.emit()
		f.t = float(f.t) + delta
		if float(f.t) >= float(f.dur):
			if f.land != null:
				(f.land as Dictionary).erase("hidden")
				(f.land as Dictionary).scale = 1.14
				if int(f.card) >= 0:
					rings.append({"pos": f.to, "t": 0.0, "color": Color(1, 1, 1, 0.6), "small": true})
			continue
		keep.append(f)
	flying = keep
	var q: Array = []
	for c: Array in _count_queue:
		c[2] = float(c[2]) - delta
		if float(c[2]) <= 0.0:
			if int(c[0]) < shown.size():
				shown[int(c[0])] = float(c[1])
		else:
			q.append(c)
	_count_queue = q
	_step_hands(delta)
	var tk: Array = []
	for x: Dictionary in texts:
		x.t = float(x.t) + delta
		if float(x.t) < float(x.life):
			tk.append(x)
	texts = tk
	var rk: Array = []
	for r: Dictionary in rings:
		r.t = float(r.t) + delta
		if float(r.t) < 0.45:
			rk.append(r)
	rings = rk
	var sk: Array = []
	for s: Dictionary in sparks:
		s.t = float(s.t) + delta
		s.vel = (s.vel as Vector2) * exp(-delta * 4.0)
		s.pos = (s.pos as Vector2) + (s.vel as Vector2) * delta
		if float(s.t) < float(s.life):
			sk.append(s)
	sparks = sk
	for s: int in flash.keys():
		var v := float(flash[s])
		v = move_toward(v, 0.0, delta)
		if v == 0.0:
			flash.erase(s)
		else:
			flash[s] = v
	_shake = move_toward(_shake * exp(-delta * 7.0), 0.0, delta * 2.0)
	if not _proof_fx.is_empty():
		_proof_fx.t = float(_proof_fx.t) + delta
		if float(_proof_fx.t) >= float(_proof_fx.dur):
			_proof_fx = {}
	cam.offset = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * _shake
	queue_redraw()

func _step_deal(delta: float) -> void:
	if _deal_left <= 0.0 or game.seats.is_empty():
		return
	_deal_left -= delta
	_deal_next -= delta
	var per := (SlapServer.DEAL - 0.5) / 40.0
	while _deal_next <= 0.0:
		_deal_next += per
		var s: int = _deal_seat % game.seats.size()
		_deal_seat += 1
		flying.append({"from": CENTER, "to": seat_pos(s), "t": 0.0, "dur": 0.22, "card": -1, "rot0": _rng.randf_range(-1, 1),
			"rot1": seat_angle(s) - PI * 0.5, "s0": 0.8, "s1": STACK.x / CARD.x, "face0": 0.0, "face1": 0.0, "land": null, "delay": 0.0})
		if s < shown.size():
			shown[s] = minf(float(game.counts[s]), float(shown[s]) + float(game.counts[s]) * game.seats.size() / 40.0)
		if _deal_seat % 5 == 0:
			Audio.flat("slap_deal", -14.0, 0.1)
	if _deal_left <= 0.0:
		for i in range(shown.size()):
			shown[i] = float(game.counts[i])

func _step_hands(delta: float) -> void:
	var keep: Array = []
	for h: Dictionary in hands:
		h.t = float(h.t) + delta
		if not bool(h.landed) and float(h.t) >= HAND_TRAVEL:
			h.landed = true
			var mine := bool(h.local)
			shake(9.0 if mine else 5.0)
			_burst(h.to, h.color, 10 if mine else 6, 260.0)
			Audio.flat(["slap_hit", "slap_hit2", "slap_hit3"][_rng.randi() % 3], 0.0 if mine else -5.0, 0.06)
		if float(h.t) < float(h.hold) + 0.18:
			keep.append(h)
	hands = keep

# --- Drawing ---------------------------------------------------------------------------------

func _draw() -> void:
	_draw_felt()
	var n: int = game.seats.size()
	for s in range(n):
		_draw_seat(s)
	var plates_at := n
	for e: Dictionary in pile:
		if not e.has("hidden"):
			_card(int(e.card), e.pos, float(e.rot), float(e.scale), 1.0 if int(e.card) >= 0 else 0.0, _pile_shade(e))
	for f: Dictionary in flying:
		if float(f.delay) > 0.0 and f.get("count_to", -1) != -1:
			_card(int(f.card), f.from, float(f.rot0), float(f.s0), float(f.face0), 1.0)
			continue
		if float(f.delay) > 0.0:
			continue
		var p := clampf(float(f.t) / float(f.dur), 0.0, 1.0)
		var e := 1.0 - pow(1.0 - p, 3.0)
		var pos := (f.from as Vector2).lerp(f.to, e)
		var sc := lerpf(float(f.s0), float(f.s1), e)
		if f.land != null and int(f.card) >= 0:
			sc *= 1.0 + 0.35 * sin(p * PI)  # a big flip: up toward the camera and down
			pos.y -= 26.0 * sin(p * PI)
		var face := lerpf(float(f.face0), float(f.face1), p)
		_card(int(f.card), pos, lerp_angle(float(f.rot0), float(f.rot1), e), sc, face, 1.0)

	_draw_proof_fx()
	if game.playing() and SlapRules.has_challenge(int(game.rules)) and int(game.challenge_left) > 0:
		_draw_challenge_badge()
	for h: Dictionary in hands:
		_draw_hand(h)
	for r: Dictionary in rings:
		var k := float(r.t) / 0.45
		var col: Color = r.color
		var rad := (40.0 + 150.0 * k) * (0.55 if r.has("small") else 1.0)
		draw_arc(r.pos, rad, 0.0, TAU, 48, Color(col, (1.0 - k) * 0.8), 6.0 * (1.0 - k) + 1.0, true)
	for s: Dictionary in sparks:
		var k := float(s.t) / float(s.life)
		draw_circle(s.pos, 4.0 * (1.0 - k) + 1.0, Color(s.color, 1.0 - k))
	for s in range(plates_at):
		_draw_plate(s)
	for x: Dictionary in texts:
		var k := float(x.t) / float(x.life)
		var p: Vector2 = (x.pos as Vector2) + Vector2(0, -40.0 * k)
		var a := 1.0 if k < 0.6 else 1.0 - (k - 0.6) / 0.4
		var sz := int(float(x.size) * (1.0 + 0.4 * maxf(0.0, 1.0 - k * 6.0)))
		# On a solid dark plate, so it reads over felt, cards and hands.
		var w := _font.get_string_size(str(x.text), HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x + 26.0
		draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.92 * a), Color(x.color, 0.55 * a), 8, 2, 0), Rect2(p + Vector2(-w * 0.5, -sz * 0.86), Vector2(w, sz * 1.14)))
		draw_string_outline(_font, p + Vector2(-200, 0), str(x.text), HORIZONTAL_ALIGNMENT_CENTER, 400, sz, 6, Color(0, 0, 0, a))
		draw_string(_font, p + Vector2(-200, 0), str(x.text), HORIZONTAL_ALIGNMENT_CENTER, 400, sz, Color(x.color, a))

func _pile_shade(e: Dictionary) -> float:
	# Older cards sink into the felt a little; the fanned three stay bright.
	var idx := pile.find(e)
	return 1.0 if idx >= pile.size() - 3 else 0.82

func _draw_felt() -> void:
	draw_rect(Rect2(-400, -300, 2080, 1320), Color("#0b0d14"))
	# Subtle drop shadow and layered wooden table rim.
	var shadow := PackedVector2Array()
	var outer_wood := PackedVector2Array()
	var mid_wood := PackedVector2Array()
	var wood_hi := PackedVector2Array()
	var brass_inlay := PackedVector2Array()
	var rail := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(64):
		var a := i * TAU / 64.0
		var c := cos(a)
		var s := sin(a)
		shadow.append(CENTER + Vector2(c * 576.0, s * 354.0 + 10.0))
		outer_wood.append(CENTER + Vector2(c * 568.0, s * 346.0))
		mid_wood.append(CENTER + Vector2(c * 559.0, s * 337.0))
		wood_hi.append(CENTER + Vector2(c * 552.0, s * 331.0))
		brass_inlay.append(CENTER + Vector2(c * 546.0, s * 325.0))
		rail.append(CENTER + Vector2(c * 543.0, s * 322.0))
		inner.append(CENTER + Vector2(c * 515.0, s * 298.0))
	draw_colored_polygon(shadow, Color(0.0, 0.0, 0.0, 0.45))
	draw_colored_polygon(outer_wood, Color("#2a1308"))
	draw_colored_polygon(mid_wood, Color("#4a2413"))
	draw_polyline(wood_hi + PackedVector2Array([wood_hi[0]]), Color(0.55, 0.31, 0.17, 0.55), 3.0, true)
	draw_colored_polygon(rail, Color("#0f4a3e"))
	draw_polyline(brass_inlay + PackedVector2Array([brass_inlay[0]]), Color(0.88, 0.72, 0.36, 0.42), 2.0, true)
	draw_colored_polygon(inner, Color("#136052"))
	draw_polyline(inner + PackedVector2Array([inner[0]]), Color(1, 0.85, 0.5, 0.18), 2.0, true)
	draw_texture_rect(lamp, Rect2(CENTER - Vector2(480, 330), Vector2(960, 660)), false)
	if SlapServer.sudden(int(game.phase)):
		# Sudden death: the felt's edge throbs red.
		var beat := 0.5 + 0.5 * sin(_t * 6.0)
		for i in range(4):
			draw_polyline(inner + PackedVector2Array([inner[0]]), Color(1, 0.2, 0.25, (0.10 + 0.08 * beat) * (1.0 - i * 0.22)), 14.0 + i * 16.0, true)
	# The slap zone: a brass/gold double ring with cardinal ticks where the pile lands.
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	var live_boost := 0.08 * pulse if game.playing() else 0.0
	draw_arc(CENTER, 156.0, 0.0, TAU, 64, Color(0.95, 0.78, 0.35, 0.09 + live_boost * 0.5), 6.0, true)
	draw_arc(CENTER, 150.0, 0.0, TAU, 64, Color(0.95, 0.78, 0.38, 0.30 + live_boost), 3.5, true)
	draw_arc(CENTER, 142.0, 0.0, TAU, 64, Color(1.0, 0.89, 0.54, 0.18 + live_boost * 0.6), 1.5, true)
	for k in range(4):
		var ang := k * PI * 0.5
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(CENTER + dir * 141.0, CENTER + dir * 155.0, Color(0.96, 0.82, 0.44, 0.34 + live_boost), 2.0, true)
	if game.seats.is_empty() or pile.is_empty():
		draw_string(_font, CENTER + Vector2(-200, 16), "SLAP ZONE", HORIZONTAL_ALIGNMENT_CENTER, 400, 34, Color(1, 0.9, 0.6, 0.14))

## Post-slap visual highlight: pulsing gold frames and a linking bracket over the
## triggering pair/sandwich/run cards so everyone immediately sees why the slap won.
func _draw_proof_fx() -> void:
	if _proof_fx.is_empty():
		return
	var t := float(_proof_fx.t)
	var dur := float(_proof_fx.dur)
	var k := clampf(t / dur, 0.0, 1.0)
	var a := 1.0 if k < 0.55 else 1.0 - (k - 0.55) / 0.45
	var pulse := 0.5 + 0.5 * sin(t * 28.0)
	var gold := Color(1.0, 0.85, 0.32, a)
	var accent: Color = _proof_fx.color
	var pts: Array = _proof_fx.positions
	var rots: Array = _proof_fx.rots
	var rule := int(_proof_fx.rule)
	for i in range(pts.size()):
		# For SANDWICH (3 cards), emphasize the outer matching pair (0 and 2).
		var outer := rule != SlapRules.SANDWICH or i != 1
		var p: Vector2 = pts[i]
		var rot := float(rots[i])
		var pad := (7.0 + 3.0 * pulse) if outer else 3.0
		var col := gold if outer else Color(accent, 0.45 * a)
		draw_set_transform(p, rot, Vector2.ONE)
		var r := Rect2(-CARD * 0.5 - Vector2(pad, pad), CARD + Vector2(pad * 2.0, pad * 2.0))
		draw_rect(r, Color(gold.r, gold.g, gold.b, (0.14 + 0.08 * pulse) * a if outer else 0.04 * a), true)
		draw_rect(r, col, false, 4.0 if outer else 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if pts.size() >= 2:
		var left_p: Vector2 = pts[0]
		var right_p: Vector2 = pts[pts.size() - 1]
		var top_y := minf(left_p.y, right_p.y) - CARD.y * 0.5 - 16.0
		var arch_y := top_y - (22.0 if rule == SlapRules.SANDWICH else 14.0)
		var bracket := PackedVector2Array([
			Vector2(left_p.x, top_y + 10.0),
			Vector2(left_p.x, arch_y),
			Vector2(right_p.x, arch_y),
			Vector2(right_p.x, top_y + 10.0),
		])
		draw_polyline(bracket, Color(1.0, 0.88, 0.40, 0.95 * a), 4.5, true)
		draw_circle(Vector2(left_p.x, top_y + 10.0), 5.0, gold)
		draw_circle(Vector2(right_p.x, top_y + 10.0), 5.0, gold)

func _draw_challenge_badge() -> void:
	var left_n := int(game.challenge_left)
	var label := "%d CHANCE%s LEFT" % [left_n, "" if left_n == 1 else "S"]
	var w := _bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 24.0
	var r := Rect2(CENTER + Vector2(-w * 0.5, 108), Vector2(w, 26))
	draw_style_box(UiTheme.box(Color(0.05, 0.04, 0.02, 0.9), UiTheme.ACCENT_2, 8, 2, 0), r)
	draw_string(_bold, r.position + Vector2(0, 18), label, HORIZONTAL_ALIGNMENT_CENTER, w, 15, UiTheme.ACCENT_2)

func _draw_seat(s: int) -> void:
	var p := seat_pos(s)
	var id: int = game.id_at(s)
	var col: Color = game.color_of(id)
	var gone: bool = s < game.out.size() and bool(game.out[s])
	var cnt := float(shown[s]) if s < shown.size() else 0.0
	var rot := seat_angle(s) - PI * 0.5
	var fl := float(flash.get(s, 0.0))
	# The turn glow.
	if game.playing() and int(game.turn) == s and not gone:
		var pulse := 0.5 + 0.5 * sin(_t * 9.0)
		draw_circle(p, 64.0 + 4.0 * pulse, Color(col, 0.16 + 0.1 * pulse))
		draw_arc(p, 64.0 + 4.0 * pulse, 0.0, TAU, 48, Color(col, 0.75), 3.0, true)
	if fl != 0.0:
		var fc := col if fl > 0.0 else UiTheme.ACCENT
		draw_circle(p, 70.0, Color(fc, absf(fl) * 0.35))
	# The stack: one back per few cards, offset up.
	var layers := clampi(int(ceil(cnt / 4.0)), 0 if cnt <= 0.0 else 1, 14)
	for i in range(layers):
		var off := Vector2(0, -2.6 * i)
		_card(-1, p + off, rot, STACK.x / CARD.x, 0.0, 0.55 if gone else 1.0)
	if cnt <= 0.0 and not gone:
		draw_style_box(_outline_box(col), Rect2(p - STACK * 0.5, STACK))

## A seat's plate, count, key, NEXT tag and stamp: drawn over the hands, so a
## slap never hides who is who or how many cards they hold.
func _draw_plate(s: int) -> void:
	var p := seat_pos(s)
	var id: int = game.id_at(s)
	var col: Color = game.color_of(id)
	var gone: bool = s < game.out.size() and bool(game.out[s])
	var cnt := float(shown[s]) if s < shown.size() else 0.0
	if game.playing() and int(game.turn) == s and not gone and int(game.flip) - int(game.deal_flip) < 12:
		# Early in a game, say what the glow means: beside the home seat's
		# ring (the take line sits above it), under the others' plates (their
		# +N pops come above the stack).
		var home := (p - CENTER).y > RY * 0.8
		var keyed: bool = game.local_by_id(id) != null  # a couch seat: its key cap is under the plate
		var at := p + (Vector2(-122, 5) if home else Vector2(-40, 134 if keyed else 104))
		var nr := Rect2(at + Vector2(10, -14), Vector2(60, 19))
		draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.92), Color(col, 0.8), 5, 1, 0), nr)
		draw_string(_bold, at, "NEXT", HORIZONTAL_ALIGNMENT_CENTER, 80, 13, col.lightened(0.3))
	# Name plate under the stack, count big.
	var name: String = game.name_of(id)
	if game.is_local(id) and not game.is_split():
		name = "YOU"  # one player at this screen: no need to read a generated name
	var w := 150.0
	var plate := Rect2(p + Vector2(-w * 0.5, 48), Vector2(w, 34))
	draw_style_box(_plate, plate)
	draw_rect(Rect2(plate.position + Vector2(0, 4), Vector2(5, plate.size.y - 8)), col)
	draw_string(_bold, plate.position + Vector2(12, 23), name, HORIZONTAL_ALIGNMENT_LEFT, w - 58, 17,
		UiTheme.MUTED if gone else UiTheme.TEXT)
	var ctext := str(int(round(cnt)))
	if gone:
		ctext = _ord(int(game.places[s]))
	draw_string(_font, plate.position + Vector2(w - 62, 25), ctext, HORIZONTAL_ALIGNMENT_RIGHT, 54, 22 if not gone else 18,
		UiTheme.MUTED if gone else (UiTheme.ACCENT if cnt <= 3.0 and game.playing() else col.lightened(0.3)))
	# This machine's players: their slap key.
	var lv: Variant = game.local_by_id(id)
	if lv != null and not gone:
		var key: String = game.key_label(lv)
		var kw := 18.0 + 11.0 * key.length()
		var kr := Rect2(p + Vector2(-kw * 0.5, 88), Vector2(kw, 26))
		draw_style_box(UiTheme.box(Color(col, 0.85), Color.WHITE, 6, 2, 0), kr)
		draw_string(_bold, kr.position + Vector2(0, 19), key, HORIZONTAL_ALIGNMENT_CENTER, kw, 15, Color("#101018"))
	if cnt <= 0.0 and not gone and game.playing():
		draw_string(_font, p + Vector2(-100, 8), "LAST CHANCE", HORIZONTAL_ALIGNMENT_CENTER, 200, 18, UiTheme.ACCENT_2)
	if stamps.has(s):
		draw_set_transform(p, -0.22, Vector2.ONE)
		var label: String = {SlapServer.Out.CUT: "CUT", SlapServer.Out.LEFT: "LEFT", SlapServer.Out.BEATEN: "BEATEN"}.get(int(stamps[s]), "OUT")
		var r := Rect2(Vector2(-58, -24), Vector2(116, 46))
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.35), UiTheme.ACCENT, 6, 4, 0), r)
		draw_string(_font, Vector2(-58, 13 if label.length() <= 4 else 10), label, HORIZONTAL_ALIGNMENT_CENTER, 116, 32 if label.length() <= 4 else 24, UiTheme.ACCENT)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _outline_box(col: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = Color(0, 0, 0, 0.0)
	b.border_color = Color(col, 0.6)
	b.set_border_width_all(2)
	b.set_corner_radius_all(6)
	return b

func _draw_hand(h: Dictionary) -> void:
	var t := float(h.t)
	var p := clampf(t / HAND_TRAVEL, 0.0, 1.0)
	var pos := (h.from as Vector2).lerp(h.to, p * p)
	var sc := HAND_SCALE * (1.25 - 0.25 * p)
	var hold := float(h.hold)
	if t > hold:
		var k := clampf((t - hold) / 0.18, 0.0, 1.0)
		pos = (h.to as Vector2).lerp(h.from, k * k)
	elif bool(h.landed):
		var since := t - HAND_TRAVEL
		var squash := maxf(0.0, 1.0 - since * 10.0)
		sc *= 1.0 - 0.08 * squash
	var res := int(h.result)
	var col: Color = h.color
	if res == SlapServer.Res.LATE:
		col = col.darkened(0.45)
	var size := hand_tex.get_size() * sc
	draw_set_transform(pos + Vector2(10, 14), float(h.rot), Vector2.ONE)
	draw_texture_rect(hand_tex, Rect2(-size * 0.5, size), false, Color(0, 0, 0, 0.3))
	draw_set_transform(pos, float(h.rot), Vector2.ONE)
	draw_texture_rect(hand_tex, Rect2(-size * 0.5, size), false, col)
	if res == SlapServer.Res.WRONG and bool(h.landed):
		draw_line(Vector2(-34, -34), Vector2(34, 34), UiTheme.ACCENT, 12.0, true)
		draw_line(Vector2(34, -34), Vector2(-34, 34), UiTheme.ACCENT, 12.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## One card: `face` 0 shows the back, 1 the face; in between it is edge-on.
func _card(card: int, pos: Vector2, rot: float, sc: float, face: float, shade: float) -> void:
	var show_face := card >= 0 and face >= 0.5
	var squeeze := absf(cos(clampf(face, 0.0, 1.0) * PI)) if card >= 0 else 1.0
	var size := CARD * sc
	draw_set_transform(pos + Vector2(4, 7) * sc, rot, Vector2(maxf(0.06, squeeze), 1.0))
	draw_style_box(_shadow, Rect2(-size * 0.5, size))
	draw_set_transform(pos, rot, Vector2(maxf(0.06, squeeze), 1.0))
	var tex: Texture2D = faces[posmod(card, 52)] if show_face else back
	draw_texture_rect(tex, Rect2(-size * 0.5, size), false, Color(shade, shade, shade))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

static func _ord(n: int) -> String:
	if n <= 0:
		return "—"
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n % 10 if n % 100 < 11 or n % 100 > 13 else 0, "th")]
