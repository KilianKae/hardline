class_name FrontStops
extends FrontScreen
## What waits at the stops that are no battle: a night at the campfire, the merchant's stall,
## an event, and the choice of a relic at a shrine. Each is a painted scene with a few things
## to choose from; the host decides what comes of it.

const P := FrontServer.Phase

var phase := -1
var _look := 0             # the ware last pointed at
var _pic := ColorRect.new()
var _own := FrontRun.new()       # my deck, to ask what a card would do for it

func _init() -> void:
	super()
	_pic.show_behind_parent = true
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic.visible = false
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/front_picture.gdshader")
	_pic.material = m
	add_child(_pic)

func opened(p_phase: int) -> void:
	phase = p_phase
	_t = 0.0
	_said_t = 0.0
	_focus = {P.REST: "rest0", P.MARKET: "buy0"}.get(phase, "vote0")
	if phase == P.REST:
		FrontSound.play("fire")
	elif phase == P.EVENT:
		FrontSound.play("page")

func step(delta: float) -> void:
	_tick(delta)

func chose(h: Dictionary) -> bool:
	return bool(h.get("chose", false))

func stop() -> Dictionary:
	return {} if int(war().get("here", -1)) < 0 else FrontCampaign.act_map(int(war().seed), int(war().act))[int(war().here)]

## The words for one hero, where nobody else is there.
func _told(text: String) -> String:
	return FrontCampaign.lone(text) if alone() else text

# --- Pressing things ---------------------------------------------------------------------------------

func _pressed(id: String) -> void:
	if id == "take":
		_pressed("buy%d" % _look)
	elif id == "leave":
		FrontSound.play("confirm")
		game.ask(FrontWarServer.Ask.LEAVE)
	elif id.begins_with("rest"):
		var i := id.trim_prefix("rest").to_int()
		var why := _rest_why(i)
		if why != "":
			say(why)
			return
		FrontSound.play("pick")
		game.ask(FrontWarServer.Ask.REST, i)
	elif id.begins_with("buy"):
		var i := id.trim_prefix("buy").to_int()
		var why := _buy_why(_items()[i])
		if why != "":
			say(why)
			return
		FrontSound.play("coin")
		game.ask(FrontWarServer.Ask.BUY, i)
	elif id.begins_with("vote"):
		var i := id.trim_prefix("vote").to_int()
		if phase == P.EVENT and not _can(i):
			say(_event_why(i))
			return
		FrontSound.play("pick")
		game.ask(FrontWarServer.Ask.VOTE, i, phase)

func _draw() -> void:
	_spots.clear()
	_pic.visible = phase == P.EVENT
	if war().is_empty():
		return
	match phase:
		P.REST: _draw_rest()
		P.MARKET: _draw_market()
		P.EVENT: _draw_event()
		P.SHRINE: _draw_shrine()
	_draw_said(size.y - 122.0)
	_draw_tip()

## A tall plate to choose, with its symbol on top.
func _choice(id: String, r: Rect2, icon: String, title: String, text: String, tint: Color, mine: bool, why := "") -> void:
	_spots[id] = r
	var hot := _focus == id
	var off := why != ""
	# Once something is chosen it alone shines; what is pointed at only gets the gold edge.
	var chosen := my_vote() >= 0 or phase == P.REST and int(war().get("camp", -1)) >= 0
	if mine or hot and not chosen:
		if not off:
			_glow(r.grow(60.0), Color(FrontArt.GOLD_BRIGHT, 0.30 if mine else 0.20))
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 1.0 if mine else (0.3 if off else 0.6)))
	FrontPlate.plate(self, r, Color("#4a2f1c") if mine else (Color("#3a2820") if hot and not off else FrontPlate.DARK), FrontPlate.Rim.STUDS if mine else (FrontPlate.Rim.GOLD if hot and not off else FrontPlate.Rim.IRON), FrontPlate.BRONZE.darkened(0.45 if off else 0.0))
	var k := 0.45 if off else 1.0
	var ic := Vector2(r.get_center().x, r.position.y + 55)
	_glow(Rect2(ic - Vector2.ONE * 80, Vector2.ONE * 160), Color(tint.darkened(0.3), 0.45 * k))
	FrontArt.badge(self, icon, ic, 35.0, Color(tint.darkened(0.25), k), Color(tint.lightened(0.25), k))
	_line(Vector2(r.position.x + 14, r.position.y + 120), title, r.size.x - 28, 24, Color(FrontArt.GOLD_BRIGHT if (mine or hot) and not off else FrontArt.PAPER, maxf(k, 0.7)), HORIZONTAL_ALIGNMENT_CENTER, 6)
	_body(Vector2(r.position.x + 20, r.position.y + 146), text, r.size.x - 40, 16, Color(FrontArt.PAPER_WARM, maxf(k, 0.7)), HORIZONTAL_ALIGNMENT_CENTER, 3)
	if off:
		_line(Vector2(r.position.x + 14, r.end.y - 16), why, r.size.x - 28, 14, BAD, HORIZONTAL_ALIGNMENT_CENTER)

