extends Control
## Crownline's title screen (scenes/president_menu.tscn): QUICK GAME (join a
## Crownline table on the network, or deal at once against bots), CUSTOM
## GAME (seats, bot skill, rounds, turn timer; LAN or Steam), JOIN GAME,
## HOW TO PLAY, and a way back to Hardline. Mouse, keyboard and pad.

const TABLE := "res://scenes/president.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const SKILLS := ["Easy", "Normal", "Hard"]
const ACCENT := Color("#b48cff")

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
var _seat_steps: Array[Stepper] = []
var _port_edit: LineEdit
var _lan_list: VBoxContainer
var _home_list: VBoxContainer
var _address_edit: LineEdit
var _name_edit: LineEdit
var _rules_label: Label
var _quick_tag: Label

func _ready() -> void:
	PresConfig.quick = false  # QUICK GAME sets it again
	PresConfig.quick_match = false
	Settings.last_game = "president"
	PresConfig.ensure()
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("pres_menu_loop")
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
	elif Party.active():
		_set_status("Party of %d: set the rules, then QUICK GAME starts Crownline for everyone." % Party.get_party().roster.size(), PresArt.GOLD)
		_busy = false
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
	PresConfig.save()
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
	col.add_child(Logo.new())
	_play = Button.new()
	_play.text = "QUICK GAME"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 36)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := ACCENT.darkened(0.5) if st == "normal" else (ACCENT.darkened(0.3) if st == "hover" else (ACCENT.darkened(0.65) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, PresArt.GOLD if st != "normal" else ACCENT, 10, 3 if st == "focus" else 0, 10)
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
	# The bots you'll meet, on the button itself (the line under the seats
	# stepper says it too, but that is easy to miss).
	_quick_tag = UiTheme.label(SkillLadder.label(PresConfig.LADDER_ID), 15, PresArt.GOLD)
	_quick_tag.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_quick_tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_quick_tag.offset_right = -22
	_quick_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(_quick_tag)
	_nav.home = _play
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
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
		b.add_theme_stylebox_override("hover", UiTheme.box(ACCENT.darkened(0.35), PresArt.GOLD, 8, 2, 10))
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.05, 0.09, 0.93), UiTheme.PANEL_EDGE, 14, 1, 24))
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
		PresConfig.save()
		_sync_rules())
	return s

## A "Seats" picker; every page's picker shows the same setting.
func _seats_picker() -> Stepper:
	var opts: Array = []
	for n in range(3, 9):
		opts.append("%d seats" % n)
	var s := Stepper.new()
	s.setup(opts, PresConfig.seats - 3, 230.0)
	s.changed.connect(func(i: int) -> void:
		PresConfig.seats = i + 3
		PresConfig.save()
		_sync_rules()
		for other: Stepper in _seat_steps:
			if other != s and other.index != i:
				other.set_index(i))
	_seat_steps.append(s)
	return s

func _sync_rules() -> void:
	if _rules_label == null:
		return
	if _quick_tag != null:
		_quick_tag.text = SkillLadder.label(PresConfig.LADDER_ID)
	_rules_label.text = "QUICK GAME: %s (they get tougher as you win)  ·  %d seats  ·  %d rounds  ·  %s turns (%d s).  CUSTOM GAME picks your own (%s bots)." % [
		SkillLadder.label(PresConfig.LADDER_ID), PresConfig.seats, PresConfig.QUICK_ROUNDS, PresConfig.PACE_NAMES[PresConfig.pace].to_lower(),
		int(PresConfig.turn_seconds()), SKILLS[PresConfig.skill].to_lower()]

