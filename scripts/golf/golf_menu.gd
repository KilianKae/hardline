extends Control
## Puttline's title screen (scenes/golf_menu.tscn), shaped like the other
## games' menus: QUICK GAME (join a Puttline game on the network, or start
## one with bots at once), CUSTOM GAME (bots, skill, 9 or 3 holes, LAN or
## Steam), JOIN GAME, HOW TO PLAY, and a way back to Hardline. Mouse,
## keyboard and pad.

const GOLF := "res://scenes/golf.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "couch", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const SKILLS := ["Easy", "Normal", "Hard"]
const ACCENT := Color("#5fd38a")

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
var _quick_joining := false
var _quick_deadline := 0.0
var _t := 0.0
var _bots_steps: Array[Stepper] = []
var _port_edit: LineEdit
var _lan_list: VBoxContainer
var _home_list: VBoxContainer
var _address_edit: LineEdit
var _name_edit: LineEdit
var _rules: Label

func _ready() -> void:
	Settings.last_game = "golf"
	GolfConfig.ensure()
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("golf_menu_loop")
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
		_host_auto.call_deferred()
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick_game.call_deferred()

var _to_game := false

func _exit_tree() -> void:
	if not _to_game or Net.is_client():
		GolfConfig.drop_warm_course()  # not hosting: stop laying it out
	Lan.listen(false)
	Settings.save()
	GolfConfig.save()

