extends Control
## Title screen. One big PLAY button (join a LAN game nearby, or host a bot
## match at once), then Custom game (host setup), Join (LAN games found by
## discovery, direct IP, Steam friends' lobbies), How to play (controls and
## the modes), Profile (name, colour, hat) and Settings. Fully usable with
## mouse, keyboard and gamepad. Moves to the arena once Net reports a session.

const ARENA := "res://scenes/arena.tscn"
const RACE := "res://scenes/race.tscn"
const RACE_MENU := "res://scenes/race_menu.tscn"
const TILT := "res://scenes/tilt.tscn"
const TILT_MENU := "res://scenes/tilt_menu.tscn"
const KEEP := "res://scenes/keep.tscn"
const KEEP_MENU := "res://scenes/keep_menu.tscn"
const PITLINE := "res://scenes/pitline.tscn"
const PITLINE_MENU := "res://scenes/pitline_menu.tscn"
## The scene a host's WELCOME `game` opens when joining from here.
## How the JOIN list names another game's host.
const GAME_TITLES := {"race": "Skidline race", "tilt": "Tiltline arcade", "keep": "Keepline",
	"pitline": "Pitline maze", "marble": "Dropline marbles"}
const GAME_SCENES := {"race": RACE, "tilt": TILT, "keep": KEEP, "pitline": PITLINE, "marble": MARBLE}
const MARBLE := "res://scenes/marble.tscn"
const MARBLE_MENU := "res://scenes/marble_menu.tscn"
const SteamTransport = preload("res://scripts/net/transport_steam.gd")
const MapList = preload("res://scripts/ui/map_list.gd")
const Stepper = preload("res://scripts/ui/stepper.gd")
const Backdrop = preload("res://scripts/ui/menu_backdrop.gd")
const Preview = preload("res://scripts/ui/player_preview.gd")

const PAGES := ["home", "custom", "join", "howto", "profile", "settings"]
## Quick Play listens this long for a beacon before deciding (one comes
## every second), then joins a discovered game or hosts.
const QUICK_WAIT := 1.2
## A discovered game that does not let us in by then: host instead.
const QUICK_JOIN_TIMEOUT := 5.0
const QUICK_BOTS := 5
## Ports Quick Play tries when the default one is busy.
const PORT_TRIES := 10
const HATS := 12
const SKILLS := ["Easy", "Normal", "Hard"]
## Width of the custom game's pickers.
const STEP_W := 220.0
const TIME_LIMITS := [3, 5, 8, 10]
## Score limits offered per mode (the first pick is Settings.MODE_SCORE).
const SCORE_LIMITS := {"ffa": [10, 15, 20, 25, 30, 50], "tdm": [20, 30, 50, 75], "koth": [20, 30, 40, 60]}
const MODE_INFO := {
	"ffa": "Every player for themselves. Most frags wins.",
	"tdm": "Two teams. Team frags count.",
	"gun": "Every kill moves you to the next gun. Win with the last one.",
	"koth": "Hold the zone alone to score. It moves every 45 s.",
}
const TIPS := [
	"Dashing makes you briefly untouchable: dash through grenades and bullets.",
	"Reload early (R) between fights; dashing or switching guns cancels a reload.",
	"Crates block bullets but not sight. Barrels chain-react.",
	"Gunfire gives you away in the dark: bullets show through the fog.",
	"A gun picked up for the first time arrives loaded.",
]

var _nav := {}            # page key -> nav Button (home -> PLAY)
var _pages := {}          # page key -> page Control
var _page := "home"
var _play: Button
var _quit: Button
var _race: Button
var _tilt: Button
var _keep: Button
var _pitline: Button
## Every other game's button, left to right in the games row.
var _games: Array[Button] = []
var _marble: Button
var _status: Label
var _cancel: Button
var _footer: HBoxContainer
var _silent := false
## The last press came from the mouse (keyboard and pad move focus into
## a page they open; a mouse click leaves it where the pointer is).
var _mouse_press := false
var _save_in := 0.0
var _t := 0.0

# Busy states.
var _busy := false
var _quick_pending := false
var _quick_joining := false
var _quick_deadline := 0.0

# Custom game.
var _mode_step: Stepper
var _map_step: Stepper
var _map_ids: Array = []
var _score_step: Stepper
var _score_values: Array = []
var _pv_mode_icon: TextureRect
var _pv_mode_name: Label
var _pv_mode_goal: Label
var _pv_thumb: TextureRect
var _pv_random: Label
var _pv_map_name: Label
var _pv_map_info: Label
var _hint_head: Label
var _hint_body: Label
var _port_edit: LineEdit
var _steam_host: Button

# Join.
var _lan_rows := {}
var _lan_list: VBoxContainer
var _lan_empty: Label
var _home_rows := {}
var _home_list: VBoxContainer
var _home_empty: Control
var _home_join_note: Label
var _quick_chips: HBoxContainer
var _address_edit: LineEdit
var _friend_list: VBoxContainer
var _steam_status: Label

# Profile.
var _name_edit: LineEdit
var _previews: Array = []
var _home_name: Label

# Fonts.
var _heavy: FontVariation
var _bold: FontVariation

func _ready() -> void:
	# The racing game opens instead when asked for (--race), or when it was
	# the last one played (never in automated runs, unless --race).
	if Settings.race_launch or (Settings.last_game == "race" and not Settings.automated() and not _other_launch()):
		Settings.race_launch = false
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(RACE_MENU)
		return
	# Tiltline the same way (--tilt, or the last game played).
	if Settings.tilt_launch or (Settings.last_game == "tilt" and not Settings.automated()):
		Settings.tilt_launch = false
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(TILT_MENU)
		return
	# Keepline the same way (--keep, or the last game played).
	if Settings.keep_launch or (Settings.last_game == "keep" and not Settings.automated()):
		Settings.keep_launch = false
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(KEEP_MENU)
		return
	# Pitline (the tilt-maze duel) likewise: --pitline, or played last.
	if PitConfig.take_launch() or (Settings.last_game == "pitline" and not Settings.automated()):
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(PITLINE_MENU)
	# Dropline (marble racing) likewise: --marble, or the last one played.
	if MarbleConfig.take_launch() or (Settings.last_game == "marble" and not Settings.automated()):
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(MARBLE_MENU)
		return
	Settings.last_game = "shooter"
	_restore_setup()
	theme = _menu_theme()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("menu_loop")
	_build()
	Net.session_started.connect(_go_to_arena)
	Net.joined.connect(_go_to_arena)
	Net.session_ended.connect(_on_session_ended)
	Lan.games_changed.connect(_sync_games)
	Pad.device_changed.connect(_on_device_changed)
	if not Settings.auto_host and Settings.auto_join == "":
		Lan.listen(true)
	_sync_games()
	if Settings.menu_notice != "":
		_set_status(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	var steam := SteamTransport.api()
	if steam != null and steam.has_signal("lobby_data_update"):
		steam.connect("lobby_data_update", func(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void: _refresh_friends())
	_open_page(Settings.menu_page if Settings.menu_page in PAGES else "home", Settings.menu_page in PAGES and Settings.menu_page != "home")
	if Settings.menu_page == "" or Settings.menu_page == "home":
		_focus(_play)
	_intro()
	# Automation / invites.
	if Settings.auto_host:
		Settings.auto_host = false
		_host_auto.call_deferred()
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick_play.call_deferred()
	else:
		var lobby := SteamTransport.launch_lobby()
		if lobby != 0:
			_join_steam.call_deferred(lobby)

func _exit_tree() -> void:
	Lan.listen(false)
	if _save_in > 0.0:
		Settings.save()

# --- Look --------------------------------------------------------------------

## The shared look (UiTheme: panels, buttons, sliders, both type styles).
func _menu_theme() -> Theme:
	_bold = UiTheme.bold_font() as FontVariation
	_heavy = UiTheme.display_font() as FontVariation
	return UiTheme.get_theme()

## Nav button: big left-aligned words with an accent edge on hover/focus.
func _nav_button(text: String, key: String) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 50)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_font_override("font", _bold)
	b.add_theme_stylebox_override("normal", _nav_box(Color(1, 1, 1, 0.0), Color.TRANSPARENT))
	b.add_theme_stylebox_override("hover", _nav_box(Color(1, 1, 1, 0.06), UiTheme.ACCENT))
	b.add_theme_stylebox_override("pressed", _nav_box(Color(UiTheme.ACCENT, 0.25), UiTheme.ACCENT))
	b.add_theme_stylebox_override("hover_pressed", _nav_box(Color(UiTheme.ACCENT, 0.25), UiTheme.ACCENT))
	b.add_theme_stylebox_override("focus", _nav_box(Color(1, 1, 1, 0.07), UiTheme.ACCENT_2))
	b.add_theme_color_override("font_color", Color("#c3c9d4"))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		_open_page(key, not _mouse_press))
	b.mouse_entered.connect(_hover_sound)
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e.is_action_pressed("ui_right") and key != "home":
			_open_page(key, true)
			b.accept_event())
	_nav[key] = b
	return b

