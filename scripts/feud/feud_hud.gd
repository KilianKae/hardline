class_name FeudHud
extends CanvasLayer
## Feudline's screen: stores top left, clock, idle builders and menu on top, the map bottom left,
## beside it who is selected and a grid of what they can do, first steps and alerts, the pause menu
## and the result. Whatever has a "tip" is explained in one panel (_refresh_tip) as soon as the mouse is on it.
## Marks over soldiers (health, from far off their kind) are drawn by `marks`. The game
## (feudline.gd) does the work; the signs are in feud_icons.gd.

const D = preload("res://scripts/feud/feud_data.gd")
const Icons = preload("res://scripts/feud/feud_icons.gd")
const IRON := Color("#a9c3dc")
const FOOD := Color("#f0c25a")
const GOOD := Color("#8fe07a")
const BAD := Color("#ff6a57")
const GOLD := Color("#e8c37a")
const LOOP := Color("#7fd0f5")   # what repeats
const TEXT := Color("#f3ecdf")
const MUTED := Color("#b9ae9b")
const DIM := Color("#877c6b")
const KINDS := [Color("#8fe07a"), Color("#ffb454"), Color("#6fc3ff"), Color("#ff8fa3"), Color("#d9a8ff"), Color("#f4ec7a")]   # the kinds on a drawn line
const PANEL := Color(0.066, 0.056, 0.047, 0.93)
const SLOT := Color(0.145, 0.121, 0.096, 1.0)
const EDGE := Color(0.72, 0.58, 0.36, 0.42)
const MAP_SIZE := Vector2(256, 165)
const MAP_TALL := 290.0          # at most, for the valleys of 2 v 2 and 3 v 3
const TILE := Vector2(88, 60)
const MARGIN := 12.0
const GAP := 8.0
const CARD_HIGH := 143.0
const CARD_WIDE := 380.0
const CARD_SLIM := 300.0         # beside seven buttons in a row
const CHIPS := 16                # as many fit on the card
const KEYS := ["Q", "E", "R", "T", "G", "B", "H", "N", "J", "K"]

var game: Node
var marks := Control.new()
var minimap := Control.new()
var map_size := MAP_SIZE
var _fog_sheet := TextureRect.new()   # darkens the small map where nobody of yours looks
var _fog_mat: ShaderMaterial
var paused := false
var _root := Control.new()
var _iron := {}           # what _store made
var _food := {}
var _army: Label
var _clock: Label
var _warn: Label
var _idle: Button
var _idle_lit := false
var _groups: HBoxContainer
var _groups_key := ""
var _card: HBoxContainer
var _who: PanelContainer
var _face: Control
var _face_of := []        # [is it a building, its type, its side, its rank]
var _title: Label
var _share: Label
var _health: Control
var _health_now := [1.0, GOOD]
var _info: Label
var _body: RichTextLabel
var _orders: PanelContainer
var _buttons: GridContainer
var _queue: HFlowContainer
var _working := 0.0       # how far the first on the list is
var _roster: PanelContainer
var _roster_key := ""
var _again: Button
var _guide: PanelContainer
var _guide_count: Label
var _guide_title: Label
var _guide_text: Label
var _guide_bar: Control
var _alerts: VBoxContainer
var _hint: Label
var _tip: PanelContainer
var _tip_box: VBoxContainer
var _tip_key := ""
var _tip_age := 0.0
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _results: PanelContainer
var _card_key := ""
var _skills := {}         # unit type -> its button and how ready it is
var _map_tex: ImageTexture
var _map_img: Image
var _map_bare := 0        # how many of the cleared tiles it shows
var _step := -1
var _step_done := 0.0

static var _look: Theme
static var _caps: FontVariation
static var _band: StyleBoxTexture

func _ready() -> void:
	layer = 5
	if FeudMap.lands > 1:
		var k := minf(MAP_SIZE.x / FeudMap.SIZE.x, MAP_TALL / FeudMap.SIZE.y)
		map_size = (FeudMap.SIZE * k).round()
	_root.theme = look()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marks.draw.connect(_draw_marks)
	_root.add_child(marks)
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top()
	_build_map()
	_build_card()
	_build_guide()
	if game.many():
		_build_roster()
	_build_tip()
	_build_pause()

# --- The look ----------------------------------------------------------------------------

static func box(bg: Color, edge := Color.TRANSPARENT, border := 0, pad := 8.0, radius := 3) -> StyleBoxFlat:
	var s := UiTheme.box(bg, edge, radius, border, 0)
	s.set_content_margin_all(pad)
	return s

static func plate(pad := 8.0) -> StyleBoxFlat:
	var s := box(PANEL, EDGE, 1, pad, 4)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 6
	return s

## The shared theme in Feudline's colours: dark wood and bronze.
static func look() -> Theme:
	if _look != null:
		return _look
	_look = UiTheme.get_theme().duplicate() as Theme
	_look.set_color("font_color", "Label", TEXT)
	_look.set_color("font_color", "Button", TEXT)
	for s: Array in [["normal", SLOT, EDGE], ["hover", Color("#3a2e20"), GOLD], ["pressed", Color("#4d3c26"), GOLD], ["hover_pressed", Color("#4d3c26"), GOLD],
			["focus", Color.TRANSPARENT, GOLD], ["disabled", Color("#1a1612"), Color(EDGE, 0.2)]]:
		_look.set_stylebox(s[0], "Button", box(s[1], s[2], 1, 9.0))
	for s: String in ["grabber_area", "grabber_area_highlight"]:
		var fill := _look.get_stylebox(s, "HSlider").duplicate() as StyleBoxFlat
		fill.bg_color = GOLD.darkened(0.15)
		_look.set_stylebox(s, "HSlider", fill)
	_look.set_icon("grabber", "HSlider", UiTheme.dot_texture(8, TEXT, GOLD.darkened(0.15)))
	_look.set_icon("grabber_highlight", "HSlider", UiTheme.dot_texture(9, Color.WHITE, GOLD))
	return _look

## Small spaced capitals: what a number or a panel is.
static func caps(text: String, size := 11, color := DIM) -> Label:
	if _caps == null:
		_caps = FontVariation.new()
		_caps.base_font = ThemeDB.fallback_font
		_caps.variation_embolden = 0.6
		_caps.spacing_glyph = 1
	var l := UiTheme.label(text, size, color)
	l.add_theme_font_override("font", _caps)
	return l

