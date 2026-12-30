class_name FrontChoice
extends Control
## Pick one of a few cards, large, by mouse, keys or pad: the draft between rounds, and
## the rewards of a campaign or duels. Covers the table but leaves the hand below in sight.
## With `skip_text` the cards may be left: click it, or press down and then confirm.

signal chosen(idx: int)
signal skipped
signal look(what: String)    # "deck" or "map": a look before choosing (FrontCamp shows it)

const LEAVE := 176.0     # free at the bottom, for the hand

var cards: Array[int] = []
var badges: Array[String] = []   # a word above each card, or empty
var title := ""
var sub := ""
var skip_text := ""              # on the button that leaves the cards; empty: one must be taken
var can_look := false            # FrontCamp has a deck and a map to show
var war := {}                    # {lives, max_lives, gold, left: seconds, or -1}, shown on top in a campaign
var aside := false               # out of sight while it does
var idx := 0
var _on_skip := false
var _hot := ""                   # the look button under the pointer
var _t := 0.0
var _rise: Array[float] = []

func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP

func open(p_cards: Array, p_title: String, p_sub: String, p_badges: Array = []) -> void:
	if aside and Array(cards) == p_cards:
		return
	cards.assign(p_cards)
	badges.assign(p_badges)
	title = p_title
	sub = p_sub
	idx = 0
	_on_skip = false
	_t = 0.0
	_rise.clear()
	for _c in cards:
		_rise.append(0.0)
	visible = not aside
	FrontSound.play("shuffle")

func close() -> void:
	cards.clear()
	skip_text = ""
	visible = false

## Steps out of the way for a look at the deck or the map, and back.
func put_aside(on: bool) -> void:
	if aside == on or on and not is_open():
		return
	aside = on
	visible = not on and not cards.is_empty()

## The same screen without cards, while others still choose.
func wait(text: String) -> void:
	cards.clear()
	title = text
	sub = ""

func is_open() -> bool:
	return visible and not cards.is_empty()

func step(dir: int) -> void:
	if is_open():
		if not _on_skip:
			idx = posmod(idx + dir, cards.size())
		_on_skip = false
		FrontSound.play("tick")

func confirm(i := -1) -> void:
	if not is_open() or i >= cards.size():
		return
	if i < 0 and _on_skip:
		skip()
		return
	if i >= 0:
		idx = i
	FrontSound.play("confirm")
	chosen.emit(idx)

func skip() -> void:
	if is_open() and skip_text != "":
		FrontSound.play("coin" if "gold" in skip_text else "back")
		skipped.emit()