func _nav_box(bg: Color, edge: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.border_width_left = 4
	s.set_corner_radius_all(4)
	s.content_margin_left = 22
	s.content_margin_right = 14
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s

## Regular action button (sounds included).
func _button(text: String, callback: Callable, min_width := 0.0, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 46)
	if accent:
		b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT.darkened(0.1), UiTheme.ACCENT, 8, 1, 10))
		b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.ACCENT.lightened(0.08), UiTheme.ACCENT_2, 8, 2, 10))
		b.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.ACCENT.darkened(0.3), UiTheme.ACCENT_2, 8, 2, 10))
		b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, UiTheme.ACCENT_2, 8, 3, 10))
		b.add_theme_color_override("font_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		callback.call())
	b.mouse_entered.connect(_hover_sound)
	return b

func _hover_sound() -> void:
	Audio.flat("ui_hover", -18.0)

func _caption(text: String, width := 150.0) -> Label:
	var l := UiTheme.label(text, 16, UiTheme.MUTED)
	l.custom_minimum_size.x = width
	return l

func _section(text: String) -> Label:
	var l := UiTheme.label(text, 13, UiTheme.ACCENT_2)
	l.add_theme_font_override("font", _bold)
	l.add_theme_constant_override("outline_size", 0)
	return l

func _keycap(text: String) -> PanelContainer:
	return UiTheme.keycap(text, 13)

# --- Building ----------------------------------------------------------------

func _build() -> void:
	var bg := Backdrop.new()
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56 if side == "left" or side == "right" else 40)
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
	_pages["home"] = _build_home()
	_pages["custom"] = _build_custom()
	_pages["join"] = _build_join()
	_pages["howto"] = _build_howto()
	_pages["profile"] = _build_profile()
	_pages["settings"] = _build_settings()
	for key: String in PAGES:
		var p: Control = _pages[key]
		host.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.offset_bottom = -26
		p.visible = false

	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation", 8)
	_footer.alignment = BoxContainer.ALIGNMENT_END
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_footer)
	_footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_footer.offset_left = -640
	_footer.offset_right = -56
	_footer.offset_top = -44
	_footer.offset_bottom = -18
	_update_footer()
	_wire_sounds(self)

func _build_left() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 430
	col.add_theme_constant_override("separation", 6)
	var logo := Logo.new()
	logo.heavy = _heavy
	logo.bold = _bold
	col.add_child(logo)
	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	col.add_child(gap)

	_play = Button.new()
	_play.text = "PLAY"
	_play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_play.custom_minimum_size = Vector2(0, 84)
	_play.add_theme_font_override("font", _heavy)
	_play.add_theme_font_size_override("font_size", 40)
	_play.add_theme_color_override("font_color", Color.WHITE)
	_play.add_theme_color_override("font_focus_color", Color.WHITE)
	_play.add_theme_color_override("font_hover_color", Color.WHITE)
	_play.add_theme_color_override("font_pressed_color", Color.WHITE)
	_play.add_theme_stylebox_override("normal", _play_box(UiTheme.ACCENT.darkened(0.08), UiTheme.ACCENT, 0))
	_play.add_theme_stylebox_override("hover", _play_box(UiTheme.ACCENT.lightened(0.1), UiTheme.ACCENT_2, 0))
	_play.add_theme_stylebox_override("pressed", _play_box(UiTheme.ACCENT.darkened(0.3), UiTheme.ACCENT_2, 0))
	_play.add_theme_stylebox_override("focus", _play_box(Color.TRANSPARENT, UiTheme.ACCENT_2, 3))
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick_play())
	_play.mouse_entered.connect(_hover_sound)
	_play.gui_input.connect(func(e: InputEvent) -> void:
		if e.is_action_pressed("ui_right"):
			var f := _first_focus(_pages["home"])
			if f != null:
				_focus(f)
				_play.accept_event())
	_nav["home"] = _play
	var caption := UiTheme.label("QUICK MATCH", 13, Color(1, 1, 1, 0.75))
	caption.add_theme_font_override("font", _bold)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	caption.offset_left = -178
	caption.offset_right = -50
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var arrow := PlayArrow.new()
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play.add_child(arrow)
	arrow.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	arrow.offset_left = -42
	arrow.offset_right = -28
	arrow.offset_top = -10
	arrow.offset_bottom = 10
	col.add_child(_play)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 10
	col.add_child(gap2)

	col.add_child(_nav_button("CUSTOM GAME", "custom"))
	col.add_child(_nav_button("JOIN GAME", "join"))
	col.add_child(_nav_button("HOW TO PLAY", "howto"))
	col.add_child(_nav_button("PROFILE", "profile"))
	col.add_child(_nav_button("SETTINGS", "settings"))
	# The other games, side by side in one row.
	_games = [_race_button(), _tilt_button(), _keep_button(), _pitline_button(), _marble_button()]
	col.add_child(_games_row(_games))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	var indent := Control.new()
	indent.custom_minimum_size.x = 12
	status_row.add_child(indent)
	_status = UiTheme.label("", 15, UiTheme.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_row.add_child(_status)
	_cancel = _button("Cancel", _cancel_session, 96)
	_cancel.visible = false
	status_row.add_child(_cancel)
	col.add_child(status_row)
	_quit = Button.new()
	_quit.text = "QUIT"
	_quit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_quit.custom_minimum_size = Vector2(0, 44)
	_quit.add_theme_font_size_override("font_size", 17)
	_quit.add_theme_stylebox_override("normal", _nav_box(Color.TRANSPARENT, Color.TRANSPARENT))
	_quit.add_theme_stylebox_override("hover", _nav_box(Color(1, 1, 1, 0.05), UiTheme.MUTED))
	_quit.add_theme_stylebox_override("pressed", _nav_box(Color(1, 1, 1, 0.08), UiTheme.MUTED))
	_quit.add_theme_stylebox_override("focus", _nav_box(Color(1, 1, 1, 0.06), UiTheme.ACCENT_2))
	_quit.add_theme_color_override("font_color", UiTheme.MUTED)
	_quit.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Audio.quit_game())
	_quit.mouse_entered.connect(_hover_sound)
	col.add_child(_quit)
	# Vertical focus chain of the nav column.
	var chain: Array[Control] = [_play, _nav.custom, _nav.join, _nav.howto, _nav.profile, _nav.settings, _race, _quit]
	for i in range(chain.size()):
		var c := chain[i]
		c.focus_neighbor_top = c.get_path_to(chain[i - 1]) if i > 0 else NodePath("")
		c.focus_neighbor_bottom = c.get_path_to(chain[i + 1]) if i < chain.size() - 1 else NodePath("")
		c.focus_neighbor_left = c.get_path_to(c)
	# The games row: left/right along it, up to SETTINGS, down to QUIT.
	for i in range(_games.size()):
		var g := _games[i]
		g.focus_neighbor_top = g.get_path_to(_nav.settings)
		g.focus_neighbor_bottom = g.get_path_to(_quit)
		g.focus_neighbor_left = g.get_path_to(_games[maxi(i - 1, 0)])
		g.focus_neighbor_right = g.get_path_to(_games[mini(i + 1, _games.size() - 1)])
	_cancel.focus_neighbor_bottom = _cancel.get_path_to(_quit)
	return col

func _play_box(bg: Color, edge: Color, border: int) -> StyleBoxFlat:
	var s := UiTheme.box(bg, edge, 10, border, 10)
	s.content_margin_left = 26
	s.skew = Vector2(0.12, 0)
	if border == 0:
		s.shadow_color = Color(UiTheme.ACCENT, 0.25)
		s.shadow_size = 14
	return s

