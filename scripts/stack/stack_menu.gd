extends Control
## Teeterline's own menu (scenes/stack_menu.tscn), reached from the GAMES
## hub. Behind it a bot builds a tower against the dusk. PLAY joins a
## Teeterline game on the network with room, else hosts one with the bots
## picked under CUSTOM GAME; COUCH puts 2-4 builders on split screen; JOIN
## lists LAN games and takes an address. Mouse, keyboard and gamepad.

const GAME := "res://scenes/stack.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "couch", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const WOOD := Color("#ffb86b")

var _pages := {}
var _page := "home"
var _play: Button
var _status: Label
var _cancel: Button
var _heavy: Font
var _bold: Font
var _busy := false
var _quick_pending := false
var _quick_joining := false
var _quick_deadline := 0.0
var _lan_list: VBoxContainer
var _home_list: VBoxContainer
var _address_edit: LineEdit
var _name_edit: LineEdit
var _couch := PackedStringArray()
var _couch_slots: Array[Label] = []
var _couch_start: Button
var _port_edit: LineEdit
# The live tower behind the menu.
var _world: SubViewport
var _tower: StackTower
var _bot: StackBot
var _view: StackView
var _t := 0.0

func _ready() -> void:
	StackConfig.ensure()
	StackConfig.quick = false
	Settings.last_game = "stack"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("stack_menu_loop")
	_build_backdrop()
	_build()
	Net.session_started.connect(_go_to_game)
	Net.joined.connect(_go_to_game)
	Net.session_ended.connect(_on_session_ended)
	Lan.games_changed.connect(_sync_games)
	if not Settings.auto_host and Settings.auto_join == "":
		Lan.listen(true)
	_sync_games()
	if Settings.menu_notice != "":
		_set_status(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	elif Party.active():
		_set_status("Party of %d: set the rules, then PLAY starts Teeterline for everyone." % Party.get_party().roster.size(), UiTheme.ACCENT_2)
	_open_page(Settings.menu_page if Settings.menu_page in ["custom", "couch", "join", "howto"] else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred(StackConfig.couch)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	Lan.listen(false)
	StackConfig.save()
	Settings.save()

# --- Backdrop: a board that plays itself ---------------------------------------------

func _build_backdrop() -> void:
	_world = StackWorld.make()
	add_child(_world)
	_tower = StackTower.new(0)
	_world.add_child(_tower)
	_tower.reset(randi_range(1, 1 << 30), "survival", 99.0)
	_tower.practice = true
	_tower.start()
	_bot = StackBot.new(_tower, 1, randi())
	_view = StackView.new()
	_view.player_name = ""
	_view.sky = randi() % StackArt.SKIES.size()
	_view.color = Player.COLORS[3]
	_view.mode = "survival"
	_view.big = true
	_view.bare = true
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_view.offset_left = -560
	var grad := Gradient.new()
	grad.set_color(0, Color(0.06, 0.03, 0.1, 0.96))
	grad.set_color(1, Color(0.06, 0.03, 0.1, 0.0))
	grad.set_offset(1, 0.6)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _physics_process(delta: float) -> void:
	if _tower == null:
		return
	_bot.drive(delta)
	_tower.step(delta)
	for e: Array in _tower.events:
		if e[0] == "drop" and not _tower.pieces.is_empty():
			var p := _tower.pieces[_tower.pieces.size() - 1]
			_view.puff(Vector2(p.body.position.x, -p.body.position.y) / StackTower.PX, 0.5)
	_tower.events.clear()
	# A tall tower or a bad one starts over.
	if _tower.height > 22.0 or _tower.falls > 6:
		_tower.reset(randi_range(1, 1 << 30), "survival", 99.0)
		_tower.practice = true
		_tower.start()

func _process(delta: float) -> void:
	_t += delta
	if _view != null:
		_view.rows = _tower.rows()
		_view.height = _tower.height
		_view.lives = 3
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not _best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_host_quick()

# --- Layout -------------------------------------------------------------------------

func _build() -> void:
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56 if side in ["left", "right"] else 40)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 44)
	margin.add_child(row)
	row.add_child(_build_left())
	var host := Control.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(host)
	_pages.home = _build_home()
	_pages.custom = _build_custom()
	_pages.couch = _build_couch()
	_pages.join = _build_join()
	_pages.howto = _build_howto()
	for key: String in PAGES:
		var p: Control = _pages[key]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT if key == "home" else Control.PRESET_FULL_RECT)
		if key == "home":
			p.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
			p.offset_left = -440
		p.visible = false

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 390
	col.add_theme_constant_override("separation", 6)
	var title := UiTheme.label("TEETERLINE", 66, WOOD)
	title.add_theme_font_override("font", _heavy)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color("#2a1030"))
	col.add_child(title)
	var tag := UiTheme.label("Stack wobbly blocks on your own little plinth. Race to the ribbon or outlast everyone, and hex the leader.", 16, Color("#e8d2e8"))
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	_play = Button.new()
	_play.text = "PLAY"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 78)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 38)
	for st in ["normal", "hover", "pressed", "focus"]:
		var base := Color("#b0523e")
		var bgc := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else WOOD, 10, 3 if st == "focus" else 0, 10)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	col.add_child(_play)
	# The quick-play bot level (SkillLadder), right-aligned in the button.
	var lvl := UiTheme.label("" if Party.active() else SkillLadder.label("stack"), 15, Color(1, 1, 1, 0.8))
	lvl.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	lvl.offset_left = -170
	lvl.offset_right = -22
	lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lvl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lvl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(lvl)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 8
	col.add_child(gap2)
	col.add_child(_nav_button("CUSTOM GAME", "custom"))
	col.add_child(_nav_button("COUCH PARTY", "couch"))
	col.add_child(_nav_button("JOIN GAME", "join"))
	col.add_child(_nav_button("HOW TO PLAY", "howto"))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var status_row := HBoxContainer.new()
	_status = UiTheme.label("", 15, UiTheme.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status)
	_cancel = _button("Cancel", _cancel_session, 96)
	_cancel.visible = false
	status_row.add_child(_cancel)
	col.add_child(status_row)
	var back := _nav_button("◂  ALL GAMES", "", _switch_to_shooter)
	back.add_theme_color_override("font_color", UiTheme.ACCENT)
	col.add_child(back)
	col.add_child(_nav_button("QUIT", "", func() -> void: Audio.quit_game()))
	return col