# --- Pages --------------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("CLIMB TO THE TOP", "A climbing card game for 3-8. Beat the pile with as many cards of a higher rank, or pass. Empty your hand first to become PRESIDENT; the last one holding cards is the SCUM and pays the President their two best cards next round. A QUICK GAME is three rounds (about 4 minutes), scored by rank.")
	var v: VBoxContainer = f[1]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	var art := Fan.new()
	art.custom_minimum_size = Vector2(250, 210)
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
	who.add_child(_row("Table", _seats_picker()))
	_rules_label = UiTheme.label("", 14, UiTheme.MUTED)
	_rules_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who.add_child(_rules_label)
	_sync_rules()
	if PresConfig.matches_won > 0 or PresConfig.presidencies > 0:
		who.add_child(UiTheme.label("Matches won here: %d" % PresConfig.matches_won, 14, PresArt.GOLD))
	top.add_child(who)
	v.add_child(top)
	v.add_child(UiTheme.section("CROWNLINE TABLES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 8)
	v.add_child(_home_list)
	var tips := [
		"Twos are the top card. Spend them to take the lead when it matters, not on the first trick.",
		"Dump low singles early: a lone 3 is hard to get rid of later.",
		"A pair can only be beaten by a higher pair. Keep your sets together.",
		"When everyone passes, the last player to play leads anything they like.",
		"Watch the card counts: someone on one card wins any trick you lead with a low single.",
		"The cursor starts on the cheapest legal play: A / Enter plays it at once.",
	]
	var tip := UiTheme.label("TIP  ·  " + str(tips[randi() % tips.size()]), 14, Color("#a8a3b8"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	return f[0]

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Host a Crownline table with your rules. Friends on your network (or Steam friends) take a seat; bots fill the rest and hand their seat, cards and score over to anyone who joins mid-match.")
	var v: VBoxContainer = f[1]
	v.add_child(_row("Table", _seats_picker()))
	v.add_child(_row("Bot skill", _stepper(SKILLS, PresConfig.skill, func(i: int) -> void: PresConfig.skill = i)))
	var round_opts: Array = []
	for n in [3, 5, 7]:
		round_opts.append("%d rounds" % n)
	v.add_child(_row("Match", _stepper(round_opts, [3, 5, 7].find(PresConfig.rounds) if PresConfig.rounds in [3, 5, 7] else 1,
		func(i: int) -> void: PresConfig.rounds = [3, 5, 7][i])))
	var pace_opts: Array = []
	for i in range(3):
		pace_opts.append("%s (%d s)" % [PresConfig.PACE_NAMES[i], int(PresConfig.PACE_SECONDS[i])])
	v.add_child(_row("Turn timer", _stepper(pace_opts, PresConfig.pace, func(i: int) -> void: PresConfig.pace = i)))
	v.add_child(_row("Dethroning", _stepper(["On: a beaten President falls to Scum", "Off (classic)"], 0 if PresConfig.dethrone else 1,
		func(i: int) -> void: PresConfig.dethrone = i == 0)))
	v.add_child(_row("2s clear", _stepper(["Off (everyone passes)", "On: playing a 2 clears pile"], 1 if PresConfig.twos_clear else 0,
		func(i: int) -> void: PresConfig.twos_clear = i == 1)))
	v.add_child(_row("Revolution", _stepper(["Off", "On: 4-of-a-kind reverses ranks"], 1 if PresConfig.revolution else 0,
		func(i: int) -> void: PresConfig.revolution = i == 1)))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(230, 40)
	v.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN GAME", _host_custom_lan, 200, true))
	buttons.add_child(_button("HOST STEAM LOBBY", _host_steam, 200))
	v.add_child(buttons)
	var notes := UiTheme.label("Easy bots play the cheapest card they can. Normal bots keep their sets whole and sit on twos and aces. Hard bots never break a set, count cards, remember where swapped cards went and gang up on whoever is about to go out. QUICK GAME starts at easy and gets tougher as you win.", 14, UiTheme.MUTED)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(notes)
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "Crownline tables hosted on your network show up here. Or type the host's address.")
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
	# Scrolls if a small window can't fit it; at 1600x900 it fits whole.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	(f[1] as VBoxContainer).add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(v)
	var rows := [
		["Choose a rank in your hand", "← / →  ·  click", "D-pad / stick"],
		["How many to lead", "↑ / ↓  ·  wheel", "D-pad ↑ / ↓"],
		["Next / previous legal play", "TAB / Q", "RB / LB"],
		["Play", "ENTER / SPACE  ·  click twice", "A"],
		["Pass", "P / X / BACKSPACE", "X"],
		["Card swap: give the picked cards", "ENTER (← / → to change a pick)", "A"],
		["Taunt", "1 - 6", "Y"],
		["Menu", "ESC", "START"],
	]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 3)
	for head in ["", "KEYBOARD / MOUSE", "GAMEPAD"]:
		grid.add_child(UiTheme.section(head))
	for r: Array in rows:
		grid.add_child(UiTheme.label(r[0], 14, UiTheme.TEXT))
		grid.add_child(UiTheme.label(r[1], 14, PresArt.GOLD))
		grid.add_child(UiTheme.label(r[2], 14, ACCENT))
	v.add_child(grid)
	var notes := [
		"Cards rank 3 (low) … 10, J, Q, K, A, 2 (high). Suits don't matter. The whole deck is dealt.",
		"The leader plays one card, a pair, three or four of one rank. Each player in turn plays the same number of a HIGHER rank, or passes. When everyone else has passed, the pile clears and the last player to play leads. On a pair of 9s you need a pair of 10s or better; a single 2 beats any single.",
		"First out is PRESIDENT, then VICE; the last two are VICE-SCUM and SCUM; everyone else is a CITIZEN. Points per round: 4, 3, 2, 1, 0.",
		"Before each later round the Scum hands the President their two best cards and gets any two back (Vices swap one). The Scum leads first.",
		"DETHRONED: if anyone but the President goes out first, the President drops their cards and finishes last. (CUSTOM GAME can turn this off.)",
		"HOUSE RULES (CUSTOM GAME): 2s Clear Immediately clears the pile to you as soon as you play a 2; 4-of-a-Kind Revolution reverses the rank hierarchy (3 high, 2 low) for the rest of the round.",
		"Turns are timed; with nothing that beats the pile you pass by yourself. Playable cards lift, the rest grey out, and the strip under the pile lights every rank that beats it.",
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

func _tables() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "president":
			out.append(g)
	return out

func _sync_games() -> void:
	for list: VBoxContainer in [_home_list, _lan_list]:
		if list == null:
			continue
		for c in list.get_children():
			c.queue_free()
		var games := _tables()
		if games.is_empty():
			list.add_child(UiTheme.label("No Crownline tables found yet. QUICK GAME deals your own; friends on your network see it here.", 14, UiTheme.MUTED))
			continue
		for g: Dictionary in games:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var l := UiTheme.label("%s's table  ·  %s  ·  %d / 8 people" % [g.name, str(g.map), int(g.players)], 16, UiTheme.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's table…" % g.name), 96, true)
			join.disabled = not Lan.compatible(g) or int(g.players) >= int(g.get("max", 8))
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
	_commit_name()
	if Party.active():
		_host_quick()  # starts it for the party on the party's connection
		return
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for Crownline tables on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _tables():
		if Lan.compatible(g) and int(g.players) < int(g.get("max", 8)):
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
	PresConfig.quick = not Party.active()
	PresConfig.quick_match = true
	if not _host_on_free_port():
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom_lan() -> void:
	_commit_name()
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	Settings.save()
	PresConfig.quick_match = false
	if Net.host_lan(port) != OK:
		_set_status("Port %d is busy. Try another port." % port, UiTheme.ACCENT)

func _host_steam() -> void:
	_commit_name()
	PresConfig.quick_match = false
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
	_commit_name()
	if Party.active():
		_set_status("You're in a party: QUICK GAME or a HOST button starts Crownline for everyone.", UiTheme.ACCENT)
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
	_set_status(text, PresArt.GOLD)
	_cancel.visible = true

func _set_status(text: String, col: Color) -> void:
	if col != PresArt.GOLD:
		_busy = false
		_cancel.visible = false
	_status.text = text
	_status.add_theme_color_override("font_color", col)

func _on_session_ended(reason: String) -> void:
	if _quick_joining:
		_host_quick()
		return
	_set_status(reason, UiTheme.ACCENT)

## Hosting or welcomed: a Crownline host's welcome says game "president";
## another game's host (joined by address) takes us to that game instead.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "president")) if Net.is_client() else "president"
	var scene := TABLE if game == "president" else Games.scene_for(game)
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

## CROWNLINE: heavy letters under a small crown.
class Logo extends Control:
	var _t := 0.0
	func _ready() -> void:
		custom_minimum_size = Vector2(400, 130)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		var f := UiTheme.display_font()
		var bob := sin(_t * 2.0) * 2.0
		PresArt._crown(self, Vector2(36, 26 + bob), 40.0, PresArt.GOLD, PresArt.GOLD_DARK)
		draw_string(f, Vector2(10, 98), "CROWNLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 62, Color("#b48cff").darkened(0.55))
		draw_string(f, Vector2(6, 94), "CROWNLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 62, Color.WHITE)
		draw_string(UiTheme.bold_font(), Vector2(70, 34), "PRESIDENT · VICE · CITIZEN · SCUM", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, PresArt.GOLD)
		draw_string(UiTheme.bold_font(), Vector2(10, 122), "A CLIMBING CARD GAME FOR 3-8", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#b48cff"))

## A hand of cards fanning out, a two on top (decoration).
class Fan extends Control:
	var _t := 0.0
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_style_box(UiTheme.box(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.08), 10, 1, 0), Rect2(Vector2.ZERO, size))
		var cards := [0, 13, 22, 35, 41, 47, 51]
		var c := Vector2(size.x * 0.5, size.y * 0.78)
		var spread := 0.16 + 0.03 * sin(_t * 1.3)
		for i in range(cards.size()):
			var a := (i - (cards.size() - 1) * 0.5) * spread
			var p := c + Vector2(0, -95).rotated(a)
			PresArt.card(self, cards[i], p, a, 0.72, true)

## Menu backdrop: dark wallpaper and slowly falling card silhouettes.
class Backdrop extends Control:
	var _t := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#0d0b14"))
		var step := 72.0
		for i in range(int(size.x / step) + 1):
			draw_rect(Rect2(i * step, 0, step * 0.5, size.y), Color(1, 1, 1, 0.014))
		for k in range(14):
			var x := fmod(k * 137.0 + 40.0, size.x)
			var y := fmod(_t * (14.0 + k % 5 * 4.0) + k * 211.0, size.y + 200.0) - 100.0
			draw_set_transform(Vector2(x, y), _t * 0.2 + k, Vector2(0.5, 0.5))
			draw_rect(Rect2(-50, -70, 100, 140), Color(0.7, 0.55, 1.0, 0.035))
		draw_set_transform_matrix(Transform2D.IDENTITY)