## Page frame: an accent-marked title, a subtitle and a body column.
func _page_frame(title: String, subtitle: String) -> Array:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.055, 0.065, 0.09, 0.93), UiTheme.PANEL_EDGE, 14, 1, 24))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = UiTheme.ACCENT
	mark.custom_minimum_size = Vector2(6, 30)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(mark)
	var t := UiTheme.label(title, 28, UiTheme.TEXT)
	t.add_theme_font_override("font", _heavy)
	head.add_child(t)
	v.add_child(head)
	if subtitle != "":
		var s := UiTheme.label(subtitle, 15, UiTheme.MUTED)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(s)
	var line := ColorRect.new()
	line.color = UiTheme.PANEL_EDGE
	line.custom_minimum_size.y = 1
	v.add_child(line)
	return [panel, v]

func _card() -> Array:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.07), 10, 1, 14))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	return [p, v]

# --- Home --------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("READY UP", "PLAY drops you into a game on your network, or starts a match against %d bots in seconds." % QUICK_BOTS)
	var v: VBoxContainer = f[1]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	var you: Array = _card()
	(you[0] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var you_row := HBoxContainer.new()
	you_row.add_theme_constant_override("separation", 16)
	var preview := _make_preview(1.9)
	preview.custom_minimum_size = Vector2(132, 132)
	you_row.add_child(preview)
	var you_v := VBoxContainer.new()
	you_v.alignment = BoxContainer.ALIGNMENT_CENTER
	you_v.add_theme_constant_override("separation", 4)
	you_v.add_child(_section("PLAYING AS"))
	_home_name = UiTheme.label(Settings.player_name, 26, UiTheme.TEXT)
	_home_name.add_theme_font_override("font", _bold)
	_home_name.clip_text = true
	_home_name.custom_minimum_size.x = 200
	you_v.add_child(_home_name)
	you_v.add_child(_button("Edit profile", func() -> void: _open_page("profile", true), 150))
	you_row.add_child(you_v)
	(you[1] as VBoxContainer).add_child(you_row)
	top.add_child(you[0])
	v.add_child(top)

	var near: Array = _card()
	(near[0] as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var nv: VBoxContainer = near[1]
	var near_head := HBoxContainer.new()
	var near_title := _section("ON YOUR NETWORK")
	near_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	near_head.add_child(near_title)
	near_head.add_child(Searching.new())
	nv.add_child(near_head)
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 8)
	nv.add_child(_home_list)
	var empty := VBoxContainer.new()
	empty.add_theme_constant_override("separation", 10)
	var none := UiTheme.label("No games found yet, so PLAY starts your own. Friends on your network see it here and can drop in any time.", 15, UiTheme.MUTED)
	none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty.add_child(none)
	_quick_chips = HBoxContainer.new()
	_quick_chips.add_theme_constant_override("separation", 8)
	empty.add_child(_quick_chips)
	_home_empty = empty
	nv.add_child(empty)
	_home_join_note = UiTheme.label("PLAY joins the fullest game that has room.", 14, Color("#7d8696"))
	nv.add_child(_home_join_note)
	_update_quick_chips()
	v.add_child(near[0])

	var tip := UiTheme.label("TIP  ·  " + str(TIPS[randi() % TIPS.size()]), 14, Color("#9aa3b3"))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	return f[0]

## What PLAY hosts when nobody is around.
func _update_quick_chips() -> void:
	for c in _quick_chips.get_children():
		c.queue_free()
	for text: String in [Settings.MODE_NAMES.get("ffa", "Deathmatch"), "Random arena",
			"%d bots · %s" % [QUICK_BOTS, SKILLS[clampi(Settings.bot_skill, 0, 2)]], "Fog of war"]:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.14), 14, 1, 5))
		var l := UiTheme.label(text, 14, UiTheme.TEXT)
		l.add_theme_font_override("font", _bold)
		chip.add_child(l)
		_quick_chips.add_child(chip)

func _make_preview(zoom: float) -> Control:
	var p := Preview.new()
	p.zoom = zoom
	p.color_index = Settings.color_pref
	p.hat = Settings.hat
	_previews.append(p)
	return p

# --- Custom game ----------------------------------------------------------------

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Your rules, your server. Bots fill the empty slots.")
	var v: VBoxContainer = f[1]
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var grid := VBoxContainer.new()
	grid.add_theme_constant_override("separation", 6)
	body.add_child(grid)
	body.add_child(_build_preview())

	var mode_names: Array = []
	for m: String in Settings.MODES:
		mode_names.append(Settings.MODE_NAMES.get(m, m))
	_mode_step = _stepper(mode_names, maxi(0, Settings.MODES.find(Settings.game_mode)))
	_mode_step.changed.connect(func(i: int) -> void:
		Settings.game_mode = Settings.MODES[i]
		Settings.apply_mode_defaults()  # the mode's own score limit
		_refresh_mode_options()
		_refresh_custom_info()
		_mark_dirty())
	grid.add_child(_setup_row("Mode", _mode_step, func() -> String:
		return "The rules of the match. The map list and the score limit follow the mode."))

	_map_step = _stepper(["Random"], 0)
	_map_step.changed.connect(func(i: int) -> void:
		Settings.map_name = _map_ids[i]
		_refresh_custom_info()
		_mark_dirty())
	grid.add_child(_setup_row("Map", _map_step, func() -> String:
		return "Only maps made for this mode are listed. Random picks a different one every match."))

	var bot_names: Array = []
	for i in range(8):
		bot_names.append("No bots" if i == 0 else "%d bot%s" % [i, "" if i == 1 else "s"])
	var bots := _stepper(bot_names, clampi(Settings.bot_count, 0, 7))
	bots.wrap = false
	bots.changed.connect(func(i: int) -> void:
		Settings.bot_count = i
		_mark_dirty())
	grid.add_child(_setup_row("Bots", bots, func() -> String:
		return "AI players fill the match. Every friend who joins takes a bot's seat."))

	var skill := _stepper(SKILLS, clampi(Settings.bot_skill, 0, 2))
	skill.wrap = false
	skill.changed.connect(func(i: int) -> void:
		Settings.bot_skill = i
		_mark_dirty())
	grid.add_child(_setup_row("Bot skill", skill, func() -> String:
		return "How fast bots react and how well they aim."))

	var times: Array = []
	for m: int in TIME_LIMITS:
		times.append("%d minutes" % m)
	var time := _stepper(times, _nearest(TIME_LIMITS, Settings.time_limit_min))
	time.changed.connect(func(i: int) -> void:
		Settings.time_limit_min = TIME_LIMITS[i]
		_refresh_custom_info()
		_mark_dirty())
	grid.add_child(_setup_row("Time limit", time, func() -> String:
		return "When the clock runs out, the most points wins."))

	_score_step = _stepper([""], 0)
	_score_step.changed.connect(func(i: int) -> void:
		if i < _score_values.size():
			Settings.frag_limit = _score_values[i]
		_refresh_custom_info()
		_mark_dirty())
	grid.add_child(_setup_row("Score limit", _score_step, _score_hint))
	_refresh_mode_options()

	var fog := _stepper(["Off", "On"], 1 if Settings.fog else 0)
	fog.changed.connect(func(i: int) -> void:
		Settings.fog = i == 1
		_refresh_custom_info()
		_mark_dirty())
	grid.add_child(_setup_row("Fog of war", fog, func() -> String:
		return "Enemies out of your line of sight stay hidden; gunfire still gives them away."))

	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.max_length = 5
	_port_edit.custom_minimum_size = Vector2(STEP_W, 42)
	_port_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_port_edit.text_submitted.connect(func(_t: String) -> void: _host_custom_lan())
	grid.add_child(_setup_row("LAN port", _port_edit, func() -> String:
		return "UDP port for LAN games. Forward it on your router for internet play."))
	_refresh_custom_info()

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	var lan := _button("HOST LAN MATCH", _host_custom_lan, 0, true)
	lan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan.custom_minimum_size.y = 52
	buttons.add_child(lan)
	_steam_host = _button("HOST STEAM LOBBY", _host_steam, 0)
	_steam_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_steam_host.custom_minimum_size.y = 52
	if not Net.steam_available():
		_steam_host.disabled = true
		_steam_host.tooltip_text = "Steam is not running"
		_steam_host.text = "STEAM NOT RUNNING"
	buttons.add_child(_steam_host)
	v.add_child(buttons)
	return f[0]

