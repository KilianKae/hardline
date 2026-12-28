extends CanvasLayer
## In-match HUD: health/armor (hud_vitals.gd), the weapon panel with the
## seven slots, dash and grenades (hud_weapons.gd), the match clock, kill
## feed, notices, hit markers, damage vignette, the death card, the
## scoreboard (Tab) and the pause menu (Esc, with HOW TO PLAY). Game feel: a
## dynamic crosshair (crosshair.gd), callouts, damage direction and screen
## flash (hud_fx.gd), power-up badge and pad countdowns (hud_powerups.gd),
## the sniper's charge bar. The match loop (MatchLoop drives them): the
## results screen with podium and awards, the map vote, the 3-2-1-GO
## countdown, the emote picker and the soft fog's gunfire markers. The
## gameplay widgets live under one node that fades out while the results or
## the vote are on screen.

var arena: Node

var _root: Control
## Everything that belongs to playing (hidden behind the results and vote).
var _play: Control
var _crosshair: Crosshair
var _fx: HudFx
var _vitals: HudVitals
var _weapons: HudWeapons
var _timer_label: Label
var _clock_pill: PanelContainer
var _goal_pill: PanelContainer
var _goal_label: Label
var _net_label: Label
var _feed: VBoxContainer
var _notices: VBoxContainer
var _vignette: TextureRect
var _death: PanelContainer
var _death_head: Label
var _death_name: Label
var _death_icon: TextureRect
var _death_weapon: Label
var _death_left: Label
## The death card says SO CLOSE when the killer had this much health and
## armor left, or less.
const DEATH_CLOSE := 25
var _death_bar: ProgressBar
var _death_timer_label: Label
var _death_timer := 0.0
var _death_total := 3.0
var _scoreboard: PanelContainer
var _score_rows: VBoxContainer
var _score_title: Label
var _score_sub: Label
var _score_icon: TextureRect
var _pause: PanelContainer
var _pause_dim: ColorRect
var _pause_open := false
var _gp: GamePause
var _howto: Control
var _reload_bar: ProgressBar
var _reload_hint: Label
var _charge_bar: ProgressBar
var _powerups: HudPowerups
var _vignette_alpha := 0.0
var _score_refresh := 0.0
## Match loop UI.
var results_screen: ResultsScreen
var vote_screen: VoteScreen
var countdown: CountdownOverlay
var gunfire: GunfireIndicator
var emote_picker: EmotePicker
var _mouse_shown := false
## Game mode panels, goal line, results title and scoreboard sections.
var _mode_hud: ModeHud

func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiTheme.get_theme()
	add_child(_root)
	_build_vignette()
	_play = Control.new()
	_play.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_play)
	_play.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_status()
	_build_weapon_panel()
	_build_top()
	_build_feed()
	_mode_hud = ModeHud.new()
	_mode_hud.arena = arena
	_mode_hud.hud = self
	_play.add_child(_mode_hud)
	_weapons.show_slots = _mode_hud.mode() != "gun"
	_powerups = HudPowerups.new()
	_powerups.arena = arena
	_powerups.anchor = _vitals
	_powerups.above = _mode_hud
	_play.add_child(_powerups)
	gunfire = GunfireIndicator.new()
	gunfire.arena = arena
	gunfire.blockers = panel_rects
	_play.add_child(gunfire)
	_build_death()
	_reload_bar = _bar(UiTheme.ACCENT_2, 46)
	_reload_bar.custom_minimum_size.y = 6
	_reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reload_bar.visible = false
	_play.add_child(_reload_bar)
	_reload_hint = UiTheme.bold("R  RELOAD", 13, UiTheme.ACCENT, 4)
	_reload_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reload_hint.visible = false
	_play.add_child(_reload_hint)
	_charge_bar = _bar(Color("#ff4a3a"), 46)
	_charge_bar.custom_minimum_size.y = 6
	_charge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_charge_bar.visible = false
	_play.add_child(_charge_bar)
	_fx = HudFx.new()
	_fx.arena = arena
	_root.add_child(_fx)
	_build_loop_ui()
	_build_scoreboard()
	_build_pause()
	_crosshair = Crosshair.new()
	_root.add_child(_crosshair)

