class_name FrontDeck
extends FrontScreen
## Every card of my deck, one picture for each kind with how many there are, and the one
## pointed at large beside them. For a look at any time between battles, or, with `picking`,
## to choose the card that goes home: pick it, then say yes.

signal closed
signal picked(deck_index: int)

const SIDE := 372.0

var cards: Array = []        # ids, in the order of the host's deck
var picking := false
var _groups: Array = []      # [[id, count]] in the order shown
var _chosen := -1            # card id asked about
var _rise := {}

func open(p_cards: Array, p_picking := false) -> void:
	picking = p_picking
	_chosen = -1
	_t = 0.0
	visible = true
	set_cards(p_cards)
	_focus = "card0"
	FrontSound.play("page")

## The deck changed, or is told again.
func set_cards(p_cards: Array) -> void:
	if p_cards == cards and not _groups.is_empty():
		return
	cards = p_cards.duplicate()
	FrontFaces.need(self, cards)
	var count := {}
	for id: int in cards:
		count[id] = int(count.get(id, 0)) + 1
	var ids := count.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return _order(a) < _order(b))
	_groups = ids.map(func(id: int) -> Array: return [id, count[id]])
	if not count.has(_chosen):
		_chosen = -1

## Units by row, then magic, then weather; my strongest first.
static func _order(id: int) -> int:
	var d := FrontCards.get_card(id)
	return int(d.kind) * 100000 + int(d.row) * 10000 * int(int(d.kind) == 0) - int(d.power) * 200 + id

func close() -> void:
	visible = false
	closed.emit()

func _process(delta: float) -> void:
	if not visible or game == null and cards.is_empty():
		return
	delta *= FrontConfig.speed
	_tick(delta)
	for i in range(_groups.size()):
		_rise[i] = lerpf(float(_rise.get(i, 0.0)), 1.0 if _focus == "card%d" % i else 0.0, 1.0 - exp(-delta * 16.0))

func _pressed(id: String) -> void:
	if id == "close":
		FrontSound.play("back")
		close()
	elif id == "yes":
		var at := cards.find(_chosen)
		_chosen = -1
		if at >= 0:
			FrontSound.play("confirm")
			picked.emit(at)
	elif id == "no":
		FrontSound.play("back")
		_focus = "card%d" % maxi(0, _index(_chosen))
		_chosen = -1
	elif id.begins_with("card"):
		if picking and cards.size() > FrontWar.MIN_DECK:
			_chosen = int(_groups[id.trim_prefix("card").to_int()][0])
			_focus = "yes"
			FrontSound.play("pick")
		else:
			FrontSound.play("tick")

func _index(id: int) -> int:
	for i in range(_groups.size()):
		if int(_groups[i][0]) == id:
			return i
	return -1

func _key(event: InputEvent) -> bool:
	if is_key(event, KEY_D) or is_key(event, KEY_BACKSPACE) or is_pad(event, JOY_BUTTON_B) or is_pad(event, JOY_BUTTON_Y):
		back()
		return true
	return false

## One step back: from the question to the cards, from the cards to the page before.
func back() -> void:
	_pressed("no" if _chosen >= 0 else "close")

## The largest cards with which all kinds fit without scrolling: [columns, card size, gap].
func _fit(room: Vector2) -> Array:
	var best := [1, Vector2.ZERO]
	for cols in range(3, 15):
		var rows := ceili(float(_groups.size()) / cols)
		var w := minf((room.x - (cols - 1) * 16.0) / cols, ((room.y - (rows - 1) * 22.0) / rows) * FrontArt.CARD_W / FrontArt.CARD_H)
		w = minf(w, 172.0)
		if w > (best[1] as Vector2).x + 0.5:
			best = [cols, Vector2(w, w * FrontArt.CARD_H / FrontArt.CARD_W)]
	return best

