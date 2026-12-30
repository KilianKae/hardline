class_name FrontScreen
extends Control
## What the campaign's screens between battles share: things to press as spots (id -> rect)
## for mouse, keys and pad alike, the hand-drawn header, and who is still being waited for.
## A screen draws itself every frame and lays out its spots while it does.

signal wants(what: String)   # "deck", "map", "part" (send a card home) or "back"; FrontCamp answers

const GOOD := Color("#9dff8f")
const BAD := Color("#ff9a7a")
const DIM := Color("#b3a184")

const MAP_ART := "res://assets/frontline/map/%s.webp"   # tools/gen_frontline_map.py

var game: Node
var _t := 0.0
## The light of each act on the painted scenes: evening, moon, the crown's violet.
const ACT_TONES := [Color.WHITE, Color(0.74, 0.88, 1.14), Color(0.92, 0.74, 1.04)]
const CALM := 0.25          # a page just opened: a second press was still meant for the last one
var _spots := {}
var _focus := ""
var _mouse := Vector2(-1, -1)
var _said := ""            # why the last press did nothing, for a moment
var _said_t := 0.0
static var _art := {}
static var _warm := {}     # asked for, not fetched yet
static var _stick := {}    # axis -> -1, 0, 1

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	visible = false

static func art(what: String) -> Texture2D:
	if not _art.has(what):
		var path := MAP_ART % what
		_art[what] = ResourceLoader.load_threaded_get(path) if _warm.has(what) else load(path)
		_warm.erase(what)
	return _art[what]

## Fetches every picture of the campaign in the background, so that no page stutters open.
static func warm() -> void:
	for what: String in ["sheet_0", "sheet_1", "sheet_2", "camp", "merchant", "shrine", "keeps", "stamps", "ring_stop", "ring_foe", "ring_elite", "ring_boss", "dish", "wax", "coin", "standard", "standard_cloth"]:
		if not _art.has(what) and not _warm.has(what) and ResourceLoader.load_threaded_request(MAP_ART % what) == OK:
			_warm[what] = true

static func clear_art() -> void:
	for what: String in _warm.keys():
		art(what)              # a picture still on its way must be taken before it can go
	_art.clear()

func war() -> Dictionary:
	return game.war

func who() -> Array:
	return war().get("who", [])

func me() -> Dictionary:
	for h: Dictionary in who():
		if int(h.id) == Net.local_id:
			return h
	return {}

func people() -> Array:
	return who().filter(func(h: Dictionary) -> bool: return not bool(h.bot))

func alone() -> bool:
	return who().size() <= 1

# --- Pressing things ---------------------------------------------------------------------------

## What a press on this spot does.
func _pressed(_id: String) -> void:
	pass

## Anything this screen's keys do beyond moving and pressing. True if it was used.
func _key(_event: InputEvent) -> bool:
	return false

func press(id: String) -> void:
	if not _spots.has(id):
		return
	if id in ["deck", "map", "part", "back"]:
		wants.emit(id)
	elif _t >= CALM:
		_pressed(id)

func say(why: String) -> void:
	_said = why
	_said_t = 2.6
	FrontSound.play("back")

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse = event.position
		var id := _at(_mouse)
		if id != "" and id != _focus:
			_focus = id
			FrontSound.play("hover", 0.0, 0.06)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id := _at(event.position)
		if id != "":
			_focus = id
			press(id)

func _at(p: Vector2) -> String:
	for id: String in _spots:
		if (_spots[id] as Rect2).has_point(p):
			return id
	return ""

func key(event: InputEvent) -> void:
	if _key(event):
		return
	if event is InputEventJoypadMotion and not _pushed(event):
		return
	for a: Array in [["ui_left", Vector2.LEFT], ["ui_right", Vector2.RIGHT], ["ui_up", Vector2.UP], ["ui_down", Vector2.DOWN]]:
		if event.is_action_pressed(a[0]):
			_move(a[1])
			return
	for a: Array in [["deck", KEY_D, JOY_BUTTON_Y], ["map", KEY_TAB, JOY_BUTTON_BACK], ["back", KEY_TAB, JOY_BUTTON_BACK], ["back", KEY_BACKSPACE, JOY_BUTTON_B]]:
		if _spots.has(a[0]) and (is_key(event, a[1]) or is_pad(event, a[2])):
			press(a[0])
			return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode >= KEY_1 and event.keycode <= KEY_9 and _spots.has("vote%d" % (event.keycode - KEY_1)):
		_focus = "vote%d" % (event.keycode - KEY_1)
		press(_focus)
	elif event.is_action_pressed("ui_accept") or is_key(event, KEY_SPACE):
		press(_focus)