## Global rects of the panels at the screen's edges (vitals, weapons, the
## clock, the mode column, power-up timers, the kill feed): the gunfire
## chevrons stop at their edges.
func panel_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for c: Control in [_vitals, _weapons, _clock_pill, _goal_pill]:
		if c != null and c.is_visible_in_tree():
			out.append(c.get_global_rect())
	if _feed.get_child_count() > 0:
		out.append(_feed.get_global_rect())
	out.append_array(_mode_hud.panel_rects())
	out.append_array(_powerups.panel_rects())
	return out

func blocks_input() -> bool:
	return _pause_open

func _build_loop_ui() -> void:
	countdown = CountdownOverlay.new()
	countdown.arena = arena
	_root.add_child(countdown)
	emote_picker = EmotePicker.new()
	emote_picker.arena = arena
	_root.add_child(emote_picker)
	results_screen = ResultsScreen.new()
	results_screen.arena = arena
	_root.add_child(results_screen)
	vote_screen = VoteScreen.new()
	vote_screen.arena = arena
	_root.add_child(vote_screen)

func _screens_open() -> bool:
	return results_screen.is_open() or vote_screen.is_open()

# --- Building ----------------------------------------------------------------

func _anchored(node: Control, preset: Control.LayoutPreset, offset: Vector2) -> Control:
	_play.add_child(node)
	node.set_anchors_and_offsets_preset(preset)
	node.position += offset
	return node

func _bar(fill: Color, width: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(width, 16)
	b.show_percentage = false
	b.max_value = 100
	b.add_theme_stylebox_override("background", UiTheme.box(Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.12), 4, 1, 0))
	b.add_theme_stylebox_override("fill", UiTheme.box(fill, Color.TRANSPARENT, 4, 0, 0))
	return b

func _build_vignette() -> void:
	var g := Gradient.new()
	g.set_color(0, Color(0.8, 0, 0, 0))
	g.set_offset(0, 0.45)
	g.set_color(1, Color(0.8, 0, 0, 0.85))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 1.0)
	tex.width = 256
	tex.height = 256
	_vignette = TextureRect.new()
	_vignette.texture = tex
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.modulate.a = 0.0
	_root.add_child(_vignette)
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _build_status() -> void:
	_vitals = HudVitals.new()
	_vitals.max_hp = Player.MAX_HP
	_vitals.max_armor = Player.MAX_ARMOR
	_play.add_child(_vitals)
	_vitals.anchor_top = 1.0
	_vitals.anchor_bottom = 1.0
	_vitals.position = Vector2(18, _play.size.y - HudVitals.SIZE.y - 18)
	_vitals.size = HudVitals.SIZE

func _build_weapon_panel() -> void:
	_weapons = HudWeapons.new()
	_play.add_child(_weapons)

## Bottom panels follow the screen size (any aspect, any window size).
func _place_panels() -> void:
	var view := _play.size
	_vitals.position = Vector2(18, view.y - _vitals.size.y - 18)
	_weapons.position = Vector2(view.x - _weapons.size.x - 18, view.y - _weapons.size.y - 18)

func _build_top() -> void:
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_BEGIN
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	_clock_pill = PanelContainer.new()
	_clock_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 12, 1, 2)
	pill.content_margin_left = 16
	pill.content_margin_right = 16
	pill.content_margin_top = 0
	pill.content_margin_bottom = 2
	_clock_pill.add_theme_stylebox_override("panel", pill)
	_clock_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_timer_label = UiTheme.display("5:00", 32, UiTheme.TEXT, 5)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.custom_minimum_size.x = 84
	_clock_pill.add_child(_timer_label)
	v.add_child(_clock_pill)
	_goal_pill = PanelContainer.new()
	_goal_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gpill := UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 8, 1, 2)
	gpill.content_margin_left = 12
	gpill.content_margin_right = 12
	gpill.content_margin_top = 2
	gpill.content_margin_bottom = 2
	_goal_pill.add_theme_stylebox_override("panel", gpill)
	_goal_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_goal_label = UiTheme.label("", 14, Color("#d4dbe8"), 3)
	_goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goal_pill.add_child(_goal_label)
	v.add_child(_goal_pill)
	_notices = VBoxContainer.new()
	_notices.alignment = BoxContainer.ALIGNMENT_BEGIN
	_notices.add_theme_constant_override("separation", 0)
	v.add_child(_notices)
	_anchored(v, Control.PRESET_CENTER_TOP, Vector2(0, 10))
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_net_label = UiTheme.label("", 12, Color(UiTheme.MUTED, 0.85), 3)
	_anchored(_net_label, Control.PRESET_TOP_LEFT, Vector2(18, 8))

