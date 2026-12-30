class_name FeudHud
extends CanvasLayer
## Feudline's screen: stores and income on top, the map bottom left, what is selected and what it
## can do bottom centre, first steps and alerts, the pause menu and the result. Marks over
## soldiers (health, from far off their kind) are drawn by `marks`. The game (feudline.gd) does the work.

const D = preload("res://scripts/feud/feud_data.gd")
const IRON := Color("#a9c3dc")
const FOOD := Color("#f0c25a")
const GOOD := Color("#8fe07a")
const BAD := Color("#ff6a57")
const GOLD := Color("#e8c37a")
const LOOP := Color("#7fd0f5")   # what repeats
const PANEL := Color(0.075, 0.06, 0.045, 0.9)
const EDGE := Color("#6b5434")
const MAP_SIZE := Vector2(256, 165)
const KEYS := ["Q", "E", "R", "T", "G", "B", "H", "N", "J", "K"]

var game: Node
var marks := Control.new()
var minimap := Control.new()
var _fog_sheet := TextureRect.new()   # darkens the small map where nobody of yours looks
var _fog_mat: ShaderMaterial
var paused := false
var _root := Control.new()
var _iron: Label
var _food: Label
var _iron_flow: Label
var _food_flow: Label
var _iron_bar: ProgressBar
var _food_bar: ProgressBar
var _clock: Label
var _warn: Label
var _idle: Button
var _idle_lit := false
var _card: PanelContainer
var _title: Label
var _info: Label
var _buttons: GridContainer
var _queue: HBoxContainer
var _guide: PanelContainer
var _guide_title: Label
var _guide_text: Label
var _alerts: VBoxContainer
var _hint: Label
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _results: PanelContainer
var _card_key := ""
var _skills := {}         # unit type -> its button's second line
var _map_tex: ImageTexture
var _step := -1
var _step_done := 0.0

func _ready() -> void:
	layer = 5
	_root.theme = UiTheme.get_theme()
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
	_build_pause()

static func plate(pad := 10) -> StyleBoxFlat:
	return UiTheme.box(PANEL, EDGE, 8, 1, pad)

func _panel(pad := 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", plate(pad))
	return p

func _solid(p: PanelContainer) -> void:
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(PANEL, 0.98), EDGE, 12, 1, 26))

# --- Building the screen -----------------------------------------------------------------

func _build_top() -> void:
	var bar := _panel(6)
	_root.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.offset_top = 8
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	bar.add_child(row)
	var a := _store(row, "IRON", IRON, "Mines dig it, and it lies on battlefields. Paid once.")
	_iron = a[0]
	_iron_flow = a[1]
	_iron_bar = a[2]
	var b := _store(row, "FOOD", FOOD, "Grows on fields. Paid for every soldier, and then armies eat: 1 a second for every 100 iron of soldiers.")
	_food = b[0]
	_food_flow = b[1]
	_food_bar = b[2]
	_clock = UiTheme.bold("0:00", 20, UiTheme.TEXT)
	_clock.custom_minimum_size.x = 56
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_clock)
	_idle = _small("", func() -> void: game.select_idle(Input.is_key_pressed(KEY_SHIFT)))
	_idle.tooltip_text = "Builders with nothing to do.  Click or Tab: the next one.  Shift + click or Shift + Tab: all of them"
	_idle.custom_minimum_size.x = 232   # room for the longest text, so the bar never jumps
	_idle.clip_text = true
	_light_idle(false)
	row.add_child(_idle)
	var menu := _small("MENU", toggle_pause)
	row.add_child(menu)
	_warn = UiTheme.bold("", 17, BAD, 6)
	_warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_warn)
	_warn.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_warn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_warn.offset_top = 84
	_alerts = VBoxContainer.new()
	_alerts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_alerts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_alerts)
	_alerts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_alerts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_alerts.offset_top = 112
	_hint = UiTheme.bold("", 16, UiTheme.TEXT, 6)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_hint)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -186

