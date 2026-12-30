class_name FrontWarHud
extends Control
## What the campaign adds to the table: the heroes on the right, the foe's power and how
## close it is to breaking on top, the Warcry, gifts, pings, and the end of a battle, of an
## act and of the war. For one hero alone it speaks to "you".

const FACES := [FrontCards.C_ROCKET_TROOPER, FrontCards.C_RECON_DRONE, FrontCards.C_SQUAD_CAPTAIN, FrontCards.C_JUGGERNAUT]
## What a hero is remembered for after a battle: [deed, title, how it reads].
const TITLES := [
	["broke", "Powerbreaker", "broke %d enemy powers"], ["damage", "The Blade", "dealt %d damage"], ["helped", "Truest Friend", "helped the others %d times"],
	["power", "Standard Bearer", "gave the army %d Power"], ["kills", "Reaper", "destroyed %d units"],
]

var game: Node
var view: FrontView
var over := Control.new()
var cry_rect := Rect2()
var _t := 0.0
var _bar := 0.0
var _charge := 0.0
var _hurt := 0.0
var _oath_pop := 0.0
var _had_feather := false
var _oath_was := -2         # 1 kept so far, 0 open, -1 lost
var _peek := -1             # the friend whose cards are shown
var _peek_key := -1         # asked for by key instead of mouse
var _peek_t := 0.0
var _fan: Array[FrontQuad] = []
var _pop := {}              # hero seat -> glow left
var _act_told := false      # the fanfare of a won act has sounded

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.draw.connect(_draw_over)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	over.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func band() -> Dictionary:
	return game.state.get("war", {})

func heroes() -> int:
	return int(band().get("heroes", 1))

func plate(seat: int) -> Rect2:
	var top := 56.0
	var h := minf(50.0, (view._pass_rect.position.y - top - 4.0) / maxf(1.0, heroes()) - 4.0)
	return Rect2(size.x - FrontView.RIGHT + 12.0, top + seat * (h + 4.0), FrontView.RIGHT - 24.0, h)

func plate_at(mp: Vector2) -> int:
	for i in range(heroes()):
		if plate(i).grow(2.0).has_point(mp):
			return i
	return -1

func banner() -> Rect2:
	return Rect2(474.0, 4.0, size.x - 474.0 - 196.0, 45.0)

## True if every power of the foe is a word to leave out: a skirmish has none.
func no_power() -> bool:
	return int(band().get("power", -1)) < 0

## What the Warlord's power will do to this unit, shown only in the turn before it goes off.
func threat(uid: int) -> int:
	var b := band()
	if b.is_empty() or int(b.power_in) > 1 or bool(b.enemy_turn) or game.phase != FrontServer.Phase.PLAY:
		return 0
	return int((b.threat as Dictionary).get(uid, 0))

## How the oath stands: 1 met (it still takes the victory), 0 open, -1 lost.
func _oath_state() -> int:
	var b := band()
	if bool(b.oath_lost):
		return -1
	var o := int(b.oath)
	return int(o in [FrontWarband.Oath.BREAK, FrontWarband.Oath.HELP, FrontWarband.Oath.CRUSH] and int(b.oath_have) >= FrontWarband.oath_goal(o, heroes()))

func _step_oath(delta: float) -> void:
	_oath_pop = maxf(0.0, _oath_pop - delta * 0.5)
	if band().is_empty() or int(band().get("oath", -1)) < 0:
		_oath_was = -2
		return
	var now := _oath_state()
	if now != _oath_was:
		_oath_pop = 1.0
		if now == 1 and _oath_was == 0:
			FrontSound.play("surge", -4.0)
		_oath_was = now

func _draw_oath() -> void:
	var b := band()
	var o := int(b.oath)
	if o < 0:
		return
	var st := _oath_state()
	var r := Rect2(10, size.y - 166.0, 148, 82)
	var col: Color = FrontHud.WIN if st > 0 else (Color("#8f836f") if st < 0 else FrontArt.GOLD)
	if _oath_pop > 0.0:
		draw_texture_rect(FrontArt.fx("glow"), r.grow(36.0), false, Color(col, 0.6 * _oath_pop))
	view.hud._glass(r, col.darkened(0.25), 11, self)
	FrontArt.badge(self, FrontWarband.OATHS[o].icon, r.position + Vector2(16, 16), 13.0, col, col.lightened(0.35), col.darkened(0.82))
	var nm := FrontWarband.oath_name(o, heroes())
	_text(r.position + Vector2(33, 21), nm, r.size.x - 38, FrontArt.fit_size(FrontArt.title_font(), nm, r.size.x - 42, 14), col.lightened(0.3), HORIZONTAL_ALIGNMENT_LEFT, 2)
	var y := r.position.y + 41.0
	for l in FrontArt.wrap(FrontArt.body_font(), FrontWarband.oath_text(o, heroes()), r.size.x - 20, 12):
		draw_string(FrontArt.body_font(), Vector2(r.position.x + 10, y), l, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16, 12, FrontArt.PAPER_WARM)
		y += 15.0
	var goal := FrontWarband.oath_goal(o, heroes())
	var line := "Out of reach" if st < 0 else ("Now win the battle" if st > 0 else ("%d / %d" % [mini(int(b.oath_have), goal), goal] if o in [FrontWarband.Oath.BREAK, FrontWarband.Oath.HELP, FrontWarband.Oath.CRUSH] else ""))
	_text(Vector2(r.position.x + 10, r.end.y - 8), line, r.size.x - 20, 12, col.lightened(0.2), HORIZONTAL_ALIGNMENT_LEFT, 2)
	if st == 0 and line != "":
		view.hud._gauge(self, Rect2(r.position.x + 58, r.end.y - 16, r.size.x - 68, 9), float(b.oath_have) / maxf(1.0, goal), 0.0, 0.0, Color("#f0a92c"), false)