func _draw() -> void:
	_spots.clear()
	if _groups.is_empty():
		return
	var u := clampf(_t / 0.25, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color("#120c0c"))
	var leather := FrontArt.tex_wood()
	if leather != null:
		draw_texture_rect(leather, Rect2(Vector2.ZERO, size), true, Color(0.26, 0.21, 0.20))
	_glow(Rect2(-200, -260, size.x - SIDE + 300, size.y + 420), Color(0.55, 0.30, 0.12, 0.40))
	var title := "Which card goes home?" if picking else "Your deck"
	var left := size.x - SIDE
	_text(Vector2(32, 50), title, left - 200, FrontArt.fit_size(FrontArt.title_font(), title, left - 220, 36), FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 8)
	var tail := "%d cards" % cards.size()
	if picking:
		tail += ". One of them leaves for good." if cards.size() > FrontWar.MIN_DECK else ". A deck needs %d, so nobody can leave." % FrontWar.MIN_DECK
	else:
		var ups := cards.filter(func(id: int) -> bool: return id >= FrontCards.UP).size()
		if ups > 0:
			tail += ", %d of them upgraded" % ups
	_line(Vector2(33, 76), tail, left - 60, 16, FrontArt.PAPER_WARM)
	FrontPlate.rule(self, Vector2(36, 92), Vector2(left - 40, 92), 0.8)
	var area := Rect2(34, 116, left - 62.0, size.y - 116.0 - 44.0)
	var fit := _fit(area.size)
	var cols: int = fit[0]
	var cs: Vector2 = fit[1]
	var rows := ceili(float(_groups.size()) / cols)
	var gap := Vector2(minf(30.0, (area.size.x - cols * cs.x) / maxf(1.0, cols - 1)), minf(30.0, (area.size.y - rows * cs.y) / maxf(1.0, rows - 1)))
	var o := area.position + Vector2(0, maxf(0.0, (area.size.y - rows * cs.y - (rows - 1) * gap.y) * 0.25))
	var look := _index(_chosen) if _chosen >= 0 else (_focus.trim_prefix("card").to_int() if _focus.begins_with("card") else 0)
	look = clampi(look, 0, _groups.size() - 1)
	# The one pointed at goes last, over its neighbours.
	var order: Array = range(_groups.size())
	order.erase(look)
	order.append(look)
	for i: int in order:
		var r := Rect2(o + Vector2(i % cols, floorf(float(i) / cols)) * (cs + gap), cs)
		if _chosen < 0:
			_spots["card%d" % i] = r
		_draw_kind(i, r, i == look, u)
	_draw_side(int(_groups[look][0]), int(_groups[look][1]), Rect2(left, 0, SIDE, size.y))

