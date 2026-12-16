extends CanvasLayer
## In-match HUD: health/armor, weapon and ammo, grenades and dash, match
## clock, kill feed, notices, hit markers, damage vignette, death screen,
## scoreboard (Tab), and the pause menu (Esc). Game feel: a dynamic
## crosshair (crosshair.gd), callouts, damage direction and screen flash
## (hud_fx.gd), power-up badge and pad countdowns (hud_powerups.gd), the
## sniper's charge bar. The match loop (MatchLoop drives them): the results
## screen with podium and awards, the map vote, the 3-2-1-GO countdown, the
## emote picker and the soft fog's gunfire markers.

var arena: Node

var _root: Control
var _crosshair: Crosshair
var _fx: HudFx
var _hp_bar: ProgressBar
var _armor_bar: ProgressBar
var _hp_label: Label
var _armor_label: Label
var _weapon_label: Label
var _ammo_label: Label
var _slots: Array[Label] = []
var _grenade_icons: Array[TextureRect] = []
var _dash_bar: ProgressBar
var _timer_label: Label
var _goal_label: Label
var _net_label: Label
var _feed: VBoxContainer
var _notices: VBoxContainer
var _vignette: TextureRect
var _death: Control
var _death_label: Label
var _death_timer := 0.0
var _scoreboard: PanelContainer
var _score_rows: VBoxContainer
var _score_title: Label
var _pause: PanelContainer
var _pause_open := false
var _reload_bar: ProgressBar
var _reload_hint: Label
var _charge_bar: ProgressBar
var _status_panel: Control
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
	_build_status()
	_build_weapon_panel()
	_build_top()
	_build_feed()
	_mode_hud = ModeHud.new()
	_mode_hud.arena = arena
	_mode_hud.hud = self
	_root.add_child(_mode_hud)
	_build_death()
	_build_scoreboard()
	_fx = HudFx.new()
	_fx.arena = arena
	_root.add_child(_fx)
	_powerups = HudPowerups.new()
	_powerups.arena = arena
	_powerups.anchor = _status_panel
	_powerups.above = _mode_hud
	_root.add_child(_powerups)
	_build_loop_ui()
	_build_pause()
	_crosshair = Crosshair.new()
	_root.add_child(_crosshair)
	_reload_bar = _bar(UiTheme.ACCENT_2, 46)
	_reload_bar.custom_minimum_size.y = 6
	_reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reload_bar.visible = false
	_root.add_child(_reload_bar)
	_reload_hint = UiTheme.label("R  RELOAD", 13, UiTheme.ACCENT, 4)
	_reload_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reload_hint.visible = false
	_root.add_child(_reload_hint)
	_charge_bar = _bar(Color("#ff4a3a"), 46)
	_charge_bar.custom_minimum_size.y = 6
	_charge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_charge_bar.visible = false
	_root.add_child(_charge_bar)

func blocks_input() -> bool:
	return _pause_open

func _build_loop_ui() -> void:
	gunfire = GunfireIndicator.new()
	gunfire.arena = arena
	_root.add_child(gunfire)
	countdown = CountdownOverlay.new()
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
	_root.add_child(node)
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
	var panel := PanelContainer.new()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var hp_row := HBoxContainer.new()
	hp_row.add_child(UiTheme.label("HP", 16, UiTheme.MUTED))
	_hp_bar = _bar(Color("#5ee06a"), 200)
	hp_row.add_child(_hp_bar)
	_hp_label = UiTheme.label("100", 22, UiTheme.TEXT)
	_hp_label.custom_minimum_size.x = 48
	hp_row.add_child(_hp_label)
	v.add_child(hp_row)
	var ar_row := HBoxContainer.new()
	ar_row.add_child(UiTheme.label("AR", 16, UiTheme.MUTED))
	_armor_bar = _bar(Color("#4aa8ff"), 200)
	ar_row.add_child(_armor_bar)
	_armor_label = UiTheme.label("0", 22, UiTheme.TEXT)
	_armor_label.custom_minimum_size.x = 48
	ar_row.add_child(_armor_label)
	v.add_child(ar_row)
	_anchored(panel, Control.PRESET_BOTTOM_LEFT, Vector2(20, -20))
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_status_panel = panel

