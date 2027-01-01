extends Control
## Arcline's own menu (scenes/artillery_menu.tscn), reached from Hardline's
## GAMES hub. Behind it, a landscape under a slow bombardment. PLAY joins an
## Arcline game on the network with room, else hosts one with the bots set
## under CUSTOM GAME; HOT-SEAT passes one pad (or keyboard) between 2-8
## players at this machine; JOIN lists LAN games and takes an address.
## Mouse, keyboard and gamepad.

const GAME := "res://scenes/artillery.tscn"
const ARENA := "res://scenes/arena.tscn"
const SHOOTER_MENU := "res://scenes/main.tscn"
const Stepper = preload("res://scripts/ui/stepper.gd")
const PAGES := ["home", "custom", "hotseat", "join", "howto"]
const QUICK_WAIT := 1.2
const QUICK_JOIN_TIMEOUT := 5.0
const PORT_TRIES := 10

const ORANGE := Color("#ffb35a")
const AMBER := Color("#ffd27a")
const COPPER := Color("#c86432")
const OBSIDIAN := Color(0.045, 0.05, 0.07, 0.92)
const CARD_BG := Color(0.075, 0.085, 0.115, 0.86)
const CARD_EDGE := Color(1.0, 0.78, 0.52, 0.16)
const PANEL_BORDER := Color("#7a4b32")

var _pages := {}
var _nav_btns := {}
var _page := "home"
var _play: HeroPlayButton
var _status: Label
var _status_box: PanelContainer
var _cancel: Button
var _heavy: Font
var _bold: Font
var _busy := false
var _quick_pending := false
var _quick_joining := false
var _quick_deadline := 0.0
var _lan_list: VBoxContainer
var _home_list: VBoxContainer
var _home_summary: Label
var _custom_summary: Label
var _hotseat_summary: Label
var _address_edit: LineEdit
var _name_edit: LineEdit
var _port_edit: LineEdit
var _hot_players := 2
# The backdrop.
var _view: ArcView
var _sky: ArcSky
var _cam: Camera2D
var _ui_layer: CanvasLayer
var _t := 0.0
var _next_boom := 1.2

func _ready() -> void:
	ArcConfig.ensure()
	Settings.last_game = "artillery"
	theme = UiTheme.get_theme()
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE
	Audio.play_music("arc_menu_loop")
	_build_backdrop()
	_build()
	Net.session_started.connect(_go_to_game)
	Net.joined.connect(_go_to_game)
	Net.session_ended.connect(_on_session_ended)
	Lan.games_changed.connect(_sync_games)
	if not Settings.auto_host and Settings.auto_join == "":
		Lan.listen(true)
	_sync_games()
	_refresh_summaries()
	if Settings.menu_notice != "":
		_set_status(Settings.menu_notice, UiTheme.ACCENT)
		Settings.menu_notice = ""
	_open_page(Settings.menu_page if Settings.menu_page in PAGES else "home")
	_play.grab_focus.call_deferred()
	if Settings.auto_host:
		Settings.auto_host = false
		_host.call_deferred(ArcConfig.hotseat)
	elif Settings.auto_join != "":
		var address := Settings.auto_join
		Settings.auto_join = ""
		_join_address.call_deferred(address, Settings.port, "Connecting to %s:%d…" % [address, Settings.port])
	elif Settings.quick_play:
		Settings.quick_play = false
		_quick.call_deferred()

func _exit_tree() -> void:
	Lan.listen(false)
	ArcConfig.save()
	Settings.save()

# --- Backdrop: a landscape under fire -------------------------------------------------

func _build_backdrop() -> void:
	var sky_layer := CanvasLayer.new()
	sky_layer.layer = -10
	add_child(sky_layer)
	_sky = ArcSky.new()
	sky_layer.add_child(_sky)
	var world := Node2D.new()
	add_child(world)
	_view = ArcView.new()
	world.add_child(_view)
	_cam = Camera2D.new()
	world.add_child(_cam)
	_cam.make_current()
	var st := randi() % 4
	var s := ArcSim.new()
	s.generate(randi(), st, 1920.0)
	s.place([0, 1, 2, 3])
	_view.load_round({"style": st, "width": 1920.0, "tops": s.top, "cannons": s.cannon_rows()})
	for i in range(4):
		_view.colors[i] = Player.COLORS[(i * 3 + 1) % 8]
	_sky.set_style(st, randi())
	_sky.world_w = 1920.0

	var shade_layer := CanvasLayer.new()
	shade_layer.layer = 1
	add_child(shade_layer)
	# Left vignette for crisp navigation legibility + subtle bottom grounding.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.36, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(0.025, 0.025, 0.04, 0.94),
		Color(0.025, 0.025, 0.04, 0.62),
		Color(0.025, 0.025, 0.04, 0.22),
		Color(0.025, 0.025, 0.04, 0.42),
	])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade_layer.add_child(tr)
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 2
	add_child(_ui_layer)

