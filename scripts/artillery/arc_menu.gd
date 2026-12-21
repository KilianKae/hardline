extends Control
## Arcline's own menu (scenes/artillery_menu.tscn), reached from Hardline's
## GAMES hub. Behind it, a landscape under a slow bombardment. PLAY joins an
## Arcline game on the network with room, else hosts one with the bots set
## under CUSTOM GAME; HOT-SEAT passes one pad (or keyboard) between 2-8
## players at this machine; JOIN lists LAN games and takes an address.
## Mouse, keyboard and gamepad.

const GAME := "res://scenes/artillery.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "hotseat", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const ORANGE := Color("#ffb35a")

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
var _hot_players := 2
# The backdrop.
var _view: ArcView
var _sky: ArcSky
var _cam: Camera2D
var _t := 0.0
var _next_boom := 1.2

func _ready() -> void:
	ArcConfig.ensure()
	Settings.last_game = "artillery"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("arc_menu_loop")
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
	_open_page(Settings.menu_page if Settings.menu_page in PAGES else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred(ArcConfig.hotseat)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	Lan.listen(false)
	ArcConfig.save()
	Settings.save()

# --- Backdrop: a landscape under fire -------------------------------------------------

func _build_backdrop() -> void:
	var sky_layer := CanvasLayer.new()
	sky_layer.layer = -10
	add_child(sky_layer)
	_sky = ArcSky.new()
	sky_layer.add_child(_sky)
	var world := Node2D.new()
	add_child(world)
	_view = ArcView.new()
	world.add_child(_view)
	_cam = Camera2D.new()
	world.add_child(_cam)
	_cam.make_current()
	var st := randi() % 4
	var s := ArcSim.new()
	s.generate(randi(), st, 1920.0)
	s.place([0, 1, 2, 3])
	_view.load_round({"style": st, "width": 1920.0, "tops": s.top, "cannons": s.cannon_rows()})
	for i in range(4):
		_view.colors[i] = Player.COLORS[(i * 3 + 1) % 8]
	_sky.set_style(st, randi())
	_sky.world_w = 1920.0
	var grad := Gradient.new()
	grad.set_color(0, Color(0.03, 0.02, 0.04, 0.9))
	grad.set_color(1, Color(0.03, 0.02, 0.04, 0.0))
	grad.set_offset(1, 0.6)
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

var _ui_layer: CanvasLayer

func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport().get_visible_rect().size
	var z := vp.x / 1920.0 * 1.15
	_cam.zoom = Vector2(z, z)
	var half := vp.x / (2.0 * z)
	_cam.position = Vector2(clampf(1920.0 * 0.58 + sin(_t * 0.05) * 140.0, half, 1920.0 - half), ArcSim.H + 18.0 - vp.y / (2.0 * z))
	_sky.cam_x = _cam.position.x
	_sky.wind = sin(_t * 0.1) * 6.0
	_view.sim.wind = _sky.wind
	_next_boom -= delta
	if _next_boom <= 0.0:
		_next_boom = randf_range(1.4, 3.2)
		var x := randf_range(900.0, 1850.0)
		var at := Vector2(x, _view.surface(x) + randf_range(-4.0, 8.0))
		var r := randf_range(26.0, 44.0)
		_view.apply_cut(at, r)
		_view.boom(at, r, 0)
		Audio.flat("arc_boom_small", -22.0, 0.1)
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
	_pages.hotseat = _build_hotseat()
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
	var title := UiTheme.label("ARCLINE", 76, ORANGE)
	title.add_theme_font_override("font", _heavy)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color("#2a120a"))
	col.add_child(title)
	var tag := UiTheme.label("Tin mortars on rolling hills. Read the wind, set the angle and the power, and dig your rivals out of the ground.", 16, Color("#f0dcc8"))
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	_play = Button.new()
	_play.text = "START FOR THE PARTY" if Party.active() else "PLAY  ·  " + SkillLadder.label("artillery")
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 78)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 38)
	for st in ["normal", "hover", "pressed", "focus"]:
		var base := Color("#b4532a")
		var bgc := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else ORANGE, 10, 3 if st == "focus" else 0, 10)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	col.add_child(_play)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 8
	col.add_child(gap2)
	col.add_child(_nav_button("CUSTOM GAME", "custom"))
	col.add_child(_nav_button("HOT-SEAT (PASS THE PAD)", "hotseat"))
	if not Party.active():  # a party already has its players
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
	var back := _nav_button("◂  BACK TO THE PARTY" if Party.active() else "◂  ALL GAMES", "", _switch_to_shooter)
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
		s.border_color = ORANGE if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#f0dcc8"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(Color("#8a4a24"), ORANGE, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color("#a85a2b"), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.04, 0.06, 0.88), Color("#6b4030"), 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = ORANGE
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
		ArcConfig.save())
	return s



static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