func _build_weapon_panel() -> void:
	var panel := PanelContainer.new()
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_END
	panel.add_child(v)
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_END
	top.add_theme_constant_override("separation", 14)
	_weapon_label = UiTheme.label("PISTOL", 22, UiTheme.ACCENT_2)
	top.add_child(_weapon_label)
	_ammo_label = UiTheme.label("∞", 30, UiTheme.TEXT)
	top.add_child(_ammo_label)
	v.add_child(top)
	var slots := HBoxContainer.new()
	slots.alignment = BoxContainer.ALIGNMENT_END
	slots.add_theme_constant_override("separation", 10)
	for i in range(Weapons.COUNT):
		var l := UiTheme.label("%d %s" % [i + 1, Weapons.def(i).short], 13, UiTheme.MUTED)
		slots.add_child(l)
		_slots.append(l)
	v.add_child(slots)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 6)
	bottom.add_child(UiTheme.label("DASH", 13, UiTheme.MUTED))
	_dash_bar = _bar(Color("#3ae0d8"), 90)
	_dash_bar.custom_minimum_size.y = 10
	bottom.add_child(_dash_bar)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 12
	bottom.add_child(spacer)
	for i in range(Weapons.GRENADE_MAX):
		var icon := TextureRect.new()
		icon.texture = Fx.tex("grenade")
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		icon.custom_minimum_size = Vector2(22, 22)
		bottom.add_child(icon)
		_grenade_icons.append(icon)
	v.add_child(bottom)
	_anchored(panel, Control.PRESET_BOTTOM_RIGHT, Vector2(-20, -20))
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN

func _build_top() -> void:
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_BEGIN
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_label = UiTheme.label("8:00", 34, UiTheme.TEXT, 6)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_timer_label)
	_goal_label = UiTheme.label("", 15, UiTheme.MUTED, 4)
	_goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_goal_label)
	_notices = VBoxContainer.new()
	_notices.alignment = BoxContainer.ALIGNMENT_BEGIN
	_notices.add_theme_constant_override("separation", 2)
	v.add_child(_notices)
	_anchored(v, Control.PRESET_CENTER_TOP, Vector2(0, 12))
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_net_label = UiTheme.label("", 13, UiTheme.MUTED, 3)
	_anchored(_net_label, Control.PRESET_TOP_LEFT, Vector2(16, 12))

func _build_feed() -> void:
	_feed = VBoxContainer.new()
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed.add_theme_constant_override("separation", 4)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchored(_feed, Control.PRESET_TOP_RIGHT, Vector2(-16, 14))
	_feed.grow_horizontal = Control.GROW_DIRECTION_BEGIN

func _build_death() -> void:
	_death = VBoxContainer.new()
	_death.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_label = UiTheme.label("", 30, UiTheme.TEXT, 6)
	_death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.add_child(_death_label)
	_anchored(_death, Control.PRESET_CENTER, Vector2(0, 120))
	_death.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_death.visible = false