## The right-hand card of the custom game: the mode (icon, name, goal), the
## map (minimap, name, players, theme) and what the focused row does.
func _build_preview() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.08), 10, 1, 12))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	_pv_mode_icon = TextureRect.new()
	_pv_mode_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pv_mode_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pv_mode_icon.custom_minimum_size = Vector2(40, 40)
	_pv_mode_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mode_row.add_child(_pv_mode_icon)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 0)
	mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pv_mode_name = UiTheme.display("", 19, UiTheme.TEXT)
	mv.add_child(_pv_mode_name)
	_pv_mode_goal = UiTheme.label("", 12, UiTheme.MUTED)
	_pv_mode_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(_pv_mode_goal)
	mode_row.add_child(mv)
	v.add_child(mode_row)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiTheme.box(Color(0, 0, 0, 0.35), Color(1, 1, 1, 0.08), 6, 1, 3))
	_pv_thumb = TextureRect.new()
	_pv_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pv_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pv_thumb.custom_minimum_size = Vector2(0, 140)
	frame.add_child(_pv_thumb)
	_pv_random = UiTheme.display("?", 84, UiTheme.ACCENT_2, 6)
	_pv_random.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pv_random.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	frame.add_child(_pv_random)
	v.add_child(frame)
	_pv_map_name = UiTheme.display("", 17, UiTheme.TEXT)
	v.add_child(_pv_map_name)
	_pv_map_info = UiTheme.label("", 13, UiTheme.MUTED)
	_pv_map_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_pv_map_info)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.07)
	line.custom_minimum_size.y = 1
	v.add_child(line)
	_hint_head = UiTheme.section("", 12)
	v.add_child(_hint_head)
	_hint_body = UiTheme.label("", 13, UiTheme.DIM)
	_hint_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_body.custom_minimum_size.y = 36
	v.add_child(_hint_body)
	return p

func _score_hint() -> String:
	match Settings.game_mode:
		"koth": return "Hill points to win: a point a second while you hold the zone alone."
		"tdm": return "Team frags to win."
		"gun": return "Gun Game ends on a kill with the last gun."
	if Settings.frag_limit == int(Settings.MODE_SCORE["ffa"]):
		return "Frags to win (%d when %d players or fewer start the match)." % [ModeFfa.SMALL_LIMIT, ModeFfa.SMALL_LOBBY]
	return "Frags to win."

func _stepper(options: Array, current: int) -> Stepper:
	var s := Stepper.new()
	s.setup(options, current, STEP_W)
	s.custom_minimum_size.y = 42
	return s

func _setup_row(caption: String, control: Control, hint: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var c := _caption(caption, 100)
	c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(c)
	h.add_child(control)
	# Focusing or hovering a row explains it at the foot of the preview card.
	var explain := func() -> void:
		_hint_head.text = caption.to_upper()
		_hint_body.text = str(hint.call())
	control.focus_entered.connect(explain)
	control.mouse_entered.connect(explain)
	if _hint_head.text == "":
		explain.call()
	return h

func _nearest(values: Array, current: int) -> int:
	var best := 0
	for i in range(values.size()):
		if absi(int(values[i]) - current) < absi(int(values[best]) - current):
			best = i
	return best

## The mode decides which maps fit (their `; modes:` line) and the score
## limits offered.
func _refresh_mode_options() -> void:
	var mode := Settings.game_mode
	_map_ids = [MapList.RANDOM]
	var map_names: Array = ["Random"]
	for m: Dictionary in MapList.all():
		var modes: PackedStringArray = m.modes
		if modes.is_empty() or modes.has(mode):
			_map_ids.append(m.id)
			map_names.append(m.name)
	if not _map_ids.has(Settings.map_name):
		Settings.map_name = MapList.RANDOM
	_map_step.set_options(map_names, maxi(0, _map_ids.find(Settings.map_name)))
	_score_values = SCORE_LIMITS.get(mode, [])
	if _score_values.is_empty():
		_score_step.set_options(["%d guns" % ModeGun.tier_weapons().size()], 0)
		_score_step.disabled = true
		return
	_score_step.disabled = false
	var labels: Array = []
	for v: int in _score_values:
		labels.append(str(v))
	if not _score_values.has(Settings.frag_limit):
		if Settings.frag_limit_from_args:
			# A test's --frag-limit stays (shown as an extra choice).
			_score_values = _score_values.duplicate()
			_score_values.push_front(Settings.frag_limit)
			labels.push_front(str(Settings.frag_limit))
		else:
			Settings.apply_mode_defaults()
	_score_step.set_options(labels, maxi(0, _score_values.find(Settings.frag_limit)))

func _refresh_custom_info() -> void:
	var mode := Settings.game_mode
	_pv_mode_icon.texture = Fx.tex("mode_%s" % mode)
	_pv_mode_name.text = str(Settings.MODE_NAMES.get(mode, mode)).to_upper()
	var line := "%d min" % Settings.time_limit_min
	if mode != "gun":
		line = "First to %d  ·  %s" % [Settings.frag_limit, line]
	if Settings.fog:
		line += "  ·  fog of war"
	_pv_mode_goal.text = "%s\n%s" % [str(MODE_INFO.get(mode, "")), line]
	if _hint_head.text == "SCORE LIMIT":
		_hint_body.text = _score_hint()
	var random := Settings.map_name == MapList.RANDOM or not MapList.exists(Settings.map_name)
	_pv_random.visible = random
	_pv_thumb.texture = null if random else VoteScreen.thumbnail(Settings.map_name)
	if random:
		_pv_map_name.text = "RANDOM MAP"
		_pv_map_info.text = "A different arena every match, from the maps made for %s." % Settings.MODE_NAMES.get(mode, mode)
		_pv_map_info.add_theme_color_override("font_color", UiTheme.MUTED)
		return
	var m := MapList.info(Settings.map_name)
	_pv_map_name.text = str(m.name).to_upper()
	var parts: Array = ["%s players" % VoteScreen._players_text(m)]
	var theme := VoteScreen._theme_of(Settings.map_name)
	if theme != "":
		parts.append(theme.capitalize())
	var modes: PackedStringArray = m.modes
	if not modes.is_empty() and not modes.has(mode):
		var names: Array = []
		for id in modes:
			names.append(Settings.MODE_NAMES.get(id, id))
		parts.append("made for " + ", ".join(names))
		_pv_map_info.add_theme_color_override("font_color", UiTheme.ACCENT_2)
	else:
		_pv_map_info.add_theme_color_override("font_color", UiTheme.MUTED)
	_pv_map_info.text = "  ·  ".join(parts)

# --- Join ----------------------------------------------------------------------

func _build_join() -> Control:
	var f := _page_frame("JOIN GAME", "")
	var v: VBoxContainer = f[1]
	var lan_head := HBoxContainer.new()
	var lan_title := _section("LAN GAMES")
	lan_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_head.add_child(lan_title)
	lan_head.add_child(Searching.new())
	v.add_child(lan_head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 188
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.focus_mode = Control.FOCUS_NONE
	_lan_list = VBoxContainer.new()
	_lan_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_lan_list)
	_lan_empty = UiTheme.label("Looking for games on your network… Hosts show up here within a second.", 15, UiTheme.MUTED)
	_lan_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lan_list.add_child(_lan_empty)
	v.add_child(scroll)

	v.add_child(_section("DIRECT CONNECT"))
	var direct := HBoxContainer.new()
	direct.add_theme_constant_override("separation", 10)
	_address_edit = LineEdit.new()
	_address_edit.text = Settings.last_address
	_address_edit.placeholder_text = "192.168.1.20  or  host:port"
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_edit.custom_minimum_size.y = 46
	_address_edit.text_submitted.connect(func(_t: String) -> void: _join_direct())
	direct.add_child(_address_edit)
	direct.add_child(_button("JOIN", _join_direct, 110, true))
	v.add_child(direct)

	var steam_head := HBoxContainer.new()
	var steam_title := _section("STEAM FRIENDS")
	steam_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steam_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	steam_head.add_child(steam_title)
	var refresh := _button("Refresh", _refresh_friends, 100)
	refresh.custom_minimum_size.y = 34
	refresh.add_theme_font_size_override("font_size", 14)
	steam_head.add_child(refresh)
	v.add_child(steam_head)
	_steam_status = UiTheme.label("", 14, UiTheme.MUTED)
	_steam_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_steam_status)
	var fscroll := ScrollContainer.new()
	fscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	fscroll.follow_focus = true
	fscroll.focus_mode = Control.FOCUS_NONE
	_friend_list = VBoxContainer.new()
	_friend_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_friend_list.add_theme_constant_override("separation", 6)
	fscroll.add_child(_friend_list)
	v.add_child(fscroll)
	return f[0]