## A dark band that fades out to both sides, behind messages in the open.
static func band() -> StyleBoxTexture:
	if _band == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.22, 0.78, 1.0])
		g.colors = PackedColorArray([Color(PANEL, 0.0), Color(PANEL, 0.88), Color(PANEL, 0.88), Color(PANEL, 0.0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = 256
		t.height = 4
		_band = StyleBoxTexture.new()
		_band.texture = t
		_band.content_margin_left = 70
		_band.content_margin_right = 70
		_band.content_margin_top = 5
		_band.content_margin_bottom = 5
	return _band

func _panel(pad := 8.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", plate(pad))
	p.draw.connect(_corners.bind(p))
	return p

## Bronze fittings on a panel's corners.
func _corners(p: Control) -> void:
	for x: float in [0.0, 1.0]:
		for y: float in [0.0, 1.0]:
			var at := Vector2(1.5 + x * (p.size.x - 3.0), 1.5 + y * (p.size.y - 3.0))
			var dir := Vector2(1.0 - 2.0 * x, 1.0 - 2.0 * y)
			p.draw_polyline(PackedVector2Array([at + Vector2(dir.x * 9.0, 0), at, at + Vector2(0, dir.y * 9.0)]), Color(GOLD, 0.85), 1.5)

func _message(size: int, color: Color) -> Label:
	var l := UiTheme.bold("", size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_stylebox_override("normal", band())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## A space of its own for something drawn.
func _drawn(size: Vector2, paint: Callable) -> Control:
	var c := Control.new()
	c.custom_minimum_size = size
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.draw.connect(func() -> void: paint.call(c))
	return c

func _row(gap: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h

func _column(gap: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v

func _button(text: String, cb: Callable, size := 13) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	for s: String in ["normal", "hover", "pressed"]:
		var x := look().get_stylebox(s, "Button").duplicate() as StyleBoxFlat
		x.set_content_margin_all(5.0)
		b.add_theme_stylebox_override(s, x)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -8.0)
		cb.call())
	return b

# --- Building the screen -----------------------------------------------------------------

func _build_top() -> void:
	var left := _panel(0.0)
	_root.add_child(left)
	left.position = Vector2(MARGIN, 10)
	var row := _row(0)
	left.add_child(row)
	_iron = _store(row, Icons.iron, IRON, _iron_tip)
	_line(row)
	_food = _store(row, Icons.food, FOOD, _food_tip)
	_line(row)
	var men := _cell(row, 78.0, {"title": "Soldiers", "text": "Every man who can fight. C chooses them all."})
	men.add_child(_drawn(Vector2(18, 18), func(c: Control) -> void: Icons.shield(c, c.size * 0.5, 8.5, TEXT)))
	_army = UiTheme.bold("0", 19)
	men.add_child(_army)

	var mid := _panel(0.0)
	_root.add_child(mid)
	mid.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	mid.grow_horizontal = Control.GROW_DIRECTION_BOTH
	mid.offset_top = 10
	mid.custom_minimum_size = Vector2(92, 44)
	_clock = UiTheme.bold("0:00", 19)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mid.add_child(_clock)

	var right := _panel(6.0)
	_root.add_child(right)
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_right = -MARGIN
	right.offset_top = 10
	var tools := _row(6)
	right.add_child(tools)
	_idle = _button("", func() -> void: game.select_idle(Input.is_key_pressed(KEY_SHIFT)))
	_idle.set_meta("tip", {"title": "Idle builders", "text": "The Lord and masons with nothing to do.", "how": "Click or Tab: the next one\nShift + click or Shift + Tab: all of them"})
	_idle.custom_minimum_size = Vector2(236, 32)   # room for the longest text, so the bar never jumps
	_idle.clip_text = true
	_light_idle(false)
	tools.add_child(_idle)
	var menu := _button("", toggle_pause)
	menu.custom_minimum_size = Vector2(36, 32)
	menu.set_meta("tip", {"title": "Menu", "text": "Pause, all keys, sound and leaving.  (Escape)"})
	menu.draw.connect(func() -> void:
		for i in 3:
			menu.draw_rect(Rect2(menu.size * 0.5 + Vector2(-8, -6.5 + i * 5.5), Vector2(16, 2)), TEXT))
	tools.add_child(menu)

	var news := _column(4)
	_root.add_child(news)
	news.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	news.grow_horizontal = Control.GROW_DIRECTION_BOTH
	news.offset_top = 64
	_warn = _message(15, BAD)
	news.add_child(_warn)
	_alerts = _column(4)
	news.add_child(_alerts)
	_hint = _message(15, TEXT)
	_root.add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -MAP_SIZE.y - 30.0

func _line(row: Control) -> void:
	var c := ColorRect.new()
	c.color = Color(EDGE, 0.25)
	c.custom_minimum_size.x = 1
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(c)

func _cell(row: Control, wide: float, tip: Variant) -> HBoxContainer:
	var m := MarginContainer.new()
	m.custom_minimum_size = Vector2(wide, 44)
	for s: String in ["left", "right"]:
		m.add_theme_constant_override("margin_" + s, 12)
	m.set_meta("tip", tip)
	row.add_child(m)
	var h := _row(8)
	m.add_child(h)
	return h

## A store: its sign, how much, what it gains or loses a second, and how full it is.
func _store(row: Control, sign: Callable, color: Color, tip: Callable) -> Dictionary:
	var h := _cell(row, 176.0, tip)
	var state := {"full": 0.0}
	h.add_child(_drawn(Vector2(20, 20), func(c: Control) -> void: sign.call(c, c.size * 0.5, 10.0, color)))
	var amount := UiTheme.bold("0", 19)
	amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(amount)
	var flow := UiTheme.bold("", 13)
	h.add_child(flow)
	var cell := h.get_parent() as Control
	cell.draw.connect(func() -> void:
		var r := Rect2(10, cell.size.y - 6.0, cell.size.x - 20.0, 2.5)
		cell.draw_rect(r, Color(1, 1, 1, 0.1))
		cell.draw_rect(Rect2(r.position, Vector2(r.size.x * state.full, r.size.y)), color))
	state.merge({"amount": amount, "flow": flow, "cell": cell})
	return state

func _show_store(s: Dictionary, have: float, cap: float, net: float, short: bool) -> void:
	s.amount.text = _thousands(int(have))
	s.amount.add_theme_color_override("font_color", BAD if short else TEXT)
	s.flow.text = "%+.1f" % net if absf(net) >= 0.05 else "0.0"
	s.flow.add_theme_color_override("font_color", MUTED if absf(net) < 0.05 else (GOOD if net > 0.0 else BAD))
	s.full = clampf(have / cap, 0.0, 1.0)
	s.cell.queue_redraw()

static func _thousands(n: int) -> String:
	return str(n) if n < 1000 else "%d,%03d" % [n / 1000, n % 1000]

func _iron_tip() -> Dictionary:
	var s: FeudSim.Realm = game.sim.sides[game.me]
	var rows := [["Mines and Lord", s.iron_in], ["Work", -s.iron_out]]
	if s.spoils_in > 0.05:
		rows.insert(1, ["Spoils and stones", s.spoils_in])
	return {"title": "Iron", "right": "%s / %s" % [_thousands(int(s.iron)), _thousands(int(D.IRON_CAP))], "rows": rows,
		"text": "Dug by mines, broken from rocks, and left on battlefields. Soldiers and buildings are paid while they are worked on."}

func _food_tip() -> Dictionary:
	var s: FeudSim.Realm = game.sim.sides[game.me]
	var rows := [["Fields and Lord", s.food_in], ["Work", -s.food_out], ["Eaten by the army", -s.upkeep]]
	if s.wood_in > 0.05:
		rows.insert(1, ["Trees", s.wood_in])
	return {"title": "Food", "right": "%s / %s" % [_thousands(int(s.food)), _thousands(int(D.FOOD_CAP))],
		"rows": rows,
		"text": "Grown on fields. Soldiers cost food, and then eat: 1 a second for every 100 iron of them."}

func _build_map() -> void:
	var p := _panel(4.0)
	_root.add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_left = MARGIN
	p.offset_bottom = -MARGIN
	minimap.custom_minimum_size = map_size
	minimap.clip_contents = true
	minimap.draw.connect(_draw_map)
	minimap.gui_input.connect(_map_input)
	p.add_child(minimap)
	_fog_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fog_sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fog_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fog_sheet.visible = false
	minimap.add_child(_fog_sheet)
	_groups = _row(4)
	_root.add_child(_groups)
	_groups.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_groups.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_groups.offset_left = MARGIN
	_groups.offset_bottom = -MARGIN - map_size.y - 14.0

func _build_card() -> void:
	_card = _row(int(GAP))
	_root.add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)   # beside the small map
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_bottom = -MARGIN
	_card.offset_left = MARGIN + map_size.x + 8.0 + GAP
	var who := _panel(10.0)
	who.custom_minimum_size = Vector2(CARD_WIDE, CARD_HIGH)
	_card.add_child(who)
	_who = who
	var v := _column(7)
	who.add_child(v)
	var head := _row(10)
	v.add_child(head)
	_face = _drawn(Vector2(46, 46), _draw_face)
	head.add_child(_face)
	var names := _column(3)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(names)
	var top := _row(8)
	names.add_child(top)
	_title = UiTheme.bold("", 16, GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(_title)
	_share = UiTheme.bold("", 12, MUTED)
	top.add_child(_share)
	_health = _drawn(Vector2(0, 5), func(c: Control) -> void:
		c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0, 0, 0, 0.6))
		c.draw_rect(Rect2(Vector2.ZERO, Vector2(c.size.x * _health_now[0], c.size.y)), _health_now[1]))
	names.add_child(_health)
	_info = UiTheme.label("", 12, MUTED)
	_info.clip_text = true
	_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(_info)
	_queue = HFlowContainer.new()
	_queue.add_theme_constant_override("h_separation", 5)
	_queue.add_theme_constant_override("v_separation", 4)
	_queue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_queue)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.scroll_active = false
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_font_size_override("normal_font_size", 12)
	_body.add_theme_color_override("default_color", MUTED)
	v.add_child(_body)
	_orders = _panel(9.0)
	_orders.size_flags_vertical = Control.SIZE_SHRINK_END
	_card.add_child(_orders)
	_buttons = GridContainer.new()
	_buttons.add_theme_constant_override("h_separation", 5)
	_buttons.add_theme_constant_override("v_separation", 5)
	_orders.add_child(_buttons)

func _build_guide() -> void:
	_guide = _panel(12.0)
	_root.add_child(_guide)
	_guide.position = Vector2(MARGIN, 64)
	var v := _column(5)
	v.custom_minimum_size.x = 250
	_guide.add_child(v)
	var h := _row(6)
	v.add_child(h)
	_guide_count = caps("")
	_guide_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_guide_count)
	var hide := _button("", func() -> void:
		FeudConfig.guide = false
		FeudConfig.save())
	hide.custom_minimum_size = Vector2(20, 20)
	hide.set_meta("tip", {"title": "Hide first steps", "text": "The menu brings them back."})
	hide.draw.connect(func() -> void:
		for s: float in [-1.0, 1.0]:
			hide.draw_line(hide.size * 0.5 + Vector2(-3.5, -3.5 * s), hide.size * 0.5 + Vector2(3.5, 3.5 * s), MUTED, 1.6, true))
	h.add_child(hide)
	_guide_title = UiTheme.bold("", 15, GOLD)
	v.add_child(_guide_title)
	_guide_text = UiTheme.label("", 13, TEXT)
	_guide_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_guide_text)
	_guide_bar = _drawn(Vector2(0, 7), func(c: Control) -> void:
		var n := _steps().size()
		var w := (c.size.x - 4.0 * (n - 1)) / n
		for i in n:
			c.draw_rect(Rect2(i * (w + 4.0), 4.0, w, 3.0), GOLD if i < _step else (Color(GOLD, 0.45) if i == _step else Color(1, 1, 1, 0.12))))
	v.add_child(_guide_bar)

## Who fights, west and east: under the buttons top right. A fallen Lord's name is dim.
func _build_roster() -> void:
	_roster = _panel(9.0)
	_roster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_roster)
	_roster.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_roster.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_roster.offset_right = -MARGIN
	_roster.offset_top = 64

func _refresh_roster() -> void:
	if _roster == null:
		return
	var key := str(game.names) + str(game.sim.sides.map(func(s: FeudSim.Realm) -> bool: return s.lost))
	if key == _roster_key:
		return
	_roster_key = key
	for c in _roster.get_children():
		_roster.remove_child(c)
		c.queue_free()
	var v := _column(3)
	_roster.add_child(v)
	for t: int in [game.me & 1, 1 - (game.me & 1)]:
		v.add_child(caps("YOUR SIDE" if t == game.me & 1 else "THE ENEMY"))
		for i in range(t, game.sim.sides.size(), 2):
			var h := _row(7)
			v.add_child(h)
			var out: bool = game.sim.sides[i].lost
			var col: Color = FeudView.SIDE_COLORS[i]
			h.add_child(_drawn(Vector2(14, 12), func(c: Control) -> void: icon(c, D.Unit.LORD, c.size * 0.5, 5.5, Color(col, 0.35 if out else 1.0))))
			var l := UiTheme.bold(game.name_of(i) + ("  (you)" if i == game.me else "") + ("  fallen" if out else ""), 13, DIM if out else TEXT)
			h.add_child(l)
	_roster.reset_size.call_deferred()

# --- What the mouse is on ----------------------------------------------------------------

func _build_tip() -> void:
	_tip = _panel(12.0)
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	_root.add_child(_tip)
	_tip_box = _column(5)
	_tip_box.custom_minimum_size.x = 270
	_tip.add_child(_tip_box)

## Explains the thing under the mouse: beside the bar on top, or above the cards at the bottom.
func _refresh_tip(delta: float) -> void:
	var on := _root.get_viewport().gui_get_hovered_control()
	if on == null or not on.has_meta("tip") or not on.is_visible_in_tree() or game.sim.winner >= 0 or game.drawing() or game.drag_rect().size.length() > 6.0:
		_tip.visible = false
		_tip_key = ""
		return
	var meta: Variant = on.get_meta("tip")
	var d: Dictionary = meta.call() if meta is Callable else meta
	var key := str(d)
	if key != _tip_key:
		if _tip_key == "" or not _tip.visible:
			_tip_age = 0.0
		_tip_key = key
		_fill_tip(d)
	_tip.visible = true
	_tip_age += delta
	_tip.modulate.a = clampf((_tip_age - 0.05) / 0.1, 0.0, 1.0)   # its lines need a frame to find their height
	_tip.reset_size()
	var r := on.get_global_rect()
	var low := r.position.y > _root.size.y * 0.5
	var y := r.end.y + 12.0
	if low:
		y = minf(r.position.y - 8.0, _root.size.y - MARGIN - CARD_HIGH - GAP) - _tip.size.y
	_tip.position = Vector2(clampf(r.get_center().x - _tip.size.x * 0.5, MARGIN, _root.size.x - MARGIN - _tip.size.x), y)

