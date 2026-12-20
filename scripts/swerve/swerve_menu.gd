extends Control
## Swerveline's menu (scenes/swerve_menu.tscn). Behind it bots play a live
## round on a fresh arena. QUICK GAME joins a Swerveline game on the network
## with room, else starts one against SkillLadder's bots; CUSTOM GAME sets
## bots, skill and match length and hosts on LAN or Steam; COUCH puts 2-4
## players on this keyboard and its pads; JOIN lists LAN games and takes an
## address; HOW TO PLAY. Mouse, keyboard and gamepad.

const GAME := "res://scenes/swerve.tscn"
const ARENA := "res://scenes/arena.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "couch", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const CYAN := Color("#3af0ff")
const PINK := Color("#ff4fb0")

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
var _port_edit: LineEdit
var _couch_step: Stepper
var _couch_info: Label
# The backdrop: bots playing.
var _view: SwerveView
var _cam: Camera2D
var _sim: SwerveSim
var _bots: Array = []
var _rest := 0.0
var _ui_layer: CanvasLayer

func _ready() -> void:
	SwerveConfig.ensure()
	Settings.last_game = "swerve"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("sw_menu_loop")
	_build_backdrop()
	_build()
	Net.session_started.connect(_go_to_game)
	Net.joined.connect(_go_to_game)
	Net.session_ended.connect(_on_session_ended)
	Net.steam_lobby_ready.connect(func(_lobby: int) -> void: _set_status("Steam lobby open: invite friends from Steam.", UiTheme.ACCENT_2))
	Lan.games_changed.connect(_sync_games)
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
		_host.call_deferred(true, SwerveConfig.quick)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	Lan.listen(false)
	SwerveConfig.save()
	Settings.save()

# --- Backdrop: a live round of bots ------------------------------------------------------

func _build_backdrop() -> void:
	var world := Node2D.new()
	add_child(world)
	_view = SwerveView.new()
	_view.you_label = false
	world.add_child(_view)
	_cam = Camera2D.new()
	world.add_child(_cam)
	_cam.make_current()
	_new_backdrop_round()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.01, 0.01, 0.03, 0.92))
	grad.set_color(1, Color(0.01, 0.01, 0.03, 0.0))
	grad.set_offset(1, 0.62)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(tr)
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 2
	add_child(_ui_layer)

func _new_backdrop_round() -> void:
	var n := 5
	var a := SwerveArena.generate(randi(), n)
	_sim = SwerveSim.new()
	_sim.start(a, [0, 1, 2, 3, 4], randi())
	_bots.clear()
	for i in range(n):
		_bots.append(SwerveBot.new(1 + (i % 2), randi()))
		_view.colors[i] = Player.COLORS[(i * 3 + 1) % 8]
	_view.set_sim(_sim)
	_rest = 0.0

func _physics_process(_delta: float) -> void:
	if _sim == null:
		return
	if _sim.over():
		_rest += SwerveSim.DT
		if _rest > 2.0:
			_new_backdrop_round()
		return
	var turns := {}
	for h in _sim.heads:
		if h.alive:
			turns[h.slot] = (_bots[h.slot] as SwerveBot).think(_sim, h, SwerveSim.DT)
	_sim.step(turns)
	for e: Array in _sim.events:
		if int(e[0]) == SwerveSim.Ev.CRASH:
			_view.crash_fx(e[3], _view.color_of(int(e[1])), 0.8)
		elif int(e[0]) == SwerveSim.Ev.ORB_TAKE:
			_view.pickup_fx(e[3], SwerveView.orb_color(int(e[2])))
		elif int(e[0]) == SwerveSim.Ev.WIPE:
			_view.wipe_fx()
	_view.trails_changed()

func _process(_delta: float) -> void:
	if _sim != null and _sim.arena != null:
		var vp := get_viewport().get_visible_rect().size
		var a := _sim.arena.size
		var z := minf(vp.x * 0.62 / a.x, vp.y * 0.92 / a.y)
		_cam.zoom = Vector2(z, z)
		# The arena sits right of the menu column.
		_cam.position = a * 0.5 - Vector2(vp.x * 0.17, 0) / z
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not _best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_host_quick()

# --- Layout -------------------------------------------------------------------------------