func _draw_kind(i: int, r: Rect2, on: bool, u: float) -> void:
	var id := int(_groups[i][0])
	var n := int(_groups[i][1])
	var enter := 1.0 - pow(1.0 - clampf((_t - 0.012 * i) / 0.25, 0.0, 1.0), 3.0)
	var k := float(_rise.get(i, 0.0))
	r = r.grow(5.0 * k)
	r.position.y += 18.0 * (1.0 - enter) - 3.0 * k
	var tone := Color(1, 1, 1, enter)
	if _chosen >= 0 and not on:
		tone = Color(0.35, 0.33, 0.32, enter)
	elif not on:
		tone = Color(0.86, 0.85, 0.84, enter)
	var tex: Texture2D = FrontFaces.cards.get(id)
	# As many edges behind it as there are copies.
	for c in range(mini(n, 4) - 1, 0, -1):
		var b := Rect2(r.position + Vector2(3.4, -3.4) * c, r.size)
		if tex != null:
			draw_texture_rect(tex, b, false, Color(0.42, 0.38, 0.36, enter))
	if on:
		_glow(r.grow(46.0), Color(FrontArt.GOLD_BRIGHT, 0.30))
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 1.0))
	if tex != null:
		draw_texture_rect(tex, r, false, tone)
	else:
		FrontPlate.plate(self, r, FrontPlate.DARK, FrontPlate.Rim.IRON)
		_line(Vector2(r.position.x + 5, r.get_center().y), str(FrontCards.get_card(id).name), r.size.x - 10, 14, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	if n > 1:
		var c := Vector2(r.get_center().x, r.end.y + 1.0)
		FrontPlate.medal(self, c, 12.5, Color("#2a1a10"), tone)
		_text(c + Vector2(-16, 5.5), "x%d" % n, 32, 14, Color(FrontArt.GOLD_BRIGHT, u), HORIZONTAL_ALIGNMENT_CENTER, 2)
	if id >= FrontCards.UP:
		FrontArt.badge(self, "up", Vector2(r.end.x - 5, r.end.y - r.size.y * 0.46), 11.0, Color("#3fae5e"), Color("#b6ffc6"))

func _draw_side(id: int, n: int, r: Rect2) -> void:
	_shade(Rect2(r.position.x - 40, 0, 40, r.size.y), Color(0.02, 0.01, 0.01, 0.0), Color(0.02, 0.01, 0.01, 0.62), true)
	draw_rect(r, Color(0.02, 0.01, 0.01, 0.62))
	var d := FrontCards.get_card(id)
	var h := minf(396.0, r.size.y - 320.0)
	var w := h * FrontArt.CARD_W / FrontArt.CARD_H
	var c := Rect2(r.get_center().x - w * 0.5, 28, w, h)
	_glow(c.grow(90.0), Color(FrontCards.faction_color(int(d.faction)), 0.45))
	var tex: Texture2D = FrontFaces.cards.get(id)
	if tex != null:
		draw_texture_rect(tex, c, false)
	var x := r.position.x + 26.0
	var room := r.size.x - 52.0
	var y := c.end.y + 26.0
	var tail := "%d in your deck" % n if n > 1 else "One in your deck"
	if id >= FrontCards.UP:
		tail += ", upgraded"
	_line(Vector2(x, y), tail, room, 16, Color("#a9f5bb") if id >= FrontCards.UP else FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER)
	y += 14.0
	var foot := r.end.y - (150.0 if _chosen >= 0 else 84.0)
	for kw: String in d.keywords:
		var lines := FrontArt.wrap(FrontArt.body_font(), str(FrontCards.KEYWORD_HELP.get(kw, "")), room - 62.0, 14)
		var box := Rect2(x, y, room, 34.0 + lines.size() * 18.0)
		if box.end.y > foot:
			break
		var tint := FrontArt.keyword_color(kw).lightened(0.45)
		_glass(box, FrontCards.faction_color(int(d.faction)).lightened(0.1))
		FrontArt.badge(self, FrontArt.keyword_icon(kw), box.position + Vector2(25, box.size.y * 0.5), 14.0, tint.darkened(0.15), tint.lightened(0.3))
		_line(box.position + Vector2(48, 21), kw.capitalize(), room - 60, 16, tint)
		_body(box.position + Vector2(48, 39), str(FrontCards.KEYWORD_HELP.get(kw, "")), room - 62.0, 14, FrontArt.PAPER_WARM)
		y = box.end.y + 8.0
	if _chosen >= 0:
		var who_s := str(d.name)
		_line(Vector2(x, r.end.y - 128.0), "Send one %s home?" % who_s if n > 1 else "Send %s home?" % who_s, room, 18, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
		_press_spot("yes", Rect2(x, r.end.y - 112.0, room, 46), "Yes, farewell", "", Color("#a03320"), true, 19)
		_press_spot("no", Rect2(x, r.end.y - 58.0, room, 38), "No, stay", "", Color("#4a3a30"), false, 16)
	else:
		_press_spot("close", Rect2(x, r.end.y - 66.0, room, 46), "Not now" if picking else "Close", "", Color("#6b3f16"), true, 18)