func _fill_tip(d: Dictionary) -> void:
	_clear(_tip_box)
	var head := _row(8)
	_tip_box.add_child(head)
	var t := UiTheme.bold(d.title, 15, GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	if d.has("right"):
		head.add_child(UiTheme.bold(d.right, 12, MUTED))
	for c: Array in [["iron", Icons.iron, IRON], ["food", Icons.food, FOOD]]:
		if int(d.get(c[0], 0)) > 0:
			var cost := _row(4)
			head.add_child(cost)
			cost.add_child(_drawn(Vector2(14, 14), func(x: Control) -> void: c[1].call(x, x.size * 0.5, 6.5, c[2])))
			cost.add_child(UiTheme.bold(_thousands(int(d[c[0]])), 13, c[2]))
	if str(d.get("no", "")) != "":
		_tip_line(d.no, BAD)
	for row: Array in d.get("rows", []):
		var h := _row(8)
		_tip_box.add_child(h)
		var l := UiTheme.label(row[0], 13, MUTED)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(UiTheme.bold("%+.1f" % row[1] if absf(row[1]) >= 0.05 else "0.0", 13, MUTED if absf(row[1]) < 0.05 else (GOOD if row[1] > 0.0 else BAD)))
	if d.has("beats"):
		_tip_line("Strong against " + d.beats, GOOD)
		_tip_line("Weak against " + d.fears, BAD)
	if str(d.get("text", "")) != "":
		_tip_line(d.text, TEXT)
	if d.has("how"):
		_tip_line(d.how, DIM.lightened(0.15), 12)

func _tip_line(text: String, color: Color, size := 13) -> void:
	var l := UiTheme.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 270
	_tip_box.add_child(l)

# --- Every frame -------------------------------------------------------------------------

func refresh(delta: float) -> void:
	var s: FeudSim.Realm = game.sim.sides[game.me]
	_show_store(_iron, s.iron, D.IRON_CAP, s.iron_in + s.spoils_in - s.iron_out, s.iron < 5.0 and s.iron_want > s.iron_in + 0.5)
	_show_store(_food, s.food, D.FOOD_CAP, s.food_in + s.wood_in - s.food_out - s.upkeep, s.food < 5.0 and s.food_want + s.upkeep > s.food_in + 0.5)
	_army.text = str(game.sim.side_units(game.me).filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)).size())
	_clock.text = "%d:%02d" % [int(game.sim.time) / 60, int(game.sim.time) % 60]
	var warn := ""
	var full := false
	if s.hungry:
		warn = "Your army is hungry and hits weaker: build farms"
	elif s.food < 5.0 and s.food_want > 1.0:
		warn = "Out of food, work is slow: build farms"
	elif s.iron < 5.0 and s.iron_want > 1.0:
		warn = "Out of iron, work is slow: build mines, collect spoils"
	elif s.iron >= D.IRON_CAP - 1.0 and s.food >= D.FOOD_CAP - 1.0:
		warn = "Your stores are full: train more, or build another Muster Yard"
		full = true
	_warn.text = warn
	_warn.visible = warn != "" and game.sim.winner < 0
	_warn.add_theme_color_override("font_color", GOLD if full else BAD)
	var idle: Array = game.idle_builders()
	_idle.text = idle_text(idle)
	if _idle_lit != not idle.is_empty():
		_light_idle(not idle.is_empty())
	_refresh_groups()
	_refresh_roster()
	_refresh_card()
	_refresh_guide(delta)
	_refresh_tip(delta)
	marks.queue_redraw()
	minimap.queue_redraw()
	_hint.text = game.cursor_hint()
	_hint.visible = _hint.text != ""

## "LORD + 2 MASONS IDLE  (TAB)"
static func idle_text(idle: Array) -> String:
	if idle.is_empty():
		return "ALL BUSY"
	var lords := idle.filter(func(c: FeudSim.Unit) -> bool: return c.type == D.Unit.LORD).size()
	var masons := idle.size() - lords
	var who := []
	if lords > 0:
		who.append("LORD")
	if masons > 0:
		who.append("%d MASON%s" % [masons, "" if masons == 1 else "S"])
	return " + ".join(who) + " IDLE  (TAB)"

func _light_idle(on: bool) -> void:
	_idle_lit = on
	var fills := [FOOD, FOOD.lightened(0.25), FOOD.darkened(0.15)] if on else [Color.TRANSPARENT, Color("#3a2e20"), Color("#4d3c26")]
	var states := ["normal", "hover", "pressed"]
	for i in 3:
		_idle.add_theme_stylebox_override(states[i], box(fills[i], Color("#fff0c4") if on else Color(EDGE, 0.2), 1, 5.0))
	for c: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		_idle.add_theme_color_override(c, Color("#231705") if on else DIM)

## The groups made with Ctrl + a number: number, most common kind, how many.
func _refresh_groups() -> void:
	var now: Array = game.groups() if game.sim.winner < 0 else []
	if str(now) == _groups_key:
		return
	_groups_key = str(now)
	_clear(_groups)
	for g: Array in now:
		var b := _button("", func() -> void: game.call_group(g[0]))
		b.custom_minimum_size = Vector2(40, 30)
		b.set_meta("tip", {"title": "Group %d" % g[0], "right": "%d men" % g[2], "text": "Click or press %d to choose it, twice to look there." % g[0]})
		b.draw.connect(func() -> void:
			_write(b, Vector2(5, 12), str(g[0]), 10, GOLD)
			icon(b, g[1], Vector2(25, 11), 6.0, TEXT)
			_write(b, Vector2(0, 26), str(g[2]), 10, MUTED, 36.0, HORIZONTAL_ALIGNMENT_RIGHT))
		_groups.add_child(b)

func _draw_face(c: Control) -> void:
	if _face_of.is_empty():
		return
	var side: Color = FeudView.SIDE_COLORS[_face_of[2]]
	c.draw_style_box(box(side.darkened(0.62), Color(side, 0.9), 1, 0.0), Rect2(Vector2.ZERO, c.size))
	var at := c.size * 0.5
	if _face_of[0]:
		Icons.build(c, _face_of[1], at, 14.0, TEXT)
	elif _face_of[1] < 0:   # several kinds
		Icons.order(c, "fight", at, 13.0, TEXT)
	else:
		icon(c, _face_of[1], at, 13.0, TEXT)
		for i: int in _face_of[3]:
			var tip := Vector2(9.0, 8.0 + i * 4.5)
			c.draw_polyline(PackedVector2Array([tip + Vector2(-4, 3), tip, tip + Vector2(4, 3)]), GOLD, 1.8, true)

func _face_is(what: Array) -> void:
	if what != _face_of:
		_face_of = what
		_face.queue_redraw()

func _health_is(share: float, col: Color) -> void:
	_health_now = [clampf(share, 0.0, 1.0), col]
	_health.queue_redraw()

static func _life(share: float) -> Color:
	return GOOD if share > 0.55 else (FOOD if share > 0.28 else BAD)

func _tell(info: String, body := "") -> void:
	_info.text = info
	_info.visible = info != ""
	if _body.text != body:
		_body.text = body
	_body.visible = body != "" and _queue.get_child_count() == 0
	_queue.visible = _queue.get_child_count() > 0

func _refresh_card() -> void:
	var ids: Array = game.selection()
	var key := ""
	var whose: int = game.me
	var counts := {}
	var building: FeudSim.Building = null
	var hp := 0.0
	var hp_max := 0.0
	var builders := false
	for id: int in ids:
		if game.sim.units.has(id):
			var c: FeudSim.Unit = game.sim.units[id]
			counts[c.type] = int(counts.get(c.type, 0)) + 1
			hp += c.hp
			hp_max += c.hp_max
			builders = builders or float(c.data().labour) > 0.0
			if c.side != game.me:
				key = "foe"
				whose = c.side
		elif game.sim.buildings.has(id):
			building = game.sim.buildings[id]
	_card.visible = not ids.is_empty() and game.sim.winner < 0
	if not _card.visible:
		_card_key = ""
		return
	var castle: bool = game.sim.has_done(game.me, D.Build.CASTLE)
	if building != null and counts.is_empty():
		_refresh_building(building, castle)
		return
	var kinds := counts.keys()
	kinds.sort_custom(func(a: int, b: int) -> bool: return FeudSim.rank_of(a, game._first) < FeudSim.rank_of(b, game._first))
	var one: FeudSim.Unit = game.sim.units.get(ids[0]) if ids.size() == 1 else null
	var foe := key == "foe"
	var auto: Dictionary = game.sim.sides[game.me].auto
	key += "u%s %s %s %s %s" % [counts, builders, castle, auto, kinds]
	if key != _card_key:
		_card_key = key
		_fill_men(kinds, counts, foe, builders, castle, auto)
	var share := hp / maxf(1.0, hp_max)
	var info := []
	var body := ""
	if kinds.size() == 1:
		var d: Dictionary = D.UNITS[kinds[0]]
		_title.text = str(d.name) if ids.size() == 1 else D.some(kinds[0], ids.size())
		if one != null and one.rank > 0:
			info.append("Veteran %s, +%d%%" % [D.NUMERALS[one.rank], roundi(D.RANK_GAIN * one.rank * 100.0)])
		if one != null and one.mending:
			info.append("Being patched up")
		if kinds[0] == D.Unit.LORD and not foe and one != null:
			info.append("Great blow in %d s" % ceili(one.rest) if one.rest > 0.0 else "Great blow ready")
		if d.has("beats"):
			body = "[color=#8fe07a]Strong vs[/color] %s   [color=#ff6a57]Weak vs[/color] %s\n" % [d.beats, d.fears]
		body += str(d.tip) if kinds[0] != D.Unit.LORD or game.sim.sides.size() == 2 else str(d.tip).replace("If he falls, you lose.", "Your side has lost when all its Lords have fallen.")
	else:
		_title.text = "%d %s" % [ids.size(), "men" if counts.has(D.Unit.MASONS) else "soldiers"]
	if foe:
		_title.text = "The enemy Lord" if one != null and one.type == D.Unit.LORD and not game.many() else _belongs(whose) + _title.text
	_face_is([false, kinds[0] if kinds.size() == 1 else -1, whose, one.rank if one != null else 0])
	_share.text = "%s / %s" % [_thousands(ceili(hp)), _thousands(int(hp_max))] if one != null else "%d%%" % roundi(share * 100.0)
	_health_is(share, BAD if game.is_foe(whose) else _life(share))
	_tell("  ·  ".join(info), body)
	for t: int in _skills:
		var k: Dictionary = _skills[t]
		k.ready = 0
		k.soon = INF
		for id: int in game.of_kind(t):
			var h: float = (game.sim.units[id] as FeudSim.Unit).hush
			k.ready += int(h <= 0.0)
			k.soon = minf(k.soon, h)
		k.b.queue_redraw()

## Before the name of what is not yours.
func _belongs(side: int) -> String:
	return "%s: " % game.name_of(side) if game.many() else "Enemy: "

func _refresh_building(b: FeudSim.Building, castle: bool) -> void:
	var d := b.data()
	var mine: bool = b.side == game.me
	var key := "b%d %s %s %s %s" % [b.id, b.done(), b.queue, b.side, [b.again, b.loops]] + str(game.sim.sides[game.me].craft) + str(castle)
	if key != _card_key:
		_card_key = key
		_fill_building(b)
	_title.text = str(d.name) if mine else _belongs(b.side) + str(d.name)
	_face_is([true, b.type, b.side, 0])
	_share.text = "%s / %s" % [_thousands(ceili(b.hp)), _thousands(int(b.hp_max))]
	_health_is(b.hp / b.hp_max, BAD if game.is_foe(b.side) else _life(b.hp / b.hp_max))
	var info := ""
	if not b.done():
		_share.text = "%d%%" % int(b.progress * 100.0)
		_health_is(b.progress, GOLD)
		info = "Being built"
		if mine and (D.TRAINS.has(b.type) or b.type == D.Build.SMITHY):
			_working = 0.0
			info += "  ·  %s" % ("orders can wait here already" if b.queue.is_empty() else "%d waiting" % b.queue.size())
	elif D.is_farm(b.type):
		var gain := 0.0
		for f in b.fields:
			gain += game.sim.field_yield(f)
		info = "%d of %d fields  ·  +%.1f food a second" % [b.fields.size(), D.field_max(b.type), gain * (D.MANOR_YIELD if b.type == D.Build.MANOR else 1.0)]
	elif b.type == D.Build.MARKET and mine:
		info = str({
			0: "The stores are level, no trade",
			1: "Now: %.1f iron for %.0f food a second" % [D.SELL_IRON[0], D.SELL_IRON[1]],
			-1: "Now: %.0f food for %.1f iron a second" % [D.SELL_FOOD[0], D.SELL_FOOD[1]]}[game.sim.sides[game.me].trade])
	elif mine and not b.queue.is_empty():
		_working = clampf(b.train, 0.0, 1.0)
		info = "%s  %d%%" % [D.order(b.queue[0], _level(b, b.queue[0])).name, int(_working * 100.0)]
		if b.queue.size() > 1:
			info += "  ·  %d waiting" % (b.queue.size() - 1)
		if _queue.get_child_count() > 0:
			(_queue.get_child(0) as Control).queue_redraw()
	elif mine and _buttons.get_child_count() > 1:
		info = "Nothing in work"
	_tell(info, str(d.tip))