static func is_key(event: InputEvent, code: Key) -> bool:
	return event is InputEventKey and event.pressed and not event.echo and event.keycode == code

static func is_pad(event: InputEvent, button: JoyButton) -> bool:
	return event is InputEventJoypadButton and event.pressed and event.button_index == button

## A stick reports every small move; only the one that takes it out of the middle counts, or
## one push would run across the whole screen.
static func _pushed(event: InputEventJoypadMotion) -> bool:
	var was := int(_stick.get(event.axis, 0))
	var now := int(signf(event.axis_value)) if absf(event.axis_value) > (0.35 if was != 0 else 0.5) else 0
	_stick[event.axis] = now
	return now != 0 and now != was

## Where keys and pad begin.
func _first_spot() -> String:
	return "" if _spots.is_empty() else str(_spots.keys()[0])

## The nearest spot that way.
func _move(way: Vector2) -> void:
	if not _spots.has(_focus):
		_focus = _first_spot()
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

## Called every frame while this page is in front.
func step(delta: float) -> void:
	_tick(delta)

func _tick(delta: float) -> void:
	_t += delta
	_said_t = maxf(0.0, _said_t - delta)
	queue_redraw()

# --- Drawing ---------------------------------------------------------------------------------------

func _text(at: Vector2, s: String, w: float, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, outline := 4, on: CanvasItem = self) -> void:
	FrontArt.text(on, FrontArt.title_font(), at, s, align, w, px, col, outline)

## One line that shrinks rather than being cut off.
func _line(at: Vector2, s: String, w: float, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, outline := 3) -> void:
	_text(at, s, w + 2.0, FrontArt.fit_size(FrontArt.title_font(), s, w, px), col, align, outline)

## Running text; returns the baseline after its last line.
func _body(at: Vector2, s: String, w: float, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, lines := 99) -> float:
	var y := at.y
	for l in _fit_lines(s, w, px, lines):
		draw_string(FrontArt.body_font(), Vector2(at.x, y), l[0], align, w + 2.0, l[1], col)
		y += float(l[1]) * 1.3
	return y

## [[line, size]]: smaller letters rather than more lines than there is room for.
static func _fit_lines(s: String, w: float, px: int, lines: int) -> Array:
	var size := px
	var out := FrontArt.wrap(FrontArt.body_font(), s, w, size)
	while out.size() > lines and size > 9:
		size -= 1
		out = FrontArt.wrap(FrontArt.body_font(), s, w, size)
	return out.map(func(l: String) -> Array: return [l, size])

func _glass(r: Rect2, edge: Color, rim := FrontPlate.Rim.IRON) -> void:
	FrontPlate.plate(self, r, FrontPlate.DARK, rim, edge)

func _glow(r: Rect2, col: Color) -> void:
	draw_texture_rect(FrontArt.fx("glow"), r, false, col)

## A painted scene over the whole screen, as large as it must be to leave no edge free.
## `up` lifts it, for what must be seen above the plates.
func _scene(what: String, tone := Color.WHITE, drift := 0.0, up := 0.0) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0b0809"))
	var t := art(what)
	if t == null:
		return
	var ts := t.get_size()
	var k := maxf(size.x / ts.x, size.y / ts.y) * (1.02 + drift) + 2.0 * up / ts.y
	draw_texture_rect(t, Rect2((size - ts * k) * 0.5 - Vector2(0, up), ts * k), false, tone * ACT_TONES[clampi(int(war().get("act", 0)), 0, 2)])