func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport().get_visible_rect().size
	var z := vp.x / 1920.0 * 1.15
	_cam.zoom = Vector2(z, z)
	var half := vp.x / (2.0 * z)
	_cam.position = Vector2(clampf(1920.0 * 0.58 + sin(_t * 0.05) * 140.0, half, 1920.0 - half), ArcSim.H + 18.0 - vp.y / (2.0 * z))
	_sky.cam_x = _cam.position.x
	_sky.wind = sin(_t * 0.1) * 6.0
	_view.sim.wind = _sky.wind
	_next_boom -= delta
	if _next_boom <= 0.0:
		_next_boom = randf_range(1.4, 3.2)
		var x := randf_range(900.0, 1850.0)
		var at := Vector2(x, _view.surface(x) + randf_range(-4.0, 8.0))
		var r := randf_range(26.0, 44.0)
		_view.apply_cut(at, r)
		_view.boom(at, r, 0)
		Audio.flat("arc_boom_small", -22.0, 0.1)
	if Settings.quit_after > 0.0 and Time.get_ticks_msec() / 1000.0 >= Settings.quit_after and not Net.active():
		Settings.quit_after = 0.0
		Audio.quit_game()
	if _quick_pending and (not Lan.is_listening() or Lan.listen_age() >= QUICK_WAIT or not _best_open().is_empty()):
		_quick_decide()
	if _quick_joining and Net.is_client() and Net.now() > _quick_deadline:
		Net.leave()
		_host_quick()

# --- Custom procedural badges ---------------------------------------------------------

class HeroPlayButton extends Button:
	var heavy: Font
	var bold: Font
	var headline := "PLAY"
	var subline := ""

	func _draw() -> void:
		var lit := has_focus() or is_hovered()
		var cy := size.y * 0.5
		var ic := Vector2(36.0, cy)
		# Tactical reticle & mortar emblem on the left.
		var ring_col := Color(1.0, 0.92, 0.72, 0.95 if lit else 0.75)
		draw_circle(ic, 19.0, Color(0, 0, 0, 0.28))
		draw_arc(ic, 18.0, 0, TAU, 32, ring_col, 2.0, true)
		for k in range(4):
			var a := k * PI * 0.5
			var d := Vector2.from_angle(a)
			draw_line(ic + d * 13.0, ic + d * 21.0, ring_col, 2.0, true)
		draw_colored_polygon(PackedVector2Array([
			ic + Vector2(-5, -8),
			ic + Vector2(9, 0),
			ic + Vector2(-5, 8),
		]), Color.WHITE)
		# Two-tier typography.
		if heavy != null:
			draw_string_outline(heavy, Vector2(70.0, cy + (2.0 if subline != "" else 11.0)), headline, HORIZONTAL_ALIGNMENT_LEFT, size.x - 84.0, 34, 6, Color(0.12, 0.04, 0.01, 0.85))
			draw_string(heavy, Vector2(70.0, cy + (2.0 if subline != "" else 11.0)), headline, HORIZONTAL_ALIGNMENT_LEFT, size.x - 84.0, 34, Color.WHITE)
		if subline != "" and bold != null:
			draw_string(bold, Vector2(72.0, cy + 23.0), subline, HORIZONTAL_ALIGNMENT_LEFT, size.x - 86.0, 13, Color(1.0, 0.88, 0.68, 0.92))

class ShellBadge extends Control:
	var kind := 0

	func _init(k := 0) -> void:
		kind = k
		custom_minimum_size = Vector2(38, 38)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 17.0, Color(0.04, 0.05, 0.08, 0.9))
		var rim: Color = [Color("#cfd6e2"), Color("#ffcf4a"), Color("#ff884a"), Color("#7be37b")][clampi(kind, 0, 3)]
		draw_arc(c, 17.0, 0, TAU, 28, Color(rim, 0.45), 1.5, true)
		match kind:
			ArcSim.Shell.CLUSTER:
				for k in range(5):
					draw_circle(c + Vector2.from_angle(-PI * 0.5 + (k - 2) * 0.48) * 8.5 + Vector2(0, 5), 2.8, Color("#ffcf4a"))
				draw_circle(c + Vector2(0, -3), 4.8, Color("#464852"))
				draw_arc(c + Vector2(0, -3), 4.8, 0.3, 2.8, 8, Color("#ffcf4a"), 1.6, true)
			ArcSim.Shell.DIGGER:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, 11), c + Vector2(-5.5, -5), c + Vector2(5.5, -5)]), Color("#d4dae4"))
				draw_line(c + Vector2(-3.2, -2), c + Vector2(3.2, 2), Color("#5a6170"), 1.6, true)
				draw_line(c + Vector2(-2.2, 3), c + Vector2(2.2, 6), Color("#5a6170"), 1.6, true)
				draw_line(c + Vector2(0, -5), c + Vector2(0, -11), Color("#ff7a3a"), 3.2, true)
			ArcSim.Shell.BOUNCER:
				draw_arc(c + Vector2(-6, 5), 5.5, PI, TAU, 10, Color("#7be37b", 0.65), 1.8, true)
				draw_circle(c + Vector2(3.5, -0.5), 6.2, Color("#7be37b"))
				draw_circle(c + Vector2(1.5, -2.5), 2.0, Color(1, 1, 1, 0.7))
			_:
				draw_circle(c, 6.8, Color("#2c2f38"))
				draw_circle(c + Vector2(-2.0, -2.2), 2.6, Color("#9ba3b2"))
				draw_circle(c + Vector2(5.5, -5.5), 2.2, Color("#ffb35a"))

