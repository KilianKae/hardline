class_name FrontCamp
extends FrontScreen
## Everything between the battles of the co-op campaign, over the battlefield. This screen is
## the warcamp where the warband gathers; it also hosts the war map (FrontMap), what waits at
## the stops (FrontStops) and the deck (FrontDeck), and decides which of them is in front.
## Drawn by hand; whatever can be pressed is a spot (id -> rect) for mouse, keys and pad. All
## of them share `_spots`, so a test finds what is on screen right here:
##   warcamp   "go" ready, "deck0".."deck3" faction, "grade0".."grade2" difficulty, "bot+", "bot-",
##             "drop" give the war up (press twice)
##   header    "deck" (D), "map" (Tab), "back" (leaves the map again)
##   map       "vote0".. the ways ahead, "stop<id>" any other stop, "march" goes the way shown
##   campfire  "rest0" rest, "rest1" train, "rest2" part ways; then "part" picks the card, "leave" keeps all
##   merchant  "buy0".. the wares, "leave", and "part" while a card may be sent home
##   event     "vote0".. the options          shrine  "vote0".. the relics
##   deck      "card0".. each kind of card, "yes" / "no" for the one going home, "close"

const P := FrontServer.Phase
const PHASES := [P.CAMP, P.SPOILS, P.ROAD, P.SHRINE, P.REST, P.MARKET, P.EVENT]

var map := FrontMap.new()
var stops := FrontStops.new()
var deck := FrontDeck.new()
var _over := Control.new()       # news, above whatever is in front
var _look := ""                  # "deck" or "map", opened over the page of this phase
var _drop_asked := false
var _phase := -1
var _was := Vector2i(-1, -2)     # act and stop at the last look, to see the warband set off
var _act_told := -1
var _part_asked := false
var _news := ""
var _news_t := 0.0

func _init() -> void:
	super()
	warm()
	for p: FrontScreen in [map, stops, deck]:
		p._spots = _spots
		p.wants.connect(_wants)
		add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wants.connect(_wants)
	deck.closed.connect(func() -> void: _open_look(""))
	deck.picked.connect(func(i: int) -> void: game.ask(FrontWarServer.Ask.DROP, i))
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_over)
	_over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_over.draw.connect(_draw_news)

func _exit_tree() -> void:
	FrontPlate.clear()
	clear_art()

## Between battles, and until the banner has reached the next one.
func shown() -> bool:
	return game != null and game.coop and (int(game.phase) in PHASES or map.travelling())

## The page that is in front.
func front() -> FrontScreen:
	if _look == "deck":
		return deck
	if _look == "map" or map.travelling() or _phase == P.ROAD:
		return map
	return stops if _phase in [P.REST, P.MARKET, P.EVENT, P.SHRINE] else self

func _process(delta: float) -> void:
	if game == null:
		return
	for p: FrontScreen in [map, stops, deck]:
		p.game = game
	delta *= FrontConfig.speed
	if game.coop:
		map.prepare()
	_see_travel()
	var on: bool = shown() and (map.travelling() or not game.is_playing_back())
	if on != visible:
		visible = on
	if not on:
		if _phase != -1:
			_leave()
		return
	if int(game.phase) != _phase:
		_enter(int(game.phase))
	_watch()
	var now := front()
	for p: FrontScreen in [map, stops, deck]:
		if p.visible != (p == now):
			p.visible = p == now
			_spots.clear()
	map.looking = _look == "map"
	# Arrived at a battle: the map lifts from the table.
	modulate.a = 1.0 if int(game.phase) in PHASES else clampf((1.35 - map.travel_t) / 0.25, 0.0, 1.0)
	if now != deck:
		now.step(delta)
	_news_t = maxf(0.0, _news_t - delta)
	_over.queue_redraw()

func step(delta: float) -> void:
	_tick(delta)

func _leave() -> void:
	_phase = -1
	_look = ""
	_spots.clear()
	modulate.a = 1.0
	if game.choice.aside:
		game.choice.aside = false
		game.choice.close()

