extends Control
## The start screen, and the party view: a card for every game in
## `Games.LIST` (a live vignette, what you do, how to win, the player count)
## and the PARTY panel (scripts/net/party.gd): invite Steam friends, host or
## join on LAN, see who is in, who is ready and who wants which game.
##
## Alone, a card opens that game's own menu. In a party the host's press
## picks the game for everyone (press it again, or START, to play) and a
## member's press suggests it; the host decides. Mouse, keyboard and pad:
## arrows / stick move, Enter / A press, X ready (member) or start (host),
## Y friends, Esc / B closes or (twice) quits.

const CFG := "user://start.cfg"
const PANEL_W := 360.0
const CARD_MIN_W := 252.0
const CARD_H := 252.0
const PIC_H := 88.0
## The chip strip under a card's picture.
const STRIP_H := 20.0
const GAP := 14
const SteamTransport = preload("res://scripts/net/transport_steam.gd")

var _party: Party
var _grid: GridContainer
var _scroll: ScrollContainer
## id -> {button, preview, tag, wants}
var _cards := {}
var _buttons: Array[Button] = []
var _t := 0.0
var _refresh_in := 0.0
var _quit_armed := 0.0
var _name_edit: LineEdit
## "Who's playing?" (scripts/ui/name_prompt.gd): first launch, then N / Select.
var _name_prompt: NamePrompt
var _sound: SoundPanel
var _sub: Label

# Party panel.
var _p_head: Label
var _p_via: Label
var _p_info: Label
var _p_members: VBoxContainer
var _p_status: Label
var _solo_box: VBoxContainer
var _party_box: VBoxContainer
var _panel: PanelContainer
var _body: HBoxContainer
var _col: VBoxContainer
## HOW A PARTY WORKS: hidden when nearby games fill the panel.
var _how_box: VBoxContainer
var _fit_queued := false
var _steam_btn: Button
var _lan_btn: Button
var _join_list: VBoxContainer
var _ip_edit: LineEdit
var _start_btn: Button
var _setup_btn: Button
var _invite_btn: Button
var _friends_btn: Button
var _ready_btn: Button
var _leave_btn: Button
var _notice: Label
var _hints: Label
var _overlay: Control
var _overlay_text: Label
var _friends: PanelContainer
var _friends_list: VBoxContainer
var _friends_note: Label
var _friends_close: Button
var _friends_overlay: Button
var _friends_sig := ""
var _join_sig := ""
## The card to focus: the game whose menu or scene we just came back from,
## else the one pressed last (start.cfg); a pressed card replaces it.
var _last_id := ""
## The first start screen of a launch focuses the game played last, not
## main.tscn's (the boot scene).
static var _opened_before := false

func _ready() -> void:
	theme = UiTheme.get_theme()
	_party = Party.get_party()
	if _opened_before:
		_last_id = _came_back_from()
	_opened_before = true
	if _last_id != "":
		_remember(_last_id)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Audio.play_music("menu_loop")
	_build()
	_party.changed.connect(_sync_party)
	Lan.games_changed.connect(_sync_join)
	Net.session_ended.connect(func(_r: String) -> void: _sync_party())
	if _party.in_party():
		_party.enter_lobby()
	else:
		Lan.listen(true)
	if Settings.menu_notice != "":
		_party.notice = Settings.menu_notice
		Settings.menu_notice = ""
	_sync_party()
	_sync_join()
	_focus_last()
	var lobby := _party.take_launch_lobby()
	if lobby != 0 and not _party.in_party():
		_party.join_steam(lobby)
	elif _should_ask_name():
		_open_name(true)

func _exit_tree() -> void:
	Lan.listen(false)

# --- Building ------------------------------------------------------------------------

func _build() -> void:
	var bg := Glow.new()
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	margin.add_child(col)

	# Header: the collection's name, the count, the player's name.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var title := UiTheme.display("HARDLINE", 40, Color.WHITE)
	head.add_child(title)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", -2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tv)
	tv.add_child(UiTheme.bold("GAME NIGHT", 16, UiTheme.ACCENT_2))
	_sub = UiTheme.label("%d games  ·  play alone with bots, or bring a party" % Games.LIST.size(), 14, UiTheme.MUTED)
	tv.add_child(_sub)
	var sound := UiTheme.button("SOUND", _open_sound)
	sound.tooltip_text = "Master, music and effects volume (V / Start)"
	sound.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sound.add_theme_font_size_override("font_size", 15)
	head.add_child(sound)
	head.add_child(UiTheme.label("Name", 14, UiTheme.MUTED))
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(180, 40)
	# Click to rename: arrows / pad never land in a text box they can't type in.
	_name_edit.focus_mode = Control.FOCUS_CLICK
	_name_edit.tooltip_text = "Click to rename, or press N / Select"
	_name_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name_edit.text_submitted.connect(func(_t2: String) -> void:
		_commit_name()
		_focus_last())
	_name_edit.focus_exited.connect(_commit_name)
	head.add_child(_name_edit)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 22)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	_body = body
	_col = col
	resized.connect(_fit_panel)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	body.add_child(_scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 10)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_left", 4)
	pad.add_theme_constant_override("margin_bottom", 6)
	_scroll.add_child(pad)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", GAP)
	_grid.add_theme_constant_override("v_separation", GAP)
	pad.add_child(_grid)
	for g: Dictionary in Games.LIST:
		var b := _card(g)
		_grid.add_child(b)
		_buttons.append(b)
	_scroll.resized.connect(_fit_columns)

	body.add_child(_build_party())

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	col.add_child(foot)
	_hints = UiTheme.label("", 14, UiTheme.MUTED)
	_hints.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_hints)
	_notice = UiTheme.bold("", 14, UiTheme.ACCENT)
	foot.add_child(_notice)

	_build_overlay()
	_build_friends()
	_sound = SoundPanel.new()
	add_child(_sound)
	_sound.closed.connect(_focus_last)
	_name_prompt = NamePrompt.new()
	add_child(_name_prompt)
	_name_prompt.done.connect(_on_name_done)