class TitleCrest extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(30, 22)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := Vector2(13, 12)
		draw_arc(c, 8.5, PI, TAU, 16, Color("#ffb35a"), 2.2, true)
		draw_line(Vector2(2, 16), Vector2(24, 16), Color("#ffb35a", 0.65), 2.0)
		draw_line(c + Vector2(0, -2), c + Vector2(11, -10), Color("#ffd27a"), 3.0, true)
		draw_circle(c + Vector2(0, -1), 4.0, Color("#ffb35a"))

# --- Layout -------------------------------------------------------------------------

func _build() -> void:
	var root := Control.new()
	root.theme = theme
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48 if side in ["left", "right"] else 32)
	root.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	margin.add_child(row)
	row.add_child(_build_left())
	var host := FitBox.new()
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
		if key == "home":
			p.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
			p.offset_left = -520
		p.visible = false

func _build_left() -> Control:
	var rail := PanelContainer.new()
	rail.custom_minimum_size.x = 396
	var rs := UiTheme.box(Color(0.035, 0.04, 0.06, 0.84), Color(1.0, 0.72, 0.42, 0.22), 16, 1, 22)
	rs.border_width_top = 3
	rail.add_theme_stylebox_override("panel", rs)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	rail.add_child(col)

	# Eyebrow tactical classification strip.
	var eyebrow := HBoxContainer.new()
	eyebrow.add_theme_constant_override("separation", 6)
	eyebrow.add_child(TitleCrest.new())
	var over := UiTheme.bold("ARTILLERY DUEL  ·  2–8 CANNONS", 12, AMBER)
	over.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	eyebrow.add_child(over)
	col.add_child(eyebrow)

	var title := UiTheme.label("ARCLINE", 68, ORANGE)
	title.add_theme_font_override("font", _heavy)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color("#240e06"))
	col.add_child(title)

	var tag := UiTheme.label("Read the wind, dial your elevation, and blast craters under rival mortars before the flood rises.", 14, Color("#dfd2c4"))
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tag)

	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	col.add_child(gap)

	# Hero CTA button.
	_play = HeroPlayButton.new()
	_play.heavy = _heavy
	_play.bold = _bold
	if Party.active():
		_play.headline = "START PARTY"
		_play.subline = "LAUNCH ARCLINE FOR EVERYONE IN LOBBY"
	else:
		_play.headline = "PLAY"
		_play.subline = "QUICK MATCH  ·  RANK: %s" % SkillLadder.label("artillery").to_upper()
	_play.custom_minimum_size = Vector2(0, 80)
	var base := Color("#c05628")
	var s_norm := UiTheme.box(base, ORANGE, 12, 2, 12)
	s_norm.border_width_bottom = 4
	var s_hov := UiTheme.box(base.lightened(0.12), AMBER, 12, 2, 12)
	s_hov.border_width_bottom = 4
	var s_prs := UiTheme.box(base.darkened(0.22), ORANGE, 12, 2, 12)
	var s_foc := UiTheme.box(Color.TRANSPARENT, AMBER, 12, 3, 12)
	_play.add_theme_stylebox_override("normal", s_norm)
	_play.add_theme_stylebox_override("hover", s_hov)
	_play.add_theme_stylebox_override("pressed", s_prs)
	_play.add_theme_stylebox_override("focus", s_foc)
	_play.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		_quick())
	_play.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	col.add_child(_play)

	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 6
	col.add_child(gap2)

	_nav_btns.home = _nav_button("THE RANGE", "home")
	col.add_child(_nav_btns.home)
	_nav_btns.custom = _nav_button("CUSTOM GAME", "custom")
	col.add_child(_nav_btns.custom)
	_nav_btns.hotseat = _nav_button("HOT-SEAT  (PASS PAD)", "hotseat")
	col.add_child(_nav_btns.hotseat)
	if not Party.active():
		_nav_btns.join = _nav_button("JOIN NETWORK GAME", "join")
		col.add_child(_nav_btns.join)
	_nav_btns.howto = _nav_button("FIELD MANUAL", "howto")
	col.add_child(_nav_btns.howto)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	# Status banner (hidden when idle).
	_status_box = PanelContainer.new()
	_status_box.add_theme_stylebox_override("panel", UiTheme.box(Color(0.08, 0.09, 0.12, 0.92), CARD_EDGE, 8, 1, 8))
	_status_box.visible = false
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 8)
	_status = UiTheme.label("", 14, UiTheme.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status)
	_cancel = _button("Cancel", _cancel_session, 84)
	_cancel.custom_minimum_size.y = 34
	_cancel.visible = false
	status_row.add_child(_cancel)
	_status_box.add_child(status_row)
	col.add_child(_status_box)

	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.08)
	sep.custom_minimum_size.y = 1
	col.add_child(sep)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	var back := _nav_button("◂  PARTY LOBBY" if Party.active() else "◂  ALL GAMES", "", _switch_to_shooter)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.add_theme_color_override("font_color", AMBER)
	foot.add_child(back)
	var quit_btn := _nav_button("QUIT", "", func() -> void: Audio.quit_game())
	quit_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	quit_btn.custom_minimum_size.x = 88
	foot.add_child(quit_btn)
	col.add_child(foot)
	return rail

