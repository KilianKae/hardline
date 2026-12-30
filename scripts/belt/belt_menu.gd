extends Control
## Beltline's menu (scenes/belt_menu.tscn). Behind it two bot commanders are
## at war. QUICK GAME joins a Beltline war on the network with room, else
## starts one against SkillLadder's bot; HOST A WAR sets mode and skill and
## hosts on LAN or Steam; JOIN lists LAN games and takes an address; HOW TO
## PLAY. Mouse, keyboard and gamepad.

const GAME := "res://scenes/belt.tscn"
const ARENA := "res://scenes/arena.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const LIME := Color("#d3e04a")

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
# The backdrop: bots playing.
var _view: BeltView
var _cam: Camera2D
var _sim: BeltSim
var _frame := 0
var _bots: Array = []
var _rest := 0.0
var _ui_layer: CanvasLayer

func _ready() -> void:
	BeltConfig.ensure()
	Settings.last_game = "belt"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("bl_menu_loop")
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
		_host.call_deferred(BeltConfig.quick)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	_stop_bots()
	Lan.listen(false)
	BeltConfig.save()
	Settings.save()

# --- Backdrop: a war of bot commanders ----------------------------------------------------------

func _build_backdrop() -> void:
	var world := Node2D.new()
	add_child(world)
	_view = BeltView.new()
	world.add_child(_view)
	_cam = Camera2D.new()
	world.add_child(_cam)
	_cam.make_current()
	_new_war()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.025, 0.03, 0.95))
	grad.set_color(1, Color(0.02, 0.025, 0.03, 0.15))
	grad.set_offset(1, 0.7)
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

func _stop_bots() -> void:
	for b: BeltBot in _bots:
		b.stop()
	_bots.clear()

func _new_war() -> void:
	_stop_bots()
	_sim = BeltSim.new()
	_sim.start(BeltMap.generate(randi() % 1000))
	for t in range(2):
		_sim.metal[t] = 1500
		var b := BeltBot.new(t, 2, randi())
		b.threaded = true
		_bots.append(b)
	_sim.step([[-1, BeltSim.Op.JOIN, 0], [-2, BeltSim.Op.JOIN, 1]])
	_view.set_sim(_sim)

func _physics_process(_delta: float) -> void:
	_frame += 1
	if _sim == null or _frame % 3 != 0:
		return
	if _sim.winner >= 0:
		_rest += 0.05
		if _rest > 3.0:
			_rest = 0.0
			_new_war()
	var cmds: Array = []
	for b: BeltBot in _bots:
		cmds.append_array(b.think(_sim))
	_sim.step(cmds)
	_view.take(_sim.events)

func _process(_delta: float) -> void:
	if _sim != null:
		_view.alpha = clampf((_frame % 3 + Engine.get_physics_interpolation_fraction()) / 3.0, 0.0, 1.0)
		var vp := get_viewport().get_visible_rect().size
		var t := Time.get_ticks_msec() / 1000.0
		_cam.zoom = Vector2.ONE * 0.42
		_cam.position = Vector2(BeltView.SIZE.x * (0.5 + 0.24 * sin(t * 0.05)) - vp.x * 0.16 / 0.42, BeltView.SIZE.y * (0.5 + 0.12 * sin(t * 0.037)))
		_view.view_rect = Rect2(_cam.position - vp * 0.5 / 0.42, vp / 0.42)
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
	var title := UiTheme.display("BELTLINE", 62, Color.WHITE, 10)
	title.add_theme_color_override("font_outline_color", Color("#30350c"))
	col.add_child(title)
	col.add_child(UiTheme.bold("FEED THE LINE  ·  BREAK THEIRS", 15, LIME))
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
		var base := Color("#6d7618")
		var bgc := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else LIME, 10, 3 if st == "focus" else 0, 10)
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
		col.add_child(UiTheme.bold("vs %s  ·  or a game on your network" % SkillLadder.label(BeltConfig.LADDER_ID), 13, UiTheme.MUTED))
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("HOST A WAR", "custom"))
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
		s.border_color = LIME if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#f2f5d8"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(Color("#4f5614"), LIME, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color("#6d7618"), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.02, 0.03, 0.06, 0.97), Color("#596018"), 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = LIME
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
		BeltConfig.save())
	return s