func _card(g: Dictionary) -> Button:
	var c := Color(str(g.color))
	var id := str(g.id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(CARD_MIN_W, CARD_H)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("normal", UiTheme.box(c.darkened(0.78), Color(c, 0.35), 12, 2, 0))
	b.add_theme_stylebox_override("hover", UiTheme.box(c.darkened(0.7), Color(c, 0.9), 12, 2, 0))
	b.add_theme_stylebox_override("pressed", UiTheme.box(c.darkened(0.55), c, 12, 3, 0))
	b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, Color.WHITE, 12, 3, 0))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_right = -10
	v.offset_top = 10
	v.offset_bottom = -10
	v.add_theme_constant_override("separation", 5)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)

	# The picture, with a strip under it for the chips (on the picture they
	# covered whatever a game drew in that corner: Bluffline's cup, Slapline's card).
	var pic_box := VBoxContainer.new()
	pic_box.add_theme_constant_override("separation", 0)
	v.add_child(pic_box)
	var pic := GamePreview.new()
	pic.setup(g)
	pic.custom_minimum_size = Vector2(0, PIC_H)
	pic_box.add_child(pic)
	var strip := PanelContainer.new()
	strip.custom_minimum_size.y = STRIP_H
	strip.add_theme_stylebox_override("panel", UiTheme.box(Color(0, 0, 0, 0.4), Color.TRANSPARENT, 0, 0, 0))
	pic_box.add_child(strip)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 4)
	strip.add_child(chips)
	# Party: the host's pick / your suggestion, then who wants it.
	var tag := UiTheme.bold("", 11, Color.BLACK)
	tag.visible = false
	tag.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT_2, Color.TRANSPARENT, 3, 0, 1))
	chips.add_child(tag)
	var wants := UiTheme.bold("", 11, Color.WHITE)
	wants.visible = false
	wants.clip_text = true
	wants.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips.add_child(wants)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips.add_child(fill)
	# Alone: the level QUICK PLAY's bots start at (SkillLadder, adapts per game).
	var bots := UiTheme.bold("", 11, Color(1, 1, 1, 0.8))
	bots.tooltip_text = "Quick play's bot level: one step up after a win, down after two losses."
	chips.add_child(bots)
	for chip: Label in [tag, wants, bots]:
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	var name := UiTheme.display(str(g.title), 22, c)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.clip_text = true
	# A long title beside its players chip (SWERVELINE, TIMBERLINE) steps its
	# font down a little rather than lose its last letter.
	name.resized.connect(func() -> void: _fit_title(name, 22))
	row.add_child(name)
	var who := UiTheme.bold(("%s player" if str(g.players) == "1" else "%s players") % g.players, 13, UiTheme.TEXT)
	who.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.08), Color.TRANSPARENT, 4, 0, 2))
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(who)
	var blurb := UiTheme.label(str(g.blurb), 14, UiTheme.TEXT)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.max_lines_visible = 3
	blurb.custom_minimum_size.y = 40
	v.add_child(blurb)
	var win := str(g.get("win", ""))
	if win != "":
		var w := HBoxContainer.new()
		w.add_theme_constant_override("separation", 6)
		var wl := UiTheme.bold("WIN", 11, Color(c, 0.95))
		wl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		wl.custom_minimum_size.y = 18
		wl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		w.add_child(wl)
		var wt := UiTheme.label(win, 13, UiTheme.MUTED)
		wt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wt.max_lines_visible = 2
		wt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		w.add_child(wt)
		v.add_child(w)
	for n in _all(v):
		if n is Control:
			(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.pressed.connect(func() -> void: _press(id))
	b.mouse_entered.connect(func() -> void:
		pic.hot = true
		Audio.flat("ui_hover", -18.0))
	b.mouse_exited.connect(func() -> void: pic.hot = b.has_focus())
	b.focus_entered.connect(func() -> void:
		pic.hot = true
		Audio.flat("ui_hover", -18.0))
	b.focus_exited.connect(func() -> void: pic.hot = false)
	b.tooltip_text = "%s\n%s" % [g.blurb, win]
	# What pressing does, on the focused / hovered card.
	var cta := UiTheme.bold("", 12, Color.BLACK)
	cta.add_theme_stylebox_override("normal", UiTheme.box(Color.WHITE, Color.TRANSPARENT, 4, 0, 2))
	cta.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	cta.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cta.offset_right = -8
	cta.offset_top = 8
	cta.visible = false
	pic.add_child(cta)
	b.focus_entered.connect(func() -> void: _show_cta(cta, id, true))
	b.focus_exited.connect(func() -> void: _show_cta(cta, id, b.is_hovered()))
	b.mouse_entered.connect(func() -> void: _show_cta(cta, id, true))
	b.mouse_exited.connect(func() -> void: _show_cta(cta, id, b.has_focus()))
	# Over the game's own picture (some add children of their own).
	cta.z_index = 2
	_cards[id] = {"button": b, "preview": pic, "tag": tag, "wants": wants, "cta": cta, "bots": bots}
	return b

func _fit_title(l: Label, full: int) -> void:
	var f := l.get_theme_font("font")
	var fs := full
	while fs > 16 and f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > l.size.x:
		fs -= 1
	if fs != l.get_theme_font_size("font_size"):
		l.add_theme_font_size_override("font_size", fs)

func _show_cta(cta: Label, id: String, on: bool) -> void:
	cta.visible = on
	cta.text = _cta_text(id)

## What pressing this card does now.
func _cta_text(id: String) -> String:
	if not _party.in_party():
		return " ▶ PLAY "
	if _party.is_host():
		return " ▶ START " if id == _party.pick else " ✓ PICK "
	return " ♥ UNDO " if id == _party.my_pick else " ♥ SUGGEST "

func _all(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		out.append(c)
		out.append_array(_all(c))
	return out

func _fit_columns() -> void:
	var w := _scroll.size.x - 14.0
	var n := clampi(int((w + GAP) / (CARD_MIN_W + GAP)), 1, 5)
	if n != _grid.columns:
		_grid.columns = n

func _build_party() -> Control:
	var panel := PanelContainer.new()
	_panel = panel
	panel.custom_minimum_size.x = PANEL_W
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.06, 0.07, 0.1, 0.92), UiTheme.PANEL_EDGE, 14, 1, 16))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	_p_head = UiTheme.display("PARTY", 28, Color.WHITE)
	_p_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_p_head)
	_p_via = UiTheme.bold("", 12, Color.BLACK)
	_p_via.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_p_via.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.DASH, Color.TRANSPARENT, 4, 0, 2))
	h.add_child(_p_via)
	_p_info = UiTheme.label("", 14, UiTheme.MUTED)
	_p_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_p_info)

	# Not in a party: start one, or join one.
	_solo_box = VBoxContainer.new()
	_solo_box.add_theme_constant_override("separation", 8)
	_solo_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_solo_box)
	_steam_btn = _action("INVITE STEAM FRIENDS", _invite, true)
	_solo_box.add_child(_steam_btn)
	_lan_btn = _action("HOST A LAN PARTY", func() -> void: _host(false))
	_solo_box.add_child(_lan_btn)
	_solo_box.add_child(UiTheme.section("JOIN A PARTY"))
	_join_list = VBoxContainer.new()
	_join_list.add_theme_constant_override("separation", 6)
	_solo_box.add_child(_join_list)
	var ip := HBoxContainer.new()
	ip.add_theme_constant_override("separation", 8)
	_solo_box.add_child(ip)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "IP address (or IP:port)"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.text_submitted.connect(func(_t2: String) -> void: _join_ip())
	ip.add_child(_ip_edit)
	ip.add_child(_action("JOIN", _join_ip))
	# Straight on (a spacer here left an empty band): the panel ends after
	# these steps instead (see _sync).
	_how_box = VBoxContainer.new()
	_how_box.add_theme_constant_override("separation", 8)
	_solo_box.add_child(_how_box)
	_how_box.add_child(UiTheme.section("HOW A PARTY WORKS"))
	var steps := ["Start a party: Steam friends get an invite, LAN friends see it above." if Net.steam_available()
		else "Start a party: friends on your network see it above, or join by IP.",
		"The host picks a game; everyone can suggest one and say ready.",
		"START moves everyone in. Leaving brings the whole party back here."]
	for i in range(steps.size()):
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 8)
		var n := UiTheme.display(str(i + 1), 18, UiTheme.ACCENT_2)
		n.custom_minimum_size.x = 16
		n.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		r.add_child(n)
		var t := UiTheme.label(steps[i], 13, UiTheme.MUTED)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(t)
		_how_box.add_child(r)

	# In a party: the members, then what you can do.
	_party_box = VBoxContainer.new()
	_party_box.add_theme_constant_override("separation", 8)
	_party_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_party_box)
	_p_members = VBoxContainer.new()
	_p_members.add_theme_constant_override("separation", 4)
	_party_box.add_child(_p_members)
	_p_status = UiTheme.bold("", 15, UiTheme.ACCENT_2)
	_p_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_party_box.add_child(_p_status)
	_start_btn = _action("START", _start, true)
	_start_btn.custom_minimum_size.y = 52
	_start_btn.add_theme_font_size_override("font_size", 20)
	_party_box.add_child(_start_btn)
	_setup_btn = _action("CHANGE SETUP…", _setup)
	_party_box.add_child(_setup_btn)
	_ready_btn = _action("READY", func() -> void: _party.set_ready(not _party.my_ready), true)
	_ready_btn.custom_minimum_size.y = 52
	_party_box.add_child(_ready_btn)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_party_box.add_child(row)
	_invite_btn = _action("INVITE", _invite)
	_invite_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_invite_btn)
	_friends_btn = _action("FRIENDS", _toggle_friends)
	_friends_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_friends_btn)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_party_box.add_child(spacer)
	_leave_btn = _action("LEAVE PARTY", _leave)
	_party_box.add_child(_leave_btn)
	return panel

