extends Control
## Edgeline's menu (scenes/sumo_menu.tscn), Dropline's layout: QUICK PLAY
## (join a sumo match on the network, or start your own at once with bots),
## HOST A MATCH (LAN), HOST STEAM LOBBY, JOIN, COUCH MATCH (2-4 players on
## one screen), YOUR MARBLE, HOW TO PLAY, and the way back to Hardline.
## Hosting goes to the sumo scene; a joined host's welcome says game "sumo".

const SUMO := "res://scenes/sumo.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "join", "couch", "marble", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const SKILLS := ["Easy", "Normal", "Hard"]
const ACCENT := Color("#ff7a4a")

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
var _lan_list: VBoxContainer
var _address_edit: LineEdit
var _name_edit: LineEdit
var _couch_step: Stepper
var _rings_box: VBoxContainer
var _couch_info: Label
var _swatch: Swatch

func _ready() -> void:
	Settings.last_game = "sumo"
	SumoConfig.ensure()
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("sumo_menu_loop" if ResourceLoader.exists("res://assets/music/sumo_menu_loop.wav") else "race_menu_loop")
	_build()
	Net.session_started.connect(_go_to_game)
	Net.joined.connect(_go_to_game)
	Net.session_ended.connect(_on_session_ended)
	Net.steam_lobby_ready.connect(func(_lobby: int) -> void: _set_status("Steam lobby open: invite friends from Steam.", UiTheme.ACCENT_2))
	Lan.games_changed.connect(_sync_games)
	# In a party the party's own connection is the match: no other to find.
	if not Settings.auto_host and Settings.auto_join == "" and not Party.active():
		Lan.listen(true)
	_sync_games()
	if Settings.menu_notice != "":
		_set_status(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	_open_page(Settings.menu_page if Settings.menu_page in PAGES else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		# (--sumo-quick: a test hosting as QUICK PLAY does.)
		_host.call_deferred(true, SumoConfig.quick)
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
	SumoConfig.save()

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
	var host := Control.new()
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
	col.add_child(UiTheme.display("EDGELINE", 64, Color.WHITE, 10))
	col.add_child(UiTheme.bold("SUMO MARBLES  ·  LAST ONE ON THE RING", 15, ACCENT))
	var gap0 := Control.new()
	gap0.custom_minimum_size.y = 18
	col.add_child(gap0)
	_play = Button.new()
	_play.text = "QUICK PLAY"
	# The level quick play's bots are at (it adapts to how you do).
	_play.tooltip_text = SkillLadder.label(SumoConfig.LADDER_ID).capitalize()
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
	for c in ["font_color", "font_focus_color", "font_hover_color"]:
		_play.add_theme_color_override(c, Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	col.add_child(_play)
	var lv := UiTheme.bold("vs %s  ·  or a match on your network" % SkillLadder.label(SumoConfig.LADDER_ID), 13, UiTheme.MUTED)
	col.add_child(lv)
	_nav.home = _play
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("HOST A MATCH", "", _host))
	var steam := _nav_button("HOST STEAM LOBBY", "", _host_steam)
	if not Net.steam_available():
		# Greyed out (as Tiltline does) rather than a button that can only fail.
		steam.disabled = true
		steam.focus_mode = Control.FOCUS_NONE
		steam.tooltip_text = "Steam is not running"
		var off := UiTheme.box(Color(1, 1, 1, 0.0), Color.TRANSPARENT, 4, 0, 6)
		off.content_margin_left = 22
		steam.add_theme_stylebox_override("disabled", off)
		steam.add_theme_color_override("font_disabled_color", Color(UiTheme.MUTED, 0.45))
	col.add_child(steam)
	col.add_child(_nav_button("JOIN MATCH", "join"))
	col.add_child(_nav_button("COUCH MATCH", "couch"))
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
	# Scrolls when a page is taller than the window (the home page at 1600x900).
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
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
		SumoConfig.save())
	return s

## Classic rings and generated pieces in the menu: one clear hue each.
const RING_COLORS := {"stone": Color("#ffcf6a"), "garden": Color("#6fdc5a"), "frost": Color("#7ff2ff"),
	"lotus": Color("#ff8fb8"), "turntable": Color("#b48cff")}
const PIECES := [
	["Shapes", Color("#ffcf6a"), "round, clover, flower, hex or octagon, a ring round a hole, a round with bays bitten out"],
	["Middle", Color("#b48cff"), "tilting plates, a turntable with bars, a long sweeping bar, or a big bumper"],
	["Field", Color("#7ff2ff"), "ice (a band, the rim, spokes, patches) or a ring of bumpers"],
	["Crumble", Color("#ff6a3c"), "from the edge in, petals first, a spiral, whole rings at once, or the middle at half time"],
]

## The rings list: the pieces a new ring is made of, or the classic five.
func _sync_rings() -> void:
	if _rings_box == null:
		return
	for c in _rings_box.get_children():
		c.queue_free()
	if SumoConfig.rings == "classic":
		for id: String in SumoArena.ids():
			var d: Dictionary = SumoArena.DEFS[id]
			_rings_box.add_child(_ring_line(str(d.name), RING_COLORS[id], str(d.blurb)))
	else:
		_rings_box.add_child(UiTheme.label("Every round a fresh ring, fair for every start spot. Its name and what it holds show in the countdown.", 14, UiTheme.TEXT))
		for pc: Array in PIECES:
			_rings_box.add_child(_ring_line(str(pc[0]), pc[1], str(pc[2])))

func _ring_line(title: String, col: Color, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var dot := ColorRect.new()
	dot.color = col
	dot.custom_minimum_size = Vector2(14, 14)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(dot)
	var n := UiTheme.bold(title, 17, UiTheme.TEXT)
	n.custom_minimum_size.x = 170
	h.add_child(n)
	var b := UiTheme.label(text, 14, UiTheme.MUTED)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(b)
	return h

# --- Pages ---------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("STEP ONTO THE RING", "Knock rivals off the edge; the last marble on the ring takes the round. The ring crumbles away, so every round ends, and every round is on a new ring. QUICK PLAY joins a match on your network, or starts a short one against bots that get tougher as you win. HOST A MATCH uses the settings below.")
	var v: VBoxContainer = f[1]
	var bot_opts: Array = [SumoConfig.bots_text(-1)]
	for n in range(8):
		bot_opts.append(SumoConfig.bots_text(n))
	v.add_child(_row("Bots", _stepper(bot_opts, SumoConfig.bots + 1, func(i: int) -> void: SumoConfig.bots = i - 1)))
	v.add_child(_row("Bot skill", _stepper(SKILLS, Settings.bot_skill, func(i: int) -> void:
		Settings.bot_skill = i
		Settings.save())))
	var wins_opts: Array = []
	for w: int in SumoConfig.WINS:
		wins_opts.append("First to %d" % w)
	v.add_child(_row("Match", _stepper(wins_opts, SumoConfig.WINS.find(SumoConfig.wins), func(i: int) -> void: SumoConfig.wins = SumoConfig.WINS[i])))
	var ring_opts := ["Fresh each round", "Classic five"]
	v.add_child(_row("Rings", _stepper(ring_opts, 1 if SumoConfig.rings == "classic" else 0, func(i: int) -> void:
		SumoConfig.rings = "classic" if i == 1 else "gen"
		_sync_rings())))
	var wins := SumoConfig.stat("matches")
	var kos := SumoConfig.stat("kos")
	if wins > 0 or kos > 0:
		v.add_child(UiTheme.label("Matches won: %d  ·  rounds won: %d  ·  knockouts: %d" % [wins, SumoConfig.stat("rounds"), kos], 14, UiTheme.ACCENT_2))
	v.add_child(UiTheme.section("MATCHES ON YOUR NETWORK"))
	_lan_list = VBoxContainer.new()
	v.add_child(_lan_list)
	v.add_child(UiTheme.section("THE RINGS"))
	_rings_box = VBoxContainer.new()
	_rings_box.add_theme_constant_override("separation", 4)
	v.add_child(_rings_box)
	_sync_rings()
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN MATCH", "Sumo matches on your network show up on the first page. Or type the host's address (ip or ip:port). Steam friends join from a Steam invite.")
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
	var f := _page_frame("COUCH MATCH", "2-4 players on this screen, one shared view of the ring. The left keys (W A S D + Space), the right keys (arrows + Enter) and each gamepad (stick + A) roll one marble. Online friends can still join; bots fill the rest.")
	var v: VBoxContainer = f[1]
	_couch_step = _stepper(["2 players", "3 players", "4 players"], 0, func(_i: int) -> void: _sync_couch())
	v.add_child(_row("Players", _couch_step))
	_couch_info = UiTheme.label("", 15, UiTheme.TEXT)
	_couch_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_couch_info)
	v.add_child(_button("START COUCH MATCH", _start_couch, 260, true))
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
		lines.append("P%d  ·  %s  ·  %s" % [i + 1, RaceLocal.device_name(devs[i]), SumoLocal.device_help(devs[i])])
	_couch_info.text = "\n".join(lines)

func _build_marble() -> Control:
	var f := _page_frame("YOUR MARBLE", "Your name, colour and pattern, as everyone on the ring sees them.")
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
	v.add_child(_row("Pattern", _stepper(MarbleConfig.PATTERNS, SumoConfig.pattern, func(i: int) -> void:
		SumoConfig.pattern = i
		_swatch.queue_redraw())))
	_swatch = Swatch.new()
	_swatch.custom_minimum_size = Vector2(160, 160)
	v.add_child(_swatch)
	return f[0]

func _build_howto() -> Control:
	var f := _page_frame("HOW TO PLAY", "")
	var v: VBoxContainer = f[1]
	for line in [
		"Push your marble with W A S D, the arrows or the left stick. You push, you don't steer: it keeps rolling, so lean against it early to stop.",
		"Bump rivals off the edge. The last marble on the ring wins the round; the first to %d round wins takes the match." % SumoConfig.wins,
		"DASH (Space, Enter on the right keys, pad A) bursts you along your stick and makes you a ram for a moment: land it and the rival flies while you plough on. It recharges in about 3 seconds (the ring under your marble lights up when it's ready).",
		"Lean into a knock (push towards whoever hits you) and you stand heavier; get hit side-on and you fly.",
		"The ring crumbles: tiles shake and glow red before they drop, so watch the floor, not just your rivals. By about 90 seconds nothing is left.",
		"Every round is on a new ring. Its name and what's on it show in the countdown: ice (you slide), bumpers (they fling you), tilting plates, a spinning middle with bars, a hole in the middle. Each start spot is as safe as the others.",
		"Prefer the five hand-made rings? Set Rings to Classic five on the first page.",
		"A knock that sends someone off within 3 seconds is your knockout. Esc pauses (the match goes on).",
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

func _sumo_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "sumo":
			out.append(g)
	return out

func _sync_games() -> void:
	if _lan_list == null:
		return
	for c in _lan_list.get_children():
		c.queue_free()
	var games := _sumo_games()
	if games.is_empty():
		_lan_list.add_child(UiTheme.label("No sumo matches found yet. QUICK PLAY starts your own; friends on your network see it here.", 14, UiTheme.MUTED))
		return
	for g: Dictionary in games:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var l := UiTheme.label("%s  ·  %s  ·  %d / %d" % [g.name, SumoArena.display_name(str(g.map)), int(g.players), int(g.max)], 16, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's match…" % g.name), 96, true)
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

## keep_couch: a launch with --host --couch=... keeps its couch devices.
## quick: QUICK PLAY's own game (SkillLadder's bots, a short match).
func _host(keep_couch := false, quick := false) -> void:
	if _busy:
		return
	SumoConfig.quick = quick
	if not keep_couch:
		Settings.couch_devices = PackedStringArray()
	_commit_name()
	SumoConfig.save()
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_steam() -> void:
	if _busy:
		return
	SumoConfig.quick = false
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	SumoConfig.save()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _quick() -> void:
	if _busy or _quick_pending:
		return
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	if Party.active():
		_host()
		return
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for sumo matches on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _sumo_games():
		if Lan.compatible(g) and int(g.players) < int(g.max):
			return g
	return {}

func _quick_decide() -> void:
	_quick_pending = false
	var g := _best_open()
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		_join_address(str(g.address), int(g.port), "Joining %s's match…" % g.name)
		return
	_host_quick()

func _host_quick() -> void:
	_quick_joining = false
	_busy = false
	_host(false, true)

func _start_couch() -> void:
	SumoConfig.quick = false
	_commit_name()
	SumoConfig.save()
	Settings.couch_devices = _couch_devices(_couch_step.index + 2)
	if not _host_on_free_port():
		Settings.couch_devices = PackedStringArray()
		_set_status("Could not start: the ports are busy.", UiTheme.ACCENT)

func _join_direct() -> void:
	if Party.active():
		_set_status("You're in a party: leave it first to join another match.", UiTheme.ACCENT)
		return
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
		# Joining another match would quietly end the party.
		_set_status("You're in a party: leave it first to join another match.", UiTheme.ACCENT)
		return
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

## Hosting or welcomed: a sumo host's welcome says game "sumo"; other hosts
## (joined by address) take us to their own game.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "sumo")) if Net.is_client() else "sumo"
	var scene := SUMO
	if game != "sumo":
		scene = Games.scene_for(game)
		if scene == "":
			scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)

func _process(_delta: float) -> void:
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not _best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_host_quick()

## The chosen colour and pattern, drawn flat.
class Swatch extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.42
		var pref := Settings.color_pref
		var col: Color = Player.COLORS[pref] if pref >= 0 else Color("#c9d2e0")
		draw_circle(c + Vector2(6, 8), r, Color(0, 0, 0, 0.35))
		draw_circle(c, r, col)
		match SumoConfig.pattern:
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

## The menu's background: a ring of tiles seen from above, crumbling at the
## edge, with marbles bumping about on it.
class Backdrop extends Control:
	var _t := 0.0
	var _balls: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.seed = 2611
		for i in range(7):
			_balls.append([rng.randf() * TAU, rng.randf_range(0.15, 0.75), rng.randf_range(0.25, 0.6) * (1 if i % 2 == 0 else -1), i])

	func _process(d: float) -> void:
		_t += d
		queue_redraw()

	func _draw() -> void:
		var sz := size
		var top := Color("#1a1430")
		var bottom := Color("#3a1f2c")
		for i in range(24):
			var k := i / 24.0
			draw_rect(Rect2(0, sz.y * k, sz.x, sz.y / 24.0 + 1.0), top.lerp(bottom, k))
		var c := Vector2(sz.x * 0.72, sz.y * 0.62)
		var tile := 34.0
		var ring := 9.0
		var crumble := ring - fmod(_t * 0.25, 4.0)
		for i in range(-10, 11):
			for j in range(-10, 11):
				var d := Vector2(i, j).length()
				if d > ring:
					continue
				var gone := d > crumble + 0.6
				var shake := d > crumble - 0.4 and not gone
				var p := c + Vector2(i, j) * tile * Vector2(1.0, 0.55)
				if gone:
					continue
				var off := Vector2(sin(_t * 30.0 + i * 3.0), 0) * 2.0 if shake else Vector2.ZERO
				var col := Color(1, 0.4, 0.2, 0.18) if shake else Color(1, 1, 1, 0.05 + 0.03 * ((i + j) & 1))
				draw_rect(Rect2(p + off - Vector2(tile, tile * 0.55) * 0.46, Vector2(tile, tile * 0.55) * 0.92), col)
		for b: Array in _balls:
			var ang := float(b[0]) + _t * float(b[2])
			var rr := float(b[1]) * ring * tile
			var p := c + Vector2(cos(ang), sin(ang) * 0.55) * rr
			var col: Color = Player.COLORS[int(b[3])]
			draw_circle(p + Vector2(3, 6), 13.0, Color(0, 0, 0, 0.2))
			draw_circle(p, 13.0, Color(col, 0.5))
			draw_circle(p + Vector2(-4, -4), 4.0, Color(1, 1, 1, 0.3))