func _store(row: Control, title: String, color: Color, tip: String) -> Array:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.custom_minimum_size.x = 236
	v.tooltip_text = tip
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(v)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)
	h.add_child(UiTheme.bold(title, 14, color))
	var amount := UiTheme.bold("0", 20, UiTheme.TEXT)
	amount.custom_minimum_size.x = 58
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(amount)
	var flow := UiTheme.label("", 14, UiTheme.MUTED)
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(flow)
	var p := ProgressBar.new()
	p.show_percentage = false
	p.custom_minimum_size.y = 7
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("background", UiTheme.box(Color(0, 0, 0, 0.5), Color.TRANSPARENT, 3, 0, 0))
	p.add_theme_stylebox_override("fill", UiTheme.box(color, Color.TRANSPARENT, 3, 0, 0))
	v.add_child(p)
	return [amount, flow, p]

func _small(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color("#2a2118"), EDGE, 6, 1, 5))
	b.add_theme_stylebox_override("hover", UiTheme.box(Color("#3b2e20"), GOLD, 6, 1, 5))
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color("#4a3a27"), GOLD, 6, 1, 5))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -8.0)
		cb.call())
	return b

func _build_map() -> void:
	var p := _panel(4)
	_root.add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_left = 10
	p.offset_bottom = -10
	minimap.custom_minimum_size = MAP_SIZE
	minimap.draw.connect(_draw_map)
	minimap.gui_input.connect(_map_input)
	p.add_child(minimap)
	_fog_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fog_sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fog_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fog_sheet.visible = false
	minimap.add_child(_fog_sheet)

func _build_card() -> void:
	_card = _panel(10)
	_root.add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)   # beside the small map
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_bottom = -10
	_card.offset_left = MAP_SIZE.x + 28
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	_title = UiTheme.bold("", 18, GOLD)
	head.add_child(_title)
	_info = UiTheme.label("", 14, UiTheme.MUTED)
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_info)
	_queue = HBoxContainer.new()
	_queue.add_theme_constant_override("separation", 4)
	v.add_child(_queue)
	_buttons = GridContainer.new()
	_buttons.columns = 6
	_buttons.add_theme_constant_override("h_separation", 6)
	_buttons.add_theme_constant_override("v_separation", 6)
	v.add_child(_buttons)

func _build_guide() -> void:
	_guide = _panel(12)
	_root.add_child(_guide)
	_guide.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_guide.offset_left = 10
	_guide.offset_top = 84
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 268
	_guide.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	_guide_title = UiTheme.bold("", 16, GOLD)
	_guide_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_guide_title)
	h.add_child(_small("HIDE", func() -> void:
		FeudConfig.guide = false
		FeudConfig.save()))
	_guide_text = UiTheme.label("", 15, UiTheme.TEXT)
	_guide_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_guide_text)

# --- Every frame -------------------------------------------------------------------------

func refresh(delta: float) -> void:
	var s: FeudSim.Realm = game.sim.sides[game.me]
	_iron.text = str(int(s.iron))
	_food.text = str(int(s.food))
	_iron_bar.max_value = D.IRON_CAP
	_iron_bar.value = s.iron
	_food_bar.max_value = D.FOOD_CAP
	_food_bar.value = s.food
	_iron_flow.text = "%+.1f%s   -%.1f" % [s.iron_in, "  +%d spoils" % roundi(s.spoils_in) if s.spoils_in > 0.5 else "", s.iron_out]
	_food_flow.text = "%+d   -%d%s" % [roundi(s.food_in), roundi(s.food_out), "   eaten %d" % roundi(s.upkeep) if s.upkeep >= 0.5 else ""]
	_iron_flow.add_theme_color_override("font_color", BAD if s.iron < 5.0 and s.iron_want > s.iron_in + 0.5 else UiTheme.MUTED)
	_food_flow.add_theme_color_override("font_color", BAD if s.food < 5.0 and s.food_want + s.upkeep > s.food_in + 0.5 else UiTheme.MUTED)
	_clock.text = "%d:%02d" % [int(game.sim.time) / 60, int(game.sim.time) % 60]
	var warn := ""
	if s.hungry:
		warn = "YOUR ARMY IS HUNGRY and hits weaker: build farms"
	elif s.food < 5.0 and s.food_want > 1.0:
		warn = "Work is slow: not enough FOOD. Build farms"
	elif s.iron < 5.0 and s.iron_want > 1.0:
		warn = "Work is slow: not enough IRON. Build mines, collect spoils"
	elif s.iron >= D.IRON_CAP - 1.0 and s.food >= D.FOOD_CAP - 1.0:
		warn = "Your stores are full: train more, or build another Muster Yard"
	_warn.text = warn if game.sim.winner < 0 else ""
	var idle: Array = game.idle_builders()
	_idle.text = idle_text(idle)
	if _idle_lit != not idle.is_empty():
		_light_idle(not idle.is_empty())
	_refresh_card()
	_refresh_guide(delta)
	marks.queue_redraw()
	minimap.queue_redraw()
	_hint.text = game.cursor_hint()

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
	var fills := [FOOD, FOOD.lightened(0.25), FOOD.darkened(0.15)] if on else [Color("#2a2118"), Color("#3b2e20"), Color("#4a3a27")]
	var states := ["normal", "hover", "pressed"]
	for i in 3:
		_idle.add_theme_stylebox_override(states[i], UiTheme.box(fills[i], Color("#fff0c4") if on else EDGE, 6, 1, 5))
	for c: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		_idle.add_theme_color_override(c, Color("#231705") if on else UiTheme.DIM)