func _nav_button(text: String, key: String, action: Callable = Callable()) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_font_override("font", _bold)
	_style_nav_button(b, false)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		if action.is_valid():
			action.call()
		else:
			_open_page(key, key != "home"))
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _style_nav_button(b: Button, active: bool) -> void:
	var s_norm := UiTheme.box(Color(1.0, 0.68, 0.34, 0.14) if active else Color(1, 1, 1, 0.0), Color.TRANSPARENT, 7, 0, 7)
	s_norm.border_color = ORANGE if active else Color.TRANSPARENT
	s_norm.border_width_left = 4
	s_norm.content_margin_left = 16
	var s_hov := UiTheme.box(Color(1.0, 0.68, 0.34, 0.20) if active else Color(1, 1, 1, 0.07), Color.TRANSPARENT, 7, 0, 7)
	s_hov.border_color = AMBER if active else ORANGE
	s_hov.border_width_left = 4
	s_hov.content_margin_left = 16
	var s_foc := UiTheme.box(Color.TRANSPARENT, AMBER, 7, 2, 7)
	s_foc.content_margin_left = 16
	b.add_theme_stylebox_override("normal", s_norm)
	b.add_theme_stylebox_override("hover", s_hov)
	b.add_theme_stylebox_override("pressed", s_hov)
	b.add_theme_stylebox_override("focus", s_foc)
	b.add_theme_color_override("font_color", Color.WHITE if active else Color("#e6d6c6"))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)

