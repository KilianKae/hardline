class_name VoteScreen
extends Control
## The map vote between matches (VOTE phase, 10 s): three maps that support
## the mode and fit the player count, plus Random. Click a card, press 1-4,
## or D-pad + A on a gamepad; you can change your mind until the end. Each
## card shows a minimap, the map's name, player range and theme, and the live
## tally with a dot in every voter's colour. Ticks each second (MatchLoop).
## Emotes show as a short line under the cards.

const MapList = preload("res://scripts/ui/map_list.gd")

const W := 1180.0
const CARD := Vector2(272, 330)
const GAP := 16.0
const THUMB := Vector2(244, 156)
const GOLD := Color("#ffd24a")
## Minimap thumbnails by map id (pixels per tile).
const THUMB_PX := 6
static var _thumbs := {}

var arena: Node
var _content: Control
var _title: Label
var _timer: Label
var _hint: Label
var _cards: Array[Button] = []
var _tallies: Array[Label] = []
var _pips: Array[Pips] = []
var _picks: Array[Label] = []
var _built_options := PackedStringArray()
var _feed: VBoxContainer
var _open := false
var _fade: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.025, 0.04, 0.8)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.size = Vector2(W, 560)
	add_child(_content)
	_title = _label("VOTE FOR THE NEXT MAP", 40, UiTheme.TEXT, 8)
	_title.add_theme_font_override("font", UiTheme.display_font())
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.size = Vector2(W, 52)
	_title.position = Vector2(0, 0)
	_timer = _label("", 20, UiTheme.ACCENT_2, 5)
	_timer.add_theme_font_override("font", UiTheme.bold_font())
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer.size = Vector2(W, 28)
	_timer.position = Vector2(0, 54)
	_hint = _label("", 16, UiTheme.MUTED, 3)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.size = Vector2(W, 24)
	_hint.position = Vector2(0, 96 + CARD.y + 18)
	_feed = VBoxContainer.new()
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed.size = Vector2(W, 60)
	_feed.position = Vector2(0, 96 + CARD.y + 46)
	_content.add_child(_feed)
	visible = false