func _game_row(key: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.08), 10, 1, 8))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	panel.add_child(h)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(4, 40)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(dot)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	var title := UiTheme.label("", 18, UiTheme.TEXT)
	title.add_theme_font_override("font", _bold)
	title.clip_text = true
	v.add_child(title)
	var info := UiTheme.label("", 14, UiTheme.MUTED)
	info.clip_text = true
	v.add_child(info)
	h.add_child(v)
	var join := _button("JOIN", func() -> void: _join_discovered(key), 96, true)
	join.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(join)
	_wire_sounds(panel)
	return {"panel": panel, "title": title, "info": info, "button": join, "dot": dot}

func _fill_row(row: Dictionary, g: Dictionary, show_address: bool) -> void:
	(row.title as Label).text = "%s's game" % g.name
	var parts: Array = [Settings.MODE_NAMES.get(g.mode, str(g.mode).capitalize()), MapList.display_name(str(g.map)),
		"%d/%d players" % [g.players, g.max]]
	var kind := Lan.game_kind(g)
	if kind != "":
		parts = [GAME_TITLES.get(kind, kind.capitalize()), str(g.map).capitalize(), "%d/%d players" % [g.players, g.max]]
	if show_address:
		parts.append("%s:%d" % [g.address, g.port])
	var b: Button = row.button
	var dot: ColorRect = row.dot
	if not Lan.compatible(g):
		parts = ["Different game version (v%d, you have v%d)" % [g.protocol, Proto.PROTOCOL]]
		b.disabled = true
		b.text = "—"
		dot.color = UiTheme.MUTED
	elif int(g.players) >= int(g.max):
		b.disabled = true
		b.text = "FULL"
		dot.color = UiTheme.ACCENT_2
	else:
		b.disabled = false
		b.text = "JOIN"
		dot.color = Color("#5ee06a")
	(row.info as Label).text = "  ·  ".join(parts)

## Keeps both game lists (home, join) in step with discovery without
## rebuilding rows that stay, so a focused Join button keeps its focus.
func _sync_games() -> void:
	var games := Lan.list()
	_sync_list(_lan_list, _lan_rows, _lan_empty, games, 99, true)
	_sync_list(_home_list, _home_rows, _home_empty, games, 3, false)

func _sync_list(list: VBoxContainer, rows: Dictionary, empty: Control, games: Array, limit: int, show_address: bool) -> void:
	var keep := {}
	for i in range(mini(limit, games.size())):
		var g: Dictionary = games[i]
		keep["%d:%d" % [g.id, g.port]] = g
	var focus_lost := false
	var focused := get_viewport().gui_get_focus_owner()
	for key: String in rows.keys():
		if not keep.has(key):
			var panel: Control = rows[key].panel
			if focused != null and panel.is_ancestor_of(focused):
				focus_lost = true
			panel.queue_free()
			rows.erase(key)
	var order := 0
	for key: String in keep:
		if not rows.has(key):
			rows[key] = _game_row(key)
			list.add_child(rows[key].panel)
		_fill_row(rows[key], keep[key], show_address)
		list.move_child(rows[key].panel, order)
		order += 1
	empty.visible = rows.is_empty()
	if list == _home_list:
		_home_join_note.visible = not rows.is_empty()
	if focus_lost:
		_focus.call_deferred(_first_focus(_pages[_page]) if _pages[_page].visible else _play)

# --- Profile -------------------------------------------------------------------

func _build_profile() -> Control:
	var f := _page_frame("PROFILE", "How the others see you in the arena.")
	var v: VBoxContainer = f[1]
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 22)
	var stage: Array = _card()
	var preview := _make_preview(2.7)
	preview.custom_minimum_size = Vector2(180, 180)
	(stage[1] as VBoxContainer).add_child(preview)
	top.add_child(stage[0])
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	right.add_child(_section("NAME"))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size.y = 46
	_name_edit.add_theme_font_size_override("font_size", 20)
	_name_edit.text_changed.connect(func(t: String) -> void:
		Settings.player_name = Settings.clean_name(t)
		_home_name.text = Settings.player_name
		_mark_dirty())
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit_name())
	right.add_child(_name_edit)
	right.add_child(_section("COLOUR"))
	var swatches := HBoxContainer.new()
	swatches.add_theme_constant_override("separation", 5)
	var group := ButtonGroup.new()
	for i in range(-1, Player.COLORS.size()):
		swatches.add_child(_swatch(i, group))
	right.add_child(swatches)
	var note := UiTheme.label("If another player already wears your colour, you get a free one.", 13, Color("#7d8696"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(note)
	top.add_child(right)
	v.add_child(top)

	v.add_child(_section("HAT"))
	var hats := GridContainer.new()
	hats.columns = 7
	hats.add_theme_constant_override("h_separation", 8)
	hats.add_theme_constant_override("v_separation", 8)
	var hat_group := ButtonGroup.new()
	for i in range(HATS + 1):
		hats.add_child(_hat_button(i, hat_group))
	v.add_child(hats)
	return f[0]

func _swatch(index: int, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.custom_minimum_size = Vector2(36, 40)
	b.tooltip_text = "Any free colour" if index < 0 else ""
	var col: Color = Color("#232834") if index < 0 else Player.COLORS[index]
	b.add_theme_stylebox_override("normal", UiTheme.box(col, Color(0, 0, 0, 0.6), 8, 2, 0))
	b.add_theme_stylebox_override("hover", UiTheme.box(col.lightened(0.15), Color(1, 1, 1, 0.7), 8, 2, 0))
	b.add_theme_stylebox_override("pressed", UiTheme.box(col, Color.WHITE, 8, 4, 0))
	b.add_theme_stylebox_override("hover_pressed", UiTheme.box(col.lightened(0.1), Color.WHITE, 8, 4, 0))
	b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, UiTheme.ACCENT_2, 10, 3, 0))
	if index < 0:
		b.text = "ANY"
		b.add_theme_font_size_override("font_size", 11)
		b.custom_minimum_size.x = 46
	b.button_pressed = Settings.color_pref == index
	b.mouse_entered.connect(_hover_sound)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.color_pref = index
		for p: Control in _previews:
			p.set("color_index", index)
		_mark_dirty())
	return b

func _hat_button(index: int, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.custom_minimum_size = Vector2(76, 64)
	b.add_theme_stylebox_override("pressed", UiTheme.box(Color(UiTheme.ACCENT, 0.3), UiTheme.ACCENT, 8, 2, 6))
	b.add_theme_stylebox_override("hover_pressed", UiTheme.box(Color(UiTheme.ACCENT, 0.4), UiTheme.ACCENT, 8, 2, 6))
	var tex := Preview.hat_texture(index)
	if index == 0:
		b.text = "None"
		b.add_theme_font_size_override("font_size", 14)
	elif tex != null:
		b.icon = tex
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = "Hat %d" % index
	else:
		b.text = "Hat %d" % index
		b.add_theme_font_size_override("font_size", 14)
	b.button_pressed = Settings.hat == index
	b.mouse_entered.connect(_hover_sound)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.hat = index
		for p: Control in _previews:
			p.set("hat", index)
		_mark_dirty())
	return b

# --- How to play -------------------------------------------------------------------

func _build_howto() -> Control:
	var f := _page_frame("HOW TO PLAY", "Frag the others, grab better guns, stay alive.")
	var v: VBoxContainer = f[1]
	var h := HowToPlay.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	return f[0]

# --- Settings ------------------------------------------------------------------