# --- Pages ---------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("THE RANGE", "")
	var v: VBoxContainer = f[1]
	for line: String in [
		"Turn by turn: swing the barrel, set the power, mind the wind, fire.",
		"Every blast digs a crater. Ground left hanging caves in, and a cannon on it falls and takes damage.",
		"Last cannon standing takes the round. First to %d rounds takes the match." % ArcConfig.wins,
	]:
		var l := UiTheme.label("•  " + line, 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	v.add_child(UiTheme.section("GAMES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	v.add_child(_home_list)
	var note := UiTheme.label("PLAY joins one of these if it has room, otherwise it starts yours with %s (%s: win to step up)." % [bots_text(ArcConfig.bots).to_lower(), SkillLadder.label("artillery").to_lower()], 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var wrap := VBoxContainer.new()
	wrap.add_child(f[0])
	return wrap

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Up to 8 cannons. Bots take the seats nobody has; friends who join take over a bot's cannon at once.")
	var v: VBoxContainer = f[1]
	var bots: Array = []
	for n in range(8):
		bots.append(bots_text(n))
	v.add_child(_row("Bots", _stepper(bots, clampi(ArcConfig.bots, 0, 7), func(i: int) -> void: ArcConfig.bots = i)))
	v.add_child(_row("Bot skill", _stepper(["Easy", "Normal", "Hard"], ArcConfig.skill, func(i: int) -> void: ArcConfig.skill = i)))
	v.add_child(_row("Match", _stepper(["First to 1", "First to 2", "First to 3", "First to 4", "First to 5"], clampi(ArcConfig.wins - 1, 0, 4), func(i: int) -> void: ArcConfig.wins = i + 1)))
	var times := [10, 15, 20, 30, 45]
	var labels: Array = []
	for s: int in times:
		labels.append("%d s per turn" % s)
	v.add_child(_row("Turn clock", _stepper(labels, maxi(0, times.find(ArcConfig.timer)), func(i: int) -> void: ArcConfig.timer = times[i])))
	v.add_child(_row("Turns", _stepper(["Turn by turn", "Simultaneous"], 1 if ArcConfig.simultaneous else 0, func(i: int) -> void: ArcConfig.simultaneous = i == 1)))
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

func _build_hotseat() -> Control:
	var f := _page_frame("HOT-SEAT", "Everyone at this machine shares the keyboard and pads and takes turns: when the turn passes, so does the pad. Bots from CUSTOM GAME fill in; friends on your network can still join.")
	var v: VBoxContainer = f[1]
	var counts: Array = []
	for n in range(2, 9):
		counts.append("%d players" % n)
	v.add_child(_row("Players here", _stepper(counts, _hot_players - 2, func(i: int) -> void: _hot_players = i + 2)))
	var bots: Array = []
	for n in range(7):
		bots.append(bots_text(n))
	v.add_child(_row("Bots", _stepper(bots, clampi(ArcConfig.bots, 0, 6), func(i: int) -> void: ArcConfig.bots = i)))
	var note := UiTheme.label("Each turn opens with a PASS THE PAD card and three extra seconds. Any key takes it.", 15, UiTheme.ACCENT_2)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	v.add_child(_button("START HOT-SEAT", func() -> void: _host(_hot_players), 260, true))
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Arcline games hosted on your network show up here. Or type the host's address.")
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
		"On your turn: A / D (or ← →, the left stick) swing the barrel, W / S (↑ ↓) set the power, Z / X (or , / ., right stick) roll your cannon a short distance along the slope. A tap moves one step, holding keeps it moving and speeds up. Hold SHIFT (pad: LT) to move slowly. SPACE / ENTER / A fires.",
		"The dotted line shows only the first moment of the flight. The wind gauge at the top (and the clouds) tell you how hard it pushes, and which way.",
		"Shells: SHELL (unlimited), SCATTER bursts into five bomblets at the top of its arc, AUGER bores into the ground and blows up deep so the ground caves in, SKIPPER bounces up to three times. Q / E (LB / RB, or 1-4) pick one; the specials have 2 rounds each per round.",
		"Craters are for keeps. Ground left hanging falls into the hole, and a cannon on it falls too: a long drop hurts.",
		"A cross marks where your last shot went off: too short? More power. Too long? Less.",
		"Each turn has a clock. When it runs out, the cannon fires as aimed.",
		"In the first lap no shot takes more than 80 health. After that, shells hit harder every lap (the scoreboard shows ×DMG), so rounds end with a bang.",
		"Sudden death: after a few laps of turns (you get a warning) the water starts rising, a little every turn. The lowest cannon goes under first, so keep high ground, or blast the ground out from under your rivals.",
		"Last cannon standing takes the round. First to the round target takes the match.",
	]:
		var l := UiTheme.label("•  " + line, 16, UiTheme.TEXT)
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

# --- Lists ------------------------------------------------------------------------------

func _games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "artillery":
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

## Hosts a LAN game on a free port (`seats` players pass the pad here).
func _host(seats := 1, quick := false) -> void:
	_commit_name()
	ArcConfig.hotseat = seats
	ArcConfig.quick = quick and not Party.active()
	if not _host_on_free_port():
		ArcConfig.hotseat = 1
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom() -> void:
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_host(1)

func _host_steam() -> void:
	_commit_name()
	ArcConfig.hotseat = 1
	ArcConfig.quick = false
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _quick() -> void:
	if _busy or _quick_pending:
		return
	ArcConfig.play_ms = Time.get_ticks_msec()
	_commit_name()
	if Party.active():
		# The party's host button: start Arcline for everyone in it.
		_host(1)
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
	_host(1, true)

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
	ArcConfig.mark("game scene opens")
	var game := str(Net.welcome_state.get("game", "artillery")) if Net.is_client() else "artillery"
	var scene := GAME if game == "artillery" else Games.scene_for(game)
	if scene == "":
		scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	if Party.active():
		# Opened from the party view to change the setup: back to the party.
		get_tree().change_scene_to_file.call_deferred(Party.START)
		return
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