func _build_feed() -> void:
	_feed = VBoxContainer.new()
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed.add_theme_constant_override("separation", 4)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchored(_feed, Control.PRESET_TOP_RIGHT, Vector2(-16, 12))
	_feed.grow_horizontal = Control.GROW_DIRECTION_BEGIN

## The death card: who fragged you and with what, and the respawn bar.
func _build_death() -> void:
	_death = PanelContainer.new()
	_death.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := UiTheme.box(Color(0.04, 0.045, 0.065, 0.86), Color(UiTheme.ACCENT, 0.55), 12, 1, 14)
	s.border_width_top = 3
	s.content_margin_left = 30
	s.content_margin_right = 30
	_death.add_theme_stylebox_override("panel", s)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_death.add_child(v)
	_death_head = UiTheme.bold("FRAGGED BY", 13, UiTheme.MUTED)
	_death_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_death_head)
	_death_name = UiTheme.display("", 34, UiTheme.TEXT, 6)
	_death_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_death_name)
	var weapon_row := HBoxContainer.new()
	weapon_row.alignment = BoxContainer.ALIGNMENT_CENTER
	weapon_row.add_theme_constant_override("separation", 8)
	_death_icon = TextureRect.new()
	_death_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_death_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_death_icon.custom_minimum_size = Vector2(56, 22)
	_death_icon.material = UiTheme.icon_material()
	weapon_row.add_child(_death_icon)
	_death_weapon = UiTheme.bold("", 14, UiTheme.ACCENT_2)
	weapon_row.add_child(_death_weapon)
	v.add_child(weapon_row)
	# How close it was: the killer's health and armor at the kill.
	_death_left = UiTheme.bold("", 13, UiTheme.MUTED)
	_death_left.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_death_left)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	v.add_child(gap)
	_death_bar = _bar(Color.WHITE, 240)
	_death_bar.custom_minimum_size.y = 6
	_death_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_death_bar)
	_death_timer_label = UiTheme.label("", 13, UiTheme.MUTED)
	_death_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_death_timer_label)
	_play.add_child(_death)
	_death.visible = false

func _build_scoreboard() -> void:
	_scoreboard = PanelContainer.new()
	_scoreboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scoreboard.custom_minimum_size = Vector2(600, 0)
	var s := UiTheme.box(Color(0.045, 0.05, 0.07, 0.94), UiTheme.PANEL_EDGE, 14, 1, 20)
	s.border_width_top = 3
	s.border_color = UiTheme.PANEL_EDGE
	_scoreboard.add_theme_stylebox_override("panel", s)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_scoreboard.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_score_icon = TextureRect.new()
	_score_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_score_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_score_icon.custom_minimum_size = Vector2(34, 34)
	_score_icon.texture = Fx.tex("mode_%s" % _mode_hud.mode())
	head.add_child(_score_icon)
	_score_title = UiTheme.display("", 26, UiTheme.TEXT)
	_score_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_score_title)
	_score_sub = UiTheme.bold("", 15, UiTheme.MUTED)
	_score_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_score_sub)
	v.add_child(head)
	var line := ColorRect.new()
	line.color = UiTheme.PANEL_EDGE
	line.custom_minimum_size.y = 1
	v.add_child(line)
	_score_rows = VBoxContainer.new()
	_score_rows.add_theme_constant_override("separation", 2)
	v.add_child(_score_rows)
	_root.add_child(_scoreboard)
	_scoreboard.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_scoreboard.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_scoreboard.grow_vertical = Control.GROW_DIRECTION_BOTH
	_scoreboard.visible = false