func _enter(i: int) -> float:
	return 26.0 * pow(1.0 - clampf((_t - 0.07 * i) / 0.35, 0.0, 1.0), 3.0)

# --- The campfire ----------------------------------------------------------------------------------------

func _rest_why(i: int) -> String:
	if i == FrontWar.Camp.PART and (war().deck as Array).size() - int(war().get("drops", 0)) <= FrontWar.MIN_DECK:
		return "Your deck needs its %d cards" % FrontWar.MIN_DECK
	return ""

func _draw_rest() -> void:
	_scene("camp", Color.WHITE, 0.004 * sin(_t * 0.4), 78.0)
	# The fire breathes.
	var fire := Vector2(size.x * 0.5, size.y * 0.55)
	_glow(Rect2(fire - Vector2(420, 300), Vector2(840, 600)), Color(1.0, 0.45, 0.12, 0.17 + 0.05 * sin(_t * 7.0) + 0.03 * sin(_t * 17.3)))
	for i in range(26):
		var k := fposmod(_t * (0.16 + 0.08 * fposmod(i * 0.37, 1.0)) + i * 0.173, 1.0)
		var at := fire + Vector2(sin(_t * 1.3 + i * 2.1) * (10.0 + 40.0 * k) + (fposmod(i * 0.618, 1.0) - 0.5) * 50.0, -70.0 - k * 250.0)
		draw_circle(at, 1.9 * (1.0 - k) + 0.4, Color(Color(1.0, 0.95, 0.72).lerp(Color(1.0, 0.55, 0.18), minf(1.0, k * 1.8)), 0.9 * (1.0 - k) * minf(1.0, k * 6.0)), true, -1.0, true)
	_shade(Rect2(0, size.y * 0.52, size.x, size.y * 0.48), Color(0.02, 0.01, 0.01, 0.0), Color(0.02, 0.01, 0.01, 0.88))
	var mine := int(war().get("camp", -1))
	var settled := bool(war().get("cleared", false))
	var many := people().size() > 1
	_header("The campfire", "The night is over" if settled else ("One night. Everyone chooses for themselves." if many else "One night. How will you spend it?"))
	var y := size.y - (322.0 if not alone() else 262.0)
	if settled:
		_draw_parting(y + 70.0)
	else:
		var w := 316.0
		var all := who().size()
		var full := int(war().lives) >= int(war().max_lives)
		var texts := ["A lost life returns." if all <= 1 else "A lost life returns if at least half of you rest.", FrontWar.CAMPS[1].text, "Send a card home. It leaves your deck for good."]
		if full:
			texts[0] = "All your lives are full. There is nothing to win back."
		for i in range(FrontWar.CAMPS.size()):
			var c: Dictionary = FrontWar.CAMPS[i]
			var r := Rect2(size.x * 0.5 + (i - 1) * (w + 22.0) - w * 0.5, y + _enter(i), w, 216)
			_choice("rest%d" % i, r, str(c.icon), str(c.name), texts[i], [Color("#ff8a6a"), Color("#8fe39e"), Color("#ffd58a")][i], mine == i, _rest_why(i))
			# What the others chose, where the host tells.
			var there := who().filter(func(h: Dictionary) -> bool: return int(h.get("camp", -1)) == i)
			if many and _rest_why(i) == "":
				for k in range(there.size()):
					face(self, there[k], Vector2(r.get_center().x + (k - (there.size() - 1) * 0.5) * 40.0, r.end.y - 24), 15.0)
			elif mine != i and _focus == "rest%d" % i and _rest_why(i) == "":
				_line(Vector2(r.position.x, r.end.y - 18), "Choose", w, 15, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_foot(chose, mine >= 0)

func _draw_parting(y: float) -> void:
	var c := size.x * 0.5
	if int(war().get("drops", 0)) > 0 and not chose(me()):
		_text(Vector2(c - 400, y), "One of your cards goes home tonight", 800, 24, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 6)
		_press_spot("part", Rect2(c - 260, y + 28, 250, 56), "Choose the card", "", FrontPlate.BURNISHED, true, 20)
		_press_spot("leave", Rect2(c + 10, y + 28, 250, 56), "Keep them all", "", Color("#4a3a30"), false, 18)
	else:
		var wait := waiting_for(chose)
		_text(Vector2(c - 400, y + 30), wait if wait != "" else "You break camp", 800, 24, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 6)

## Everybody at the bottom; under it, who is still being waited for once I am done.
func _foot(done: Callable, i_am: bool, busy := "Choosing") -> void:
	if alone():
		return
	_party(size.y - 62.0, done, busy)
	var wait := waiting_for(done)
	if i_am and wait != "" and not (phase == P.REST and bool(war().cleared)):
		_line(Vector2(size.x * 0.5 - 400, size.y - 14), wait + ". You can still change your mind." if phase != P.MARKET else wait, 800, 15, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER)

# --- The merchant ------------------------------------------------------------------------------------------

func _items() -> Array:
	return (war().get("stall", {}) as Dictionary).get("items", [])

func _buy_why(it: Dictionary) -> String:
	if bool(it.sold):
		return "Sold"
	if str(it.kind) == "card" and int(it.id) >= FrontCards.UP and _own.copies(int(it.id)) == 0:
		return "You have none left"
	if str(it.kind) == "drop" and (war().deck as Array).size() - int(war().get("drops", 0)) <= FrontWar.MIN_DECK:
		return "Your deck needs its %d cards" % FrontWar.MIN_DECK
	if str(it.kind) == "life" and int(war().lives) >= int(war().max_lives):
		return "All your lives are full"
	var short := int(it.price) - int(war().gold)
	return "You need %d more gold" % short if short > 0 else ""

## [name, what it does] of something on the counter.
func _ware(it: Dictionary) -> Array:
	match str(it.kind):
		"relic":
			var r: Dictionary = FrontWarband.RELICS[int(it.id)]
			return [r.name, _told(r.text) + ("" if alone() else " It serves the whole warband.")]
		"life": return ["A lost life", "Win back a lost life." if alone() else "The warband wins back a lost life."]
		"drop": return ["Farewell", "Send a card of your choice home. It leaves your deck for good."]
	var id := int(it.id)
	var n := _own.copies(id)
	var d := FrontCards.get_card(id)
	if id >= FrontCards.UP:
		return [d.name, "Upgrades every %s in your deck (%d)." % [FrontCards.get_card(FrontCards.base(id)).name, n]]
	return [d.name, "%s joins your deck." % d.name if n == 1 else "%d of them join your deck." % n]

func _draw_market() -> void:
	_own.deck.assign(war().get("deck", []))
	_scene("merchant")
	_shade(Rect2(0, size.y * 0.30, size.x, size.y * 0.70), Color(0.02, 0.01, 0.01, 0.0), Color(0.02, 0.01, 0.01, 0.90))
	var gone := chose(me())
	_header("The merchant", "Everything has a price, and it is written on it")
	var list := _items()
	var wares := FrontFaces.cards
	var pitch := minf(188.0, (size.x - 60.0) / maxf(1.0, list.size()))
	var w := minf(158.0, pitch - 16.0)
	var h := w * FrontArt.CARD_H / FrontArt.CARD_W
	var top := size.y - 494.0
	if _focus.begins_with("buy"):
		_look = _focus.trim_prefix("buy").to_int()
	var look := _look if _focus.begins_with("buy") or _focus == "take" else -1
	for i in range(list.size()):
		var it: Dictionary = list[i]
		var why := _buy_why(it)
		var sold := bool(it.sold)
		var hot := i == look and not gone      # the one chosen stands out by height, light and frame
		var c := size.x * 0.5 + (i - (list.size() - 1) * 0.5) * pitch
		var r := Rect2(c - w * 0.5, top + _enter(i) - (16.0 if hot else 0.0), w, h)
		if not gone:
			_spots["buy%d" % i] = Rect2(r.position.x, top + _enter(i), w, h + 46.0)
		draw_texture_rect(FrontArt.fx("glow"), Rect2(r.position.x - 24, r.end.y - 26, w + 48, 56), false, Color(0, 0, 0, 0.8))
		if hot:
			_glow(r.grow(64.0), Color(FrontArt.GOLD_BRIGHT, 0.42))
			FrontPlate.glow(self, r.grow(5.0), Color(1.0, 0.82, 0.42))
		var tone := Color(0.34, 0.32, 0.32) if sold else (Color.WHITE if hot else (Color(0.55, 0.52, 0.51) if why != "" else Color(0.84, 0.82, 0.81)))
		if str(it.kind) == "card" and wares.has(int(it.id)):
			draw_texture_rect(wares[int(it.id)], r, false, tone)
			if int(it.id) >= FrontCards.UP and not sold:
				FrontArt.badge(self, "up", Vector2(r.end.x - 6, r.get_center().y + 8), 13.0, Color("#3fae5e"), Color("#b6ffc6"))
		else:
			_draw_ware(r, it, tone)
		if hot:
			FrontPlate.frame(self, r.grow(6.0), FrontPlate.Rim.STUDS)
		# The price on its tag.
		var tag := Rect2(c - 47, top + _enter(i) + h + 10, 94, 32)
		if sold:
			draw_set_transform(r.get_center(), -0.22)
			var band := w * 0.5 + 8.0
			draw_rect(Rect2(-band, -15, band * 2.0, 34), Color(0, 0, 0, 0.45))
			draw_rect(Rect2(-band, -19, band * 2.0, 36), Color("#8a2416"))
			for ly: float in [-15.5, 13.5]:
				draw_line(Vector2(-band, ly), Vector2(band, ly), Color(1.0, 0.85, 0.5, 0.6), 1.2, true)
			_text(Vector2(-band, 8), "Sold", band * 2.0, 24, FrontArt.PAPER)
			draw_set_transform(Vector2.ZERO)
		else:
			FrontPlate.plate(self, tag, Color("#5a3a1c") if why == "" else Color("#2c2120"), FrontPlate.Rim.IRON)
			var s := str(int(it.price))
			var tw := FrontArt.title_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 25.0
			_gold(Vector2(c - tw * 0.5, tag.get_center().y), int(it.price), 20, FrontArt.GOLD_BRIGHT if int(war().gold) >= int(it.price) else BAD)
	# What the one pointed at does, and why not.
	var py := size.y - 190.0
	var half := maxf(330.0, (pitch * list.size() - 16.0) * 0.5)
	var plate := Rect2(size.x * 0.5 - half, py, half * 2.0, 62)
	if gone:
		var wait := waiting_for(chose)
		_line(Vector2(size.x * 0.5 - 330, py + 38), wait if wait != "" else "You march on", 660, 22, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	elif look >= 0 and look < list.size():
		var what := _ware(list[look])
		var why := _buy_why(list[look])
		_glass(plate, FrontArt.GOLD_DARK)
		# It hangs from the ware it speaks of.
		var tip := Vector2(size.x * 0.5 + (look - (list.size() - 1) * 0.5) * pitch, py - 9.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(13, 13), tip + Vector2(-13, 13)]), FrontArt.GOLD_BRIGHT)
		_line(plate.position + Vector2(18, 25), str(what[0]), plate.size.x * 0.55, 18, FrontArt.GOLD_BRIGHT)
		if why != "":
			_line(plate.position + Vector2(plate.size.x * 0.6, 25), why, plate.size.x * 0.4 - 18, 16, BAD, HORIZONTAL_ALIGNMENT_RIGHT)
		_body(plate.position + Vector2(18, 48), str(what[1]) if not bool(list[look].sold) else "Already packed and gone.", plate.size.x - (36 if why != "" else 196), 15, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 1)
		if why == "":
			_press_spot("take", Rect2(plate.end.x - 166, plate.position.y + 9, 156, 44), "Buy for %d" % int(list[look].price), "", FrontPlate.BURNISHED, true, 18)
	# My purse, and the way out.
	var by := size.y - (112.0 if not alone() else 96.0)
	var end := _gold(Vector2(size.x * 0.5 - 326, by + 25), int(war().gold), 27)
	_line(Vector2(end + 9, by + 34), "gold to spend", 110, 16, FrontArt.PAPER_WARM)
	if not gone:
		if int(war().get("drops", 0)) > 0:
			_press_spot("part", Rect2(size.x * 0.5 - 125, by, 250, 50), "Send a card home", "", Color("#6b3f16"), true, 17)
		_press_spot("leave", Rect2(size.x * 0.5 + 140, by, 190, 50), "March on", "", FrontPlate.BURNISHED if not range(list.size()).any(func(i: int) -> bool: return _buy_why(list[i]) == "") else Color("#4a3a30"), true, 20)
	if not alone():
		_party(size.y - 34.0, chose, "At the stall", "Done")