func _action(text: String, cb: Callable, accent := false) -> Button:
	var b := UiTheme.button(text, cb)
	if accent:
		b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT.darkened(0.1), UiTheme.ACCENT, 8, 1, 9))
		b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.ACCENT.lightened(0.08), UiTheme.ACCENT_2, 8, 2, 9))
		b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, UiTheme.ACCENT_2, 8, 3, 9))
		b.add_theme_color_override("font_color", Color.WHITE)
	return b

func _build_overlay() -> void:
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.02, 0.025, 0.04, 0.82)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	_overlay.z_index = 10  # over the cards' chips (z 2)
	add_child(_overlay)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	_overlay.add_child(box)
	_overlay_text = UiTheme.display("", 40, Color.WHITE)
	_overlay_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_overlay_text)
	var cancel := UiTheme.button("Cancel", _leave, 160)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(cancel)

func _build_friends() -> void:
	_friends = PanelContainer.new()
	_friends.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.98), UiTheme.ACCENT_2, 14, 2, 18))
	_friends.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_friends.custom_minimum_size = Vector2(520, 460)
	_friends.position = Vector2(-260, -230)
	_friends.visible = false
	_friends.z_index = 10
	add_child(_friends)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_friends.add_child(v)
	v.add_child(UiTheme.display("STEAM FRIENDS", 26, Color.WHITE))
	_friends_note = UiTheme.label("", 14, UiTheme.MUTED)
	_friends_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_friends_note)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	v.add_child(sc)
	_friends_list = VBoxContainer.new()
	_friends_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_friends_list.add_theme_constant_override("separation", 6)
	sc.add_child(_friends_list)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	_friends_overlay = UiTheme.button("Steam overlay…", func() -> void: _party.invite_steam(), 200)
	h.add_child(_friends_overlay)
	_friends_close = UiTheme.button("Close", _toggle_friends, 120)
	h.add_child(_friends_close)

