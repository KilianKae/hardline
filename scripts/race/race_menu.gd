extends Control
## Skidline's title screen (scenes/race_menu.tscn), the racing game's twin of
## Hardline's main menu: QUICK RACE (join a race on the network or start one
## at once; bots only if picked), the DAILY track, CUSTOM RACE, TIME TRIAL (solo,
## medals and your best-lap ghost), COUCH RACE (split screen for 2-4 players
## at one machine), JOIN RACE, GARAGE (name, colour, car), HOW TO DRIVE, and
## a button back to Hardline. Mouse, keyboard and pad.

const RACE := "res://scenes/race.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "trial", "couch", "join", "garage", "howto"]
const QUICK_WAIT := 1.2
## Share of quick races on a fresh generated circuit.
const QUICK_FRESH := 0.75
## Quick races started since launch.
static var _quick_races := 0
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10
const SKILLS := ["Easy", "Normal", "Hard"]
const MODE_INFO := {
	"race": "Classic race: first across the line after the last lap wins. Points 10-8-6-5-4-3-2-1.",
	"knockout": "From 30 s in, the last car is knocked out every 15 s. Last car driving wins.",
	"trial": "No collisions, no items: set your best lap. Medals and a ghost of your best lap.",
}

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
# Custom race.
var _mode_step: Stepper
var _track_step: Stepper
var _track_ids: Array = []
var _laps_step: Stepper
var _bots_step: Stepper
## Every "Bots" picker (home, custom, couch) shows the same setting.
var _bot_steps: Array[Stepper] = []
var _skill_step: Stepper
var _items_step: Stepper
var _cup_step: Stepper
var _port_edit: LineEdit
var _preview: TrackPreview
var _preview_name: Label
var _preview_info: Label
# Join / home lists.
var _lan_list: VBoxContainer
var _home_list: VBoxContainer
var _address_edit: LineEdit
# Couch race: one device per player, P1 first.
var _couch := PackedStringArray()
var _couch_slots: Array = []
var _couch_start: Button
var _couch_info: Label
# Garage.
var _name_edit: LineEdit
var _cars: Array = []
var _body_label: Label
var _paint_label: Label
var _paint_note: Label
var _paint_view := 0
var _garage_car: CarPreview

func _ready() -> void:
	Settings.last_game = "race"
	_restore_setup()
	_couch = Settings.couch_devices.duplicate()
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("race_menu_loop")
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
		_quick_race.call_deferred()

func _exit_tree() -> void:
	Lan.listen(false)
	Settings.save()

# --- Building ------------------------------------------------------------------------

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
	_pages.trial = _build_trial()
	_pages.couch = _build_couch()
	_pages.join = _build_join()
	_pages.garage = _build_garage()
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
	_play.text = "QUICK RACE"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 80)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 36)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bgc := UiTheme.DASH.darkened(0.35) if st == "normal" else (UiTheme.DASH.darkened(0.15) if st == "hover" else (UiTheme.DASH.darkened(0.55) if st == "pressed" else Color.TRANSPARENT))
		var s := UiTheme.box(bgc, UiTheme.ACCENT_2 if st != "normal" else UiTheme.DASH, 10, 3 if st == "focus" else 0, 10)
		s.skew = Vector2(0.12, 0)
		s.content_margin_left = 26
		_play.add_theme_stylebox_override(st, s)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick_race())
	# The quick race's bot level, on the button (SkillLadder).
	var lvl := UiTheme.label(SkillLadder.label("race") + "  ▸", 16, Color.WHITE)
	lvl.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	lvl.position = Vector2(-150, -11)
	lvl.size = Vector2(130, 22)
	lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lvl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(lvl)
	col.add_child(_play)
	_nav.home = _play
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	col.add_child(_nav_button("DAILY TRACK", "", _play_daily))
	col.add_child(_nav_button("CUSTOM RACE", "custom"))
	col.add_child(_nav_button("TIME TRIAL", "trial"))
	col.add_child(_nav_button("COUCH RACE", "couch"))
	col.add_child(_nav_button("JOIN RACE", "join"))
	col.add_child(_nav_button("GARAGE", "garage"))
	col.add_child(_nav_button("HOW TO DRIVE", "howto"))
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
		s.border_color = UiTheme.DASH if st != "normal" else Color.TRANSPARENT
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
		b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.DASH.darkened(0.4), UiTheme.DASH, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.DASH.darkened(0.2), UiTheme.ACCENT_2, 8, 2, 10))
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
	mark.color = UiTheme.DASH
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