func _build_scoreboard() -> void:
	_scoreboard = PanelContainer.new()
	_scoreboard.custom_minimum_size = Vector2(560, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_scoreboard.add_child(v)
	_score_title = UiTheme.label("SCOREBOARD", 26, UiTheme.ACCENT_2)
	_score_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_score_title)
	_score_rows = VBoxContainer.new()
	_score_rows.add_theme_constant_override("separation", 4)
	v.add_child(_score_rows)
	_anchored(_scoreboard, Control.PRESET_CENTER, Vector2.ZERO)
	_scoreboard.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_scoreboard.grow_vertical = Control.GROW_DIRECTION_BOTH
	_scoreboard.visible = false

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.custom_minimum_size = Vector2(360, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause.add_child(v)
	var title := UiTheme.label("PAUSED", 28, UiTheme.ACCENT_2)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := UiTheme.label("The match keeps running", 14, UiTheme.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(UiTheme.button("Resume", toggle_pause))
	if Net.is_steam() and Net.is_host():
		v.add_child(UiTheme.button("Invite Steam friends", Net.invite_friends))
	v.add_child(_slider("Music", Settings.music_volume, func(x: float) -> void:
		Settings.music_volume = x
		Audio.apply_volumes()))
	v.add_child(_slider("Effects", Settings.sfx_volume, func(x: float) -> void:
		Settings.sfx_volume = x
		Audio.apply_volumes()))
	v.add_child(_shake_slider())
	v.add_child(UiTheme.button("Leave match", func() -> void:
		Settings.save()
		arena.call("leave_match")))
	_anchored(_pause, Control.PRESET_CENTER, Vector2.ZERO)
	_pause.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause.visible = false

func _slider(text: String, value: float, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	var l := UiTheme.label(text, 16, UiTheme.MUTED)
	l.custom_minimum_size.x = 116
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(on_change)
	row.add_child(s)
	return row

# --- Events from the arena ----------------------------------------------------

func toggle_pause() -> void:
	_pause_open = not _pause_open
	_pause.visible = _pause_open
	_update_mouse()
	if not _pause_open:
		Settings.save()

## 120 ms hitmarker on the crosshair; a bigger red X on kills.
func hitmarker(kill: bool) -> void:
	_crosshair.hit(kill)

## Red edge pulse (~0.2 s) when the local player is hit.
func damage_flash(amount: int) -> void:
	_vignette_alpha = minf(0.85, maxf(_vignette_alpha, 0.38 + amount / 90.0))

func notice(text: String, color: Color) -> void:
	var l := UiTheme.label(text, 18, color, 5)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notices.add_child(l)
	if _notices.get_child_count() > 4:
		_notices.get_child(0).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(2.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)

func killfeed(killer: Player, victim: Player, weapon: int) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.08, 0.7), Color.TRANSPARENT, 6, 0, 4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var suicide := killer == victim or killer == null
	if not suicide:
		row.add_child(UiTheme.label(killer.player_name, 15, killer.color.lerp(Color.WHITE, 0.25)))
	row.add_child(UiTheme.label("[%s]" % Weapons.source_name(weapon), 13, UiTheme.MUTED))
	var icon := TextureRect.new()
	icon.texture = Fx.tex("skull")
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(icon)
	if victim != null:
		row.add_child(UiTheme.label(victim.player_name, 15, victim.color.lerp(Color.WHITE, 0.25)))
	_feed.add_child(panel)
	if _feed.get_child_count() > 6:
		_feed.get_child(0).queue_free()
	var tw := panel.create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(panel, "modulate:a", 0.0, 0.8)
	tw.tween_callback(panel.queue_free)

func show_death(killer: Player, weapon: int) -> void:
	_death.visible = true
	_death_timer = GameMode.respawn_delay_for(str(arena.get("mode")))
	if killer == null or killer == arena.get("local_player"):
		var blast := weapon >= 100 or Weapons.is_missile(weapon)
		_death_label.set_meta("head", "You blew yourself up" if blast else "You died")
	else:
		_death_label.set_meta("head", "Fragged by %s · %s" % [killer.player_name, Weapons.source_name(weapon)])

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
	_crosshair.position = mouse
	_crosshair.visible = not _pause_open and not _screens_open()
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
	_timer_label.add_theme_color_override("font_color", UiTheme.ACCENT if t < 30.0 else (MatchLoop.FINAL_COLOR if bool(arena.get("loop").call("in_final_minute")) else UiTheme.TEXT))
	_goal_label.text = _mode_hud.goal_text()
	var ping := Net.ping_ms()
	_net_label.text = "%s · %s · %d players" % [Net.kind_label, "HOST" if Net.is_host() else ("%d ms" % ping if ping >= 0 else "…"),
		(arena.get("players") as Dictionary).size()]
	if _death.visible:
		_death_timer = maxf(0.0, _death_timer - delta)
		_death_label.text = "%s\nRespawning in %.1f" % [str(_death_label.get_meta("head", "")), _death_timer]
	if vote_screen.is_open():
		_update_mouse()  # follows mouse / pad switches while voting
	var want_board := Input.is_action_pressed("scoreboard") and not _pause_open and not _screens_open()
	_scoreboard.visible = want_board
	if want_board:
		_score_refresh -= delta
		if _score_refresh <= 0.0:
			_score_refresh = 0.2
			_rebuild_scores()

func _update_player(me: Player) -> void:
	_hp_bar.value = me.hp
	_armor_bar.value = me.armor
	_hp_label.text = str(maxi(0, me.hp))
	_armor_label.text = str(me.armor)
	var d := Weapons.def(me.weapon)
	_weapon_label.text = str(d.name)
	var reserve: int = me.ammo[me.weapon]
	var loaded: int = me.clip[me.weapon]
	if int(d.max) == 0 and reserve == 0:
		_ammo_label.text = str(loaded)  # the power weapon: no reserve
	else:
		_ammo_label.text = "%d / %s" % [loaded, "∞" if reserve < 0 else str(reserve)]
	_ammo_label.add_theme_color_override("font_color", UiTheme.ACCENT if loaded <= int(d.mag) / 4 else UiTheme.TEXT)
	if me.reloading():
		_weapon_label.text = "RELOADING"
	_reload_bar.visible = me.alive and me.reloading() and not _pause_open
	_reload_bar.value = 100.0 * (1.0 - me.reload_left / maxf(0.01, me.reload_total))
	_reload_hint.visible = me.alive and not me.reloading() and loaded == 0 and reserve != 0 and not _pause_open
	var charging := me.alive and me.charge > 0.0 and not _pause_open
	_charge_bar.visible = charging
	if charging:
		_charge_bar.value = 100.0 * clampf(me.charge / Weapons.charge(me.weapon), 0.0, 1.0)
	for i in range(_slots.size()):
		var owned := me.owns(i)
		_slots[i].add_theme_color_override("font_color", UiTheme.ACCENT_2 if i == me.weapon else (UiTheme.TEXT if owned else Color("#454c59")))
	for i in range(_grenade_icons.size()):
		_grenade_icons[i].modulate = Color.WHITE if i < me.grenades else Color(1, 1, 1, 0.15)
	_dash_bar.value = 100.0 * (1.0 - me.dash_cooldown / maxf(0.01, me.dash_cooldown_max))

func _rebuild_scores() -> void:
	for c in _score_rows.get_children():
		c.queue_free()
	_mode_hud.fill_scoreboard(_score_rows)  # sections, order and columns per mode

## A small BOT tag after the name of an AI player's row.
func _tag_bot(row: Control) -> void:
	var line: HBoxContainer = row.get_child(0)
	var tag := UiTheme.label("BOT", 12, UiTheme.MUTED)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The tag takes the name's spare width, so it sits right after the name.
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(line.get_child(0) as Control).size_flags_horizontal = Control.SIZE_FILL
	line.add_child(tag)
	line.move_child(tag, 1)

func _score_row(n: String, k: String, d: String, color: Color, highlight: bool) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.08) if highlight else Color.TRANSPARENT, Color.TRANSPARENT, 6, 0, 4))
	var row := HBoxContainer.new()
	panel.add_child(row)
	var nl := UiTheme.label(n, 18, color)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(nl)
	for s in [k, d]:
		var l := UiTheme.label(s, 18, UiTheme.TEXT if color != UiTheme.MUTED else UiTheme.MUTED)
		l.custom_minimum_size.x = 90
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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

## "Screen shake 0-100 %" row for the pause menu (Settings.shake_strength,
## saved when the drag ends).
func _shake_slider() -> Control:
	var row := HBoxContainer.new()
	var l := UiTheme.label("Screen shake", 16, UiTheme.MUTED)
	l.custom_minimum_size.x = 116
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = Settings.shake_strength
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(s)
	var pct := UiTheme.label("%d%%" % roundi(Settings.shake_strength * 100.0), 16, UiTheme.TEXT)
	pct.custom_minimum_size.x = 52
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct)
	s.value_changed.connect(func(x: float) -> void:
		Settings.shake_strength = x
		pct.text = "%d%%" % roundi(x * 100.0))
	s.drag_ended.connect(func(_changed: bool) -> void: Settings.save())
	return row
