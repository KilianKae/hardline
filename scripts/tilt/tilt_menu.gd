extends Control
## Tiltline's title screen (scenes/tilt_menu.tscn): QUICK PLAY (join a
## Tiltline arcade on the network, or open your own at once), HOST LAN,
## HOST STEAM, JOIN (games found on the network, or an address), HOW TO
## PLAY, and the way back to Hardline. Beside the buttons a real machine
## runs in attract mode: an AI plays it, the way arcade cabinets show off
## while nobody is at the controls. Mouse, keyboard and pad.

const TILT := "res://scenes/tilt.tscn"
const RACE := "res://scenes/race.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const MINUTES := [2, 3, 5, 8]
const SKILLS := ["Easy", "Normal", "Hard"]

var _status: Label
var _cancel: Button
var _play: Button
var _pages := {}
var _list: VBoxContainer
var _address: LineEdit
var _heavy: Font
var _bold: Font
var _quick_pending := false
var _quick_joining := false
var _quick_deadline := 0.0
var _attract_sim: TiltSim
var _attract_bot: TiltBot
var _attract_cab: TiltCabinet
var _attract_cam: Camera3D
var _t := 0.0

func _ready() -> void:
	Settings.last_game = "tilt"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("tilt_menu_loop")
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
	_open(Settings.menu_page if Settings.menu_page in ["home", "join", "howto"] else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host_lan.call_deferred()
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

# --- Building ---------------------------------------------------------------------------

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.015, 0.02, 0.045)
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The attract-mode machine fills the right side.
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vpc)
	vpc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.handle_input_locally = false
	vp.gui_disable_input = true
	vpc.add_child(vp)
	_build_attract(vp)
	# A shade over the left half so the buttons read.
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.015, 0.02, 0.045, 0.96))
	g.set_color(1, Color(0.015, 0.02, 0.045, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.35, 0)
	gt.fill_to = Vector2(0.75, 0)
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56 if side in ["left", "right"] else 40)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	margin.add_child(row)
	row.add_child(_build_left())
	var host := Control.new()
	host.custom_minimum_size.x = 560
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(host)
	_pages.home = _build_home()
	_pages.join = _build_join()
	_pages.howto = _build_howto()
	for key: String in _pages:
		var p: Control = _pages[key]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		p.visible = false

func _build_attract(vp: SubViewport) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.02, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.3, 0.45)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_hdr_threshold = 1.1
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.22, 0.2, 0.3)
	sm.sky_horizon_color = Color(0.55, 0.45, 0.6)
	sm.ground_horizon_color = Color(0.3, 0.22, 0.3)
	sm.ground_bottom_color = Color(0.05, 0.04, 0.07)
	sm.energy_multiplier = 3.0
	sky.sky_material = sm
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var root := Node3D.new()
	vp.add_child(root)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(10, 10)
	floor_mi.mesh = pm
	floor_mi.material_override = TiltCabinet.mat("carpet")
	root.add_child(floor_mi)
	_attract_sim = TiltSim.new(42)
	_attract_sim.reset(42, true)
	_attract_bot = TiltBot.new(_attract_sim, 2, 7)
	_attract_cab = TiltCabinet.new(true, UiTheme.ACCENT_2, "Insert coin")
	root.add_child(_attract_cab)
	_attract_cab.set_board(_attract_sim.board)
	var rim := OmniLight3D.new()
	rim.position = Vector3(1.2, 2.2, 0.8)
	rim.light_color = Color(1.0, 0.4, 0.8)
	rim.light_energy = 1.5
	rim.omni_range = 4.0
	root.add_child(rim)
	_attract_cam = Camera3D.new()
	_attract_cam.fov = 42.0
	root.add_child(_attract_cam)
	_attract_cam.make_current()