func _build() -> void:
	var root := Control.new()
	root.theme = theme
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56 if side in ["left", "right"] else 40)
	root.add_child(margin)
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
	var title := UiTheme.display("SWERVELINE", 62, Color.WHITE, 10)
	title.add_theme_color_override("font_outline_color", Color("#0a3a52"))
	col.add_child(title)
	col.add_child(UiTheme.bold("STEER YOUR LINE  ·  DODGE EVERY TRAIL", 15, CYAN))
	var gap0 := Control.new()
	gap0.custom_minimum_size.y = 18
	col.add_child(gap0)
	_play = Button.new()
	_play.text = "START FOR THE PARTY" if Party.active() else "QUICK GAME"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 36)
	for st in ["normal", "hover", "pressed", "focus"]:
		var base := Color("#0e6f86")
		var bgc := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else CYAN, 10, 3 if st == "focus" else 0, 10)
		s.skew = Vector2(0.12, 0)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	for c in ["font_color", "font_focus_color", "font_hover_color"]:
		_play.add_theme_color_override(c, Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	col.add_child(_play)
	if not Party.active():
		col.add_child(UiTheme.bold("vs %s  ·  or a game on your network" % SkillLadder.label(SwerveConfig.LADDER_ID), 13, UiTheme.MUTED))
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("CUSTOM GAME", "custom"))
	col.add_child(_nav_button("COUCH (2-4 ON ONE SCREEN)", "couch"))
	if not Party.active():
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
	var back := _nav_button("◂  BACK TO THE PARTY" if Party.active() else "◂  ALL GAMES", "", _back)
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
		s.border_color = CYAN if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#d8f4ff"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(Color("#0e5466"), CYAN, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color("#13708a"), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.02, 0.03, 0.06, 0.9), Color("#1d5a6e"), 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = CYAN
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
	var wrap := VBoxContainer.new()
	wrap.add_child(panel)
	return [wrap, v]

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
		SwerveConfig.save())
	return s

func _bullets(v: VBoxContainer, lines: Array) -> void:
	for line: String in lines:
		var l := UiTheme.label("•  " + line, 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)