## A relic, a life or a farewell: a plate as large as a card.
func _draw_ware(r: Rect2, it: Dictionary, tone: Color) -> void:
	var tint: Color = {"relic": FrontArt.SPECIAL_BRIGHT, "life": Color("#ff9a8a"), "drop": Color("#ffd58a")}.get(str(it.kind), FrontArt.PAPER)
	var icon := "heart" if str(it.kind) == "life" else "cards"
	if str(it.kind) == "relic":
		icon = str(FrontWarband.RELICS[int(it.id)].icon)
	var what := _ware(it)
	FrontPlate.plate(self, r, (Color("#3b2a4a") if str(it.kind) == "relic" else Color("#4a2c22")) * tone, FrontPlate.Rim.IRON, (tint * tone).darkened(0.35))
	var c := Vector2(r.get_center().x, r.position.y + r.size.y * 0.29)
	_glow(Rect2(c - Vector2.ONE * 74, Vector2.ONE * 148), Color(tint.darkened(0.35), 0.5 * tone.r))
	FrontArt.badge(self, icon, c, r.size.x * 0.22, (tint * tone).darkened(0.25), tint * tone)
	_line(Vector2(r.position.x + 9, r.position.y + r.size.y * 0.60), str(what[0]), r.size.x - 18, 17, (FrontArt.PAPER * tone), HORIZONTAL_ALIGNMENT_CENTER, 4)
	var short: String = {"life": "Win back a life", "drop": "Remove a card"}.get(str(it.kind), "")
	if str(it.kind) == "relic":
		short = _told(FrontWarband.RELICS[int(it.id)].text)
	_body(Vector2(r.position.x + 10, r.position.y + r.size.y * 0.71), short, r.size.x - 20, 13, FrontArt.PAPER_WARM * tone, HORIZONTAL_ALIGNMENT_CENTER, 4)