# --- Building ---------------------------------------------------------------------------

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
	_pages.custom = _build_custom()
	_pages.couch = _build_couch()
	_pages.join = _build_join()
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
	col.add_child(Logo.new())
	_play = Button.new()
	_play.text = "QUICK GAME"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 36)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := ACCENT.darkened(0.5) if st == "normal" else (ACCENT.darkened(0.3) if st == "hover" else (ACCENT.darkened(0.65) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else ACCENT, 10, 3 if st == "focus" else 0, 10)
		s.skew = Vector2(0.12, 0)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick_game())
	col.add_child(_play)
	_ladder = UiTheme.label("", 15, Color("#ffd24a"))
	col.add_child(_ladder)
	_nav.home = _play
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("CUSTOM GAME", "custom"))
	col.add_child(_nav_button("COUCH GAME", "couch"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(ACCENT.darkened(0.55), ACCENT, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(ACCENT.darkened(0.35), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.07, 0.09, 0.93), UiTheme.PANEL_EDGE, 14, 1, 24))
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
	l.custom_minimum_size.x = 130
	h.add_child(l)
	h.add_child(control)
	return h

func _stepper(opts: Array, current: int, cb: Callable) -> Stepper:
	var s := Stepper.new()
	s.setup(opts, current, 230.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		GolfConfig.save()
		_sync_rules())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n == 0 else ("1 bot" if n == 1 else "%d bots" % n)

func _bots_picker() -> Stepper:
	var opts: Array = []
	for n in range(8):
		opts.append(bots_text(n))
	var s := Stepper.new()
	s.setup(opts, clampi(GolfConfig.bots, 0, 7), 230.0)
	s.changed.connect(func(i: int) -> void:
		GolfConfig.bots = i
		GolfConfig.save()
		_sync_rules()
		for other: Stepper in _bots_steps:
			if other != s and other.index != i:
				other.set_index(i))
	_bots_steps.append(s)
	return s

var _best: Label
var _ladder: Label

func _sync_rules() -> void:
	if not Party.active():
		GolfConfig.warm_up_course()  # settings may have changed: warm the right course up
	if _rules == null:
		return
	if _ladder != null:
		_ladder.text = "vs %s  ·  they step up when you win" % SkillLadder.label("golf")
	if _best != null:
		var best_text := ""
		if GolfConfig.course == "gen":
			var bg := GolfConfig.best("gen_quick" if GolfConfig.quick else "gen")
			if bg > 0:
				best_text = "Your best on a new course: %s" % GolfConfig.to_par_text(bg - 1000)
		else:
			var best9 := GolfConfig.best(GolfConfig.course + ("_quick" if GolfConfig.quick else ""))
			if best9 > 0:
				best_text = "Your best round here: %d" % best9
		_best.text = best_text
		_best.visible = best_text != ""
	var what := "A new course every match" if GolfConfig.course == "gen" else str(GolfCourses.course(GolfConfig.course).name)
	var mode_tag := "  ·  Pure Golf" if GolfConfig.pure_golf else ""
	_rules.text = "QUICK GAME: %s  ·  %s%s.  CUSTOM GAME picks your own bots." % [
		what, "quick 3 holes" if GolfConfig.quick else "9 holes", mode_tag]

# --- Pages --------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("MINI GOLF, ALL AT ONCE", "Everyone putts on the same hole at the same time, and the balls knock each other about. Fewest strokes over the course wins. QUICK GAME joins a game on your network, or starts one with bots at once.")
	var v: VBoxContainer = f[1]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	var art := HolePreview.new()
	art.custom_minimum_size = Vector2(260, 200)
	top.add_child(art)
	var who := VBoxContainer.new()
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.add_theme_constant_override("separation", 8)
	who.add_child(UiTheme.section("PLAYING AS"))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(260, 42)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_name())
	_name_edit.focus_exited.connect(_commit_name)
	who.add_child(_name_edit)
	who.add_child(_row("Bots", _bots_picker()))
	_rules = UiTheme.label("", 14, UiTheme.MUTED)
	_rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who.add_child(_rules)
	_best = UiTheme.label("", 14, Color("#ffd24a"))
	who.add_child(_best)
	_sync_rules()
	top.add_child(who)
	v.add_child(top)
	v.add_child(UiTheme.section("PUTTLINE GAMES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 8)
	v.add_child(_home_list)
	var tips := [
		"The meter swings up and back: let go on the way up or on the way down, it's the same putt.",
		"Water costs a stroke and puts you back where you putted from. Knocked in by someone else? No penalty.",
		"Too fast over the cup and it rattles out. Firm is good, but not that firm.",
		"Once more than half the field is down, the clock drops to 20 seconds. Don't dawdle.",
		"The big wheel needs real pace. Too soft and it rolls you straight back.",
		"Every match lays out a new course. The hole names give a hint: a Drawbridge has gates, a Wormhole has a pipe.",
		"A ball that rests on its last stroke is picked up: strokes + 2, at most the limit + 1.",
	]
	var tip := UiTheme.label("TIP  ·  " + str(tips[randi() % tips.size()]), 14, Color("#9aa3b3"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	return f[0]

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Host a Puttline game with your rules. Friends on your network (or Steam friends) join as golfers; a friend who joins mid-round takes over a bot's ball and card.")
	var v: VBoxContainer = f[1]
	v.add_child(_row("Bots", _bots_picker()))
	v.add_child(_row("Bot skill", _stepper(SKILLS, clampi(GolfConfig.skill, 0, 2), func(i: int) -> void: GolfConfig.skill = i)))
	v.add_child(_row("Match", _stepper(["9 holes", "Quick: 3 holes"], 1 if GolfConfig.quick else 0, func(i: int) -> void:
		GolfConfig.quick = i == 1
		_sync_rules())))
	v.add_child(_row("Collisions", _stepper(["Bump on", "No-Collision / Pure Golf"], 1 if GolfConfig.pure_golf else 0, func(i: int) -> void:
		GolfConfig.pure_golf = i == 1)))
	var choices := GolfConfig.course_choices()
	var names: Array = []
	var at := 0
	for i in range(choices.size()):
		names.append(choices[i][1])
		if choices[i][0] == GolfConfig.course:
			at = i
	v.add_child(_row("Course", _stepper(names, at, func(i: int) -> void:
		GolfConfig.course = str(choices[i][0])
		_sync_course_notes())))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(230, 40)
	v.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN GAME", _host_custom_lan, 200, true))
	buttons.add_child(_button("HOST STEAM LOBBY", _host_steam, 200))
	v.add_child(buttons)
	_course_notes = UiTheme.label("", 14, UiTheme.MUTED)
	_course_notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_course_notes)
	_sync_course_notes()
	return f[0]

var _course_notes: Label

func _sync_course_notes() -> void:
	if _course_notes == null:
		return
	if GolfConfig.course == "gen":
		_course_notes.text = "New every match: the host lays out a fresh course each match (pier, neon, dunes, frost or ruins), every hole test-played by bots and set to a fair par. Up to 8 golfers."
	else:
		var c := GolfCourses.course(GolfConfig.course)
		_course_notes.text = "%s: %s The same nine hand-made holes every time. Up to 8 golfers." % [c.name, c.blurb]
	_sync_rules()

var _couch_step: Stepper
var _couch_info: Label

func _build_couch() -> Control:
	var f := _page_frame("COUCH GAME", "2-4 golfers at this screen, all putting at once on the one table: no split screen. P1 has the mouse and W A S D; the others take the arrow keys, I J K L or a gamepad each. Friends on your network can still join, and bots fill the rest.")
	var v: VBoxContainer = f[1]
	_couch_step = _stepper(["2 golfers", "3 golfers", "4 golfers"], 0, func(_i: int) -> void: _sync_couch())
	v.add_child(_row("At this screen", _couch_step))
	v.add_child(_row("Bots", _bots_picker()))
	_couch_info = UiTheme.label("", 15, UiTheme.TEXT)
	_couch_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_couch_info)
	v.add_child(_button("START COUCH GAME", _start_couch, 260, true))
	_sync_couch()
	return f[0]

static func couch_devices(n: int) -> PackedStringArray:
	var out := PackedStringArray(["keys_a", "keys_b"])
	for p: int in Input.get_connected_joypads():
		out.append("pad:%d" % p)
	out.append("keys_c")
	return out.slice(0, clampi(n, 2, 4))

func _sync_couch() -> void:
	if _couch_info == null:
		return
	var lines: Array = []
	var devs := couch_devices(_couch_step.index + 2)
	for i in range(devs.size()):
		lines.append("P%d  ·  %s  ·  %s" % [i + 1, GolfSeat.device_name(devs[i]), GolfSeat.device_help(devs[i])])
	_couch_info.text = "\n".join(lines)

func _start_couch() -> void:
	GolfConfig.quick_play = false
	_commit_name()
	GolfConfig.save()
	GolfConfig.couch = couch_devices(_couch_step.index + 2)
	if not _host_on_free_port():
		GolfConfig.couch = PackedStringArray()
		_set_status("Could not start: the ports are busy.", UiTheme.ACCENT)

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Puttline games hosted on your network show up here. Or type the host's address.")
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
	var rows := [
		["Aim", "Mouse  ·  A D / ← → (Shift: fine)", "Left stick / D-pad"],
		["Power (hold), putt (let go)", "Click / SPACE", "A / RT"],
		["Cancel the putt", "Right click / S", "B"],
		["Start now / rematch (host)", "ENTER", "X"],
		["Menu", "ESC", "START"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 8)
	for head in ["", "KEYBOARD / MOUSE", "GAMEPAD"]:
		grid.add_child(UiTheme.section(head))
	for r: Array in rows:
		grid.add_child(UiTheme.label(r[0], 16, UiTheme.TEXT))
		grid.add_child(UiTheme.label(r[1], 16, UiTheme.ACCENT_2))
		grid.add_child(UiTheme.label(r[2], 16, ACCENT))
	v.add_child(grid)
	var notes := [
		"EVERYONE PUTTS AT ONCE on the same hole. Putt whenever your ball has stopped; balls bounce off each other, so a rival's ball can be a backstop, or knock yours away.",
		"Each hole has a PAR, a STROKE LIMIT and a CLOCK. Not in the cup when your strokes or the clock run out: strokes + 2, at most the limit + 1. Once more than half are down, the clock drops to 20 s.",
		"WATER: +1 stroke and back to where you putted from (free if another ball knocked you in). SAND slows you right down. ARROWS on the felt show which way a ramp pulls.",
		"COUCH GAME: 2-4 golfers at one screen, all on the same table: mouse and W A S D, the arrow keys, I J K L, or a gamepad each.",
		"EVERY MATCH IS A NEW COURSE, laid out and test-played while you warm up on the practice green. The hand-made Sunset Pier is under CUSTOM GAME > Course.",
		"PINWHEELS and TIDE GATES move on a beat: wait for the gap. PIPES carry you under the water. KICKERS jump the lagoon if you hit them hard. The BIG WHEEL needs real pace.",
		"THE CUP: a ball that rolls over it gently drops in; too fast and it rattles out. Fewest strokes over the course wins.",
	]
	for n: String in notes:
		var l := UiTheme.label("•  " + n, 14, UiTheme.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	return f[0]

func _open_page(key: String, focus := false) -> void:
	_page = key if _pages.has(key) else "home"
	for k: String in _pages:
		(_pages[k] as Control).visible = k == _page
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
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _busy or _quick_pending:
			_cancel_session()
		elif _page != "home":
			_open_page("home")
			_play.grab_focus()

# --- Lists ----------------------------------------------------------------------------------

func _golf_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "golf":
			out.append(g)
	return out

func _sync_games() -> void:
	for list: VBoxContainer in [_home_list, _lan_list]:
		if list == null:
			continue
		for c in list.get_children():
			c.queue_free()
		var games := _golf_games()
		if games.is_empty():
			list.add_child(UiTheme.label("No Puttline games found yet. QUICK GAME starts your own; friends on your network see it here.", 14, UiTheme.MUTED))
			continue
		for g: Dictionary in games:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var l := UiTheme.label("%s's game  ·  %s  ·  %d / %d" % [g.name, str(g.map), int(g.players), GolfServer.MAX_PLAYERS], 16, UiTheme.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's game…" % g.name), 96, true)
			join.disabled = not Lan.compatible(g) or int(g.players) >= GolfServer.MAX_PLAYERS
			row.add_child(join)
			list.add_child(row)

# --- Actions --------------------------------------------------------------------------------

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

func _host_auto() -> void:
	if Net.host_lan(Settings.port) != OK:
		_set_status("Could not host on port %d" % Settings.port, UiTheme.ACCENT)

func _quick_game() -> void:
	if _busy or _quick_pending:
		return
	GolfConfig.couch = PackedStringArray()
	# Bots from the ladder (only matters if this machine ends up hosting; never in a party).
	GolfConfig.quick_play = not Party.active()
	_commit_name()
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for Puttline games on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _golf_games():
		if Lan.compatible(g) and int(g.players) < GolfServer.MAX_PLAYERS:
			return g
	return {}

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
	GolfConfig.quick_play = not Party.active()
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom_lan() -> void:
	GolfConfig.quick_play = false
	GolfConfig.couch = PackedStringArray()
	_commit_name()
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	Settings.save()
	if Net.host_lan(port) != OK:
		_set_status("Port %d is busy. Try another port." % port, UiTheme.ACCENT)

func _host_steam() -> void:
	GolfConfig.quick_play = false
	GolfConfig.couch = PackedStringArray()
	_commit_name()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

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
	GolfConfig.quick_play = false
	GolfConfig.couch = PackedStringArray()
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

## Hosting or welcomed: a Puttline host's welcome says game "golf"; another
## game's host (joined by address) takes us to that game instead.
func _go_to_game() -> void:
	set_process(false)
	_to_game = true
	var game := str(Net.welcome_state.get("game", "golf")) if Net.is_client() else "golf"
	var scene := GOLF
	if game != "golf":
		scene = Games.scene_for(game)
		if scene == "":
			scene = "res://scenes/arena.tscn"
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)

func _process(delta: float) -> void:
	_t += delta
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not _best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_host_quick()
	_status.modulate.a = 0.7 + 0.3 * sin(_t * 6.0) if _busy else 1.0

# --- Drawn pieces ------------------------------------------------------------------------------

## PUTTLINE: heavy letters, a ball rolling along the underline into a cup.
class Logo extends Control:
	const ACCENT := Color("#5fd38a")
	var _t := 0.0
	func _ready() -> void:
		custom_minimum_size = Vector2(400, 130)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		var f := UiTheme.display_font()
		draw_string(f, Vector2(10, 84), "PUTTLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, ACCENT.darkened(0.6))
		draw_string(f, Vector2(6, 80), "PUTTLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, Color.WHITE)
		var y := 98.0
		draw_line(Vector2(8, y), Vector2(372, y), Color(ACCENT, 0.35), 3.0)
		var cup := Vector2(378, y)
		draw_circle(cup, 7.0, Color("#14181e"))
		draw_arc(cup, 7.0, 0.0, TAU, 16, Color.WHITE, 1.5, true)
		var f2 := fmod(_t * 0.35, 1.0)
		var bx := lerpf(10.0, 378.0, ease(f2, 0.6))
		if f2 < 0.92:
			draw_circle(Vector2(bx, y - 5), 5.0, Color.WHITE)
		draw_string(UiTheme.bold_font(), Vector2(10, 124), "MINI GOLF · EVERYONE PUTTS AT ONCE · 1-8 PLAYERS", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ACCENT)

## A little hole: felt, a pinwheel turning, balls rolling to the cup.
class HolePreview extends Control:
	var _t := 0.0
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_style_box(UiTheme.box(Color("#0f4a5c"), Color(1, 1, 1, 0.08), 10, 1, 0), r)
		var g := r.grow(-26)
		draw_style_box(UiTheme.box(Color("#8b5e3c"), Color.TRANSPARENT, 12, 0, 0), g.grow(14))
		draw_style_box(UiTheme.box(Color("#f3ead8"), Color.TRANSPARENT, 8, 0, 0), g.grow(5))
		draw_rect(g, GolfView.FELT)
		var cup := Vector2(g.end.x - 30, g.get_center().y)
		draw_circle(cup, 9.0, Color.WHITE)
		draw_circle(cup, 7.5, Color("#14181e"))
		draw_line(cup, cup + Vector2(5, -34), Color("#e8e8e8"), 2.0)
		draw_colored_polygon(PackedVector2Array([cup + Vector2(5, -34), cup + Vector2(22, -30 + sin(_t * 4.0) * 2.0), cup + Vector2(6, -24)]), GolfView.FLAG)
		var pc := g.get_center()
		for k in range(3):
			var a := _t * 1.2 + k * TAU / 3.0
			var d := Vector2.from_angle(a)
			draw_line(pc + d * 6.0, pc + d * 44.0, GolfView.BLADE_A if k % 2 == 0 else GolfView.BLADE_B, 8.0)
		draw_circle(pc, 7.0, Color("#f3ead8"))
		for i in range(3):
			var col: Color = Player.COLORS[i]
			var f := fmod(_t * 0.25 + i * 0.33, 1.0)
			var p := Vector2(lerpf(g.position.x + 20, cup.x, ease(f, 0.5)), pc.y + (i - 1) * 40.0 * (1.0 - f))
			if f < 0.95:
				draw_circle(p + Vector2(2, 3), 6.0, Color(0, 0, 0, 0.3))
				draw_circle(p, 6.0, col)
				draw_circle(p - Vector2(2, 2), 2.0, Color(1, 1, 1, 0.7))

## Menu backdrop: the bay at dusk, slow swells.
class Backdrop extends Control:
	var _t := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#0b2a36"))
		for i in range(14):
			var y := size.y * (i + 0.5) / 14.0
			var pts := PackedVector2Array()
			for k in range(33):
				var x := size.x * k / 32.0
				pts.append(Vector2(x, y + sin(x * 0.01 + _t * 0.6 + i) * 6.0))
			draw_polyline(pts, Color(1, 1, 1, 0.025), 2.0, true)
		draw_circle(Vector2(size.x * 0.82, size.y * 0.18), 120.0, Color("#ff9a5a", 0.05))
		draw_circle(Vector2(size.x * 0.82, size.y * 0.18), 70.0, Color("#ffc27a", 0.06))