func _label(text: String, size_px: int, color: Color, outline := 0) -> Label:
	var l := UiTheme.label(text, size_px, color, outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(l)
	return l

func is_open() -> bool:
	return _open

func open() -> void:
	_open = true
	visible = true
	refresh()
	modulate.a = 0.0
	if _fade != null:
		_fade.kill()
	_fade = create_tween().set_ignore_time_scale(true)
	_fade.tween_property(self, "modulate:a", 1.0, 0.2)
	if Pad.using_pad and not _cards.is_empty():
		_cards[0].grab_focus()

func close() -> void:
	if not _open:
		return
	_open = false
	for c in _cards:
		c.release_focus()
	if _fade != null:
		_fade.kill()
	_fade = create_tween().set_ignore_time_scale(true)
	_fade.tween_property(self, "modulate:a", 0.0, 0.2)
	_fade.tween_callback(func() -> void: visible = false)

## Options or tallies changed (VOTES, or our own click).
func refresh() -> void:
	var loop: Node = arena.get("loop")
	if loop == null:
		return
	var options: PackedStringArray = loop.get("options")
	if options != _built_options:
		_build(options)
	var votes: Dictionary = loop.get("votes")
	var mine: int = loop.get("my_vote")
	var players: Dictionary = arena.get("players")
	var counts := []
	counts.resize(_cards.size())
	counts.fill(0)
	var colors := []
	for i in range(_cards.size()):
		colors.append([])
	for id: int in votes:
		var o := int(votes[id])
		if o < 0 or o >= _cards.size():
			continue
		counts[o] = int(counts[o]) + 1
		var p: Player = players.get(id)
		(colors[o] as Array).append(p.color if p != null else UiTheme.MUTED)
	var best := 0
	for c: int in counts:
		best = maxi(best, c)
	var voters := maxi(1, players.size())
	for i in range(_cards.size()):
		var n: int = counts[i]
		_tallies[i].text = "%d vote%s" % [n, "" if n == 1 else "s"] if n > 0 else "no votes"
		_tallies[i].add_theme_color_override("font_color", GOLD if n > 0 and n == best else UiTheme.MUTED)
		_pips[i].colors = colors[i]
		_pips[i].share = float(n) / voters
		_pips[i].lead = n > 0 and n == best
		_pips[i].queue_redraw()
		_picks[i].visible = i == mine
		_style(_cards[i], i == mine)

func _build(options: PackedStringArray) -> void:
	for c in _cards:
		c.queue_free()
	_cards.clear()
	_tallies.clear()
	_pips.clear()
	_picks.clear()
	_built_options = options
	var n := options.size()
	var total := n * CARD.x + (n - 1) * GAP
	var x0 := (W - total) / 2.0
	for i in range(n):
		var b := _card(i, options[i])
		b.position = Vector2(x0 + i * (CARD.x + GAP), 96)
		_content.add_child(b)
		_cards.append(b)
	for i in range(n):
		var b := _cards[i]
		b.focus_neighbor_left = _cards[(i - 1 + n) % n].get_path()
		b.focus_neighbor_right = _cards[(i + 1) % n].get_path()
		b.focus_neighbor_top = b.get_path()
		b.focus_neighbor_bottom = b.get_path()
	var mode := str(arena.get("mode"))
	_hint.text = "%s  ·  %d players  ·  click a map or press 1-%d  ·  gamepad: D-pad + A" % [
		Settings.MODE_NAMES.get(mode, mode), (arena.get("players") as Dictionary).size(), n]

func _card(i: int, id: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = CARD
	b.size = CARD
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		arena.get("loop").call("vote", i))
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -16.0))
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 6)
	v.position = Vector2(14, 12)
	v.size = CARD - Vector2(28, 24)
	b.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	var key := PanelContainer.new()
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key.add_theme_stylebox_override("panel", UiTheme.box(Color("#2a303c"), Color("#4a5366"), 5, 1, 2))
	var kl := UiTheme.bold(str(i + 1), 16, UiTheme.TEXT)
	kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kl.custom_minimum_size = Vector2(14, 0)
	key.add_child(kl)
	top.add_child(key)
	var random := id == MatchFlow.RANDOM
	var info := {} if random else MapList.info(id)
	var title := UiTheme.display("RANDOM" if random else str(info.get("name", id)).to_upper(), 21, UiTheme.TEXT, 3)
	title.clip_text = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var thumb := TextureRect.new()
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.custom_minimum_size = THUMB
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture = null if random else thumbnail(id)
	v.add_child(thumb)
	if random:
		var q := UiTheme.display("?", 110, UiTheme.ACCENT_2, 8)
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		q.mouse_filter = Control.MOUSE_FILTER_IGNORE
		q.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		thumb.add_child(q)
	var sub_text := "Any map that fits" if random else "%s players  ·  %s" % [
		_players_text(info), _theme_of(id).capitalize()]
	var sub := UiTheme.label(sub_text, 15, UiTheme.MUTED)
	sub.clip_text = true
	v.add_child(sub)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	var tally := UiTheme.label("no votes", 18, UiTheme.MUTED)
	tally.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tally)
	_tallies.append(tally)
	var pick := UiTheme.bold("YOUR PICK", 14, GOLD, 3)
	pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pick.visible = false
	row.add_child(pick)
	_picks.append(pick)
	var pips := Pips.new()
	pips.custom_minimum_size = Vector2(0, 38)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(pips)
	_pips.append(pips)
	_style(b, false)
	return b

static func _players_text(info: Dictionary) -> String:
	var p := str(info.get("players", ""))
	return p if p != "" else "2-8"

static func _theme_of(id: String) -> String:
	var m := MapData.new()
	m._parse_meta(FileAccess.get_file_as_string(MapData.DIR + id + ".txt"))
	return m.theme

func _style(b: Button, voted: bool) -> void:
	var edge := GOLD if voted else UiTheme.PANEL_EDGE
	var bg := Color(0.16, 0.14, 0.07, 0.97) if voted else Color(0.075, 0.085, 0.115, 0.96)
	b.add_theme_stylebox_override("normal", UiTheme.box(bg, edge, 12, 3 if voted else 1, 0))
	b.add_theme_stylebox_override("hover", UiTheme.box(bg.lightened(0.06), GOLD if voted else UiTheme.ACCENT, 12, 3, 0))
	b.add_theme_stylebox_override("pressed", UiTheme.box(bg.lightened(0.1), GOLD, 12, 3, 0))
	b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, UiTheme.ACCENT_2.lightened(0.3), 12, 3, 0))