func _build_pause() -> void:
	_pause_dim = ColorRect.new()
	_pause_dim.color = Color(0.01, 0.012, 0.02, 0.6)
	_pause_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pause_dim)
	_pause_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_dim.visible = false
	_pause = PanelContainer.new()
	_pause.custom_minimum_size = Vector2(400, 0)
	var s := UiTheme.box(Color(0.05, 0.058, 0.08, 0.96), UiTheme.PANEL_EDGE, 14, 1, 22)
	s.border_width_top = 3
	s.border_color = UiTheme.ACCENT
	_pause.add_theme_stylebox_override("panel", s)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause.add_child(v)
	var title := UiTheme.display("PAUSED", 32, UiTheme.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := UiTheme.label("The match keeps running", 14, UiTheme.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var resume := _pause_button("RESUME", toggle_pause, true)
	v.add_child(resume)
	v.add_child(_pause_button("HOW TO PLAY", _open_howto))
	if Net.is_steam() and Net.is_host():
		v.add_child(_pause_button("INVITE STEAM FRIENDS", Net.invite_friends))
	var gap := Control.new()
	gap.custom_minimum_size.y = 2
	v.add_child(gap)
	v.add_child(UiTheme.section("SOUND & SHAKE"))
	v.add_child(_slider("Music", Settings.music_volume, func(x: float) -> void:
		Settings.music_volume = x
		Audio.apply_volumes()))
	v.add_child(_slider("Effects", Settings.sfx_volume, func(x: float) -> void:
		Settings.sfx_volume = x
		Audio.apply_volumes()))
	v.add_child(_slider("Screen shake", Settings.shake_strength if Settings.screen_shake else 0.0, func(x: float) -> void:
		Settings.shake_strength = x
		Settings.screen_shake = x > 0.001))
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 2
	v.add_child(gap2)
	v.add_child(_pause_button(Party.leave_label("LEAVE MATCH"), func() -> void:
		Settings.save()
		arena.call("leave_match")))
	_root.add_child(_pause)
	_pause.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause.visible = false
	_build_howto()
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": sub,
		"online_note": "The match keeps running",
		"countdown": true,
		"extra_ui": [_pause_dim, _howto],
		"party_parent": v,
		"party_width": 356,
	})

func _pause_button(text: String, callback: Callable, accent := false) -> Button:
	var b := UiTheme.button(text, callback)
	b.custom_minimum_size.y = 44
	if accent:
		b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT.darkened(0.1), UiTheme.ACCENT, 8, 1, 9))
		b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.ACCENT.lightened(0.08), UiTheme.ACCENT_2, 8, 2, 9))
		b.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.ACCENT.darkened(0.3), UiTheme.ACCENT_2, 8, 2, 9))
		b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, UiTheme.ACCENT_2, 8, 3, 9))
	return b

## The HOW TO PLAY overlay of the pause menu.
func _build_howto() -> void:
	# A CenterContainer keeps the card centred while its wrapped text settles.
	_howto = CenterContainer.new()
	_howto.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(900, 0)
	var s := UiTheme.box(Color(0.05, 0.058, 0.08, 0.97), UiTheme.PANEL_EDGE, 14, 1, 24)
	s.border_width_top = 3
	s.border_color = UiTheme.ACCENT
	card.add_theme_stylebox_override("panel", s)
	_howto.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	card.add_child(v)
	var head := HBoxContainer.new()
	var title := UiTheme.display("HOW TO PLAY", 30, UiTheme.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_pause_button("BACK", _close_howto))
	v.add_child(head)
	v.add_child(HowToPlay.new())
	_root.add_child(_howto)
	_howto.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_howto.visible = false