# --- Events ---------------------------------------------------------------------------------------------------

func _can(i: int) -> bool:
	var can: Array = war().get("can", [])
	return i >= can.size() or bool(can[i])

## Why the warband cannot do this, in words.
func _event_why(i: int) -> String:
	return _bar(FrontCampaign.EVENTS[int(war().tale)].options[i].do)

func _bar(what: Dictionary) -> String:
	if int(what.get("gold", 0)) < 0:
		for h: Dictionary in who():
			if int(h.get("gold", 0)) + int(what.gold) < 0:
				return "%s only %d gold" % ["You have" if int(h.id) == Net.local_id else "%s has" % h.name, int(h.gold)]
	if int(what.get("life", 0)) > 0 and int(war().lives) >= int(war().max_lives):
		return "All your lives are full"
	if int(what.get("life", 0)) < 0 and int(war().lives) <= 1:
		return "It would be your last life"
	if what.has("lose_relic") and (war().relics as Array).is_empty():
		return "You carry no relic"
	if (what.has("relic") or what.has("shrine")) and (war().relics as Array).size() >= FrontWarband.RELICS.size():
		return "You carry every relic"
	for d: Dictionary in what.get("odds", []):
		var why := _bar(d)
		if why != "":
			return why
	return "Not now"

func _draw_event() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.045, 0.03, 0.035, 0.0))
	var tale := int(war().get("tale", -1))
	if tale < 0:
		_pic.visible = false
		return
	var e: Dictionary = FrontCampaign.EVENTS[tale]
	var wide := minf(1240.0, size.x - 80.0)
	var left := (size.x - wide) * 0.5
	var side := minf(440.0 if not alone() else 520.0, size.y - (260.0 if not alone() else 200.0))
	var pic := Rect2(left, 116, side, side + 8.0)
	_pic.position = pic.position
	_pic.size = pic.size
	var m := _pic.material as ShaderMaterial
	m.set_shader_parameter("art", FrontArt.tex_card(int(e.card)))
	m.set_shader_parameter("px", pic.size)
	# The room around the picture takes its light from it.
	var room: Array = [Rect2(0, 0, size.x, pic.position.y), Rect2(0, pic.end.y, size.x, size.y - pic.end.y), Rect2(0, pic.position.y, pic.position.x, pic.size.y), Rect2(pic.end.x, pic.position.y, size.x - pic.end.x, pic.size.y)]
	var t := FrontArt.tex_card(int(e.card))
	for q: Rect2 in room:
		var ts := t.get_size()
		var k := ts.x / size.x
		draw_texture_rect_region(t, q, Rect2(q.position * k + Vector2(0, ts.y * 0.2), q.size * k), Color(0.20, 0.17, 0.17))
	FrontPlate.glow(self, pic.grow(4.0), Color(0.0, 0.0, 0.0, 0.9))
	FrontPlate.frame(self, pic.grow(6.0), FrontPlate.Rim.STUDS)
	_header(str(e.title), "")
	var x := pic.end.x + 44.0
	var w := left + wide - x
	var y := 150.0
	for l in FrontArt.wrap(FrontArt.body_font(), str(e.text), w, 23):
		FrontArt.text(self, FrontArt.body_font(), Vector2(x, y), l, HORIZONTAL_ALIGNMENT_LEFT, w + 4, 23, FrontArt.PAPER, 4)
		y += 31.0
	FrontPlate.rule(self, Vector2(x + 4, y - 6), Vector2(x + w, y - 6), 0.8)
	y += 14.0
	var list: Array = e.options
	var h := minf(104.0, (pic.end.y + 6.0 - y - 14.0 * (list.size() - 1)) / list.size())
	for i in range(list.size()):
		_draw_option(i, list[i], Rect2(x, y + i * (h + 14.0) + _enter(i), w, h))
	_foot(voted, my_vote() >= 0)