# --- Actions -------------------------------------------------------------------------

func _press(id: String) -> void:
	_party.notice = ""
	_remember(id)
	if _party.in_party():
		if _party.is_host():
			if _party.pick == id:
				_start()
			else:
				Audio.flat("ui_click", -6.0)
				_party.select(id)
		else:
			Audio.flat("ui_click", -6.0)
			_party.suggest("" if _party.my_pick == id else id)
		return
	Audio.flat("ui_click", -6.0)
	var g := Games.by_id(id)
	set_process(false)
	get_tree().change_scene_to_file.call_deferred(str(g.menu))

func _start() -> void:
	var why := _cannot_start()
	if why != "":
		_party.notice = why
		_sync_party()
		return
	Audio.flat("ui_click", -6.0)
	_party.start(_party.pick)

## Why the host cannot start its pick now ("" when it can).
func _cannot_start() -> String:
	if _party.pick == "":
		return "Pick a game first."
	var top := Games.max_players(_party.pick)
	var n := _party.members().size()
	if n > top:
		return "%s seats %d: the party has %d." % [str(Games.by_id(_party.pick).title).capitalize(), top, n]
	return ""

func _setup() -> void:
	if _party.pick != "":
		_party.open_setup(_party.pick)

func _host(steam: bool) -> void:
	_commit_name()
	var err := _party.host(steam)
	if err != OK:
		_party.notice = "Steam is not available." if steam else "Could not open a LAN port."
	_sync_party()

func _invite() -> void:
	_commit_name()
	if Net.steam_available() and not SteamTransport.overlay_enabled() and not (_party.in_party() and not Net.is_steam()):
		# No overlay (started outside Steam, some Macs): invite from our own list.
		if not _party.in_party():
			_host(true)
		if not _friends.visible:
			_toggle_friends()
		_sync_party()
		return
	if not _party.invite_steam():
		_party.notice = "Steam is not running: friends on your network join from their PARTY panel." \
			if not Net.steam_available() else "This party is on LAN: friends join it from their PARTY panel."
	_sync_party()

func _leave() -> void:
	_party.leave()
	Lan.listen(true)
	_sync_party()
	_focus_last()

func _join_ip() -> void:
	var text := _ip_edit.text.strip_edges()
	if text == "":
		text = "127.0.0.1"
	var address := text
	var port := Settings.port
	if text.contains(":"):
		address = text.get_slice(":", 0)
		port = text.get_slice(":", 1).to_int()
		if address == "":
			address = "127.0.0.1"
	_join_lan(address, port)

func _join_lan(address: String, port: int) -> void:
	_commit_name()
	Lan.listen(false)
	if _party.join_lan(address, port) != OK:
		_party.notice = "Could not reach %s:%d" % [address, port]
	_sync_party()

func _commit_name() -> void:
	if _name_edit == null:
		return
	var n := Settings.clean_name(_name_edit.text)
	if n != "" and n != Settings.player_name:
		Settings.player_name = n
		Settings.save()
	_name_edit.text = Settings.player_name

## First launch: ask for a name while it is still the rolled PlayerNNN (once:
## a skip is remembered too). Never in automated runs unless `--name-prompt`.
static var _asked_this_launch := false

