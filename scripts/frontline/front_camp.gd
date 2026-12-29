class_name FrontCamp
extends Control
## Everything between the battles of a co-op Conquest, over the battlefield: gathering the
## warband, the map with its Warlords, and the votes for the road and for a relic.
## Drawn by hand; whatever can be pressed is a spot (id -> rect) for mouse, keys and pad.

const ROW_W := 1180.0
## The marks of roads, relics and oaths, in the order of their tables. They can stand side
## by side here, also next to the Warcry's, so no two of them share one.
const ROAD_MARKS := ["heart", "up", "spell", "blades", "cards"]
const RELIC_MARKS := ["drum", "bell", "leaf", "merge", "target", "tower", "bird", "ankh"]
const OATH_MARKS := ["bomb", "hourglass", "hand", "weather", "moon", "lock"]

var game: Node
var _t := 0.0
var _spots := {}
var _focus := "go"
var _drop_asked := false
var _mouse := Vector2(-1, -1)
var _phase := -1

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

func shown() -> bool:
	return game != null and game.coop and int(game.phase) in [FrontServer.Phase.CAMP, FrontServer.Phase.SPOILS, FrontServer.Phase.ROAD, FrontServer.Phase.SHRINE]

func _exit_tree() -> void:
	FrontPlate.clear()

func _process(delta: float) -> void:
	if game == null:
		return
	var on: bool = shown() and not game.is_playing_back()
	if on != visible:
		visible = on
	if not on:
		_phase = -1
		return
	if int(game.phase) != _phase:
		_phase = int(game.phase)
		_t = 0.0
		_drop_asked = false
		_focus = "go" if _phase == FrontServer.Phase.CAMP else "vote0"
	_t += delta * FrontConfig.speed
	queue_redraw()

# --- Pressing things ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse = event.position
		for id: String in _spots:
			if (_spots[id] as Rect2).has_point(_mouse) and id != _focus:
				_focus = id
				FrontSound.play("hover", 0.0, 0.06)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for id: String in _spots:
			if (_spots[id] as Rect2).has_point(event.position):
				_focus = id
				press(id)
				return

func key(event: InputEvent) -> void:
	for a: Array in [["ui_left", Vector2.LEFT], ["ui_right", Vector2.RIGHT], ["ui_up", Vector2.UP], ["ui_down", Vector2.DOWN]]:
		if event.is_action_pressed(a[0]):
			_move(a[1])
			return
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_3 and _spots.has("vote%d" % (event.keycode - KEY_1)):
		_focus = "vote%d" % (event.keycode - KEY_1)
		press(_focus)
	elif event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE):
		press(_focus)

## The nearest spot that way.
func _move(way: Vector2) -> void:
	if not _spots.has(_focus):
		_focus = "" if _spots.is_empty() else str(_spots.keys()[0])
		return
	var from := (_spots[_focus] as Rect2).get_center()
	var best := ""
	var best_d := INF
	for id: String in _spots:
		var d := (_spots[id] as Rect2).get_center() - from
		var along := d.dot(way)
		if id == _focus or along < 8.0:
			continue
		var cost := along + 2.2 * absf(d.dot(way.orthogonal()))
		if cost < best_d:
			best_d = cost
			best = id
	if best != "":
		_focus = best
		FrontSound.play("tick")

func press(id: String) -> void:
	if not _spots.has(id):
		return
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
		game.ask(FrontWarServer.Ask.ALLIES, int(game.war.get("allies", 0)) + (1 if id == "bot+" else -1))
	elif id == "drop":
		FrontSound.play("back")
		if _drop_asked:
			game.ask(FrontWarServer.Ask.NEW)
		_drop_asked = not _drop_asked
	elif id.begins_with("vote"):
		FrontSound.play("pick")
		game.ask(FrontWarServer.Ask.VOTE, id.trim_prefix("vote").to_int())

# --- Drawing ---------------------------------------------------------------------------------------

func _text(at: Vector2, s: String, w: float, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, outline := 4) -> void:
	FrontArt.text(self, FrontArt.title_font(), at, s, align, w, px, col, outline)