## Darkness that comes in from one side: letters above it can be read on any picture.
func _shade(r: Rect2, from: Color, to: Color, across := false) -> void:
	var a := from
	var b := to
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([a, b, b, a] if across else [a, a, b, b]))

func _picture(r: Rect2, card: int, tone := Color.WHITE, from := 0.25) -> void:
	var t := FrontArt.tex_card(card)
	if t == null:
		return
	var ts := t.get_size()
	if r.size.y / r.size.x <= ts.y / ts.x:
		var h := ts.x * r.size.y / r.size.x
		draw_texture_rect_region(t, r, Rect2(0, (ts.y - h) * from, ts.x, h), tone)
	else:
		var w := ts.y * r.size.x / r.size.y
		draw_texture_rect_region(t, r, Rect2((ts.x - w) * 0.5, 0, w, ts.y), tone)

## A card's picture cut round, for a medallion.
static func portrait(on: CanvasItem, c: Vector2, r: float, card: int, tone := Color.WHITE) -> void:
	var t := FrontArt.tex_card(card)
	if t == null:
		return
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in range(48):
		var d := Vector2.from_angle(TAU * i / 48.0)
		pts.append(c + d * r)
		uvs.append(Vector2(0.5, 0.42) + d * 0.40)
	on.draw_colored_polygon(pts, tone, uvs, t)

func _press_spot(id: String, r: Rect2, label: String, sub := "", base := Color("#6b3f16"), picked := false, px := 17) -> void:
	_spots[id] = r
	var hot := _focus == id
	var big := id in ["go", "yes"]
	if hot:
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 0.85))
	elif picked and not big:
		FrontPlate.glow(self, r, Color(1.0, 0.80, 0.36, 0.45))
	FrontPlate.plate(self, r, base.lightened(0.14) if hot else (base if picked else base.darkened(0.42)),
		FrontPlate.Rim.STUDS if big else (FrontPlate.Rim.GOLD if hot or picked else FrontPlate.Rim.IRON), FrontPlate.BRONZE.darkened(0.15))
	var f := FrontArt.title_font()
	var fs := FrontArt.fit_size(f, label, r.size.x - 20.0, px)
	var y := r.size.y * 0.5 + fs * 0.36 if sub == "" else r.size.y * 0.46
	_text(r.position + Vector2(0, y), label, r.size.x, fs, FrontArt.GOLD_BRIGHT if hot or picked and not big else FrontArt.PAPER)
	if sub != "":
		_text(r.position + Vector2(0, r.size.y - 11), sub, r.size.x, FrontArt.fit_size(f, sub, r.size.x - 16, 13), FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER, 3)

func _coin(c: Vector2, r: float, a := 1.0) -> void:
	draw_texture_rect(art("coin"), Rect2(c - Vector2.ONE * r * 1.12, Vector2.ONE * r * 2.24), false, Color(1, 1, 1, a))