## Shows the next friend's cards, then nobody's.
func peek_next() -> void:
	_peek_key = _peek_key + 1 if _peek_key + 1 < heroes() else -1
	if _peek_key == int(game.my_seat):
		peek_next()
		return
	FrontSound.play("tick")

## What this friend is about to play, or {}.
func plan(i: int) -> Dictionary:
	var sd: Dictionary = game.seat_state(i)
	if i == int(game.my_seat) or game.phase != FrontServer.Phase.PLAY or sd.is_empty() or int(sd.turn) != i or bool(sd.passed):
		return {}
	var p: Dictionary = game.plans.get(i, {})
	return p if int(p.get("id", -1)) >= 0 else {}

func _step_peek(delta: float) -> void:
	var want := -1
	if game.phase == FrontServer.Phase.PLAY and heroes() > 1 and not view._dragging:
		want = plate_at(view._mouse)
		if want == int(game.my_seat) or want < 0:
			want = _peek_key
	else:
		_peek_key = -1
	if want >= game.hands.size():
		want = -1
	if want != _peek:
		_peek = want
		_peek_t = 0.0
	_peek_t += delta
	var cards: Array = game.hands[_peek] if _peek >= 0 and _peek_t > 0.12 else []
	while _fan.size() < cards.size():
		var q := FrontQuad.new(Vector2(FrontArt.CARD_W, FrontArt.CARD_H))
		over.add_child(q)
		_fan.append(q)
	var r := peek_rect(cards.size())
	for i in range(_fan.size()):
		var q := _fan[i]
		q.visible = i < cards.size()
		if not q.visible:
			continue
		q.set_card(int(cards[i]), false)
		q.scale = Vector2.ONE * 0.8
		var pitch := (r.size.x - 134.0) / maxf(1.0, cards.size() - 1)
		q.position = Vector2(r.position.x + 67.0 + i * pitch, r.position.y + 128.0 + 26.0 * (1.0 - clampf((_peek_t - 0.12 - i * 0.02) / 0.14, 0.0, 1.0)))
	over.queue_redraw()

func peek_rect(n: int) -> Rect2:
	var w := clampf(134.0 + (n - 1) * 119.0, 330.0, size.x - FrontView.RIGHT - 170.0)
	return Rect2(size.x - FrontView.RIGHT + 2.0 - w, 54.0, w, 218.0)

func _draw_peek() -> void:
	if _peek < 0 or _peek_t <= 0.12 or _peek >= game.hands.size():
		return
	var cards: Array = game.hands[_peek]
	var r := peek_rect(cards.size())
	var nm := str(game.seat_name(_peek))
	var col: Color = game.hero_color(_peek)
	view.hud._slice(over, "panel", r, 64, 10, 26, Color.WHITE)  # twice: nothing shines through
	view.hud._glass(r, col, 14, over)
	FrontPlate.crest(over, int(game.seat_state(_peek).get("faction", 0)), r.position + Vector2(25, 22), 14.0)
	_text(r.position + Vector2(47, 29), "%s's hand" % nm if not cards.is_empty() else "%s has no cards left" % nm, r.size.x - 62, 19, col.lightened(0.45), HORIZONTAL_ALIGNMENT_LEFT, 3, over)
	if game.can_give(_peek) and r.size.x > 520.0:
		_text(r.position + Vector2(16, 29), "Drag a card onto %s to hand it over" % nm, r.size.x - 32, 14, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_RIGHT, 3, over)

## A ring in each friend's colour around what they are aiming at.
func _draw_plans() -> void:
	for i in range(heroes()):
		var p := plan(i)
		if p.is_empty() or int(p.row) < 0:
			continue
		var uid := int(p.uid)
		if uid >= 0 and not view.units.has(uid):
			continue
		var at := view.unit_pos_or_row(uid, bool(p.own), int(p.row))
		var col: Color = game.hero_color(i).lightened(0.25)
		var r := 58.0 + 3.0 * sin(_t * 5.0 + i)
		for k in range(8):
			var a := _t * 0.7 + TAU / 8.0 * k
			draw_arc(at, r, a, a + 0.5, 8, Color(0, 0, 0, 0.6), 6.0, true)
			draw_arc(at, r, a, a + 0.5, 8, col, 3.2, true)
		var s := "%s: %s" % [game.seat_name(i), str(FrontCards.get_card(int(p.id)).name)]
		var w := FrontArt.title_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 18.0
		var tag := Rect2(at + Vector2(-w * 0.5, 44.0 + 20.0 * i), Vector2(w, 21))
		view.hud._glass(tag, col, 6, self)
		_text(tag.position + Vector2(9, 15), s, w, 13, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 2)

func glow(seat: int) -> void:
	_pop[seat] = 1.0

func shake_bar() -> void:
	_hurt = 1.0

func _process(delta: float) -> void:
	if game == null or game.paused or view == null:
		return
	delta *= FrontConfig.speed
	_t += delta
	_step_peek(delta)
	_step_oath(delta)
	if game.phase == FrontServer.Phase.PLAY:
		_had_feather = (band().get("relics", []) as Array).has(FrontWarband.Relic.FEATHER)
	var b := band()
	_bar = lerpf(_bar, float(b.get("got", 0)) / maxf(1.0, float(b.get("need", 1))), 1.0 - exp(-delta * 7.0))
	_charge = lerpf(_charge, float(b.get("charge", 0)) / maxf(1.0, float(b.get("cry_cost", 1))), 1.0 - exp(-delta * 7.0))
	_hurt = maxf(0.0, _hurt - delta * 2.0)
	for k: int in _pop.keys():
		_pop[k] = maxf(0.0, float(_pop[k]) - delta * 1.2)
	var fanfare: bool = _act_won() and not game.is_playing_back()
	if fanfare and not _act_told:
		FrontSound.play("act")
	_act_told = fanfare
	cry_rect = Rect2(view._pass_rect.position.x, view._pass_rect.end.y + 9.0, view._pass_rect.size.x, 62.0)
	queue_redraw()
	over.queue_redraw()