func _open_howto() -> void:
	_pause.visible = false
	_howto.visible = true
	var back := _howto.find_children("", "Button", true, false)
	if not back.is_empty():
		(back[0] as Button).grab_focus()

func _close_howto() -> void:
	_howto.visible = false
	_pause.visible = _pause_open
	if _pause_open:
		_focus_first(_pause)

func _focus_first(node: Node) -> void:
	var buttons := node.find_children("", "Button", true, false)
	if not buttons.is_empty():
		(buttons[0] as Button).grab_focus()

func _slider(text: String, value: float, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var l := UiTheme.label(text, 15, UiTheme.MUTED)
	l.custom_minimum_size.x = 110
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.focus_mode = Control.FOCUS_ALL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 24
	row.add_child(s)
	var pct := UiTheme.bold("%d%%" % roundi(value * 100.0), 14, UiTheme.TEXT)
	pct.custom_minimum_size.x = 46
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct)
	s.value_changed.connect(func(x: float) -> void:
		pct.text = "%d%%" % roundi(x * 100.0)
		on_change.call(x))
	s.drag_ended.connect(func(_changed: bool) -> void: Settings.save())
	return row

# --- Events from the arena ----------------------------------------------------

func toggle_pause() -> void:
	_pause_open = not _pause_open
	_pause.visible = _pause_open
	_pause_dim.visible = _pause_open
	_howto.visible = false
	_update_mouse()
	if _pause_open:
		if Pad.using_pad:
			_focus_first(_pause)
	else:
		var f := _root.get_viewport().gui_get_focus_owner()
		if f != null:
			f.release_focus()
		Settings.save()
	if _gp != null:
		_gp.sync(_pause_open)

## 120 ms hitmarker on the crosshair; a bigger red X on kills.
func hitmarker(kill: bool) -> void:
	_crosshair.hit(kill)

## Red edge pulse (~0.2 s) when the local player is hit.
func damage_flash(amount: int) -> void:
	_vignette_alpha = minf(0.85, maxf(_vignette_alpha, 0.38 + amount / 90.0))

func notice(text: String, color: Color) -> void:
	var l := UiTheme.bold(text, 16, color, 5)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notices.add_child(l)
	if _notices.get_child_count() > 4:
		_notices.get_child(0).queue_free()
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 1.0, 0.12)
	tw.tween_interval(2.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)

## A kill feed row: killer, the weapon's icon, victim. Rows with you in
## them are framed (gold when you scored, red when you fell).
func killfeed(killer: Player, victim: Player, weapon: int) -> void:
	var me: Player = arena.get("local_player")
	var panel := PanelContainer.new()
	var edge := Color.TRANSPARENT
	if me != null and killer == me and victim != me:
		edge = Color(UiTheme.ACCENT_2, 0.75)
	elif me != null and victim == me:
		edge = Color(UiTheme.ACCENT, 0.75)
	var s := UiTheme.box(Color(0.04, 0.05, 0.07, 0.72), edge, 6, 1 if edge.a > 0.0 else 0, 4)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", s)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var suicide := killer == victim or killer == null
	if not suicide:
		row.add_child(UiTheme.bold(killer.shown_name(), 14, killer.color.lerp(Color.WHITE, 0.25), 3))
	var icon := TextureRect.new()
	icon.texture = UiTheme.weapon_icon(weapon)
	if Weapons.valid_id(weapon):
		icon.material = UiTheme.icon_material()
		icon.modulate = Color(0.92, 0.94, 0.98)
	if icon.texture == null:
		icon.texture = Fx.tex("skull")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var w := 44.0 if Weapons.valid_id(weapon) else 20.0
	icon.custom_minimum_size = Vector2(w, 18)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var skull := TextureRect.new()
	skull.texture = Fx.tex("skull")
	skull.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	skull.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	skull.custom_minimum_size = Vector2(16, 16)
	skull.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	skull.modulate = Color(1, 1, 1, 0.75)
	row.add_child(skull)
	if victim != null:
		row.add_child(UiTheme.bold(victim.shown_name(), 14, victim.color.lerp(Color.WHITE, 0.25), 3))
	_feed.add_child(panel)
	if _feed.get_child_count() > 5:
		_feed.get_child(0).queue_free()
	panel.modulate.a = 0.0
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.12)
	tw.tween_interval(6.0)
	tw.tween_property(panel, "modulate:a", 0.0, 0.8)
	tw.tween_callback(panel.queue_free)