func _body(at: Vector2, s: String, w: float, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> float:
	var y := at.y
	for l in FrontArt.wrap(FrontArt.body_font(), s, w, px):
		draw_string(FrontArt.body_font(), Vector2(at.x, y), l, align, w, px, col)
		y += px * 1.3
	return y

func _glass(r: Rect2, edge: Color, rim := FrontPlate.Rim.IRON) -> void:
	FrontPlate.plate(self, r, FrontPlate.DARK, rim, edge)

func _picture(r: Rect2, card: int, tone := Color.WHITE, from := 0.25) -> void:
	var art := FrontArt.tex_card(card)
	if art == null:
		return
	var ts := art.get_size()
	var h := minf(ts.y, ts.x * r.size.y / r.size.x)
	draw_texture_rect_region(art, r, Rect2(0, (ts.y - h) * from, ts.x, h), tone)

func _press_spot(id: String, r: Rect2, label: String, sub := "", base := Color("#6b3f16"), picked := false, px := 17) -> void:
	_spots[id] = r
	var hot := _focus == id
	var big := id == "go"
	if hot:
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 0.85))
	elif picked and not big:
		FrontPlate.glow(self, r, Color(1.0, 0.80, 0.36, 0.45))
	FrontPlate.plate(self, r, base.lightened(0.14) if hot else (base if picked else base.darkened(0.42)),
		FrontPlate.Rim.STUDS if big else (FrontPlate.Rim.GOLD if hot or picked else FrontPlate.Rim.IRON), FrontPlate.BRONZE.darkened(0.15))
	var f := FrontArt.title_font()
	var y := r.size.y * 0.5 + px * 0.36 if sub == "" else r.size.y * 0.46
	_text(r.position + Vector2(0, y), label, r.size.x, FrontArt.fit_size(f, label, r.size.x - 14, px), FrontArt.GOLD_BRIGHT if hot or picked and not big else FrontArt.PAPER)
	if sub != "":
		_text(r.position + Vector2(0, r.size.y - 11), sub, r.size.x, FrontArt.fit_size(f, sub, r.size.x - 12, 12), FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER, 3)

