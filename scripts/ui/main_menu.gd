extends Control
## Title screen: name, LAN host/join, Steam lobby host and friends' lobbies,
## match settings. Moves to the arena once Net reports a session.

const ARENA := "res://scenes/arena.tscn"
const SteamTransport = preload("res://scripts/net/transport_steam.gd")

var _name_edit: LineEdit
var _port_edit: LineEdit
var _address_edit: LineEdit
var _status: Label
var _pages := {}
var _tabs := {}
var _friend_list: VBoxContainer
var _steam_status: Label
var _bg: TextureRect
var _busy := false

func _ready() -> void:
	theme = UiTheme.get_theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Audio.music(true)
	_build()
	Net.session_started.connect(_go_to_arena)
	Net.joined.connect(_go_to_arena)
	Net.session_ended.connect(_on_session_ended)
	if Settings.menu_notice != "":
		_set_status(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	_show_page("lan")
	var steam := SteamTransport.api()
	if steam != null and steam.has_signal("lobby_data_update"):
		steam.connect("lobby_data_update", func(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void: _refresh_friends())
	# Automation / invites.
	if Settings.auto_host:
		Settings.auto_host = false
		_host_lan.call_deferred()
	elif Settings.auto_join != "":
		_address_edit.text = Settings.auto_join
		Settings.auto_join = ""
		_join_lan.call_deferred()
	else:
		var lobby := SteamTransport.launch_lobby()
		if lobby != 0:
			_join_steam.call_deferred(lobby)

func _build() -> void:
	_bg = TextureRect.new()
	_bg.texture = Fx.tex("floor")
	_bg.stretch_mode = TextureRect.STRETCH_TILE
	_bg.modulate = Color(0.55, 0.58, 0.68)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.offset_left = -256
	_bg.offset_top = -256
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.05, 0.07, 0.55)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	center.add_child(column)

	var title := UiTheme.label("HARDLINE", 84, UiTheme.ACCENT, 12)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var sub := UiTheme.label("TOP-DOWN ARENA DEATHMATCH", 18, UiTheme.MUTED, 4)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(sub)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	column.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	var name_row := HBoxContainer.new()
	name_row.add_child(_caption("Name"))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(t: String) -> void: Settings.player_name = Settings.clean_name(t))
	name_row.add_child(_name_edit)
	v.add_child(name_row)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	for key: String in ["lan", "steam", "settings"]:
		var b := UiTheme.button({"lan": "LAN / IP", "steam": "STEAM", "settings": "SETTINGS"}[key], _show_page.bind(key))
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(b)
		_tabs[key] = b
	v.add_child(tabs)

	_pages["lan"] = _build_lan()
	_pages["steam"] = _build_steam()
	_pages["settings"] = _build_settings()
	for key: String in _pages:
		v.add_child(_pages[key])

	_status = UiTheme.label("", 16, UiTheme.MUTED)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_status)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	var cancel := UiTheme.button("Cancel", _cancel)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(cancel)
	var quit := UiTheme.button("Quit", Audio.quit_game)
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(quit)
	v.add_child(bottom)

	var help := UiTheme.label("WASD move · Mouse aim · LMB fire · RMB/G grenade · Space dash · 1-4 / wheel / Q weapons · Tab scores · Esc menu",
		14, UiTheme.MUTED, 3)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(help)

func _caption(text: String) -> Label:
	var l := UiTheme.label(text, 16, UiTheme.MUTED)
	l.custom_minimum_size.x = 90
	return l

func _build_lan() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 8)
	host_row.add_child(_caption("Port"))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size.x = 110
	host_row.add_child(_port_edit)
	var host := UiTheme.button("Host match", _host_lan)
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_row.add_child(host)
	v.add_child(host_row)
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	join_row.add_child(_caption("Address"))
	_address_edit = LineEdit.new()
	_address_edit.text = Settings.last_address
	_address_edit.placeholder_text = "192.168.1.20"
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_edit.text_submitted.connect(func(_t: String) -> void: _join_lan())
	join_row.add_child(_address_edit)
	join_row.add_child(UiTheme.button("Join", _join_lan, 110))
	v.add_child(join_row)
	var hint := UiTheme.label("Hosting with nobody else is a practice round. Others join with your local IP (forward UDP %d for internet play)." % Settings.port,
		13, UiTheme.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	return v

func _build_steam() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_steam_status = UiTheme.label("", 14, UiTheme.MUTED)
	_steam_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_steam_status)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var host := UiTheme.button("Host Steam lobby", _host_steam)
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(host)
	row.add_child(UiTheme.button("Refresh", _refresh_friends, 120))
	v.add_child(row)
	v.add_child(UiTheme.label("Friends hosting", 14, UiTheme.MUTED))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 150)
	_friend_list = VBoxContainer.new()
	_friend_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_friend_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_friend_list)
	v.add_child(scroll)
	return v