# --- Pages ---------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("THE GRID", "Your line never stops: steer left and right and touch no trail, not even your own. Last line moving takes the round.")
	var v: VBoxContainer = f[1]
	# The live round stays visible above this panel.
	var wrap: VBoxContainer = f[0]
	var top := Control.new()
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(top)
	wrap.move_child(top, 0)
	var wins := SwerveConfig.stat("matches")
	if wins > 0:
		v.add_child(UiTheme.label("Matches won here: %d" % wins, 14, UiTheme.ACCENT_2))
	v.add_child(UiTheme.section("GAMES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	v.add_child(_home_list)
	var note := UiTheme.label("QUICK GAME joins one of these if it has room, otherwise it starts yours: you and 3 bots, %d points per rival (%s: win to step up)." % [
		SwerveConfig.QUICK_TARGET, SkillLadder.label(SwerveConfig.LADDER_ID).to_lower()], 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	return f[0]

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Up to 8 players. Bots take the seats nobody has; friends who join mid-round watch until the next one.")
	var v: VBoxContainer = f[1]
	var bots: Array = []
	for n in range(8):
		bots.append(SwerveConfig.bots_text(n))
	v.add_child(_row("Bots", _stepper(bots, clampi(SwerveConfig.bots, 0, 7), func(i: int) -> void: SwerveConfig.bots = i)))
	v.add_child(_row("Bot skill", _stepper(["Easy", "Normal", "Hard"], SwerveConfig.skill, func(i: int) -> void: SwerveConfig.skill = i)))
	var targets: Array = ["Short (5 per rival)", "Standard (10 per rival)", "Long (15 per rival)"]
	v.add_child(_row("Match", _stepper(targets, maxi(0, SwerveConfig.TARGETS.find(SwerveConfig.target)), func(i: int) -> void: SwerveConfig.target = SwerveConfig.TARGETS[i])))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(240, 40)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_name())
	v.add_child(_row("Your name", _name_edit))
	var colors: Array = ["Any"]
	for i in range(Player.COLORS.size()):
		colors.append("Colour %d" % (i + 1))
	v.add_child(_row("Your colour", _stepper(colors, Settings.color_pref + 1, func(i: int) -> void:
		Settings.color_pref = i - 1
		Settings.save())))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(120, 40)
	v.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN GAME", _host_custom, 220, true))
	var steam := _button("HOST STEAM LOBBY", _host_steam, 220)
	if not Net.steam_available():
		steam.disabled = true
		steam.tooltip_text = "Steam is not running"
	buttons.add_child(steam)
	v.add_child(buttons)
	return f[0]

func _build_couch() -> Control:
	var f := _page_frame("COUCH", "2-4 players on this screen. Each one steers with a key pair or a pad of their own. Bots from CUSTOM GAME fill in; friends on your network can still join.")
	var v: VBoxContainer = f[1]
	_couch_step = _stepper(["2 players", "3 players", "4 players"], 0, func(_i: int) -> void: _sync_couch())
	v.add_child(_row("Players here", _couch_step))
	_couch_info = UiTheme.label("", 15, UiTheme.TEXT)
	_couch_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_couch_info)
	v.add_child(_button("START COUCH GAME", _start_couch, 260, true))
	_sync_couch()
	return f[0]

func _sync_couch() -> void:
	if _couch_info == null:
		return
	var devs := SwerveLocal.couch_devices(_couch_step.index + 2)
	var lines := []
	for i in range(devs.size()):
		lines.append("P%d  ·  %s  ·  %s" % [i + 1, SwerveLocal.device_name(devs[i]), SwerveLocal.device_help(devs[i])])
	_couch_info.text = "\n".join(lines)

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Swerveline games on your network show up here. Or type the host's address. Steam friends join from a Steam invite.")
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
	_bullets(v, [
		"Your head always moves forward. A / D or ← / → turn it (a pad: stick, d-pad or LB / RB). Before GO, an arrow shows where you start and which way you face, marked YOU.",
		"You leave a solid trail. Touch any trail (yours too), an obstacle or the wall and you're out for the round.",
		"Every couple of seconds your trail leaves a short gap, and so does everyone else's: thread through them to escape a trap.",
		"Points: one for every rival who crashes before you. First to the target (5, 10 or 15 per rival) with a 2-point lead wins the match.",
		"Orbs: GREEN helps you (speed up, slow down for tight turns, thin trail, ghost through trails, wrap through the walls). RED hits everyone else (fast, fat trails, reversed controls). WHITE wipes every trail.",
		"Every round is a new arena: shapes and obstacles change, and every start spot is as open as the others.",
		"When two are left it's a DUEL: the pace picks up until someone cracks. After 26 seconds the pace rises anyway.",
		"The final crash of each round plays again. ENTER skips it (the host).",
	])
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

# --- Lists ------------------------------------------------------------------------------

func _games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "swerve":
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
			var l := UiTheme.label("%s  ·  %s  ·  %d / %d" % [g.name, str(g.map), int(g.players), int(g.max)], 16, UiTheme.TEXT)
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

## keep_couch: a launch with --host --couch=... keeps its devices.
func _host(keep_couch := false, quick := false) -> void:
	if _busy:
		return
	SwerveConfig.quick = quick and not Party.active()
	if not keep_couch:
		Settings.couch_devices = PackedStringArray()
	_commit_name()
	SwerveConfig.save()
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom() -> void:
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_host()

func _host_steam() -> void:
	if _busy:
		return
	SwerveConfig.quick = false
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	SwerveConfig.save()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _start_couch() -> void:
	SwerveConfig.quick = false
	_commit_name()
	SwerveConfig.save()
	Settings.couch_devices = SwerveLocal.couch_devices(_couch_step.index + 2)
	if not _host_on_free_port():
		Settings.couch_devices = PackedStringArray()
		_set_status("Could not start: the ports are busy.", UiTheme.ACCENT)

func _quick() -> void:
	if _busy or _quick_pending:
		return
	SwerveConfig.play_ms = Time.get_ticks_msec()
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	if Party.active():
		# The party's host button: start Swerveline for everyone in it.
		_host()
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
	_busy = false
	_host(false, true)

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
		_set_status("You're in a party: leave it first to join another game.", UiTheme.ACCENT)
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

## Hosting or welcomed: the welcome says which game the host plays.
func _go_to_game() -> void:
	set_process(false)
	set_physics_process(false)
	SwerveConfig.mark("game scene opens")
	var game := str(Net.welcome_state.get("game", "swerve")) if Net.is_client() else "swerve"
	var scene := GAME if game == "swerve" else Games.scene_for(game)
	if scene == "":
		scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _back() -> void:
	if Party.active():
		get_tree().change_scene_to_file.call_deferred(Party.START)
		return
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