func _build_settings() -> Control:
	var f := _page_frame("SETTINGS", "")
	var v: VBoxContainer = f[1]
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 22)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 9)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.1
	cols.add_child(left)
	left.add_child(_section("AUDIO"))
	left.add_child(_slider_row("Music", Settings.music_volume, func(x: float) -> void:
		Settings.music_volume = x
		Audio.apply_volumes()))
	left.add_child(_slider_row("Effects", Settings.sfx_volume, func(x: float) -> void:
		Settings.sfx_volume = x
		Audio.apply_volumes()))
	left.add_child(_section("VIDEO"))
	left.add_child(_slider_row("Screen shake", Settings.shake_strength if Settings.screen_shake else 0.0, func(x: float) -> void:
		Settings.shake_strength = x
		Settings.screen_shake = x > 0.001))
	var full := _stepper(["Off", "On"], 1 if Settings.fullscreen else 0)
	full.custom_minimum_size.x = 0
	full.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	full.changed.connect(func(i: int) -> void:
		Settings.fullscreen = i == 1
		Settings.apply_window_mode()
		_mark_dirty())
	left.add_child(_toggle_row("Fullscreen", full))
	left.add_child(_section("GAMEPLAY"))
	var hints := _stepper(["Off", "On"], 1 if Settings.show_hints else 0)
	hints.custom_minimum_size.x = 0
	hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hints.changed.connect(func(i: int) -> void:
		Settings.show_hints = i == 1
		_mark_dirty())
	left.add_child(_toggle_row("Hints", hints))
	var assist := _stepper(["Off", "On"], 1 if Settings.aim_assist else 0)
	assist.custom_minimum_size.x = 0
	assist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	assist.changed.connect(func(i: int) -> void:
		Settings.aim_assist = i == 1
		_mark_dirty())
	left.add_child(_toggle_row("Aim assist", assist))
	var assist_note := UiTheme.label("Gamepad only: aim slows over enemies and leans toward them.", 13, Color("#7d8696"))
	assist_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(assist_note)

	var card: Array = _card()
	(card[0] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cv: VBoxContainer = card[1]
	cv.add_theme_constant_override("separation", 6)
	cols.add_child(card[0])
	cv.add_child(HowToPlay.controls_table())
	return f[0]

func _slider_row(caption: String, value: float, on_change: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.custom_minimum_size.y = 40
	var c := _caption(caption, 112)
	c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(c)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.focus_mode = Control.FOCUS_ALL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 24
	h.add_child(s)
	var pct := UiTheme.label("%d%%" % roundi(value * 100.0), 15, UiTheme.TEXT)
	pct.custom_minimum_size.x = 46
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pct.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(pct)
	s.value_changed.connect(func(x: float) -> void:
		pct.text = "%d%%" % roundi(x * 100.0)
		on_change.call(x)
		_mark_dirty())
	return h

func _toggle_row(caption: String, control: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var c := _caption(caption, 112)
	c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(c)
	h.add_child(control)
	return h

# --- Pages, focus, sounds --------------------------------------------------------

func _open_page(key: String, focus_page := false) -> void:
	if not _pages.has(key):
		key = "home"
	var changed := key != _page or not (_pages[key] as Control).visible
	_page = key
	for k: String in _pages:
		(_pages[k] as Control).visible = k == key
	for k: String in _nav:
		var b: Button = _nav[k]
		if k != "home":
			b.add_theme_color_override("font_color", UiTheme.ACCENT_2 if k == key else Color("#c3c9d4"))
			b.add_theme_stylebox_override("normal", _nav_box(Color(1, 1, 1, 0.05) if k == key else Color.TRANSPARENT,
				UiTheme.ACCENT if k == key else Color.TRANSPARENT))
	if key == "join":
		_refresh_friends()
	elif key == "home":
		_update_quick_chips()
	if changed:
		var p: Control = _pages[key]
		p.modulate.a = 0.0
		p.create_tween().tween_property(p, "modulate:a", 1.0, 0.16)
	if focus_page:
		var f := _first_focus(_pages[key])
		if f != null:
			_focus(f)

func _first_focus(node: Node) -> Control:
	for c in node.get_children():
		if c is Control and not (c as Control).visible:
			continue
		if c is Control and (c as Control).focus_mode == Control.FOCUS_ALL and not (c is BaseButton and (c as BaseButton).disabled):
			return c
		var inner := _first_focus(c)
		if inner != null:
			return inner
	return null

## Focus without the hover blip (programmatic moves).
func _focus(c: Control) -> void:
	if c == null or not c.is_inside_tree():
		return
	_silent = true
	c.grab_focus()
	_silent = false

## Focus moves by keyboard or pad tick like mouse hovers do.
func _wire_sounds(node: Node) -> void:
	for c in node.get_children():
		if c is Control and (c as Control).focus_mode != Control.FOCUS_NONE:
			(c as Control).focus_entered.connect(_on_focus_sound)
		_wire_sounds(c)

func _on_focus_sound() -> void:
	if _silent or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	_hover_sound()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_mouse_press = true
	elif (event is InputEventKey or event is InputEventJoypadButton) and event.pressed:
		_mouse_press = false
	var down := event.is_action_pressed("ui_down", true)
	if down or event.is_action_pressed("ui_up", true):
		_keep_focus_in_page(SIDE_BOTTOM if down else SIDE_TOP)
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _busy or _quick_pending:
		_cancel_session()
		return
	var f := get_viewport().gui_get_focus_owner()
	var page: Control = _pages[_page]
	if f != null and page.is_ancestor_of(f):
		Audio.flat("ui_click", -12.0)
		_focus(_nav[_page])
	elif _page != "home":
		Audio.flat("ui_click", -12.0)
		_open_page("home")
		_focus(_play)
	elif f != _play:
		_focus(_play)

## Up/down never leaves the open page for the nav column (left and Esc do).
func _keep_focus_in_page(side: Side) -> void:
	var f := get_viewport().gui_get_focus_owner()
	var page: Control = _pages[_page]
	if f == null or not page.is_ancestor_of(f):
		return
	var next := f.find_valid_focus_neighbor(side)
	if next == null or not page.is_ancestor_of(next):
		get_viewport().set_input_as_handled()

func _on_device_changed(pad: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if pad else Input.MOUSE_MODE_VISIBLE
	if pad and get_viewport().gui_get_focus_owner() == null:
		_focus(_play)
	_update_footer()

func _update_footer() -> void:
	for c in _footer.get_children():
		c.queue_free()
	var items: Array = [["D-pad", "Navigate"], ["A", "Select"], ["B", "Back"]] if Pad.using_pad \
		else [["↑ ↓", "Navigate"], ["Enter", "Select"], ["Esc", "Back"]]
	for it: Array in items:
		_footer.add_child(_keycap(it[0]))
		var l := UiTheme.label(it[1], 13, UiTheme.MUTED)
		_footer.add_child(l)
		var gap := Control.new()
		gap.custom_minimum_size.x = 8
		_footer.add_child(gap)

func _intro() -> void:
	var items: Array[Control] = [_play, _nav.custom, _nav.join, _nav.howto, _nav.profile, _nav.settings]
	items.append_array(_games)
	items.append(_quit)
	for i in range(items.size()):
		var c := items[i]
		c.modulate.a = 0.0
		var tw := c.create_tween()
		tw.tween_interval(0.18 + i * 0.05)
		tw.tween_property(c, "modulate:a", 1.0, 0.25)

func _mark_dirty() -> void:
	_save_in = 0.6

# --- Actions ---------------------------------------------------------------------

func _commit_name() -> void:
	Settings.player_name = Settings.clean_name(_name_edit.text)
	_name_edit.text = Settings.player_name
	_home_name.text = Settings.player_name
	Settings.save()

## Setup fields a session may change (Quick Play rules, a resolved random
## map) are kept in Settings.saved_setup and come back with the menu.
func _begin_setup() -> void:
	var saved := {}
	for k: String in Settings.SETUP_KEYS:
		saved[k] = Settings.get(k)
	Settings.saved_setup = saved

func _restore_setup() -> void:
	if Settings.saved_setup.is_empty():
		return
	for k: String in Settings.saved_setup:
		Settings.set(k, Settings.saved_setup[k])
	Settings.saved_setup = {}

func _resolve_map() -> void:
	if Settings.map_name == MapList.RANDOM or not MapList.exists(Settings.map_name):
		Settings.map_name = MapList.pick_random(Settings.game_mode)

## --host: exactly the rules given on the command line.
func _host_auto() -> void:
	Settings.player_name = Settings.clean_name(Settings.player_name)
	_begin_setup()
	if Settings.map_name == MapList.RANDOM:
		_resolve_map()
	var err := Net.host_lan(Settings.port)
	if err != OK:
		_restore_setup()
		_set_status("Could not host on port %d (%s)" % [Settings.port, error_string(err)], UiTheme.ACCENT)

## PLAY: join a LAN game with room, otherwise host a bot match at once.
func _quick_play() -> void:
	if _busy or _quick_pending:
		return
	_commit_name()
	if Lan.is_listening() and Lan.listen_age() < QUICK_WAIT and Lan.best_open().is_empty():
		_quick_pending = true
		_set_busy("Looking for games on your network…")
		return
	_quick_decide()

func _quick_decide() -> void:
	_quick_pending = false
	var g := Lan.best_open()
	if not g.is_empty():
		_quick_joining = true
		_quick_deadline = Net.now() + QUICK_JOIN_TIMEOUT
		print("[menu] quick play: joining %s's game at %s:%d" % [g.name, g.address, g.port])
		_join_address(str(g.address), int(g.port), "Joining %s's game…" % g.name)
		return
	_host_quick()

func _host_quick() -> void:
	_quick_joining = false
	_begin_setup()
	Settings.game_mode = "ffa"
	Settings.apply_mode_defaults()
	Settings.bot_count = QUICK_BOTS
	Settings.fog = true
	Settings.map_name = MapList.pick_random("ffa")
	var base := Settings.port
	for i in range(PORT_TRIES):
		var port := base + i
		if port > 65535:
			break
		if not _port_free(port):
			print("[menu] port %d is busy, trying the next one" % port)
			continue
		print("[menu] quick play: hosting %s on %s, %d bots (skill %s), fog %s, port %d" % [
			Settings.game_mode, Settings.map_name, Settings.bot_count, SKILLS[clampi(Settings.bot_skill, 0, 2)],
			"on" if Settings.fog else "off", port])
		if Net.host_lan(port) == OK:
			return
	_restore_setup()
	_set_status("Could not host a match: ports %d-%d are busy." % [base, base + PORT_TRIES - 1], UiTheme.ACCENT)

## A UDP port nobody holds (ENet would log an engine error when it is taken).
func _port_free(port: int) -> bool:
	var probe := PacketPeerUDP.new()
	var ok := probe.bind(port, "*") == OK
	probe.close()
	return ok

func _host_custom_lan() -> void:
	_commit_name()
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		_focus(_port_edit)
		return
	Settings.port = port
	Settings.save()
	if not _port_free(port):
		_set_status("Port %d is busy. Another copy of the game hosting? Try another port." % port, UiTheme.ACCENT)
		_focus(_port_edit)
		return
	_begin_setup()
	_resolve_map()
	var err := Net.host_lan(port)
	if err != OK:
		_restore_setup()
		_set_status("Could not host on port %d (%s)." % [port, error_string(err)], UiTheme.ACCENT)

func _host_steam() -> void:
	_commit_name()
	_begin_setup()
	_resolve_map()
	if Net.host_steam() != OK:
		_restore_setup()
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _join_direct() -> void:
	var text := _address_edit.text.strip_edges()
	if text == "":
		_set_status("Enter the host's address, like 192.168.1.20 or 192.168.1.20:24690.", UiTheme.ACCENT)
		_focus(_address_edit)
		return
	var address := text
	var port := Settings.port
	var colon := text.rfind(":")
	if colon > 0 and text.count(":") == 1:
		address = text.substr(0, colon)
		port = text.substr(colon + 1).to_int()
		if port <= 0 or port > 65535:
			_set_status("That port is not valid.", UiTheme.ACCENT)
			return
	Settings.last_address = text
	_join_address(address, port, "Connecting to %s:%d…" % [address, port])

func _join_discovered(key: String) -> void:
	var g: Dictionary = Lan.games.get(key, {})
	if g.is_empty():
		_set_status("That game is gone.", UiTheme.ACCENT)
		return
	_join_address(str(g.address), int(g.port), "Joining %s's game…" % g.name)

func _join_address(address: String, port: int, text: String) -> void:
	_commit_name()
	Settings.save()
	var err := Net.join_lan(address, port)
	if err != OK:
		_quick_joining = false
		_set_status("Could not start joining (%s)" % error_string(err), UiTheme.ACCENT)
		return
	_set_busy(text)

func _join_steam(lobby: int) -> void:
	_commit_name()
	if Net.join_steam(lobby) != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Joining the Steam lobby…")

func _cancel_session() -> void:
	_quick_pending = false
	_quick_joining = false
	if Net.active():
		Net.leave()
	_restore_setup()
	_set_status("Cancelled", UiTheme.MUTED)

func _refresh_friends() -> void:
	if _friend_list == null:
		return
	for c in _friend_list.get_children():
		c.queue_free()
	if not Net.steam_available():
		_steam_status.text = "Steam is not running, or the GodotSteam extension is missing. LAN play still works."
		return
	_steam_status.text = "Signed in as %s. Host a lobby from Custom game, then invite friends from the pause menu (Esc) or the Steam overlay." % SteamTransport.persona_name()
	var found := SteamTransport.hosting_friends()
	if found.is_empty():
		_friend_list.add_child(UiTheme.label("No friends are hosting right now.", 14, UiTheme.MUTED))
		return
	for f: Dictionary in found:
		var row := HBoxContainer.new()
		var l := UiTheme.label("%s  ·  %d / %d" % [f.name, f.members, f.limit], 16, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(_button("JOIN", _join_steam.bind(int(f.lobby)), 96, true))
		_wire_sounds(row)
		_friend_list.add_child(row)

func _set_busy(text: String) -> void:
	_busy = true
	_set_status(text, UiTheme.ACCENT_2)
	_cancel.visible = true

func _set_status(text: String, color: Color) -> void:
	if color != UiTheme.ACCENT_2:
		_busy = false
		_cancel.visible = false
	_status.text = text
	_status.add_theme_color_override("font_color", color)

func _on_session_ended(reason: String) -> void:
	_restore_setup()
	if _quick_joining:
		# The game we found would not have us: play anyway.
		print("[menu] quick play: join failed (%s), hosting instead" % reason)
		_host_quick()
		return
	_set_status(reason, UiTheme.ACCENT)

func _go_to_arena() -> void:
	set_process(false)
	# A race host's welcome says so: joining it from here opens the race.
	var game := str(Net.welcome_state.get("game", "")) if Net.is_client() else ""
	get_tree().change_scene_to_file.call_deferred(GAME_SCENES.get(game, ARENA))

## TILTLINE ARCADE: switches to the 3D bar-and-ball game's own menu.
func _tilt_button() -> Button:
	_tilt = Button.new()
	_tilt.text = "TILTLINE  ▸"
	_tilt.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_tilt.custom_minimum_size = Vector2(0, 50)
	_tilt.add_theme_font_size_override("font_size", 20)
	_tilt.add_theme_font_override("font", _heavy)
	var c := UiTheme.ACCENT_2
	_tilt.add_theme_stylebox_override("normal", _nav_box(Color(c, 0.08), c))
	_tilt.add_theme_stylebox_override("hover", _nav_box(Color(c, 0.18), c))
	_tilt.add_theme_stylebox_override("pressed", _nav_box(Color(c, 0.3), c))
	_tilt.add_theme_stylebox_override("focus", _nav_box(Color(c, 0.14), UiTheme.DASH))
	_tilt.add_theme_color_override("font_color", c)
	_tilt.add_theme_color_override("font_focus_color", Color.WHITE)
	_tilt.add_theme_color_override("font_hover_color", Color.WHITE)
	_tilt.tooltip_text = "Switch to Tiltline, the 3D steel-ball arcade machine game"
	_tilt.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.last_game = "tilt"
		Settings.save()
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(TILT_MENU))
	_tilt.mouse_entered.connect(_hover_sound)
	return _tilt

## SKIDLINE RACING: switches to the racing game's own menu.
func _race_button() -> Button:
	_race = Button.new()
	_race.text = "SKIDLINE  ▸"
	_race.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_race.custom_minimum_size = Vector2(0, 50)
	_race.add_theme_font_size_override("font_size", 20)
	_race.add_theme_font_override("font", _heavy)
	_race.add_theme_stylebox_override("normal", _nav_box(Color(UiTheme.DASH, 0.08), UiTheme.DASH))
	_race.add_theme_stylebox_override("hover", _nav_box(Color(UiTheme.DASH, 0.18), UiTheme.DASH))
	_race.add_theme_stylebox_override("pressed", _nav_box(Color(UiTheme.DASH, 0.3), UiTheme.DASH))
	_race.add_theme_stylebox_override("focus", _nav_box(Color(UiTheme.DASH, 0.14), UiTheme.ACCENT_2))
	_race.add_theme_color_override("font_color", UiTheme.DASH)
	_race.add_theme_color_override("font_focus_color", Color.WHITE)
	_race.add_theme_color_override("font_hover_color", Color.WHITE)
	_race.tooltip_text = "Switch to Skidline, the top-down multiplayer racing game"
	_race.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.last_game = "race"
		Settings.save()
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(RACE_MENU))
	_race.mouse_entered.connect(_hover_sound)
	return _race

## Another game asked for on the command line (it opens instead of Skidline).
func _other_launch() -> bool:
	return Settings.tilt_launch or Settings.keep_launch or PitConfig.wants_launch() or MarbleConfig.wants_launch()

## The other games' buttons side by side, so the nav column still fits 720 px.
func _games_row(buttons: Array[Button]) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for b in buttons:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 16)
		row.add_child(b)
	return row

## KEEPLINE: switches to the four-keep paddle game's own menu.
func _keep_button() -> Button:
	var col := Color("#ffb347")
	_keep = Button.new()
	_keep.text = "KEEPLINE  ▸"
	_keep.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_keep.custom_minimum_size = Vector2(0, 50)
	_keep.add_theme_font_size_override("font_size", 20)
	_keep.add_theme_font_override("font", _heavy)
	_keep.add_theme_stylebox_override("normal", _nav_box(Color(col, 0.08), col))
	_keep.add_theme_stylebox_override("hover", _nav_box(Color(col, 0.18), col))
	_keep.add_theme_stylebox_override("pressed", _nav_box(Color(col, 0.3), col))
	_keep.add_theme_stylebox_override("focus", _nav_box(Color(col, 0.14), UiTheme.ACCENT_2))
	_keep.add_theme_color_override("font_color", col)
	_keep.add_theme_color_override("font_focus_color", Color.WHITE)
	_keep.add_theme_color_override("font_hover_color", Color.WHITE)
	_keep.tooltip_text = "Switch to Keepline: four keeps, one ward each, last keep standing"
	_keep.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.last_game = "keep"
		Settings.save()
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(KEEP_MENU))
	_keep.mouse_entered.connect(_hover_sound)
	return _keep
## PITLINE: switches to the tilt-maze duel's own menu.
func _pitline_button() -> Button:
	var wood := Color("#e0b97a")
	_pitline = Button.new()
	_pitline.text = "PITLINE  ▸"
	_pitline.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_pitline.custom_minimum_size = Vector2(0, 50)
	_pitline.add_theme_font_size_override("font_size", 20)
	_pitline.add_theme_font_override("font", _heavy)
	_pitline.add_theme_stylebox_override("normal", _nav_box(Color(wood, 0.08), wood))
	_pitline.add_theme_stylebox_override("hover", _nav_box(Color(wood, 0.18), wood))
	_pitline.add_theme_stylebox_override("pressed", _nav_box(Color(wood, 0.3), wood))
	_pitline.add_theme_stylebox_override("focus", _nav_box(Color(wood, 0.14), UiTheme.ACCENT_2))
	_pitline.add_theme_color_override("font_color", wood)
	_pitline.add_theme_color_override("font_focus_color", Color.WHITE)
	_pitline.add_theme_color_override("font_hover_color", Color.WHITE)
	_pitline.tooltip_text = "Switch to Pitline, the tilt-maze duel: steer a steel ball through a wooden maze with two knobs"
	_pitline.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.last_game = "pitline"
		Settings.save()
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(PITLINE_MENU))
	_pitline.mouse_entered.connect(_hover_sound)
	return _pitline