func _button(text: String, cb: Callable, min_w := 0.0, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	if accent:
		var sn := UiTheme.box(Color("#b65327"), ORANGE, 8, 1, 10)
		sn.border_width_bottom = 3
		var sh := UiTheme.box(Color("#cf6332"), AMBER, 8, 2, 10)
		sh.border_width_bottom = 3
		var sp := UiTheme.box(Color("#8c3e1c"), ORANGE, 8, 2, 10)
		var sf := UiTheme.box(Color.TRANSPARENT, AMBER, 8, 2, 10)
		b.add_theme_stylebox_override("normal", sn)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", sp)
		b.add_theme_stylebox_override("focus", sf)
		b.add_theme_color_override("font_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	return b

func _subcard(pad := 14) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(CARD_BG, CARD_EDGE, 10, 1, pad))
	return p

func _chip(text: String, col := AMBER) -> PanelContainer:
	var p := PanelContainer.new()
	var s := UiTheme.box(Color(col.r, col.g, col.b, 0.14), Color(col.r, col.g, col.b, 0.42), 6, 1, 3)
	s.content_margin_left = 9
	s.content_margin_right = 9
	p.add_theme_stylebox_override("panel", s)
	p.add_child(UiTheme.bold(text, 12, col.lightened(0.18)))
	return p

func _page_frame(title: String, subtitle: String, tag_text := "") -> Array:
	var panel := PanelContainer.new()
	var ps := UiTheme.box(OBSIDIAN, PANEL_BORDER, 16, 1, 22)
	ps.border_width_top = 3
	panel.add_theme_stylebox_override("panel", ps)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var mark := ColorRect.new()
	mark.color = ORANGE
	mark.custom_minimum_size = Vector2(5, 28)
	head.add_child(mark)
	var t := UiTheme.label(title, 26, Color.WHITE)
	t.add_theme_font_override("font", _heavy)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	if tag_text != "":
		head.add_child(_chip(tag_text, AMBER))
	v.add_child(head)
	if subtitle != "":
		var s := UiTheme.label(subtitle, 14, UiTheme.MUTED)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(s)
	return [panel, v]

func _row(caption: String, control: Control, hint := "") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.custom_minimum_size.x = 156
	left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.add_child(UiTheme.bold(caption, 15, UiTheme.TEXT))
	if hint != "":
		left.add_child(UiTheme.label(hint, 12, UiTheme.DIM))
	h.add_child(left)
	h.add_child(control)
	return h

func _stepper(opts: Array, current: int, cb: Callable) -> Stepper:
	var s := Stepper.new()
	s.setup(opts, current, 248.0)
	s.changed.connect(func(i: int) -> void:
		cb.call(i)
		ArcConfig.save()
		_refresh_summaries())
	return s

static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

func _refresh_summaries() -> void:
	var mode_txt := "Simultaneous" if ArcConfig.simultaneous else "Turn-by-turn"
	if _home_summary != null:
		_home_summary.text = "Quick Host Preset:  1 You + %s  ·  First to %d  ·  %ds clock  ·  %s" % [
			bots_text(ArcConfig.bots), ArcConfig.wins, ArcConfig.timer, mode_txt]
	if _custom_summary != null:
		var total := 1 + clampi(ArcConfig.bots, 0, 7)
		_custom_summary.text = "%d Cannons on Range  ·  First to %d  ·  %ds  ·  %s" % [
			total, ArcConfig.wins, ArcConfig.timer, mode_txt]
	if _hotseat_summary != null:
		var total_hs := mini(8, _hot_players + clampi(ArcConfig.bots, 0, 8 - _hot_players))
		_hotseat_summary.text = "%d Local + %d Bots = %d Cannons  ·  First to %d" % [
			_hot_players, maxi(0, total_hs - _hot_players), total_hs, ArcConfig.wins]

# --- Pages ---------------------------------------------------------------------------

func _build_home() -> Control:
	var f := _page_frame("THE RANGE", "Ballistic briefing, live network radar, and active ordnance loadout.", "READY")
	var v: VBoxContainer = f[1]

	# Ordnance showcase 2x2 grid (adapts to 4-shell classic or 32-weapon arsenal).
	var full_arsenal := ArcSim.Shell.size() > 4
	v.add_child(UiTheme.section("32-WEAPON ARSENAL  ·  4 TACTICAL BAYS" if full_arsenal else "ORDNANCE LOADOUT  (EVERY ROUND)"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var specs := [
		[0, "ORDNANCE", "8 WEAPONS", "Shell, Scatter, Auger, Homer, Falcon…"],
		[1, "EXPLOSIVES", "8 WEAPONS", "Dynamite, Napalm, Tesla, Banana, Halo…"],
		[2, "DIRECT & CQC", "8 WEAPONS", "Shotgun, Railgun, Batter, Sentry, Jump Pack…"],
		[3, "STRIKES & GEAR", "8 WEAPONS", "Airstrike, Orbital, Donkey, Teleport, Girder…"],
	] if full_arsenal else [
		[0, "SHELL", "∞ AMMO", "55 DMG · heavy crater"],
		[1, "SCATTER", "×2 / RND", "5×25 DMG · splits at apex"],
		[2, "AUGER", "×2 / RND", "32 DMG · tunnels & collapses"],
		[3, "SKIPPER", "×2 / RND", "46 DMG · 3 terrain bounces"],
	]
	for sp: Array in specs:
		var card := _subcard(10)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ch := HBoxContainer.new()
		ch.add_theme_constant_override("separation", 10)
		ch.add_child(ShellBadge.new(int(sp[0])))
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 2)
		cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var top_row := HBoxContainer.new()
		var nm := UiTheme.bold(str(sp[1]), 14, Color.WHITE)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(nm)
		top_row.add_child(UiTheme.bold(str(sp[2]), 11, AMBER))
		cv.add_child(top_row)
		cv.add_child(UiTheme.label(str(sp[3]), 12, UiTheme.MUTED))
		ch.add_child(cv)
		card.add_child(ch)
		grid.add_child(card)
	v.add_child(grid)

	# Network Radar card.
	v.add_child(UiTheme.section("LIVE NETWORK RADAR"))
	var radar := _subcard(12)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	_home_list = VBoxContainer.new()
	_home_list.add_theme_constant_override("separation", 6)
	rv.add_child(_home_list)
	radar.add_child(rv)
	v.add_child(radar)

	# Quick Play rules footer card.
	var preset := _subcard(10)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 3)
	_home_summary = UiTheme.bold("", 13, AMBER)
	_home_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_home_summary)
	var note := UiTheme.label("PLAY joins an open LAN match automatically, or hosts a fresh range at your %s skill tier." % SkillLadder.label("artillery"), 12, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(note)
	preset.add_child(pv)
	v.add_child(preset)

	var wrap := VBoxContainer.new()
	wrap.add_child(f[0])
	return wrap

func _build_custom() -> Control:
	var f := _page_frame("CUSTOM GAME", "Up to 8 cannons. Friends joining mid-match take over a bot cannon immediately.", "HOST SETUP")
	var v: VBoxContainer = f[1]

	var rules_card := _subcard(14)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rv.add_child(UiTheme.section("MATCH PARAMETERS"))
	var bots: Array = []
	for n in range(8):
		bots.append(bots_text(n))
	rv.add_child(_row("Bot Cannons", _stepper(bots, clampi(ArcConfig.bots, 0, 7), func(i: int) -> void: ArcConfig.bots = i), "Fills open seats"))
	rv.add_child(_row("Bot Gunnery", _stepper(["Easy", "Normal", "Hard"], ArcConfig.skill, func(i: int) -> void: ArcConfig.skill = i), "Aim precision"))
	rv.add_child(_row("Match Target", _stepper(["First to 1", "First to 2", "First to 3", "First to 4", "First to 5"], clampi(ArcConfig.wins - 1, 0, 4), func(i: int) -> void: ArcConfig.wins = i + 1), "Rounds to win"))
	var times := [10, 15, 20, 30, 45]
	var labels: Array = []
	for s: int in times:
		labels.append("%d s per turn" % s)
	rv.add_child(_row("Turn Clock", _stepper(labels, maxi(0, times.find(ArcConfig.timer)), func(i: int) -> void: ArcConfig.timer = times[i]), "Auto-fires at 0s"))
	rv.add_child(_row("Cadence", _stepper(["Turn by turn", "Simultaneous"], 1 if ArcConfig.simultaneous else 0, func(i: int) -> void: ArcConfig.simultaneous = i == 1), "Classic or volley"))
	rules_card.add_child(rv)
	v.add_child(rules_card)

	var net_card := _subcard(14)
	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", 8)
	nv.add_child(UiTheme.section("COMMANDER & NETWORK"))
	var fields := HBoxContainer.new()
	fields.add_theme_constant_override("separation", 18)
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(210, 40)
	_name_edit.text_submitted.connect(func(_t2: String) -> void: _commit_name())
	fields.add_child(_row("Callsign", _name_edit))
	_port_edit = LineEdit.new()
	_port_edit.text = str(Settings.port)
	_port_edit.custom_minimum_size = Vector2(106, 40)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 10)
	var pl := UiTheme.bold("Port", 15, UiTheme.TEXT)
	pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ph.add_child(pl)
	ph.add_child(_port_edit)
	fields.add_child(ph)
	nv.add_child(fields)
	net_card.add_child(nv)
	v.add_child(net_card)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	bar.add_child(_button("HOST LAN RANGE", _host_custom, 220, true))
	bar.add_child(_button("HOST STEAM LOBBY", _host_steam, 220))
	_custom_summary = UiTheme.label("", 13, AMBER)
	_custom_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_custom_summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_custom_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(_custom_summary)
	v.add_child(bar)
	return f[0]