func _level(b: FeudSim.Building, what: int) -> int:
	return game.sim.sides[b.side].craft[what - D.SMITH] if what >= D.SMITH else 0

func _fill_men(kinds: Array, counts: Dictionary, foe: bool, builders: bool, castle: bool, auto: Dictionary) -> void:
	_clear(_buttons)
	_clear(_queue)
	_skills.clear()
	if kinds.size() > 1 and not foe:   # as they stand, from the front to the back
		var front := UiTheme.bold("FRONT", 10, MUTED)
		front.custom_minimum_size.y = 33.0
		front.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_queue.add_child(front)
		for t: int in kinds:
			_chip(t, counts[t])
	if not foe:
		if builders:
			for i in D.BUILDABLE.size():
				var t: int = D.BUILDABLE[i]
				var d: Dictionary = D.BUILDS[t]
				var locked: bool = d.has("needs") and not castle
				_command(KEYS[i], d.name, _build_sign(t), d, func() -> void: game.start_placing(t), "Needs a %s" % D.BUILDS[d.needs].name if locked else "")
			_command("U", "Collect", _order_sign("collect"), {"tip": "Fell trees for food, break rocks and bring in spoils for iron. Cleared ground can be built on.",
				"how": "Click one, or hold and draw a circle from its middle out\nBegun on a tree: only trees. On a rock or spoils: only iron\nShift: line up several"}, func() -> void: game.start_gather())
		else:
			for i in D.SKILL_ORDER.size():
				if counts.has(D.SKILL_ORDER[i]):
					_skill(KEYS[i], D.SKILL_ORDER[i], auto[D.SKILL_ORDER[i]])
			_command("F", "Fight there", _order_sign("fight"), {"tip": "March, and fight whatever is on the way.", "how": "Then click the ground, or hold and draw a line"}, func() -> void: game.start_fight())
		if counts.has(D.Unit.LORD):
			_command("V", "Great blow", _order_sign("blow"), {"iron": 0, "food": int(D.BLOW_FOOD), "tip": "Strikes everyone in a circle close to the Lord and throws them off their feet. Then he rests %d s." % int(D.BLOW_REST)}, func() -> void: game.start_blow())
		if kinds.size() > 1:
			_command("L", "Turn ranks", _order_sign("turn"), {"tip": "Who stands in front: the first kind goes to the back. Men on their way change places at once.",
				"how": "Shift + L: the other way round\nWhile you draw a line: the wheel"}, func() -> void: game.turn_ranks())
		_command("X", "Stop", _order_sign("stop"), {"tip": "Drop all orders and hold here."}, func() -> void: game.stop())
	_lay_out()

## Two rows of buttons, as wide as they need to be.
func _lay_out() -> void:
	var n := _buttons.get_child_count()
	_buttons.columns = maxi(1, ceili(n * 0.5))
	_orders.visible = n > 0
	_who.custom_minimum_size.x = CARD_WIDE if _buttons.columns < 7 else CARD_SLIM
	_card.reset_size.call_deferred()

func _order_sign(what: String) -> Callable:
	return func(on: CanvasItem, at: Vector2, r: float, col: Color) -> void: Icons.order(on, what, at, r, col)

func _build_sign(type: int) -> Callable:
	return func(on: CanvasItem, at: Vector2, r: float, col: Color) -> void: Icons.build(on, type, at, r, col)

func _write(on: Control, at: Vector2, text: String, size: int, col: Color, wide := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	on.draw_string(UiTheme.bold_font(), at, text, align, wide, size, col)

## A small square on the card: a kind among the chosen, or something on a house's list.
func _square(sign: Callable, n: int, tip: Dictionary, cb: Callable, color := TEXT) -> Button:
	var b := _button("", cb)
	b.custom_minimum_size = Vector2(40, 33)
	b.set_meta("tip", tip)
	b.draw.connect(func() -> void:
		sign.call(b, Vector2(20 if n < 2 else 15, 16), 8.0, color)
		if n > 1:
			_write(b, Vector2(0, 28), str(n), 12, TEXT, 36.0, HORIZONTAL_ALIGNMENT_RIGHT))
	_queue.add_child(b)
	return b

func _unit_sign(type: int) -> Callable:
	return func(on: CanvasItem, at: Vector2, r: float, col: Color) -> void: icon(on, type, at, r, col)

func _what_sign(what: int) -> Callable:
	if what < D.SMITH:
		return _unit_sign(what)
	return func(on: CanvasItem, at: Vector2, r: float, col: Color) -> void: Icons.craft(on, what - D.SMITH, at, r, col)

## One kind among the chosen: a click keeps only them, a right click lets them go.
func _chip(type: int, n: int) -> void:
	var b := _square(_unit_sign(type), n, {"title": D.some(type, n), "how": "Click: only them\nRight click: without them"}, func() -> void: game.narrow(type), GOLD)
	_right(b, func() -> void: game.narrow(type, true))

func _right(b: Button, cb: Callable) -> void:
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			b.accept_event()
			cb.call())

func _skill(key: String, type: int, auto: bool) -> void:
	var k: Dictionary = D.SKILL[type]
	var state := {"ready": 0, "soon": 0.0, "rest": float(k.rest), "auto": auto}
	var sign := func(on: CanvasItem, at: Vector2, r: float, col: Color) -> void: Icons.skill(on, type, at, r, col)
	var b := _command(key, k.name, sign, {"right": "again after %d s" % int(k.rest), "tip": k.tip,
		"how": "Right click or Alt + %s: they use it of themselves (now %s)" % [key, "ON" if auto else "OFF"]}, func() -> void: game.use_skill(type), "", state)
	_right(b, func() -> void: game.toggle_auto(type))
	state.b = b
	_skills[type] = state

func _fill_building(b: FeudSim.Building) -> void:
	_clear(_buttons)
	_clear(_queue)
	_skills.clear()
	if b.side == game.me:
		if b.type == D.Build.SMITHY:
			_list(b)
			for i in 3:
				var level: int = game.sim.sides[b.side].craft[i]
				var d := D.order(D.SMITH + i, level)
				if level >= 3:
					d = {"name": "%s III" % D.CRAFTS[i].name, "tip": D.CRAFTS[i].tip}
				_command(KEYS[i], d.name, _what_sign(D.SMITH + i), d, func() -> void: game.train(D.SMITH + i), game.sim.craft_no(b.side, i))
		elif D.TRAINS.has(b.type):
			_list(b)
			for i in D.TRAINS[b.type].size():
				var t: int = D.TRAINS[b.type][i]
				var d: Dictionary = D.UNITS[t].duplicate()
				d.how = "Shift: five  ·  Space: next in line  ·  Right click or Alt + %s: again and again" % KEYS[i]
				_right(_command(KEYS[i], str(d.name).trim_prefix("The "), _unit_sign(t), d, func() -> void: game.train(t)), func() -> void: game.train(t, true))
			var all := _command("B", "Repeat: %s" % ("ON" if b.again else "OFF"), loop_sign, {"tip": "On: the whole list, and all you add to it, is trained again and again.",
				"how": "Only some: right click their button, or Alt + their key"}, func() -> void: game.repeat())
			if b.again:
				_looped(all)
		if not b.done() or not D.TRAINS.has(b.type) and b.type != D.Build.SMITHY:
			_command("DEL", "Tear down", _order_sign("down"), {"tip": "Gives back most of its iron."}, func() -> void: game.tear_down())
	_lay_out()

func _list(b: FeudSim.Building) -> void:
	var i := 0
	while i < b.queue.size():   # the one at work, then the rest: several alike in a row on one button
		if _queue.get_child_count() == CHIPS - 1 and i + 1 < b.queue.size():
			_queue.add_child(UiTheme.bold(" +%d" % (b.queue.size() - i), 13, MUTED))
			return
		var n := 1
		while i > 0 and i + n < b.queue.size() and b.queue[i + n] == b.queue[i] and b.loops[i + n] == b.loops[i]:
			n += 1
		var last := i + n - 1
		var what: int = b.queue[i]
		var chip := _square(_what_sign(what), n, {"title": D.order(what, _level(b, what)).name, "text": "Repeats for ever." if b.loops[i] else "Trained once." if what < D.SMITH else "",
			"how": "Click: cancel"}, func() -> void: game.cancel_training(b.id, last))
		if b.loops[i]:
			_looped(chip)
			chip.draw.connect(func() -> void: loop_sign(chip, Vector2(33, 8), 3.6, LOOP))
		if i == 0:   # filling up as the work goes on
			chip.draw.connect(func() -> void:
				chip.draw_rect(Rect2(1, 1, (chip.size.x - 2.0) * _working, chip.size.y - 2.0), Color(GOLD, 0.2))
				chip.draw_rect(Rect2(1, chip.size.y - 4.0, (chip.size.x - 2.0) * _working, 3.0), GOLD))
		i += n

## Blue, for what repeats.
func _looped(b: Button) -> void:
	for state: Array in [["normal", "#1b3140"], ["hover", "#27465a"], ["pressed", "#315870"]]:
		b.add_theme_stylebox_override(state[0], box(Color(state[1]), LOOP, 1, 5.0))