func _process(delta: float) -> void:
	_t += delta
	if _attract_sim != null:
		var inp := _attract_bot.update(delta)
		_attract_sim.step(delta, inp.x, inp.y)
		_attract_sim.events.clear()
		_attract_cab.show_sim(_attract_sim, inp.x, inp.y)
		# A slow sway in front of the machine, which stands at the right edge
		# of the screen, clear of the menu.
		var a := -0.18 + sin(_t * 0.12) * 0.12
		var look := Vector3(-1.8, 1.2, 0.0)
		_attract_cam.look_at_from_position(Vector3(-1.8 + sin(a) * 3.3, 1.45 + sin(_t * 0.2) * 0.06, cos(a) * 3.3), look, Vector3.UP)
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after and not Net.active():
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not Lan.best_open("tilt").is_empty()):
		_quick_pending = false
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_quick_joining = false
		_host_lan()

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 400
	col.add_theme_constant_override("separation", 6)
	var logo := UiTheme.display("TILTLINE", 76, UiTheme.ACCENT_2, 0)
	col.add_child(logo)
	var tag := UiTheme.label("Two motors tilt a rod. Lift the steel ball up the board, past the holes, and drop it into the lit one. Up to 8 players.", 16, UiTheme.MUTED)
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	_play = Button.new()
	_play.text = "QUICK PLAY"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 36)
	var c := UiTheme.ACCENT_2
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := c.darkened(0.45) if st == "normal" else (c.darkened(0.25) if st == "hover" else (c.darkened(0.6) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.DASH if st != "normal" else c, 10, 3 if st == "focus" else 0, 10)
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
	# Quick play's bots adapt: easy at first, a level up after a win.
	var level := UiTheme.label("vs " + SkillLadder.label("tilt"), 14, UiTheme.MUTED)
	level.name = "QuickLevel"
	level.visible = Settings.tilt_bots > 0
	col.add_child(level)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 8
	col.add_child(gap2)
	col.add_child(_nav("HOST A LAN ARCADE", func() -> void: _host_lan()))
	var steam := _nav("HOST A STEAM LOBBY", _host_steam)
	steam.disabled = not Net.steam_available()
	steam.tooltip_text = "" if Net.steam_available() else "Steam is not running"
	col.add_child(steam)
	col.add_child(_nav("JOIN A GAME", func() -> void: _open("join", true)))
	col.add_child(_nav("HOW TO PLAY", func() -> void: _open("howto", true)))
	col.add_child(_nav("SETUP", func() -> void: _open("home", true)))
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
	var back := _nav("◂  ALL GAMES", _switch_to_shooter)
	back.add_theme_color_override("font_color", UiTheme.ACCENT)
	col.add_child(back)
	col.add_child(_nav("QUIT", func() -> void: Audio.quit_game()))
	return col

func _nav(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_font_override("font", _bold)
	for st in ["normal", "hover", "pressed", "focus"]:
		var s := UiTheme.box(Color(1, 1, 1, 0.0 if st == "normal" else 0.06), Color.TRANSPARENT, 4, 0, 6)
		s.border_color = UiTheme.ACCENT_2 if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#c3c9d4"))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		action.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _button(text: String, cb: Callable, min_w := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.06, 0.9), UiTheme.PANEL_EDGE, 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = UiTheme.ACCENT_2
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
	s.setup(opts, current, 230.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		Settings.save())
	return s

func _build_home() -> Control:
	var f := _frame("YOUR ARCADE", "QUICK PLAY joins a Tiltline arcade on your network, or opens your own. Friends walk up to a machine during practice; Enter starts the round. AI players only play if you add them.")
	var v: VBoxContainer = f[1]
	var bots: Array = []
	for n in range(8):
		bots.append("No AI players" if n == 0 else ("1 AI player" if n == 1 else "%d AI players" % n))
	v.add_child(_row("AI players", _stepper(bots, Settings.tilt_bots, func(i: int) -> void: Settings.tilt_bots = i)))
	v.add_child(_row("AI skill", _stepper(SKILLS, Settings.tilt_bot_skill, func(i: int) -> void: Settings.tilt_bot_skill = i)))
	var mins: Array = []
	for m: int in MINUTES:
		mins.append("%d minute rounds" % m)
	v.add_child(_row("Round length", _stepper(mins, maxi(0, MINUTES.find(Settings.tilt_minutes)), func(i: int) -> void: Settings.tilt_minutes = MINUTES[i])))
	var sets := ["Fresh boards every round", "Classic: the same boards"]
	v.add_child(_row("Boards", _stepper(sets, 1 if TiltServer.boards_classic() else 0, func(i: int) -> void: TiltServer.set_boards_classic(i == 1))))
	var name_edit := LineEdit.new()
	name_edit.text = Settings.player_name
	name_edit.max_length = 16
	name_edit.custom_minimum_size.x = 230
	name_edit.text_changed.connect(func(t: String) -> void:
		Settings.player_name = Settings.clean_name(t))
	v.add_child(_row("Your name", name_edit))
	v.add_child(UiTheme.section("ON YOUR NETWORK"))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	v.add_child(_list)
	return f[0]

func _build_join() -> Control:
	var f := _frame("JOIN A GAME", "Arcades on your network show up by themselves. Over the internet, type the host's address (UDP %d, forwarded on their router)." % Settings.DEFAULT_PORT)
	var v: VBoxContainer = f[1]
	_address = LineEdit.new()
	_address.text = Settings.last_address
	_address.placeholder_text = "192.168.1.20 or host:port"
	_address.custom_minimum_size.x = 300
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.add_child(_address)
	h.add_child(_button("CONNECT", _join_direct, 120))
	v.add_child(h)
	v.add_child(UiTheme.label("Steam: accept a friend's invite in the overlay and you join their machine row.", 14, UiTheme.DIM))
	return f[0]

func _build_howto() -> Control:
	var f := _frame("HOW TO PLAY", "")
	var v: VBoxContainer = f[1]
	for line: String in [
		"A steel ball sits on a rod in front of a playfield full of holes. Each end of the rod has its own motor and its own joystick.",
		"Push both up to lift the ball. Raise one end more than the other and the ball rolls downhill; level the rod to stop it. It is real rolling physics: the steeper the rod, the faster it goes, and it keeps rolling.",
		"Bring the ball under the glowing star, then lift it in. Any other hole swallows the ball: you have 3.",
		"Sink stars 1 to 10 in order to clear the board: +3,000, an extra ball and the next board, busier than the last.",
		"Each star pays more than the last, plus a bonus that ticks down while your ball is on the rod: be quick, not hasty.",
		"Every round brings six new boards (lanes, shelves, moats and more), the same for everyone. BOARDS: Classic keeps one fixed set to learn.",
		"Best score when every ball is gone or the clock runs out wins.",
	]:
		var l := UiTheme.label("•  " + line, 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 480
		v.add_child(l)
	var keys := UiTheme.label("Keyboard: W / S left motor · ↑ / ↓ (or I / K) right motor · C camera · Tab scores · Q / E watch others · Esc menu\nGamepad: left stick and right stick (up / down) · Y camera · LB / RB watch others · Start menu", 14, UiTheme.MUTED)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(keys)
	return f[0]

func _open(key: String, focus := false) -> void:
	for k: String in _pages:
		(_pages[k] as Control).visible = k == key
	if focus and key == "join":
		_address.grab_focus()

# --- Sessions ---------------------------------------------------------------------------

func _tilt_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if Lan.game_kind(g) == "tilt":
			out.append(g)
	return out

func _sync_games() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	var games := _tilt_games()
	if games.is_empty():
		var none := UiTheme.label("No arcades found yet. QUICK PLAY opens yours; friends on your network see it here.", 14, UiTheme.MUTED)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.custom_minimum_size.x = 460
		_list.add_child(none)
		return
	for g: Dictionary in games:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var l := UiTheme.label("%s's arcade  ·  %s  ·  %d / %d" % [g.name, str(g.map).capitalize(), int(g.players), int(g.max)], 16, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's arcade…" % g.name), 96)
		join.disabled = not Lan.compatible(g) or int(g.players) >= int(g.max)
		row.add_child(join)
		_list.add_child(row)

func _quick() -> void:
	if Net.active():
		return
	print("[tilt-time] quick play pressed %.1f s after launch" % (Time.get_ticks_msec() / 1000.0))
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and Lan.best_open("tilt").is_empty():
		_quick_pending = true
		_set_busy("Looking for arcades on your network…")
		return
	_quick_decide()

func _quick_decide() -> void:
	var g := Lan.best_open("tilt")
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		_join_address(str(g.address), int(g.port), "Joining %s's arcade…" % g.name)
		return
	_host_lan(true)

func _host_lan(quick := false) -> void:
	TiltServer.quick = quick
	Settings.save()
	for i in range(PORT_TRIES):
		var port := Settings.port + i
		if Net.host_lan(port) == OK:
			return
	_set_status("Could not open a LAN port (%d-%d are busy)." % [Settings.port, Settings.port + PORT_TRIES - 1], UiTheme.ACCENT)

func _host_steam() -> void:
	TiltServer.quick = false
	Settings.save()
	_set_busy("Opening a Steam lobby…")
	if Net.host_steam() != OK:
		_set_status("Steam is not available.", UiTheme.ACCENT)

func _join_direct() -> void:
	var text := _address.text.strip_edges()
	if text == "":
		return
	var host := text
	var port := Settings.port
	var colon := text.rfind(":")
	if colon > 0:
		host = text.substr(0, colon)
		port = text.substr(colon + 1).to_int()
	Settings.last_address = text
	_join_address(host, port, "Connecting to %s:%d…" % [host, port])

func _join_address(address: String, port: int, text: String) -> void:
	Settings.save()
	_set_busy(text)
	if Net.join_lan(address, port) != OK:
		_set_status("Could not reach %s:%d." % [address, port], UiTheme.ACCENT)

func _cancel_session() -> void:
	_quick_pending = false
	_quick_joining = false
	if Net.active():
		Net.leave()
	_set_status("", UiTheme.MUTED)

func _set_busy(text: String) -> void:
	_set_status(text, UiTheme.TEXT)
	_cancel.visible = true

func _set_status(text: String, col: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", col)
	_cancel.visible = false

func _on_session_ended(reason: String) -> void:
	if _quick_joining:
		_quick_joining = false
		_host_lan()
		return
	_set_status(reason, UiTheme.ACCENT)

## Hosting, or welcomed: the host's welcome says which game it runs.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "tilt")) if Net.is_client() else "tilt"
	get_tree().change_scene_to_file.call_deferred(TILT if game == "tilt" else (RACE if game == "race" else ARENA))

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and Net.active():
		_cancel_session()