## Coin and number; returns where it ends.
func _gold(at: Vector2, n: int, px := 22, col := FrontArt.GOLD_BRIGHT) -> float:
	_coin(at + Vector2(px * 0.5, 0), px * 0.55)
	_text(at + Vector2(px * 1.25, px * 0.35), str(n), 90, px, col, HORIZONTAL_ALIGNMENT_LEFT)
	return at.x + px * 1.25 + FrontArt.title_font().get_string_size(str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

func _hearts(at: Vector2, r := 11.5) -> float:
	var n := int(war().get("max_lives", 0))
	for i in range(n):
		FrontPlate.heart(self, at + Vector2(r + i * r * 2.4, 0), r, i < int(war().get("lives", 0)))
	return at.x + n * r * 2.4

func _chip(at: Vector2, icon: String, s: String, col: Color) -> float:
	var w := FrontArt.title_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 48.0
	_glass(Rect2(at + Vector2(4, 0), Vector2(w - 4, 28)), FrontPlate.BRONZE.darkened(0.2))
	FrontArt.badge(self, icon, at + Vector2(16, 14), 16.0, col.darkened(0.15), col)
	_text(at + Vector2(38, 19), s, w, 13, col, HORIZONTAL_ALIGNMENT_LEFT, 3)
	return at.x + w + 8.0

## What the warband carries, as small discs. The one under the pointer tells what it does.
func _relics(at: Vector2, r := 14.0) -> float:
	var x := at.x + r
	var w := war()
	var list: Array = []
	if bool(w.get("warpath", false)):
		list.append(["blades", "Warpath", "The next foe's units get +1 Power.", BAD])
	if bool(w.get("supplies", false)):
		list.append(["cards", "Supplies", "Every hero starts the next battle with 2 more cards.", FrontArt.GOLD_BRIGHT])
	for i: int in w.get("relics", []):
		list.append([FrontWarband.RELICS[i].icon, FrontWarband.RELICS[i].name, FrontWarband.RELICS[i].text, FrontArt.SPECIAL_BRIGHT])
	for e: Array in list:
		var c := Vector2(x, at.y)
		var hot := c.distance_to(_mouse) < r * 1.2
		FrontArt.badge(self, e[0], c, r * (1.12 if hot else 1.0), (e[3] as Color).darkened(0.2), e[3])
		if hot:
			_tip = [c, r, e[1], e[2], e[3]]
		x += r * 2.35
	return x

var _tip := []

## Drawn last, over everything else.
func _draw_tip() -> void:
	if _tip.is_empty():
		return
	var c: Vector2 = _tip[0]
	var w := 260.0
	var lines := FrontArt.wrap(FrontArt.body_font(), _tip[3], w - 28.0, 14)
	var h := 38.0 + lines.size() * 18.0
	var below := c.y < size.y * 0.5
	var r := Rect2(clampf(c.x - w * 0.5, 12.0, size.x - w - 12.0), c.y + float(_tip[1]) + 10.0 if below else c.y - float(_tip[1]) - 10.0 - h, w, h)
	_glass(r, FrontArt.GOLD_DARK, FrontPlate.Rim.GOLD)
	_line(r.position + Vector2(14, 23), _tip[2], w - 28.0, 16, _tip[4])
	_body(r.position + Vector2(14, 42), _tip[3], w - 28.0, 14, FrontArt.PAPER_WARM)
	_tip = []

## Title in the middle, lives and relics on the left, clock and the ways to look on the right.
func _header(title: String, sub: String, tools: Array = ["deck", "map"]) -> void:
	var c := size.x * 0.5
	var u := clampf(_t / 0.35, 0.0, 1.0)
	_shade(Rect2(0, 0, size.x, 118), Color(0.02, 0.012, 0.015, 0.86), Color(0.02, 0.012, 0.015, 0.0))
	_glow(Rect2(c - 420, -90, 840, 260), Color(FrontArt.GOLD.darkened(0.3), 0.30 * u))
	var x := _hearts(Vector2(24, 34))
	_relics(Vector2(x + 14.0, 34))
	var room := size.x - 2.0 * 330.0
	var px := FrontArt.fit_size(FrontArt.title_font(), title, room, 36)
	_text(Vector2(c - room * 0.5, 46), title, room, px, Color(FrontArt.GOLD_BRIGHT, u), HORIZONTAL_ALIGNMENT_CENTER, 9)
	if sub != "":
		_line(Vector2(c - 400, 72), sub, 800, 16, Color(FrontArt.PAPER_WARM, u), HORIZONTAL_ALIGNMENT_CENTER, 4)
	var rx := size.x - 20.0
	if game.timed and not bool(game.solo_table()) and float(game.phase_left) >= 0.0:
		_text(Vector2(rx - 44, 43), "%d" % int(ceilf(game.phase_left)), 44, 26, FrontArt.GOLD_BRIGHT if game.phase_left > 6.0 else BAD, HORIZONTAL_ALIGNMENT_RIGHT)
		FrontArt.icon(self, "hourglass", Vector2(rx - 58, 34), 13.0, FrontArt.PAPER_WARM)
		rx -= 84.0
	if tools.has("deck") and not (war().get("deck", []) as Array).is_empty():
		_tool("deck", Rect2(rx - 96, 17, 96, 34), "cards", "Deck", "D")
		rx -= 106.0
	if tools.has("back"):
		_tool("back", Rect2(rx - 106, 17, 106, 34), "map", "Back", "Tab")
	elif tools.has("map") and war().has("seed"):
		_tool("map", Rect2(rx - 96, 17, 96, 34), "map", "Map", "Tab")

func _tool(id: String, r: Rect2, icon: String, label: String, k: String) -> void:
	_spots[id] = r
	var hot := _focus == id
	if hot:
		FrontPlate.glow(self, r, Color(1.0, 0.82, 0.42, 0.7))
	FrontPlate.plate(self, r, Color("#4a3020") if hot else FrontPlate.DARK, FrontPlate.Rim.GOLD if hot else FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.2))
	FrontArt.icon(self, icon, r.position + Vector2(18, 17), 8.0, FrontArt.GOLD_BRIGHT)
	_text(r.position + Vector2(31, 23), label, 50, 15, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 3)
	_text(r.position + Vector2(0, 22), k, r.size.x - 9, 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 2)