func _nav_button(text: String, key: String, action: Callable = Callable()) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_font_override("font", _bold)
	for st in ["normal", "hover", "pressed", "focus"]:
		var s := UiTheme.box(Color(1, 1, 1, 0.0 if st == "normal" else 0.07), Color.TRANSPARENT, 4, 0, 6)
		s.border_color = WOOD if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#ecdcec"))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		if action.is_valid():
			action.call()
		else:
			_open_page(key, true))
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _button(text: String, cb: Callable, min_w := 0.0, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	if accent:
		b.add_theme_stylebox_override("normal", UiTheme.box(Color("#7a3a2e"), WOOD, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color("#b0523e"), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.07, 0.04, 0.1, 0.9), Color("#5a3a68"), 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = WOOD
	mark.custom_minimum_size = Vector2(6, 30)
	head.add_child(mark)
	var t := UiTheme.label(title, 28, UiTheme.TEXT)
	t.add_theme_font_override("font", _heavy)
	head.add_child(t)
	v.add_child(head)
	if subtitle != "":
		var s := UiTheme.label(subtitle, 15, UiTheme.MUTED)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(s)
	return [panel, v]

func _row(caption: String, control: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var l := UiTheme.label(caption, 16, UiTheme.MUTED)
	l.custom_minimum_size.x = 150
	h.add_child(l)
	h.add_child(control)
	return h

func _stepper(opts: Array, current: int, cb: Callable) -> Stepper:
	var s := Stepper.new()
	s.setup(opts, current, 240.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		StackConfig.save())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

# --- Pages ---------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("YOUR RECORDS", "")
	var v: VBoxContainer = f[1]
	for row: Array in [["Tallest tower", "%.1f m" % StackConfig.best_height if StackConfig.best_height > 0.0 else "—"],
			["Matches won", str(StackConfig.match_wins) if StackConfig.match_wins > 0 else "—"]]:
		var h := HBoxContainer.new()
		var l := UiTheme.label(str(row[0]), 17, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(UiTheme.label(str(row[1]), 17, UiTheme.ACCENT_2))
		v.add_child(h)
	v.add_child(UiTheme.section("GAMES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	v.add_child(_home_list)
	var quick_bots := StackConfig.bots if StackConfig.bots > 0 else 3
	var note := UiTheme.label("PLAY joins one of these if it has room, otherwise it starts yours with %d %s (they get harder as you win)." % [quick_bots, SkillLadder.label("stack").to_lower()], 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var wrap := VBoxContainer.new()
	wrap.add_child(f[0])
	return wrap

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Everyone gets the same blocks in the same order, on their own plinth. Mixed matches alternate a race and a survival round; round wins take the match.")
	var v: VBoxContainer = f[1]
	var bots: Array = []
	for n in range(8):
		bots.append(bots_text(n))
	v.add_child(_row("Bots", _stepper(bots, clampi(StackConfig.bots, 0, 7), func(i: int) -> void: StackConfig.bots = i)))
	v.add_child(_row("Bot skill", _stepper(["Easy", "Normal", "Hard"], StackConfig.skill, func(i: int) -> void: StackConfig.skill = i)))
	var modes: Array = []
	for m: String in StackConfig.MODES:
		modes.append(StackConfig.MODE_NAMES[m])
	v.add_child(_row("Mode", _stepper(modes, maxi(0, StackConfig.MODES.find(StackConfig.mode)), func(i: int) -> void: StackConfig.mode = StackConfig.MODES[i])))
	v.add_child(_row("Match", _stepper(["First to 1", "First to 2", "First to 3", "First to 4", "First to 5"], clampi(StackConfig.wins - 1, 0, 4), func(i: int) -> void: StackConfig.wins = i + 1)))
	v.add_child(_row("Hexes", _stepper(["On", "Off"], 0 if StackConfig.hexes else 1, func(i: int) -> void: StackConfig.hexes = i == 0)))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(240, 40)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_name())
	v.add_child(_row("Your name", _name_edit))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(120, 40)
	v.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN GAME", _host_custom, 220, true))
	buttons.add_child(_button("HOST STEAM LOBBY", _host_steam, 220))
	v.add_child(buttons)
	return f[0]

func _build_couch() -> Control:
	var f := _page_frame("COUCH PARTY", "Two to four builders on this screen, a tower each, side by side. Bots from CUSTOM GAME join in; friends on your network can still drop in.")
	var v: VBoxContainer = f[1]
	var how := UiTheme.label("JOIN by pressing on your device: SPACE (left keyboard), ENTER (right keyboard), A on a gamepad. Leave with Q (left), BACKSPACE (right) or B.", 15, UiTheme.ACCENT_2)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(how)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	for i in range(4):
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.04), Player.COLORS[i].darkened(0.3), 10, 2, 14))
		p.custom_minimum_size = Vector2(0, 86)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l := UiTheme.label("", 18, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		p.add_child(l)
		grid.add_child(p)
		_couch_slots.append(l)
	v.add_child(grid)
	_couch_start = _button("START COUCH PARTY", _start_couch, 260, true)
	v.add_child(_couch_start)
	_sync_couch()
	return f[0]

func _sync_couch() -> void:
	for i in range(_couch_slots.size()):
		var l := _couch_slots[i]
		if i < _couch.size():
			l.text = "P%d  ·  %s\n%s" % [i + 1, StackLocal.device_name(_couch[i]), StackLocal.device_help(_couch[i])]
			l.add_theme_color_override("font_color", Player.COLORS[i].lightened(0.2))
		else:
			l.text = "P%d  ·  press to join" % (i + 1)
			l.add_theme_color_override("font_color", UiTheme.MUTED)
	if _couch_start != null:
		_couch_start.disabled = _couch.size() < 2

func _couch_input(event: InputEvent) -> bool:
	var dev := ""
	var join := false
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_SPACE:
				dev = "keys_a"
				join = true
			KEY_ENTER, KEY_KP_ENTER:
				dev = "keys_b"
				join = true
			KEY_Q:
				dev = "keys_a"
			KEY_BACKSPACE:
				dev = "keys_b"
	var pad := event as InputEventJoypadButton
	if pad != null and pad.pressed:
		if pad.button_index == JOY_BUTTON_A:
			dev = "pad:%d" % pad.device
			join = true
		elif pad.button_index == JOY_BUTTON_B:
			dev = "pad:%d" % pad.device
	if dev == "":
		return false
	var i := _couch.find(dev)
	if join and i < 0 and _couch.size() < 4:
		_couch.append(dev)
		Audio.flat("stack_land", -4.0)
	elif not join and i >= 0:
		_couch.remove_at(i)
		Audio.flat("ui_click", -6.0)
	elif join and i >= 0 and _couch.size() >= 2:
		return false  # already in: let the focused START button take it
	_sync_couch()
	return true

func _start_couch() -> void:
	if _couch.size() < 2:
		_set_status("A couch party needs two players: press on a second device.", UiTheme.ACCENT)
		return
	_host(_couch.duplicate())

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Teeterline games hosted on your network show up here. Or type the host's address.")
	var v: VBoxContainer = f[1]
	_lan_list = VBoxContainer.new()
	_lan_list.add_theme_constant_override("separation", 8)
	v.add_child(_lan_list)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "192.168.1.20 or 192.168.1.20:24690"
	_address_edit.text = Settings.last_address
	_address_edit.custom_minimum_size = Vector2(340, 42)
	row.add_child(_address_edit)
	row.add_child(_button("CONNECT", _join_direct, 140, true))
	v.add_child(UiTheme.section("DIRECT CONNECT"))
	v.add_child(row)
	return f[0]

func _build_howto() -> Control:
	var f := _page_frame("HOW TO PLAY", "")
	var v: VBoxContainer = f[1]
	for line: String in [
		"Blocks fall onto your own little stone plinth. Slide them, turn them and drop them where they should go: the faint outline shows where it will land. The moment a block touches the tower it is real: it wobbles, slides and topples. A block that glows red is sliding loose: steady it or let it go.",
		"Keyboard: A D or ← → slide, W or ↑ turns (Q or . turns back), S or ↓ drops fast, E or ENTER sends a hex. Gamepad: stick or D-pad slides, A turns, X turns back, down drops, Y sends a hex.",
		"RACE: build up to the gold ribbon and stay over it for 3 seconds. First one there wins; the rest place by height. After 2 minutes the tallest tower wins.",
		"SURVIVAL: three lives. A collapse (blocks falling off close together, within 2.5 s) costs one. Everyone gets a new block on the same beat (the bar under NEXT), and the beat quickens. Last tower standing wins.",
		"HEXES: a clean drop (the block comes to rest flat and nothing falls) fills a pip. Five pips roll a hex: FROST (an icy block), BLOAT (a huge block), GUST (six seconds of wind) or RUSH (three fast blocks). It goes to whoever is leading.",
		"Everyone gets the same blocks in the same order. Build low and wide before you build tall.",
	]:
		var l := UiTheme.label("•  " + line, 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	return f[0]

func _open_page(key: String, focus := false) -> void:
	_page = key if _pages.has(key) else "home"
	for k: String in _pages:
		(_pages[k] as Control).visible = k == _page
	if key == "couch":
		_sync_couch()
	if focus:
		var first := _first_focus(_pages[_page])
		if first != null:
			first.grab_focus()

func _first_focus(node: Node) -> Control:
	for c in node.get_children():
		if c is Control and not (c as Control).visible:
			continue
		if c is Control and (c as Control).focus_mode == Control.FOCUS_ALL and (c is BaseButton or c is LineEdit):
			return c
		var inner := _first_focus(c)
		if inner != null:
			return inner
	return null

func _input(event: InputEvent) -> void:
	if _page == "couch" and not _busy and _couch_input(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _busy or _quick_pending:
			_cancel_session()
		elif _page != "home":
			_open_page("home")
			_play.grab_focus()

# --- Lists ------------------------------------------------------------------------------

func _games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "stack":
			out.append(g)
	return out

func _sync_games() -> void:
	for list: VBoxContainer in [_home_list, _lan_list]:
		if list == null:
			continue
		for c in list.get_children():
			c.queue_free()
		var games := _games()
		if games.is_empty():
			list.add_child(UiTheme.label("None yet. Friends on your network see yours here.", 14, UiTheme.MUTED))
			continue
		for g: Dictionary in games:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var l := UiTheme.label("%s  ·  %s  ·  %d / %d" % [g.name, str(g.map).capitalize(), int(g.players), int(g.max)], 16, UiTheme.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's game…" % g.name), 96, true)
			join.disabled = not Lan.compatible(g) or int(g.players) >= int(g.max)
			row.add_child(join)
			list.add_child(row)

func _best_open() -> Dictionary:
	for g: Dictionary in _games():
		if Lan.compatible(g) and int(g.players) < int(g.max):
			return g
	return {}

# --- Actions ------------------------------------------------------------------------------

func _commit_name() -> void:
	if _name_edit != null:
		Settings.player_name = Settings.clean_name(_name_edit.text)
		_name_edit.text = Settings.player_name
	Settings.save()

func _host_on_free_port() -> bool:
	var base := Settings.port
	for i in range(PORT_TRIES):
		var port := base + i
		var probe := PacketPeerUDP.new()
		var free := probe.bind(port, "*") == OK
		probe.close()
		if free and Net.host_lan(port) == OK:
			return true
	return false

## Hosts a LAN game on a free port (couch: the devices of the local players).
func _host(couch: PackedStringArray, quick := false) -> void:
	_commit_name()
	StackConfig.couch = couch
	StackConfig.quick = quick
	if not _host_on_free_port():
		StackConfig.couch = PackedStringArray()
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom() -> void:
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_host(PackedStringArray())

func _host_steam() -> void:
	_commit_name()
	StackConfig.couch = PackedStringArray()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _quick() -> void:
	if _busy or _quick_pending:
		return
	_commit_name()
	if Party.active():
		_host_quick()  # starts it for the party on the party's connection
		return
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for games on your network…")
		return
	_quick_decide()

func _quick_decide() -> void:
	_quick_pending = false
	var g := _best_open()
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		_join_address(str(g.address), int(g.port), "Joining %s's game…" % g.name)
		return
	_host_quick()

func _host_quick() -> void:
	_quick_joining = false
	# A party plays the party's game, not the ladder.
	_host(PackedStringArray(), not Party.active())

func _join_direct() -> void:
	var text := _address_edit.text.strip_edges()
	if text == "":
		_set_status("Enter the host's address.", UiTheme.ACCENT)
		return
	var address := text
	var port := Settings.port
	var colon := text.rfind(":")
	if colon > 0 and text.count(":") == 1:
		address = text.substr(0, colon)
		port = text.substr(colon + 1).to_int()
	Settings.last_address = text
	_join_address(address, port, "Connecting to %s:%d…" % [address, port])

func _join_address(address: String, port: int, text: String) -> void:
	if Party.active():
		_set_status("You're in a party: PLAY or a HOST button starts Teeterline for everyone.", UiTheme.ACCENT)
		return
	StackConfig.couch = PackedStringArray()
	_commit_name()
	if Net.join_lan(address, port) != OK:
		_quick_joining = false
		_set_status("Could not start joining.", UiTheme.ACCENT)
		return
	_set_busy(text)

func _cancel_session() -> void:
	_quick_pending = false
	_quick_joining = false
	if Net.active() and not Party.active():
		Net.leave()
	_set_status("Cancelled", UiTheme.MUTED)

func _set_busy(text: String) -> void:
	_busy = true
	_set_status(text, UiTheme.ACCENT_2)
	_cancel.visible = true

func _set_status(text: String, col: Color) -> void:
	if col != UiTheme.ACCENT_2:
		_busy = false
		_cancel.visible = false
	_status.text = text
	_status.add_theme_color_override("font_color", col)

func _on_session_ended(reason: String) -> void:
	if _quick_joining:
		_host_quick()
		return
	_set_status(reason, UiTheme.ACCENT)

## Hosting or welcomed: the welcome says which game the host plays.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "stack")) if Net.is_client() else "stack"
	var scene := GAME if game == "stack" else Games.scene_for(game)
	get_tree().change_scene_to_file.call_deferred(scene if scene != "" else ARENA)

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