## DROPLINE: switches to the marble racing game's own menu.
func _marble_button() -> Button:
	var tint := Color("#7ad8ff")
	_marble = Button.new()
	_marble.text = "DROPLINE  ▸"
	_marble.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_marble.custom_minimum_size = Vector2(0, 50)
	_marble.add_theme_font_size_override("font_size", 20)
	_marble.add_theme_font_override("font", _heavy)
	_marble.add_theme_stylebox_override("normal", _nav_box(Color(tint, 0.08), tint))
	_marble.add_theme_stylebox_override("hover", _nav_box(Color(tint, 0.18), tint))
	_marble.add_theme_stylebox_override("pressed", _nav_box(Color(tint, 0.3), tint))
	_marble.add_theme_stylebox_override("focus", _nav_box(Color(tint, 0.14), UiTheme.ACCENT_2))
	_marble.add_theme_color_override("font_color", tint)
	_marble.add_theme_color_override("font_focus_color", Color.WHITE)
	_marble.add_theme_color_override("font_hover_color", Color.WHITE)
	_marble.tooltip_text = "Switch to Dropline, the isometric marble race for up to 8 players"
	_marble.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		Settings.last_game = "marble"
		Settings.save()
		set_process(false)
		get_tree().change_scene_to_file.call_deferred(MARBLE_MENU))
	_marble.mouse_entered.connect(_hover_sound)
	return _marble