static func face(on: CanvasItem, h: Dictionary, at: Vector2, r: float) -> void:
	var col := FrontArt.hero_color(int(h.faction), int(h.get("nth", 0)))
	FrontPlate.medal(on, at, r, col.darkened(0.15))
	FrontArt.text(on, FrontArt.title_font(), at + Vector2(-r, r * 0.42), str(h.name).left(1).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r * 1.1), FrontArt.PAPER)

## The people who still have to decide, me left out: "Waiting for Bram and Wren", or "".
func waiting_for(done: Callable) -> String:
	var names: Array = []
	for h: Dictionary in people():
		if int(h.id) != Net.local_id and not bool(done.call(h)):
			names.append(str(h.name))
	if names.is_empty():
		return ""
	return "Waiting for %s" % (names[0] if names.size() == 1 else "%s and %s" % [", ".join(names.slice(0, -1)), names[-1]])

func voted(h: Dictionary) -> bool:
	return (war().get("votes", {}) as Dictionary).has(int(h.id))

func my_vote() -> int:
	return int((war().get("votes", {}) as Dictionary).get(Net.local_id, -1))

func fans(i: int) -> Array:
	var votes: Dictionary = war().get("votes", {})
	return who().filter(func(h: Dictionary) -> bool: return int(votes.get(int(h.id), -1)) == i)

func _fans(i: int, c: Vector2, r := 17.0) -> void:
	var list := fans(i)
	if alone():
		return
	for k in range(list.size()):
		face(self, list[k], Vector2(c.x + (k - (list.size() - 1) * 0.5) * r * 2.4, c.y), r)

## Everybody, and who is still thinking. Nothing when there is nobody else.
func _party(y: float, done: Callable, busy := "Choosing", ready := "Decided") -> void:
	var all := who()
	if all.size() <= 1:
		return
	var cw := minf(210.0, (size.x - 40.0) / all.size())
	for i in range(all.size()):
		var h: Dictionary = all[i]
		var at := Vector2(size.x * 0.5 + (i - (all.size() - 1) * 0.5) * cw - cw * 0.5 + 34.0, y)
		face(self, h, at, 19.0)
		_line(at + Vector2(28, -2), "You" if int(h.id) == Net.local_id else str(h.name), cw - 68, 15, FrontArt.PAPER)
		var ok := bool(done.call(h))
		var line := "Follows you" if bool(h.bot) else (ready if ok else busy + ".".repeat(1 + int(_t * 2.0) % 3))
		_line(at + Vector2(28, 15), line, cw - 68, 13, GOOD if ok and not bool(h.bot) else DIM, HORIZONTAL_ALIGNMENT_LEFT, 2)

## The last press could not be done: why.
func _draw_said(y: float) -> void:
	if _said_t <= 0.0:
		return
	var a := clampf(_said_t / 0.4, 0.0, 1.0)
	var w := FrontArt.title_font().get_string_size(_said, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 48.0
	var r := Rect2(size.x * 0.5 - w * 0.5, y, w, 36)
	FrontPlate.plate(self, r, Color(0.24, 0.10, 0.08, a), FrontPlate.Rim.IRON, Color(BAD, a))
	_text(r.position + Vector2(0, 24), _said, w, 17, Color(1.0, 0.82, 0.74, a))