func show_death(killer: Player, weapon: int) -> void:
	_death.visible = true
	_death_total = GameMode.respawn_delay_for(str(arena.get("mode")))
	_death_timer = _death_total
	var tex := UiTheme.weapon_icon(weapon)
	_death_icon.texture = tex
	_death_icon.visible = tex != null
	_death_icon.custom_minimum_size.x = 56.0 if Weapons.valid_id(weapon) else 22.0
	_death_icon.material = UiTheme.icon_material() if Weapons.valid_id(weapon) else null
	_death_weapon.text = Weapons.source_name(weapon)
	if killer == null or killer == arena.get("local_player"):
		var blast := weapon >= 100 or Weapons.is_missile(weapon)
		_death_head.text = "OOPS"
		_death_name.text = "YOU BLEW YOURSELF UP" if blast else "YOU DIED"
		_death_name.add_theme_color_override("font_color", UiTheme.TEXT)
	else:
		_death_head.text = "FRAGGED BY"
		_death_name.text = killer.player_name.to_upper()
		_death_name.add_theme_color_override("font_color", killer.color.lerp(Color.WHITE, 0.2))
	_set_death_left(killer)
	_death.reset_size()
	_death.modulate.a = 0.0
	_death.create_tween().tween_property(_death, "modulate:a", 1.0, 0.25).set_delay(0.15)

## "23 HP left" under the weapon (with armor), "SO CLOSE" when the killer
## was nearly done; hidden for a suicide or a killer out of sight.
func _set_death_left(killer: Player) -> void:
	var me: Player = arena.get("local_player")
	_death_left.visible = killer != null and killer != me and killer.alive and not killer.host_hidden
	if not _death_left.visible:
		return
	var text := "%d HP left" % killer.hp
	if killer.armor > 0:
		text += " + %d armor" % killer.armor
	var close := killer.hp + killer.armor <= DEATH_CLOSE
	if close:
		text = "SO CLOSE · " + text
	_death_left.text = text
	_death_left.add_theme_color_override("font_color", UiTheme.ACCENT if close else UiTheme.MUTED)

func hide_death() -> void:
	_death.visible = false

## The results screen (after the match-end slow motion; `elapsed` is how
## much of the results phase is gone, the loop keeps the exact timer).
func show_results(winner: int, _elapsed := 0.0) -> void:
	if int(arena.get("phase")) != MatchServer.Phase.ENDED:
		return  # a late slow motion: the vote is already on
	_death.visible = false
	results_screen.open(winner)
	_update_mouse()

## Results and vote screens away (a new match counts down).
func hide_results() -> void:
	results_screen.close()
	vote_screen.close()
	_update_mouse()

func show_vote() -> void:
	results_screen.close()
	_death.visible = false
	vote_screen.open()
	_update_mouse()

## The results title of the mode ("RED TEAM WINS", "ALICE WINS THE MATCH").
func winner_text(winner: int) -> String:
	return _mode_hud.winner_text(winner)

## The goal line of the mode (under the clock; the new match notice).
func goal_text() -> String:
	return _mode_hud.goal_text()

func results_changed() -> void:
	results_screen.refresh()

func votes_changed() -> void:
	vote_screen.refresh()

## An emote while the results or the vote are on screen: shown there (true),
## else the loop pops it above the player.
func emote_on_screens(id: int, emote: int) -> bool:
	if results_screen.is_open():
		return results_screen.emote(id, emote)
	if vote_screen.is_open():
		return vote_screen.emote(id, emote)
	return false

