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
	var h := minf(size.y - LEAVE - (276.0 if not badges.is_empty() else 246.0), 300.0)
	var w := h * FrontArt.CARD_W / FrontArt.CARD_H
	var pitch := minf(w + 52.0, (size.x - 80.0 - w) / maxf(1.0, cards.size() - 1))
	return Rect2(size.x * 0.5 + (i - (cards.size() - 1) * 0.5) * pitch - w * 0.5, 158.0 if not badges.is_empty() else 128.0, w, h)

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

func _exit_tree() -> void:
	FrontPlate.clear()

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
	var half := f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 42).x * 0.5 + 28.0
	FrontPlate.rule(self, Vector2(c + half, 57), Vector2(c + half + 220, 57), u)
	FrontPlate.rule(self, Vector2(c - half, 57), Vector2(c - half - 220, 57), u)
	if cards.is_empty() and title != "":
		# Mine is taken; the others still look at theirs.
		FrontArt.badge(self, "cards", Vector2(c, 140), 26.0, Color(FrontArt.GOLD, u), Color(FrontArt.GOLD_BRIGHT, u))
		for i in range(3):
			var lit := 0.25 + 0.75 * maxf(0.0, sin(_t * 3.4 - i * 0.9))
			draw_circle(Vector2(c + (i - 1) * 20.0, 188), 4.0, Color(FrontArt.GOLD_BRIGHT, lit * u), true, -1.0, true)
	for i in range(cards.size()):
		_draw_choice(i)

func _draw_choice(i: int) -> void:
	var d := FrontCards.get_card(cards[i])
	var on := i == idx
	var enter := 1.0 - pow(1.0 - clampf((_t - 0.07 * i) / 0.35, 0.0, 1.0), 3.0)
	var base := card_rect(i)
	var r := base.grow(6.0 * _rise[i])
	r.position.y += 40.0 * (1.0 - enter) - 2.0 * _rise[i]
	var col := FrontCards.faction_color(int(d.faction))
	if on:
		draw_texture_rect(FrontArt.fx("glow"), r.grow(80.0), false, Color(FrontArt.GOLD_BRIGHT, 0.34 * enter))
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, enter))
	var tex: Texture2D = FrontFaces.cards.get(cards[i])
	if tex != null:
		draw_texture_rect(tex, r, false, Color(1, 1, 1, enter) if on else Color(0.72, 0.72, 0.72, enter))
	var f := FrontArt.title_font()
	if i < badges.size() and badges[i] != "":
		# What kind of gain it is, on a ribbon of its own.
		var up := cards[i] >= FrontCards.UP
		var tint := Color("#8dffa8") if up else (FrontArt.SPECIAL_BRIGHT if FrontCards.is_special(cards[i]) else FrontArt.GOLD_BRIGHT)
		var bw := f.get_string_size(badges[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 52.0
		var chip := Rect2(base.get_center().x - bw * 0.5, base.position.y - 42.0, bw, 27)
		FrontPlate.plate(self, chip, Color(FrontPlate.DARK, enter), FrontPlate.Rim.GOLD if on else FrontPlate.Rim.IRON, Color(FrontPlate.BRONZE, enter))
		FrontArt.badge(self, "up" if up else ("spell" if FrontCards.is_special(cards[i]) else "cards"), chip.position + Vector2(14, 14), 16.0, Color(tint.darkened(0.2), enter), Color(tint, enter))
		FrontArt.text(self, f, chip.position + Vector2(36, 19), badges[i], HORIZONTAL_ALIGNMENT_LEFT, bw, 15, Color(tint, enter), 3)
	# What its words mean, under each card.
	var w := minf(base.size.x + 40.0, 230.0)
	var x := base.get_center().x - w * 0.5
	var y := base.end.y + 20.0
	var notes: Array = []
	for kw: String in d.keywords:
		notes.append([kw.capitalize(), str(FrontCards.KEYWORD_HELP.get(kw, "")), FrontArt.keyword_color(kw).lightened(0.45), kw])
	for n: Array in notes:
		var lines := FrontArt.wrap(FrontArt.body_font(), n[1], w - 24.0, 13)
		var box := Rect2(x, y, w, 41.0 + lines.size() * 16.0)
		FrontPlate.plate(self, box, Color(FrontPlate.DARK, 0.96 * enter), FrontPlate.Rim.GOLD if on else FrontPlate.Rim.IRON, Color(col.lightened(0.1), enter))
		var tint := n[2] as Color
		FrontArt.badge(self, FrontArt.keyword_icon(n[3]), box.position + Vector2(20, 19), 11.5, Color(tint.darkened(0.15), enter), Color(tint.lightened(0.3), enter))
		FrontArt.text(self, f, box.position + Vector2(38, 23), n[0], HORIZONTAL_ALIGNMENT_LEFT, w - 44, 15, Color(tint, enter), 3)
		for k in range(lines.size()):
			draw_string(FrontArt.body_font(), box.position + Vector2(12, 46 + k * 16), lines[k], HORIZONTAL_ALIGNMENT_LEFT, w - 16, 13, Color(FrontArt.PAPER_WARM, enter))
		y = box.end.y + 6.0