func _process(delta: float) -> void:
	_t += delta
	var t := Time.get_ticks_msec() / 1000.0
	if Settings.quit_after > 0.0 and t >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	if _save_in > 0.0:
		_save_in -= delta
		if _save_in <= 0.0:
			Settings.save()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not Lan.best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		print("[menu] quick play: no answer from the host, hosting instead")
		Net.leave()
		_host_quick()
	if _busy:
		_status.modulate.a = 0.7 + 0.3 * sin(_t * 6.0)
	else:
		_status.modulate.a = 1.0

# --- Small drawn pieces -----------------------------------------------------------

## The HARDLINE logo: heavy slanted letters over an accent offset shadow,
## an underline that draws itself in, and the subtitle.
class Logo extends Control:
	var heavy: Font
	var bold: Font
	var _t := 0.0
	var _tex: Texture2D

	func _ready() -> void:
		custom_minimum_size = Vector2(430, 140)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_tex = Fx.tex("logo")  # tools/gen_sprites.py: block letters, the slash-and-reticle I

	func _process(delta: float) -> void:
		_t += delta
		if _t < 2.0 or fmod(_t, 7.0) < 0.9:
			queue_redraw()

	func _draw() -> void:
		var k := ease(clampf(_t / 0.5, 0.0, 1.0), 0.25)
		var a := clampf(_t / 0.3, 0.0, 1.0)
		# The sprite is 720x160 with margins; scaled to the column width.
		var w := size.x + 26.0
		var h := w * _tex.get_height() / _tex.get_width()
		var at := Vector2(lerpf(-40.0, -18.0, k), -6.0)
		# A beat every few seconds: the logo kicks like a shot.
		var beat := fmod(_t, 7.0)
		if _t > 2.0 and beat < 0.9:
			var p := sin(beat / 0.9 * PI) * exp(-beat * 4.0)
			at.x -= 6.0 * p
		draw_texture_rect(_tex, Rect2(at, Vector2(w, h)), false, Color(1, 1, 1, a))
		var bar := clampf((_t - 0.25) / 0.5, 0.0, 1.0)
		var y := h - 4.0
		draw_string(bold, Vector2(4, y + 24), "TOP-DOWN ARENA SHOOTER", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(UiTheme.MUTED, bar))
		var w1 := bold.get_string_size("TOP-DOWN ARENA SHOOTER", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(bold, Vector2(4 + w1 + 8, y + 24), "·  LAN + STEAM", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(UiTheme.ACCENT_2, bar * 0.9))

## The "▶" on the PLAY button.
class PlayArrow extends Control:
	func _draw() -> void:
		var h := size.y
		draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(size.x, h / 2.0), Vector2(0, h)]), Color(1, 1, 1, 0.9))

## Three pulsing dots: discovery is listening.
class Searching extends Control:
	var _t := 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(34, 14)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var on := Lan.is_listening()
		for i in range(3):
			var a := 0.25 + 0.75 * maxf(0.0, sin(_t * 4.0 - i * 0.7)) if on else 0.2
			draw_circle(Vector2(5 + i * 12, size.y / 2.0), 3.5, Color(Color("#5ee06a") if on else UiTheme.MUTED, a))