func _should_ask_name() -> bool:
	if _asked_this_launch:
		return false
	_asked_this_launch = true
	if OS.get_cmdline_user_args().has("--name-prompt"):
		return true
	if Settings.automated() or _party.in_party() or not NamePrompt.is_default(Settings.player_name):
		return false
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	return not bool(cfg.get_value("start", "name_asked", false))

func _open_name(first: bool) -> void:
	if _party.in_party():
		_party.notice = "Leave the party to change your name"
		_sync_party()
		return
	_name_prompt.open(first)

func _on_name_done(n: String, picked: bool) -> void:
	if not Settings.automated():
		var cfg := ConfigFile.new()
		cfg.load(CFG)
		cfg.set_value("start", "name_asked", true)
		cfg.save(CFG)
	if picked and n != Settings.player_name:
		Settings.player_name = n
		Settings.save()
		_party.notice = "Playing as %s" % n
	elif not picked and NamePrompt.is_default(Settings.player_name):
		_party.notice = "Playing as %s  ·  N / Select: change name" % Settings.player_name
	_name_edit.text = Settings.player_name
	_sync_party()
	_focus_last()

func _open_sound() -> void:
	_friends.visible = false
	_sound.open()

func _toggle_friends() -> void:
	_friends.visible = not _friends.visible
	if _friends.visible:
		_friends_sig = ""
		_sync_friends()
		var first := _first_button(_friends_list)
		(first if first != null else _friends_close).grab_focus()
	else:
		_focus_last()

## The card opened last comes back focused (never read or written in
## automated runs, like Settings: reproducible).
## The Games id whose menu or game scene was open before this screen.
func _came_back_from() -> String:
	var path := _party.came_from(Games.START)
	for g: Dictionary in Games.LIST:
		if path != "" and (str(g.menu) == path or str(g.get("scene", "")) == path):
			return str(g.id)
	return ""

func _remember(id: String) -> void:
	_last_id = id
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	cfg.set_value("start", "last", id)
	cfg.save(CFG)

func _focus_last() -> void:
	var cfg := ConfigFile.new()
	if not Settings.automated():
		cfg.load(CFG)
	var id := _last_id if _last_id != "" else str(cfg.get_value("start", "last", Settings.last_game))
	if _party.in_party() and _party.pick != "":
		id = _party.pick
	var b: Button = _cards.get(id, {}).get("button") if _cards.has(id) else (_buttons[0] if not _buttons.is_empty() else null)
	if b != null:
		b.grab_focus.call_deferred()
		# Once laid out, scroll it into view (the game played last may be far down).
		await get_tree().process_frame
		await get_tree().process_frame
		if is_instance_valid(b) and b.is_inside_tree():
			_scroll.ensure_control_visible(b)

# --- Refresh ------------------------------------------------------------------------