func _build_hotseat() -> Control:
	var f := _page_frame("HOT-SEAT", "Share one keyboard or gamepad at this machine. LAN friends can still drop into bot seats.", "COUCH PLAY")
	var v: VBoxContainer = f[1]

	var setup_card := _subcard(16)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	sv.add_child(UiTheme.section("LOCAL ROSTER"))
	var counts: Array = []
	for n in range(2, 9):
		counts.append("%d players" % n)
	sv.add_child(_row("Local Players", _stepper(counts, _hot_players - 2, func(i: int) -> void: _hot_players = i + 2), "Pass-the-pad seats"))
	var bots: Array = []
	for n in range(7):
		bots.append(bots_text(n))
	sv.add_child(_row("Bot Cannons", _stepper(bots, clampi(ArcConfig.bots, 0, 6), func(i: int) -> void: ArcConfig.bots = i), "AI opposition"))
	setup_card.add_child(sv)
	v.add_child(setup_card)

	var info_card := _subcard(14)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 6)
	iv.add_child(UiTheme.bold("PASS-THE-PAD PROTOCOL", 13, AMBER))
	var note := UiTheme.label("Every local turn opens with a full-screen PASS THE PAD interstitial and +3 bonus seconds so nobody loses clock time handing over controls.", 14, UiTheme.TEXT)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(note)
	_hotseat_summary = UiTheme.bold("", 13, UiTheme.MUTED)
	iv.add_child(_hotseat_summary)
	info_card.add_child(iv)
	v.add_child(info_card)

	var cta := HBoxContainer.new()
	cta.add_child(_button("START HOT-SEAT MATCH", func() -> void: _host(_hot_players), 270, true))
	v.add_child(cta)
	return f[0]