## The cursor shows for the pause menu and for voting with the mouse.
func _update_mouse() -> void:
	var want := _pause_open or (vote_screen.is_open() and not Pad.using_pad)
	if want != _mouse_shown or Input.mouse_mode != (Input.MOUSE_MODE_VISIBLE if want else Input.MOUSE_MODE_HIDDEN):
		_mouse_shown = want
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if want else Input.MOUSE_MODE_HIDDEN

# --- Frame -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if _howto.visible:
			_close_howto()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()
	elif _pause_open and event.is_action_pressed("ui_cancel"):
		if _howto.visible:
			_close_howto()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	var mouse := _root.get_local_mouse_position()
	var me: Player = arena.get("local_player")
	var juice: Juice = arena.get("juice")
	var aim_world := CameraRig.mouse_world(me) if me != null else Vector2.ZERO
	if Settings.bot and me != null and me.alive:
		# An AI-driven test player: the crosshair follows its aim.
		aim_world = me.global_position + Vector2.RIGHT.rotated(me.aim) * _bot_reach(me)
		mouse = me.get_viewport().get_canvas_transform() * aim_world
	_place_panels()
	# The gameplay HUD steps aside for the results and the vote.
	var screens := _screens_open()
	_play.modulate.a = move_toward(_play.modulate.a, 0.0 if screens else 1.0, delta * 5.0)
	_play.visible = _play.modulate.a > 0.0
	_notices.visible = not countdown.visible
	var want_board := Input.is_action_pressed("scoreboard") and not _pause_open and not screens
	_crosshair.position = mouse
	_crosshair.visible = not _pause_open and not screens and not want_board
	_reload_bar.position = mouse + Vector2(-23, 22)
	_charge_bar.position = mouse + Vector2(-23, 22)
	_reload_hint.position = mouse + Vector2(-34, 20)
	_vignette_alpha = maxf(0.0, _vignette_alpha - delta * 3.5)
	var low := 0.0
	if me != null and me.alive and me.hp < Juice.LOW_HP and juice != null:
		low = 0.22 + juice.heart_pulse * 0.38
	_vignette.modulate.a = maxf(_vignette_alpha, low)
	if me != null and juice != null:
		_crosshair.base_gap = 6.0 + float(Weapons.def(me.weapon).spread) * 0.55
		_crosshair.hot = me.alive and juice.enemy_at(aim_world)
	if me != null:
		_update_player(me)
	var t: float = arena.get("time_left")
	_timer_label.text = "%d:%02d" % [int(t) / 60, int(t) % 60]
	var final := bool(arena.get("loop").call("in_final_minute"))
	_timer_label.add_theme_color_override("font_color", UiTheme.ACCENT if t < 30.0 else (MatchLoop.FINAL_COLOR if final else UiTheme.TEXT))
	_goal_label.text = _mode_hud.goal_text()
	_goal_pill.visible = _goal_label.text != ""
	var ot := _mode_hud.in_overtime()
	_goal_label.add_theme_color_override("font_color", ModeView.GOLD if ot else Color("#d4dbe8"))
	var ping := Net.ping_ms()
	_net_label.text = "%s · %s · %d players" % [Net.kind_label, "HOST" if Net.is_host() else ("%d ms" % ping if ping >= 0 else "…"),
		(arena.get("players") as Dictionary).size()]
	if _death.visible:
		_death_timer = maxf(0.0, _death_timer - delta)
		_death_bar.value = 100.0 * (1.0 - _death_timer / maxf(0.01, _death_total))
		_death_timer_label.text = "Back in the fight in %.1f s" % _death_timer
		var view := _play.size
		_death.position = Vector2((view.x - _death.size.x) / 2.0, view.y * 0.62)
	if vote_screen.is_open():
		_update_mouse()  # follows mouse / pad switches while voting
	_scoreboard.visible = want_board
	if want_board:
		_score_refresh -= delta
		if _score_refresh <= 0.0:
			_score_refresh = 0.2
			_rebuild_scores()