func _stepper(opts: Array, current: int) -> Stepper:
	var s := Stepper.new()
	s.setup(opts, current, 230.0)
	s.changed.connect(func(_i: int) -> void: _on_custom_changed())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

## A "Bots" picker: No bots, 1 bot … 7 bots. Saved at once and mirrored on
## every page's picker.
func _bots_picker(quick := false) -> Stepper:
	var opts: Array = []
	for n in range(8):
		# A quick race always has bots: its 0 says what happens.
		opts.append("Auto (5 bots)" if quick and n == 0 else bots_text(n))
	var s := Stepper.new()
	s.setup(opts, clampi(Settings.race_bots, 0, 7), 230.0)
	s.changed.connect(func(i: int) -> void:
		Settings.race_bots = i
		Settings.save()
		for other: Stepper in _bot_steps:
			if other != s and other.index != i:
				other.set_index(i)
		_on_custom_changed()
		_sync_couch())
	_bot_steps.append(s)
	return s

# --- Pages -----------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("START YOUR ENGINES", "QUICK RACE joins a race on your network, or starts your own in seconds, usually on a fresh circuit. Friends can drop in during the warm-up.")
	var v: VBoxContainer = f[1]
	v.add_child(_row("Bots", _bots_picker(true)))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	var car := CarPreview.new()
	car.custom_minimum_size = Vector2(170, 120)
	_cars.append(car)
	top.add_child(car)
	var who := VBoxContainer.new()
	who.add_child(UiTheme.section("DRIVING AS"))
	var nm := UiTheme.label(Settings.player_name, 26, UiTheme.TEXT)
	nm.add_theme_font_override("font", _bold)
	who.add_child(nm)
	who.add_child(_button("Garage", func() -> void: _open_page("garage", true), 140))
	top.add_child(who)
	var daily := VBoxContainer.new()
	daily.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	daily.add_child(UiTheme.section("TODAY'S DAILY TRACK"))
	var did := TrackDefs.daily_id()
	var dl := UiTheme.label("A new circuit every day, the same for everyone. %s." % RaceRecords.lap_line(did), 14, UiTheme.MUTED)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	daily.add_child(dl)
	daily.add_child(_button("Drive the daily track", _play_daily, 220, true))
	top.add_child(daily)
	v.add_child(top)
	v.add_child(UiTheme.section("RACES ON YOUR NETWORK"))
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 8)
	v.add_child(_home_list)
	var tips := [
		"Hold DRIFT (Space) through a corner: blue, orange, purple sparks, then let go for a mini-turbo.",
		"Tuck in behind another car to charge a slipstream: a free burst of top speed.",
		"Items favour the back of the pack: the last car gets the rockets and triple nitros.",
		"Off the road you lose half your speed. A boost powers through grass.",
		"Press R to put the car back on the road if you get stuck.",
	]
	var tip := UiTheme.label("TIP  ·  " + str(tips[randi() % tips.size()]), 14, Color("#9aa3b3"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	v.add_child(UiTheme.section("YOUR RECORDS"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	for id: String in TrackDefs.ids():
		grid.add_child(_record_card(id))
	v.add_child(grid)
	return f[0]

## Track thumbnail, best lap, medal and wins; clicking practises it.
func _record_card(id: String) -> Control:
	var card := HBoxContainer.new()
	card.add_theme_constant_override("separation", 10)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pv := TrackPreview.new()
	pv.custom_minimum_size = Vector2(96, 60)
	pv.set_track(id)
	card.add_child(pv)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm := UiTheme.label(TrackDefs.display_name(id), 16, UiTheme.TEXT)
	nm.add_theme_font_override("font", _bold)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.clip_text = true
	col.add_child(nm)
	var medal := RaceRecords.medal(id)
	# Wraps rather than widening the page past the window.
	var info := UiTheme.label(RaceRecords.lap_line(id), 13, UiTheme.MUTED)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size.x = 120
	col.add_child(info)
	var w := RaceRecords.wins(id)
	var extra := []
	if medal >= 0:
		extra.append(str(RaceRecords.MEDALS[medal]))
	if w > 0:
		extra.append("%d win%s" % [w, "" if w == 1 else "s"])
	if not extra.is_empty():
		col.add_child(UiTheme.label("  ·  ".join(extra), 13, RaceRecords.MEDAL_COLORS[medal] if medal >= 0 else UiTheme.ACCENT_2))
	card.add_child(col)
	return card

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM RACE", "Host a race with your rules. Bots are optional: pick how many race (they give up seats only when the grid is full).")
	var v: VBoxContainer = f[1]
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	var modes: Array = []
	for m: String in RaceServer.MODES:
		modes.append(RaceServer.MODE_NAMES[m])
	_mode_step = _stepper(modes, maxi(0, RaceServer.MODES.find(Settings.race_mode)))
	left.add_child(_row("Mode", _mode_step))
	_track_ids = TrackDefs.ids()
	_track_ids.append(TrackDefs.RANDOM)
	_track_ids.append(TrackDefs.DAILY)
	var names: Array = []
	for id: String in _track_ids:
		names.append(TrackDefs.display_name(id))
	_track_step = _stepper(names, maxi(0, _track_ids.find(Settings.race_track)))
	left.add_child(_row("Track", _track_step))
	var lap_opts: Array = ["Track default"]
	for n in range(1, 10):
		lap_opts.append("%d laps" % n if n > 1 else "1 lap")
	_laps_step = _stepper(lap_opts, clampi(Settings.race_laps, 0, 9))
	left.add_child(_row("Laps", _laps_step))
	_bots_step = _bots_picker()
	left.add_child(_row("Bots", _bots_step))
	_skill_step = _stepper(SKILLS, clampi(Settings.bot_skill, 0, 2))
	left.add_child(_row("Bot skill", _skill_step))
	_items_step = _stepper(["Items on", "Items off"], 0 if Settings.race_items else 1)
	left.add_child(_row("Items", _items_step))
	_cup_step = _stepper(["Single races (vote)", "Cup of 4 races"], 1 if Settings.race_cup else 0)
	left.add_child(_row("Event", _cup_step))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(230, 40)
	left.add_child(_row("LAN port", _port_edit))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.add_child(_button("HOST LAN RACE", _host_custom_lan, 200, true))
	buttons.add_child(_button("HOST STEAM LOBBY", _host_steam, 200))
	left.add_child(buttons)
	h.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview = TrackPreview.new()
	_preview.custom_minimum_size = Vector2(280, 190)
	right.add_child(_preview)
	_preview_name = UiTheme.label("", 22, UiTheme.TEXT)
	_preview_name.add_theme_font_override("font", _bold)
	right.add_child(_preview_name)
	_preview_info = UiTheme.label("", 14, UiTheme.MUTED)
	_preview_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_info.custom_minimum_size.x = 260
	right.add_child(_preview_info)
	h.add_child(right)
	v.add_child(h)
	_on_custom_changed()
	return f[0]

func _sync_couch_later() -> void:
	_sync_couch()

func _on_custom_changed() -> void:
	if _mode_step == null or _track_step == null or _preview == null:
		return
	if _couch_start != null:
		_apply_custom()
	var mode: String = RaceServer.MODES[_mode_step.index]
	var id: String = _track_ids[_track_step.index]
	_preview.set_track(id)
	_preview_name.text = TrackDefs.display_name(id)
	var d := TrackDefs.find(id)
	var info := str(d.get("blurb", "A fresh circuit from a random seed." if id == TrackDefs.RANDOM else "Today's circuit, the same for everyone."))
	info += "\n\n" + str(MODE_INFO.get(mode, ""))
	if RaceRecords.best_lap(id) > 0.0 or RaceRecords.legacy_lap(id) > 0.0:
		info += "\n\n" + RaceRecords.lap_line(id)
	_preview_info.text = info

func _build_trial() -> Control:
	var f := _page_frame("TIME TRIAL", "Just you, the clock and the ghost of your best lap. Beat the AUTHOR time (the hard bot's lap) for the top medal.")
	var v: VBoxContainer = f[1]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	var ids: Array = TrackDefs.ids()
	ids.append(TrackDefs.daily_id())
	for id: String in ids:
		var card := HBoxContainer.new()
		card.add_theme_constant_override("separation", 10)
		var pv := TrackPreview.new()
		pv.custom_minimum_size = Vector2(110, 70)
		pv.set_track(id)
		card.add_child(pv)
		var col := VBoxContainer.new()
		col.add_child(UiTheme.label(TrackDefs.display_name(id), 17, UiTheme.TEXT))
		var medal := RaceRecords.medal(id)
		var best := UiTheme.label(RaceRecords.lap_line(id), 13, UiTheme.MUTED)
		if medal >= 0:
			best.text += "  ·  %s" % RaceRecords.MEDALS[medal]
			best.add_theme_color_override("font_color", RaceRecords.MEDAL_COLORS[medal])
		col.add_child(best)
		var drive := _button("DRIVE", _start_trial.bind(id), 140, true)
		drive.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		col.add_child(drive)
		card.add_child(col)
		grid.add_child(card)
	v.add_child(grid)
	return f[0]

func _build_couch() -> Control:
	var f := _page_frame("COUCH RACE", "Two to four players on this screen, split into panes, each on their own controls. Add bots if you like; friends on your network can still join.")
	var v: VBoxContainer = f[1]
	var how := UiTheme.label("JOIN with your DRIFT button: SPACE on the left half of the keyboard, the / key or RIGHT SHIFT on the right half, RB or B on a gamepad.  Leave with ITEM: E, the . key or LB.", 15, UiTheme.ACCENT_2)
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
		card.custom_minimum_size = Vector2(0, 112)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		_couch_slots.append(card)
	v.add_child(grid)
	v.add_child(_row("Bots", _bots_picker()))
	_couch_info = UiTheme.label("", 14, UiTheme.MUTED)
	_couch_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_couch_info)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	_couch_start = _button("START COUCH RACE", _start_couch, 240, true)
	buttons.add_child(_couch_start)
	buttons.add_child(_button("Race settings", func() -> void: _open_page("custom", true), 170))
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
	var mode := Settings.race_mode if Settings.race_mode != "trial" else "race"
	_couch_info.text = "%s  ·  %s  ·  %s  ·  %s  ·  items %s.   (Race settings change these; Time Trial is single-player.)" % [
		RaceServer.MODE_NAMES.get(mode, "Race"), TrackDefs.display_name(Settings.race_track),
		"track laps" if Settings.race_laps <= 0 else "%d laps" % Settings.race_laps, bots_text(Settings.race_bots),
		"on" if Settings.race_items else "off"]

## Couch page: a device joins with its DRIFT button and leaves with ITEM.
func _couch_input(event: InputEvent) -> bool:
	var dev := ""
	var join := false
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_SPACE:
				dev = "keys_a"
				join = true
			KEY_SLASH:
				dev = "keys_b"
				join = true
			KEY_SHIFT:
				if key.location == KEY_LOCATION_RIGHT:
					dev = "keys_b"
					join = true
			KEY_E:
				dev = "keys_a"
			KEY_PERIOD:
				dev = "keys_b"
	var pad := event as InputEventJoypadButton
	if pad != null and pad.pressed:
		if pad.button_index in [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_B]:
			dev = "pad:%d" % pad.device
			join = true
		elif pad.button_index == JOY_BUTTON_LEFT_SHOULDER:
			dev = "pad:%d" % pad.device
	if dev == "":
		return false
	var i := _couch.find(dev)
	if join and i < 0 and _couch.size() < 4:
		_couch.append(dev)
		Audio.flat("race_horn_%d" % (_couch.size() % 3 + 1), -6.0)
	elif not join and i >= 0:
		_couch.remove_at(i)
		Audio.flat("ui_click", -6.0)
	_sync_couch()
	return true

func _start_couch() -> void:
	if _couch.size() < 2:
		_set_status("A couch race needs two players: press DRIFT on a second device.", UiTheme.ACCENT)
		return
	_commit_name()
	_begin_setup()
	if Settings.race_mode == "trial":
		Settings.race_mode = "race"
	Settings.couch_devices = _couch.duplicate()
	if not _host_on_free_port():
		Settings.couch_devices = PackedStringArray()
		_restore_setup()
		_set_status("Could not host a race: the ports are busy.", UiTheme.ACCENT)

func _build_join() -> Control:
	var f := _page_frame("JOIN RACE", "Races hosted on your network show up here. Or type the host's address.")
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

func _build_garage() -> Control:
	var f := _page_frame("GARAGE", "Your name, colour and car. Cars only differ in looks: every car drives the same.")
	var v: VBoxContainer = f[1]
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(260, 42)
	_name_edit.text_submitted.connect(func(_t2: String) -> void: _commit_name())
	_name_edit.focus_exited.connect(_commit_name)
	v.add_child(_row("Name", _name_edit))
	var swatches := HBoxContainer.new()
	swatches.add_theme_constant_override("separation", 8)
	for i in range(-1, Player.COLORS.size()):
		var b := Button.new()
		b.custom_minimum_size = Vector2(40, 40)
		b.text = "?" if i < 0 else ""
		var col: Color = Color("#3a3f4c") if i < 0 else Player.COLORS[i]
		b.add_theme_stylebox_override("normal", UiTheme.box(col, Color.WHITE if Settings.color_pref == i else Color.TRANSPARENT, 20, 3, 0))
		b.add_theme_stylebox_override("hover", UiTheme.box(col.lightened(0.15), UiTheme.ACCENT_2, 20, 3, 0))
		b.add_theme_stylebox_override("focus", UiTheme.box(col, UiTheme.ACCENT_2, 20, 3, 0))
		b.pressed.connect(func() -> void:
			Settings.color_pref = i
			Audio.flat("ui_click", -6.0)
			for c2 in swatches.get_children():
				var idx := c2.get_index() - 1
				var cc: Color = Color("#3a3f4c") if idx < 0 else Player.COLORS[idx]
				(c2 as Button).add_theme_stylebox_override("normal", UiTheme.box(cc, Color.WHITE if idx == i else Color.TRANSPARENT, 20, 3, 0))
			_refresh_cars())
		swatches.add_child(b)
	v.add_child(_row("Colour", swatches))
	var body_row := HBoxContainer.new()
	body_row.add_theme_constant_override("separation", 10)
	body_row.add_child(_button("◂", func() -> void: _step_body(-1), 50))
	_body_label = UiTheme.label(RaceCar.BODIES[Settings.car_body], 20, UiTheme.TEXT)
	_body_label.custom_minimum_size.x = 120
	_body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body_row.add_child(_body_label)
	body_row.add_child(_button("▸", func() -> void: _step_body(1), 50))
	v.add_child(_row("Car", body_row))
	var paint_row := HBoxContainer.new()
	paint_row.add_theme_constant_override("separation", 10)
	paint_row.add_child(_button("◂", func() -> void: _step_paint(-1), 50))
	_paint_label = UiTheme.label("", 20, UiTheme.TEXT)
	_paint_label.custom_minimum_size.x = 160
	_paint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	paint_row.add_child(_paint_label)
	paint_row.add_child(_button("▸", func() -> void: _step_paint(1), 50))
	_paint_note = UiTheme.label("", 14, UiTheme.MUTED)
	paint_row.add_child(_paint_note)
	v.add_child(_row("Paint", paint_row))
	_paint_view = RaceRecords.paint_to_use()
	var big := CarPreview.new()
	big.custom_minimum_size = Vector2(300, 190)
	big.zoom = 3.6
	big.paint = _paint_view
	_garage_car = big
	_cars.append(big)
	_sync_paint.call_deferred()
	v.add_child(big)
	var gas := CheckButton.new()
	gas.text = "Auto-gas: the car accelerates by itself, you only steer (and brake)"
	gas.button_pressed = Settings.auto_gas
	gas.toggled.connect(func(on: bool) -> void:
		Settings.auto_gas = on
		Settings.save())
	v.add_child(gas)
	return f[0]

## Browses every paint job; locked ones show in the preview with their goal
## but are not kept.
func _step_paint(dir: int) -> void:
	_paint_view = posmod(_paint_view + dir, RaceCar.PAINTS.size())
	if RaceRecords.paint_unlocked(_paint_view):
		Settings.car_paint = _paint_view
		Settings.save()
	_sync_paint()
	_refresh_cars()

func _sync_paint() -> void:
	if _paint_label == null:
		return
	var open := RaceRecords.paint_unlocked(_paint_view)
	_paint_label.text = RaceCar.PAINTS[_paint_view] if open else "🔒 " + RaceCar.PAINTS[_paint_view]
	_paint_label.add_theme_color_override("font_color", UiTheme.TEXT if open else UiTheme.MUTED)
	var got := RaceRecords.unlocked_paints().size()
	if open:
		_paint_note.text = "%d / %d paints unlocked" % [got, RaceCar.PAINTS.size()]
		_paint_note.add_theme_color_override("font_color", UiTheme.MUTED)
	else:
		var p := RaceRecords.paint_progress(_paint_view)
		_paint_note.text = "%s  (%d / %d)" % [RaceRecords.paint_goal(_paint_view), p.x, p.y]
		_paint_note.add_theme_color_override("font_color", UiTheme.ACCENT_2)

func _step_body(dir: int) -> void:
	Settings.car_body = posmod(Settings.car_body + dir, RaceCar.BODIES.size())
	_body_label.text = RaceCar.BODIES[Settings.car_body]
	_refresh_cars()
	Settings.save()

func _refresh_cars() -> void:
	if _garage_car != null:
		_garage_car.paint = _paint_view
	for c: CarPreview in _cars:
		c.refresh()

func _build_howto() -> Control:
	var f := _page_frame("HOW TO DRIVE", "")
	var v: VBoxContainer = f[1]
	var rows := [
		["Gas / brake & reverse", "W / S  ·  ↑ / ↓", "RT / LT  (or A / X)"],
		["Steer", "A / D  ·  ← / →", "Left stick"],
		["Drift (hold) → mini-turbo", "SPACE / SHIFT", "RB / B"],
		["Use item", "E / CTRL / ENTER", "LB"],
		["Back on the road", "R", "Y"],
		["Horn", "H", "L-stick click"],
		["Standings / menu", "TAB / ESC", "VIEW / START"],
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
		grid.add_child(UiTheme.label(r[2], 16, UiTheme.DASH))
	v.add_child(grid)
	var notes := [
		"RACE: 3 to 5 laps, about a minute. First across the line after the last lap wins. Your place and the gaps are on the left.",
		"DRIFT: hold drift while turning. Sparks go blue, orange, then purple. Release for a mini-turbo; longer drift, bigger boost.",
		"SLIPSTREAM: stay right behind another car for a moment to get a burst of top speed.",
		"BOOST PADS (blue chevrons) and RAMPS (yellow stripes) are on the road. Ice and oil make you slide; mud and grass slow you down.",
		"ITEM BOXES (?): nitro, triple nitro, oil slick (dropped behind), homing rocket (finds the car ahead), shield. Cars at the back get the best ones.",
		"Bump other cars freely: nobody gets wrecked, only pushed.",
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

func _race_games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "race":
			out.append(g)
	return out

func _sync_games() -> void:
	for list: VBoxContainer in [_home_list, _lan_list]:
		if list == null:
			continue
		for c in list.get_children():
			c.queue_free()
		var games := _race_games()
		if games.is_empty():
			list.add_child(UiTheme.label("No races found yet. QUICK RACE starts your own; friends on your network see it here.", 14, UiTheme.MUTED))
			continue
		for g: Dictionary in games:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var l := UiTheme.label("%s  ·  %s  ·  %d / %d" % [g.name, TrackDefs.display_name(str(g.map)), int(g.players), int(g.max)], 16, UiTheme.TEXT)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's race…" % g.name), 96, true)
			join.disabled = not Lan.compatible(g) or int(g.players) >= int(g.max)
			row.add_child(join)
			list.add_child(row)

# --- Actions ------------------------------------------------------------------------------

func _commit_name() -> void:
	if _name_edit != null:
		Settings.player_name = Settings.clean_name(_name_edit.text)
		_name_edit.text = Settings.player_name
	Settings.save()

func _begin_setup() -> void:
	RaceServer.ladder = false
	var saved := {}
	for k: String in Settings.RACE_SETUP_KEYS:
		saved[k] = Settings.get(k)
	Settings.race_saved = saved

func _restore_setup() -> void:
	if Settings.race_saved.is_empty():
		return
	for k: String in Settings.race_saved:
		Settings.set(k, Settings.race_saved[k])
	Settings.race_saved = {}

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
	_begin_setup()
	if Net.host_lan(Settings.port) != OK:
		_restore_setup()
		_set_status("Could not host on port %d" % Settings.port, UiTheme.ACCENT)

func _quick_race() -> void:
	if _busy or _quick_pending:
		return
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and _best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for races on your network…")
		return
	_quick_decide()

func _best_open() -> Dictionary:
	for g: Dictionary in _race_games():
		if Lan.compatible(g) and int(g.players) < int(g.max):
			return g
	return {}

func _quick_decide() -> void:
	_quick_pending = false
	var g := _best_open()
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		_join_address(str(g.address), int(g.port), "Joining %s's race…" % g.name)
		return
	_host_quick()

func _host_quick() -> void:
	_quick_joining = false
	_begin_setup()
	Settings.race_mode = "race"
	# Mostly a fresh generated circuit; now and then a hand-made one. The
	# first quick race of a launch is always fresh, so it differs each time.
	var fresh := _quick_races == 0 or randf() < QUICK_FRESH
	_quick_races += 1
	Settings.race_track = TrackDefs.RANDOM if fresh else str(TrackDefs.ids().pick_random())
	Settings.race_items = true
	Settings.race_cup = false
	# Nobody to race on an empty track: the first quick race is never one.
	if Settings.race_bots <= 0:
		Settings.race_bots = 5
	# Their level follows the SkillLadder (easy first, a win steps it up).
	RaceServer.ladder = true
	if not _host_on_free_port():
		_restore_setup()
		_set_status("Could not host a race: the ports are busy.", UiTheme.ACCENT)

func _play_daily() -> void:
	_start_trial(TrackDefs.daily_id())

func _start_trial(id: String) -> void:
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	_begin_setup()
	Settings.race_mode = "trial"
	Settings.race_track = id
	Settings.race_bots = 0
	Settings.race_items = false
	Settings.race_cup = false
	if not _host_on_free_port():
		_restore_setup()
		_set_status("Could not start: the ports are busy.", UiTheme.ACCENT)

func _apply_custom() -> void:
	_sync_couch_later.call_deferred()
	Settings.race_mode = RaceServer.MODES[_mode_step.index]
	Settings.race_track = _track_ids[_track_step.index]
	Settings.race_laps = _laps_step.index
	Settings.race_bots = _bots_step.index
	Settings.bot_skill = _skill_step.index
	Settings.race_items = _items_step.index == 0
	Settings.race_cup = _cup_step.index == 1
	Settings.save()

func _host_custom_lan() -> void:
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	_apply_custom()
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_begin_setup()
	if Net.host_lan(port) != OK:
		_restore_setup()
		_set_status("Port %d is busy. Try another port." % port, UiTheme.ACCENT)

func _host_steam() -> void:
	Settings.couch_devices = PackedStringArray()
	_commit_name()
	_apply_custom()
	_begin_setup()
	if Net.host_steam() != OK:
		_restore_setup()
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
	if Net.active():
		Net.leave()
	_restore_setup()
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
	_restore_setup()
	if _quick_joining:
		_host_quick()
		return
	_set_status(reason, UiTheme.ACCENT)

## Hosting or welcomed: a race host's welcome says game "race"; a shooter
## host (joined by address) takes us to the arena instead.
func _go_to_game() -> void:
	set_process(false)
	var game := str(Net.welcome_state.get("game", "race")) if Net.is_client() else "race"
	get_tree().change_scene_to_file.call_deferred(RACE if game == "race" else ("res://scenes/tilt.tscn" if game == "tilt" else ARENA))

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

# --- Drawn pieces ---------------------------------------------------------------------------

## SKIDLINE: heavy slanted letters with tyre marks under them.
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
		var draw_in := clampf(_t / 0.6, 0.0, 1.0)
		for k in range(2):
			var y := 92.0 + k * 12.0
			draw_line(Vector2(8, y), Vector2(8 + 380 * draw_in, y - 6), Color(0.1, 0.1, 0.12, 0.9), 7.0)
		draw_string(f, Vector2(10, 84), "SKIDLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, UiTheme.DASH.darkened(0.5))
		draw_string(f, Vector2(6, 80), "SKIDLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 66, Color.WHITE)
		draw_string(UiTheme.bold_font(), Vector2(10, 122), "TOP-DOWN MULTIPLAYER RACING", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiTheme.DASH)

## A track outline, scaled into the box.
class TrackPreview extends Control:
	var pts := PackedVector2Array()
	var _id := ""
	var _theme := ""
	func set_track(id: String) -> void:
		if id == _id:
			return
		_id = id
		pts = PackedVector2Array()
		var t: RaceTrack = null
		if id == TrackDefs.RANDOM:
			t = null
		elif id == TrackDefs.DAILY:
			t = TrackDefs.generate(hash(TrackDefs.daily_id()) & 0x7fffffff, TrackDefs.daily_id())
		elif id.begins_with("daily:"):
			t = TrackDefs.generate(hash(id) & 0x7fffffff, id)
		else:
			var d := TrackDefs.find(id)
			if not d.is_empty():
				t = RaceTrack.from_def(d, false)
		if t != null:
			_theme = t.theme
			for i in range(0, t.count, 3):
				pts.append(t.pts[i])
		queue_redraw()
	func _draw() -> void:
		var pal: Dictionary = RaceTrackView.PALETTES.get(_theme, RaceTrackView.PALETTES.meadow)
		draw_style_box(UiTheme.box(RaceTrackView.color(pal, "ground").darkened(0.35), Color(1, 1, 1, 0.1), 8, 1, 0), Rect2(Vector2.ZERO, size))
		if pts.is_empty():
			draw_string(UiTheme.display_font(), Vector2(0, size.y * 0.5 + 24), "?", HORIZONTAL_ALIGNMENT_CENTER, size.x, 64, UiTheme.ACCENT_2)
			return
		var b := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			b = b.expand(p)
		var inner := Rect2(Vector2(10, 10), size - Vector2(20, 20))
		var k := minf(inner.size.x / b.size.x, inner.size.y / b.size.y)
		var off := inner.get_center() - b.get_center() * k
		var line := PackedVector2Array()
		for p in pts:
			line.append(p * k + off)
		line.append(line[0])
		draw_polyline(line, RaceTrackView.color(pal, "road").lightened(0.35), maxf(3.0, 8.0 * size.x / 300.0), true)
		draw_circle(line[0], 4.0, Color.WHITE)

## Your car in its colour and body, turning slowly.
## One player slot on the couch page: empty, or the device and its keys.
class CouchSlot extends Control:
	var slot := 0
	var device := ""
	var _t := 0.0
	func _process(d: float) -> void:
		_t += d
		if device == "":
			queue_redraw()
	func _draw() -> void:
		var col: Color = Player.COLORS[[0, 1, 2, 3][slot]]
		var on := device != ""
		draw_style_box(UiTheme.box(Color(col, 0.16) if on else Color(1, 1, 1, 0.03), col if on else Color(1, 1, 1, 0.12), 10, 2 if on else 1, 0), Rect2(Vector2.ZERO, size))
		var heavy := UiTheme.display_font()
		var bold := UiTheme.bold_font()
		draw_string(heavy, Vector2(18, 46), "P%d" % (slot + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 34, col if on else Color(1, 1, 1, 0.25))
		if on:
			draw_string(bold, Vector2(84, 36), RaceLocal.device_name(device), HORIZONTAL_ALIGNMENT_LEFT, size.x - 100, 20, Color.WHITE)
			# The key help on two lines (it is long for a quarter card).
			var lines := RaceLocal.device_help(device).split("\n")
			for k in range(lines.size()):
				draw_string(bold, Vector2(84, 60 + k * 18), lines[k], HORIZONTAL_ALIGNMENT_LEFT, size.x - 96, 13, Color("#aab3c2"))
			var who := Settings.player_name if slot == 0 else "Player %d" % (slot + 1)
			draw_string(bold, Vector2(84, 100), who, HORIZONTAL_ALIGNMENT_LEFT, size.x - 100, 14, col.lightened(0.3))
		else:
			var a := 0.35 + 0.25 * sin(_t * 3.0 + slot)
			draw_string(bold, Vector2(84, 62), "Press DRIFT to join", HORIZONTAL_ALIGNMENT_LEFT, size.x - 100, 18, Color(1, 1, 1, a))

class CarPreview extends Control:
	var zoom := 2.4
	## Paint to show (-1: the one in use; the garage shows locked ones too).
	var paint := -1
	var _car: RaceCar
	func _ready() -> void:
		clip_contents = true
		_car = RaceCar.new()
		_car.setup(null, 0, Settings.player_name, maxi(0, Settings.color_pref), Settings.car_body, false)
		add_child(_car)
		refresh()
	func refresh() -> void:
		if _car != null:
			_car.set_look(Settings.color_pref if Settings.color_pref >= 0 else 0, Settings.car_body, paint if paint >= 0 else RaceRecords.paint_to_use())
	func _process(d: float) -> void:
		if _car == null:
			return
		_car.position = size * 0.5
		_car.scale = Vector2.ONE * minf(zoom, minf(size.x, size.y) / 62.0)
		_car.st.rot += d * 0.6
		_car.st.steer = sin(_car._t * 1.3) * 0.8
	func _draw() -> void:
		draw_style_box(UiTheme.box(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.07), 10, 1, 0), Rect2(Vector2.ZERO, size))

## Menu backdrop: dark asphalt, a racing line, little cars lapping it.
class Backdrop extends Control:
	var _t := 0.0
	var _path := PackedVector2Array()
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(d: float) -> void:
		_t += d
		queue_redraw()
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BG)
		# Speed stripes.
		for i in range(14):
			var x := fmod(i * 170.0 + _t * 60.0, size.x + 400.0) - 200.0
			draw_line(Vector2(x, size.y), Vector2(x + 300.0, 0), Color(1, 1, 1, 0.018), 60.0)
		# A big oval track bottom right with cars going round.
		var c := Vector2(size.x * 0.72, size.y * 0.62)
		var rx := size.x * 0.36
		var ry := size.y * 0.34
		var pts := PackedVector2Array()
		for i in range(65):
			var a := TAU * i / 64.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_polyline(pts, Color(1, 1, 1, 0.04), 90.0, true)
		draw_polyline(pts, Color(1, 1, 1, 0.05), 4.0, true)
		for k in range(5):
			var a := _t * (0.22 + k * 0.012) + k * 0.6
			var p := c + Vector2(cos(a) * (rx + (k - 2) * 12.0), sin(a) * (ry + (k - 2) * 10.0))
			var tangent := Vector2(-sin(a) * rx, cos(a) * ry).normalized()
			var col: Color = Player.COLORS[k]
			draw_set_transform(p, tangent.angle(), Vector2.ONE * 1.3)
			draw_rect(Rect2(-14, -7, 28, 14), Color(col, 0.35))
			draw_rect(Rect2(-2, -5, 8, 10), Color(0, 0, 0, 0.25))
			draw_set_transform_matrix(Transform2D.IDENTITY)
