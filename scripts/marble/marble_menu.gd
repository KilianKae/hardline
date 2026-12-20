extends Control
## Dropline's menu (scenes/marble_menu.tscn): QUICK RACE (join a marble
## race on the network, or start your own against bots at once), HOST,
## JOIN, COUCH RACE (2-4 players on split screen), MARBLE (name, colour,
## pattern), HOW TO PLAY, and the way back to Hardline. Hosting goes to the
## marble scene; a joined host's welcome says game "marble".

const MARBLE := "res://scenes/marble.tscn"
const RACE := "res://scenes/race.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "join", "couch", "marble", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const ACCENT := Color("#7ad8ff")

var _nav := {}
var _pages := {}
var _page := "home"
var _play: Button
var _status: Label
var _cancel: Button
var _heavy: Font
var _bold: Font
var _busy := false
var _quick_pending := false
## Under QUICK RACE: the bots' level it will use.
var _level: Label
var _quick_joining := false
var _quick_deadline := 0.0
var _lan_list: VBoxContainer
var _address_edit: LineEdit
var _name_edit: LineEdit
var _couch_step: Stepper
var _couch_info: Label
var _swatch: MarbleSwatch
var _t := 0.0

func _ready() -> void:
	print("[marble-time] menu at %.1f s" % (Time.get_ticks_msec() / 1000.0))
	Settings.last_game = "marble"
	MarbleConfig.ensure()
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("race_menu_loop" if not ResourceLoader.exists("res://assets/music/marble_menu_loop.wav") else "marble_menu_loop")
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
	_open_page(Settings.menu_page if Settings.menu_page in PAGES else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred(true)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	Lan.listen(false)
	Settings.save()
	MarbleConfig.save()

# --- Building -----------------------------------------------------------------------------

func _build() -> void:
	var bg := Backdrop.new()
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56 if side in ["left", "right"] else 40)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 44)
	margin.add_child(row)
	row.add_child(_build_left())
	var host := FitBox.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(host)
	_pages.home = _build_home()
	_pages.join = _build_join()
	_pages.couch = _build_couch()
	_pages.marble = _build_marble()
	_pages.howto = _build_howto()
	for key: String in PAGES:
		var p: Control = _pages[key]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.visible = false

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 400
	col.add_theme_constant_override("separation", 6)
	var logo := UiTheme.display("DROPLINE", 64, Color.WHITE, 10)
	col.add_child(logo)
	var tag := UiTheme.bold("MARBLE RACING  ·  UP TO 8 PLAYERS", 15, ACCENT)
	col.add_child(tag)
	var gap0 := Control.new()
	gap0.custom_minimum_size.y = 18
	col.add_child(gap0)
	_play = Button.new()
	_play.text = "QUICK RACE"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 36)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := ACCENT.darkened(0.45) if st == "normal" else (ACCENT.darkened(0.25) if st == "hover" else (ACCENT.darkened(0.6) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else ACCENT, 10, 3 if st == "focus" else 0, 10)
		s.skew = Vector2(0.12, 0)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	col.add_child(_play)
	_nav.home = _play
	_level = UiTheme.bold("", 14, UiTheme.ACCENT_2)
	col.add_child(_level)
	_show_level()
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("HOST A RACE", "", _host))
	col.add_child(_nav_button("JOIN RACE", "join"))
	col.add_child(_nav_button("COUCH RACE", "couch"))
	col.add_child(_nav_button("YOUR MARBLE", "marble"))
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
		var s := UiTheme.box(Color(1, 1, 1, 0.0 if st == "normal" else 0.06), Color.TRANSPARENT, 4, 0, 6)
		s.border_color = ACCENT if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#c3c9d4"))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		if action.is_valid():
			action.call()
		else:
			_open_page(key, true))
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	if key != "":
		_nav[key] = b
	return b