func _build_join() -> Control:
	var f := _page_frame("JOIN NETWORK GAME", "Select an active Arcline range discovered on your LAN, or dial a host IP directly.", "MULTIPLAYER")
	var v: VBoxContainer = f[1]

	var disc := _subcard(14)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	dv.add_child(UiTheme.section("DISCOVERED LAN RANGES"))
	_lan_list = VBoxContainer.new()
	_lan_list.add_theme_constant_override("separation", 8)
	dv.add_child(_lan_list)
	disc.add_child(dv)
	v.add_child(disc)

	var direct := _subcard(14)
	var dir_v := VBoxContainer.new()
	dir_v.add_theme_constant_override("separation", 8)
	dir_v.add_child(UiTheme.section("DIRECT IP / PORT CONNECT"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "192.168.1.20  or  192.168.1.20:24690"
	_address_edit.text = Settings.last_address
	_address_edit.custom_minimum_size = Vector2(340, 44)
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_edit.text_submitted.connect(func(_t2: String) -> void: _join_direct())
	row.add_child(_address_edit)
	row.add_child(_button("CONNECT", _join_direct, 148, true))
	dir_v.add_child(row)
	direct.add_child(dir_v)
	v.add_child(direct)
	return f[0]

func _key_row(keys: Array, action_title: String, detail: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var caps := HBoxContainer.new()
	caps.add_theme_constant_override("separation", 4)
	caps.custom_minimum_size.x = 132
	for k: String in keys:
		var cap := UiTheme.keycap(k, 12, AMBER)
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		caps.add_child(cap)
	h.add_child(caps)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 1)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UiTheme.bold(action_title, 14, Color.WHITE))
	var dl := UiTheme.label(detail, 12, UiTheme.MUTED)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(dl)
	h.add_child(tv)
	return h

func _rule_block(heading: String, body: String, accent_col := ORANGE) -> PanelContainer:
	var c := _subcard(11)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 3)
	cv.add_child(UiTheme.bold(heading, 13, accent_col))
	var bl := UiTheme.label(body, 13, UiTheme.TEXT)
	bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(bl)
	c.add_child(cv)
	return c

func _build_howto() -> Control:
	var f := _page_frame("FIELD MANUAL", "Gunnery controls, ballistic rangefinding, and sudden-death battlefield rules.", "HOW TO PLAY")
	var v: VBoxContainer = f[1]

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)

	# Left column: Controls & Gunnery.
	var ctrl_card := _subcard(14)
	ctrl_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var left_v := VBoxContainer.new()
	left_v.add_theme_constant_override("separation", 9)
	left_v.add_child(UiTheme.section("GUNNERY CONTROLS  (KEYS / PAD)"))
	left_v.add_child(_key_row(["A / D", "L-STICK"], "Barrel Elevation", "Tap for 1° step; hold to sweep smoothly."))
	left_v.add_child(_key_row(["W / S", "U / D"], "Firing Charge", "Dial 0–100 power; watch the previous-shot mark."))
	left_v.add_child(_key_row(["Z / X", "R-STICK"], "Roll Along Slope", "Reposition using your per-turn tread fuel."))
	left_v.add_child(_key_row(["SHIFT", "LT"], "Precision Gear", "Slows elevation, charge, and driving for exact shots."))
	left_v.add_child(_key_row(["Q / E", "LB / RB"], "Next Weapon", "Or keys 1–8 in the row. Specials have 1–3 shots a round."))
	left_v.add_child(_key_row(["TAB", "Y"], "Open the Arsenal", "All 32 weapons, what they do and what you have left."))
	left_v.add_child(_key_row(["A / D", "L-STICK"], "Aim a Strike", "Slides the target over the map. W / S: sweep or tilt."))
	left_v.add_child(_key_row(["SPACE", "A"], "Fire Mortar", "Also fires automatically if the turn clock hits 0."))
	ctrl_card.add_child(left_v)
	cols.add_child(ctrl_card)

	# Right column: Ballistics & Hazards.
	var right_v := VBoxContainer.new()
	right_v.add_theme_constant_override("separation", 8)
	right_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_v.add_child(_rule_block("WIND & RANGEFINDER", "The aim arc previews launch trajectory only—read the top anemometer for wind push. A LAST SHOT marker pins your previous impact so you can bracket targets.", AMBER))
	right_v.add_child(_rule_block("CRATERS & COLLAPSE", "Every blast carves permanent craters. Undercut overhangs collapse with gravity; cannons dropped down a steep cut suffer heavy fall damage.", ORANGE))
	right_v.add_child(_rule_block("ESCALATION (×DMG)", "Lap 1 caps single-turn damage at 80 HP. Each lap thereafter boosts blast damage (shown on the scoreboard) so stalemates shatter fast.", Color("#ff885a")))
	right_v.add_child(_rule_block("SUDDEN DEATH FLOOD", "After several laps, rising water claims the lowest ground every turn. Hold the peaks—or dig rivals down into the tide.", Color("#6fd2ff")))
	cols.add_child(right_v)

	v.add_child(cols)
	return f[0]

