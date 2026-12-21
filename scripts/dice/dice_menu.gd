extends Control
## Bluffline's title screen (scenes/dice_menu.tscn): QUICK GAME (join a
## Bluffline table on the network, or sit down with bots at once), CUSTOM
## GAME (bots, skill, dice, 1s wild, spot on; host on LAN or Steam), PASS THE
## PAD (2-6 players sharing one screen and one pad), JOIN GAME, HOW TO PLAY,
## and a way back to Hardline. Mouse, keyboard and pad.

const DICE := "res://scenes/dice.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "hotseat", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const SKILLS := ["Easy", "Normal", "Hard"]
const ACCENT := Color("#ff6f61")
const GOLD := Color("#ffcf4a")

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
var _rules_label: Label
var _hot_count := 2
var _hot_step: Stepper
## Pass-the-pad name fields for players 2-6 (row, edit).
var _hot_rows: Array = []
var _hot_p1: Label

func _ready() -> void:
	DiceConfig.ensure()
	Settings.last_game = "dice"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("dice_menu_loop")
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

func _exit_tree() -> void:
	Lan.listen(false)
	Settings.save()
	DiceConfig.save()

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
	_pages.hotseat = _build_hotseat()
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
		var bgc := ACCENT.darkened(0.45) if st == "normal" else (ACCENT.darkened(0.25) if st == "hover" else (ACCENT.darkened(0.6) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, GOLD if st != "normal" else ACCENT, 10, 3 if st == "focus" else 0, 10)
		s.skew = Vector2(0.12, 0)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick_game())
	# The quick game's bot level (SkillLadder): it rises as you win.
	var lvl := UiTheme.label(SkillLadder.label("dice"), 15, GOLD)
	lvl.add_theme_font_override("font", _heavy)
	lvl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	lvl.offset_left = -170
	lvl.offset_right = -22
	lvl.offset_top = -30
	lvl.offset_bottom = -8
	lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lvl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(lvl)
	col.add_child(_play)
	_nav.home = _play
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("CUSTOM GAME", "custom"))
	col.add_child(_nav_button("PASS THE PAD", "hotseat"))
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
		b.add_theme_stylebox_override("normal", UiTheme.box(ACCENT.darkened(0.5), ACCENT, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(ACCENT.darkened(0.3), GOLD, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.06, 0.045, 0.04, 0.93), Color("#3a2c24"), 14, 1, 24))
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
	s.setup(opts, current, 260.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		DiceConfig.save()
		_sync_rules())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n == 0 else ("1 bot" if n == 1 else "%d bots" % n)

## A "Bots" picker; every page's picker shows the same setting.
func _bots_picker() -> Stepper:
	var opts: Array = []
	for n in range(8):
		opts.append(bots_text(n))
	var s := Stepper.new()
	s.setup(opts, clampi(DiceConfig.bots, 0, 7), 260.0)
	s.changed.connect(func(i: int) -> void:
		DiceConfig.bots = i
		DiceConfig.save()
		_sync_rules()
		for other: Stepper in _bots_steps:
			if other != s and other.index != i:
				other.set_index(i))
	_bots_steps.append(s)
	return s

func _rules_text() -> String:
	var parts := ["%d dice each" % DiceConfig.start_dice if DiceConfig.start_dice > 0 else "5 dice each (4 for 5–6P, 3 for 7–8P)", "1s are wild (they count as any face)" if DiceConfig.wild else "no wild dice",
		"SPOT ON allowed (call a bid exactly right)" if DiceConfig.exact else "no SPOT ON calls"]
	return "  ·  ".join(parts) + ".  QUICK GAME starts with %s; win and they step up. (CUSTOM GAME picks your own.)" % SkillLadder.label("dice").to_lower()

func _sync_rules() -> void:
	if _rules_label != null:
		_rules_label.text = _rules_text()