func _button(text: String, cb: Callable, min_w := 0.0, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	if accent:
		b.add_theme_stylebox_override("normal", UiTheme.box(ACCENT.darkened(0.5), ACCENT, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(ACCENT.darkened(0.3), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.93), UiTheme.PANEL_EDGE, 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = ACCENT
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

func _stepper(opts: Array, current: int, on_change: Callable) -> Stepper:
	var s := Stepper.new()
	s.setup(opts, current, 240.0)
	s.changed.connect(func(i: int) -> void:
		on_change.call(i)
		MarbleConfig.save())
	return s

# --- Pages ---------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("ROLL OUT", "QUICK RACE joins a marble race on your network, or starts your own at once, with bots in the empty seats (the Bots row below). A match is %d short courses; points carry from one to the next. Fresh courses are new every race, so nobody knows them by heart." % MarbleConfig.courses)
	var v: VBoxContainer = f[1]
	var bot_opts: Array = [MarbleConfig.bots_text(-1)]
	for n in range(8):
		bot_opts.append(MarbleConfig.bots_text(n))
	v.add_child(_row("Bots", _stepper(bot_opts, MarbleConfig.bots + 1, func(i: int) -> void: MarbleConfig.bots = i - 1)))
	var skill_opts: Array = [MarbleConfig.skill_text(MarbleConfig.ADAPT)]
	for n in range(3):
		skill_opts.append(MarbleConfig.skill_text(n))
	v.add_child(_row("Bot skill", _stepper(skill_opts, MarbleConfig.skill_pick + 1, func(i: int) -> void:
		MarbleConfig.skill_pick = i - 1
		MarbleConfig.save()
		_show_level())))
	v.add_child(_row("Courses", _stepper(["3 courses", "4 courses"], MarbleConfig.courses - 3, func(i: int) -> void: MarbleConfig.courses = i + 3)))
	v.add_child(_row("Tracks", _stepper(["Fresh every race", "Classic four"], 0 if MarbleConfig.fresh else 1, func(i: int) -> void:
		MarbleConfig.fresh = i == 0
		MarbleConfig.save())))
	var fresh_l := UiTheme.label("Fresh: a new course every race in one of six themes (meadow terraces, copper machinery, glacier ice, dusk planks, canyon jumps, lagoon boardwalks), with a checkpoint before every hard bit.", 14, UiTheme.MUTED)
	fresh_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(fresh_l)
	v.add_child(UiTheme.section("THE CLASSIC COURSES"))
	for id: String in CourseDefs.ids():
		var d: Dictionary = CourseDefs.DEFS[id]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		var dot := ColorRect.new()
		dot.color = MarbleView.THEMES[str(d.theme)].floor
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(dot)
		var n := UiTheme.bold(str(d.name), 17, UiTheme.TEXT)
		n.custom_minimum_size.x = 170
		h.add_child(n)
		var b := UiTheme.label(str(d.blurb), 14, UiTheme.MUTED)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h.add_child(b)
		var best := MarbleConfig.best_time(id)
		h.add_child(UiTheme.bold("best %s" % RaceHud.clock(best) if best > 0.0 else "no time yet", 14, UiTheme.ACCENT_2 if best > 0.0 else UiTheme.DIM))
		v.add_child(h)
	var wins := MarbleConfig.match_wins()
	if wins > 0:
		v.add_child(UiTheme.label("Matches won: %d" % wins, 14, UiTheme.ACCENT_2))
	v.add_child(UiTheme.section("RACES ON YOUR NETWORK"))
	_lan_list = VBoxContainer.new()
	v.add_child(_lan_list)
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN RACE", "Marble races on your network show up here. Or type the host's address (ip or ip:port).")
	var v: VBoxContainer = f[1]
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	_address_edit = LineEdit.new()
	_address_edit.text = Settings.last_address
	_address_edit.custom_minimum_size = Vector2(300, 44)
	h.add_child(_address_edit)
	h.add_child(_button("JOIN", _join_direct, 110, true))
	v.add_child(h)
	return f[0]

func _build_couch() -> Control:
	var f := _page_frame("COUCH RACE", "2-4 players on this screen, split. The left keys (W A S D), the right keys (arrows) and each gamepad roll one marble. Online friends can still join; bots fill the rest.")
	var v: VBoxContainer = f[1]
	_couch_step = _stepper(["2 players", "3 players", "4 players"], 0, func(_i: int) -> void: _sync_couch())
	v.add_child(_row("Players", _couch_step))
	_couch_info = UiTheme.label("", 15, UiTheme.TEXT)
	_couch_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_couch_info)
	v.add_child(_button("START COUCH RACE", _start_couch, 260, true))
	_sync_couch()
	return f[0]

func _couch_devices(n: int) -> PackedStringArray:
	var out := PackedStringArray(["keys_a", "keys_b"])
	for p: int in Input.get_connected_joypads():
		out.append("pad:%d" % p)
	while out.size() < n:
		out.append("keys_b" if out.size() % 2 == 1 else "keys_a")
	return out.slice(0, n)

func _sync_couch() -> void:
	if _couch_info == null:
		return
	var devs := _couch_devices(_couch_step.index + 2)
	var lines := []
	for i in range(devs.size()):
		lines.append("P%d  ·  %s  ·  %s" % [i + 1, RaceLocal.device_name(devs[i]), MarbleLocal.device_help(devs[i])])
	_couch_info.text = "\n".join(lines)

func _build_marble() -> Control:
	var f := _page_frame("YOUR MARBLE", "Your name, colour and pattern, as everyone in the race sees them.")
	var v: VBoxContainer = f[1]
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.custom_minimum_size = Vector2(300, 44)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_name())
	_name_edit.focus_exited.connect(_commit_name)
	v.add_child(_row("Name", _name_edit))
	var colors: Array = ["Any"]
	for i in range(Player.COLORS.size()):
		colors.append("Colour %d" % (i + 1))
	v.add_child(_row("Colour", _stepper(colors, Settings.color_pref + 1, func(i: int) -> void:
		Settings.color_pref = i - 1
		Settings.save()
		_swatch.queue_redraw())))
	v.add_child(_row("Pattern", _stepper(MarbleConfig.PATTERNS, MarbleConfig.pattern, func(i: int) -> void:
		MarbleConfig.pattern = i
		_swatch.queue_redraw())))
	_swatch = MarbleSwatch.new()
	_swatch.custom_minimum_size = Vector2(160, 160)
	v.add_child(_swatch)
	return f[0]

func _build_howto() -> Control:
	var f := _page_frame("HOW TO PLAY", "")
	var v: VBoxContainer = f[1]
	for line in [
		"Push your marble with W A S D, the arrows or the left stick. You push, you don't steer: it keeps rolling, so lean against it early to slow down for planks and corners.",
		"Slopes speed you up. Banked chutes pull you to the middle, but a fast marble can ride over the rim.",
		"There are no rails. Roll off an edge and you respawn at the last checkpoint after a moment. A checkpoint arch stands just before every hard bit.",
		"Every race is a new course (or pick the classic four under Tracks). The countdown names what's on it: planks, sweepers, pushers, tilted decks, ice, jumps and shortcuts.",
		"Marbles knock each other with real momentum: hit a rival hard from the side and they go over the edge.",
		"Sweeper arms and pusher blocks sweep right to the edges: slip by behind one or get shoved off. On a tilted deck, lean uphill. Ice is slick: pushing barely changes your line there.",
		"Shortcut planks cut across a corner's void: shorter, no rails. Going round is always safe.",
		"Each course pays 10-8-6-5-4-3-2-1 points by place (half if you don't finish). The most points after the last course wins the match.",
		"Stuck? Hold R (pad Y) to respawn at your checkpoint. Esc pauses (the race goes on).",
	]:
		var l := UiTheme.label("·  " + line, 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	return f[0]

func _open_page(key: String, focus := false) -> void:
	_page = key
	for k: String in PAGES:
		(_pages[k] as Control).visible = k == key
	if focus:
		var first := _first_focus(_pages[key])
		if first != null:
			first.grab_focus.call_deferred()

func _first_focus(node: Node) -> Control:
	for c in node.get_children():
		if c is Control and (c as Control).focus_mode == Control.FOCUS_ALL and (c as Control).visible:
			return c
		var deeper := _first_focus(c)
		if deeper != null:
			return deeper
	return null

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _page != "home":
		_open_page("home")
		_play.grab_focus()
		get_viewport().set_input_as_handled()

# --- Lists ------------------------------------------------------------------------------------

func _marble_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "marble":
			out.append(g)
	return out

func _sync_games() -> void:
	if _lan_list == null:
		return
	for c in _lan_list.get_children():
		c.queue_free()
	var games := _marble_games()
	if games.is_empty():
		_lan_list.add_child(UiTheme.label("No marble races found yet. QUICK RACE starts your own; friends on your network see it here.", 14, UiTheme.MUTED))
		return
	for g: Dictionary in games:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var l := UiTheme.label("%s  ·  %s  ·  %d / %d" % [g.name, CourseDefs.display_name(str(g.map)), int(g.players), int(g.max)], 16, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's race…" % g.name), 96, true)
		join.disabled = not Lan.compatible(g) or int(g.players) >= int(g.max)
		row.add_child(join)
		_lan_list.add_child(row)

# --- Actions ------------------------------------------------------------------------------------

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

## keep_couch: a launch with --host --couch=... keeps its split-screen devices.
## What QUICK RACE will race against, under its button.
func _show_level() -> void:
	if _level == null:
		return
	var lv := MarbleConfig.bot_level()
	var who: String = ["EASY", "NORMAL", "HARD"][lv] + " BOTS"
	_level.text = ("   vs %s  ·  win a match to step up" % who) if MarbleConfig.adapting() and lv < 2 else ("   vs %s" % who)

func _host(keep_couch := false, quick := false) -> void:
	if _busy:
		return
	MarbleConfig.quick = quick
	if not keep_couch:
		Settings.couch_devices = PackedStringArray()
	_commit_name()
	MarbleConfig.save()
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _quick() -> void:
	if _busy or _quick_pending:
		return
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for marble races on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _marble_games():
		if Lan.compatible(g) and int(g.players) < int(g.max):
			return g
	return {}

func _quick_decide() -> void:
	_quick_pending = false
	var g := _best_open()
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		_join_address(str(g.address), int(g.port), "Joining %s's race…" % g.name)
		return
	_host_quick()

func _host_quick() -> void:
	_quick_joining = false
	_busy = false
	_host(false, true)

func _start_couch() -> void:
	MarbleConfig.quick = false
	_commit_name()
	MarbleConfig.save()
	Settings.couch_devices = _couch_devices(_couch_step.index + 2)
	if not _host_on_free_port():
		Settings.couch_devices = PackedStringArray()
		_set_status("Could not start: the ports are busy.", UiTheme.ACCENT)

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
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	if Net.join_lan(address, port) != OK:
		_quick_joining = false
		_set_status("Could not start joining.", UiTheme.ACCENT)
		return
	_set_busy(text)

func _cancel_session() -> void:
	_quick_pending = false
	_quick_joining = false
	if Net.active():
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

## Hosting or welcomed: a marble host's welcome says game "marble"; other
## hosts (joined by address) take us to their own game.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "marble")) if Net.is_client() else "marble"
	var scene := MARBLE
	if game == "race":
		scene = RACE
	elif game != "marble":
		scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)

func _process(delta: float) -> void:
	_t += delta
	# Tests: quit on time, or 30 s late at the most if a session is still
	# starting (a run left in the menu mid-join used to run on for good).
	var up := Time.get_ticks_msec() / 1000.0
	if Settings.quit_after > 0.0 and up >= Settings.quit_after and (not Net.active() or up >= Settings.quit_after + 30.0):
		Settings.quit_after = 0.0
		if Net.active():
			Net.leave()
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not _best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_host_quick()

## The chosen colour and pattern, drawn flat.
class MarbleSwatch extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.42
		var pref := Settings.color_pref
		var col: Color = Player.COLORS[pref] if pref >= 0 else Color("#c9d2e0")
		draw_circle(c + Vector2(6, 8), r, Color(0, 0, 0, 0.35))
		draw_circle(c, r, col)
		match MarbleConfig.pattern:
			0:
				for k in range(3):
					draw_arc(c, r * (0.35 + k * 0.2), k * 1.3, k * 1.3 + 2.2, 24, Color(1, 1, 1, 0.8), r * 0.09)
			1:
				for k in range(-2, 3):
					var y := c.y + k * r * 0.38
					var half := sqrt(maxf(0.0, r * r - (y - c.y) * (y - c.y)))
					draw_line(Vector2(c.x - half, y), Vector2(c.x + half, y), col.darkened(0.5), r * 0.14)
			2:
				for p in [Vector2(-0.4, -0.3), Vector2(0.35, -0.4), Vector2(0.0, 0.1), Vector2(-0.3, 0.45), Vector2(0.45, 0.35)]:
					draw_circle(c + p * r, r * 0.14, Color(1, 0.98, 0.9))
			3:
				draw_circle(c, r, Color(1, 1, 1, 0.25))
				draw_circle(c, r * 0.45, col.lightened(0.3))
		draw_circle(c + Vector2(-r * 0.38, -r * 0.4), r * 0.16, Color(1, 1, 1, 0.75))

## The menu's background: dusk gradient with marbles rolling down terraces.
class Backdrop extends Control:
	var _t := 0.0
	var _balls: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.seed = 1983
		for i in range(14):
			_balls.append([rng.randf(), rng.randf_range(0.3, 1.0), rng.randf_range(14.0, 34.0), rng.randi() % 8, rng.randf_range(0.03, 0.08)])

	func _process(d: float) -> void:
		_t += d
		queue_redraw()

	func _draw() -> void:
		var sz := size
		var top := Color("#141a2e")
		var bottom := Color("#2c1f3d")
		for i in range(24):
			var k := i / 24.0
			draw_rect(Rect2(0, sz.y * k, sz.x, sz.y / 24.0 + 1.0), top.lerp(bottom, k))
		# Terraces: iso steps running down to the right.
		for i in range(7):
			var x := fmod(i * 260.0 + _t * 14.0, sz.x + 520.0) - 260.0
			var y := sz.y * 0.25 + i * 70.0
			var pts := PackedVector2Array([Vector2(x, y), Vector2(x + 220, y + 110), Vector2(x + 130, y + 155), Vector2(x - 90, y + 45)])
			draw_colored_polygon(pts, Color(1, 1, 1, 0.035))
			draw_polyline(PackedVector2Array([pts[3], pts[0], pts[1]]), Color(0.48, 0.85, 1.0, 0.08), 2.0)
		for b: Array in _balls:
			var u := fmod(float(b[0]) + _t * float(b[4]), 1.0)
			var p := Vector2(u * (sz.x + 200.0) - 100.0, sz.y * float(b[1]) + sin(u * 9.0 + float(b[0]) * 10.0) * 30.0 + u * 120.0)
			var col: Color = Player.COLORS[int(b[3])]
			var r := float(b[2])
			draw_circle(p + Vector2(4, 6), r, Color(0, 0, 0, 0.12))
			draw_circle(p, r, Color(col, 0.22))
			draw_circle(p + Vector2(-r * 0.35, -r * 0.35), r * 0.25, Color(1, 1, 1, 0.16))