func _draw_option(i: int, o: Dictionary, r: Rect2) -> void:
	var id := "vote%d" % i
	_spots[id] = r
	var can := _can(i)
	var hot := _focus == id
	var mine := my_vote() == i
	if (hot and can) or mine:
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 1.0 if mine else 0.7))
	FrontPlate.plate(self, r, Color("#5e3a1c") if mine else (Color("#4a2f1c") if hot and can else (Color("#33231c") if can else Color("#1d1718"))),
		FrontPlate.Rim.STUDS if mine else (FrontPlate.Rim.GOLD if hot and can else FrontPlate.Rim.IRON), FrontPlate.BRONZE.darkened(0.1 if can else 0.55))
	var c := Vector2(r.position.x + 34, r.get_center().y)
	FrontPlate.medal(self, c, 16.0, Color("#2a1a10") if can else Color("#1c1716"), Color.WHITE if can else Color(0.45, 0.43, 0.42))
	_text(c + Vector2(-16, 6.5), str(i + 1), 32, 18, FrontArt.GOLD_BRIGHT if can else Color("#7d7263"), HORIZONTAL_ALIGNMENT_CENTER, 3)
	var list := fans(i) if not alone() else []
	var room := r.size.x - 82.0 - (list.size() * 36.0 + 8.0 if not list.is_empty() else 0.0)
	var lines := FrontArt.wrap(FrontArt.body_font(), _told(o.text), room, 16).size()
	var y := r.get_center().y - 5.0 - (10.0 if lines > 1 else 0.0)
	var why := "" if can else _event_why(i)
	var lw := FrontArt.title_font().get_string_size(str(o.label), HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
	_line(Vector2(r.position.x + 64, y), str(o.label), room, 21, (FrontArt.GOLD_BRIGHT if hot or mine else FrontArt.PAPER) if can else Color("#8f836f"))
	if why != "":
		_line(Vector2(r.position.x + 64 + lw + 16, y), why, room - lw - 16, 15, BAD, HORIZONTAL_ALIGNMENT_RIGHT)
	_body(Vector2(r.position.x + 64, y + 23), _told(o.text), room, 16, FrontArt.PAPER_WARM if can else Color("#857a6b"), HORIZONTAL_ALIGNMENT_LEFT, 2)
	for k in range(list.size()):
		face(self, list[k], Vector2(r.end.x - 28.0 - k * 36.0, r.get_center().y), 15.0)

# --- The shrine ---------------------------------------------------------------------------------------------------

func _draw_shrine() -> void:
	_scene("shrine", Color.WHITE, 0.0, 40.0)
	var heart := Vector2(size.x * 0.5, size.y * 0.41)
	_glow(Rect2(heart - Vector2(340, 300), Vector2(680, 600)), Color(0.55, 0.35, 1.0, 0.13 + 0.05 * sin(_t * 1.7)))
	_shade(Rect2(0, size.y * 0.5, size.x, size.y * 0.5), Color(0.02, 0.01, 0.03, 0.0), Color(0.02, 0.01, 0.03, 0.88))
	var won := FrontCampaign.is_battle(int(stop().get("kind", -1)))
	var title := "Spoils of the victory" if won else "The shrine's gift"
	_header(title, "Choose one relic. It serves you to the end of the war." if alone() else "Choose one relic together. It serves the whole warband to the end.")
	var list: Array = war().get("shrine", [])
	var w := 306.0
	for i in range(list.size()):
		var d: Dictionary = FrontWarband.RELICS[int(list[i])]
		var r := Rect2(size.x * 0.5 + (i - (list.size() - 1) * 0.5) * (w + 24.0) - w * 0.5, size.y - (330.0 if not alone() else 276.0) + _enter(i), w, 226)
		_choice("vote%d" % i, r, str(d.icon), str(d.name), _told(d.text), Color("#b48cff"), my_vote() == i)
		if not fans(i).is_empty() and not alone():
			_fans(i, Vector2(r.get_center().x, r.end.y - 26), 16.0)
		elif _focus == "vote%d" % i:
			_line(Vector2(r.position.x, r.end.y - 20), "Take it" if people().size() <= 1 else "Vote for it", w, 16, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_foot(voted, my_vote() >= 0)