## Two arrows chasing each other in a ring.
static func loop_sign(on: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	for turn: float in [0.0, PI]:
		on.draw_arc(at, r, turn + 0.35, turn + PI - 0.55, 10, col, r * 0.34, true)
		var tip := turn + PI - 0.55
		var out := Vector2.from_angle(tip)
		var ahead := out.orthogonal() * -1.0
		on.draw_colored_polygon(PackedVector2Array([at + out * r * 1.6, at + out * r + ahead * r * 0.9, at + out * r * 0.4]), col)

func _clear(what: Container) -> void:
	for c in what.get_children():
		what.remove_child(c)
		c.queue_free()

## A button of the grid: its key, its sign, what it costs, its name. `no`: why it cannot be had yet.
## `state`: for a skill, how many are ready or how long until the first is.
func _command(key: String, text: String, sign: Callable, d: Dictionary, cb: Callable, no := "", state := {}) -> Button:
	var b := _button("", cb)
	b.custom_minimum_size = TILE
	var tip := {"title": text, "text": d.get("tip", ""), "no": no}
	for k: String in ["iron", "food", "beats", "fears", "how", "right"]:
		if d.has(k):
			tip[k] = d[k]
	b.set_meta("tip", tip)
	var costs := []
	for c: Array in [["iron", Icons.iron, IRON], ["food", Icons.food, FOOD]]:
		if int(d.get(c[0], 0)) > 0:
			costs.append([str(int(d[c[0]])), c[1], c[2]])
	var wide := costs.any(func(c: Array) -> bool: return str(c[0]).length() > 3)
	var size := 11
	while size > 9 and UiTheme.bold_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > TILE.x - 8.0:
		size -= 1
	b.draw.connect(func() -> void:
		var tint := TEXT if no == "" else DIM
		var at := Vector2(b.size.x * (0.5 if costs.is_empty() and state.is_empty() else (0.31 if wide else 0.38)), 25 if wide else 23)
		if not state.is_empty():
			var ready: bool = state.ready > 0
			tint = TEXT if ready else DIM
			if not ready and state.soon < INF:   # the shade sinks as they rest
				b.draw_rect(Rect2(1, 1, b.size.x - 2.0, (b.size.y - 2.0) * clampf(state.soon / state.rest, 0.0, 1.0)), Color(0, 0, 0, 0.5))
			_write(b, Vector2(0, 28), str(state.ready) if ready else "%ds" % ceili(minf(state.soon, 99.0)), 14, GOOD if ready else MUTED, b.size.x - 8.0, HORIZONTAL_ALIGNMENT_RIGHT)
			if state.auto:
				_write(b, Vector2(0, 13), "AUTO", 9, LOOP, b.size.x - 7.0, HORIZONTAL_ALIGNMENT_RIGHT)
		sign.call(b, at, 10.0 if wide else 11.5, tint)
		_write(b, Vector2(6, 14), key, 11, GOLD if no == "" else DIM)
		for i in costs.size():
			var y := 16.0 + i * 15.0 if costs.size() > 1 else 24.0
			var c: Color = costs[i][2] if no == "" else DIM
			_write(b, Vector2(0, y + 4.0), costs[i][0], 11, c, b.size.x - 17.0, HORIZONTAL_ALIGNMENT_RIGHT)
			costs[i][1].call(b, Vector2(b.size.x - 10.0, y), 4.5, c)
		_write(b, Vector2(3, b.size.y - 8.0), text, size, tint, b.size.x - 6.0, HORIZONTAL_ALIGNMENT_CENTER))
	_buttons.add_child(b)
	return b

# --- First steps -------------------------------------------------------------------------

func _steps() -> Array:
	var sim: FeudSim = game.sim
	var me: int = game.me
	var st: Dictionary = sim.sides[me].stats
	var done := func(type: int) -> int: return sim.side_buildings(me, type).filter(func(b: FeudSim.Building) -> bool: return b.done()).size()
	var soldiers := sim.side_units(me).filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)).size()
	return [
		["DIG FOR IRON", "Click your Lord (the crowned rider), then right click an ore vein: the reddish rocks close by. Build two mines.  %d / 2" % mini(2, done.call(D.Build.MINE)), done.call(D.Build.MINE) >= 2],
		["GROW FOOD", "Press E and place a farm by dark green, flowered land: the best soil. It ploughs new fields by itself, so give it room.", done.call(D.Build.FARM) >= 1],
		["CALL MEN", "Press R to build a Muster Yard. Hold Shift to line up several orders.", done.call(D.Build.YARD) >= 1],
		["RAISE AN ARMY", "Click the yard and train masons to build for you, then soldiers. Spears beat riders, riders beat archers, archers beat axes, axes beat spears. Shift trains five, a right click repeats for ever.  %d / 10 soldiers" % mini(10, soldiers), soldiers >= 10 or st.killed > 150.0],
		["USE THEIR SKILLS", "Choose soldiers with C. Each kind has one skill, on its own key: try E with archers and click on a crowd. Right click a skill's button and they use it of themselves.", soldiers >= 10 and game.sim.units.values().any(func(c: FeudSim.Unit) -> bool: return c.side == me and c.hush > 0.0) or st.killed > 400.0],
		["TAKE THE SPOILS", "The fallen leave their iron on the field. Send masons to the dropped shields with a right click: that is how you push back. Press U and draw a circle to collect everything in it, trees and rocks too.  %d / 60 iron" % mini(60, int(st.spoils)), st.spoils >= 60.0],
		["RAISE A CASTLE", "Press G with several builders and place it at home: it trains knights and trebuchets, and lets you dig your mines deeper (B). Keep an army while you save for it.", done.call(D.Build.CASTLE) >= 1],
		["BRING DOWN THEIR LORD", "Select soldiers, hold right and draw a line: they form up on it. Then press F and click in the %s. Burn farms with riders on the way. %s" % ["west" if me & 1 else "east", "The enemy Lord's fall wins the war." if sim.sides.size() == 2 else "The war is won when every enemy Lord has fallen."], false],
	]

static func _sentence(text: String) -> String:
	return text.left(1) + text.substr(1).to_lower()

func _refresh_guide(delta: float) -> void:
	_guide.visible = FeudConfig.guide and game.sim.winner < 0 and not FeudConfig.watch
	if not _guide.visible:
		return
	var steps := _steps()
	if _step < 0:
		_step = 0
	if steps[_step][2]:
		_step_done += delta
		if _step_done > 0.6 and _step < steps.size() - 1:
			_step += 1
			_step_done = 0.0
			Audio.flat("front_confirm", -8.0)
	_guide_count.text = "FIRST STEPS   %d / %d" % [_step + 1, steps.size()]
	_guide_title.text = _sentence(steps[_step][0])
	if _guide_text.text != steps[_step][1]:
		_guide_text.text = steps[_step][1]
		_guide.reset_size.call_deferred()
		_guide_bar.queue_redraw()

func alert(text: String, color := TEXT) -> void:
	var l := _message(16, color)
	l.text = text
	_alerts.add_child(l)
	while _alerts.get_child_count() > 3:
		var old := _alerts.get_child(0)
		_alerts.remove_child(old)
		old.queue_free()
	var t := l.create_tween()
	t.tween_interval(3.2)
	t.tween_property(l, "modulate:a", 0.0, 0.6)
	t.tween_callback(l.queue_free)

# --- Marks over the field ----------------------------------------------------------------

static func icon(on: CanvasItem, type: int, at: Vector2, r: float, col: Color) -> void:
	match type:
		D.Unit.LORD:
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(-r, r * 0.7), at + Vector2(-r, -r * 0.6), at + Vector2(-r * 0.45, 0), at + Vector2(0, -r * 0.9),
				at + Vector2(r * 0.45, 0), at + Vector2(r, -r * 0.6), at + Vector2(r, r * 0.7)]), col)
		D.Unit.SPEARS:
			on.draw_line(at + Vector2(-r * 0.7, r * 0.9), at + Vector2(r * 0.4, -r * 0.35), col, r * 0.3)
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(r * 0.9, -r), at + Vector2(r * 0.7, r * 0.05), at + Vector2(-r * 0.1, -r * 0.6)]), col)
		D.Unit.ARCHERS:
			on.draw_arc(at + Vector2(-r * 0.5, 0), r, -1.25, 1.25, 10, col, r * 0.28)
			on.draw_line(at + Vector2(-r, 0), at + Vector2(r, 0), col, r * 0.24)
			on.draw_line(at + Vector2(-r * 0.2, -r * 0.92), at + Vector2(-r * 0.2, r * 0.92), col, r * 0.12)
		D.Unit.AXES:
			on.draw_line(at + Vector2(-r * 0.6, r), at + Vector2(r * 0.35, -r * 0.8), col, r * 0.26)
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.05, -r * 0.95), at + Vector2(r * 0.85, -r * 0.75), at + Vector2(r, r * 0.25), at + Vector2(r * 0.1, -r * 0.1)]), col)
		D.Unit.MONKS:
			on.draw_line(at + Vector2(0, -r), at + Vector2(0, r), col, r * 0.36)
			on.draw_line(at + Vector2(-r * 0.65, -r * 0.35), at + Vector2(r * 0.65, -r * 0.35), col, r * 0.36)
		D.Unit.ARMS:
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.8, -r * 0.85), at + Vector2(r * 0.8, -r * 0.85), at + Vector2(r * 0.8, r * 0.1), at + Vector2(0, r), at + Vector2(-r * 0.8, r * 0.1)]), col)
		D.Unit.CROSSBOWS:
			on.draw_line(at + Vector2(0, -r), at + Vector2(0, r), col, r * 0.3)
			on.draw_arc(at + Vector2(0, r * 0.35), r, PI * 1.12, PI * 1.88, 10, col, r * 0.28)
			on.draw_line(at + Vector2(-r * 0.9, 0), at + Vector2(r * 0.9, 0), col, r * 0.12)
		D.Unit.BASTION:
			on.draw_rect(Rect2(at + Vector2(-r * 0.7, -r * 0.45), Vector2(r * 1.4, r * 1.1)), col)
			for i in 3:
				on.draw_rect(Rect2(at + Vector2(-r * 0.7 + i * r * 0.525, -r * 0.95), Vector2(r * 0.35, r * 0.55)), col)
			on.draw_circle(at + Vector2(-r * 0.5, r * 0.85), r * 0.3, col)
			on.draw_circle(at + Vector2(r * 0.5, r * 0.85), r * 0.3, col)
		D.Unit.ELEPHANTS:
			on.draw_circle(at + Vector2(-r * 0.25, -r * 0.2), r * 0.75, col)
			on.draw_arc(at + Vector2(r * 0.95, -r * 0.1), r * 0.6, PI * 0.35, PI * 1.05, 8, col, r * 0.32)
			on.draw_rect(Rect2(at + Vector2(-r * 0.9, 0), Vector2(r * 0.4, r * 0.95)), col)
			on.draw_rect(Rect2(at + Vector2(-r * 0.05, 0), Vector2(r * 0.4, r * 0.95)), col)
		D.Unit.WARWOLF:
			on.draw_line(at + Vector2(-r, r * 0.2), at + Vector2(r * 0.7, -r * 0.9), col, r * 0.34)
			on.draw_circle(at + Vector2(r * 0.8, -r * 0.8), r * 0.38, col)
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.8, r), at + Vector2(0, -r * 0.4), at + Vector2(r * 0.8, r)]), col)
		D.Unit.KNIGHTS:
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.7, r), at + Vector2(-r * 0.75, -r * 0.3), at + Vector2(-r * 0.1, -r), at + Vector2(r * 0.95, -r * 0.05), at + Vector2(r * 0.65, r * 0.4), at + Vector2(r * 0.05, r * 0.15), at + Vector2(r * 0.35, r)]), col)
		D.Unit.TREBUCHET:
			on.draw_line(at + Vector2(-r, r * 0.35), at + Vector2(r * 0.8, -r), col, r * 0.26)
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.7, r), at + Vector2(0, -r * 0.35), at + Vector2(r * 0.7, r)]), col)
			on.draw_rect(Rect2(at + Vector2(-r * 1.15, r * 0.1), Vector2(r * 0.55, r * 0.55)), col)
		D.Unit.RIDERS:
			on.draw_arc(at + Vector2(0, -r * 0.05), r * 0.72, PI * 0.8, PI * 2.2, 12, col, r * 0.42)
		D.Unit.MASONS:
			on.draw_line(at + Vector2(-r * 0.6, r * 0.9), at + Vector2(r * 0.25, -r * 0.2), col, r * 0.28)
			on.draw_line(at + Vector2(-r * 0.35, -r * 0.7), at + Vector2(r * 0.85, r * 0.35), col, r * 0.62)

