class_name FrontChoice
extends Control
## Pick one of a few cards, large, by mouse, keys or pad: the draft between rounds, and
## Conquest's rewards. Covers the table but leaves the hand below in sight.

signal chosen(idx: int)

const LEAVE := 176.0     # free at the bottom, for the hand

var cards: Array[int] = []
var badges: Array[String] = []   # a word above each card, or empty
var title := ""
var sub := ""
var idx := 0
var _t := 0.0
var _rise: Array[float] = []

func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP

func open(p_cards: Array, p_title: String, p_sub: String, p_badges: Array = []) -> void:
	cards.assign(p_cards)
	badges.assign(p_badges)
	title = p_title
	sub = p_sub
	idx = 0
	_t = 0.0
	_rise.clear()
	for _c in cards:
		_rise.append(0.0)
	visible = true
	FrontSound.play("shuffle")

func close() -> void:
	cards.clear()
	visible = false

## The same screen without cards, while others still choose.
func wait(text: String) -> void:
	cards.clear()
	title = text
	sub = ""

func is_open() -> bool:
	return visible and not cards.is_empty()

func step(dir: int) -> void:
	if is_open():
		idx = posmod(idx + dir, cards.size())
		FrontSound.play("tick")

func confirm(i := -1) -> void:
	if not is_open() or i >= cards.size():
		return
	if i >= 0:
		idx = i
	FrontSound.play("confirm")
	chosen.emit(idx)

func card_rect(i: int) -> Rect2:
	var h := minf(size.y - LEAVE - (266.0 if not badges.is_empty() else 246.0), 300.0)
	var w := h * FrontArt.CARD_W / FrontArt.CARD_H
	var pitch := minf(w + 52.0, (size.x - 80.0 - w) / maxf(1.0, cards.size() - 1))
	return Rect2(size.x * 0.5 + (i - (cards.size() - 1) * 0.5) * pitch - w * 0.5, 148.0 if not badges.is_empty() else 128.0, w, h)

func _gui_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventMouseMotion:
		for i in range(cards.size()):
			if i != idx and card_rect(i).has_point(event.position):
				idx = i
				FrontSound.play("hover", 0.0, 0.06)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in range(cards.size()):
			if card_rect(i).has_point(event.position):
				confirm(i)
				return

func _process(delta: float) -> void:
	if not visible:
		return
	delta *= FrontConfig.speed
	_t += delta
	for i in range(_rise.size()):
		_rise[i] = lerpf(_rise[i], 1.0 if i == idx else 0.0, 1.0 - exp(-delta * 14.0))
	queue_redraw()

func _draw() -> void:
	var u := clampf(_t / 0.3, 0.0, 1.0)
	draw_rect(Rect2(0, 0, size.x, size.y - LEAVE), Color(0.02, 0.012, 0.015, 0.80 * u))
	for i in range(6):
		draw_rect(Rect2(0, size.y - LEAVE + i * 7, size.x, 7), Color(0.02, 0.012, 0.015, 0.80 * u * (1.0 - (i + 1) / 7.0)))
	var c := size.x * 0.5
	var f := FrontArt.title_font()
	draw_texture_rect(FrontArt.fx("glow"), Rect2(c - 360, -60, 720, 260), false, Color(FrontArt.GOLD.darkened(0.3), 0.35 * u))
	FrontArt.text(self, f, Vector2(c - 600, 70), title, HORIZONTAL_ALIGNMENT_CENTER, 1200, 42, Color(FrontArt.GOLD_BRIGHT, u), 9)
	FrontArt.text(self, f, Vector2(c - 600, 98), sub, HORIZONTAL_ALIGNMENT_CENTER, 1200, 17, Color(FrontArt.PAPER, u), 4)
	for i in range(cards.size()):
		_draw_choice(i)

func _draw_choice(i: int) -> void:
	var d := FrontCards.get_card(cards[i])
	var on := i == idx
	var enter := 1.0 - pow(1.0 - clampf((_t - 0.07 * i) / 0.35, 0.0, 1.0), 3.0)
	var base := card_rect(i)
	var r := base.grow(6.0 * _rise[i])
	r.position.y += 40.0 * (1.0 - enter) - 6.0 * _rise[i]
	var col := FrontCards.faction_color(int(d.faction))
	if on:
		draw_texture_rect(FrontArt.fx("glow"), r.grow(80.0), false, Color(FrontArt.GOLD_BRIGHT, 0.34 * enter))
	var tex: Texture2D = FrontFaces.cards.get(cards[i])
	if tex != null:
		draw_texture_rect(tex, r, false, Color(1, 1, 1, enter) if on else Color(0.72, 0.72, 0.72, enter))
	var f := FrontArt.title_font()
	if i < badges.size() and badges[i] != "":
		FrontArt.text(self, f, Vector2(base.position.x - 30, base.position.y - 18), badges[i], HORIZONTAL_ALIGNMENT_CENTER, base.size.x + 60, 14, Color(FrontArt.GOLD_BRIGHT, enter), 4)
	# What its words mean, under each card.
	var w := minf(base.size.x + 40.0, 230.0)
	var x := base.get_center().x - w * 0.5
	var y := base.end.y + 20.0
	var notes: Array = []
	for kw: String in d.keywords:
		notes.append([kw.capitalize(), str(FrontCards.KEYWORD_HELP.get(kw, "")), FrontArt.keyword_color(kw).lightened(0.45)])
	for n: Array in notes:
		var lines := FrontArt.wrap(FrontArt.body_font(), n[1], w - 20.0, 13)
		var box := Rect2(x, y, w, 27.0 + lines.size() * 16.0)
		FrontArt.draw_round_rect(self, box, Color(0.045, 0.035, 0.040, 0.88 * enter), 8, Color(FrontArt.GOLD if on else col.darkened(0.2), enter), 1.6)
		FrontArt.text(self, f, box.position + Vector2(10, 19), n[0], HORIZONTAL_ALIGNMENT_LEFT, w - 20, 15, Color(n[2] as Color, enter), 0)
		for k in range(lines.size()):
			draw_string(FrontArt.body_font(), box.position + Vector2(10, 36 + k * 16), lines[k], HORIZONTAL_ALIGNMENT_LEFT, w - 16, 13, Color(FrontArt.PAPER_WARM, enter))
		y = box.end.y + 6.0
