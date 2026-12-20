extends Control
## Slapline's own menu (scenes/slap_menu.tscn), reached from Hardline's GAMES
## hub. Behind it cards keep landing on a felt table and hands keep slapping
## them. PLAY joins a Slapline table on the network with room, else hosts one
## with the bots picked under CUSTOM GAME (LAN or a Steam lobby); COUCH puts
## 2-4 players at this screen with one slap key each; JOIN lists LAN tables
## and takes an address. Mouse, keyboard and gamepad.

const GAME := "res://scenes/slap.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "couch", "join", "howto"]
const QUICK_WAIT := 1.2
## SkillLadder's id for Slapline (the registry id).
const QUICK_ID := "slap"
## Bots quick play deals in (the game's QUICK_BOTS; the scene script has no class name).
const QUICK_BOTS := 3
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const ACCENT := Color("#ff4d6d")
const GOLD := Color("#ffd23a")
const COUCH_KEYS := {KEY_Z: "z", KEY_M: "m", KEY_Q: "q", KEY_P: "p"}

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
var _t := 0.0

func _ready() -> void:
	SlapConfig.ensure()
	Settings.last_game = "slap"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("slap_menu_loop")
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
	_open_page("home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred(SlapConfig.couch)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()
	if Settings.menu_page != "":
		_open_page(Settings.menu_page)
		Settings.menu_page = ""

func _exit_tree() -> void:
	Lan.listen(false)
	SlapConfig.save()
	Settings.save()

# --- Backdrop: a table that plays itself ---------------------------------------------

func _build_backdrop() -> void:
	var b := SlapAttract.new()
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(b)
	b.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.03, 0.02, 0.05, 0.94))
	grad.set_color(1, Color(0.03, 0.02, 0.05, 0.0))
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
	var title := UiTheme.label("SLAPLINE", 76, ACCENT)
	title.add_theme_font_override("font", _heavy)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color("#1a0710"))
	col.add_child(title)
	var tag := UiTheme.label("Cards flip onto the pile. See a jack, a pair or a sandwich? Slap it first and the pile is yours. Last one holding cards wins.", 16, Color("#f1d8de"))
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
		var base := Color("#b3203f")
		var bgc := base if st == "normal" else (base.lightened(0.15) if st == "hover" else (base.darkened(0.3) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else ACCENT, 10, 3 if st == "focus" else 0, 10)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	col.add_child(_play)
	# The bot level quick play deals you in with (it adapts as you win and lose).
	if not Party.active():
		var lvl := UiTheme.label(SkillLadder.label(QUICK_ID), 16, Color(1, 1, 1, 0.85))
		lvl.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		lvl.position.x -= 22
		lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lvl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_play.add_child(lvl)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 8
	col.add_child(gap2)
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
		var s := UiTheme.box(Color(1, 1, 1, 0.0 if st == "normal" else 0.07), Color.TRANSPARENT, 4, 0, 6)
		s.border_color = ACCENT if st != "normal" else Color.TRANSPARENT
		s.border_width_left = 4
		s.content_margin_left = 22
		b.add_theme_stylebox_override(st, s)
	b.add_theme_color_override("font_color", Color("#e4d6bd"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(Color("#7a1630"), ACCENT, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(Color("#a01f40"), UiTheme.ACCENT_2, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.035, 0.06, 0.9), Color("#5a2436"), 14, 1, 24))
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

func _stepper(opts: Array, current: int, cb: Callable) -> Stepper:
	var s := Stepper.new()
	s.setup(opts, current, 240.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		SlapConfig.save())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

# --- Pages ---------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("YOUR RECORD", "")
	var v: VBoxContainer = f[1]
	var rec := "%d games · %d wins" % [SlapConfig.games, SlapConfig.wins] if SlapConfig.games > 0 else "No games yet."
	v.add_child(UiTheme.label(rec, 17, UiTheme.TEXT))
	if SlapConfig.best_ms > 0:
		v.add_child(UiTheme.label("Fastest pile: %.2f s" % (SlapConfig.best_ms / 1000.0), 17, UiTheme.ACCENT_2))
	v.add_child(UiTheme.section("TABLES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	v.add_child(_home_list)
	var lvl_bots := SkillLadder.label(QUICK_ID).to_lower()  # "easy bots"
	var deal_in := "%d %s" % [QUICK_BOTS, lvl_bots]
	var note := UiTheme.label("PLAY joins one of these if it has a seat, otherwise it deals you in with %s (they get harder when you win, easier after two losses)." % deal_in, 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var wrap := VBoxContainer.new()
	wrap.add_child(f[0])
	return wrap

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Two to eight at one table. Bots take the empty seats; friends on your network can sit down before the deal.")
	var v: VBoxContainer = f[1]
	var bots: Array = []
	for n in range(8):
		bots.append(bots_text(n))
	v.add_child(_row("Bots", _stepper(bots, clampi(SlapConfig.bots, 0, 7), func(i: int) -> void: SlapConfig.bots = i)))
	v.add_child(_row("Bot skill", _stepper(SlapConfig.SKILLS, SlapConfig.skill, func(i: int) -> void: SlapConfig.skill = i)))
	var sets: Array = []
	for id: String in SlapRules.SET_ORDER:
		sets.append(SlapRules.SET_NAMES[id])
	v.add_child(_row("Slap rules", _stepper(sets, maxi(0, SlapRules.SET_ORDER.find(SlapConfig.rules)), func(i: int) -> void: SlapConfig.rules = SlapRules.SET_ORDER[i])))
	v.add_child(_row("Round", _stepper(["2 min + sudden death", "3 min + sudden death", "4 min + sudden death", "5 min + sudden death"],
		clampi(SlapConfig.minutes - 2, 0, 3), func(i: int) -> void: SlapConfig.minutes = i + 2)))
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
	var f := _page_frame("COUCH GAME", "Two to four players at this screen, one slap key each, around one table. Bots from CUSTOM GAME fill the other seats; friends on your network can still sit down.")
	var v: VBoxContainer = f[1]
	var how := UiTheme.label("SIT DOWN by pressing your slap key: Z, M, Q or P on the keyboard (spread out!), or A on a gamepad. Press it again or B to stand up. BACKSPACE clears the table.", 15, UiTheme.ACCENT_2)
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
	_couch_start = _button("START COUCH GAME", _start_couch, 260, true)
	v.add_child(_couch_start)
	_sync_couch()
	return f[0]

func _sync_couch() -> void:
	for i in range(_couch_slots.size()):
		var l := _couch_slots[i]
		if i < _couch.size():
			l.text = "P%d  ·  %s\nslap with %s" % [i + 1, _device_name(_couch[i]), _device_key(_couch[i])]
			l.add_theme_color_override("font_color", Player.COLORS[i].lightened(0.2))
		else:
			l.text = "P%d  ·  press a slap key to sit down" % (i + 1)
			l.add_theme_color_override("font_color", UiTheme.MUTED)
	if _couch_start != null:
		_couch_start.disabled = _couch.size() < 2

static func _device_name(dev: String) -> String:
	if dev.begins_with("pad:"):
		return "GAMEPAD %d" % (int(dev.substr(4)) + 1)
	return "KEYBOARD"

static func _device_key(dev: String) -> String:
	return "A" if dev.begins_with("pad:") else dev.to_upper()

func _couch_input(event: InputEvent) -> bool:
	var dev := ""
	var toggle := false
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if COUCH_KEYS.has(key.physical_keycode):
			dev = COUCH_KEYS[key.physical_keycode]
			toggle = true
		elif key.physical_keycode == KEY_BACKSPACE:
			_couch.clear()
			_sync_couch()
			return true
	var pad := event as InputEventJoypadButton
	if pad != null and pad.pressed:
		if pad.button_index == JOY_BUTTON_A:
			dev = "pad:%d" % pad.device
			if _couch.find(dev) >= 0 and _couch.size() >= 2:
				return false  # seated already: let the focused START button take it
			toggle = true
		elif pad.button_index == JOY_BUTTON_B and _couch.find("pad:%d" % pad.device) >= 0:
			_couch.remove_at(_couch.find("pad:%d" % pad.device))
			_sync_couch()
			return true
	if dev == "" or not toggle:
		return false
	var i := _couch.find(dev)
	if i < 0 and _couch.size() < 4:
		_couch.append(dev)
		Audio.flat("slap_hit", -10.0, 0.1)
	elif i >= 0:
		_couch.remove_at(i)
		Audio.flat("ui_click", -6.0)
	_sync_couch()
	return true

func _start_couch() -> void:
	if _couch.size() < 2:
		_set_status("A couch game needs two players: press a second slap key (Z, M, Q, P) or a pad's A.", UiTheme.ACCENT)
		return
	_host(_couch.duplicate())

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Slapline tables hosted on your network show up here. Or type the host's address.")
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
	var f := _page_frame("HOW TO PLAY", "Cards flip onto the pile, one from each stack in turn. Watch the top of the pile:")
	var v: VBoxContainer = f[1]
	# The patterns, as cards: what to slap, then look-alikes that are not.
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 12)
	flow.add_theme_constant_override("v_separation", 10)
	for rule: int in [SlapRules.JACK, SlapRules.PAIR, SlapRules.SANDWICH]:
		flow.add_child(_example(SlapHud.RULE_EXAMPLES[rule], SlapRules.NAMES[rule] + "!", SlapRules.HELP[rule], SlapRules.COLORS[rule]))
	flow.add_child(_example([24], "NOT A JACK", "a queen is no slap", UiTheme.MUTED))
	flow.add_child(_example([6, 20], "NOT A PAIR", "7 then 8 is close, not a pair", UiTheme.MUTED))
	v.add_child(flow)
	for line: String in [
		"Nobody plays a card: each stack flips on its own, in turn (the glowing ring marks who is NEXT). You only SLAP, with Space, Enter, a click or a pad's A. The first good slap takes the whole pile. A wrong slap puts a card of yours under the pile.",
		"Out of cards? You can still slap your way back in until someone else takes a pile. The last player holding cards wins.",
		"When the clock runs out, SUDDEN DEATH: faster cards, wrong slaps cost two, the smallest stack is cut every 20 s. With two left, the FINAL SLAP: the next pile wins it all.",
		"Wild rules add TENS (top two make 10), RUNS (three in a row) and ROYALS (king and queen). The table always lists the rules in play.",
		"Online, the host judges slaps by reaction time with your lag taken out, so the fastest hand wins, not the nearest computer.",
	]:
		var l := UiTheme.label("•  " + line, 15, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	return f[0]

## A pattern example for HOW TO PLAY: the cards, a name and a line.
func _example(cards: Array, title: String, help: String, col: Color) -> Control:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiTheme.box(Color(0, 0, 0, 0.35), Color(col, 0.6), 10, 1, 10))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	box.add_child(h)
	for c: int in cards:
		var tr := TextureRect.new()
		tr.texture = load("res://assets/slap/card_%d.svg" % c)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(40, 56)
		h.add_child(tr)
	var t := VBoxContainer.new()
	t.alignment = BoxContainer.ALIGNMENT_CENTER
	var a := UiTheme.label(title, 18, col)
	a.add_theme_font_override("font", _heavy)
	t.add_child(a)
	var b := UiTheme.label(help, 13, UiTheme.MUTED)
	t.add_child(b)
	h.add_child(t)
	return box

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
		if str(g.get("mode", "")) == "slap":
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
			var l := UiTheme.label("%s  ·  %s rules  ·  %d / %d" % [g.name, str(g.map), int(g.players), int(g.max)], 16, UiTheme.TEXT)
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
		return Net.host_lan(Settings.port) == OK  # the party's own session runs it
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
	SlapConfig.couch = couch
	SlapConfig.quick = quick and not Party.active()
	if not _host_on_free_port():
		SlapConfig.couch = PackedStringArray()
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom() -> void:
	SlapConfig.open = true
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_host(PackedStringArray())

func _host_steam() -> void:
	SlapConfig.open = true
	_commit_name()
	SlapConfig.couch = PackedStringArray()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _quick() -> void:
	if _busy or _quick_pending:
		return
	_commit_name()
	if Party.active():
		# In a party, PLAY starts Slapline for the party (never join elsewhere).
		_host_quick()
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
	_host(PackedStringArray(), true)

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
		_set_status("You are in a party: leave it first to join another table.", UiTheme.ACCENT)
		return
	SlapConfig.couch = PackedStringArray()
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
	var game := str(Net.welcome_state.get("game", "slap")) if Net.is_client() else "slap"
	var scene := GAME
	if game != "slap":
		scene = Games.scene_for(game)
		if scene == "":
			scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