func _sync_party() -> void:
	if not is_inside_tree():
		return
	var on := _party.in_party()
	var host := _party.is_host()
	if not on and not Net.active() and not Lan.is_listening():
		Lan.listen(true)  # the party ended: look for others again
	_solo_box.visible = not on
	_party_box.visible = on
	# Alone the panel is as tall as what it holds; a party's fills the column.
	_panel.size_flags_vertical = Control.SIZE_FILL if on else Control.SIZE_SHRINK_BEGIN
	_fit_panel()
	_name_edit.editable = not on
	var steam := Net.steam_available()
	_steam_btn.visible = steam
	_lan_btn.text = "HOST A LAN PARTY" if steam else "START A PARTY (LAN)"
	if not on:
		_p_via.visible = false
		_p_info.text = "One party for the whole night: friends stay together from game to game." \
			+ ("" if steam else " Steam isn't running, so parties are LAN / direct IP for now.")
	else:
		_p_via.visible = true
		_p_via.text = " STEAM " if Net.is_steam() else " LAN "
		_p_info.text = _party_line()
	# Members.
	for c in _p_members.get_children():
		c.queue_free()
	var members := _party.members()
	var i := 0
	for m: Dictionary in members:
		_p_members.add_child(_member_row(m, i))
		i += 1
	# Status and buttons.
	var pick := _party.pick
	var pick_title := str(Games.by_id(pick).get("title", ""))
	if on and host:
		var why := _cannot_start()
		_start_btn.visible = true
		_setup_btn.visible = pick != ""
		_ready_btn.visible = false
		_start_btn.disabled = why != ""
		_start_btn.text = "START %s  ▶" % pick_title if pick != "" else "PICK A GAME"
		var ready := _party.ready_count()
		_p_status.text = (why if why != "" else "%d of %d ready. You decide when to start." % [ready, members.size()]) \
			if members.size() > 1 else "Invite friends, or start alone: bots fill the seats."
		_leave_btn.text = "END PARTY"
	elif on:
		_start_btn.visible = false
		_setup_btn.visible = false
		_ready_btn.visible = true
		_ready_btn.text = "READY  ✓   (press to undo)" if _party.my_ready else "I'M READY"
		var green := UiTheme.HP_GOOD.darkened(0.35)
		_ready_btn.add_theme_stylebox_override("normal", UiTheme.box(green, UiTheme.HP_GOOD, 8, 1, 9) if _party.my_ready \
			else UiTheme.box(UiTheme.ACCENT.darkened(0.1), UiTheme.ACCENT, 8, 1, 9))
		_ready_btn.add_theme_font_size_override("font_size", 16 if _party.my_ready else 20)
		var s := _party.state()
		var hn := _party.host_name()
		if str(s.get("setup", "")) != "":
			_p_status.text = "%s is setting up %s…" % [hn, str(Games.by_id(str(s.setup)).get("title", ""))]
		elif pick != "":
			_p_status.text = "%s picked %s. Press a card to suggest another." % [hn, pick_title]
		else:
			_p_status.text = "%s is picking a game. Press a card to suggest one." % hn
		_leave_btn.text = "LEAVE PARTY"
	_invite_btn.visible = on and Net.is_steam()
	_friends_btn.visible = on and Net.is_steam()
	# Cards: the pick, what is played, who wants what.
	var wants := {}
	for m: Dictionary in members:
		if str(m.pick) != "":
			if not wants.has(m.pick):
				wants[m.pick] = []
			wants[m.pick].append(str(m.name))
	for id: String in _cards:
		var card: Dictionary = _cards[id]
		var tag: Label = card.tag
		var w: Label = card.wants
		tag.visible = on and (id == pick or id == _party.my_pick)
		if on and id == pick:
			tag.text = " HOST PICK " if not host else " YOUR PICK "
			tag.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT_2, Color.TRANSPARENT, 4, 0, 2))
		elif on and id == _party.my_pick:
			tag.text = " YOU SUGGESTED "
			tag.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.DASH, Color.TRANSPARENT, 4, 0, 2))
		w.visible = on and wants.has(id)
		if w.visible:
			var names: Array = wants[id]
			w.text = " ♥ %s " % (", ".join(names) if names.size() <= 2 else "%d players" % names.size())
	# Footer.
	if on and host:
		_hints.text = "Enter / A: pick (again: start)   ·   X: start   ·   Y: friends   ·   V / Start: sound   ·   Esc / B twice: end party"
	elif on:
		_hints.text = "Enter / A: suggest   ·   X: ready   ·   Y: friends   ·   V / Start: sound   ·   Esc / B twice: leave party"
	else:
		_hints.text = "Arrows / stick: choose   ·   Enter / A: play   ·   Y: invite friends   ·   N / Select: name   ·   V / Start: sound   ·   Esc / B twice: quit"
	_notice.text = _party.notice
	for id: String in _cards:
		var cta: Label = _cards[id].cta
		cta.text = _cta_text(id)
		var bots: Label = _cards[id].bots
		bots.visible = not on
		bots.text = " %s " % SkillLadder.label(id)
	_sync_overlay()
	_fix_focus()

func _party_line() -> String:
	if _party.is_host():
		if Net.is_steam():
			return "Invite friends from Steam; they land right here."
		return "Friends on your network see your party in their PARTY panel%s." % _address_hint()
	return "In %s's party. The host picks; everyone moves together." % _party.host_name()

func _address_hint() -> String:
	for a in IP.get_local_addresses():
		var parts := a.split(".")
		if parts.size() == 4 and (parts[0] == "10" or (parts[0] == "192" and parts[1] == "168") \
			or (parts[0] == "172" and int(parts[1]) >= 16 and int(parts[1]) <= 31)):
			return " (or join %s:%d)" % [a, Net.lan_port]
	return " (port %d)" % Net.lan_port

func _member_row(m: Dictionary, i: int) -> Control:
	var row := PanelContainer.new()
	var c: Color = Player.COLORS[i % Player.COLORS.size()]
	row.add_theme_stylebox_override("panel", UiTheme.box(Color(c, 0.1), Color(c, 0.5) if m.me else Color.TRANSPARENT, 8, 1, 5))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	var dot := ColorRect.new()
	dot.color = c
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(dot)
	var name := UiTheme.bold(str(m.name) + ("  (you)" if m.me else ""), 16, Color.WHITE)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.clip_text = true
	h.add_child(name)
	if str(m.pick) != "" and not m.host:
		h.add_child(UiTheme.label("♥ " + str(Games.by_id(str(m.pick)).get("title", "")).capitalize(), 13, UiTheme.DASH))
	if m.host:
		h.add_child(UiTheme.bold("HOST", 12, UiTheme.ACCENT_2))
	elif m.ready:
		h.add_child(UiTheme.bold("READY", 12, UiTheme.HP_GOOD))
	else:
		h.add_child(UiTheme.label("not ready", 12, UiTheme.MUTED))
	if _party.is_host() and not m.me:
		var kick := Button.new()
		kick.text = "✕"
		kick.tooltip_text = "Remove from the party"
		kick.flat = true
		kick.add_theme_font_size_override("font_size", 13)
		kick.add_theme_color_override("font_color", UiTheme.MUTED)
		kick.add_theme_color_override("font_hover_color", UiTheme.ACCENT)
		kick.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		kick.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		kick.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		kick.custom_minimum_size = Vector2(20, 20)
		kick.focus_mode = Control.FOCUS_NONE
		var id := int(m.id)
		kick.pressed.connect(func() -> void: _party.kick(id))
		h.add_child(kick)
	return row