func _refresh_card() -> void:
	var ids: Array = game.selection()
	var key := ""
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
		elif game.sim.buildings.has(id):
			building = game.sim.buildings[id]
	_card.visible = not ids.is_empty() and game.sim.winner < 0
	if not _card.visible:
		_card_key = ""
		return
	var castle: bool = game.sim.has_done(game.me, D.Build.CASTLE)
	if building != null and counts.is_empty():
		var d := building.data()
		_title.text = str(d.name).to_upper() + ("" if building.side == game.me else "  (ENEMY)")
		if not building.done():
			_info.text = "Being built: %d%%" % int(building.progress * 100.0)
		elif D.is_farm(building.type):
			var gain := 0.0
			for f in building.fields:
				gain += game.sim.field_yield(f)
			_info.text = "%d of %d fields  ·  +%.1f food a second" % [building.fields.size(), D.field_max(building.type), gain * (D.MANOR_YIELD if building.type == D.Build.MANOR else 1.0)]
		elif building.type == D.Build.MARKET and building.side == game.me:
			_info.text = "Trades by itself when one store is much fuller  ·  now: " + str({
				0: "the stores are level, no trade",
				1: "%.1f iron for %.0f food a second" % [D.SELL_IRON[0], D.SELL_IRON[1]],
				-1: "%.0f food for %.1f iron a second" % [D.SELL_FOOD[0], D.SELL_FOOD[1]]}[game.sim.sides[game.me].trade])
		elif building.side == game.me and building.loops.has(true):
			_info.text = "%d / %d  ·  %s" % [int(building.hp), int(building.hp_max), "The whole list repeats for ever" if not building.loops.has(false) else "The blue ones on the list repeat for ever, the others are trained once"]
		else:
			_info.text = "%d / %d  ·  %s" % [int(building.hp), int(building.hp_max), d.tip]
		key = "b%d %s %s %s %s" % [building.id, building.done(), building.queue, building.side, [building.again, building.loops]] + str(game.sim.sides[game.me].craft) + str(castle)
		if key != _card_key:
			_card_key = key
			_fill_building(building)
		if building.queue.size() > 0 and _queue.get_child_count() > 0:
			var first := _queue.get_child(0) as Button
			first.text = "%s %d%%" % [D.order(building.queue[0]).short, int(building.train * 100.0)]
		return
	var kinds := counts.keys()
	kinds.sort_custom(func(a: int, b: int) -> bool: return FeudSim.RANK[a] < FeudSim.RANK[b])
	var one: FeudSim.Unit = game.sim.units.get(ids[0]) if ids.size() == 1 else null
	var foe := key == "foe"
	if kinds.size() == 1:
		var d: Dictionary = D.UNITS[kinds[0]]
		_title.text = (str(d.name) if ids.size() == 1 else D.some(kinds[0], ids.size())).to_upper()
		var text := "%d%% health" % int(hp / maxf(1.0, hp_max) * 100.0)
		if one != null and one.rank > 0:
			text += "  ·  veteran %s, +%d%%" % [D.NUMERALS[one.rank], roundi(D.RANK_GAIN * one.rank * 100.0)]
		if one != null and one.mending:
			text += "  ·  being patched up"
		if kinds[0] == D.Unit.LORD and not foe and one != null and one.rest > 0.0:
			text += "  ·  great blow in %d s" % ceili(one.rest)
		if d.has("beats"):
			text += "  ·  beats %s, fears %s" % [d.beats, d.fears]
		_info.text = text + "  ·  " + str(d.tip)
	else:
		_title.text = "%d SOLDIERS" % ids.size() if not counts.has(D.Unit.MASONS) else "%d MEN" % ids.size()
		_info.text = "%d%% health" % int(hp / maxf(1.0, hp_max) * 100.0)
	if foe:
		_title.text = "ENEMY: " + _title.text
	var auto: Dictionary = game.sim.sides[game.me].auto
	key += "u%s %s %s %s" % [counts, builders, castle, auto]
	if key != _card_key:
		_card_key = key
		_clear(_buttons)
		_clear(_queue)
		_skills.clear()
		if foe:
			return
		if kinds.size() > 1:
			for t: int in kinds:
				_chip(t, counts[t])
		if builders:
			for i in D.BUILDABLE.size():
				var t: int = D.BUILDABLE[i]
				_command(KEYS[i], D.BUILDS[t].name, D.BUILDS[t], func() -> void: game.start_placing(t))
				if D.BUILDS[t].has("needs") and not castle:
					var last := _buttons.get_child(-1) as Button
					last.modulate.a = 0.45
					last.tooltip_text = "Needs a %s.  " % D.BUILDS[D.BUILDS[t].needs].name + last.tooltip_text
		else:
			for i in D.SKILL_ORDER.size():
				if counts.has(D.SKILL_ORDER[i]):
					_skill(KEYS[i], D.SKILL_ORDER[i], auto[D.SKILL_ORDER[i]])
			_command("F", "Fight there", {"tip": "Then click the ground: march, and fight whatever is on the way."}, func() -> void: game.start_fight())
		if counts.has(D.Unit.LORD):
			_command("V", "Great blow", {"iron": 0, "food": int(D.BLOW_FOOD), "tip": "Strikes everyone in a circle close to the Lord and throws them off their feet. Then he rests %d s." % int(D.BLOW_REST)}, func() -> void: game.start_blow())
		_command("X", "Stop", {"tip": "Drop all orders and hold here."}, func() -> void: game.stop())
	for t: int in _skills:
		var ready := 0
		var soon := INF
		for id: int in game.of_kind(t):
			var h: float = (game.sim.units[id] as FeudSim.Unit).hush
			ready += int(h <= 0.0)
			soon = minf(soon, h)
		var l: Label = _skills[t][0]
		l.text = ("%d ready" % ready if ready > 0 else "in %d s" % ceili(soon)) + ("  AUTO" if auto[t] else "")
		l.add_theme_color_override("font_color", GOOD if ready > 0 else UiTheme.DIM)