func _open_page(key: String, focus := false) -> void:
	_page = key if _pages.has(key) else "home"
	for k: String in _pages:
		(_pages[k] as Control).visible = k == _page
	for k: String in _nav_btns:
		_style_nav_button(_nav_btns[k] as Button, k == _page)
	_refresh_summaries()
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

# --- Lists ------------------------------------------------------------------------------

func _games() -> Array:
	var out: Array = []
	for g: Dictionary in Lan.list():
		if str(g.get("mode", "")) == "artillery":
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
			var empty_row := HBoxContainer.new()
			empty_row.add_theme_constant_override("separation", 8)
			var dot := ColorRect.new()
			dot.color = Color(1.0, 0.72, 0.38, 0.45)
			dot.custom_minimum_size = Vector2(8, 8)
			dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			empty_row.add_child(dot)
			empty_row.add_child(UiTheme.label("Scanning LAN — no active ranges yet. Host one and friends see it here.", 13, UiTheme.MUTED))
			list.add_child(empty_row)
			continue
		for g: Dictionary in games:
			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.1), 8, 1, 8))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var info_col := VBoxContainer.new()
			info_col.add_theme_constant_override("separation", 1)
			info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info_col.add_child(UiTheme.bold(str(g.name), 15, Color.WHITE))
			info_col.add_child(UiTheme.label("%s  ·  %d / %d cannons" % [str(g.map).to_upper(), int(g.players), int(g.max)], 12, AMBER))
			row.add_child(info_col)
			var join := _button("JOIN", _join_address.bind(str(g.address), int(g.port), "Joining %s's game…" % g.name), 92, true)
			join.custom_minimum_size.y = 36
			join.disabled = not Lan.compatible(g) or int(g.players) >= int(g.max)
			row.add_child(join)
			card.add_child(row)
			list.add_child(card)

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
	var base := Settings.port
	for i in range(PORT_TRIES):
		var port := base + i
		var probe := PacketPeerUDP.new()
		var free := probe.bind(port, "*") == OK
		probe.close()
		if free and Net.host_lan(port) == OK:
			return true
	return false

## Hosts a LAN game on a free port (`seats` players pass the pad here).
func _host(seats := 1, quick := false) -> void:
	_commit_name()
	ArcConfig.hotseat = seats
	ArcConfig.quick = quick and not Party.active()
	if not _host_on_free_port():
		ArcConfig.hotseat = 1
		_set_status("Could not host: the ports are busy.", UiTheme.ACCENT)

func _host_custom() -> void:
	var port := _port_edit.text.strip_edges().to_int()
	if port <= 0 or port > 65535:
		_set_status("Pick a LAN port between 1 and 65535.", UiTheme.ACCENT)
		return
	Settings.port = port
	_host(1)

func _host_steam() -> void:
	_commit_name()
	ArcConfig.hotseat = 1
	ArcConfig.quick = false
	if Net.host_steam() != OK:
		_set_status("Steam is not available (is Steam running?)", UiTheme.ACCENT)
		return
	_set_busy("Creating a Steam lobby…")

func _quick() -> void:
	if _busy or _quick_pending:
		return
	ArcConfig.play_ms = Time.get_ticks_msec()
	_commit_name()
	if Party.active():
		# The party's host button: start Arcline for everyone in it.
		_host(1)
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
	_host(1, true)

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
	if _status_box != null:
		_status_box.visible = text != ""

func _on_session_ended(reason: String) -> void:
	if _quick_joining:
		_host_quick()
		return
	_set_status(reason, UiTheme.ACCENT)

## Hosting or welcomed: the welcome says which game the host plays.
func _go_to_game() -> void:
	set_process(false)
	ArcConfig.mark("game scene opens")
	var game := str(Net.welcome_state.get("game", "artillery")) if Net.is_client() else "artillery"
	var scene := GAME if game == "artillery" else Games.scene_for(game)
	if scene == "":
		scene = ARENA
	get_tree().change_scene_to_file.call_deferred(scene)

func _switch_to_shooter() -> void:
	if Party.active():
		# Opened from the party view to change the setup: back to the party.
		get_tree().change_scene_to_file.call_deferred(Party.START)
		return
	# "◂ ALL GAMES": the start screen, which focuses this game's card.
	Settings.save()
	get_tree().change_scene_to_file.call_deferred(Games.START)
