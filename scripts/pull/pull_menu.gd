extends Control
## Timberline's menu (scenes/pull_menu.tscn), reached from the GAMES hub.
## Behind it a bot plays a tower of its own. PLAY joins a Timberline game on
## the network with room, else hosts one with the bots picked under CUSTOM
## GAME; JOIN lists LAN games and takes an address. Mouse, keyboard, gamepad.

const GAME := "res://scenes/pull.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const WOOD := Color("#e8b36a")
const PINE := Color("#8fd16a")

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
# The tower behind the menu, played by a bot.
var _tower: PullTower
var _turn: PullTurn
var _bot: PullBot
var _cam: PullCam
var _demo_state := PackedFloat32Array()
var _demo_wait := 0.0
var _demo_n := 0
var _t := 0.0
var _prev_hz := 60
var _prev_steps := 4

func _ready() -> void:
	PullConfig.ensure()
	Settings.last_game = "pull"
	_prev_hz = Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	# The project allows 4 steps a frame: at 240 Hz that is slow motion under
	# 60 fps. A step costs about 0.9 ms, so allow enough for 15 fps.
	_prev_steps = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = PullTower.MAX_STEPS
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("pull_menu_loop")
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
	print("[pull-menu] up at %.1f s" % (Time.get_ticks_msec() / 1000.0))
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred()
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	Engine.physics_ticks_per_second = _prev_hz
	Engine.max_physics_steps_per_frame = _prev_steps
	Lan.listen(false)
	PullConfig.save()
	Settings.save()

# --- Backdrop: a tower a bot plays -----------------------------------------------------

func _build_backdrop() -> void:
	var cont := SubViewportContainer.new()
	cont.stretch = true
	cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cont)
	cont.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var svp := SubViewport.new()
	svp.own_world_3d = true
	svp.msaa_3d = Viewport.MSAA_4X
	cont.add_child(svp)
	var root := Node3D.new()
	svp.add_child(root)
	PullStage.build(root)
	_tower = PullTower.new()
	root.add_child(_tower)
	_cam = PullCam.new()
	root.add_child(_cam)
	_cam.make_current()
	_turn = PullTurn.new(_tower)
	_new_demo_tower()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.05, 0.035, 0.03, 0.94))
	grad.set_color(1, Color(0.05, 0.035, 0.03, 0.0))
	grad.set_offset(1, 0.58)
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

func _new_demo_tower() -> void:
	_tower.set_dynamic(false)
	_tower.build(randi() % 100000, 15, PullStage.dress_block)
	_tower.set_dynamic(true)
	_demo_state = PullTower.initial_state(_tower.dims)
	_demo_wait = 2.0
	_demo_n = 0

func _physics_process(delta: float) -> void:
	if _tower == null:
		return
	if _demo_wait > 0.0:
		_demo_wait -= delta
		if _demo_wait <= 0.0:
			if _turn.stage == PullTurn.Stage.FALLING:
				_new_demo_tower()
				return
			_demo_state = _tower.state()
			_turn.begin(_demo_state, 60.0, _demo_n % 4)
			_bot = PullBot.new(1 + _demo_n % 2, randi())
		return
	if _bot == null:
		return
	_turn.step(delta, _bot.intent(_turn, delta))
	_turn.events.clear()
	if _turn.stage == PullTurn.Stage.DONE:
		_demo_n += 1
		_demo_wait = 0.8
		_bot = null
	elif _turn.stage == PullTurn.Stage.FALLING:
		_demo_wait = 5.0
		_bot = null

func _process(delta: float) -> void:
	_t += delta
	if _cam != null:
		var stage := _turn.stage if _bot != null else PullTurn.Stage.SETTLE
		_cam.mode = PullCam.Mode.ORBIT if _bot == null else ([PullCam.Mode.SELECT, PullCam.Mode.PULL, PullCam.Mode.PLACE, PullCam.Mode.PLACE, PullCam.Mode.PLACE, PullCam.Mode.SETTLE, PullCam.Mode.SETTLE, PullCam.Mode.FALL][int(stage)])
		var ctx := {"corner": _turn.corner, "height": PullTower.height_of(_tower.state(), _tower.dims), "wobble": _tower.wobble}
		if _turn.sel >= 0 and _turn.sel < _tower.count():
			var b := _tower.blocks[_turn.sel]
			ctx.sel_pos = b.global_position
			ctx.top = b.global_position
			var bx := b.global_basis.x
			bx.y = 0.0
			bx = bx.normalized()
			ctx.axis = bx if bx.dot(PullTurn.view_dir(_turn.corner)) >= 0.0 else -bx
		# Keep the tower in the right half, clear of the title and buttons.
		_cam.frame_x = 0.36
		_cam.follow(delta, ctx)
		for i in range(_tower.meshes.size()):
			_tower.meshes[i].set_instance_shader_parameter("glow", 0.6 if i == _turn.sel and _bot != null and _turn.stage <= PullTurn.Stage.LOWER else 0.0)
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
	_pages.join = _build_join()
	_pages.howto = _build_howto()
	for key: String in PAGES:
		var p: Control = _pages[key]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if key == "home":
			p.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
			p.offset_left = -440
		p.visible = false

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 390
	col.add_theme_constant_override("separation", 6)
	var title := UiTheme.label("TIMBERLINE", 64, WOOD)
	title.add_theme_font_override("font", _heavy)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color("#2a170a"))
	col.add_child(title)
	var tag := UiTheme.label("One tower, everyone's turn. Slide a block out, set it on top. Whoever topples it loses the round.", 16, Color("#dcc9a8"))
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	_play = Button.new()
	# The quick game's level, from the SkillLadder (it adapts to how you do).
	_play.text = "PLAY   ·   %s" % SkillLadder.label("pull")
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 78)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 38)
	for st in ["normal", "hover", "pressed", "focus"]:
		var base := Color("#4f6b2e")
		var bgc := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else PINE, 10, 3 if st == "focus" else 0, 10)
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
	b.add_theme_color_override("font_color", Color("#e6d7bc"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(Color("#4f6b2e"), PINE, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color("#5f8037"), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.06, 0.045, 0.035, 0.9), Color("#5a3e24"), 14, 1, 24))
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
	s.setup(opts, current, 260.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		PullConfig.save())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