func _draw() -> void:
	_spots.clear()
	var w: Dictionary = game.war
	if w.is_empty():
		return
	var s := size
	var u := clampf(_t / 0.35, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.022, 0.014, 0.018, 0.80 * u if _phase == FrontServer.Phase.CAMP else 0.93))
	var c := s.x * 0.5
	if _phase == FrontServer.Phase.SPOILS:
		_draw_party_strip(s.y - 92.0)
		return
	var title := "The Warcamp"
	var sub := "Up to four heroes, one battlefield, six Warlords"
	if _phase == FrontServer.Phase.ROAD:
		title = "Which way now?"
		sub = "Everyone votes. Chance settles a tie."
	elif _phase == FrontServer.Phase.SHRINE:
		title = "The shrine's gift"
		sub = "Choose one relic together. It serves the whole warband to the end."
	elif bool(w.begun):
		title = "The warband returns"
		sub = "Everyone's deck is as they left it."
	draw_texture_rect(FrontArt.fx("glow"), Rect2(c - 420, -90, 840, 260), false, Color(FrontArt.GOLD.darkened(0.3), 0.35 * u))
	_text(Vector2(c - 600, 48), title, 1200, 38, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, 9)
	_text(Vector2(c - 600, 72), sub, 1200, 15, FrontArt.PAPER_WARM)
	if not bool(game.solo_table()) and game.timed and _phase != FrontServer.Phase.CAMP:
		FrontArt.icon(self, "hourglass", Vector2(s.x - 88, 34), 14.0, FrontArt.PAPER_WARM)
		_text(Vector2(s.x - 120, 44), "%d" % int(ceilf(game.phase_left)), 90, 28, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_draw_map(w, c, 88.0)
	if _phase == FrontServer.Phase.CAMP:
		_draw_camp(w, s)
	else:
		_draw_votes(w, s)

func _draw_map(w: Dictionary, c: float, top: float) -> void:
	var n := FrontRun.RIVALS.size()
	var pitch := minf(188.0, (size.x - 60.0) / n)
	var box := Vector2(pitch - 46.0, 72.0)
	var path: Array = w.path
	for i in range(n):
		var d: Dictionary = FrontRun.RIVALS[i]
		var at := Vector2(c + (i - (n - 1) * 0.5) * pitch, top + box.y * 0.5 + 6.0)
		var beaten: bool = i < int(w.at)
		var next: bool = i == int(w.at)
		if i < n - 1:
			var a := at + Vector2(box.x * 0.5 + 3, 0)
			var b := at + Vector2(pitch - box.x * 0.5 - 3, 0)
			draw_line(a, b, Color(0.03, 0.015, 0.01, 0.9), 7.0, true)
			draw_line(a, b, FrontArt.GOLD if beaten else Color("#5d4526"), 3.0, true)
			if beaten and i < path.size():
				var m := (a + b) * 0.5
				FrontArt.badge(self, ROAD_MARKS[int(path[i])], m, 15.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
		var r := Rect2(at - box * 0.5, box)
		var fc := FrontCards.faction_color(int(d.faction))
		var boss := i == n - 1
		var edge := r.grow(3.0)
		if next:
			draw_texture_rect(FrontArt.fx("glow"), r.grow(38.0), false, Color(FrontArt.GOLD, 0.34 + 0.08 * sin(_t * 3.0)))
			FrontPlate.glow(self, edge, Color(1.0, 0.82, 0.42, 0.8 + 0.2 * sin(_t * 3.0)))
		FrontPlate.plate(self, edge, FrontPlate.DARK, FrontPlate.Rim.NONE)
		var tone := 1.0 if next else (0.34 if beaten else 0.62)
		_picture(r, int(d.face), Color(tone, tone, tone))
		FrontPlate.frame(self, edge, FrontPlate.Rim.STUDS if next else FrontPlate.Rim.IRON, fc.lightened(0.15) if not beaten else FrontPlate.BRONZE.darkened(0.45))
		if beaten:
			FrontArt.badge(self, "crown", at, 17.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
		elif boss:
			FrontArt.badge(self, "skull", Vector2(r.end.x - 3, r.position.y + 5), 13.0, Color("#e0573c"), Color("#ffd9c4"))
		if not beaten:
			FrontPlate.crest(self, int(d.faction), Vector2(r.position.x + 5, r.end.y - 5), 12.0, 1.0 if next else 0.7)
		_text(Vector2(at.x - pitch * 0.5, r.end.y + 22), str(d.name), pitch, 15 if next else 13, FrontArt.GOLD_BRIGHT if next else (Color("#8f836f") if beaten else FrontArt.PAPER_WARM), HORIZONTAL_ALIGNMENT_CENTER, 3)

func _draw_camp(w: Dictionary, s: Vector2) -> void:
	var left := maxf(24.0, (s.x - ROW_W) * 0.5)
	var top := 204.0
	_draw_foe(w, Rect2(left, top, 420, 312))
	# The heroes, and the places still free.
	var who: Array = w.who
	var x := left + 436.0
	var room := s.x - left - x
	var cw := (room - 36.0) / 4.0
	var boss: bool = int(w.host) == Net.local_id
	for i in range(FrontWar.MAX_HEROES):
		var r := Rect2(x + i * (cw + 12.0), top, cw, 190)
		if i < who.size():
			_draw_hero(who[i], r)
			if boss and i == who.size() - 1 and bool(who[i].bot):
				_press_spot("bot-", Rect2(r.position.x + 10, r.end.y - 38, cw - 20, 28), "Send away", "", Color("#3b302a"), false, 13)
		else:
			FrontPlate.plate(self, r, Color(FrontPlate.DARK.darkened(0.25), 0.7), FrontPlate.Rim.IRON, Color("#6d5a45"))
			FrontPlate.medal(self, Vector2(r.get_center().x, r.position.y + 34), 17.0, Color("#1a1110"), Color(0.5, 0.45, 0.4))
			_text(r.position + Vector2(0, 78), "Open seat", cw, 16, Color("#cbb896"))
			_body(r.position + Vector2(10, 100), "Friends can join you here.", cw - 20, 13, Color("#a8977a"), HORIZONTAL_ALIGNMENT_CENTER)
			if boss and i == who.size():
				_press_spot("bot+", Rect2(r.position.x + 10, r.end.y - 44, cw - 20, 32), "Add a bot", "", Color("#6b3f16"), false, 14)
	var me := {}
	for h: Dictionary in who:
		if int(h.id) == Net.local_id:
			me = h
	var y := top + 204.0
	if me.is_empty():
		return
	var mine := int(me.faction)
	if not bool(w.begun):
		for f in range(4):
			_press_spot("deck%d" % f, Rect2(x + f * (cw + 12.0), y, cw, 46), FrontCards.faction_name(f).capitalize(), str(FrontCards.FACTION_SUBS[f]), FrontCards.faction_color(f).darkened(0.35), f == mine, 17)
			var name_w := FrontArt.title_font().get_string_size(FrontCards.faction_name(f).capitalize(), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			FrontPlate.crest(self, f, Vector2(x + f * (cw + 12.0) + cw * 0.5 - name_w * 0.5 - 15.0, y + 14.0), 9.5, 1.0 if f == mine else 0.75)
	else:
		var deck: Array = w.deck
		var gains: Array[String] = []
		for id: int in me.won:
			gains.append(str(FrontCards.get_card(id).name))
		_text(Vector2(x, y + 17), "Your deck: %d cards" % deck.size(), room, 15, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT)
		_body(Vector2(x, y + 38), "Won so far: " + ", ".join(gains) if not gains.is_empty() else "Every victory adds a card to it.", room, 13, FrontArt.PAPER_WARM)
	var cy := y + 60.0
	var half := (room - 12.0) * 0.5
	var n := maxi(1, who.size())
	_glass(Rect2(x, cy, half, 48), FrontCards.faction_color(mine).darkened(0.2))
	FrontArt.badge(self, FrontWarband.CRY_ICONS[mine], Vector2(x + 26, cy + 24), 16.0, FrontArt.GOLD, FrontCards.faction_light(mine))
	_text(Vector2(x + 50, cy + 20), "Your Warcry: %s" % FrontWarband.CRY_NAMES[mine] if not bool(w.morale) else "%s, ready at the start" % FrontWarband.CRY_NAMES[mine], half - 60, 14, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 3)
	draw_string(FrontArt.body_font(), Vector2(x + 50, cy + 38), FrontWarband.cry_text(mine, n), HORIZONTAL_ALIGNMENT_LEFT, half - 60, 13, FrontArt.PAPER_WARM)
	# The warband's goal for this battle.
	var ox := x + half + 12.0
	var o := int(w.oath)
	_glass(Rect2(ox, cy, half, 48), FrontArt.GOLD_DARK)
	FrontArt.badge(self, OATH_MARKS[o], Vector2(ox + 26, cy + 24), 16.0, FrontArt.GOLD, FrontArt.GOLD_BRIGHT)
	_text(Vector2(ox + 50, cy + 20), "%s: %s" % [FrontWarband.OATHS[o].name, FrontWarband.oath_text(o, n)], half - 60, FrontArt.fit_size(FrontArt.title_font(), "%s: %s" % [FrontWarband.OATHS[o].name, FrontWarband.oath_text(o, n)], half - 62, 14), FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 3)
	draw_string(FrontArt.body_font(), Vector2(ox + 50, cy + 38), "Keep it to begin the next battle with your Warcry ready." if int(w.at) < FrontRun.RIVALS.size() - 1 else "The last oath of the war. Keep it for the chronicle.", HORIZONTAL_ALIGNMENT_LEFT, half - 60, 12, FrontArt.PAPER_WARM)
	# Bottom: difficulty or relics on the left, the way out into battle on the right.
	var by := top + 326.0
	_hearts(w, Vector2(left + 12, by + 26))
	var gx := left + 12.0 + int(w.max_lives) * 28.0 + 14.0
	if not bool(w.begun):
		for g in range(3):
			var r := Rect2(gx + g * 104.0, by + 4, 98, 44)
			var sub: String = ["3 lives", "2 lives", "stronger foes"][g]
			if boss:
				_press_spot("grade%d" % g, r, FrontWar.GRADES[g], sub, Color("#5a3418"), g == int(w.grade), 15)
			elif g == int(w.grade):
				_text(r.position + Vector2(0, 27), FrontWar.GRADES[g], 98, 17, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_text(Vector2(gx, by + 31), FrontWar.GRADES[int(w.grade)], 80, 15, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT)
		if boss:
			_press_spot("drop", Rect2(gx + 90, by + 6, 210, 40), "Really give this war up?" if _drop_asked else "Start a new war", "", Color("#a03320") if _drop_asked else Color("#3b302a"), _drop_asked, 14)
	_relics(w, Vector2(left, by + 62), s.x - left * 2.0)
	if boss and not Party.active() and who.filter(func(h: Dictionary) -> bool: return not bool(h.bot)).size() < FrontWar.MAX_HEROES:
		_body(Vector2(s.x - left - 330, by + 80), "Friends join from JOIN GAME in Frontline's menu. A bot makes room for them.", 330, 13, Color("#a8977a"), HORIZONTAL_ALIGNMENT_CENTER)
	var waiting: bool = game.ready_sent
	var others := who.filter(func(h: Dictionary) -> bool: return not bool(h.bot) and not bool(h.ready) and int(h.id) != Net.local_id)
	var note := "Space" if others.is_empty() else "Waiting for %s" % ", ".join(others.map(func(h: Dictionary) -> String: return str(h.name)))
	if waiting:
		_glass(Rect2(s.x - left - 330, by - 4, 330, 60), FrontArt.GOLD_DARK)
		_text(Vector2(s.x - left - 330, by + 32), note, 330, FrontArt.fit_size(FrontArt.title_font(), note, 310, 17), FrontArt.PAPER_WARM)
	else:
		_press_spot("go", Rect2(s.x - left - 330, by - 4, 330, 60), "March to battle" if game.solo_table() else "I am ready", note, FrontPlate.BURNISHED, true, 24)

func _draw_foe(w: Dictionary, r: Rect2) -> void:
	var d: Dictionary = FrontRun.RIVALS[mini(int(w.at), FrontRun.RIVALS.size() - 1)]
	var foe: Dictionary = w.foe
	var fc := FrontCards.faction_color(int(d.faction))
	_glass(r, fc, FrontPlate.Rim.STUDS)
	var pic := Rect2(r.position + Vector2(10, 10), Vector2(r.size.x - 20, 102))
	_picture(pic, int(d.face), Color.WHITE, 0.2)
	draw_rect(Rect2(pic.position.x, pic.end.y - 40, pic.size.x, 40), Color(0, 0, 0, 0.62))
	FrontPlate.frame(self, pic.grow(1.0), FrontPlate.Rim.IRON, FrontPlate.BRONZE)
	FrontPlate.crest(self, int(d.faction), Vector2(pic.position.x + 26, pic.end.y - 20), 18.0)
	_text(Vector2(pic.position.x + 52, pic.end.y - 13), FrontRun.full_name(d), pic.size.x - 160, FrontArt.fit_size(FrontArt.title_font(), FrontRun.full_name(d), pic.size.x - 164, 22), FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 5)
	_text(Vector2(pic.end.x - 120, pic.end.y - 13), "Battle %d of %d" % [mini(int(w.at) + 1, 6), FrontRun.RIVALS.size()], 108, 14, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT, 3)
	var x := r.position.x + 18.0
	var y := _body(Vector2(x, pic.end.y + 24), str(d.line), r.size.x - 36, 14, FrontArt.PAPER_WARM)
	var p := int(foe.power)
	var n := maxi(1, (w.who as Array).size())
	var pr := Rect2(r.position.x + 10, y + 1, r.size.x - 20, 64)
	FrontPlate.plate(self, pr, Color("#5e1f16"), FrontPlate.Rim.IRON, Color("#e0573c"))
	FrontArt.badge(self, FrontWarband.POWER_ICONS[p], pr.position + Vector2(29, 32), 19.0, Color("#e0573c"), Color("#ffc4ae"))
	_text(pr.position + Vector2(56, 22), "%s, every %d turns" % [FrontWarband.POWER_NAMES[p], FrontWarband.POWER_EVERY], pr.size.x - 66, 15, Color("#ffb39a"), HORIZONTAL_ALIGNMENT_LEFT, 3)
	var what := FrontWarband.power_text(p, n) if p != FrontWarband.Power.CROWN else "Borrows the other Warlords' powers in turn"
	var end := int(foe.last)
	var stand := "Last stand: %s" % (FrontWarband.POWER_NAMES[end] if end != p else "borrows their last stands too")
	_text(Vector2(x, pr.end.y + 22), stand, r.size.x - 36, 14, Color("#ffb39a"), HORIZONTAL_ALIGNMENT_LEFT, 3)
	if end != p:
		_body(Vector2(x, pr.end.y + 39), FrontWarband.power_text(end, n), r.size.x - 36, 12, FrontArt.PAPER_WARM)
	draw_string(FrontArt.body_font(), pr.position + Vector2(56, 38), what, HORIZONTAL_ALIGNMENT_LEFT, pr.size.x - 64, 13, FrontArt.PAPER)
	draw_string(FrontArt.body_font(), pr.position + Vector2(56, 53), "Deal %d damage together to break it" % int(foe.need), HORIZONTAL_ALIGNMENT_LEFT, pr.size.x - 64, 13, FrontArt.PAPER_WARM)
	var line := "Against %s: %d cards, plays %d a turn%s" % ["one hero" if n == 1 else "%d heroes" % n, int(foe.hand), int(foe.plays), ", units +%d Power" % int(foe.edge) if int(foe.edge) > 0 else (", units %d Power" % int(foe.edge) if int(foe.edge) < 0 else "")]
	_text(Vector2(x, r.end.y - 13), line, r.size.x - 36, FrontArt.fit_size(FrontArt.title_font(), line, r.size.x - 40, 14), FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 3)

func _draw_hero(h: Dictionary, r: Rect2) -> void:
	var col: Color = Player.COLORS[posmod(int(h.color), Player.COLORS.size())]
	var f := int(h.faction)
	_glass(r, col.lightened(0.1), FrontPlate.Rim.GOLD if bool(h.ready) else FrontPlate.Rim.IRON)
	var pic := Rect2(r.position + Vector2(6, 6), Vector2(r.size.x - 12, 90))
	_picture(pic, FrontWarHud.FACES[f])
	draw_rect(Rect2(pic.position.x, pic.end.y - 3, pic.size.x, 3), col)
	FrontPlate.crest(self, f, Vector2(r.end.x - 24, pic.end.y - 14), 15.0)
	var nm := str(h.name) + (" (you)" if int(h.id) == Net.local_id else "")
	_text(Vector2(r.position.x, pic.end.y + 22), nm, r.size.x, FrontArt.fit_size(FrontArt.title_font(), nm, r.size.x - 14, 16), col.lightened(0.45))
	_text(Vector2(r.position.x, pic.end.y + 40), "%s, %d cards" % [FrontCards.faction_name(f).capitalize(), int(h.cards)], r.size.x, 12, FrontCards.faction_light(f), HORIZONTAL_ALIGNMENT_CENTER, 3)
	if not bool(h.bot):
		_text(Vector2(r.position.x, r.end.y - 16), "Ready" if bool(h.ready) else "Choosing", r.size.x, 14, Color("#9dff8f") if bool(h.ready) else Color("#a8977a"))

func _hearts(w: Dictionary, at: Vector2) -> void:
	for i in range(int(w.max_lives)):
		FrontPlate.heart(self, at + Vector2(i * 28, 0), 11.5, i < int(w.lives))

func _relics(w: Dictionary, at: Vector2, room: float) -> void:
	var x := at.x
	if bool(w.warpath) or bool(w.supplies):
		var road := FrontWar.Road.WARPATH if bool(w.warpath) else FrontWar.Road.MUSTER
		x = _chip(Vector2(x, at.y), ROAD_MARKS[road], FrontWar.ROADS[road].name, Color("#ff9a7a") if bool(w.warpath) else FrontArt.GOLD_BRIGHT)
	for r: int in w.relics:
		if x > at.x + room - 120.0:
			break
		x = _chip(Vector2(x, at.y), RELIC_MARKS[r], FrontWarband.RELICS[r].name, FrontArt.SPECIAL_BRIGHT)

func _chip(at: Vector2, icon: String, s: String, col: Color) -> float:
	var w := FrontArt.title_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 48.0
	_glass(Rect2(at + Vector2(4, 0), Vector2(w - 4, 28)), FrontPlate.BRONZE.darkened(0.2))
	FrontArt.badge(self, icon, at + Vector2(16, 14), 16.0, col.darkened(0.15), col)
	_text(at + Vector2(38, 19), s, w, 13, col, HORIZONTAL_ALIGNMENT_LEFT, 3)
	return at.x + w + 8.0

func _draw_votes(w: Dictionary, s: Vector2) -> void:
	var road := _phase == FrontServer.Phase.ROAD
	var list: Array = w.roads if road else w.shrine
	var cw := 300.0
	var c := s.x * 0.5
	for i in range(list.size()):
		var d: Dictionary = (FrontWar.ROADS if road else FrontWarband.RELICS)[int(list[i])]
		var id := "vote%d" % i
		var enter := 1.0 - pow(1.0 - clampf((_t - 0.08 * i) / 0.35, 0.0, 1.0), 3.0)
		var r := Rect2(c + (i - (list.size() - 1) * 0.5) * (cw + 26.0) - cw * 0.5, 218.0 + 30.0 * (1.0 - enter), cw, 300)
		_spots[id] = r
		var hot := _focus == id
		var mine := int((w.votes as Dictionary).get(Net.local_id, -1)) == i
		if hot or mine:
			draw_texture_rect(FrontArt.fx("glow"), r.grow(70.0), false, Color(FrontArt.GOLD_BRIGHT, 0.30 if mine else 0.2))
			FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 1.0 if mine else 0.45))
		FrontPlate.plate(self, r, Color("#4a2f1c") if mine else (Color("#3a2820") if hot else FrontPlate.DARK), FrontPlate.Rim.STUDS if mine else (FrontPlate.Rim.GOLD if hot else FrontPlate.Rim.IRON))
		var ic := Vector2(r.get_center().x, r.position.y + 78)
		var tint := FrontArt.GOLD_BRIGHT if road else FrontArt.SPECIAL_BRIGHT
		draw_texture_rect(FrontArt.fx("glow"), Rect2(ic - Vector2.ONE * 90, Vector2.ONE * 180), false, Color(tint.darkened(0.3), 0.4))
		FrontArt.badge(self, (ROAD_MARKS if road else RELIC_MARKS)[int(list[i])], ic, 48.0, FrontArt.GOLD if road else FrontArt.SPECIAL, tint)
		_text(Vector2(r.position.x, r.position.y + 158), d.name, cw, 25, FrontArt.GOLD_BRIGHT if mine or hot else FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 6)
		_body(Vector2(r.position.x + 22, r.position.y + 184), d.text, cw - 44, 16, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER)
		# Who wants this one.
		var fans: Array = (w.who as Array).filter(func(h: Dictionary) -> bool: return int((w.votes as Dictionary).get(int(h.id), -1)) == i)
		for k in range(fans.size()):
			_face(fans[k], Vector2(r.get_center().x + (k - (fans.size() - 1) * 0.5) * 50.0, r.end.y - 30), 20.0)
		if fans.is_empty() and hot:
			_text(Vector2(r.position.x, r.end.y - 22), "Vote  [%d]" % (i + 1), cw, 15, FrontArt.GOLD_BRIGHT)
	_draw_party_strip(s.y - 140.0)
	_relics(w, Vector2(maxf(24.0, (s.x - ROW_W) * 0.5), s.y - 50.0), ROW_W)

func _face(h: Dictionary, at: Vector2, r: float) -> void:
	var col: Color = Player.COLORS[posmod(int(h.color), Player.COLORS.size())]
	FrontPlate.medal(self, at, r, col.darkened(0.15))
	_text(at + Vector2(-r, r * 0.42), str(h.name).left(1).to_upper(), r * 2.0, int(r * 1.1), FrontArt.PAPER)

## Everybody, and who is still thinking.
func _draw_party_strip(y: float) -> void:
	var w: Dictionary = game.war
	var who: Array = w.who
	var cw := 210.0
	for i in range(who.size()):
		var h: Dictionary = who[i]
		var at := Vector2(size.x * 0.5 + (i - (who.size() - 1) * 0.5) * cw - cw * 0.5 + 34.0, y + 34.0)
		_face(h, at, 21.0)
		_text(at + Vector2(30, -2), "You" if int(h.id) == Net.local_id else str(h.name), cw - 72, 15, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 3)
		var thinking: bool = bool(h.busy) if _phase == FrontServer.Phase.SPOILS else not (w.votes as Dictionary).has(int(h.id))
		var line := "Follows you" if bool(h.bot) else (("Choosing" + ".".repeat(1 + int(_t * 2.0) % 3)) if thinking else "Decided")
		_text(at + Vector2(30, 16), line, cw - 72, 12, Color("#a8977a") if thinking or bool(h.bot) else Color("#9dff8f"), HORIZONTAL_ALIGNMENT_LEFT, 2)