## A player emoted: one short line under the cards.
func emote(id: int, n: int) -> bool:
	if not _open:
		return false
	var p: Player = (arena.get("players") as Dictionary).get(id)
	if p == null:
		return false
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var icon := TextureRect.new()
	icon.texture = Emotes.texture(n)
	icon.custom_minimum_size = Vector2(30, 30)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(icon)
	row.add_child(UiTheme.label("%s: %s" % [p.player_name, Emotes.label(n)], 16, p.color.lerp(Color.WHITE, 0.3), 3))
	_feed.add_child(row)
	while _feed.get_child_count() > 2:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tw := row.create_tween()
	tw.tween_interval(Emotes.SHOW_TIME)
	tw.tween_property(row, "modulate:a", 0.0, 0.3)
	tw.tween_callback(row.queue_free)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if not _open or not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var k := (event as InputEventKey).physical_keycode
	var i := -1
	match k:
		KEY_1, KEY_KP_1: i = 0
		KEY_2, KEY_KP_2: i = 1
		KEY_3, KEY_KP_3: i = 2
		KEY_4, KEY_KP_4: i = 3
	if i >= 0 and i < _cards.size():
		Audio.flat("ui_click", -4.0)
		arena.get("loop").call("vote", i)
		if Pad.using_pad:
			_cards[i].grab_focus()

func _process(_delta: float) -> void:
	if not visible:
		return
	_content.position = ((size - Vector2(W, 560)) / 2.0).floor()
	var loop: Node = arena.get("loop")
	if loop != null and int(arena.get("phase")) == MatchServer.Phase.VOTE:
		var left := ceili(float(loop.get("phase_left")))
		_timer.text = "Voting ends in %d" % left
		_timer.add_theme_color_override("font_color", UiTheme.ACCENT if left <= 3 else UiTheme.ACCENT_2)
	if Pad.using_pad and _open and get_viewport().gui_get_focus_owner() == null and not _cards.is_empty():
		_cards[0].grab_focus()

## A small minimap of a map: walls, floor, low cover, pits, props, pads.
static func thumbnail(id: String) -> Texture2D:
	if _thumbs.has(id):
		return _thumbs[id]
	var path := MapData.DIR + id + ".txt"
	if not FileAccess.file_exists(path):
		return null
	var m := MapData.load_file(path)
	var theme: Dictionary = WorldBuilder.THEMES.get(m.theme, WorldBuilder.THEMES["foundry"])
	var px := THUMB_PX
	var img := Image.create(m.width * px, m.height * px, false, Image.FORMAT_RGBA8)
	var floor_c := Color(0.15, 0.16, 0.19).lerp(Color.html(theme.floor_tint), 0.12)
	var wall_c := Color.html(theme.edge).darkened(0.25)
	var low_c := Color.html(theme.low).lightened(0.15)
	var pit_c := Color(0.02, 0.02, 0.04)
	for y in range(m.height):
		for x in range(m.width):
			var code := m.tile_code(x, y)
			var c := floor_c
			match code:
				MapData.WALL: c = wall_c
				MapData.LOW: c = low_c
				MapData.PIT: c = pit_c
			img.fill_rect(Rect2i(x * px, y * px, px, px), c)
	for h: Dictionary in m.hills:
		for t: Vector2i in h.tiles:
			img.fill_rect(Rect2i(t.x * px, t.y * px, px, px), floor_c.lerp(Color("#ffd24a"), 0.25))
	var dot := func(pos: Vector2, color: Color, r: int) -> void:
		var t := m.tile_of(pos)
		var cx := t.x * px + px / 2
		var cy := t.y * px + px / 2
		img.fill_rect(Rect2i(cx - r, cy - r, r * 2, r * 2), color)
	for p: Array in m.props:
		dot.call(p[1], Color("#a8763a") if int(p[0]) == 0 else Color("#d8432f"), 2)
	for p: Array in m.pickups:
		dot.call(p[1], Color("#9fe870"), 1)
	for pos: Vector2 in m.power_pads:
		dot.call(pos, Color("#ff5ad0"), 2)
	for pos: Vector2 in m.teleporters:
		dot.call(pos, Color("#3ae0d8"), 2)
	for pos: Vector2 in m.landings:
		dot.call(pos, Color("#7dff6b"), 1)
	var tex := ImageTexture.create_from_image(img)
	_thumbs[id] = tex
	return tex

## Coloured dots, one per voter, and a bar with the option's share of the
## players.
class Pips extends Control:
	var colors: Array = []
	var share := 0.0
	var lead := false

	func _draw() -> void:
		var r := 8.0
		for i in range(colors.size()):
			var c := Vector2(r + 2 + i * (r * 2 + 6), 11.0)
			draw_circle(c, r + 1.5, Color(0, 0, 0, 0.7))
			draw_circle(c, r, colors[i])
		var bar := Rect2(0, size.y - 7.0, size.x, 6.0)
		draw_rect(bar, Color(1, 1, 1, 0.07))
		if share > 0.0:
			var fill := Rect2(bar.position, Vector2(bar.size.x * clampf(share, 0.0, 1.0), bar.size.y))
			draw_rect(fill, VoteScreen.GOLD if lead else UiTheme.ACCENT_2.darkened(0.2))