func _enter(phase: int) -> void:
	if game.choice.aside:
		# The rewards are over while I was looking at something else.
		game.choice.aside = false
		if phase != P.SPOILS:
			game.choice.close()
	_phase = phase
	_look = ""
	_spots.clear()
	_t = 0.0
	_drop_asked = false
	_part_asked = false
	_focus = "go"
	game.choice.can_look = phase == P.SPOILS
	game.choice.war = {} if phase != P.SPOILS or war().is_empty() else {"lives": war().lives, "max_lives": war().max_lives, "gold": war().get("gold", 0),
		"left": game.phase_left if game.timed and not bool(game.solo_table()) else -1.0}
	if not game.choice.look.is_connected(_wants):
		game.choice.look.connect(_wants)
	if phase == P.ROAD:
		map.opened()
		map._focus = ""
	elif phase in [P.REST, P.MARKET, P.EVENT, P.SHRINE]:
		stops.opened(phase)

## A way was chosen when the warband stands somewhere new in the same act.
func _see_travel() -> void:
	var w: Dictionary = game.war
	if not game.coop or not w.has("here"):
		return
	var now := Vector2i(int(w.act), int(w.here))
	if now == _was:
		return
	if _was.y > -2 and now.x == _was.x and now.y >= 0 and _phase == P.ROAD:
		_look = ""
		map.set_off(_was.y)
	_was = now

## What the last word from the host asks of the screens.
func _watch() -> void:
	var w := war()
	if w.is_empty():
		return
	var act := int(w.get("act", 0))
	if _phase == P.ROAD and int(w.get("here", -1)) < 0 and _act_told != act:
		_act_told = act
		map.open_act()
	var told := str(w.get("news", ""))
	if told != _news:
		_news = told
		_news_t = 0.6 + 2.2 + told.length() * 0.045 if told != "" else 0.0
	var cards: Array = w.get("deck", [])
	if deck.visible:
		deck.set_cards(cards)
	var drops := int(w.get("drops", 0))
	if _look == "deck" and deck.picking and drops <= 0:
		_open_look("")
	var asked: bool = int(w.get("phase", -1)) == _phase and drops > 0 and cards.size() > FrontWar.MIN_DECK \
		and (_phase == P.ROAD and map.card_t <= 0.0 or _phase == P.REST and bool(w.get("cleared", false)))
	if asked and not _part_asked and _look == "" and not map.travelling():
		_part_asked = true
		_wants("part")

func _wants(what: String) -> void:
	match what:
		"deck": _open_look("" if _look == "deck" else "deck")
		"map": _open_look("" if _look == "map" else "map")
		"back": _open_look("")
		"part":
			_open_look("deck")
			deck.open(war().deck, true)

func _open_look(what: String) -> void:
	if what == _look or map.travelling():
		return
	if what == "deck" and (war().get("deck", []) as Array).is_empty() or what == "map" and _phase == P.ROAD:
		return
	_look = what
	_spots.clear()
	game.choice.put_aside(what != "" and _phase == P.SPOILS)
	if what == "deck":
		deck.game = game
		deck.open(war().deck)
	elif what == "map":
		FrontSound.play("page")
		map._focus = "stop%d" % map.here()
		map._t = 0.0

func press(id: String) -> void:
	if front() != self:
		front().press(id)
	else:
		super.press(id)

## B and Escape first close what was opened for a look; only then do they mean the pause menu.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or game == null or game.get("paused") == true or not event.is_action_pressed("ui_cancel"):
		return
	if front() == deck:
		deck.back()
	elif _look == "map":
		_open_look("")
	else:
		return
	get_viewport().set_input_as_handled()

func key(event: InputEvent) -> void:
	if _look == "map" and (is_key(event, KEY_TAB) or is_pad(event, JOY_BUTTON_B)):
		_open_look("")
	elif front() != self:
		front().key(event)
	elif _phase == P.SPOILS and (is_key(event, KEY_D) or is_key(event, KEY_TAB)):
		_wants("deck" if is_key(event, KEY_D) else "map")
	else:
		super.key(event)