func skip_rect() -> Rect2:
	var w := FrontArt.title_font().get_string_size(skip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 60.0
	return Rect2(size.x * 0.5 - w * 0.5, size.y - 72.0, w, 44)

func look_rect(what: String) -> Rect2:
	return Rect2(size.x - 20.0 - (96.0 if what == "deck" else 202.0), 17, 96, 34)

## Keys the table does not know about: down to the button and up again, a look at the deck.
func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if skip_text != "" and not _on_skip and event.is_action_pressed("ui_down"):
		_on_skip = true
		FrontSound.play("tick")
	elif _on_skip and event.is_action_pressed("ui_up"):
		_on_skip = false
		FrontSound.play("tick")
	elif skip_text != "" and FrontScreen.is_key(event, KEY_BACKSPACE):
		skip()
	elif can_look and (FrontScreen.is_key(event, KEY_D) or FrontScreen.is_pad(event, JOY_BUTTON_Y)):
		look.emit("deck")
	elif can_look and (FrontScreen.is_key(event, KEY_TAB) or FrontScreen.is_pad(event, JOY_BUTTON_BACK)):
		look.emit("map")
	else:
		return
	get_viewport().set_input_as_handled()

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
			if (i != idx or _on_skip) and card_rect(i).has_point(event.position):
				idx = i
				_on_skip = false
				FrontSound.play("hover", 0.0, 0.06)
		if skip_text != "" and not _on_skip and skip_rect().has_point(event.position):
			_on_skip = true
			FrontSound.play("hover", 0.0, 0.06)
		_hot = ""
		for what: String in ["deck", "map"]:
			if can_look and look_rect(what).has_point(event.position):
				_hot = what
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if skip_text != "" and skip_rect().has_point(event.position):
			skip()
			return
		for what: String in ["deck", "map"]:
			if can_look and look_rect(what).has_point(event.position):
				look.emit(what)
				return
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
		_rise[i] = lerpf(_rise[i], 1.0 if i == idx and not _on_skip else 0.0, 1.0 - exp(-delta * 14.0))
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
	if not war.is_empty():
		for i in range(int(war.max_lives)):
			FrontPlate.heart(self, Vector2(35.5 + i * 27.6, 34), 11.5, i < int(war.lives))
		var x := 24.0 + int(war.max_lives) * 27.6 + 22.0
		FrontArt.icon(self, "coin", Vector2(x, 34), 11.0, FrontArt.GOLD_BRIGHT)
		FrontArt.text(self, f, Vector2(x + 18, 42), str(int(war.gold)), HORIZONTAL_ALIGNMENT_LEFT, 80, 22, Color(FrontArt.PAPER, u), 4)
		if float(war.left) >= 0.0:
			FrontArt.icon(self, "hourglass", Vector2(size.x - 278, 34), 13.0, FrontArt.PAPER_WARM)
			FrontArt.text(self, f, Vector2(size.x - 260, 43), "%d" % ceili(war.left), HORIZONTAL_ALIGNMENT_LEFT, 44, 26, FrontArt.GOLD_BRIGHT if war.left > 6.0 else FrontScreen.BAD, 4)
	if is_open():
		if skip_text != "":
			_draw_button(skip_rect(), skip_text, _on_skip, 17, u)
		if can_look:
			_draw_button(look_rect("deck"), "Deck", _hot == "deck", 15, u, "D")
			_draw_button(look_rect("map"), "Map", _hot == "map", 15, u, "Tab")

func _draw_button(r: Rect2, label: String, on: bool, px: int, u: float, k := "") -> void:
	if on:
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 0.85 * u))
	FrontPlate.plate(self, r, Color(Color("#6b4022") if on else Color("#33221b"), u), FrontPlate.Rim.GOLD if on else FrontPlate.Rim.IRON, Color(FrontPlate.BRONZE.darkened(0.15), u))
	FrontArt.text(self, FrontArt.title_font(), r.position + Vector2(0, r.size.y * 0.5 + px * 0.35), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - k.length() * 9.0, px, Color(FrontArt.GOLD_BRIGHT if on else FrontArt.PAPER, u), 3)
	if k != "":
		FrontArt.text(self, FrontArt.title_font(), r.position + Vector2(0, r.size.y * 0.5 + 5), k, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 10, 11, Color(FrontScreen.DIM, u), 2)

func _draw_choice(i: int) -> void:
	var d := FrontCards.get_card(cards[i])
	var on := i == idx and not _on_skip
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
	if i < badges.size() and badges[i].begins_with("Upgrade"):
		var old := FrontCards.get_card(FrontCards.base(cards[i]))
		var gain: Array[String] = []
		if int(old.get("power", 0)) != int(d.get("power", 0)):
			gain.append("Power %d, was %d." % [int(d.power), int(old.power)])
		if str(old.desc) != str(d.desc):
			gain.append("Before: %s" % str(old.desc) if str(old.desc) != "" else "It can do this now.")
		if not gain.is_empty():
			notes.append(["What improves", " ".join(gain), Color("#8dffa8"), "RALLY"])
	for kw: String in d.keywords:
		notes.append([kw.capitalize(), str(FrontCards.KEYWORD_HELP.get(kw, "")), FrontArt.keyword_color(kw).lightened(0.45), kw])
	for n: Array in notes:
		var lines := FrontArt.wrap(FrontArt.body_font(), n[1], w - 24.0, 13)
		var box := Rect2(x, y, w, 41.0 + lines.size() * 16.0)
		if not war.is_empty() and box.end.y > size.y - 118.0:
			break  # the others' choices stand there
		FrontPlate.plate(self, box, Color(FrontPlate.DARK, 0.96 * enter), FrontPlate.Rim.GOLD if on else FrontPlate.Rim.IRON, Color(col.lightened(0.1), enter))
		var tint := n[2] as Color
		FrontArt.badge(self, FrontArt.keyword_icon(n[3]), box.position + Vector2(20, 19), 11.5, Color(tint.darkened(0.15), enter), Color(tint.lightened(0.3), enter))
		FrontArt.text(self, f, box.position + Vector2(38, 23), n[0], HORIZONTAL_ALIGNMENT_LEFT, w - 44, 15, Color(tint, enter), 3)
		for k in range(lines.size()):
			draw_string(FrontArt.body_font(), box.position + Vector2(12, 46 + k * 16), lines[k], HORIZONTAL_ALIGNMENT_LEFT, w - 16, 13, Color(FrontArt.PAPER_WARM, enter))
		y = box.end.y + 6.0