func _draw_marks() -> void:
	var sim: FeudSim = game.sim
	var view: FeudView = game.view
	var screen := Rect2(Vector2(-40, -40), marks.size + Vector2(80, 80))
	var chosen: Dictionary = view.selected
	# Where the chosen ones are going: one line for all who go to about the same place.
	var ways := {}
	for id: int in chosen:
		var c: FeudSim.Unit = sim.units.get(id)
		if c == null or c.side != game.me:
			var y: FeudSim.Building = sim.buildings.get(id)
			if y != null and y.rally != Vector2.INF and y.side == game.me:
				_dash(game.to_screen(y.pos), game.to_screen(y.rally), Color(GOLD, 0.7))
				marks.draw_circle(game.to_screen(y.rally), 5.0, Color(GOLD, 0.8), false, 2.0)
			continue
		var from := view.unit_pos(id, game.blend)
		var left := Vector2.ZERO   # half the size of the building the line sets out from
		for o: Dictionary in c.orders:
			var to := _goal(o)
			var half := _site_half(c.side, o)
			var hot := int(o.do) in [FeudSim.Do.FIGHT, FeudSim.Do.ATTACK, FeudSim.Do.CAST]
			var way := [Vector2i(from / 14.0), Vector2i(to / 14.0), hot, to if half != Vector2.ZERO else Vector2.ZERO]
			if not ways.has(way):
				ways[way] = [Vector2.ZERO, Vector2.ZERO, 0]
			ways[way][0] += _edge(from, left, to)
			ways[way][1] += _edge(to, half, from)
			ways[way][2] += 1
			if half == Vector2.ZERO:   # a building has its outline instead
				marks.draw_circle(game.to_screen(to), 2.5, Color(BAD if hot else GOOD, 0.7))
			from = to
			left = half
	for way: Array in ways:
		var w: Array = ways[way]
		_dash(game.to_screen(w[0] / w[2]), game.to_screen(w[1] / w[2]), Color(BAD if way[2] else GOOD, 0.6 if way[3] == Vector2.ZERO else 0.35))
	# Where building is planned or will go on, numbered along the chosen builders' chain.
	var sites := {}   # middle -> [half its size, step, the chosen ones work on it: it is begun, or needs repair]
	var rounds := {}  # and of the circles to collect in: middle -> [radius, colour]
	for c: FeudSim.Unit in sim.units.values():
		if c.side != game.me:
			continue
		var chain := []
		for o: Dictionary in c.orders:
			if int(o.do) == FeudSim.Do.COLLECT and chosen.has(c.id):
				rounds[o.pos] = [o.radius, _take_color(o.what)]
				if not chain.has(o.pos):
					chain.append(o.pos)
				if not sites.has(o.pos):
					sites[o.pos] = [Vector2.ZERO, 0, false]
			var b := sim.site_of(c.side, o)
			var half := _site_half(c.side, o)
			if half != Vector2.ZERO and (chosen.has(c.id) or b == null or not b.done()):
				if not chain.has(o.pos):
					chain.append(o.pos)
				if not sites.has(o.pos):
					sites[o.pos] = [half, 0, false]
				if chosen.has(c.id) and b != null:
					sites[o.pos][2] = true
		if chosen.has(c.id) and chain.size() > 1:
			for i in chain.size():
				if sites[chain[i]][1] == 0:
					sites[chain[i]][1] = i + 1
	for p: Vector2 in sites:
		if sites[p][2]:
			_brackets(p, sites[p][0], GOLD)
		elif sites[p][0] != Vector2.ZERO:
			_frame(p, sites[p][0], Color(GOOD, 0.8))
	for f: Array in game.flashes:   # builders were just sent there: brackets close on it
		var k: float = f[2] / game.FLASH
		_brackets(f[0], f[1] + Vector2.ONE * 3.5 * (1.0 - k) * (1.0 - k), Color(GOLD, minf(1.0, 0.6 + k)))
	for p: Vector2 in rounds:
		_circle(p, rounds[p][0], Color(rounds[p][1], 0.7), 2.0)
	if game.hover != null:
		_frame(game.hover.pos, Vector2(game.hover.size) * FeudMap.TILE * 0.5 + Vector2(0.4, 0.4), GOLD, 0.25)
	var big: float = game.zoom_out()   # 0 near, 1 far: far away the signs matter more than the men
	for b: FeudSim.Building in sim.buildings.values():
		var at: Vector2 = game.to_screen(b.pos, 5.0)
		if not screen.has_point(at) or game.is_foe(b.side) and not view.shows_spot(b.pos):
			continue
		if not b.done():
			_bar(at, 54.0, b.progress, GOLD)
		elif b.hp < b.hp_max * 0.98 or chosen.has(b.id):
			_bar(at, 54.0, b.hp / b.hp_max, BAD if game.is_foe(b.side) else GOOD)
		if b.side == game.me and b.loops.has(true):
			var mark := at - Vector2(0, 17)
			marks.draw_circle(mark, 11.0, Color(0.05, 0.04, 0.03, 0.85))
			loop_sign(marks, mark, 5.5, LOOP)
	for p: Vector2 in sites:
		if sites[p][2]:
			var hammer: Vector2 = game.to_screen(p, 1.5) + Vector2(15.0 if sites[p][1] > 0 else 0.0, 0)
			marks.draw_circle(hammer, 13.0, Color(0.05, 0.04, 0.03, 0.85))
			marks.draw_arc(hammer, 13.0, 0, TAU, 24, GOLD, 2.0, true)
			icon(marks, D.Unit.MASONS, hammer, 7.5, GOLD)
		if sites[p][1] > 0:
			var at: Vector2 = game.to_screen(p, 1.5) - Vector2(15.0 if sites[p][2] else 0.0, 0)
			marks.draw_circle(at, 13.0, Color(0.05, 0.04, 0.03, 0.85))
			marks.draw_arc(at, 13.0, 0, TAU, 24, GOOD, 2.0, true)
			marks.draw_string(UiTheme.bold_font(), at + Vector2(-13, 6), str(sites[p][1]), HORIZONTAL_ALIGNMENT_CENTER, 26, 17, Color.WHITE)
	for c: FeudSim.Unit in sim.units.values():
		if not view.shows(c):
			continue
		var great: bool = c.data().has("great")
		var chief := c.type == D.Unit.LORD
		var at: Vector2 = game.to_screen(view.unit_pos(c.id, game.blend), c.data().get("tall", 3.2 if c.radius < 1.0 else (4.6 if not chief else 5.4)))
		if not screen.has_point(at):
			continue
		var on := chosen.has(c.id)
		var side: Color = FeudView.SIDE_COLORS[c.side]
		# Close by the men speak for themselves; from high up each needs his sign.
		if great or chief or big > 0.42:
			var r := (6.0 if not great and not chief else 11.0) + big * 1.5
			marks.draw_circle(at, r * 1.4, Color(0.05, 0.04, 0.03, 0.85))
			marks.draw_circle(at, r * 1.25, side.darkened(0.25))
			if on:
				marks.draw_arc(at, r * 1.4, 0, TAU, 16, Color.WHITE, 1.5, true)
			icon(marks, c.type, at, r * 0.76, Color("#fff4dd"))
			if chief and game.many():
				var who: String = game.name_of(c.side)
				var from := at + Vector2(-90, -r * 1.4 - 6.0 - c.rank * 4.0)
				marks.draw_string_outline(UiTheme.bold_font(), from, who, HORIZONTAL_ALIGNMENT_CENTER, 180, 13, 5, Color(0, 0, 0, 0.8))
				marks.draw_string(UiTheme.bold_font(), from, who, HORIZONTAL_ALIGNMENT_CENTER, 180, 13, side.lightened(0.45))
			at.y += r * 1.4 + 4.0
		for i in c.rank:   # a chevron for every rank
			var tip := at + Vector2(0, -7.0 - i * 4.0) - Vector2(0, 26.0 if great or chief else (17.0 if big > 0.42 else 0.0))
			marks.draw_polyline(PackedVector2Array([tip + Vector2(-5, 3), tip, tip + Vector2(5, 3)]), GOLD, 2.0, true)
		if c.hp < c.hp_max * 0.985 or on and chosen.size() <= 12:
			var share := c.hp / c.hp_max
			_bar(at, 90.0 if great else (44.0 if chief else lerpf(24.0, 16.0, big)), share, BAD if game.is_foe(c.side) else (GOOD if share > 0.4 else FOOD), 6.0 if great or chief else 3.0)
	_draw_idle(big, screen)
	for a: Array in game.pings:
		if a.size() > 2:   # an ally points there
			var beat := fmod(float(a[1]) * 1.4, 1.0)
			_circle(a[0], 1.0 + beat * 4.0, Color(FeudView.SIDE_COLORS[a[2]], 1.0 - beat), 3.0)
			_circle(a[0], 1.0, FeudView.SIDE_COLORS[a[2]], 3.0)
	# What lies on the field, when there is someone to carry it.
	var font := UiTheme.bold_font()
	for p: Dictionary in sim.spoils:
		if float(p.iron) < 8.0 or not view.shows_spot(p.pos):
			continue
		var at: Vector2 = game.to_screen(p.pos, 0.8)
		if screen.has_point(at):
			var text := "%d" % int(p.iron)
			marks.draw_string_outline(font, at + Vector2(-9, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color(0, 0, 0, 0.75))
			marks.draw_string(font, at + Vector2(-9, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, IRON)
	var blow: Vector2 = game.blow_aim()
	if blow != Vector2.INF:
		var lord := sim.lord(game.me)
		if lord != null:
			_circle(lord.pos, D.BLOW_REACH, Color(GOLD, 0.4), 1.5)
			_circle(blow, D.BLOW_RADIUS, Color(BAD, 0.95), 2.5)
	for c: FeudSim.Unit in sim.units.values():
		if not c.orders.is_empty() and int(c.orders[0].do) == FeudSim.Do.BLOW and c.wind > 0.0 and view.shows(c):
			_circle(c.orders[0].pos, D.BLOW_RADIUS, Color(BAD, 0.9), 3.0)
	# Skills at work on the ground: gold is yours, red is where not to stand.
	for z: Dictionary in sim.zones:
		if view.shows_spot(z.pos) or not game.is_foe(z.side):
			var col := BAD if game.is_foe(z.side) else GOLD
			_circle(z.pos, z.r, Color(col, 0.55 + 0.4 * float(float(z.from) > sim.time)), 2.0)
	for c: FeudSim.Unit in sim.units.values():
		if c.goaded > 0.0 and view.shows(c) and sim.units.has(c.goad):   # challenged
			marks.draw_line(game.to_screen(view.unit_pos(c.id, game.blend), 1.5), game.to_screen(view.unit_pos(c.goad, game.blend), 1.5), Color(GOLD, 0.35), 1.5)
	var aim: Dictionary = game.skill_aim()
	if not aim.is_empty() and not (aim.ids as Array).is_empty():
		var k: Dictionary = D.SKILL[aim.type]
		if k.has("radius"):
			_circle(aim.at, k.radius, Color(GOLD, 0.95), 2.5)
		var lanes: Dictionary = sim.charge_lanes(aim.ids, aim.at) if aim.type == D.Unit.KNIGHTS else {}
		for id: int in aim.ids:
			var c: FeudSim.Unit = sim.units[id]
			var off: Vector2 = lanes.get(id, aim.at) - c.pos
			var far := off.length() > float(k.reach)
			var to: Vector2 = c.pos + off.limit_length(k.reach)
			var col := Color(GOLD, 0.15 if c.hush > 0.0 else (0.3 if far else 0.8))
			if aim.type == D.Unit.KNIGHTS:   # the lane each rides down
				var across: Vector2 = off.normalized().orthogonal() * 1.6
				for e: Vector2 in [across, -across]:
					marks.draw_line(game.to_screen(c.pos + e), game.to_screen(to + e), col, 1.5, true)
				marks.draw_polyline(PackedVector2Array([game.to_screen(to + across * 1.6), game.to_screen(to + off.normalized() * 2.5), game.to_screen(to - across * 1.6)]), col, 2.5, true)
			else:
				_dash(game.to_screen(c.pos), game.to_screen(to), Color(col, col.a * 0.4))
	var plan: Dictionary = game.plan()
	if plan.has("spots"):
		var spots: PackedVector2Array = plan.spots
		var kinds: Array = game.kinds()
		kinds.sort()   # a kind keeps its colour while the ranks turn
		for k in spots.size():
			var p := spots[k]
			var type: int = plan.men[k].type
			var col: Color = GOOD if kinds.size() < 2 else KINDS[kinds.find(type) % KINDS.size()]
			var ring := PackedVector2Array()
			for i in 13:
				ring.append(game.to_screen(p + Vector2.from_angle(i * TAU / 12.0) * 0.85))
			marks.draw_colored_polygon(ring.slice(0, 12), Color(col, 0.22))
			marks.draw_polyline(ring, Color(col, 0.95), 1.5, true)
			var r := ring[0].distance_to(ring[6]) * 0.5
			if kinds.size() > 1 and r > 4.0:
				icon(marks, type, game.to_screen(p), minf(r * 0.6, 12.0), col.lightened(0.35))
		if kinds.size() > 1:   # which way is the front
			var a: Vector2 = game.to_screen(plan.middle + plan.face * 2.5)
			var b: Vector2 = game.to_screen(plan.middle + plan.face * 6.0)
			if a.distance_to(b) > 4.0:
				Icons.arrow(marks, (a + b) * 0.5, maxf(a.distance_to(b) * 0.5, 9.0), TEXT, (b - a).normalized())
	elif plan.has("radius"):
		var col := _take_color(plan.what)
		_circle(plan.middle, plan.radius, Color(col, 0.95), 2.5, 0.1)
		marks.draw_circle(game.to_screen(plan.middle), 3.5, col)
		for t: Vector2i in sim.growth(plan.middle, plan.radius, plan.what):
			marks.draw_circle(game.to_screen(FeudMap.center(t), 1.0), 2.5, FOOD if sim.map.at(t) == FeudMap.WOODS else IRON)
	var drag: Rect2 = game.drag_rect()
	if drag.size.length() > 6.0:
		marks.draw_rect(drag, Color(0.6, 1.0, 0.55, 0.12))
		marks.draw_rect(drag, Color(0.7, 1.0, 0.65, 0.9), false, 1.5)

## A hammer asleep in an amber bubble over every builder with nothing to do; one bubble with a
## number for those who stand close together.
func _draw_idle(big: float, screen: Rect2) -> void:
	var signs := []   # [the bubble's tip, how many]
	for c: FeudSim.Unit in game.idle_builders():
		var chief := c.type == D.Unit.LORD
		var tip: Vector2 = game.to_screen(game.view.unit_pos(c.id, game.blend), 5.4 if chief else 3.2)
		if not screen.has_point(tip):
			continue
		# Clear of the health bar, the round sign and the chevrons.
		tip.y -= (19.0 + big * 2.0 if chief else (12.0 if big > 0.42 else 5.0)) + (c.rank * 4.0 + 6.0 if c.rank > 0 else 0.0)
		var found := false
		for s: Array in signs:
			if (s[0] as Vector2).distance_to(tip) < 30.0:
				s[1] += 1
				s[0].y = minf(s[0].y, tip.y)
				found = true
				break
		if not found:
			signs.append([tip, 1])
	var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	var dark := Color("#231705")
	var font := UiTheme.bold_font()
	for s: Array in signs:
		var r := 13.0 + beat * 1.5
		var tip: Vector2 = s[0]
		var at := tip - Vector2(0, r + 5.0)
		marks.draw_circle(at, r + 3.0 + beat * 4.0, Color(FOOD, 0.3 * (1.0 - beat)), true, -1.0, true)
		marks.draw_colored_polygon(PackedVector2Array([at + Vector2(-7, r * 0.7), at + Vector2(7, r * 0.7), tip + Vector2(0, 2)]), dark)
		marks.draw_circle(at, r + 1.8, dark, true, -1.0, true)
		marks.draw_colored_polygon(PackedVector2Array([at + Vector2(-5, r * 0.7), at + Vector2(5, r * 0.7), tip]), FOOD)
		marks.draw_circle(at, r, FOOD, true, -1.0, true)
		icon(marks, D.Unit.MASONS, at + Vector2(-2.5, 1.5), 7.0, dark)
		marks.draw_string(font, at + Vector2(4.0, -2.0), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, dark)
		if s[1] > 1:
			marks.draw_string_outline(font, at + Vector2(r + 4.0, 5.0), "x%d" % s[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, dark)
			marks.draw_string(font, at + Vector2(r + 4.0, 5.0), "x%d" % s[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, FOOD)

## Half the size of the building this order is work on, zero when it is none.
func _site_half(side: int, o: Dictionary) -> Vector2:
	var b: FeudSim.Building = game.sim.site_of(side, o)
	if b == null and int(o.do) != FeudSim.Do.BUILD or b != null and b.done() and int(o.do) == FeudSim.Do.BUILD:
		return Vector2.ZERO
	return Vector2(D.BUILDS[o.build if b == null else b.type].size) * FeudMap.TILE * 0.5

## Where a line from `from` to a building's middle meets its outline.
func _edge(at: Vector2, half: Vector2, from: Vector2) -> Vector2:
	if half == Vector2.ZERO:
		return at
	var off := ((from - at) / half).abs()
	var k := maxf(off.x, off.y)
	return at + (from - at) / k if k > 1.0 else from

## Heavy corners round a building that is being worked on.
func _brackets(at: Vector2, half: Vector2, col: Color) -> void:
	var out := half + Vector2(0.5, 0.5)
	var leg := minf(out.x, out.y) * 0.6
	for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var tip := at + out * k
		var pts := PackedVector2Array([game.to_screen(tip - Vector2(k.x * leg, 0)), game.to_screen(tip), game.to_screen(tip - Vector2(0, k.y * leg))])
		if not pts.has(Vector2(-999, -999)):   # behind the camera
			marks.draw_polyline(pts, Color(0.05, 0.04, 0.03, col.a * 0.7), 7.0, true)
			marks.draw_polyline(pts, col, 4.0, true)

## A building's outline on the ground.
func _frame(at: Vector2, half: Vector2, col: Color, fill := 0.0) -> void:
	var pts := PackedVector2Array()
	for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
		pts.append(game.to_screen(at + half * k))
	if fill > 0.0:
		marks.draw_colored_polygon(pts.slice(0, 4), Color(col, fill))
	marks.draw_polyline(pts, col, 2.0 if fill == 0.0 else 3.0)

## A circle on the ground.
func _circle(at: Vector2, r: float, col: Color, wide: float, fill := 0.0) -> void:
	var ring := PackedVector2Array()
	for i in 33:
		var p: Vector2 = game.to_screen(at + Vector2.from_angle(i * TAU / 32.0) * r)
		if p == Vector2(-999, -999):   # behind the camera: the rest as an open line
			if ring.size() > 1:
				marks.draw_polyline(ring, col, wide, true)
			ring.clear()
			fill = 0.0
			continue
		ring.append(p)
	if ring.size() < 2:
		return
	if fill > 0.0:
		marks.draw_colored_polygon(ring.slice(0, 32), Color(col, fill))
	marks.draw_polyline(ring, col, wide, true)

## Yellow for food, blue for iron, green for both.
static func _take_color(what: int) -> Color:
	return FOOD if what == D.Take.TREES else (GOOD if what & D.Take.TREES else IRON)

func _goal(o: Dictionary) -> Vector2:
	if int(o.do) == FeudSim.Do.ATTACK:
		if game.sim.units.has(int(o.target)):
			return (game.sim.units[int(o.target)] as FeudSim.Unit).pos
		if game.sim.buildings.has(int(o.target)):
			return (game.sim.buildings[int(o.target)] as FeudSim.Building).pos
	return o.pos

func _dash(a: Vector2, b: Vector2, col: Color) -> void:
	if a.distance_to(b) > 4.0 and a.distance_to(b) < 6000.0:
		marks.draw_dashed_line(a, b, col, 2.0, 9.0)

func _bar(at: Vector2, w: float, k: float, col: Color, h := 6.0) -> void:
	var r := Rect2(at - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
	marks.draw_rect(r.grow(1.5 if h > 4.0 else 1.0), Color(0, 0, 0, 0.75))
	marks.draw_rect(Rect2(r.position, Vector2(w * clampf(k, 0, 1), h)), col)

# --- The small map -----------------------------------------------------------------------

func _map_texture() -> ImageTexture:
	_map_bare = game.view.cleared.size()
	var img := Image.create(FeudMap.W, FeudMap.H, false, Image.FORMAT_RGB8)
	for y in FeudMap.H:
		for x in FeudMap.W:
			var t := Vector2i(x, y)
			var c := Color("#4d5a2c")
			match game.sim.map.at(t):
				FeudMap.WATER: c = Color("#28505e")
				FeudMap.FORD: c = Color("#77704f")
				FeudMap.WOODS: c = Color("#2a3a1d")
				FeudMap.ROCK: c = Color("#6a665e")
				FeudMap.CLIFF: c = Color("#5b5145")
				FeudMap.SLOPE: c = Color("#7d6f45")
				FeudMap.BRIDGE: c = Color("#b9ad94")
				_:
					var s: int = game.sim.map.soil[(y / 2) * FeudMap.BW + x / 2]
					if s == 2:
						c = Color("#3f7a2e")
					elif s == 0:
						c = Color("#6d6338")
			img.set_pixel(x, y, relief(game.sim.map, t, c))
	_map_img = img
	return ImageTexture.create_from_image(img)

## Hills on the small map: lit from the upper left, and brighter the higher they lie.
static func relief(map: FeudMap, t: Vector2i, c: Color) -> Color:
	if not map.hilly or map.at(t) in [FeudMap.WATER, FeudMap.BRIDGE]:
		return c
	var p := FeudMap.center(t)
	var lit := clampf((map.height(p + Vector2(1, 1)) - map.height(p - Vector2(1, 1))) * 0.16, -0.45, 0.45)
	var k := 1.0 + lit + clampf((map.height(p) - map.level) * 0.03, -0.25, 0.3)
	return Color(c.r * k, c.g * k, c.b * k)

func _draw_map() -> void:
	if game == null or game.sim == null:
		return
	if _map_tex == null:
		_map_tex = _map_texture()
	var bare: Array[Vector2i] = game.view.cleared
	if _map_bare < bare.size():
		while _map_bare < bare.size():
			_map_img.set_pixelv(bare[_map_bare], relief(game.sim.map, bare[_map_bare], Color("#6d6338")))
			_map_bare += 1
		_map_tex.update(_map_img)
	var sim: FeudSim = game.sim
	var k := minimap.size / FeudMap.SIZE
	minimap.draw_texture_rect(_map_tex, Rect2(Vector2.ZERO, minimap.size), false)
	for v in sim.map.veins:
		minimap.draw_circle((Vector2(v) + Vector2.ONE) * FeudMap.TILE * k, 2.5, Color("#e08a5a"))
	var view: FeudView = game.view
	for f: Vector2i in sim.fields:
		if not view.shows_house(sim.buildings[sim.fields[f]]):
			continue
		minimap.draw_rect(Rect2(Vector2(f) * 4.0 * k, Vector2(4, 4) * k), Color("#e0b84a"))
	for p: Dictionary in sim.spoils:
		if float(p.iron) > 10.0 and (view.eyes < 0 or sim.been(view.eyes, p.pos)):
			minimap.draw_circle((p.pos as Vector2) * k, 1.6, Color.WHITE)
	for b: FeudSim.Building in sim.buildings.values():
		if not view.shows_house(b):
			continue
		var s := Vector2(b.size) * FeudMap.TILE * k
		var c: Color = FeudView.SIDE_COLORS[b.side]
		minimap.draw_rect(Rect2(b.pos * k - s * 0.5, s).grow(0.5), c.darkened(0.15))
	if view.eyes >= 0:
		if _fog_mat == null:
			_fog_mat = ShaderMaterial.new()
			_fog_mat.shader = Shader.new()
			_fog_mat.shader.code = "shader_type canvas_item; void fragment() { COLOR = vec4(0.02, 0.03, 0.05, 0.8 - 0.8 * smoothstep(0.0, 1.0, texture(TEXTURE, UV).r)); }"
			_fog_sheet.material = _fog_mat
		_fog_sheet.texture = view.fog_tex
	_fog_sheet.visible = view.eyes >= 0
	for b: FeudSim.Building in sim.buildings.values():   # a Great Work in the making
		if b.rung and fmod(sim.time, 1.0) < 0.6:
			minimap.draw_circle(b.pos * k, 8.0, Color.WHITE, false, 2.0)
	for c: FeudSim.Unit in sim.units.values():
		if not view.shows(c):
			continue
		var at := c.pos * k
		var big := c.type == D.Unit.LORD
		if c.data().has("great"):
			minimap.draw_circle(at, 7.0, Color.BLACK)
			minimap.draw_circle(at, 5.6, FeudView.SIDE_COLORS[c.side])
			icon(minimap, c.type, at, 3.8, Color.WHITE)
			continue
		minimap.draw_circle(at, 3.6 if big else 2.0, Color.BLACK)
		minimap.draw_circle(at, 2.8 if big else 1.4, Color("#ffd84a") if big and c.side == game.me else (FeudView.SIDE_COLORS[c.side] as Color).lightened(0.25))
	var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	for c: FeudSim.Unit in game.idle_builders():
		minimap.draw_arc(c.pos * k, 5.0 + beat * 2.0, 0, TAU, 16, Color.BLACK, 3.5, true)
		minimap.draw_arc(c.pos * k, 5.0 + beat * 2.0, 0, TAU, 16, FOOD, 2.0, true)
	for a: Array in game.pings:
		var r := 4.0 + fmod(float(a[1]) * 14.0, 14.0)
		minimap.draw_arc((a[0] as Vector2) * k, r, 0, TAU, 20, BAD if a.size() < 3 else FeudView.SIDE_COLORS[a[2]], 2.0)
	var pts := PackedVector2Array()
	for q: Vector2 in game.seen_ground():
		pts.append((q * k).clamp(Vector2.ZERO, minimap.size))
	if pts.size() == 4:
		pts.append(pts[0])
		minimap.draw_polyline(pts, Color(1, 1, 1, 0.85), 1.5)

func _map_input(e: InputEvent) -> void:
	var at := Vector2.INF
	var right := false
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		at = e.position
		right = e.button_index == MOUSE_BUTTON_RIGHT
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and not game.aiming():
		at = e.position
	if at != Vector2.INF:
		minimap.accept_event()
		game.map_click((at / minimap.size * FeudMap.SIZE).clamp(Vector2.ZERO, FeudMap.SIZE), right)

# --- Pause and result --------------------------------------------------------------------

const HELP := [
	["Left click, drag", "select"], ["Right click", "go, work, attack"], ["Hold right and draw", "a battle line, or a circle to collect in"], ["U", "collect: click, or draw a circle"],
	["Shift", "line up orders, train five"], ["Shift + click again", "take a building off the line"], ["Hold Space", "the order comes next, before the rest"], ["Q E R T G B H N J K", "the buttons at the bottom"], ["Alt + key", "skill of themselves, training again and again"],
	["F", "march and fight there"], ["V", "the Lord's great blow"], ["L, or the wheel while drawing", "who stands in front"], ["X", "stop"], ["C", "all soldiers"], ["Tab", "next idle builder"], ["Tap Space", "last alert"],
	["Ctrl + 1-9, then 1-9", "make a group, call it"], ["WASD, screen edge, wheel", "look around, zoom"], ["Alt + click", "with allies: show them a place"]]

## A big panel in the middle: a title over a fine line, then what the caller puts in.
func _sheet(title: String, size: int, color: Color) -> Array:
	var p := _panel(28.0)
	var s := plate(28.0)
	s.bg_color.a = 0.98
	s.shadow_size = 24
	p.add_theme_stylebox_override("panel", s)
	var shade := ColorRect.new()   # the field and the rest of the screen step back
	shade.color = Color(0.02, 0.015, 0.01, 0.55)
	_root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.visible = false
	p.visibility_changed.connect(func() -> void: shade.visible = p.visible)
	_root.add_child(p)
	shade.visible = true
	var v := _column(12)
	p.add_child(v)
	var t := UiTheme.bold(title, size, color)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var line := _drawn(Vector2(0, 9), func(c: Control) -> void:
		var m := c.size * 0.5
		for x: float in [-1.0, 1.0]:
			c.draw_line(m + Vector2(x * 12.0, 0), m + Vector2(x * minf(m.x, 170.0), 0), Color(GOLD, 0.5), 1.0)
		c.draw_colored_polygon(PackedVector2Array([m + Vector2(-5, 0), m + Vector2(0, -4), m + Vector2(5, 0), m + Vector2(0, 4)]), GOLD))
	v.add_child(line)
	return [p, v]

func _build_pause() -> void:
	var sheet := _sheet("PAUSED", 26, GOLD)
	_pause = sheet[0]
	_pause.theme = look()
	_pause.visible = false
	var note := UiTheme.label("", 13, MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sheet[1].add_child(note)
	var sides := _row(32)
	sheet[1].add_child(sides)
	var v := _column(10)
	v.custom_minimum_size = Vector2(300, 0)
	sides.add_child(v)
	_pause_first = UiTheme.button("RESUME", toggle_pause)
	v.add_child(_pause_first)
	v.add_child(UiTheme.button("SHOW FIRST STEPS", func() -> void:
		FeudConfig.guide = true
		FeudConfig.save()
		toggle_pause()))
	var picture := FeudLook.picker(300.0)
	picture.changed.connect(func(_i: int) -> void: game.view.redress())
	v.add_child(picture)
	_again = UiTheme.button("START OVER", func() -> void: game.again())
	v.add_child(_again)
	v.add_child(UiTheme.button(Party.leave_label("LEAVE THE WAR"), func() -> void: game.leave_game()))
	_line(sides)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 6)
	sides.add_child(g)
	for row: Array in HELP:
		var l := UiTheme.bold(row[0], 13, GOLD)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		g.add_child(l)
		g.add_child(UiTheme.label(row[1], 13, TEXT))
	_gp = GamePause.attach(self, _pause, toggle_pause, {"note": note, "countdown": false, "online_note": "The war goes on behind this menu.", "party_parent": v, "party_width": 300})
	for c in v.get_children():
		if c is SoundSliders:   # it brings the shared theme along
			c.theme = look()

func toggle_pause() -> void:
	if _results != null:
		return
	paused = not paused
	_pause.visible = paused
	_gp.sync(paused)
	_again.visible = game.can_again()
	_again.text = "BACK TO THE LOBBY" if game.has_lobby() else "START OVER"
	_tip.visible = false
	if paused:
		_pause.reset_size()
		_pause.position = (_root.size - _pause.size) * 0.5
		_pause_first.grab_focus()

func show_result(won: bool, note: String, history: Array) -> void:
	_warn.visible = false
	_hint.visible = false
	_tip.visible = false
	var sheet := _sheet("VICTORY" if won else ("YOUR LORD HAS FALLEN" if game.sim.sides.size() == 2 else "DEFEAT"), 38 if won or game.sim.sides.size() > 2 else 30, GOLD if won else BAD)
	_results = sheet[0]
	var v: VBoxContainer = sheet[1]
	v.custom_minimum_size.x = 560
	var sub := UiTheme.label(note, 15, TEXT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(caps("IRON IN THE FIELD, MINUTE BY MINUTE"))
	var graph := Control.new()
	graph.custom_minimum_size = Vector2(560, 120)
	graph.draw.connect(func() -> void: _draw_graph(graph, history))
	v.add_child(graph)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 24)
	v.add_child(g)
	# Yours first, then your allies, then the enemies.
	var order: Array = range(game.sim.sides.size())
	order.sort_custom(func(a: int, b: int) -> bool: return [int(game.is_foe(a)), int(a != game.me), a] < [int(game.is_foe(b)), int(b != game.me), b])
	g.columns = order.size() + 1
	var rows := [[""] + order.map(func(i: int) -> String: return ("YOU" if i == game.me else (game.name_of(i).trim_suffix(" (bot)").to_upper() if game.many() else "RIVAL")))]
	for what: Array in [["Iron mined", "mined"], ["Iron from spoils", "spoils"], ["Men raised", "trained"], ["Iron of men lost", "lost"], ["Fields burnt", "burnt"]]:
		rows.append([what[0]] + order.map(func(i: int) -> float: return game.sim.sides[i].stats[what[1]]))
	for row: Array in rows:
		for i in row.size():
			var l: Label
			if row[0] == "":
				l = caps(row[i], 11, DIM if i == 0 else (FeudView.SIDE_COLORS[order[i - 1]] as Color).lightened(0.2))
			else:
				l = UiTheme.label(row[i], 15, MUTED) if i == 0 else UiTheme.bold(_thousands(int(row[i])), 15)
			if i == 0:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			else:
				l.custom_minimum_size.x = 90
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			g.add_child(l)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var again := UiTheme.button(Party.leave_label("BACK TO MENU"), func() -> void: game.leave_game(), 220)
	if game.can_again():
		h.add_child(again)
		again = UiTheme.button("BACK TO THE LOBBY" if game.has_lobby() else "FIGHT AGAIN", func() -> void: game.again(), 220)
		h.add_child(again)
		h.move_child(again, 0)
	else:
		h.add_child(again)
		var wait := UiTheme.label("The host can call everybody back to the lobby.", 13, MUTED)
		wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(wait)
	again.grab_focus.call_deferred()
	await get_tree().process_frame
	if is_instance_valid(_results):
		_results.reset_size()
		_results.position = (_root.size - _results.size) * 0.5

func _draw_graph(on: Control, history: Array) -> void:
	on.draw_rect(Rect2(Vector2.ZERO, on.size), Color(0, 0, 0, 0.35))
	if history.size() < 2:
		return
	var top := 100.0
	for h: Vector2 in history:
		top = maxf(top, maxf(h.x, h.y))
	for s in 2:   # the teams
		var pts := PackedVector2Array()
		for i in history.size():
			pts.append(Vector2(on.size.x * i / (history.size() - 1), on.size.y - 4.0 - (on.size.y - 10.0) * (history[i] as Vector2)[s] / top))
		on.draw_polyline(pts, FeudView.SIDE_COLORS[s], 2.5, true)