func _sync_overlay() -> void:
	var text := ""
	if _party.joining():
		text = "Joining…"
	elif _party.moving():
		var p := _party.playing
		text = "Starting %s…" % str(Games.by_id(p).get("title", p)) if p != "" else "Back to the party…"
	_overlay.visible = text != ""
	_overlay_text.text = text

## The panel never runs past the column (it pushed the key hints off the
## screen): with many nearby games, HOW A PARTY WORKS gives way.
func _fit_panel() -> void:
	if _fit_queued or not is_inside_tree():
		return
	_fit_queued = true
	await get_tree().process_frame  # rows queue_free()d by _sync_join are gone
	_fit_queued = false
	if _how_box == null:
		return
	_how_box.visible = true
	# The body's room: the screen less the margins and the other rows (the
	# body's own size grows with the panel, so it can't say).
	var room := size.y - 22.0 - 14.0
	for c: Control in _col.get_children():
		if c != _body and c.visible:
			room -= c.get_combined_minimum_size().y + float(_col.get_theme_constant("separation"))
	_how_box.visible = _panel.get_combined_minimum_size().y <= room + 0.5

func _sync_join() -> void:
	if _join_list == null or _party.in_party():
		return
	# Parties first; a plain game someone hosts (no party) goes under its own
	# heading and says so: joining it drops you into their game, not a party.
	var rows: Array = []
	for g: Dictionary in Lan.list():
		if not Lan.compatible(g):
			continue
		var kind := Lan.game_kind(g)
		if kind == "party":
			var picked := str(g.map).capitalize()
			rows.append({"label": "%s's party%s  ·  %d/%d" % [g.name, ("  ·  " + picked) if picked != "" else "", int(g.players), int(g.max)],
				"party": true, "lan": [str(g.address), int(g.port)]})
		else:
			rows.append({"label": "%s  ·  %s  ·  %d/%d" % [g.name, Games.join_title(kind if kind != "" else "shooter"), int(g.players), int(g.max)],
				"party": false, "lan": [str(g.address), int(g.port)]})
	for f: Dictionary in SteamTransport.hosting_friends():
		var picked := str(Games.by_id(str(f.get("pick", ""))).get("title", "")).capitalize()
		rows.append({"label": ("%s's party%s  ·  Steam  ·  %d/%d" % [f.name, ("  ·  " + picked) if picked != "" else "", int(f.members), int(f.limit)]) \
			if bool(f.get("party", false)) else "%s  ·  Steam game  ·  %d/%d" % [f.name, int(f.members), int(f.limit)],
			"party": bool(f.get("party", false)), "steam": int(f.lobby)})
	var parties := rows.filter(func(r: Dictionary) -> bool: return bool(r.party))
	var games := rows.filter(func(r: Dictionary) -> bool: return not bool(r.party))
	rows = parties.slice(0, 4) + games.slice(0, maxi(0, 5 - mini(parties.size(), 4)))
	var sig := str(rows)
	if sig == _join_sig:
		return
	_join_sig = sig
	var had_focus := _join_list.is_ancestor_of(get_viewport().gui_get_focus_owner()) if get_viewport().gui_get_focus_owner() != null else false
	for c in _join_list.get_children():
		c.queue_free()
	if parties.is_empty():
		var l := UiTheme.label("No parties nearby yet. Listening…" if Lan.is_listening() else "LAN discovery is off.", 14, UiTheme.MUTED)
		_join_list.add_child(l)
	var games_head := false
	for r: Dictionary in rows:
		if not bool(r.party) and not games_head:
			games_head = true
			_join_list.add_child(UiTheme.label("NOT A PARTY: JOIN THEIR GAME", 12, UiTheme.MUTED))
		var b := UiTheme.button(str(r.label), func() -> void:
			if r.has("steam"):
				_party.join_steam(int(r.steam))
			else:
				_join_lan(str(r.lan[0]), int(r.lan[1])))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 15)
		if bool(r.party):
			b.add_theme_color_override("font_color", UiTheme.ACCENT_2)
		_join_list.add_child(b)
	if had_focus:
		_first_button(_join_list).grab_focus.call_deferred()
	_fit_panel()

## Rebuilt only when the list changes (it is polled every second), keeping
## pad focus on the same friend's button.
func _sync_friends() -> void:
	var friends := SteamTransport.online_friends()
	var in_steam_party := _party.in_party() and Net.is_steam()
	var sig := "%s|%s|%s" % [in_steam_party, _party.in_party(), friends]
	if sig == _friends_sig:
		return
	_friends_sig = sig
	_friends_overlay.visible = SteamTransport.overlay_enabled()
	var focused := get_viewport().gui_get_focus_owner()
	var keep := str(focused.get_meta("friend")) if focused != null and focused.has_meta("friend") else ""
	for c in _friends_list.get_children():
		_friends_list.remove_child(c)
		c.queue_free()
	_friends_note.text = "Invite sends a Steam invite: they land in this party." if in_steam_party \
		else "Join a friend's party, or invite: that starts your Steam party first."
	if friends.is_empty():
		_friends_list.add_child(UiTheme.label("No friends online right now." if Net.steam_available() else "Steam is not running.", 15, UiTheme.MUTED))
		return
	for f: Dictionary in friends:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var l := UiTheme.bold(str(f.name), 16, Color.WHITE)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		row.add_child(l)
		row.add_child(UiTheme.label("in Hardline" if f.here else "online", 13, UiTheme.HP_GOOD if f.here else UiTheme.MUTED))
		var fid := int(f.id)
		if int(f.lobby) != 0 and not _party.in_party():
			var lobby := int(f.lobby)
			var join := UiTheme.button("JOIN", func() -> void:
				_toggle_friends()
				_party.join_steam(lobby), 90)
			join.set_meta("friend", "%d:join" % fid)
			row.add_child(join)
		var inv := UiTheme.button("INVITE", func() -> void: _invite_one(fid, str(f.name)), 100)
		inv.set_meta("friend", "%d:invite" % fid)
		row.add_child(inv)
		_friends_list.add_child(row)
	if keep != "" or focused == null or not focused.is_inside_tree():
		var again: Control = null
		for row in _friends_list.get_children():
			for b in row.get_children():
				if b.has_meta("friend") and str(b.get_meta("friend")) == keep:
					again = b
		if again == null:
			again = _first_button(_friends_list)
		(again if again != null else _friends_close).grab_focus()