# --- Pages ---------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("ON YOUR NETWORK", "")
	var v: VBoxContainer = f[1]
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	v.add_child(_home_list)
	var note := UiTheme.label("PLAY joins one of these if it has room, otherwise it starts yours with %d %s." % [PullConfig.QUICK_BOTS, SkillLadder.label("pull").to_lower()], 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var wrap := VBoxContainer.new()
	wrap.add_child(f[0])
	return wrap

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Everyone takes turns on one tower. Whoever topples it loses the round and everyone else scores a point; the most points after the last round wins.")
	var v: VBoxContainer = f[1]
	var bots: Array = []
	for n in range(8):
		bots.append(bots_text(n))
	v.add_child(_row("Bots", _stepper(bots, clampi(PullConfig.bots, 0, 7), func(i: int) -> void: PullConfig.bots = i)))
	v.add_child(_row("Bot skill", _stepper(["Easy", "Normal", "Hard"], PullConfig.skill, func(i: int) -> void: PullConfig.skill = i)))
	v.add_child(_row("Players here", _stepper(["Just me", "2 (pass the pad)", "3 (pass the pad)", "4 (pass the pad)"], clampi(PullConfig.hotseat - 1, 0, 3), func(i: int) -> void: PullConfig.hotseat = i + 1)))
	var rounds := [1, 3, 5, 7]
	v.add_child(_row("Match", _stepper(["1 round", "3 rounds", "5 rounds", "7 rounds"], maxi(0, rounds.find(PullConfig.rounds)), func(i: int) -> void: PullConfig.rounds = rounds[i])))
	var heights := [12, 15, 18]
	v.add_child(_row("Tower", _stepper(["Short (12 layers)", "Classic (15 layers)", "Tall (18 layers)"], maxi(0, heights.find(PullConfig.layers)), func(i: int) -> void: PullConfig.layers = heights[i])))
	var times: Array = PullConfig.TURN_TIMES
	v.add_child(_row("Turn clock", _stepper(["35 s, then faster", "45 s, then faster", "60 s, then faster"], maxi(0, times.find(PullConfig.turn_time)), func(i: int) -> void: PullConfig.turn_time = float(times[i]))))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(260, 40)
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

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Timberline games hosted on your network show up here. Or type the host's address.")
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
		"Take turns. On yours, pick any block below the top layers, slide it out, and set it on top. Then the tower has to stand for a moment.",
		"Choose with the arrows, WASD, the D-pad or the mouse. Q / E (LB / RB) turn the tower to reach the other faces. SPACE, A or a click takes hold.",
		"Pull it toward you with S / Down or the stick, or hold the mouse button and draw the mouse down (further = faster); push it through with W / Up. Slowly: a held key eases in.",
		"Watch GRIP: a block the tower rests on fights back. Watch SWAY: if the tower moves with the block, let go (ESC / B) and try another. Poking a block costs nothing.",
		"Some blocks are a hair shorter than their neighbours: nothing rests on them and they slide right out. Look for the gap.",
		"Never leave a layer standing on one edge block. And mind the clock: every lap of the table the turns get a little shorter.",
		"A block or two knocked off is only a scare (the DOWN pips count them): they're cleared away and play goes on. The third one down means the tower is down.",
		"Topple it, or time out holding a block, and you lose the round (an untouched turn is a pass, once a round). The rest score; most points wins.",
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
		if str(g.get("mode", "")) == "pull":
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
	if Party.active():
		return Net.host_lan(Settings.port) == OK  # the party's connection
	var base := Settings.port
	for i in range(PORT_TRIES):
		var port := base + i
		var probe := PacketPeerUDP.new()
		var free := probe.bind(port, "*") == OK
		probe.close()
		if free and Net.host_lan(port) == OK:
			return true
	return false

func _host() -> void:
	_commit_name()
	if _party_blocks(true):
		return
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom() -> void:
	PullConfig.quick = false
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_host()

func _host_steam() -> void:
	_commit_name()
	PullConfig.quick = false
	if _party_blocks(true):
		return
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

## In a party the party's connection is the only one: never join or host
## another game from here (that would drop everyone). The party host's PLAY
## or HOST starts Timberline for the party (Net.host_lan does that).
func _party_blocks(hosting: bool) -> bool:
	if not Party.active():
		return false
	if hosting and Party.get_party().is_host():
		return false
	_set_status("You're in a party: the host starts the game (leave the party on the start screen to play elsewhere)." if not Party.get_party().is_host()
		else "You're hosting a party: PLAY starts Timberline for everyone in it.", UiTheme.ACCENT)
	return true

func _quick() -> void:
	if _busy or _quick_pending:
		return
	_commit_name()
	if Party.active():
		if not _party_blocks(true):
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
	PullConfig.quick = true
	PullConfig.quick_level = SkillLadder.quick_skill("pull")
	_host()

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
	PullConfig.quick = false
	if _party_blocks(false):
		return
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
	var game := str(Net.welcome_state.get("game", "pull")) if Net.is_client() else "pull"
	var scene := GAME if game == "pull" else Games.scene_for(game)
	if scene == "":
		scene = "res://scenes/arena.tscn"
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