## One kind among the chosen: a click keeps only them, a right click lets them go.
func _chip(type: int, n: int) -> void:
	var b := _small("     %d" % n, func() -> void: game.narrow(type))
	b.custom_minimum_size = Vector2(54, 28)
	b.tooltip_text = "%s.  Click: only them.  Right click: without them" % D.some(type, n)
	b.draw.connect(func() -> void: icon(b, type, Vector2(16, b.size.y * 0.5), 7.5, GOLD))
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			b.accept_event()
			game.narrow(type, true))
	_queue.add_child(b)

func _skill(key: String, type: int, auto: bool) -> void:
	var k: Dictionary = D.SKILL[type]
	_command(key, k.name, {"tip": "%s  Again after %d s.\nRight click (or Alt + %s): they do it of themselves: %s" % [k.tip, int(k.rest), key, "ON" if auto else "OFF"]}, func() -> void: game.use_skill(type))
	var b := _buttons.get_child(-1) as Button
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, 128.0)
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			b.accept_event()
			game.toggle_auto(type))
	var l := UiTheme.bold("", 12, GOOD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.get_child(0).add_child(l)
	_skills[type] = [l]

func _fill_building(b: FeudSim.Building) -> void:
	_clear(_buttons)
	_clear(_queue)
	if b.side != game.me:
		return
	if b.type == D.Build.SMITHY and b.done():
		_list(b)
		for i in 3:
			var level: int = game.sim.sides[b.side].craft[i]
			var no: String = game.sim.craft_no(b.side, i)
			var d := D.order(D.SMITH + i, level)
			if level >= 3:
				d = {"name": "%s III" % D.CRAFTS[i].name, "tip": ""}
			_command(KEYS[i], d.name, d, func() -> void: game.train(D.SMITH + i))
			if no != "":
				var last := _buttons.get_child(-1) as Button
				last.modulate.a = 0.45
				last.tooltip_text = no + ".  " + last.tooltip_text
	elif D.TRAINS.has(b.type) and b.done():
		_list(b)
		for i in D.TRAINS[b.type].size():
			var t: int = D.TRAINS[b.type][i]
			_command(KEYS[i], D.UNITS[t].name, D.UNITS[t], func() -> void: game.train(t))
			var button := _buttons.get_child(-1) as Button
			button.tooltip_text += "\nRight click (or Alt + %s): train them again and again.  Shift: five" % KEYS[i]
			button.gui_input.connect(func(e: InputEvent) -> void:
				if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
					button.accept_event()
					game.train(t, true))
		_command("B", "Repeat all: %s" % ("ON" if b.again else "OFF"), {"tip": "On: the whole list, and all you add to it, is trained again and again.\nTo repeat only some: right click their button (or Alt + their key)."}, func() -> void: game.repeat())
		if b.again:
			_looped(_buttons.get_child(-1) as Button, false)
	elif b.type != D.Build.KEEP:
		_command("DEL", "Tear down", {"tip": "Gives back most of its iron."}, func() -> void: game.tear_down())

func _list(b: FeudSim.Building) -> void:
	var i := 0
	while i < b.queue.size():   # the one at work, then the rest: several alike in a row on one button
		var n := 1
		while i > 0 and i + n < b.queue.size() and b.queue[i + n] == b.queue[i] and b.loops[i + n] == b.loops[i]:
			n += 1
		var last := i + n - 1
		var chip := _small(str(D.order(b.queue[i]).short) + (" x%d" % n if n > 1 else ""), func() -> void: game.cancel_training(b.id, last))
		chip.tooltip_text = "Repeats for ever.  Click to cancel" if b.loops[i] else "Trained once.  Click to cancel"
		if b.loops[i]:
			_looped(chip)
		_queue.add_child(chip)
		i += n

## Blue, for what repeats; with the sign in front of its text.
func _looped(b: Button, sign_too := true) -> void:
	for state: Array in [["normal", "#1b3140"], ["hover", "#27465a"], ["pressed", "#315870"]]:
		var box := UiTheme.box(Color(state[1]), LOOP, 6, 1, 5)
		if sign_too:
			box.content_margin_left = 25.0
		b.add_theme_stylebox_override(state[0], box)
	if sign_too:
		b.draw.connect(func() -> void: loop_sign(b, Vector2(14, b.size.y * 0.5), 5.5, LOOP))

## Two arrows chasing each other in a ring.
static func loop_sign(on: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	for turn: float in [0.0, PI]:
		on.draw_arc(at, r, turn + 0.35, turn + PI - 0.55, 10, col, r * 0.34, true)
		var tip := turn + PI - 0.55
		var out := Vector2.from_angle(tip)
		var ahead := out.orthogonal() * -1.0
		on.draw_colored_polygon(PackedVector2Array([at + out * r * 1.6, at + out * r + ahead * r * 0.9, at + out * r * 0.4]), col)

func _clear(box: Container) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

func _command(key: String, text: String, d: Dictionary, cb: Callable) -> void:
	var b := _small("", cb)
	b.custom_minimum_size = Vector2(maxf(110.0 if d.has("iron") else 74.0, UiTheme.bold_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 44.0), 48)
	b.tooltip_text = ("%d iron, %d food.  " % [d.iron, d.food] if d.has("iron") else "") + str(d.get("tip", ""))
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	b.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 5)
	h.add_child(UiTheme.keycap(key, 11, GOLD))
	h.add_child(UiTheme.bold(text, 13))
	v.add_child(h)
	if d.has("iron"):
		var c := HBoxContainer.new()
		c.add_theme_constant_override("separation", 9)
		c.alignment = BoxContainer.ALIGNMENT_CENTER
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if int(d.iron) > 0:
			c.add_child(UiTheme.bold(str(d.iron), 13, IRON))
		if int(d.food) > 0:
			c.add_child(UiTheme.bold(str(d.food), 13, FOOD))
		v.add_child(c)
	_buttons.add_child(b)

# --- First steps -------------------------------------------------------------------------

func _steps() -> Array:
	var sim: FeudSim = game.sim
	var me: int = game.me
	var st: Dictionary = sim.sides[me].stats
	var done := func(type: int) -> int: return sim.side_buildings(me, type).filter(func(b: FeudSim.Building) -> bool: return b.done()).size()
	var soldiers := sim.side_units(me).filter(func(c: FeudSim.Unit) -> bool: return D.is_soldier(c.type)).size()
	return [
		["DIG FOR IRON", "Click your Lord (the crowned rider), press Q and click an ore vein: the reddish rocks near your Keep. Build two mines.  %d / 2" % mini(2, done.call(D.Build.MINE)), done.call(D.Build.MINE) >= 2],
		["GROW FOOD", "Press E and place a farm by dark green, flowered land: the best soil. It ploughs new fields by itself, so give it room.", done.call(D.Build.FARM) >= 1],
		["CALL MEN", "Press R to build a Muster Yard. Hold Shift to line up several orders.", done.call(D.Build.YARD) >= 1],
		["RAISE AN ARMY", "Click the yard and train masons to build for you, then soldiers. Spears beat riders, riders beat archers, archers beat axes, axes beat spears. Shift trains five, a right click repeats for ever.  %d / 10 soldiers" % mini(10, soldiers), soldiers >= 10 or st.killed > 150.0],
		["USE THEIR SKILLS", "Choose soldiers with C. Each kind has one skill, on its own key: try E with archers and click on a crowd. Right click a skill's button and they use it of themselves.", soldiers >= 10 and game.sim.units.values().any(func(c: FeudSim.Unit) -> bool: return c.side == me and c.hush > 0.0) or st.killed > 400.0],
		["TAKE THE SPOILS", "The fallen leave their iron on the field. Send masons to the dropped shields with a right click: that is how you push back.  %d / 60 iron" % mini(60, int(st.spoils)), st.spoils >= 60.0],
		["RAISE A CASTLE", "Press G with several builders and place it at home: it trains knights and trebuchets, and lets you dig your mines deeper (B). Keep an army while you save for it.", done.call(D.Build.CASTLE) >= 1],
		["BRING DOWN THEIR LORD", "Select soldiers, hold right and draw a line: they form up on it. Then press F and click in the east. Burn farms with riders on the way. The enemy Lord's fall wins the war.", false],
	]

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
	_guide_title.text = "%d. %s" % [_step + 1, steps[_step][0]]
	_guide_text.text = steps[_step][1]

func alert(text: String, color := UiTheme.TEXT) -> void:
	var l := UiTheme.bold(text, 17, color, 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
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
		for o: Dictionary in c.orders:
			var to := _goal(o)
			var hot := int(o.do) in [FeudSim.Do.FIGHT, FeudSim.Do.ATTACK, FeudSim.Do.CAST]
			var way := [Vector2i(from / 14.0), Vector2i(to / 14.0), hot]
			if not ways.has(way):
				ways[way] = [Vector2.ZERO, Vector2.ZERO, 0]
			ways[way][0] += from
			ways[way][1] += to
			ways[way][2] += 1
			marks.draw_circle(game.to_screen(to), 2.5, Color(BAD if hot else GOOD, 0.7))
			from = to
	for way: Array in ways:
		var w: Array = ways[way]
		_dash(game.to_screen(w[0] / w[2]), game.to_screen(w[1] / w[2]), Color(BAD if way[2] else GOOD, 0.6))
	# Where building is planned or will go on, numbered along the chosen builders' chain.
	var sites := {}   # middle -> [half its size, step]
	for c: FeudSim.Unit in sim.units.values():
		if c.side != game.me:
			continue
		var chain := []
		for o: Dictionary in c.orders:
			var b := sim.site_of(c.side, o)
			if int(o.do) == FeudSim.Do.BUILD and (b == null or not b.done()) or int(o.do) == FeudSim.Do.HELP and b != null and not b.done():
				var half := Vector2(D.BUILDS[o.build if b == null else b.type].size) * FeudMap.TILE * 0.5
				if not chain.has(o.pos):
					chain.append(o.pos)
				if not sites.has(o.pos):
					sites[o.pos] = [half, 0]
		if chosen.has(c.id) and chain.size() > 1:
			for i in chain.size():
				if sites[chain[i]][1] == 0:
					sites[chain[i]][1] = i + 1
	for p: Vector2 in sites:
		_frame(p, sites[p][0], Color(GOOD, 0.8))
	if game.hover != null:
		_frame(game.hover.pos, Vector2(game.hover.size) * FeudMap.TILE * 0.5 + Vector2(0.4, 0.4), GOLD, 0.25)
	var big: float = game.zoom_out()   # 0 near, 1 far: far away the signs matter more than the men
	for b: FeudSim.Building in sim.buildings.values():
		var at: Vector2 = game.to_screen(b.pos, 5.0)
		if not screen.has_point(at) or b.side != game.me and not view.shows_spot(b.pos):
			continue
		if not b.done():
			_bar(at, 54.0, b.progress, GOLD)
		elif b.hp < b.hp_max * 0.98 or chosen.has(b.id):
			_bar(at, 54.0, b.hp / b.hp_max, GOOD if b.side == game.me else BAD)
		if b.side == game.me and b.loops.has(true):
			var mark := at - Vector2(0, 17)
			marks.draw_circle(mark, 11.0, Color(0.05, 0.04, 0.03, 0.85))
			loop_sign(marks, mark, 5.5, LOOP)
	for p: Vector2 in sites:
		if sites[p][1] > 0:
			var at: Vector2 = game.to_screen(p, 1.5)
			marks.draw_circle(at, 13.0, Color(0.05, 0.04, 0.03, 0.85))
			marks.draw_arc(at, 13.0, 0, TAU, 24, GOOD, 2.0, true)
			marks.draw_string(UiTheme.bold_font(), at + Vector2(-13, 6), str(sites[p][1]), HORIZONTAL_ALIGNMENT_CENTER, 26, 17, Color.WHITE)
	for c: FeudSim.Unit in sim.units.values():
		if not view.shows(c):
			continue
		var great: bool = c.data().has("great")
		var chief := c.type == D.Unit.LORD
		var at: Vector2 = game.to_screen(view.unit_pos(c.id, game.blend) if c.inside == 0 else sim.buildings[c.inside].pos, 12.0 if c.inside != 0 else c.data().get("tall", 3.2 if c.radius < 1.0 else (4.6 if not chief else 5.4)))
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
			at.y += r * 1.4 + 4.0
		for i in c.rank:   # a chevron for every rank
			var tip := at + Vector2(0, -7.0 - i * 4.0) - Vector2(0, 26.0 if great or chief else (17.0 if big > 0.42 else 0.0))
			marks.draw_polyline(PackedVector2Array([tip + Vector2(-5, 3), tip, tip + Vector2(5, 3)]), GOLD, 2.0, true)
		if c.hp < c.hp_max * 0.985 or on and chosen.size() <= 12:
			var share := c.hp / c.hp_max
			_bar(at, 90.0 if great else (44.0 if chief else lerpf(24.0, 16.0, big)), share, (GOOD if share > 0.4 else FOOD) if c.side == game.me else BAD, 6.0 if great or chief else 3.0)
	_draw_idle(big, screen)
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
		if view.shows_spot(z.pos) or z.side == game.me:
			var col := GOLD if z.side == game.me else BAD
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
		for p in spots:
			var ring := PackedVector2Array()
			for i in 13:
				ring.append(game.to_screen(p + Vector2.from_angle(i * TAU / 12.0) * 0.85))
			marks.draw_colored_polygon(ring.slice(0, 12), Color(GOOD, 0.22))
			marks.draw_polyline(ring, Color(GOOD, 0.95), 1.5, true)
	elif plan.has("middle"):
		_circle(plan.middle, plan.radius, Color(IRON, 0.95), 2.0)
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

## A building's outline on the ground.
func _frame(at: Vector2, half: Vector2, col: Color, fill := 0.0) -> void:
	var pts := PackedVector2Array()
	for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
		pts.append(game.to_screen(at + half * k))
	if fill > 0.0:
		marks.draw_colored_polygon(pts.slice(0, 4), Color(col, fill))
	marks.draw_polyline(pts, col, 2.0 if fill == 0.0 else 3.0)

## A circle on the ground.
func _circle(at: Vector2, r: float, col: Color, wide: float) -> void:
	var ring := PackedVector2Array()
	for i in 33:
		ring.append(game.to_screen(at + Vector2.from_angle(i * TAU / 32.0) * r))
	marks.draw_polyline(ring, col, wide, true)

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
				_:
					var s: int = game.sim.map.soil[(y / 2) * FeudMap.BW + x / 2]
					if s == 2:
						c = Color("#3f7a2e")
					elif s == 0:
						c = Color("#6d6338")
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

func _draw_map() -> void:
	if game == null or game.sim == null:
		return
	if _map_tex == null:
		_map_tex = _map_texture()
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
		minimap.draw_arc((a[0] as Vector2) * k, r, 0, TAU, 20, BAD, 2.0)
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

func _build_pause() -> void:
	_pause = _panel(26)
	_solid(_pause)
	_pause.theme = UiTheme.get_theme()
	_pause.visible = false
	_root.add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(360, 0)
	_pause.add_child(v)
	var title := UiTheme.display("PAUSED", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var note := UiTheme.label("", 14, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
	_pause_first = UiTheme.button("RESUME", toggle_pause)
	v.add_child(_pause_first)
	var keys := UiTheme.label("WASD or the screen's edge: look around  ·  wheel: zoom\nLeft drag: select  ·  right click: go, work, attack\nHold right and draw: a battle line, or what masons collect\nF: fight there  ·  V: the Lord's great blow  ·  X: stop  ·  Shift: line up orders\nQ E R T G B H N J: the soldiers' skills  ·  Alt + key: they use it of themselves\nIn a yard, Alt + key or right click: train it again and again  ·  B: repeat all\nC: all soldiers  ·  Tab: idle builders  ·  Space: last alert\nCtrl + 1-9: make a group  ·  1-9: call it", 14, UiTheme.MUTED)
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(keys)
	v.add_child(UiTheme.button("SHOW FIRST STEPS", func() -> void:
		FeudConfig.guide = true
		FeudConfig.save()
		toggle_pause()))
	v.add_child(UiTheme.button("START OVER", func() -> void: game.again()))
	v.add_child(UiTheme.button(Party.leave_label("LEAVE THE WAR"), func() -> void: game.leave_game()))
	_gp = GamePause.attach(self, _pause, toggle_pause, {"note": note, "countdown": false, "party_parent": v, "party_width": 360})

func toggle_pause() -> void:
	if _results != null:
		return
	paused = not paused
	_pause.visible = paused
	_gp.sync(paused)
	if paused:
		_pause.reset_size()
		_pause.position = (_root.size - _pause.size) * 0.5
		_pause_first.grab_focus()

func show_result(won: bool, note: String, history: Array) -> void:
	_results = _panel(26)
	_solid(_results)
	_root.add_child(_results)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size.x = 560
	_results.add_child(v)
	var t := UiTheme.display("VICTORY" if won else "YOUR LORD HAS FALLEN", 44 if won else 36, GOLD if won else BAD, 8)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub := UiTheme.label(note, 16, UiTheme.TEXT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(UiTheme.section("IRON IN THE FIELD, MINUTE BY MINUTE"))
	var graph := Control.new()
	graph.custom_minimum_size = Vector2(560, 120)
	graph.draw.connect(func() -> void: _draw_graph(graph, history))
	v.add_child(graph)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 40)
	v.add_child(g)
	var mine: Dictionary = game.sim.sides[game.me].stats
	var theirs: Dictionary = game.sim.sides[1 - game.me].stats
	for row: Array in [["", "YOU", "RIVAL"], ["Iron mined", mine.mined, theirs.mined], ["Iron from spoils", mine.spoils, theirs.spoils], ["Men raised", mine.trained, theirs.trained],
			["Iron of men lost", mine.lost, theirs.lost], ["Fields burnt", mine.burnt, theirs.burnt]]:
		for i in 3:
			var l := UiTheme.label(str(row[i]) if row[i] is String else str(int(row[i])), 16, UiTheme.MUTED if i == 0 or row[0] == "" else UiTheme.TEXT)
			if i == 0:
				l.custom_minimum_size.x = 260
			g.add_child(l)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var again := UiTheme.button("FIGHT AGAIN", func() -> void: game.again(), 200)
	h.add_child(again)
	h.add_child(UiTheme.button(Party.leave_label("BACK TO MENU"), func() -> void: game.leave_game(), 200))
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
	for s in 2:
		var pts := PackedVector2Array()
		for i in history.size():
			pts.append(Vector2(on.size.x * i / (history.size() - 1), on.size.y - 4.0 - (on.size.y - 10.0) * (history[i] as Vector2)[s] / top))
		on.draw_polyline(pts, FeudView.SIDE_COLORS[s], 2.5, true)
