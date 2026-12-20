extends Control
## Keepline's title screen (scenes/keep_menu.tscn), the twin of Hardline's
## and Skidline's: QUICK GAME (join a Keepline game on the network, or start
## one against bots at once), CUSTOM GAME (bots, skill, best of, power-ups,
## LAN or Steam), COUCH GAME (2-4 players at one screen), JOIN GAME, HOW TO
## PLAY, and a way back to Hardline. Mouse, keyboard and pad.

const KEEP := "res://scenes/keep.tscn"
const ARENA := "res://scenes/arena.tscn"
const RACE := "res://scenes/race.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "couch", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const SKILLS := ["Easy", "Normal", "Hard"]
## Keepline's colour: its card in the GAMES hub (Games.LIST).
var tint := KeepView.identity()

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
var _skill_step: Stepper
var _rounds_step: Stepper
var _power_step: Stepper
var _port_edit: LineEdit
var _lan_list: VBoxContainer
var _home_list: VBoxContainer
var _address_edit: LineEdit
var _name_edit: LineEdit
var _couch := PackedStringArray()
var _couch_slots: Array = []
var _couch_start: Button

func _ready() -> void:
	Settings.last_game = "keep"
	# Only QUICK GAME's own hosting makes a ladder match.
	KeepServer.quick = false
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("keep_menu_loop")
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
	if Settings.couch_devices.size() >= 2 and Settings.auto_host:
		_couch = Settings.couch_devices.duplicate()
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