func _bullets(v: VBoxContainer, lines: Array) -> void:
	for line: String in lines:
		var l := UiTheme.label("•  " + line, 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)

# --- Pages ---------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("THE LINE", "Dig ore, smelt it, and belt the plates to bot factories and towers. Wreck the enemy core. Every bot that dies drops its metal for whoever fetches it: a failed attack pays for the next one against you.")
	var v: VBoxContainer = f[1]
	var wrap: VBoxContainer = f[0]
	var top := Control.new()
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(top)
	wrap.move_child(top, 0)
	v.add_child(UiTheme.section("WARS ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	v.add_child(_home_list)
	var note := UiTheme.label("QUICK GAME joins one of these if it has room, otherwise you fight a bot commander (%s: win to step up). Friends can join at any time and take the bot's side over." % SkillLadder.label(BeltConfig.LADDER_ID).to_lower(), 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	return f[0]

func _build_custom() -> Control:
	var f := _page_frame("HOST A WAR", "Up to 8 players on two sides, or everyone on one side against a bot commander. Sides are chosen before the start; friends may still join later.")
	var v: VBoxContainer = f[1]
	v.add_child(_row("Mode", _stepper(["Versus", "Co-op v bots"], 1 if BeltConfig.coop else 0, func(i: int) -> void: BeltConfig.coop = i == 1)))
	v.add_child(_row("Bot skill", _stepper(BeltConfig.SKILL_NAMES, BeltConfig.skill, func(i: int) -> void: BeltConfig.skill = i)))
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
	var steam := _button("HOST STEAM LOBBY", _host_steam, 220)
	if not Net.steam_available():
		steam.disabled = true
		steam.tooltip_text = "Steam is not running"
	buttons.add_child(steam)
	v.add_child(buttons)
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Beltline wars on your network show up here. Or type the host's address. Steam friends join from a Steam invite.")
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
		"BELTS: hold the left button on a machine and drag to another one. The belt finds its way and crosses others by itself.",
		"METAL: miner > smelter > CORE. Every plate that reaches the core is metal to build with.",
		"BOTS: miner > smelter > BOT FACTORY. Gunners and crushers need copper plates too, on a belt of their own. Bots gather at your flag (T moves it).",
		"TOWERS: iron plates > AMMO PRESS > gun towers. Arc towers run on copper plates. One belt feeds several through a SPLITTER.",
		"SCRAP: a dead bot drops its metal where it fell. Fly over it (WASD) to take it, on either side of the map. So attack (F) when it will hurt, not in dribbles.",
		"1-0 pick a tool, R turns it or changes a factory's bot, right click removes, the wheel zooms.",
		"PAD: left stick flies, right stick points, LB / RB pick a tool, A builds or starts and ends a belt, B removes, X is R, Y attacks.",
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
		if str(g.get("mode", "")) == "belt":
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

func _host(quick := false) -> void:
	if _busy:
		return
	BeltConfig.quick = quick and not Party.active()
	_commit_name()
	BeltConfig.save()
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
	BeltConfig.quick = false
	_commit_name()
	BeltConfig.save()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _quick() -> void:
	if _busy or _quick_pending:
		return
	_commit_name()
	if Party.active():
		# The party's host button: start Beltline for everyone in it.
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
	_host(true)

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
	_stop_bots()
	set_process(false)
	set_physics_process(false)
	var game := str(Net.welcome_state.get("game", "belt")) if Net.is_client() else "belt"
	var scene := GAME if game == "belt" else Games.scene_for(game)
	if scene == "":
		scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _back() -> void:
	if Party.active():
		get_tree().change_scene_to_file.call_deferred(Party.START)
		return
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