func _invite_one(fid: int, fname: String) -> void:
	if not (_party.in_party() and Net.is_steam()):
		if _party.in_party():
			_party.notice = "This party is on LAN."
			_sync_party()
			return
		_host(true)
		if not (_party.in_party() and Net.is_steam()):
			_sync_party()
			return
	if Net.steam_lobby() == 0:
		# The lobby comes a moment later: invite then, if it is still this
		# party's lobby (not one hosted later after this one failed).
		_party.notice = "Inviting %s once the lobby is up…" % fname
		var t: Object = Net.transport
		Net.steam_lobby_ready.connect(func(_l: int) -> void:
			if Net.transport == t:
				_party.invite_friend(fid), CONNECT_ONE_SHOT)
	else:
		_party.notice = ("Invited %s." % fname) if _party.invite_friend(fid) else "Steam did not send the invite to %s." % fname
	_sync_party()

## A rebuilt member list or a hidden button must not strand pad focus.
func _fix_focus() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f == null or not f.is_visible_in_tree():
		if not _friends.visible:
			_focus_last()

func _first_button(n: Node) -> Button:
	for c in _all(n):
		if c is Button and (c as Button).is_visible_in_tree() and not (c as Button).disabled:
			return c
	return null

# --- Input and per frame ------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _name_prompt != null and _name_prompt.visible:
		return
	if _sound.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_sound.close()
		return
	if get_viewport().gui_get_focus_owner() is LineEdit and not event.is_action_pressed("ui_cancel"):
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _friends.visible:
			_toggle_friends()
		elif _quit_armed > 0.0:
			_quit_armed = 0.0
			if _party.in_party():
				_leave()
			else:
				Audio.quit_game()
		else:
			_quit_armed = 2.0
			_party.notice = ("Press again to end the party" if _party.is_host() else "Press again to leave the party") \
				if _party.in_party() else "Press again to quit"
			_sync_party()
		return
	var x: bool = (event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_X) \
		or (event is InputEventKey and event.pressed and not event.is_echo() and (event as InputEventKey).keycode == KEY_X)
	var y: bool = (event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_Y) \
		or (event is InputEventKey and event.pressed and not event.is_echo() and (event as InputEventKey).keycode == KEY_F)
	if x and _party.in_party():
		get_viewport().set_input_as_handled()
		if _party.is_host():
			_start()
		else:
			_party.set_ready(not _party.my_ready)
	elif (event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_BACK) \
			or (event is InputEventKey and event.pressed and not event.is_echo() and (event as InputEventKey).keycode == KEY_N):
		get_viewport().set_input_as_handled()
		_open_name(false)
	elif (event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START) \
			or (event is InputEventKey and event.pressed and not event.is_echo() and (event as InputEventKey).keycode == KEY_V):
		get_viewport().set_input_as_handled()
		_open_sound()
	elif y:
		get_viewport().set_input_as_handled()
		if Net.steam_available():
			_toggle_friends()
		else:
			_invite()

func _process(delta: float) -> void:
	_t += delta
	if _quit_armed > 0.0:
		_quit_armed -= delta
		if _quit_armed <= 0.0 and _party.notice.begins_with("Press again"):
			_party.notice = ""
			_sync_party()
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = 1.0
		_sync_join()
		if _friends.visible:
			_sync_friends()
	if _overlay.visible:
		_overlay_text.modulate.a = 0.65 + 0.35 * sin(_t * 5.0)
		if not (_party.joining() or _party.moving()):
			_sync_overlay()
	elif _party.joining() or _party.moving():
		_sync_overlay()
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after:
		Settings.quit_after = 0.0
		Audio.quit_game()

## The backdrop: slow glows in the games' colours over a faint grid.
class Glow extends Control:
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BG)
		var n := Games.LIST.size()
		for i in range(n):
			var c := Color(str(Games.LIST[i].color))
			var k := _t * 0.05 + i * TAU / n
			var p := Vector2(size.x * (0.5 + 0.45 * cos(k * 1.3 + i)), size.y * (0.5 + 0.45 * sin(k)))
			for r in range(6):
				draw_circle(p, 60.0 + r * 45.0, Color(c, 0.012))
		for x in range(0, int(size.x), 40):
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.018))
		for y in range(0, int(size.y), 40):
			draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.018))