func _update_player(me: Player) -> void:
	_vitals.set_values(me.hp, me.armor)
	_weapons.update_from(me)
	var d := Weapons.def(me.weapon)
	var reserve: int = me.ammo[me.weapon]
	var loaded: int = me.clip[me.weapon]
	_reload_bar.visible = me.alive and me.reloading() and not _pause_open
	_reload_bar.value = 100.0 * (1.0 - me.reload_left / maxf(0.01, me.reload_total))
	_reload_hint.visible = me.alive and not me.reloading() and loaded == 0 and reserve != 0 and not _pause_open
	_reload_hint.text = "X  RELOAD" if Pad.using_pad else "R  RELOAD"
	var charging := me.alive and me.charge > 0.0 and not _pause_open
	_charge_bar.visible = charging
	if charging:
		_charge_bar.value = 100.0 * clampf(me.charge / Weapons.charge(me.weapon), 0.0, 1.0)
	if int(d.mag) <= 0:
		_reload_hint.visible = false

func _rebuild_scores() -> void:
	for c in _score_rows.get_children():
		c.queue_free()
	var m: MapData = arena.get("map")
	var mode := _mode_hud.mode()
	_score_title.text = str(Settings.MODE_NAMES.get(mode, mode)).to_upper()
	var t: float = arena.get("time_left")
	_score_sub.text = "%s  ·  %d:%02d left" % [m.name if m != null else "", int(t) / 60, int(t) % 60]
	_mode_hud.fill_scoreboard(_score_rows)  # sections, order and columns per mode

## A small BOT tag after the name of an AI player's row.
func _tag_bot(row: Control) -> void:
	var line: HBoxContainer = row.get_child(0)
	var tag := UiTheme.bold("BOT", 10, UiTheme.DIM)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The tag takes the name's spare width, so it sits right after the name.
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(line.get_child(0) as Control).size_flags_horizontal = Control.SIZE_FILL
	line.add_child(tag)
	line.move_child(tag, 1)

## A scoreboard row: name (with a colour chip), then frags and deaths.
## `line` (child 0) holds [name, ..., frags, deaths]; mode_hud.gd inserts
## its column and markers. Header rows are passed `color` MUTED.
func _score_row(n: String, k: String, d: String, color: Color, highlight: bool) -> Control:
	var header := color == UiTheme.MUTED
	var panel := PanelContainer.new()
	var bg := Color(1, 1, 1, 0.09) if highlight else (Color.TRANSPARENT if header else Color(1, 1, 1, 0.025))
	var s := UiTheme.box(bg, Color(UiTheme.ACCENT_2, 0.6) if highlight else Color.TRANSPARENT, 6, 1 if highlight else 0, 3)
	if not header:
		s.border_width_left = 4
		s.border_color = color if not highlight else UiTheme.ACCENT_2
	panel.add_theme_stylebox_override("panel", s)
	var row := HBoxContainer.new()
	panel.add_child(row)
	var nl := UiTheme.bold(n, 11 if header else 17, UiTheme.DIM if header else color)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(nl)
	for st in [k, d]:
		var l := UiTheme.bold(st, 11 if header else 17, UiTheme.DIM if header else UiTheme.TEXT)
		l.custom_minimum_size.x = 84
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(l)
	return panel

# --- Game feel ------------------------------------------------------------------

## Punchy centre text with a stinger (streaks, multi-kills, first blood...).
## Generic and reusable: any system can announce with it.
func callout(text: String, color: Color, big := true) -> void:
	_fx.callout(text, color, big)

## Damage indicator pointing toward the attacker (world angle from you).
func damage_from(angle: float) -> void:
	_fx.damage_from(angle)

func crosshair_kick(px: float) -> void:
	_crosshair.kick(px)

func screen_flash(alpha: float, time: float) -> void:
	_fx.screen_flash(alpha, time)

## Bot runs: distance to the seen enemy the bot aims at (else a default).
func _bot_reach(me: Player) -> float:
	var best := 220.0
	for p: Player in (arena.get("players") as Dictionary).values():
		if p == me or not p.alive or not p.seen():
			continue
		var to := p.global_position - me.global_position
		if absf(angle_difference(to.angle(), me.aim)) < 0.2 and to.length() < 900.0:
			best = to.length()
	return best