# --- Pages --------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("CALL THE BLUFF", "Everyone shakes five dice under a cup and peeks at their own. Take turns bidding on how many dice on the whole table show a face — \"four 5s\" — always higher, or call LIAR. The cups lift and the dice are counted: whoever was wrong loses a die. The last cup with dice under it wins.")
	var v: VBoxContainer = f[1]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	var art := CupPreview.new()
	art.custom_minimum_size = Vector2(230, 200)
	top.add_child(art)
	var who := VBoxContainer.new()
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.add_theme_constant_override("separation", 8)
	who.add_child(UiTheme.section("PLAYING AS"))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(260, 42)
	_name_edit.text_submitted.connect(func(_x: String) -> void: _commit_name())
	_name_edit.focus_exited.connect(_commit_name)
	who.add_child(_name_edit)
	who.add_child(_row("Bots", _bots_picker()))
	_rules_label = UiTheme.label(_rules_text(), 14, UiTheme.MUTED)
	_rules_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who.add_child(_rules_label)
	top.add_child(who)
	v.add_child(top)
	v.add_child(UiTheme.section("BLUFFLINE TABLES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 8)
	v.add_child(_home_list)
	var tips := [
		"With 20 dice on the table, about three of any face is a fair guess. Count yours, then guess the rest.",
		"Bidding on a face you don't have makes the others doubt the ones they do.",
		"The player who loses a die opens the next round.",
		"SPOT ON is a call that the bid is exactly right: get it and you win a die back.",
		"Hard bots read the table: a rival who bids 4s twice probably holds some.",
	]
	var tip := UiTheme.label("TIP  ·  " + str(tips[randi() % tips.size()]), 14, Color("#b3a898"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	return f[0]

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Host a Bluffline table with your rules. Friends on your network (or Steam friends) sit down in a bot's seat, dice and all, even mid-match.")
	var v: VBoxContainer = f[1]
	v.add_child(_row("Bots", _bots_picker()))
	v.add_child(_row("Bot skill", _stepper(SKILLS, DiceConfig.skill, func(i: int) -> void: DiceConfig.skill = i)))
	var starts := ["Auto (5; 4 at 7-8 players)", "5 dice each", "4 dice each", "3 dice each (quick)", "2 dice each (sprint)"]
	var start_i := 0 if DiceConfig.start_dice == 0 else clampi(6 - DiceConfig.start_dice, 1, 4)
	v.add_child(_row("Dice", _stepper(starts, start_i, func(i: int) -> void:
		DiceConfig.start_dice = 0 if i == 0 else 6 - i
		_sync_rules())))
	v.add_child(_row("1s", _stepper(["1s are just 1s", "1s are wild"], 1 if DiceConfig.wild else 0, func(i: int) -> void: DiceConfig.wild = i == 1)))
	v.add_child(_row("Spot on", _stepper(["SPOT ON call on", "SPOT ON call off"], 0 if DiceConfig.exact else 1, func(i: int) -> void: DiceConfig.exact = i == 0)))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(260, 40)
	v.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN GAME", _host_custom_lan, 200, true))
	buttons.add_child(_button("HOST STEAM LOBBY", _host_steam, 200))
	v.add_child(buttons)
	var notes := UiTheme.label("1s WILD: every 1 counts as the face that was bid, and nobody bids on 1s. SPOT ON: instead of LIAR, call the bid exactly right. Right: you win back a die. Wrong: you lose one.", 14, UiTheme.MUTED)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(notes)
	return f[0]

func _build_hotseat() -> Control:
	var f := _page_frame("PASS THE PAD", "Two to six players share this screen and one controller (or the keyboard). When it is your turn the screen goes dark: take the pad, press A to peek at your dice, bid, and pass it on. Bots and friends on the network can join the table too.")
	var v: VBoxContainer = f[1]
	var opts: Array = []
	for n in range(2, 7):
		opts.append("%d players here" % n)
	_hot_step = Stepper.new()
	_hot_step.setup(opts, 0, 260.0)
	_hot_step.changed.connect(func(i: int) -> void:
		_hot_count = i + 2
		_show_hot_rows())
	v.add_child(_row("At this screen", _hot_step))
	# Everyone at the screen gets a name (and their seat's colour at the table).
	var names := GridContainer.new()
	names.columns = 2
	names.add_theme_constant_override("h_separation", 14)
	names.add_theme_constant_override("v_separation", 6)
	_hot_p1 = UiTheme.label("", 15, UiTheme.TEXT)
	_hot_p1.custom_minimum_size = Vector2(230, 34)
	_hot_p1.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	names.add_child(_hot_p1)
	_hot_rows = []
	for n in range(2, 7):
		var e := LineEdit.new()
		e.max_length = 16
		e.placeholder_text = "Player %d" % n
		e.text = DiceConfig.guest_names[n - 2]
		e.custom_minimum_size = Vector2(230, 34)
		e.select_all_on_focus = true
		var k := n - 2
		e.text_changed.connect(func(t: String) -> void: DiceConfig.guest_names[k] = Settings.clean_name(t) if t.strip_edges() != "" else "")
		names.add_child(e)
		_hot_rows.append(e)
	v.add_child(_row("Names", names))
	_show_hot_rows()
	v.add_child(_row("Bots", _bots_picker()))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("START", _start_hotseat, 240, true))
	buttons.add_child(_button("Game settings", func() -> void: _open_page("custom", true), 170))
	v.add_child(buttons)
	var notes := UiTheme.label("Nobody's dice show between turns, and the table turns so the player in turn sits nearest. At a reveal every cup lifts for everyone.", 14, UiTheme.MUTED)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(notes)
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Bluffline tables hosted on your network show up here. Or type the host's address.")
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
		["More / fewer dice in your bid", "↑ ↓  ·  W S", "D-pad ↑↓ / stick"],
		["Higher / lower face", "← →  ·  A D", "D-pad ←→ / stick"],
		["Bid", "ENTER / SPACE", "A"],
		["Call LIAR", "L", "Y"],
		["Call SPOT ON", "E", "X"],
		["Emotes", "1 - 6", "LB  RB  BACK"],
		["Menu", "ESC", "START"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 6)
	for head in ["", "KEYBOARD", "GAMEPAD"]:
		grid.add_child(UiTheme.section(head))
	for r: Array in rows:
		grid.add_child(UiTheme.label(r[0], 16, UiTheme.TEXT))
		grid.add_child(UiTheme.label(r[1], 16, GOLD))
		grid.add_child(UiTheme.label(r[2], 16, ACCENT))
	v.add_child(grid)
	var notes := [
		"A BID says how many dice on the WHOLE table show a face: \"four 5s\" means at least four 5s under all the cups together, yours included.",
		"Each bid must go higher: more dice (any face), or the same number of a higher face.",
		"LIAR: you think the last bid is too high. Every cup lifts and the dice are counted. Fewer than bid: the bidder loses a die. Otherwise you lose one.",
		"SPOT ON (on unless turned off): you think the last bid is EXACTLY right. Dead right: you win a die back (at full dice, the bidder pays one instead). Off by any number: you lose a die.",
		"1s WILD (off unless turned on): every 1 counts as the face that was bid, and nobody bids on 1s.",
		"The loser of a die opens the next round. Lose your last die and you are out. Last player with dice wins the match.",
		"Rule of thumb: one die in six shows any face (one in three with wild 1s), plus the ones you hold.",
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

func _dice_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "dice":
			out.append(g)
	return out

func _sync_games() -> void:
	for list: VBoxContainer in [_home_list, _lan_list]:
		if list == null:
			continue
		for c in list.get_children():
			c.queue_free()
		var games := _dice_games()
		if games.is_empty():
			list.add_child(UiTheme.label("No Bluffline tables found yet. QUICK GAME starts your own; friends on your network see it here.", 14, UiTheme.MUTED))
			continue
		# The home page has room for three; JOIN GAME lists up to six.
		var cap := 3 if list == _home_list else 6
		if games.size() > cap:
			var more := games.size() - cap
			games = games.slice(0, cap)
			games.append({"more": more})
		for g: Dictionary in games:
			if g.has("more"):
				list.add_child(UiTheme.label("+ %d more on JOIN GAME" % int(g.more) if list == _home_list else "+ %d more" % int(g.more), 14, UiTheme.MUTED))
				continue
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var l := UiTheme.label("%s's table  ·  %s  ·  %d / %d" % [g.name, str(g.map), int(g.players), DiceServer.MAX_PLAYERS], 16, UiTheme.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's table…" % g.name), 96, true)
			join.disabled = not Lan.compatible(g)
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
	# --host (command line only): a quick table only with --dice-quick.
	if Net.host_lan(Settings.port) != OK:
		_set_status("Could not host on port %d" % Settings.port, UiTheme.ACCENT)

func _quick_game() -> void:
	if _busy or _quick_pending:
		return
	DiceConfig.quick_pressed_ms = Time.get_ticks_msec()
	DiceConfig.hotseat = 1
	if DiceConfig.bots == 0:
		DiceConfig.bots = 3
	_commit_name()
	if Party.active():
		_host_quick()  # in a party, QUICK GAME starts Bluffline for everyone
		return
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for Bluffline tables on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _dice_games():
		if Lan.compatible(g):
			return g
	return {}

func _quick_decide() -> void:
	_quick_pending = false
	var g := _best_open()
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		_join_address(str(g.address), int(g.port), "Joining %s's table…" % g.name)
		return
	_host_quick()

func _host_quick() -> void:
	_quick_joining = false
	DiceConfig.quick = not Party.active()  # the bots play at the SkillLadder level
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom_lan() -> void:
	DiceConfig.quick = false
	DiceConfig.hotseat = 1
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
	DiceConfig.quick = false
	DiceConfig.hotseat = 1
	_commit_name()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _show_hot_rows() -> void:
	_hot_p1.text = "1  %s  (your profile)" % Settings.player_name
	for i in range(_hot_rows.size()):
		(_hot_rows[i] as LineEdit).visible = i + 2 <= _hot_count

func _start_hotseat() -> void:
	_commit_name()
	if Party.active() and Party.get_party().roster.size() + _hot_count - 1 > DiceServer.MAX_PLAYERS:
		_set_status("The party and %d players here make more than 8 seats." % _hot_count, UiTheme.ACCENT)
		return
	DiceConfig.hotseat = _hot_count
	DiceConfig.quick = false
	DiceConfig.save()
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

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
	DiceConfig.quick = false
	DiceConfig.hotseat = 1
	_commit_name()
	if Net.join_lan(address, port) != OK:
		_quick_joining = false
		_set_status("Could not start joining.", UiTheme.ACCENT)
		return
	_set_busy(text)

func _cancel_session() -> void:
	_quick_pending = false
	_quick_joining = false
	if Net.active() and not Party.active():  # never break up a party from here
		Net.leave()
	_set_status("Cancelled", UiTheme.MUTED)

func _set_busy(text: String) -> void:
	_busy = true
	_set_status(text, GOLD)
	_cancel.visible = true

func _set_status(text: String, col: Color) -> void:
	if col != GOLD:
		_busy = false
		_cancel.visible = false
	_status.text = text
	_status.add_theme_color_override("font_color", col)

func _on_session_ended(reason: String) -> void:
	if _quick_joining:
		_host_quick()
		return
	_set_status(reason, UiTheme.ACCENT)

## Hosting or welcomed: a Bluffline host's welcome says game "dice"; another
## game's host (joined by address) takes us to that game instead.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "dice")) if Net.is_client() else "dice"
	var scene := Games.scene_for(game) if game != "dice" else DICE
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

## BLUFFLINE: heavy letters, a row of dice rolling under them.
class Logo extends Control:
	const ACCENT := Color("#ff6f61")
	var _t := 0.0
	func _ready() -> void:
		custom_minimum_size = Vector2(400, 146)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		var f := UiTheme.display_font()
		# Five dice hopping along above the name, one face changing at a time.
		for k in range(5):
			var v := 1 + (int(_t * 1.2 + k * 1.7) % 6)
			var hop := maxf(0.0, sin(_t * 3.0 - k * 0.7))
			DiceArt.draw_die(self, Vector2(20 + k * 32, 20 - hop * 6.0), 22, v, Color.WHITE, 0.92)
		draw_string(f, Vector2(10, 100), "BLUFFLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 62, ACCENT.darkened(0.55))
		draw_string(f, Vector2(6, 96), "BLUFFLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 62, Color.WHITE)
		draw_string(UiTheme.bold_font(), Vector2(10, 136), "LIAR'S DICE · 2-8 PLAYERS · CALL THE BLUFF", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ACCENT)

## A leather cup shaking, slamming and lifting over five dice (decoration).
class CupPreview extends Control:
	const LEATHER := Color("#6b4026")
	const BAND := Color("#ff6f61")
	const BRASS := Color("#d9a441")
	var _t := 0.0
	var _faces := [3, 5, 5, 1, 6]
	func _process(d: float) -> void:
		var before := int(_t / 3.2)
		_t += d
		if int(_t / 3.2) != before:
			for i in range(5):
				_faces[i] = 1 + randi() % 6
		queue_redraw()
	func _ready() -> void:
		clip_contents = true
	func _ellipse(c: Vector2, r: Vector2, col: Color) -> void:
		draw_set_transform(c, 0.0, Vector2(1.0, r.y / r.x))
		draw_circle(Vector2.ZERO, r.x, col)
		draw_set_transform(Vector2.ZERO)
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_style_box(UiTheme.box(Color("#14382a"), Color(1, 1, 1, 0.08), 12, 1, 0), rect)
		# Lamp light on the felt.
		for k in range(6):
			_ellipse(Vector2(size.x * 0.5, size.y * 0.6), Vector2(size.x * (0.46 - k * 0.065), size.y * (0.3 - k * 0.04)), Color(0.45, 0.9, 0.55, 0.035))
		var c := Vector2(size.x * 0.5, size.y * 0.72)
		var k := fmod(_t, 3.2)
		# 0-0.7 shake (cup up a little), slam, 1.0-2.8 lifted, then down.
		var lift := clampf((k - 1.0) * 3.0, 0.0, 1.0) * clampf((3.0 - k) * 4.0, 0.0, 1.0)
		var shake := sin(_t * 46.0) * 4.0 if k < 0.7 else 0.0
		var hover := 10.0 if k < 0.7 else 0.0
		for i in range(5):
			var p := c + Vector2((i - 2) * 30, (i % 2) * 9 - 4)
			draw_rect(Rect2(p - Vector2(10, 8), Vector2(26, 22)), Color(0, 0, 0, 0.3))
			DiceArt.draw_die(self, p, 26, _faces[i], Color.WHITE)
		var bottom := c.y + 22 - lift * 56.0 - hover
		var top := bottom - 96.0
		var x := c.x + shake
		_ellipse(Vector2(c.x, c.y + 24), Vector2(96.0 + lift * 20.0, 15.0), Color(0, 0, 0, 0.35 - lift * 0.15))
		var hw := func(y: float) -> float: return lerpf(88.0, 66.0, (bottom - y) / (bottom - top))
		var body := PackedVector2Array([Vector2(x - 88, bottom), Vector2(x + 88, bottom), Vector2(x + 66, top), Vector2(x - 66, top)])
		draw_polygon(body, PackedColorArray([LEATHER.lightened(0.12), LEATHER.darkened(0.55), LEATHER.darkened(0.5), LEATHER.lightened(0.05)]))
		# A soft highlight down the lit side.
		draw_colored_polygon(PackedVector2Array([Vector2(x - 62, bottom), Vector2(x - 40, bottom), Vector2(x - 28, top), Vector2(x - 46, top)]), Color(1, 0.9, 0.8, 0.07))
		_ellipse(Vector2(x, top), Vector2(66, 12), LEATHER.darkened(0.25))
		_ellipse(Vector2(x, top - 4), Vector2(12, 6), BRASS)
		var by := bottom - 30.0
		var bw: float = hw.call(by)
		var bw2: float = hw.call(by - 12.0)
		draw_colored_polygon(PackedVector2Array([Vector2(x - bw, by), Vector2(x + bw, by), Vector2(x + bw2, by - 12), Vector2(x - bw2, by - 12)]), BAND)
		draw_rect(Rect2(x - 90, bottom - 5, 180, 7), BRASS)
		draw_rect(Rect2(x - 90, bottom - 5, 180, 2), BRASS.lightened(0.4))

## Menu backdrop: dark wood with a warm lamp glow.
class Backdrop extends Control:
	var _t := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#0f0a08"))
		for i in range(int(size.y / 40.0) + 1):
			draw_line(Vector2(0, i * 40.0), Vector2(size.x, i * 40.0 + 6.0), Color(1, 0.8, 0.6, 0.018), 2.0)
		var c := Vector2(size.x * 0.68, size.y * 0.42)
		for k in range(10):
			draw_circle(c, 120.0 + k * 60.0 + 6.0 * sin(_t * 0.7), Color(1.0, 0.7, 0.4, 0.012))