func _text(at: Vector2, s: String, w: float, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, outline := 3, ci: CanvasItem = self) -> void:
	FrontArt.text(ci, FrontArt.title_font(), at, s, align, w, px, col, outline)

func _draw() -> void:
	if game == null or band().is_empty() or not (game.phase in [FrontServer.Phase.PLAY, FrontServer.Phase.ROUND_END, FrontServer.Phase.DRAFT, FrontServer.Phase.RESULTS]):
		return
	_draw_banner()
	_draw_plans()
	# A unit under the mouse is shown large in the same place.
	if not view.units.has(view.hover_uid):
		for i in range(heroes()):
			_draw_plate(i)
	_draw_cry()
	_draw_oath()

func _draw_banner() -> void:
	var b := band()
	var r := banner()
	var p := int(b.power)
	var foe: Dictionary = game.seat_state(game.target_seat)
	var asleep := p < 0 or bool(foe.get("passed", false))
	var near: bool = not asleep and int(b.power_in) <= 1
	var red := Color("#ff6a4d")
	var edge := FrontArt.GOLD_DARK if asleep else (red if near else FrontArt.GOLD)
	if near:
		draw_texture_rect(FrontArt.fx("glow"), r.grow_individual(60, 26, 60, 26), false, Color(1.0, 0.25, 0.1, 0.16 + 0.10 * sin(_t * 5.0)))
	if not asleep and bool(b.rage):
		# Its last stand: embers along the frame.
		for i in range(14):
			var k := fposmod(_t * 0.45 + i * 0.377, 1.0)
			var at := Vector2(r.position.x + r.size.x * fposmod(i * 0.618, 1.0), r.end.y - k * 52.0)
			draw_circle(at + Vector2(sin(_t * 2.0 + i) * 5.0, 0), 2.4 * (1.0 - k), Color(1.0, 0.5, 0.2, 0.9 * (1.0 - k)), true, -1.0, true)
	view.hud._glass(r, edge.darkened(0.2), 10, self)
	var side := 118.0
	var x := r.position.x + 48.0
	var w := r.size.x - 48.0 - side
	if p < 0:
		var done := bool(foe.get("passed", false))
		var nm := str(game.seat_name(game.target_seat))
		FrontArt.badge(self, "flag" if done else "blades", r.position + Vector2(25, 22), 17.0, FrontArt.GOLD_DARK, Color("#a8977a") if done else FrontArt.PAPER_WARM, Color(0.07, 0.05, 0.04, 0.95))
		_text(Vector2(x, r.position.y + 19), nm, w, FrontArt.fit_size(FrontArt.title_font(), nm, w - 6.0, 16), FrontArt.PAPER)
		_text(Vector2(x, r.position.y + 37), "Has passed" if done else "A skirmish: cards against cards, no powers", w, 13, Color("#cbb896"))
	elif asleep:
		var out := "%s has passed: no more powers" % game.seat_name(game.target_seat)
		FrontArt.badge(self, "flag", r.position + Vector2(25, 22), 17.0, FrontArt.GOLD_DARK, Color("#a8977a"), Color(0.07, 0.05, 0.04, 0.95))
		_text(Vector2(x, r.position.y + 28), out, w, FrontArt.fit_size(FrontArt.title_font(), out, w - 6.0, 15), FrontArt.PAPER_WARM)
	else:
		var c := r.position + Vector2(25, 22)
		FrontArt.badge(self, FrontWarband.POWER_ICONS[p], c, 17.0, edge, edge.lightened(0.4), Color(0.10, 0.04, 0.03, 0.95))
		var when := "after this turn" if near else "in %d turns" % int(b.power_in)
		var f := FrontArt.title_font()
		var name_s: String = FrontWarband.POWER_NAMES[p]
		_text(Vector2(x, r.position.y + 18), name_s, w, 16, edge.lightened(0.35))
		var nx := f.get_string_size(name_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 9.0
		var line := "%s: %s" % [when, FrontWarband.power_text(p, heroes())]
		_text(Vector2(x + nx, r.position.y + 18), line, w - nx, FrontArt.fit_size(f, line, w - nx - 6.0, 13), FrontArt.PAPER)
		# How much more the heroes must hit to break it, and what the shown card adds.
		var bar := Rect2(x, r.position.y + 25, w - 128.0, 14)
		bar.position.x += sin(_t * 70.0) * 3.0 * _hurt
		var focus := view.focus_idx()
		var more := 0
		if focus >= 0:
			more = int(game.forecast(focus, game.shown_option(focus)).get("wear", 0))
		var need := maxf(1.0, float(b.need))
		view.hud._gauge(self, bar, _bar, (int(b.got) + more) / need if more > 0 else 0.0, _hurt)
		_text(Vector2(bar.end.x + 8, r.position.y + 37), "Breaks it!" if more > 0 and int(b.got) + more >= int(b.need) else "Break: %d / %d" % [int(b.got) + more, int(b.need)], 122, 13, FrontHud.WIN if more > 0 else FrontArt.PAPER_WARM)
	var sx := r.end.x - side
	draw_line(Vector2(sx, r.position.y + 8), Vector2(sx, r.end.y - 8), Color(1, 0.9, 0.7, 0.18), 1.0)
	FrontArt.icon(self, "cards", Vector2(sx + 18, r.position.y + 14), 7.5, FrontArt.PAPER_WARM)
	_text(Vector2(sx + 31, r.position.y + 19), "%d in hand" % int(foe.get("hand_count", 0)), 84, 13, FrontArt.PAPER)
	_text(Vector2(sx + 10, r.position.y + 37), "Passed" if bool(foe.get("passed", false)) else ("Last stand" if bool(b.rage) else "Plays %d a turn" % int(b.plays)), 104, 12, Color("#ff8a6a") if bool(b.rage) else Color("#cbb896"))

func _draw_plate(i: int) -> void:
	var sd: Dictionary = game.seat_state(i)
	if sd.is_empty():
		return
	var r := plate(i)
	var me: bool = i == int(game.my_seat)
	var col: Color = game.hero_color(i)
	var on := int(sd.turn) == i and not bool(sd.passed)
	var out := bool(sd.passed)
	var give: bool = view._dragging and not me and game.can_give(i)
	var hot: bool = give and r.grow(2.0).has_point(view._mouse)
	var pop := float(_pop.get(i, 0.0))
	if pop > 0.0 or hot:
		draw_texture_rect(FrontArt.fx("glow"), r.grow(28.0), false, Color(col.lightened(0.3), 0.7 if hot else 0.6 * pop))
	var edge := FrontArt.GOLD_BRIGHT if hot else (col.lightened(0.2) if give or on else col.darkened(0.45))
	if on:
		draw_texture_rect(FrontArt.fx("glow"), r.grow_individual(22, 16, 22, 16), false, Color(FrontArt.GOLD, (0.34 if me else 0.16) + 0.08 * sin(_t * 4.0)))
	view.hud._glass(r, FrontArt.GOLD_BRIGHT if on and me else edge, 9, self)
	# Their face in a frame of their colour, cut from the faction's best known card, and its crest.
	var pic := Rect2(r.position + Vector2(5, 5), Vector2(r.size.y - 10, r.size.y - 10))
	var art := FrontArt.tex_card(FACES[int(sd.faction)])
	var dim := 0.4 if out else 1.0
	if art != null:
		var ts := art.get_size()
		draw_texture_rect_region(art, pic.grow(-1.0), Rect2(ts.x * 0.15, ts.y * 0.05, ts.x * 0.7, ts.x * 0.7), Color(dim, dim, dim))
	view.hud._slice(self, "chip_rim", pic, 44, 8, 18, col.darkened(0.45) if out else col.lightened(0.15))
	FrontPlate.crest(self, int(sd.faction), pic.end - Vector2(3, 5), 9.0, 0.3 if out else 1.0)
	var x := pic.end.x + 11.0
	var w := r.end.x - x - 6.0
	var nm: String = "You" if me else str(game.seat_name(i))
	_text(Vector2(x, r.position.y + r.size.y * 0.42), nm, w - 34, FrontArt.fit_size(FrontArt.title_font(), nm, w - 38, 15), Color(col.lightened(0.45), 0.6 if out else 1.0))
	FrontArt.icon(self, "cards", Vector2(r.end.x - 28, r.position.y + r.size.y * 0.32), 6.0, Color("#cbb896"))
	_text(Vector2(r.end.x - 21, r.position.y + r.size.y * 0.42), str(int(sd.hand_count)), 18, 14, FrontArt.PAPER)
	var line := "Played"
	var lc: Color = FrontHud.WIN
	if give:
		line = "Give the card"
		lc = FrontArt.GOLD_BRIGHT
	elif out:
		line = "Passed"
		lc = Color("#a8977a")
	elif bool(band().enemy_turn):
		line = "Watching"
		lc = Color("#cbb896")
	elif on:
		line = "Choosing" + ".".repeat(1 + int(_t * 2.0) % 3) if not me else ("Your move" if game.can_act() else "Your move next")
		lc = FrontArt.GOLD_BRIGHT
		var p := plan(i)
		if not p.is_empty():
			line = str(FrontCards.get_card(int(p.id)).name) + "?"
			lc = col.lightened(0.55)
	_text(Vector2(x, r.end.y - 9), line, w - 12, FrontArt.fit_size(FrontArt.title_font(), line, w - 14, 12), lc)
	var mark := Vector2(r.end.x - 13, r.end.y - 13)
	if give:
		pass
	elif on:
		draw_texture_rect(FrontArt.fx("glow"), Rect2(mark - Vector2.ONE * 15, Vector2.ONE * 30), false, Color(1.0, 0.65, 0.2, 0.7 + 0.25 * sin(_t * 5.0)))
		view.hud._piece(self, "pip_now", mark, Vector2.ONE * 27.0)
	elif out:
		FrontArt.icon(self, "flag", mark, 6.0, Color("#a8977a"))

func _draw_cry() -> void:
	var sd: Dictionary = game.seat_state(game.my_seat)
	if sd.is_empty():
		return
	var b := band()
	var f := int(sd.faction)
	var ready: bool = int(b.charge) >= int(b.cry_cost)
	var on: bool = game.can_cry()
	var col := FrontCards.faction_color(f)
	var r := cry_rect
	var hot := on and r.has_point(view._mouse)
	if ready:
		draw_texture_rect(FrontArt.fx("glow"), r.grow(44.0), false, Color(col.lightened(0.3), 0.40 + 0.15 * sin(_t * 4.0)))
	# Leather that takes the faction's colour as it fills, and a button once it is full.
	view.hud._slice(self, "button", r, 72, 10, 28, col.lightened(0.24 if hot else 0.08) if ready else Color("#33241d").lerp(col.darkened(0.45), clampf(_charge, 0.0, 1.0)))
	view.hud._slice(self, "button_rim", r, 72, 10, 28, FrontArt.GOLD_BRIGHT if hot else (FrontArt.GOLD if ready else Color("#7d6345")))
	FrontArt.badge(self, FrontWarband.CRY_ICONS[f], r.position + Vector2(23, 23), 13.0, FrontArt.GOLD if ready else Color("#8a6a45"), FrontArt.PAPER if ready else Color("#cbb896"), col.darkened(0.6))
	_text(r.position + Vector2(40, 28), FrontWarband.CRY_NAMES[f], r.size.x - 44, FrontArt.fit_size(FrontArt.title_font(), FrontWarband.CRY_NAMES[f], r.size.x - 52, 17), FrontArt.PAPER if ready else Color("#d8c6a4"), HORIZONTAL_ALIGNMENT_LEFT, 4)
	if ready:
		_text(r.position + Vector2(0, 49), "Unleash it  [C]" if on else "Ready", r.size.x, 13, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		var n := int(b.cry_cost)
		for i in range(n):
			var c := r.position + Vector2(r.size.x * 0.5 + (i - (n - 1) * 0.5) * 18.0, 46)
			view.hud._piece(self, "pip", c, Vector2.ONE * 27.0)
			if i < int(b.charge):
				view.hud._piece(self, "pip_now", c, Vector2.ONE * 27.0)

## [text, colour] for the line on the front, as FrontHud._coach.
func coach() -> Array:
	var b := band()
	if b.is_empty() or game.phase != FrontServer.Phase.PLAY:
		return ["", FrontArt.PAPER]
	var me: Dictionary = game.seat_state(game.my_seat)
	var foe: Dictionary = game.seat_state(game.target_seat)
	if me.is_empty() or foe.is_empty():
		return ["", FrontArt.PAPER]
	var lead := int(me.power) - int(foe.power)
	if view._dragging and view._mouse.x > size.x - FrontView.RIGHT and game.can_give_any():
		return ["Drop the card on a hero to hand it over", FrontArt.GOLD_BRIGHT]
	if cry_rect.has_point(view._mouse):
		var text := FrontWarband.cry_text(int(me.faction), heroes())
		return [text if int(b.charge) >= int(b.cry_cost) else "%s  Fill it by helping each other: boost their units, or finish what they hit." % text if heroes() > 1 else text + ("  Fill it by destroying units." if no_power() else "  Fill it by destroying units and breaking powers."), FrontArt.PAPER]
	if bool(me.passed):
		return ["You passed. You can still call the Warcry or hand a card to a friend." if heroes() > 1 and game.can_give_any() else ("You passed. Your units keep fighting." if heroes() == 1 else "You passed. Your units keep fighting for the warband."), FrontArt.PAPER_WARM]
	if bool(b.enemy_turn):
		return ["%s answers" % game.seat_name(game.target_seat), Color("#cbb896")]
	if game.aiming and not game.aim_opts.is_empty():
		return ["%s: choose a target. Right-click to cancel." % str(FrontCards.get_card(int(game.hand[game.cursor])).name), FrontHud.LOSE]
	if not game.can_act():
		var who: Array = []
		for i in range(heroes()):
			var sd: Dictionary = game.seat_state(i)
			if int(sd.turn) == i and i != int(game.my_seat):
				who.append(game.seat_name(i))
		return ["" if who.is_empty() else "Waiting for %s. Right-click a unit to point at it." % " and ".join(who), Color("#cbb896")]
	if game.hand.is_empty():
		return ["Your hand is empty. Pass to end your round.", FrontArt.GOLD_BRIGHT]
	var hi := view._hover_hand
	if hi >= 0 and hi < game.hand.size():
		var d := FrontCards.get_card(int(game.hand[hi]))
		if bool(game.forecast(hi).get("cancelled", false)):
			return ["%s would be cancelled by a Rune Ward there." % str(d.name), FrontHud.LOSE]
		return [str(d.desc), FrontArt.PAPER]
	if bool(me.get("again", false)):
		return ["The drums roll on: play another card", FrontArt.GOLD_BRIGHT]
	if int(me.get("plays_left", -1)) == 1:
		return ["Your last card this round", FrontHud.LOSE]
	if bool(foe.passed):
		return [("%s has passed and you lead. If everyone passes, the round is won!" if heroes() > 1 else "%s has passed and you lead. Pass, and the round is won!") % game.seat_name(game.target_seat) if lead > 0 else ("%s has passed. Get past %d Power together." if heroes() > 1 else "%s has passed. Get past %d Power.") % [game.seat_name(game.target_seat), int(foe.power)], FrontHud.WIN if lead > 0 else FrontArt.GOLD_BRIGHT]
	if int(b.charge) >= int(b.cry_cost):
		return ["The Warcry is ready: any one of you can call it" if heroes() > 1 else "The Warcry is ready", FrontArt.GOLD_BRIGHT]
	var more := int(me.get("plays_left", -1))
	if more > 1 and more <= 3:
		return ["Your turn: %d more cards this round, or pass" % more, FrontArt.GOLD_BRIGHT]
	if more > 3 and int(game.state.get("round", 1)) == 1:
		return ["Your turn: play one card, or pass. You may play %d more this round." % more, FrontArt.GOLD_BRIGHT]
	return ["Your turn: play one card, or pass. Everyone plays at the same time." if heroes() > 1 else "Your turn: play one card, or pass", FrontArt.GOLD_BRIGHT]

func guide() -> Array:
	return [
		["crown", "One army, one board" if heroes() > 1 else "Hold the most Power", "All your units count together. Win two rounds." if heroes() > 1 else "when both have passed. Win two rounds."],
		["blades", "One card each turn", "Then the enemy answers with %d.%s" % [int(band().get("plays", 1)), " Hover a friend to see their hand." if heroes() > 1 else ""]],
		["flag", "Pass to save cards", "You get only 2 more for each new round."] if no_power()
			else ["skull", "Break its power", "Hit hard enough%s before it goes off." % (" together" if heroes() > 1 else "")],
	]

# --- The end of a round and of the battle ----------------------------------------------------

## The battle on screen ended an act, but not the war.
func _act_won() -> bool:
	return game.phase == FrontServer.Phase.RESULTS and game.battle_won() and not bool(game.war.get("over", false)) \
		and int(game.war_foe().get("kind", -1)) == FrontCampaign.Stop.BOSS

func _draw_over() -> void:
	if game != null and not band().is_empty():
		_draw_peek()
	if game == null or band().is_empty() or not (game.phase in [FrontServer.Phase.ROUND_END, FrontServer.Phase.RESULTS]) or game.is_playing_back():
		return
	var s := size
	var done: bool = game.phase == FrontServer.Phase.RESULTS
	var mine := int(game.seat_state(game.my_seat).get("power", 0))
	var theirs := int(game.seat_state(game.target_seat).get("power", 0))
	var good: bool = game.battle_won() if done else mine >= theirs
	var war: Dictionary = game.war
	var title := ""
	var foe: Dictionary = game.war_foe()
	var act: int = game.war_act()
	var act_won := _act_won()
	if act_won:
		title = "Act %d is won" % (act + 1)
	elif done:
		title = "The war is won" if bool(war.get("won", false)) else ("The war is lost" if bool(war.get("over", false)) else ("%s falls" % str(foe.get("name", "The enemy")) if good else "Driven back"))
	else:
		title = "Round tied: a crown for each" if mine == theirs else ("Round won" if good else "Round lost")
	var col: Color = FrontArt.GOLD_BRIGHT if good else FrontHud.BLOOD
	var u := clampf(view.hud._panel_t / 0.45, 0.0, 1.0)
	var k := 1.0 - pow(1.0 - u, 3.0)
	over.draw_rect(Rect2(Vector2.ZERO, s), Color(0.02, 0.012, 0.015, 0.88 * k))
	var c := s.x * 0.5
	if good:
		view.hud.rays(over, Vector2(c, 130), (760.0 if act_won else 600.0) * k, 0.5)
	FrontArt.icon(over, "crown" if good else "skull", Vector2(c, 72), 24.0, Color(col, u))
	# An act's end strikes the title in like a seal.
	var px := FrontArt.fit_size(FrontArt.title_font(), title, 960.0, 56)
	_text(Vector2(c - 500, 146), title, 1000, int(px * (1.0 + (0.5 * pow(1.0 - u, 2.0) if act_won else 0.0))), Color(col, u), HORIZONTAL_ALIGNMENT_CENTER, 12, over)
	var rounds: Array = []
	var theirs_r: Array = []
	for row: Dictionary in game.results:
		if int(row.seat) == int(game.target_seat):
			theirs_r = row.round_powers
		else:
			rounds = row.round_powers
	var scores: Array[String] = []
	for i in range(mini(rounds.size(), theirs_r.size())):
		scores.append("%d : %d" % [int(rounds[i]), int(theirs_r[i])])
	var ending: bool = done and bool(war.get("over", false))
	var tale := "   ".join(scores) if not scores.is_empty() else "%d : %d" % [mine, theirs]
	if ending:
		tale = _war_tale(war)
		_draw_chronicle(c, 188.0, u)
	elif act_won:
		_draw_chronicle(c, 188.0, u)
		tale = "%s has fallen.  Ahead lies %s." % [game.seat_name(game.target_seat), _the(FrontCampaign.ACTS[mini(act + 1, FrontCampaign.ACTS.size() - 1)].name)]
	if act_won or bool(war.get("won", false)) and done:
		_gold_leaf(u)
	_text(Vector2(c - 500, 176), tale, 1000, FrontArt.fit_size(FrontArt.title_font(), tale, 980.0, 19), Color(FrontArt.PAPER, u), HORIZONTAL_ALIGNMENT_CENTER, 4, over)
	# Everybody who fought, and what they did.
	var n := heroes()
	var w := 224.0
	var deeds: Array = (band().get("deeds", []) as Array).duplicate()
	var top := 200.0
	var story := ending or act_won
	if story:
		top = 262.0
	if ending:
		# The whole war, not just its last battle.
		for i in range(deeds.size()):
			for h: Dictionary in war.who:
				if int(h.id) == int(game.seat_ids[i]) and not (h.deeds as Dictionary).is_empty():
					deeds[i] = h.deeds
	var titles := _titles(deeds)
	for i in range(mini(n, deeds.size())):
		var sd: Dictionary = game.seat_state(i)
		var hc: Color = game.hero_color(i)
		var enter := 1.0 - pow(1.0 - clampf((view.hud._panel_t - 0.15 - 0.1 * i) / 0.4, 0.0, 1.0), 3.0)
		var r := Rect2(c + (i - (n - 1) * 0.5) * (w + 16.0) - w * 0.5, top + 40.0 * (1.0 - enter), w, 516.0 - top + 40.0 * float(ending) + 22.0 * float(act_won))
		over.draw_set_transform(Vector2.ZERO)
		view.hud._glass(r, Color(hc, enter), 14, over)
		var pic := Rect2(r.position + Vector2(8, 8), Vector2(w - 16, 90 if ending else (74 if act_won else 112)))
		var art := FrontArt.tex_card(FACES[int(sd.faction)])
		if art != null:
			var ts := art.get_size()
			var h := ts.x * pic.size.y / pic.size.x
			over.draw_texture_rect_region(art, pic, Rect2(0, (ts.y - h) * 0.25, ts.x, h), Color(1, 1, 1, enter))
		if enter > 0.6:
			FrontPlate.crest(over, int(sd.faction), pic.position + Vector2(16, 16), 15.0)
		var nm: String = "You" if i == int(game.my_seat) else str(game.seat_name(i))
		_text(Vector2(r.position.x, pic.end.y + 24), nm, w, FrontArt.fit_size(FrontArt.title_font(), nm, w - 20, 20), Color(hc.lightened(0.45), enter), HORIZONTAL_ALIGNMENT_CENTER, 4, over)
		_text(Vector2(r.position.x, pic.end.y + 45), titles[i], w, 15, Color(FrontArt.GOLD_BRIGHT, enter), HORIZONTAL_ALIGNMENT_CENTER, 3, over)
		var d: Dictionary = deeds[i]
		var y := pic.end.y + 73.0
		var rows := [["sword", "Damage", d.damage], ["up", "Power given", d.power], ["skull", "Destroyed", d.kills], ["hand", "Helped", d.helped], ["bomb", "Powers broken", d.broke]]
		if n == 1:
			rows.remove_at(3)  # alone there is nobody to help
		if no_power():
			rows.pop_back()
		if done and not ending and good:
			rows.append(["coin", "Gold", "+%d" % _pay(foe)])
		elif ending and i < (war.who as Array).size():
			rows.append(["coin", "Gold left", (war.who[i] as Dictionary).get("gold", 0)])
		for e: Array in rows:
			FrontArt.icon(over, e[0], Vector2(r.position.x + 24, y - 5), 7.0, Color(FrontArt.GOLD, enter))
			_text(Vector2(r.position.x + 40, y), e[1], w - 90, 14, Color(FrontArt.PAPER_WARM, enter), HORIZONTAL_ALIGNMENT_LEFT, 2, over)
			_text(Vector2(r.end.x - 60, y), str(e[2]), 44, 17, Color(FrontArt.PAPER, enter), HORIZONTAL_ALIGNMENT_RIGHT, 2, over)
			y += 25.0 if rows.size() < 6 and not act_won else 22.0
	var label := "Next round"
	if bool(game.state.get("match_over", false)):
		label = "See what comes"
	if done:
		label = "Back to camp" if ending else ("Claim your reward" if good else "Learn from it")
	var line := ""
	if done and not bool(war.get("over", false)):
		line = "%d of %d lives left" % [int(war.get("lives", 0)), int(war.get("max_lives", 0))] if not good else ""
		if not good and _had_feather and not (war.relics as Array).has(FrontWarband.Relic.FEATHER):
			line = "The Phoenix Feather burns up: no life lost"
		if good and bool(band().get("oath_kept", false)):
			line = "%s kept: %d gold, and the next battle begins with your Warcry ready" % [FrontWarband.oath_name(int(band().oath), heroes()), FrontWar.OATH_PAY]
	if not done and good and mine != theirs and game.battle_open():
		line = "%s will make a last stand" % game.seat_name(game.target_seat)
	if act_won and int(war.lives) < int(war.max_lives):
		line = "A lost life returns with the new act" + (".  " + line if line != "" else "")
	if line != "":
		_text(Vector2(c - 400, 560), line, 800, 16, Color(FrontHud.LOSE if not good or not done else FrontArt.GOLD_BRIGHT, u), HORIZONTAL_ALIGNMENT_CENTER, 4, over)
	var sub := ("" if game.solo_table() else _waiting()) if game.ready_sent else ("Space" if bool(game.state.get("no_timer", false)) else "Space, or in %.0f" % maxf(0.0, game.phase_left))
	view._confirm_rect = Rect2(c - 130, 574, 260, 60)
	view.hud._button(view._confirm_rect, label, sub, Color("#a8761d"), not game.ready_sent, 0.2, over)

## What this foe paid each hero (FrontWar.report).
func _pay(foe: Dictionary) -> int:
	return int(FrontWar.PAY[clampi(int(foe.get("kind", 0)), 0, 2)])

## "Waiting for Ada and Finn": people who have not said they are ready.
func _waiting() -> String:
	var who: Array = (game.war.get("who", []) as Array).filter(func(h: Dictionary) -> bool: return not bool(h.bot) and not bool(h.ready) and int(h.id) != Net.local_id)
	return "Waiting for %s" % " and ".join(who.map(func(h: Dictionary) -> String: return str(h.name))) if not who.is_empty() else "One moment"

static func _the(place: String) -> String:
	return place if not place.begins_with("The ") else "the " + place.substr(4)

## The whole war in a line.
func _war_tale(war: Dictionary) -> String:
	var lords := FrontCampaign.ACTS.size() if bool(war.won) else int(war.act)
	var parts: Array[String] = [FrontWar.GRADES[int(war.grade)], "%d of %d battles won" % [int(war.at), int(war.battles)],
		"%d Warlord%s beaten" % [lords, "" if lords == 1 else "s"]]
	if int(war.oaths) > 0:
		parts.append("%d oath%s kept" % [int(war.oaths), "" if int(war.oaths) == 1 else "s"])
	var tale := ",  ".join(parts) + "."
	if not bool(war.won):
		tale += "  Beaten at last by %s." % FrontRun.full_name(game.war_foe())
	return tale

## The way behind the heroes once an act or the war is over: the three acts, each with its
## Warlord, the stops of the last one, and at the very end the relics they carried.
func _draw_chronicle(c: float, top: float, u: float) -> void:
	var war: Dictionary = game.war
	var on := not bool(war.over)
	var won: bool = bool(war.won) or on
	var last: int = game.war_act()
	var acts := FrontCampaign.ACTS.size()
	var w := 330.0
	for a in range(acts):
		var show := clampf(view.hud._panel_t / 0.25 - 0.8 - a * 1.2, 0.0, 1.0)
		var beaten := a < last or won and a == last
		var fell := a == last and not won
		var box := Rect2(c + (a - (acts - 1) * 0.5) * (w + 14.0) - w * 0.5, top, w, 62)
		view.hud._glass(box, Color(FrontArt.GOLD_BRIGHT if beaten else (FrontHud.LOSE if fell else FrontArt.GOLD_DARK), u), 9, over)
		var lord: Dictionary = FrontRun.RIVALS[FrontCampaign.boss_of(int(war.seed), a)]
		# Whoever ended the war stands in for the Warlord nobody reached.
		var who: Dictionary = game.war_foe() if fell and not game.war_foe().is_empty() else lord
		var art := FrontArt.tex_card(int(who.face))
		var pic := Rect2(box.position + Vector2(5, 5), Vector2(74, 52))
		if art != null:
			var ts := art.get_size()
			var tone := 0.6 if beaten or fell else 0.22
			var h := ts.x * pic.size.y / pic.size.x
			over.draw_texture_rect_region(art, pic, Rect2(0, (ts.y - h) * 0.25, ts.x, h), Color(tone, tone, tone, u))
		if (beaten or fell) and show > 0.0:
			FrontArt.icon(over, "crown" if beaten else "skull", pic.get_center(), 14.0 * (1.0 + 1.6 * pow(1.0 - show, 2.0)), Color(FrontArt.GOLD_BRIGHT if beaten else FrontHud.LOSE, show))
		var x := pic.end.x + 10.0
		var room := box.end.x - x - 8.0
		var dim := 1.0 if beaten or fell else 0.5
		_text(Vector2(x, box.position.y + 23), str(FrontCampaign.ACTS[a].name), room, 15, Color(FrontArt.GOLD_BRIGHT if beaten else FrontArt.PAPER, u * dim), HORIZONTAL_ALIGNMENT_LEFT, 3, over)
		if a == last and int(war.act) == last and not (war.trail as Array).is_empty():
			var map := FrontCampaign.act_map(int(war.seed), a)
			for i in range((war.trail as Array).size()):
				var at := Vector2(x + 10.0 + i * 29.0, box.position.y + 43)
				if i > 0:
					over.draw_line(at - Vector2(19, 0), at - Vector2(10, 0), Color(FrontArt.GOLD, 0.7 * u), 1.6, true)
				var here := fell and i == (war.trail as Array).size() - 1
				FrontArt.icon(over, FrontCampaign.STOPS[int(map[int(war.trail[i])].kind)].icon, at, 7.5, Color(FrontHud.LOSE if here else FrontArt.GOLD_BRIGHT, u))
		else:
			var line := "%s fell here" % lord.name if beaten else ("%s holds it" % lord.name if on else "Never reached")
			_text(Vector2(x, box.position.y + 46), line, room, FrontArt.fit_size(FrontArt.title_font(), line, room, 13), Color(FrontArt.PAPER_WARM, u * dim), HORIZONTAL_ALIGNMENT_LEFT, 2, over)
	# The relics, under the button.
	var relics: Array = war.relics
	if on or relics.is_empty():
		return
	var step := minf(46.0, 1000.0 / maxf(1.0, relics.size()))
	view.hud._glass(Rect2(c - relics.size() * step * 0.5 - 14.0, 646, relics.size() * step + 28.0, 44), Color(FrontArt.SPECIAL, u), 9, over)
	for i in range(relics.size()):
		FrontArt.badge(over, FrontWarband.RELICS[int(relics[i])].icon, Vector2(c + (i - (relics.size() - 1) * 0.5) * step, 668), 16.0, Color(FrontArt.SPECIAL, u), Color(FrontArt.SPECIAL_BRIGHT, u))

## Gold leaf comes down over the victors.
func _gold_leaf(u: float) -> void:
	for i in range(70):
		var k := fposmod(_t * (0.07 + 0.05 * fposmod(i * 0.37, 1.0)) + i * 0.173, 1.0)
		var at := Vector2(size.x * fposmod(i * 0.618, 1.0) + sin(_t * 1.3 + i) * 24.0, k * (size.y + 40.0) - 20.0)
		var turn := _t * (1.0 + fposmod(i * 0.29, 1.0) * 2.0) + i
		over.draw_colored_polygon(PackedVector2Array([at + Vector2(6, 0).rotated(turn), at + Vector2(0, 3.5 * absf(cos(turn * 1.7)) + 0.6).rotated(turn),
			at + Vector2(-6, 0).rotated(turn), at + Vector2(0, -3.5 * absf(cos(turn * 1.7)) - 0.6).rotated(turn)]), Color(1.0, 0.78 + 0.15 * sin(i), 0.35, 0.75 * u))

func _titles(deeds: Array) -> Array[String]:
	var out: Array[String] = []
	for _d in deeds:
		out.append("")
	for t: Array in TITLES:
		if deeds.size() == 1 and t[0] == "helped":
			continue
		var best := -1
		for i in range(deeds.size()):
			if out[i] == "" and int(deeds[i][t[0]]) > (0 if best < 0 else int(deeds[best][t[0]])):
				best = i
		if best >= 0:
			out[best] = t[1]
	for i in range(out.size()):
		if out[i] == "":
			out[i] = "Steadfast"
	return out