func _build_settings() -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	grid.add_child(_caption("Frag limit"))
	grid.add_child(_options([10, 15, 20, 30, 50], Settings.frag_limit, "%d frags", func(x: int) -> void: Settings.frag_limit = x))
	grid.add_child(_caption("Time limit"))
	grid.add_child(_options([3, 5, 8, 10, 15], Settings.time_limit_min, "%d minutes", func(x: int) -> void: Settings.time_limit_min = x))
	grid.add_child(_caption("Music"))
	grid.add_child(_slider(Settings.music_volume, func(x: float) -> void:
		Settings.music_volume = x
		Audio.apply_volumes()))
	grid.add_child(_caption("Effects"))
	grid.add_child(_slider(Settings.sfx_volume, func(x: float) -> void:
		Settings.sfx_volume = x
		Audio.apply_volumes()))
	grid.add_child(_caption("Shake"))
	var shake := CheckButton.new()
	shake.button_pressed = Settings.screen_shake
	shake.toggled.connect(func(on: bool) -> void: Settings.screen_shake = on)
	grid.add_child(shake)
	return grid

func _options(values: Array, current: int, fmt: String, on_pick: Callable) -> OptionButton:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(values.size()):
		o.add_item(fmt % values[i], values[i])
		if values[i] == current:
			o.select(i)
	o.item_selected.connect(func(i: int) -> void: on_pick.call(o.get_item_id(i)))
	return o

func _slider(value: float, on_change: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(on_change)
	return s

func _show_page(key: String) -> void:
	for k: String in _pages:
		(_pages[k] as Control).visible = k == key
		(_tabs[k] as Button).set_pressed_no_signal(k == key)
	if key == "steam":
		_refresh_friends()

# --- Actions -----------------------------------------------------------------

func _commit_name() -> void:
	Settings.player_name = Settings.clean_name(_name_edit.text)
	_name_edit.text = Settings.player_name
	Settings.save()

func _host_lan() -> void:
	_commit_name()
	var port := _port_edit.text.to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a port between 1 and 65535", UiTheme.ACCENT)
		return
	Settings.port = port
	Settings.save()
	var err := Net.host_lan(port)
	if err != OK:
		_set_status("Could not host on port %d (%s)" % [port, error_string(err)], UiTheme.ACCENT)

func _join_lan() -> void:
	_commit_name()
	var address := _address_edit.text.strip_edges()
	if address == "":
		_set_status("Enter the host's address", UiTheme.ACCENT)
		return
	Settings.last_address = address
	Settings.port = maxi(1, _port_edit.text.to_int())
	Settings.save()
	var err := Net.join_lan(address, Settings.port)
	if err != OK:
		_set_status("Could not start joining (%s)" % error_string(err), UiTheme.ACCENT)
		return
	_busy = true
	_set_status("Connecting to %s:%d…" % [address, Settings.port], UiTheme.ACCENT_2)

func _host_steam() -> void:
	_commit_name()
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_busy = true
	_set_status("Creating a Steam lobby…", UiTheme.ACCENT_2)

func _join_steam(lobby: int) -> void:
	_commit_name()
	if Net.join_steam(lobby) != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_busy = true
	_set_status("Joining the Steam lobby…", UiTheme.ACCENT_2)

func _cancel() -> void:
	if Net.active():
		Net.leave()
		_set_status("Cancelled", UiTheme.MUTED)
	_busy = false

func _refresh_friends() -> void:
	if _friend_list == null:
		return
	for c in _friend_list.get_children():
		c.queue_free()
	if not Net.steam_available():
		_steam_status.text = "Steam is not running, or the GodotSteam extension is missing. LAN play still works."
		return
	_steam_status.text = "Signed in as %s. Host a lobby, then invite friends from the pause menu (Esc) or the Steam overlay." % SteamTransport.persona_name()
	var found := SteamTransport.hosting_friends()
	if found.is_empty():
		_friend_list.add_child(UiTheme.label("No friends are hosting right now.", 14, UiTheme.MUTED))
		return
	for f: Dictionary in found:
		var row := HBoxContainer.new()
		var l := UiTheme.label("%s  ·  %d / %d" % [f.name, f.members, f.limit], 16, UiTheme.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UiTheme.button("Join", _join_steam.bind(int(f.lobby)), 90))
		_friend_list.add_child(row)

func _set_status(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)

func _on_session_ended(reason: String) -> void:
	_busy = false
	_set_status(reason, UiTheme.ACCENT)

func _go_to_arena() -> void:
	get_tree().change_scene_to_file.call_deferred(ARENA)

func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if Settings.quit_after > 0.0 and t >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	_bg.offset_left = -256 + fmod(t * 14.0, 256.0)
	_bg.offset_top = -256 + fmod(t * 8.0, 256.0)