func _exit_tree() -> void:
	Lan.listen(false)
	Settings.save()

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
		var bgc := tint.darkened(0.45) if st == "normal" else (tint.darkened(0.25) if st == "hover" else (tint.darkened(0.6) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else tint, 10, 3 if st == "focus" else 0, 10)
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
	# What QUICK GAME plays against, on the button's right edge.
	var tag := UiTheme.label("vs " + SkillLadder.label("keep"), 15, UiTheme.ACCENT_2)
	tag.add_theme_font_override("font", _heavy)
	tag.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	tag.position.x -= 24
	tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(tag)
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
		s.border_color = tint if st != "normal" else Color.TRANSPARENT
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
		b.add_theme_stylebox_override("normal", UiTheme.box(tint.darkened(0.5), tint, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(tint.darkened(0.3), UiTheme.ACCENT_2, 8, 2, 10))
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
	mark.color = tint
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
		Settings.save())
	return s

static func bots_text(n: int) -> String:
	return ["No bots", "1 bot keep", "2 bot keeps", "Fill every keep"][clampi(n, 0, 3)]

## A "Bots" picker; every page's picker shows the same setting.
func _bots_picker() -> Stepper:
	var opts: Array = []
	for n in range(4):
		opts.append(bots_text(n))
	var s := Stepper.new()
	s.setup(opts, clampi(Settings.keep_bots, 0, 3), 230.0)
	s.changed.connect(func(i: int) -> void:
		Settings.keep_bots = i
		Settings.save()
		for other: Stepper in _bots_steps:
			if other != s and other.index != i:
				other.set_index(i))
	_bots_steps.append(s)
	return s

# --- Pages --------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("HOLD THE KEEP", "Four keeps, one in each corner. Slide your ward to bounce the sparks away from your heart, smash the other keeps open, and be the last keep standing. QUICK GAME joins a game on your network, or starts one against bots at once.")
	var v: VBoxContainer = f[1]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	var art := KeepPreview.new()
	art.custom_minimum_size = Vector2(230, 230)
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
	var rules := UiTheme.label("", 14, UiTheme.MUTED)
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules.text = "Best of %d rounds  ·  power-ups %s  ·  %s: win a match and they get tougher.  (CUSTOM GAME picks its own bots.)" % [
		Settings.keep_rounds, "on" if Settings.keep_powerups else "off", SkillLadder.label("keep").to_lower()]
	who.add_child(rules)
	top.add_child(who)
	v.add_child(top)
	v.add_child(UiTheme.section("KEEPLINE GAMES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 8)
	v.add_child(_home_list)
	var tips := [
		"Where the spark hits your ward picks where it flies: near the ends sends it off at a steep angle.",
		"Hold CATCH (Space / A) as a spark arrives to grab it. Steer to aim, let go to fire a power shot.",
		"A spark that slips past your ward smashes a brick and flies back out. Clear a path through all three walls to reach the heart.",
		"The orb in the middle goes to the last ward that touched the spark flying through it: Wide Ward or Mend.",
		"Every keep gets a spark at once. From 0:15 the sparks burn hot: each one smashes straight through a brick. A plate that flashes BREACH is one hit from losing its heart.",
		"A caught spark leaves as a power shot: faster, and it breaks through the first brick it meets.",
	]
	var tip := UiTheme.label("TIP  ·  " + str(tips[randi() % tips.size()]), 14, Color("#9aa3b3"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	return f[0]

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Host a Keepline game with your rules. Friends on your network (or Steam friends) take a keep; bots fill the corners you choose and hand their keep over to anyone who joins.")
	var v: VBoxContainer = f[1]
	v.add_child(_row("Bots", _bots_picker()))
	_skill_step = _stepper(SKILLS, clampi(Settings.bot_skill, 0, 2), func(i: int) -> void: Settings.bot_skill = i)
	v.add_child(_row("Bot skill", _skill_step))
	_rounds_step = _stepper(["Best of 3", "Best of 5"], 1 if Settings.keep_rounds >= 5 else 0, func(i: int) -> void: Settings.keep_rounds = 5 if i == 1 else 3)
	v.add_child(_row("Match", _rounds_step))
	_power_step = _stepper(["Power-ups on", "Power-ups off"], 0 if Settings.keep_powerups else 1, func(i: int) -> void: Settings.keep_powerups = i == 0)
	v.add_child(_row("Power-ups", _power_step))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(230, 40)
	v.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN GAME", _host_custom_lan, 200, true))
	buttons.add_child(_button("HOST STEAM LOBBY", _host_steam, 200))
	v.add_child(buttons)
	var notes := UiTheme.label("Power-ups: WIDE WARD (a longer ward for 10 s) and MEND (rebuilds 4 bricks). Two players face off from opposite corners; three or four share the courtyard.", 14, UiTheme.MUTED)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(notes)
	return f[0]

func _build_couch() -> Control:
	var f := _page_frame("COUCH GAME", "Two to four players at this screen, each on their own controls. Bots take the corners left over if you like; friends on your network can still join.")
	var v: VBoxContainer = f[1]
	var how := UiTheme.label("JOIN with your CATCH button: SPACE (left keyboard), ENTER or RIGHT SHIFT (right keyboard), A (gamepad).  Leave with Q, BACKSPACE or B.", 15, UiTheme.ACCENT_2)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(how)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	_couch_slots.clear()
	for i in range(4):
		var card := CouchSlot.new()
		card.slot = i
		card.custom_minimum_size = Vector2(0, 100)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		_couch_slots.append(card)
	v.add_child(grid)
	v.add_child(_row("Bots", _bots_picker()))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	_couch_start = _button("START COUCH GAME", _start_couch, 240, true)
	buttons.add_child(_couch_start)
	buttons.add_child(_button("Game settings", func() -> void: _open_page("custom", true), 170))
	v.add_child(buttons)
	_sync_couch()
	return f[0]

func _sync_couch() -> void:
	if _couch_start == null:
		return
	for i in range(_couch_slots.size()):
		var card: CouchSlot = _couch_slots[i]
		card.device = _couch[i] if i < _couch.size() else ""
		card.queue_redraw()
	_couch_start.disabled = _couch.size() < 2

## Couch page: a device joins with its catch button and leaves with Q,
## Backspace or B.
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
			KEY_SHIFT:
				if key.location == KEY_LOCATION_RIGHT:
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
		Audio.flat("keep_ward", -4.0, 0.0, 0.9 + _couch.size() * 0.1)
	elif join and i >= 0:
		return false  # already in: let the button press the focused control
	elif not join and i >= 0:
		_couch.remove_at(i)
		Audio.flat("ui_click", -6.0)
	elif not join:
		return false
	_sync_couch()
	return true

func _start_couch() -> void:
	if _couch.size() < 2:
		_set_status("A couch game needs two players: press CATCH on a second device.", UiTheme.ACCENT)
		return
	_commit_name()
	Settings.couch_devices = _couch.duplicate()
	if not _host_on_free_port():
		Settings.couch_devices = PackedStringArray()
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Keepline games hosted on your network show up here. Or type the host's address.")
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
		["Slide your ward", "A / D  ·  ← / →", "Left stick / D-pad"],
		["Catch (hold), aim, fire (let go)", "SPACE / SHIFT / ENTER", "A / RB / RT"],
		["Start now (host, warm-up)", "ENTER", "A"],
		["Menu", "ESC", "START"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 8)
	for head in ["", "KEYBOARD", "GAMEPAD"]:
		grid.add_child(UiTheme.section(head))
	for r: Array in rows:
		grid.add_child(UiTheme.label(r[0], 16, UiTheme.TEXT))
		grid.add_child(UiTheme.label(r[1], 16, UiTheme.ACCENT_2))
		grid.add_child(UiTheme.label(r[2], 16, tint))
	v.add_child(grid)
	# Three rules a newcomer reads in ten seconds; the rest is a footnote.
	var rules := [
		["1", "BLOCK", "Your keep is at the bottom. Slide your ward to bounce sparks away: every spark that gets past breaks a brick."],
		["2", "CATCH", "Hold catch as a spark arrives, steer, let go: a power shot that smashes the brick it hits."],
		["3", "SURVIVE", "A spark that reaches your heart knocks you out. The last keep standing wins the round."],
	]
	var rg := GridContainer.new()
	rg.columns = 3
	rg.add_theme_constant_override("h_separation", 14)
	rg.add_theme_constant_override("v_separation", 12)
	for r: Array in rules:
		rg.add_child(UiTheme.label(r[0], 26, tint))
		rg.add_child(UiTheme.label(r[1], 18, UiTheme.TEXT))
		var l := UiTheme.label(r[2], 16, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rg.add_child(l)
	v.add_child(rg)
	var more := UiTheme.label("The round heats up: more sparks, then hot sparks that smash through bricks, then shorter wards. The line under the clock says what comes next. Knock a spark through the orb in the middle for WIDE WARD or MEND.", 14, UiTheme.MUTED)
	more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(more)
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

# --- Lists ----------------------------------------------------------------------------------

func _keep_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "keep":
			out.append(g)
	return out

func _sync_games() -> void:
	for list: VBoxContainer in [_home_list, _lan_list]:
		if list == null:
			continue
		for c in list.get_children():
			c.queue_free()
		var games := _keep_games()
		if games.is_empty():
			list.add_child(UiTheme.label("No Keepline games found yet. QUICK GAME starts your own; friends on your network see it here.", 14, UiTheme.MUTED))
			continue
		for g: Dictionary in games:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var l := UiTheme.label("%s's game  ·  %s  ·  %d / %d" % [g.name, str(g.map), int(g.players), KeepSim.SEATS], 16, UiTheme.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's game…" % g.name), 96, true)
			join.disabled = not Lan.compatible(g) or int(g.players) >= KeepSim.SEATS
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
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	if Party.active():
		# Opened from the party view: QUICK GAME starts Keepline for the
		# party (Net.host_lan hands over to it), never joins a stranger.
		_host_quick()
		return
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for Keepline games on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _keep_games():
		if Lan.compatible(g) and int(g.players) < KeepSim.SEATS:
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
	KeepServer.quick = not Party.active()
	if not _host_on_free_port():
		KeepServer.quick = false
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom_lan() -> void:
	Settings.couch_devices = PackedStringArray()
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
	Settings.couch_devices = PackedStringArray()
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
	# In a party the connection is the party's: cancelling must not end it.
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

## Hosting or welcomed: a Keepline host's welcome says game "keep"; another
## game's host (joined by address) takes us to that game instead.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "keep")) if Net.is_client() else "keep"
	var scene := KEEP if game == "keep" else (RACE if game == "race" else ARENA)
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

## KEEPLINE: heavy letters over a castle-wall crenellation.
class Logo extends Control:
	var tint := KeepView.identity()
	var _t := 0.0
	func _ready() -> void:
		custom_minimum_size = Vector2(400, 130)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		var f := UiTheme.display_font()
		var grow := clampf(_t / 0.6, 0.0, 1.0)
		# Battlements under the word.
		for k in range(12):
			var x := 8.0 + k * 32.0
			if x > 8.0 + 380.0 * grow:
				break
			var h := 14.0 if k % 2 == 0 else 6.0
			draw_rect(Rect2(x, 96.0 - h, 26.0, h + 6.0), Color(tint, 0.25))
		draw_string(f, Vector2(10, 84), "KEEPLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, tint.darkened(0.55))
		draw_string(f, Vector2(6, 80), "KEEPLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, Color.WHITE)
		draw_string(UiTheme.bold_font(), Vector2(10, 122), "FOUR KEEPS · ONE WARD EACH · LAST KEEP STANDING", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tint)

## The courtyard in miniature, sparks bouncing (decoration).
class KeepPreview extends Control:
	var _t := 0.0
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		var s := minf(size.x, size.y)
		# Turned like the match (red's keep at the bottom): a diamond.
		var k := s / (KeepSim.SIZE * sqrt(2.0)) * 0.98
		draw_style_box(UiTheme.box(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.08), 10, 1, 0), Rect2(Vector2.ZERO, size))
		var half := Vector2(KeepSim.SIZE, KeepSim.SIZE) * 0.5
		var rot := PI * 0.5 - (KeepSim.corner(0) - half).angle()
		draw_set_transform_matrix(Transform2D(rot, Vector2(k, k), 0.0, size * 0.5) * Transform2D(0.0, -half))
		draw_rect(Rect2(0, 0, KeepSim.SIZE, KeepSim.SIZE), KeepView.FLOOR)
		for i in range(4):
			var c := KeepSim.corner(i)
			var col: Color = Player.COLORS[i]
			var base := KeepSim.base_angle(i)
			for ring in range(KeepSim.RINGS.size()):
				var r: Array = KeepSim.RINGS[ring]
				draw_arc(c, (float(r[0]) + float(r[1])) * 0.5, base + 0.05, base + PI * 0.5 - 0.05, 16, col.darkened(0.4 - ring * 0.1), float(r[1]) - float(r[0]) - 4.0)
			draw_circle(KeepSim.heart_pos(i), KeepSim.HEART_R, col.lightened(0.2))
			var a := KeepSim.mid_angle(i) + sin(_t * (1.1 + i * 0.3) + i) * 0.5
			draw_arc(c, KeepSim.WARD_R, a - 0.22, a + 0.22, 12, col, KeepSim.WARD_T)
		for n in range(2):
			var p := Vector2(500, 500) + Vector2(sin(_t * (0.9 + n * 0.4) + n) * 330.0, cos(_t * (1.3 - n * 0.3) + n * 2.0) * 330.0)
			draw_circle(p, 22.0, Color(KeepView.SPARK, 0.25))
			draw_circle(p, 12.0, KeepView.SPARK)
		draw_set_transform_matrix(Transform2D.IDENTITY)

## One player slot on the couch page.
class CouchSlot extends Control:
	var slot := 0
	var device := ""
	var _t := 0.0
	func _process(d: float) -> void:
		_t += d
		if device == "":
			queue_redraw()
	func _draw() -> void:
		var col: Color = Player.COLORS[slot]
		var on := device != ""
		draw_style_box(UiTheme.box(Color(col, 0.16) if on else Color(1, 1, 1, 0.03), col if on else Color(1, 1, 1, 0.12), 10, 2 if on else 1, 0), Rect2(Vector2.ZERO, size))
		var heavy := UiTheme.display_font()
		var bold := UiTheme.bold_font()
		draw_string(heavy, Vector2(18, 46), "P%d" % (slot + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 34, col if on else Color(1, 1, 1, 0.25))
		if on:
			draw_string(bold, Vector2(84, 36), KeepLocal.device_name(device), HORIZONTAL_ALIGNMENT_LEFT, size.x - 100, 20, Color.WHITE)
			draw_string(bold, Vector2(84, 62), KeepLocal.device_help(device), HORIZONTAL_ALIGNMENT_LEFT, size.x - 96, 13, Color("#aab3c2"))
			var who := Settings.player_name if slot == 0 else "Player %d" % (slot + 1)
			draw_string(bold, Vector2(84, 86), who, HORIZONTAL_ALIGNMENT_LEFT, size.x - 100, 14, col.lightened(0.3))
		else:
			var a := 0.35 + 0.25 * sin(_t * 3.0 + slot)
			draw_string(bold, Vector2(84, 58), "Press CATCH to join", HORIZONTAL_ALIGNMENT_LEFT, size.x - 100, 18, Color(1, 1, 1, a))

## Menu backdrop: dark flagstones and four faint corner glows.
class Backdrop extends Control:
	var _t := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BG)
		var step := 96.0
		var off := fmod(_t * 8.0, step)
		for i in range(int(size.x / step) + 2):
			draw_line(Vector2(i * step - off, 0), Vector2(i * step - off, size.y), Color(1, 1, 1, 0.022), 2.0)
		for j in range(int(size.y / step) + 2):
			draw_line(Vector2(0, j * step - off), Vector2(size.x, j * step - off), Color(1, 1, 1, 0.022), 2.0)
		var corners := [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]
		for i in range(4):
			var col: Color = Player.COLORS[i]
			for k in range(6):
				draw_circle(corners[i], 140.0 + k * 50.0 + 10.0 * sin(_t + i), Color(col, 0.014))