func _pressed(id: String) -> void:
	if id != "drop":
		_drop_asked = false
	if id == "go":
		game.send_ready()
	elif id.begins_with("deck"):
		var f := id.trim_prefix("deck").to_int()
		FrontConfig.deck = f
		FrontConfig.save()
		FrontSound.play(FrontSound.LANDS[f])
		Net.send_to_host([Proto.FR_DECK, f])
	elif id.begins_with("grade"):
		FrontSound.play("tick")
		game.ask(FrontWarServer.Ask.GRADE, id.trim_prefix("grade").to_int())
	elif id == "bot+" or id == "bot-":
		FrontSound.play("card")
		game.ask(FrontWarServer.Ask.ALLIES, int(war().get("allies", 0)) + (1 if id == "bot+" else -1))
	elif id == "drop":
		FrontSound.play("back")
		if _drop_asked:
			game.ask(FrontWarServer.Ask.NEW)
		_drop_asked = not _drop_asked

# --- Drawing ---------------------------------------------------------------------------------------

## What the last stop did that nobody chose, for a few seconds.
func _draw_news() -> void:
	if _news_t <= 0.0 or _news == "" or map.card_t > 0.0 or _look == "deck":
		return
	var a := clampf(_news_t / 0.4, 0.0, 1.0)
	var w := minf(size.x - 640.0, FrontArt.body_font().get_string_size(_news, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 70.0)
	var lines := FrontArt.wrap(FrontArt.body_font(), _news, w - 60.0, 18)
	var c := size.x * 0.5
	var r := Rect2(c - w * 0.5, 58, w, 17.0 + lines.size() * 24.0)
	_over.draw_texture_rect(FrontArt.fx("glow"), r.grow(50.0), false, Color(0, 0, 0, 0.7 * a))
	FrontPlate.plate(_over, r, Color(Color("#4a2f1c"), a), FrontPlate.Rim.GOLD, Color(FrontPlate.BRONZE, a))
	for i in range(lines.size()):
		FrontArt.text(_over, FrontArt.body_font(), Vector2(r.position.x, r.position.y + 26.0 + i * 24.0), lines[i], HORIZONTAL_ALIGNMENT_CENTER, w, 18, Color(FrontArt.PAPER, a), 3)

func _draw() -> void:
	if front() != self:
		return
	_spots.clear()
	if war().is_empty():
		return
	if _phase == P.SPOILS:
		# The rewards lie above this; here is who still chooses.
		_scene("camp", Color(0.62, 0.58, 0.60))
		_shade(Rect2(0, size.y * 0.55, size.x, size.y * 0.45), Color(0.02, 0.01, 0.01, 0.2), Color(0.02, 0.01, 0.01, 0.92))
		_party(size.y - 104.0, func(h: Dictionary) -> bool: return not bool(h.busy))
		return
	_draw_camp()
	_draw_tip()

func _draw_camp() -> void:
	var w := war()
	var u := clampf(_t / 0.35, 0.0, 1.0)
	_scene("camp", Color(u, u, u))
	_shade(Rect2(0, size.y * 0.35, size.x, size.y * 0.65), Color(0.02, 0.01, 0.01, 0.10), Color(0.02, 0.01, 0.01, 0.90))
	var fire := Vector2(size.x * 0.5, size.y * 0.62)
	_glow(Rect2(fire - Vector2(520, 330), Vector2(1040, 660)), Color(1.0, 0.45, 0.12, 0.10 + 0.03 * sin(_t * 7.0)))
	var begun := bool(w.begun)
	var foe: Dictionary = w.foe
	var title := "The warcamp"
	var sub := "Choose your banner. Three acts lie ahead." if alone() else "Choose your banners. Three acts lie ahead."
	if begun:
		title = "Before the battle" if not foe.is_empty() else ("Back at the fire" if alone() else "The warband returns")
		sub = "Your deck is as you left it" if alone() else "Everyone's deck is as they left it"
	_header(title, sub, ["deck", "map"] if begun else [])
	var wide := minf(1220.0, size.x - 48.0)
	var left := (size.x - wide) * 0.5
	var top := 104.0
	var h := size.y - top - 116.0
	var gap := 16.0
	var side := 338.0
	# Night behind the panels: slivers of tent between them would look like a fault.
	var night := Color(0.035, 0.025, 0.035, 0.93)
	_shade(Rect2(left, top - 26.0, wide, 44), Color(night, 0.0), night)
	draw_rect(Rect2(left, top + 18.0, wide, h - 18.0), night)
	_shade(Rect2(left, top + h, wide, 44), night, Color(night, 0.0))
	_draw_me(Rect2(left, top, side, h))
	var mid := Rect2(left + side + gap, top, wide - side - 300.0 - gap * 2.0, h)
	if foe.is_empty():
		_draw_act(mid)
	else:
		_draw_foe(foe, mid)
	_draw_band(Rect2(mid.end.x + gap, top, 300, h))
	_draw_out(left, wide)

func _boss() -> bool:
	return int(war().host) == Net.local_id

## My hero, and the banners to choose from.
func _draw_me(r: Rect2) -> void:
	var mine := me()
	if mine.is_empty():
		return
	var w := war()
	var f := int(mine.faction)
	var begun := bool(w.begun)
	var col := FrontCards.faction_color(f)
	_glass(r, col.lightened(0.05), FrontPlate.Rim.STUDS)
	var pic := Rect2(r.position + Vector2(11, 11), Vector2(r.size.x - 22, r.size.y - (292.0 if not begun else 246.0)))
	_picture(pic, FrontWarHud.FACES[f], Color.WHITE, 0.12)
	_shade(Rect2(pic.position.x, pic.end.y - 80, pic.size.x, 80), Color(0, 0, 0, 0), Color(0.03, 0.01, 0.01, 0.92))
	FrontPlate.frame(self, pic.grow(1.0), FrontPlate.Rim.IRON, FrontPlate.BRONZE)
	FrontPlate.crest(self, f, Vector2(pic.end.x - 30, pic.end.y - 30), 21.0)
	_line(Vector2(pic.position.x + 14, pic.end.y - 34), str(mine.name), pic.size.x - 80, 25, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 6)
	_line(Vector2(pic.position.x + 14, pic.end.y - 13), "%s: %s" % [FrontCards.faction_name(f).capitalize(), str(FrontCards.FACTION_SUBS[f])], pic.size.x - 80, 15, FrontCards.faction_light(f), HORIZONTAL_ALIGNMENT_LEFT, 4)
	var x := r.position.x + 14.0
	var rw := r.size.x - 28.0
	var y := pic.end.y + 14.0
	if not begun:
		for i in range(4):
			var b := Rect2(x + (i % 2) * (rw * 0.5 + 4.0), y + floorf(i * 0.5) * 52.0, rw * 0.5 - 4.0, 45)
			_press_spot("deck%d" % i, b, "      " + FrontCards.faction_name(i).capitalize(), "", FrontCards.faction_color(i).darkened(0.35), i == f, 17)
			FrontPlate.crest(self, i, Vector2(b.position.x + 24, b.get_center().y), 13.0, 1.0 if i == f else 0.75)
		y += 112.0
	else:
		_gold(Vector2(x + 4, y + 16), int(w.gold), 22)
		_line(Vector2(x + 110, y + 23), "%d cards in your deck" % (w.deck as Array).size(), rw - 112, 16, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_RIGHT)
		y += 48.0
		var n := (mine.won as Array).size()
		_line(Vector2(x + 4, y + 8), "%d cards won so far" % n if n != 1 else "One card won so far", rw - 8, 16, FrontArt.PAPER_WARM)
		y += 26.0
	var box := Rect2(x, y, rw, r.end.y - 14.0 - y)
	FrontPlate.plate(self, box, Color("#33231a"), FrontPlate.Rim.IRON, col.darkened(0.1))
	FrontArt.badge(self, FrontWarband.CRY_ICONS[f], Vector2(box.position.x + 34, box.get_center().y), 22.0, FrontArt.GOLD, FrontCards.faction_light(f))
	var bx := box.position.x + 68.0
	var bw := box.size.x - 82.0
	var lines := _fit_lines(FrontWarband.cry_text(f, maxi(1, who().size())), bw, 16, 3).size()
	var by := box.get_center().y - 10.0 * lines - 6.0
	_line(Vector2(bx, by), "Your Warcry" if not bool(w.morale) else "Your Warcry, ready at once", bw, 14, FrontArt.PAPER_WARM)
	_line(Vector2(bx, by + 21), FrontWarband.CRY_NAMES[f], bw, 20, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 4)
	_body(Vector2(bx, by + 42), FrontWarband.cry_text(f, maxi(1, who().size())), bw, 16, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 3)

## The act ahead: its land, its keep and who sits in it.
func _draw_act(r: Rect2) -> void:
	var act := int(war().act)
	var acts: Dictionary = FrontCampaign.ACTS[act]
	_glass(r, FrontPlate.BRONZE, FrontPlate.Rim.STUDS)
	var pic := Rect2(r.position + Vector2(11, 11), Vector2(r.size.x - 22, r.size.y - 188.0))
	var t := art("sheet_%d" % act)
	var ts := t.get_size()
	var sh := ts.x * 0.6 * pic.size.y / pic.size.x
	draw_texture_rect_region(t, pic, Rect2(ts.x * 0.2, (ts.y - sh) * 0.5, ts.x * 0.6, sh), Color(0.88, 0.80, 0.72))
	var ground := pic.end.y - 34.0
	var land: Dictionary = FrontMap.LANDS[act]
	var c := pic.get_center().x
	for s: Array in [[land.high[0], -205.0, -92.0, 150.0], [land.high[1], 206.0, -98.0, 144.0], [land.high[0], -96.0, -122.0, 120.0], [land.wood[0], -188.0, -18.0, 122.0], [land.wood[1], 196.0, -20.0, 116.0], [land.mark[0], -100.0, 8.0, 96.0], [land.open[0], 116.0, 12.0, 98.0]]:
		if absf(s[1]) + float(s[3]) * 0.5 < pic.size.x * 0.5 and ground + float(s[2]) - float(s[3]) * 0.5 > pic.position.y:
			map._stamp(self, FrontMap.STAMPS.find(s[0]), Vector2(c + float(s[1]), ground + float(s[2])), float(s[3]))
	var keep := minf(pic.size.y * 1.02, 280.0)
	draw_texture_rect_region(art("keeps"), Rect2(c - keep * 0.5, pic.end.y - keep * 1.02, keep, keep), Rect2(act * 640.0, 0, 640, 640))
	_shade(Rect2(pic.position, Vector2(pic.size.x, 74)), Color(0.05, 0.02, 0.01, 0.88), Color(0.05, 0.02, 0.01, 0.0))
	_shade(Rect2(pic.position.x, pic.end.y - 60, pic.size.x, 60), Color(0.05, 0.02, 0.01, 0.0), Color(0.05, 0.02, 0.01, 0.75))
	FrontPlate.frame(self, pic.grow(1.0), FrontPlate.Rim.IRON, FrontPlate.BRONZE)
	_text(pic.position + Vector2(0, 25), "Act %d" % (act + 1), pic.size.x, 16, FrontArt.PAPER_WARM)
	_line(pic.position + Vector2(10, 53), str(acts.name), pic.size.x - 20, 27, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, 7)
	var foe := FrontCampaign.foe_info(FrontCampaign.Stop.BOSS, FrontCampaign.boss_of(int(war().seed), act))
	var x := r.position.x + 22.0
	var w := r.size.x - 44.0
	var y := _body(Vector2(x, pic.end.y + 28), str(acts.text), w, 17, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 2)
	FrontPlate.rule(self, Vector2(r.get_center().x + 6, y - 6), Vector2(r.end.x - 60, y - 6), 0.7)
	FrontPlate.rule(self, Vector2(r.get_center().x - 6, y - 6), Vector2(r.position.x + 60, y - 6), 0.7)
	var m := Vector2(x + 44.0, minf(y + 50.0, r.end.y - 58.0))
	portrait(self, m, 34.0, int(foe.face))
	draw_texture_rect(art("ring_boss"), Rect2(m - Vector2(0, 3.8) - Vector2.ONE * 66.0, Vector2.ONE * 132.0), false)
	_line(Vector2(m.x + 66, m.y - 14), "The Warlord who holds it", w - 112, 14, FrontArt.PAPER_WARM)
	_line(Vector2(m.x + 66, m.y + 10), FrontRun.full_name(foe), w - 112, 22, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 5)
	_body(Vector2(m.x + 66, m.y + 31), str(foe.line), w - 112, 14, DIM, HORIZONTAL_ALIGNMENT_LEFT, 2)

## The battle that waits: who, what they can do, and the oath.
func _draw_foe(foe: Dictionary, r: Rect2) -> void:
	var fc := FrontCards.faction_color(int(foe.faction))
	_glass(r, fc, FrontPlate.Rim.STUDS)
	var p := int(foe.power)
	var n := maxi(1, who().size())
	var pic := Rect2(r.position + Vector2(11, 11), Vector2(r.size.x - 22, r.size.y - (296.0 if p >= 0 else 200.0)))
	_picture(pic, int(foe.face), Color.WHITE, 0.15)
	_shade(Rect2(pic.position.x, pic.end.y - 74, pic.size.x, 74), Color(0, 0, 0, 0), Color(0.03, 0.01, 0.01, 0.92))
	FrontPlate.frame(self, pic.grow(1.0), FrontPlate.Rim.IRON, FrontPlate.BRONZE)
	FrontPlate.crest(self, int(foe.faction), Vector2(pic.position.x + 32, pic.end.y - 30), 21.0)
	_line(Vector2(pic.position.x + 64, pic.end.y - 38), str(FrontCampaign.STOPS[int(foe.kind)].name), pic.size.x - 80, 15, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 4)
	_line(Vector2(pic.position.x + 64, pic.end.y - 13), FrontRun.full_name(foe), pic.size.x - 80, 25, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 6)
	var x := r.position.x + 20.0
	var w := r.size.x - 40.0
	var y := _body(Vector2(x, pic.end.y + 27), str(foe.line), w, 16, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 2)
	if p >= 0:
		var box := Rect2(r.position.x + 11, y - 6, r.size.x - 22, 76)
		FrontPlate.plate(self, box, Color("#5e1f16"), FrontPlate.Rim.IRON, Color("#e0573c"))
		FrontArt.badge(self, FrontWarband.POWER_ICONS[p], box.position + Vector2(36, 38), 23.0, Color("#e0573c"), Color("#ffc4ae"))
		_line(box.position + Vector2(72, 25), "%s, every %d turns" % [FrontWarband.POWER_NAMES[p], FrontWarband.POWER_EVERY], box.size.x - 86, 18, Color("#ffb39a"))
		_body(box.position + Vector2(72, 45), FrontWarband.power_text(p, n) if p != FrontWarband.Power.CROWN else "Borrows the other Warlords' powers in turn", box.size.x - 86, 15, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 1)
		_line(box.position + Vector2(72, 64), "Deal %d damage to break it" % int(foe.need) if n == 1 else "Deal %d damage together to break it" % int(foe.need), box.size.x - 86, 14, FrontArt.PAPER_WARM)
		y = box.end.y + 24.0
		var last := int(foe.last)
		if last >= 0:
			_line(Vector2(x, y), "Last stand: %s" % (FrontWarband.POWER_NAMES[last] if last != FrontWarband.Power.CROWN else "all of their last powers"), w, 16, Color("#ffb39a"))
			y += 23.0
	var line := "%d cards, plays %d a turn" % [int(foe.hand), int(foe.plays)]
	if int(foe.edge) != 0:
		line += ", units %+d Power" % int(foe.edge)
	_line(Vector2(x, y), line, w, 16, FrontArt.GOLD_BRIGHT)
	# The goal beside winning.
	var o := int(war().oath)
	if o < 0:
		return
	var ob := Rect2(r.position.x + 11, r.end.y - 85.0, r.size.x - 22, 74)
	FrontPlate.plate(self, ob, Color("#3a2a18"), FrontPlate.Rim.IRON, FrontArt.GOLD_DARK)
	FrontArt.badge(self, FrontWarband.OATHS[o].icon, ob.position + Vector2(36, 37), 22.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
	_line(ob.position + Vector2(72, 25), FrontWarband.oath_name(o, n), ob.size.x - 86, 18, FrontArt.GOLD_BRIGHT)
	_line(ob.position + Vector2(72, 45), FrontWarband.oath_text(o, n), ob.size.x - 86, 15, FrontArt.PAPER)
	_line(ob.position + Vector2(72, 63), "Keep it for %d gold and a ready Warcry next time" % FrontWar.OATH_PAY, ob.size.x - 86, 14, FrontArt.PAPER_WARM)

## How hard, and who comes along.
func _draw_band(r: Rect2) -> void:
	var w := war()
	_glass(r, FrontPlate.BRONZE.darkened(0.1))
	var x := r.position.x + 16.0
	var rw := r.size.x - 32.0
	var y := r.position.y + 32.0
	_line(Vector2(x, y), "Difficulty", rw, 19, FrontArt.GOLD_BRIGHT)
	var g := int(w.grade)
	var words := ["3 lives, foes at -1 Power", "2 lives, foes as they are", "2 lives, foes at +1 Power"]
	if not bool(w.begun) and _boss():
		y += 14.0
		for i in range(3):
			var b := Rect2(x, y, rw, 42)
			_press_spot("grade%d" % i, b, "", "", Color("#5a3418"), i == g, 17)
			var hot := i == g or _focus == "grade%d" % i
			_line(Vector2(x + 16, y + 27), FrontWar.GRADES[i], 86, 18, FrontArt.GOLD_BRIGHT if hot else FrontArt.PAPER)
			_line(Vector2(x + 100, y + 26), words[i], rw - 114, 14, FrontArt.PAPER_WARM if hot else DIM, HORIZONTAL_ALIGNMENT_RIGHT, 2)
			y += 49.0
		y += 8.0
	else:
		_line(Vector2(x, y + 25), "%s: %s" % [FrontWar.GRADES[g], words[g]], rw, 16, FrontArt.PAPER)
		y += 48.0
	FrontPlate.rule(self, Vector2(x + 4, y), Vector2(r.end.x - 16, y), 0.7)
	y += 28.0
	var all := who()
	_line(Vector2(x, y), "On your own" if alone() else "The warband", rw, 19, FrontArt.GOLD_BRIGHT)
	y += 12.0
	if alone():
		y = _body(Vector2(x, y + 14), "Made to be won alone. Company is welcome too.", rw, 15, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 1) - 2.0
	else:
		for h: Dictionary in all:
			var c := Vector2(x + 18, y + 20)
			face(self, h, c, 16.0)
			var f := int(h.faction)
			FrontPlate.crest(self, f, Vector2(r.end.x - 32, c.y), 12.0)
			_line(Vector2(x + 44, c.y - 1), "You" if int(h.id) == Net.local_id else str(h.name), rw - 80, 17, FrontArt.PAPER)
			var note := "Follows you" if bool(h.bot) else ("Ready" if bool(h.ready) else "Choosing")
			_line(Vector2(x + 44, c.y + 15), "%s. %s" % [FrontCards.faction_name(f).capitalize(), note], rw - 80, 13, GOOD if bool(h.ready) and not bool(h.bot) else DIM, HORIZONTAL_ALIGNMENT_LEFT, 2)
			y += 44.0
		y += 8.0
	var low := r.end.y - (102.0 if _boss() and people().size() < FrontWar.MAX_HEROES and not Party.active() else (56.0 if _boss() else 10.0))
	_draw_facts(x, y, rw - 4.0, low)
	if not _boss():
		return
	var room := all.size() < FrontWar.MAX_HEROES
	var bots := int(w.get("allies", 0)) > 0
	var by := r.end.y - 50.0
	if room:
		_press_spot("bot+", Rect2(x, by, rw if not bots else rw * 0.5 - 4.0, 36), "Add a bot", "", Color("#6b3f16"), false, 16)
	if bots:
		_press_spot("bot-", Rect2(x + rw * 0.5 + 4.0 if room else x, by, rw * 0.5 - 4.0 if room else rw, 36), "Send one away" if room else "Send a bot away", "", Color("#4a3a30"), false, 15)
	if people().size() < FrontWar.MAX_HEROES and not Party.active() and by - y > 34.0:
		_body(Vector2(x, by - 30.0 if by - y > 48.0 else by - 24.0), "Up to three friends can join you: they press JOIN GAME in Frontline's menu.", rw, 14, DIM, HORIZONTAL_ALIGNMENT_LEFT, 2)

## What there is still room for: this war so far, and my records of all wars.
func _draw_facts(x: float, y: float, w: float, end: float) -> void:
	var war_now := war()
	var rows: Array = []
	var title := "Your records"
	if bool(war_now.begun):
		title = "This war so far"
		rows.append(["blades", "Battles won", str(int(war_now.at))])
		var deeds: Dictionary = me().get("deeds", {})
		if int(deeds.get("damage", 0)) > 0:
			rows.append(["sword", "Your damage", str(int(deeds.damage))])
		if int(deeds.get("kills", 0)) > 0:
			rows.append(["skull", "Units you felled", str(int(deeds.kills))])
		rows.append(["spell", "Relics found", str((war_now.relics as Array).size())])
	else:
		rows.append(["crown", "Wars won", str(FrontConfig.wars_won)])
		if FrontConfig.war_best >= 0:
			rows.append(["star", "Hardest win", FrontWar.GRADES[FrontConfig.war_best]])
		else:
			rows.append(["flag", "Furthest", "Act %d" % (FrontConfig.act_best + 1) if FrontConfig.act_best >= 0 else "Not marched yet"])
	var fit := mini(rows.size(), int((end - y - 40.0) / 25.0))
	if fit < 2:
		return
	FrontPlate.rule(self, Vector2(x + 4, y), Vector2(x + w, y), 0.7)
	y += 27.0
	_line(Vector2(x, y), title, w, 19, FrontArt.GOLD_BRIGHT)
	for i in range(fit):
		y += 25.0
		FrontArt.icon(self, rows[i][0], Vector2(x + 10, y - 5), 8.0, FrontArt.PAPER_WARM)
		_line(Vector2(x + 28, y), rows[i][1], w * 0.55, 15, FrontArt.PAPER_WARM)
		_line(Vector2(x + w * 0.55, y), rows[i][2], w * 0.45, 16, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_RIGHT)

## The way out, large, and giving up, small.
func _draw_out(left: float, wide: float) -> void:
	var w := war()
	var y := size.y - 96.0
	var c := size.x * 0.5
	var many := people().size() > 1
	var others := waiting_for(func(h: Dictionary) -> bool: return bool(h.ready))
	if bool(w.begun) and _boss():
		_press_spot("drop", Rect2(left, y + 11, 230, 42), "Really give this war up?" if _drop_asked else "Start a new war", "", Color("#a03320") if _drop_asked else Color("#4a3a30"), _drop_asked, 16)
	var r := Rect2(c - 210, y, 420, 66)
	if bool(game.ready_sent):
		_glass(r, FrontArt.GOLD_DARK, FrontPlate.Rim.GOLD)
		_line(r.position + Vector2(12, 41), others if others != "" else "To arms", 396, 20, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER)
		return
	_glow(r.grow(70.0), Color(1.0, 0.66, 0.24, 0.30 + 0.08 * sin(_t * 2.6)))
	var label := "Begin the war"
	if not (w.foe as Dictionary).is_empty():
		label = "March to battle"
	elif bool(w.begun):
		label = "March on"
	_press_spot("go", r, "I am ready" if many else label, others, FrontPlate.BURNISHED, true, 28)
	if wide > 0.0 and others == "":
		_line(Vector2(r.end.x + 16, y + 40), "Space", 80, 14, DIM)
