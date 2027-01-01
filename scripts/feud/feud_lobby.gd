class_name FeudLobby
extends CanvasLayer
## Feudline's lobby: who sits where, west against east, before a war with others. A click takes a
## bot's seat. The host sets how many fight, the valley, the bots and the fog, and begins.

const Stepper = preload("res://scripts/ui/stepper.gd")
const GOLD := Color("#e8c37a")
const PANEL := Color(0.075, 0.06, 0.045, 0.97)
const EDGE := Color("#6b5434")

var game: Node
var _state := {}
var _cols: Array[VBoxContainer] = []
var _note: Label
var _rules: Label
var _size: Stepper
var _start: Button
var _panel: PanelContainer

func _ready() -> void:
	layer = 6
	var back := ColorRect.new()
	back.color = Color("#17120c")
	add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := FitBox.new()
	root.theme = UiTheme.get_theme()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 24)
	var middle := CenterContainer.new()
	root.add_child(middle)
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.box(PANEL, EDGE, 14, 1, 28))
	middle.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size.x = 820
	_panel.add_child(v)
	var title := UiTheme.display("FEUDLINE", 46, Color("#fff1d6"), 8)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_note = _line(16, UiTheme.MUTED)
	v.add_child(_note)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	v.add_child(row)
	for t in 2:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 8)
		row.add_child(col)
		var head := UiTheme.bold(["THE WEST", "THE EAST"][t], 20, FeudView.SIDE_COLORS[t])
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(head)
		var list := VBoxContainer.new()
		list.add_theme_constant_override("separation", 8)
		col.add_child(list)
		_cols.append(list)
	if Net.is_host():
		_build_host(v)
	else:
		_rules = _line(17, UiTheme.TEXT)
		v.add_child(_rules)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 12)
	v.add_child(foot)
	if Net.is_host():
		_start = UiTheme.button("BEGIN THE WAR", func() -> void: game.host.begin(), 240)
		foot.add_child(_start)
		_start.grab_focus.call_deferred()
		if Net.is_steam():
			foot.add_child(UiTheme.button("INVITE FRIENDS", func() -> void: Net.invite_friends(), 220))
	foot.add_child(UiTheme.button(Party.leave_label("LEAVE"), func() -> void: game.leave_game(), 220))
	if not _state.is_empty():
		show_state(_state)

func _line(size: int, color: Color) -> Label:
	var l := UiTheme.label("", size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _build_host(v: VBoxContainer) -> void:
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 10)
	v.add_child(g)
	var pick := func(caption: String, opts: Array, now: int, then: Callable) -> Stepper:
		var l := UiTheme.label(caption, 16, UiTheme.MUTED)
		l.custom_minimum_size.x = 90
		g.add_child(l)
		var s := Stepper.new()
		s.setup(opts, now, 270.0)
		s.changed.connect(func(i: int) -> void:
			then.call(i)
			FeudConfig.save()
			game.host.tell())
		g.add_child(s)
		return s
	_size = pick.call("Teams", range(1, FeudHost.MOST_LANDS + 1).map(func(n: int) -> String: return "%d v %d" % [n, n]), game.host.lands - 1, func(i: int) -> void:
		game.host.set_lands(i + 1)
		FeudConfig.lands = game.host.lands)
	pick.call("Valley", ["Any valley"] + FeudMap.VALLEYS.map(func(d: Dictionary) -> String: return d.name), FeudConfig.valley, func(i: int) -> void: FeudConfig.valley = i)
	pick.call("Bots", FeudConfig.SKILL_NAMES, FeudConfig.skill, func(i: int) -> void: FeudConfig.skill = i)
	pick.call("Fog of war", ["Off", "On"], int(FeudConfig.fog), func(i: int) -> void: FeudConfig.fog = i == 1)

func show_state(state: Dictionary) -> void:
	_state = state
	if _note == null:
		return
	var seats: Array = state.get("seats", [])
	var people := seats.filter(func(s: Array) -> bool: return int(s[0]) != 0).size()
	if Net.is_host():
		_size.set_index(int(state.lands) - 1)
		_note.text = "Friends on your network find you under PLAY WITH OTHERS. Bots hold every seat nobody takes." if not Net.is_steam() else "Invite your Steam friends. Bots hold every seat nobody takes."
		if people > 1:
			_note.text = "%d players are here. Click a bot's seat to change sides." % people
	else:
		_note.text = "Click a bot's seat to take it. %s begins the war." % state.get("host", "The host")
		_rules.text = "%d v %d   ·   %s   ·   %s bots   ·   fog of war %s" % [state.lands, state.lands,
			"any valley" if int(state.valley) == 0 else str(FeudMap.VALLEYS[clampi(int(state.valley) - 1, 0, FeudMap.VALLEYS.size() - 1)].name), str(FeudConfig.SKILL_NAMES[clampi(int(state.skill), 0, 2)]).to_lower(), "on" if state.fog else "off"]
	var held := -1
	for col in _cols:
		for c in col.get_children():
			if c.has_focus():
				held = int(c.get_meta("seat"))
			col.remove_child(c)
			c.queue_free()
	for i in seats.size():
		var id := int(seats[i][0])
		var b := Button.new()
		b.text = str(seats[i][1]) + ("   (you)" if id == Net.local_id else "")
		b.custom_minimum_size = Vector2(0, 52)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.set_meta("seat", i)
		b.add_theme_font_size_override("font_size", 18)
		b.add_theme_color_override("font_color", UiTheme.MUTED if id == 0 else UiTheme.TEXT)
		b.add_theme_stylebox_override("normal", _box(i, 0.1 if id == 0 else 0.3))
		b.add_theme_stylebox_override("hover", _box(i, 0.22 if id == 0 else 0.3))
		b.add_theme_stylebox_override("pressed", _box(i, 0.4))
		b.pressed.connect(func() -> void:
			Audio.flat("ui_click", -6.0)
			game.take_seat(i))
		_cols[i % 2].add_child(b)
		if held == i:
			b.grab_focus()

func _box(seat: int, fill: float) -> StyleBoxFlat:
	var c: Color = FeudView.SIDE_COLORS[seat]
	var s := UiTheme.box(Color(PANEL.lerp(c, fill), 1.0), c, 8, 0, 10)
	s.border_width_left = 8
	s.content_margin_left = 22
	return s
