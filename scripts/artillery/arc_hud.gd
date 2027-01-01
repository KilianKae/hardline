class_name ArcHud
extends CanvasLayer
## Arcline's tactical HUD & overlay layer: symmetrical wind anemometer (top
## centre), dynamic match scoreboard (top left), combat feed chips (top right),
## framed world-space cannon nameplates, four-bay fire-control console (angle
## protractor, graduated power with previous-shot marker, tread fuel gauge,
## ordnance cards, radial chronometer, keycap footer), off-screen altitude
## trackers, the arsenal drawer (all 32 weapons), cinematic callouts, pass-the-pad screen, match podium & standings
## table, and pause menu.

const GOLD := Color("#ffd24a")
const ORANGE := Color("#ffb35a")
const AMBER := Color("#ffe08a")
const FEED_LIFE := 5.0

var game: Node
var _canvas: Canvas
var _pause: PanelContainer
var _pause_first: Button
var _pause_round: Label
var _gp: GamePause
var _heavy: Font
var _bold: Font
var _t := 0.0
var _feed: Array = []       # [text, color, born]
var _bigs: Array = []       # [text, color, born, life]
var _pops: Array = []       # [world pos, text, color, born, fall?, seat, total_dmg]
var _prev_aim := {}         # seat -> [angle, power]
var _banner := ""
var _banner_col := Color.WHITE
var _banner_until := 0.0
var _intro_born := -10.0
var _round_text := ""
var _round_col := Color.WHITE
var _round_sub := ""
var _round_born := -10.0
var _results: Array = []
var _results_born := -10.0
var _results_hidden := false
var _turn_born := -10.0
var _shell_born := -10.0
var _last_tick := -1
## The arsenal drawer: open, the cell under the cursor, and where the last
## frame drew the cells and the panel (for the mouse).
var arsenal_open := false
var arsenal_cursor := 0
var _cells: Array[Rect2] = []
var _drawer := Rect2()
var _stick_held := false

func _ready() -> void:
	layer = 10
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_canvas = Canvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_pause()

func blocks_input() -> bool:
	return (_pause != null and _pause.visible) or arsenal_open

func set_arsenal(open: bool) -> void:
	if open == arsenal_open:
		return
	arsenal_open = open
	_stick_held = false
	if open:
		_cells.clear()
		arsenal_cursor = clampi(int(game.aim()[2]), 0, ArcSim.Shell.size() - 1)
	Audio.flat("ui_click", -8.0)
	_sync_mouse()

func _sync_mouse() -> void:
	var show := (arsenal_open or (_pause != null and _pause.visible)) and not Pad.using_pad
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if show else Input.MOUSE_MODE_HIDDEN

func _move_cursor(dx: int, dy: int) -> void:
	var row := posmod(arsenal_cursor / ArcSim.CAT_SIZE + dy, ArcSim.CATEGORIES.size())
	var col := posmod(arsenal_cursor % ArcSim.CAT_SIZE + dx, ArcSim.CAT_SIZE)
	arsenal_cursor = row * ArcSim.CAT_SIZE + col
	Audio.flat("arc_tick", -18.0, 0.04, 1.2)

## Takes the weapon under the cursor and closes; an empty one stays shut in
## the rack (the "denied" sound).
func _equip() -> void:
	var c: ArcSim.Cannon = game.view.sim.cannon(game.my_seat())
	var stocked := c != null and c.ammo[arsenal_cursor] != 0
	game.pick_shell(arsenal_cursor)
	if stocked:
		set_arsenal(false)

## The arsenal's keys, pad buttons and mouse. True: the event was the arsenal's.
func arsenal_input(event: InputEvent) -> bool:
	if game == null or not game.my_turn():
		return false
	var key := event as InputEventKey
	var pad := event as InputEventJoypadButton
	if key != null and key.pressed:
		var k := key.physical_keycode
		if k in [KEY_TAB, KEY_R]:
			if not key.echo:
				set_arsenal(not arsenal_open)
			return true
		if not arsenal_open:
			return false
		match k:
			KEY_A, KEY_LEFT: _move_cursor(-1, 0)
			KEY_D, KEY_RIGHT: _move_cursor(1, 0)
			KEY_W, KEY_UP: _move_cursor(0, -1)
			KEY_S, KEY_DOWN: _move_cursor(0, 1)
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				if not key.echo:
					_equip()
			KEY_ESCAPE: set_arsenal(false)
		return true
	if pad != null and pad.pressed:
		if pad.button_index == JOY_BUTTON_Y:
			set_arsenal(not arsenal_open)
			return true
		if not arsenal_open or pad.button_index == JOY_BUTTON_START:
			return false
		match pad.button_index:
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_LEFT_SHOULDER: _move_cursor(-1, 0)
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_RIGHT_SHOULDER: _move_cursor(1, 0)
			JOY_BUTTON_DPAD_UP: _move_cursor(0, -1)
			JOY_BUTTON_DPAD_DOWN: _move_cursor(0, 1)
			JOY_BUTTON_A: _equip()
			JOY_BUTTON_B: set_arsenal(false)
		return true
	if not arsenal_open:
		return false
	var stick := event as InputEventJoypadMotion
	if stick != null and stick.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		if absf(stick.axis_value) > 0.6 and not _stick_held:
			_stick_held = true
			var d := int(signf(stick.axis_value))
			_move_cursor(d if stick.axis == JOY_AXIS_LEFT_X else 0, d if stick.axis == JOY_AXIS_LEFT_Y else 0)
		elif absf(stick.axis_value) < 0.3:
			_stick_held = false
		return true
	var mouse := event as InputEventMouse
	if mouse != null:
		for i in range(_cells.size()):
			if _cells[i].has_point(mouse.position):
				arsenal_cursor = i
		var b := event as InputEventMouseButton
		if b != null and b.pressed and b.button_index == MOUSE_BUTTON_LEFT:
			if _cells.any(func(r: Rect2) -> bool: return r.has_point(b.position)):
				_equip()
			elif not _drawer.has_point(b.position):
				set_arsenal(false)
		return true
	return false

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, _t])
	if _feed.size() > 5:
		_feed.pop_front()

func banner(text: String, col: Color, secs := 5.0) -> void:
	_banner = text
	_banner_col = col
	_banner_until = _t + secs

func drop_big(prefix: String) -> void:
	_bigs = _bigs.filter(func(b: Array) -> bool: return not str(b[0]).begins_with(prefix))

func big(text: String, col: Color, life := 1.3) -> void:
	_bigs.append([text, col, _t, life])
	if _bigs.size() > 2:
		_bigs.pop_front()

func pop_text(world: Vector2, text: String, col: Color, large := false) -> void:
	_pops.append([world, text, col, _t, large, -1, 0])

## Damage numbers: hits on the same cannon close together add up in one.
func pop_damage(seat: int, world: Vector2, dmg: int, fall: bool) -> void:
	for p: Array in _pops:
		if int(p[5]) == seat and _t - float(p[3]) < 0.6 and bool(p[4]) == fall:
			p[6] = int(p[6]) + dmg
			p[1] = ("FALL -%d" if fall else "-%d") % int(p[6])
			p[3] = _t - 0.05
			return
	var col := Color("#ffd24a") if not fall else Color("#ff9a5e")
	_pops.append([world, ("FALL -%d" if fall else "-%d") % dmg, col, _t, fall, seat, dmg])

func round_intro() -> void:
	_intro_born = _t
	_round_born = -10.0
	_results.clear()
	_prev_aim.clear()

func round_over(winner_id: int) -> void:
	var info: Dictionary = game.roster.get(winner_id, {})
	_round_born = _t
	_round_sub = ""
	if info.is_empty():
		_round_text = "NO CANNON STANDS"
		_round_col = UiTheme.MUTED
		return
	_round_col = Player.COLORS[clampi(int(info.color), 0, 7)]
	var seat: int = game.seat_of(winner_id)
	var look: ArcView.Look = game.view.looks.get(seat)
	var hp := look.hp if look != null else 0
	if game.is_you(winner_id):
		_round_text = "YOU TAKE THE ROUND!"
		_round_col = ArcHud.GOLD
		_round_sub = "Still standing with %d HP" % hp
	else:
		var nm: String = game.name_of(winner_id)
		_round_text = "%s TAKES THE ROUND" % nm.to_upper()
		_round_sub = "%s held on with only %d HP — razor close!" % [nm, hp] if hp <= 30 else "%s held on with %d HP" % [nm, hp]

func phase_changed(_old: int, now: int) -> void:
	if now == ArcServer.Phase.WARMUP:
		_results.clear()
		_prev_aim.clear()

func turn_started() -> void:
	_turn_born = _t
	_last_tick = -1

func shell_changed() -> void:
	_shell_born = _t

func shot_fired(seat: int, shell: int) -> void:
	if game == null or ArcSim.is_target_weapon(shell):
		return
	if game.barrels.has(seat):
		var a: Array = game.barrels[seat]
		if a.size() >= 2:
			_prev_aim[seat] = [float(a[0]), float(a[1])]

func show_results(rows: Array) -> void:
	_results = rows
	_results_born = _t
	_results_hidden = false
	_round_born = -10.0
	var mine: bool = not rows.is_empty() and game.local_ids.has(int(rows[0][0]))
	Audio.flat("arc_win" if mine else "arc_lose", -1.0)

func hide_results() -> void:
	_results_hidden = true

# --- Pause ------------------------------------------------------------------------------

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.theme = UiTheme.get_theme()
	var ps := UiTheme.box(Color(0.045, 0.05, 0.075, 0.96), Color("#7a4b32"), 16, 1, 26)
	ps.border_width_top = 3
	_pause.add_theme_stylebox_override("panel", ps)
	_pause.visible = false
	add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(368, 0)
	_pause.add_child(v)
	var eyebrow := UiTheme.bold("ARCLINE  ·  TACTICAL PAUSE", 12, ORANGE)
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(eyebrow)
	var title := UiTheme.label("PAUSED", 32, Color.WHITE)
	title.add_theme_font_override("font", _heavy)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_pause_round = UiTheme.bold("", 13, AMBER)
	_pause_round.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_pause_round)
	var note := UiTheme.label("The turn clock keeps running behind this menu.", 13, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.08)
	sep.custom_minimum_size.y = 1
	v.add_child(sep)
	_pause_first = _pause_button(v, "RESUME RANGE", toggle_pause, true)
	_pause_button(v, "INVITE STEAM FRIENDS", func() -> void: Net.invite_friends())
	_pause_button(v, Party.leave_label("LEAVE GAME"), func() -> void: game.leave_game())
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The turn clock keeps running behind this menu.",
		"countdown": false,
		"party_parent": v,
		"party_width": 368,
	})

func _pause_button(parent: Control, text: String, cb: Callable, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 44)
	if accent:
		var sn := UiTheme.box(Color("#b65327"), ORANGE, 8, 1, 10)
		sn.border_width_bottom = 3
		var sh := UiTheme.box(Color("#cf6332"), AMBER, 8, 2, 10)
		sh.border_width_bottom = 3
		b.add_theme_stylebox_override("normal", sn)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", UiTheme.box(Color("#8c3e1c"), ORANGE, 8, 2, 10))
		b.add_theme_stylebox_override("focus", UiTheme.box(Color.TRANSPARENT, AMBER, 8, 2, 10))
		b.add_theme_color_override("font_color", Color.WHITE)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Audio.flat("ui_hover", -18.0))
	parent.add_child(b)
	return b

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.paused = _pause.visible
	_sync_mouse()
	if _pause.visible:
		if _pause_round != null and game != null:
			_pause_round.text = "ROUND %d  ·  FIRST TO %d" % [maxi(1, int(game.round)), int(game.need)]
		if _gp != null:
			_gp.sync(true)
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()
	elif _gp != null:
		_gp.sync(false)

func _process(delta: float) -> void:
	_t += delta
	_feed = _feed.filter(func(f: Array) -> bool: return _t - float(f[2]) < FEED_LIFE)
	_bigs = _bigs.filter(func(b: Array) -> bool: return _t - float(b[2]) < float(b[3]))
	_pops = _pops.filter(func(p: Array) -> bool: return _t - float(p[3]) < 1.45)
	if game != null and game.my_turn() and game.turn_left <= 5.0 and game.turn_left > 0.0:
		var s := int(ceil(game.turn_left))
		if s != _last_tick:
			_last_tick = s
			Audio.flat("arc_tick", -6.0, 0.0, 1.0 if s > 1 else 1.3)
	if arsenal_open and not game.my_turn():
		set_arsenal(false)
	_canvas.queue_redraw()

# --- Immediate-mode tactical canvas -----------------------------------------------------

class Canvas extends Control:
	var hud: ArcHud
	var _avoid: Array = []
	var _used: Array = []

	func _text(t: String, at: Vector2, size_px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 5) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0 and col.a > 0.01:
			draw_string_outline(f, at, t, align, width, size_px, outline, Color(0, 0, 0, 0.88 * col.a))
		draw_string(f, at, t, align, width, size_px, col)

	func _panel(r: Rect2, alpha := 0.86, edge := Color(1, 1, 1, 0.11), radius := 11, border := 1) -> void:
		var sb := UiTheme.box(Color(0.04, 0.048, 0.072, alpha), edge, radius, border, 0)
		draw_style_box(sb, r)

	func _glass_card(r: Rect2, accent: Color, alpha := 0.88, radius := 12) -> void:
		_panel(r, alpha, Color(accent.r, accent.g, accent.b, 0.36 * clampf(alpha / 0.88, 0.0, 1.0)), radius, 1)
		# Top inner sheen & accent trim.
		draw_rect(Rect2(r.position.x + radius, r.position.y + 1, maxf(0.0, r.size.x - radius * 2.0), 2.0), Color(accent, 0.72 * alpha))

	func _pill(r: Rect2, bg: Color, edge: Color, radius := 6) -> void:
		draw_style_box(UiTheme.box(bg, edge, radius, 1, 0), r)

	func _diamond(c: Vector2, r: float, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0, -r),
			c + Vector2(r, 0),
			c + Vector2(0, r),
			c + Vector2(-r, 0),
		]), col)

	func _diamond_outline(c: Vector2, r: float, col: Color, w := 1.5) -> void:
		draw_polyline(PackedVector2Array([
			c + Vector2(0, -r),
			c + Vector2(r, 0),
			c + Vector2(0, r),
			c + Vector2(-r, 0),
			c + Vector2(0, -r),
		]), col, w, true)

	## A callout over the field: framed tactical banner with dual rules and glow.
	func _callout(t: String, y: float, size_px: int, col: Color, a: float, sub := "", sub_col := UiTheme.TEXT) -> void:
		if a <= 0.01:
			return
		var w := hud._heavy.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		if sub != "":
			w = maxf(w, hud._bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x)
		w += 96.0
		var h := size_px * 1.15 + 26.0 + (32.0 if sub != "" else 0.0)
		var lift := size_px * 0.94 + 14.0
		y = _free_y(w, h, y - lift) + lift
		var r := Rect2(size.x * 0.5 - w * 0.5, y - lift, w, h)
		_used.append(r)
		# Soft outer shadow plate.
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.35 * a), Color.TRANSPARENT, 16, 0, 0), r.grow(5.0))
		_panel(r, 0.94 * a, Color(col, 0.85 * a), 13, 2)
		draw_rect(Rect2(r.position.x + 16, r.position.y + 2, w - 32, 3), Color(col.lightened(0.2), a))
		draw_rect(Rect2(r.position.x + 36, r.end.y - 4, w - 72, 2), Color(col, 0.45 * a))
		_text(t, Vector2(0, y), size_px, Color(col.lightened(0.18), a), true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 8)
		if sub != "":
			_text(sub, Vector2(0, y + 32), 19, Color(sub_col, a), false, HORIZONTAL_ALIGNMENT_CENTER, size.x, 5)

	func _board_width(g: Node) -> float:
		var v: ArcView = g.view
		var pips_w := 240.0 + float(maxi(1, int(g.need))) * 15.0
		var status_extra := v.sim.heat > 1.01 or v.sim.tide < ArcSim.NO_TIDE
		return maxf(pips_w, 336.0 if status_extra else 292.0)

	func _find_avoid(g: Node) -> void:
		_avoid.clear()
		_used.clear()
		var v: ArcView = g.view
		var clock := v.play_clock()
		for c: ArcSim.Cannon in v.sim.cannons:
			var l: ArcView.Look = v.looks.get(c.seat)
			if not c.alive or l == null or l.dead:
				continue
			var cx_w: float = v.cannon_x(c.seat, clock) if v.has_method("cannon_x") else c.x
			var y := v.cannon_y(c.seat, clock)
			var tag: Vector2 = g.to_screen(Vector2(cx_w, y - 68.0))
			var body: Vector2 = g.to_screen(Vector2(cx_w, y))
			_avoid.append(Rect2(tag.x - 80.0, tag.y - 30.0, 160.0, body.y - tag.y + 48.0))
		for s: Array in v.shells:
			var p: Vector2 = g.to_screen(s[1] as Vector2)
			_avoid.append(Rect2(p - Vector2(32, 32), Vector2(64, 64)))
		_avoid.append(Rect2(16, 14, _board_width(g), 40 + v.sim.cannons.size() * 26))
		if not hud._feed.is_empty():
			_avoid.append(Rect2(size.x - 430, 88, 414, hud._feed.size() * 32 + 8))

	func _free_y(w: float, h: float, want: float) -> float:
		var lo := 88.0
		var hi := size.y - 156.0 - h
		var x := size.x * 0.5 - w * 0.5
		for k in range(0, 40):
			for sgn: float in ([-1.0, 1.0] if k > 0 else [1.0]):
				var top := want + sgn * k * 18.0
				if top < lo or top > hi:
					continue
				var r := Rect2(x, top, w, h).grow(6.0)
				var ok := true
				for b: Rect2 in _avoid + _used:
					if r.intersects(b):
						ok = false
						break
				if ok:
					return top
		return clampf(want, lo, maxf(lo, hi))

	func _draw() -> void:
		var g: Node = hud.game
		if g == null or g.view == null:
			return
		var sz := size
		var t := hud._t
		# Subtle heavy-ordnance impact flash overlay.
		if g.view.screen_flash > 0.005:
			draw_rect(Rect2(Vector2.ZERO, sz), Color(1.0, 0.94, 0.82, g.view.screen_flash * 0.45))

		_find_avoid(g)
		_plates(g)
		_wind(g, sz)
		_board(g)
		_turn_panel(g, sz)
		_markers(g, sz)
		_draw_pops(g, t)
		_draw_feed(sz, t)

		var by := sz.y * 0.31
		for b: Array in hud._bigs:
			var age := t - float(b[2])
			var life := float(b[3])
			var s := 1.0 + maxf(0.0, 0.18 - age) * 2.4
			var a := clampf(minf(age * 8.0, (life - age) * 3.0), 0.0, 1.0)
			_callout(str(b[0]), by, int(40 * s), b[1], a)
			by += 82.0

		if hud._banner != "" and t < hud._banner_until and not hud.arsenal_open:
			var bw := hud._bold.get_string_size(hud._banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 64.0
			var ba := clampf(minf(1.0, (hud._banner_until - t) * 2.0), 0.0, 1.0)
			var br := Rect2(sz.x * 0.5 - bw * 0.5, sz.y - 196, bw, 40)
			_glass_card(br, hud._banner_col, 0.9 * ba, 10)
			draw_rect(Rect2(br.position.x + 10, br.position.y + 10, 4, 20), Color(hud._banner_col, ba))
			_text(hud._banner, Vector2(0, br.position.y + 26), 18, Color(hud._banner_col.lightened(0.35), ba), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)

		if hud.arsenal_open and g.my_turn():
			_arsenal(g, sz)
		_cards(g, sz)

	# --- Damage popups & combat feed ----------------------------------------------------

	func _draw_pops(g: Node, t: float) -> void:
		for p: Array in hud._pops:
			var age := t - float(p[3])
			var pop := 1.0 + maxf(0.0, 0.14 - age) * 2.2
			var lift := (1.0 - pow(maxf(0.0, 1.0 - minf(1.0, age / 1.45)), 2.2)) * 56.0
			var at: Vector2 = g.to_screen(p[0]) + Vector2(0, -lift)
			var a := clampf(1.7 - age * 1.25, 0.0, 1.0)
			var col: Color = p[2]
			var heavy_hit := int(p[6]) >= 45
			var base_sz := 30 if (bool(p[4]) or heavy_hit) else 25
			var sz_px := int(round(base_sz * pop))
			var txt := str(p[1]) + ("!" if heavy_hit else "")
			_text(txt, at + Vector2(-75, 0), sz_px, Color(col.lightened(0.15 if heavy_hit else 0.0), a), true, HORIZONTAL_ALIGNMENT_CENTER, 150.0, 7)

	func _draw_feed(sz: Vector2, t: float) -> void:
		var fy := 94.0
		for f: Array in hud._feed:
			var age := t - float(f[2])
			var slide := (1.0 - clampf(age / 0.16, 0.0, 1.0))
			var a := clampf(minf(age * 10.0, (ArcHud.FEED_LIFE - age) * 2.0), 0.0, 1.0)
			var txt := str(f[0])
			var col: Color = f[1]
			var fw := hud._bold.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 30.0
			var rx := sz.x - 16.0 - fw + slide * 28.0
			var r := Rect2(rx, fy, fw, 27)
			_panel(r, 0.85 * a, Color(col, 0.35 * a), 7, 1)
			draw_rect(Rect2(r.end.x - 4, r.position.y + 4, 3, r.size.y - 8), Color(col, a))
			_text(txt, Vector2(r.position.x + 12, fy + 19), 15, Color(col.lightened(0.28), a), false, HORIZONTAL_ALIGNMENT_LEFT, fw - 22.0, 4)
			fy += 32.0

	# --- Framed world-space cannon nameplates -------------------------------------------

	func _plates(g: Node) -> void:
		var v: ArcView = g.view
		var clock := v.play_clock()
		for c in v.sim.cannons:
			var l: ArcView.Look = v.looks.get(c.seat)
			if l == null:
				continue
			var cx_w: float = v.cannon_x(c.seat, clock) if v.has_method("cannon_x") else c.x
			var at: Vector2 = g.to_screen(Vector2(cx_w, v.cannon_y(c.seat, clock) - 68.0))
			var col: Color = g.seat_color(c.seat)
			var nm: String = g.seat_name(c.seat)
			if bool(g.seat_info(c.seat).get("bot", false)):
				nm += "  (bot)"
			if l.dead:
				_text(nm, at + Vector2(-60, 4), 12, Color(UiTheme.MUTED, 0.42), false, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 3)
				continue
			var on := c.seat == v.active
			var you: bool = g.is_local_seat(c.seat) and not g.hotseat()
			var show_hp := on or l.hp < 100
			var hp_str := "  %d" % l.hp if show_hp else ""
			var nw := hud._bold.get_string_size(nm + hp_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var pw := clampf(nw + 24.0, 68.0, 200.0)
			var ph := 27.0
			var pr := Rect2(at.x - pw * 0.5, at.y - 16.0, pw, ph)
			_panel(pr, 0.84 if on else 0.74, Color(col, 0.75 if on else 0.28), 6, 2 if on else 1)
			# Team color left stripe.
			draw_rect(Rect2(pr.position.x + 2, pr.position.y + 3, 3, ph - 10), col)
			var label_col := Color.WHITE if (you or on) else col.lightened(0.32)
			if show_hp:
				_text(nm, Vector2(pr.position.x + 9, pr.position.y + 15), 13, label_col, false, HORIZONTAL_ALIGNMENT_LEFT, pw - 36.0, 3)
				var f_hp := clampf(l.hp / 100.0, 0.0, 1.0)
				var hcol := UiTheme.HP_GOOD if f_hp > 0.55 else (UiTheme.HP_WARN if f_hp > 0.28 else UiTheme.HP_LOW)
				_text(str(l.hp), Vector2(pr.position.x + 6, pr.position.y + 15), 12, hcol.lightened(0.15), false, HORIZONTAL_ALIGNMENT_RIGHT, pw - 12.0, 3)
			else:
				_text(nm, Vector2(pr.position.x + 6, pr.position.y + 15), 13, label_col, false, HORIZONTAL_ALIGNMENT_CENTER, pw - 10.0, 3)
			# Integrated recessed HP bar along bottom of pill.
			var br := Rect2(pr.position.x + 4, pr.end.y - 6, pw - 8.0, 3.5)
			draw_rect(br, Color(0, 0, 0, 0.65))
			var f := clampf(l.hp / 100.0, 0.0, 1.0)
			var hc := UiTheme.HP_GOOD if f > 0.55 else (UiTheme.HP_WARN if f > 0.28 else UiTheme.HP_LOW)
			draw_rect(Rect2(br.position, Vector2(br.size.x * f, br.size.y)), hc.lerp(Color.WHITE, l.hurt * 0.7))

			if on:
				var bob := sin(hud._t * 6.5) * 3.5
				var tip := Vector2(at.x, pr.position.y - 5.0 + bob)
				draw_colored_polygon(PackedVector2Array([tip + Vector2(-8, -10), tip + Vector2(8, -10), tip]), col.lightened(0.15))
				draw_polyline(PackedVector2Array([tip + Vector2(-8, -10), tip + Vector2(8, -10), tip, tip + Vector2(-8, -10)]), Color(0, 0, 0, 0.7), 1.6, true)

	# --- Symmetrical top-center wind anemometer -----------------------------------------

	func _wind(g: Node, sz: Vector2) -> void:
		var w: float = g.wind
		var cx := sz.x * 0.5
		var r := Rect2(cx - 170.0, 14.0, 340.0, 62.0)
		var strength := clampf(absf(w) / ArcSim.WIND_MAX, 0.0, 1.0)
		var col := Color("#8ee2ff").lerp(Color("#ffd26a"), clampf(strength * 1.6, 0.0, 1.0)).lerp(Color("#ff7b4a"), clampf((strength - 0.55) * 2.2, 0.0, 1.0))
		_glass_card(r, col if absf(w) >= 0.5 else Color("#7aa2c4"), 0.90, 12)

		_text("ANEMOMETER  ·  WIND", Vector2(r.position.x + 14, r.position.y + 21), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
		var dir := signf(w)
		var val := roundi(absf(w))
		var badge := "CALM"
		if val > 0:
			badge = ("◄ %d" if dir < 0.0 else "%d ►") % val
			if val >= 8:
				badge = ("GALE  " + badge) if dir > 0.0 else (badge + "  GALE")
		_text(badge, Vector2(r.position.x + 14, r.position.y + 23), 16, col, true, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 28.0, 4)

		# Bidirectional scale (-10 .. 0 .. +10).
		var span := 142.0
		var gy := r.position.y + 44.0
		var track := Rect2(cx - span, gy - 5.0, span * 2.0, 10.0)
		_pill(track, Color(0.015, 0.02, 0.035, 0.8), Color(1, 1, 1, 0.12), 5)
		for tick: int in [-10, -8, -6, -4, -2, 2, 4, 6, 8, 10]:
			var tx := cx + (float(tick) / ArcSim.WIND_MAX) * span
			var major: bool = absi(tick) == 10 or absi(tick) == 5
			draw_line(Vector2(tx, gy - (6.5 if major else 4.5)), Vector2(tx, gy + (6.5 if major else 4.5)), Color(1, 1, 1, 0.18), 1.0)

		if absf(w) >= 0.5:
			var blen := span * strength
			var bx := cx if dir > 0.0 else cx - blen
			draw_style_box(UiTheme.box(Color(col, 0.85), Color(col.lightened(0.3), 0.9), 4, 1, 0), Rect2(bx, gy - 4.0, maxf(4.0, blen), 8.0))
			var tip := Vector2(cx + blen * dir, gy)
			draw_colored_polygon(PackedVector2Array([
				tip + Vector2(8.0 * dir, 0),
				tip + Vector2(-2.0 * dir, -7.0),
				tip + Vector2(-2.0 * dir, 7.0),
			]), col.lightened(0.2))
			# Streaming chevrons along the wind vector.
			var n := 2 + int(strength * 3.0)
			for k in range(n):
				var ph := fposmod(hud._t * (0.55 + strength * 0.95) + k / float(n), 1.0)
				var px := cx + (ph - 0.5) * (span * 1.8) * dir
				var ca := sin(ph * PI) * (0.35 + 0.45 * strength)
				var ct := Vector2(px, gy)
				draw_polyline(PackedVector2Array([ct + Vector2(-4.0 * dir, -3.5), ct, ct + Vector2(-4.0 * dir, 3.5)]), Color(Color.WHITE, ca), 1.6, true)

		# Center zero fiducial.
		draw_line(Vector2(cx, gy - 9.0), Vector2(cx, gy + 9.0), Color(1, 1, 1, 0.7), 2.0)

	# --- Top-left tactical match scoreboard ---------------------------------------------

	func _board(g: Node) -> void:
		var v: ArcView = g.view
		var seats: Array = []
		for c in v.sim.cannons:
			seats.append(c.seat)
		if seats.is_empty():
			return
		var x := 16.0
		var y := 14.0
		var row_h := 26.0
		var bw_panel := _board_width(g)
		var r := Rect2(x, y, bw_panel, 38.0 + seats.size() * row_h)
		_glass_card(r, ArcHud.ORANGE, 0.90, 12)

		_text("ROUND %d  ·  FIRST TO %d" % [maxi(1, int(g.round)), int(g.need)], Vector2(x + 14, y + 22), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
		if v.sim.tide < ArcSim.NO_TIDE:
			var pr := Rect2(r.end.x - 84, y + 7, 72, 19)
			_pill(pr, Color(0.12, 0.48, 0.75, 0.35), Color("#6fd2ff", 0.75), 5)
			_text("FLOOD", Vector2(pr.position.x, pr.position.y + 14), 11, Color("#8ce0ff"), true, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 3)
		elif v.sim.heat > 1.01:
			var pr := Rect2(r.end.x - 96, y + 7, 84, 19)
			_pill(pr, Color(1.0, 0.55, 0.2, 0.22), Color(ArcHud.ORANGE, 0.7), 5)
			_text("×%.2f DMG" % v.sim.heat, Vector2(pr.position.x, pr.position.y + 14), 11, ArcHud.AMBER, true, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 3)

		draw_line(Vector2(x + 10, y + 31), Vector2(r.end.x - 10, y + 31), Color(1, 1, 1, 0.08), 1.0)

		var yy := y + 34.0
		for seat: int in seats:
			var l: ArcView.Look = v.looks.get(seat)
			var info: Dictionary = g.seat_info(seat)
			var col: Color = g.seat_color(seat)
			var dead := l != null and l.dead
			var on := seat == v.active
			var you: bool = g.is_local_seat(seat) and not g.hotseat()
			if on:
				var hr := Rect2(x + 5, yy + 1, r.size.x - 10, row_h - 2)
				_pill(hr, Color(col.r, col.g, col.b, 0.18), Color(col, 0.42), 6)
				draw_rect(Rect2(hr.position.x + 1, hr.position.y + 3, 3, hr.size.y - 6), col)

			# Swatch badge.
			var sw := Rect2(x + 14, yy + 7, 11, 11)
			draw_style_box(UiTheme.box(col if not dead else col.darkened(0.62), Color(1, 1, 1, 0.35 if not dead else 0.1), 3, 1, 0), sw)

			var nm: String = g.seat_name(seat)
			var ncol := Color.WHITE if (you and not dead) else (UiTheme.TEXT if not dead else UiTheme.MUTED)
			var is_bot := bool(info.get("bot", false))
			_text(nm, Vector2(x + 31, yy + 18), 14, ncol, false, HORIZONTAL_ALIGNMENT_LEFT, 74.0 if is_bot else 102.0, 3)
			if is_bot:
				_text("BOT", Vector2(x + 106, yy + 17), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, 27.0, 3)

			var hp := l.hp if l != null else 0
			var hbar := Rect2(x + 138, yy + 9, 54.0, 7.0)
			if not dead:
				draw_rect(hbar.grow(1.0), Color(0, 0, 0, 0.6))
				var f := clampf(hp / 100.0, 0.0, 1.0)
				var hc := UiTheme.HP_GOOD if f > 0.55 else (UiTheme.HP_WARN if f > 0.28 else UiTheme.HP_LOW)
				draw_rect(Rect2(hbar.position, Vector2(hbar.size.x * f, hbar.size.y)), hc.lerp(Color.WHITE, (l.hurt if l != null else 0.0) * 0.6))
				draw_rect(Rect2(hbar.position, Vector2(hbar.size.x * f, 2.0)), Color(1, 1, 1, 0.22))
				_text(str(hp), Vector2(x + 195, yy + 18), 12, UiTheme.TEXT if hp == 100 else hc.lightened(0.18), false, HORIZONTAL_ALIGNMENT_RIGHT, 28.0, 3)
			else:
				var out_r := Rect2(x + 146, yy + 5, 44, 15)
				_pill(out_r, Color(1.0, 0.25, 0.2, 0.16), Color(UiTheme.ACCENT, 0.45), 4)
				_text("OUT", Vector2(out_r.position.x, out_r.position.y + 12), 10, UiTheme.ACCENT, false, HORIZONTAL_ALIGNMENT_CENTER, out_r.size.x, 2)

			var wins := int(info.get("wins", 0))
			for k in range(int(g.need)):
				var pc := Vector2(x + 238.0 + k * 15.0, yy + 12.5)
				if k < wins:
					_diamond(pc, 5.2, ArcHud.GOLD)
					_diamond_outline(pc, 5.2, Color(1, 1, 1, 0.55), 1.0)
				else:
					_diamond_outline(pc, 4.4, Color(1, 1, 1, 0.25), 1.3)
			yy += row_h

	# --- Bottom-center four-bay tactical fire-control deck ------------------------------

	func _turn_panel(g: Node, sz: Vector2) -> void:
		# Active flight pill while ordnance is airborne.
		if not g._shot.is_empty():
			var sseat := int(g._shot.get("seat", -1))
			var scol: Color = g.seat_color(sseat) if sseat >= 0 else ArcHud.ORANGE
			var sname: String = g.seat_name(sseat).to_upper() if sseat >= 0 else "VOLLEY"
			var sh_idx := clampi(int(g._shot.get("shell", 0)), 0, ArcSim.SHELL_NAMES.size() - 1)
			var txt := "VOLLEY IN FLIGHT" if g._shot.has("volley") else "%s  ·  %s IN FLIGHT" % [sname, ArcSim.SHELL_NAMES[sh_idx]]
			var fw := maxf(300.0, hud._heavy.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 64.0)
			var fr := Rect2(sz.x * 0.5 - fw * 0.5, sz.y - 62.0, fw, 42.0)
			_glass_card(fr, scol, 0.86, 11)
			_icon(sh_idx, Vector2(fr.position.x + 24, fr.get_center().y), 1.0)
			_text(txt, Vector2(fr.position.x + 42, fr.position.y + 27), 17, scol.lightened(0.28), true, HORIZONTAL_ALIGNMENT_LEFT, fw - 56.0, 5)
			return

		var seat: int = g.my_seat()
		if g.phase != ArcServer.Phase.AIM or seat < 0:
			return

		var col: Color = g.seat_color(seat)
		var nm: String = g.seat_name(seat)
		var left: float = g.turn_left
		var since := hud._t - hud._turn_born

		if not g.my_turn():
			var sr := Rect2(sz.x * 0.5 - 220.0, sz.y - 72.0, 440.0, 52.0)
			_glass_card(sr, col, 0.88, 12)
			draw_rect(Rect2(sr.position.x + 12, sr.position.y + 12, 4, 28), col)
			var who := "YOUR SHOT IS LOCKED" if g.is_local_seat(seat) and not g.hotseat() else "%s IS AIMING…" % nm.to_upper()
			_text(who, Vector2(sr.position.x + 26, sr.position.y + 25), 17, col.lightened(0.25), true)
			var watch_aim: Array = g.aim()
			var wang := float(watch_aim[0])
			var welev := wang if wang <= 90.0 else 180.0 - wang
			_text("ELEV %d°  ·  PWR %d" % [roundi(welev), roundi(float(watch_aim[1]))], Vector2(sr.position.x + 26, sr.position.y + 43), 12, UiTheme.MUTED, false)
			var cc_s := Vector2(sr.end.x - 32.0, sr.get_center().y)
			var tf_s := clampf(left / maxf(1.0, float(g.timer)), 0.0, 1.0)
			var tc_s := UiTheme.TEXT if left > 5.0 else UiTheme.ACCENT
			draw_arc(cc_s, 17.0, 0, TAU, 28, Color(0, 0, 0, 0.55), 4.0, true)
			draw_arc(cc_s, 17.0, -PI * 0.5, -PI * 0.5 + TAU * tf_s, 28, tc_s, 3.2, true)
			_text("%d" % ceili(left), cc_s + Vector2(-20, 6), 16, tc_s, true, HORIZONTAL_ALIGNMENT_CENTER, 40.0, 4)
			return

		var my_s: int = g.my_seat()
		var c: ArcSim.Cannon = g.view.sim.cannon(my_s)
		if c == null:
			return
		var aim: Array = g.aim()
		var ang := float(aim[0])
		var elev := ang if ang <= 90.0 else 180.0 - ang
		var face := "▶" if ang < 89.5 else ("◀" if ang > 90.5 else "▲")
		var fine: bool = g.has_method("_fine") and bool(g._fine())
		var prev: Array = hud._prev_aim.get(my_s, [])

		var w := 816.0
		var h := 102.0
		var r := Rect2(sz.x * 0.5 - w * 0.5, sz.y - 138.0, w, h)
		# Soft drop shadow + main console body.
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.38), Color.TRANSPARENT, 16, 0, 0), r.grow(4.0))
		_glass_card(r, col, 0.91, 14)

		# Docked top Turn Status Tab.
		var pop := clampf(1.0 - since / 0.5, 0.0, 1.0)
		var title := "YOUR TURN" if not g.hotseat() else "%s'S TURN" % g.seat_name(my_s).to_upper()
		var tab_w := maxf(216.0, hud._heavy.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + (108.0 if fine else 46.0))
		var tab := Rect2(sz.x * 0.5 - tab_w * 0.5, r.position.y - 15.0 - pop * 3.0, tab_w, 26.0)
		_pill(tab, Color(0.05, 0.06, 0.09, 0.96), Color(col, 0.85), 8)
		draw_rect(Rect2(tab.position.x + 10, tab.position.y + 7, 8, 12), col)
		if fine:
			_text(title, Vector2(tab.position.x + 26, tab.position.y + 19), 16, col.lightened(0.32), true)
			var fp := Rect2(tab.end.x - 74, tab.position.y + 4, 64, 18)
			_pill(fp, Color(1.0, 0.78, 0.25, 0.22), ArcHud.GOLD, 5)
			_text("FINE", Vector2(fp.position.x, fp.position.y + 14), 11, ArcHud.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, fp.size.x, 3)
		else:
			_text(title, Vector2(tab.position.x + 8, tab.position.y + 19), 16, col.lightened(0.32), true, HORIZONTAL_ALIGNMENT_CENTER, tab_w - 8.0, 5)

		var y := r.position.y
		# Instrument bay dividers.
		for dx: float in [180.0, 404.0, 718.0]:
			draw_line(Vector2(r.position.x + dx, y + 14.0), Vector2(r.position.x + dx, r.end.y - 14.0), Color(1, 1, 1, 0.08), 1.0)

		var sh := clampi(int(aim[2]), 0, ArcSim.Shell.size() - 1)
		var is_tgt := ArcSim.is_target_weapon(sh)
		var is_glob := ArcSim.is_global_weapon(sh)

		# --- Bay 1: Elevation Protractor & Digital Readout (0..180px) ---
		var bx1 := r.position.x + 16.0
		var sweeps := sh in [ArcSim.Shell.AIRSTRIKE, ArcSim.Shell.CARPET, ArcSim.Shell.METEORS]
		_text("TILT" if sh == ArcSim.Shell.GIRDER else ("SWEEP" if sweeps else ("STRIKE" if is_tgt else "ELEVATION")), Vector2(bx1, y + 24), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
		if not prev.is_empty() and not is_tgt:
			var pa := float(prev[0])
			var pe := pa if pa <= 90.0 else 180.0 - pa
			_text("LAST %d°" % roundi(pe), Vector2(bx1, y + 24), 10, Color(ArcHud.AMBER, 0.75), false, HORIZONTAL_ALIGNMENT_RIGHT, 150.0, 2)

		# Mini semi-circular protractor dial.
		var dc := Vector2(bx1 + 26.0, y + 66.0)
		var dr := 22.0
		draw_arc(dc, dr, PI, TAU, 24, Color(1, 1, 1, 0.14), 3.0, true)
		draw_line(dc + Vector2(-dr - 3, 0), dc + Vector2(dr + 3, 0), Color(1, 1, 1, 0.22), 1.5)
		draw_line(dc + Vector2(0, -dr - 2), dc + Vector2(0, -dr + 3), Color(1, 1, 1, 0.25), 1.2)
		if not prev.is_empty() and not is_tgt:
			var prad := deg_to_rad(float(prev[0]))
			var pdir := Vector2(cos(prad), -sin(prad))
			draw_line(dc, dc + pdir * dr, Color(ArcHud.GOLD, 0.45), 2.0, true)
		var tilt := roundi(clampf((90.0 - ang) * 0.42, -32.0, 32.0))
		var arad := deg_to_rad(ang)
		if sh == ArcSim.Shell.GIRDER:
			arad = deg_to_rad(-tilt)
		elif sweeps:
			arad = 0.0 if ang <= 90.0 else PI
		elif is_tgt:
			arad = -PI * 0.5
		var adir := Vector2(cos(arad), -sin(arad))
		draw_line(dc, dc + adir * (dr + 1.0), col.lightened(0.3), 3.0, true)
		draw_circle(dc, 3.2, Color.WHITE)

		if sh == ArcSim.Shell.GIRDER:
			_text("%d°" % -tilt, Vector2(bx1 + 58.0, y + 62.0), 30, Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 6)
		elif sweeps or is_tgt:
			_text(("EAST" if ang <= 90.0 else "WEST") if sweeps else "DOWN", Vector2(bx1 + 58.0, y + 60.0), 24, Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 6)
		else:
			_text("%d°" % roundi(elev), Vector2(bx1 + 58.0, y + 62.0), 30, Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 6)
			_text(face, Vector2(bx1 + 132.0, y + 59.0), 18, col.lightened(0.32), false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 4)
		_text("RAMPART" if sh == ArcSim.Shell.GIRDER else ("FROM THE SKY" if is_tgt or is_glob else "BARREL ARC"), Vector2(bx1 + 58.0, y + 84.0), 10, UiTheme.DIM, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 2)

		# --- Bay 2: Charge Power & Tread Fuel (180..404px) ---
		var bx2 := r.position.x + 196.0
		var pw := float(aim[1])
		_text("TARGET" if is_tgt else ("MAP-WIDE" if is_glob else "POWER"), Vector2(bx2, y + 24), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
		if not prev.is_empty() and not is_tgt and not is_glob:
			_text("LAST %d" % roundi(float(prev[1])), Vector2(bx2, y + 24), 10, Color(ArcHud.AMBER, 0.78), false, HORIZONTAL_ALIGNMENT_RIGHT, 194.0, 2)

		_text("ALL" if is_glob else "%d" % roundi(pw), Vector2(bx2, y + 60.0), 24 if is_glob else 30, ArcHud.GOLD if is_glob else Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, 58.0, 6)
		var pbar := Rect2(bx2 + 58.0, y + 38.0, 134.0, 16.0)
		_pill(pbar, Color(0.015, 0.02, 0.035, 0.85), Color(1, 1, 1, 0.16), 4)
		var pfill := 1.0 if is_glob else clampf(pw / 100.0, 0.0, 1.0)
		if is_tgt:
			var tx_p := pbar.position.x + 3.0 + (pbar.size.x - 6.0) * pfill
			draw_line(Vector2(tx_p, pbar.position.y + 1), Vector2(tx_p, pbar.end.y - 1), ArcHud.GOLD, 3.0)
		elif pfill > 0.005:
			var fw_p := maxf(4.0, (pbar.size.x - 2.0) * pfill)
			draw_style_box(UiTheme.box(ArcHud.GOLD if is_glob else col, col.lightened(0.28), 3, 0, 0), Rect2(pbar.position.x + 1, pbar.position.y + 1, fw_p, pbar.size.y - 2))
			draw_rect(Rect2(pbar.position.x + 1, pbar.position.y + 1, fw_p, 3.0), Color(1, 1, 1, 0.25))
		for q: float in [0.25, 0.5, 0.75]:
			var qx: float = pbar.position.x + pbar.size.x * q
			draw_line(Vector2(qx, pbar.position.y + 1), Vector2(qx, pbar.end.y - 1), Color(0, 0, 0, 0.45), 1.0)
		# Previous-shot power ghost marker on the bar.
		if not prev.is_empty() and not is_tgt and not is_glob:
			var px := pbar.position.x + pbar.size.x * clampf(float(prev[1]) / 100.0, 0.0, 1.0)
			draw_line(Vector2(px, pbar.position.y - 3), Vector2(px, pbar.end.y + 3), ArcHud.GOLD, 2.0)
			draw_colored_polygon(PackedVector2Array([Vector2(px - 4, pbar.position.y - 4), Vector2(px + 4, pbar.position.y - 4), Vector2(px, pbar.position.y + 1)]), ArcHud.GOLD)

		# Tread movement fuel gauge.
		var fuel_f := clampf(c.fuel / maxf(1.0, ArcSim.MOVE_FUEL), 0.0, 1.0)
		_text("TREAD", Vector2(bx2, y + 85.0), 10, UiTheme.DIM, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 2)
		var fbar := Rect2(bx2 + 58.0, y + 77.0, 134.0, 7.0)
		_pill(fbar, Color(0.015, 0.02, 0.035, 0.8), Color(1, 1, 1, 0.12), 3)
		if fuel_f > 0.01:
			var fcol := Color("#5cd6ff") if fuel_f > 0.25 else Color("#ffb35a")
			draw_rect(Rect2(fbar.position.x + 1, fbar.position.y + 1, (fbar.size.x - 2.0) * fuel_f, fbar.size.y - 2.0), fcol)

		# --- Bay 3: Ordnance Selector Cards & Info Strip (404..718px) ---
		var bx3 := r.position.x + 416.0
		var n_shells := ArcSim.Shell.size()
		if n_shells <= 4:
			var slot_w := 65.0
			var slot_gap := 8.0
			for k in range(n_shells):
				var cell := Rect2(bx3 + k * (slot_w + slot_gap), y + 12.0, slot_w, 56.0)
				var have: int = c.ammo[k] if k < c.ammo.size() else 0
				var on := k == sh
				var pulse := clampf(1.0 - (hud._t - hud._shell_born) * 3.5, 0.0, 1.0) if on else 0.0
				var cbg := Color(col.r, col.g, col.b, 0.24 + pulse * 0.25) if on else Color(1, 1, 1, 0.035 if have != 0 else 0.015)
				var cedge := col.lightened(0.25) if on else Color(1, 1, 1, 0.12 if have != 0 else 0.05)
				draw_style_box(UiTheme.box(cbg, cedge, 8, 2 if on else 1, 0), cell.grow(pulse * 2.5))
				if not Pad.using_pad:
					_text(str(k + 1), Vector2(cell.position.x + 6, cell.position.y + 13), 10, col.lightened(0.35) if on else UiTheme.DIM, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 2)
				_icon(k, cell.get_center() + Vector2(0, -5), 1.0 if have != 0 else 0.25)
				var am_txt := "∞" if have < 0 else ("×%d" % have if have > 0 else "0")
				var am_col := Color.WHITE if (on and have != 0) else (ArcHud.AMBER if have > 0 else (UiTheme.TEXT if have < 0 else Color(UiTheme.ACCENT, 0.6)))
				_text(am_txt, Vector2(cell.position.x, cell.end.y - 5), 12, am_col, false, HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 3)
		else:
			# Multi-category arsenal (4 categories x 8 weapons): category header + 8 compact slots.
			var cat_sz := 8
			var cat := sh / cat_sz
			var n_cats := ceili(n_shells / float(cat_sz))
			var cat_title: String = ArcSim.CATEGORIES[cat]
			_text("Y  ALL 32" if Pad.using_pad else "TAB  ALL 32", Vector2(bx3, y + 20), 10, ArcHud.GOLD, false, HORIZONTAL_ALIGNMENT_RIGHT, 210.0, 2)
			_text(cat_title, Vector2(bx3, y + 20), 10, ArcHud.AMBER, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 2)
			for ci in range(n_cats):
				var dot_r := Rect2(bx3 + 290.0 - (n_cats - ci) * 18.0, y + 12.0, 14.0, 6.0)
				_pill(dot_r, col.lightened(0.2) if ci == cat else Color(1, 1, 1, 0.14), Color.TRANSPARENT, 3)
			var base_k := cat * cat_sz
			var sw := 33.5
			var sgap := 3.2
			for j in range(mini(cat_sz, n_shells - base_k)):
				var k := base_k + j
				var cell := Rect2(bx3 + j * (sw + sgap), y + 24.0, sw, 46.0)
				var have: int = c.ammo[k] if k < c.ammo.size() else 0
				var on := k == sh
				var sup := ArcSim.is_superweapon(k)
				var pulse := clampf(1.0 - (hud._t - hud._shell_born) * 3.5, 0.0, 1.0) if on else 0.0
				var cbg := Color(col.r, col.g, col.b, 0.28 + pulse * 0.24) if on else Color(1, 1, 1, 0.04 if have != 0 else 0.015)
				var cedge := (ArcHud.GOLD if sup else col.lightened(0.28)) if on else (Color(ArcHud.GOLD, 0.35) if (sup and have != 0) else Color(1, 1, 1, 0.11 if have != 0 else 0.05))
				draw_style_box(UiTheme.box(cbg, cedge, 6, 2 if on else 1, 0), cell.grow(pulse * 2.0))
				_icon(k, cell.get_center() + Vector2(0, -5), 1.0 if have != 0 else 0.25)
				var am_txt := "∞" if have < 0 else (str(have) if have > 0 else "·")
				var am_col := Color.WHITE if (on and have != 0) else (ArcHud.AMBER if have > 0 else UiTheme.DIM)
				_text(am_txt, Vector2(cell.position.x, cell.end.y - 4), 10, am_col, false, HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 2)

		var sname_str: String = ArcSim.SHELL_NAMES[sh] if sh < ArcSim.SHELL_NAMES.size() else "SHELL"
		var shelp_str: String = ArcSim.SHELL_HELP[sh] if sh < ArcSim.SHELL_HELP.size() else ""
		var nw_sh := hud._bold.get_string_size(sname_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		_text(sname_str, Vector2(bx3, y + 87.0), 12, col.lightened(0.35), false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
		_text(_fit("·  " + shelp_str.trim_prefix("Mark a spot: "), 11, 286.0 - nw_sh), Vector2(bx3 + nw_sh + 7.0, y + 87.0), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, 286.0 - nw_sh, 3)

		# --- Bay 4: Turn Chronometer (718..816px) ---
		var cc := Vector2(r.end.x - 49.0, y + 45.0)
		var tf := clampf(left / maxf(1.0, float(g.timer)), 0.0, 1.0)
		var urgent := left <= 5.0
		var tc := Color.WHITE if not urgent else UiTheme.ACCENT.lightened(0.15 + 0.15 * sin(hud._t * 14.0))
		if urgent:
			draw_circle(cc, 31.0, Color(UiTheme.ACCENT, 0.14 + 0.08 * sin(hud._t * 14.0)))
		draw_circle(cc, 26.0, Color(0.015, 0.02, 0.035, 0.72))
		draw_arc(cc, 26.0, 0, TAU, 40, Color(1, 1, 1, 0.12), 5.0, true)
		draw_arc(cc, 26.0, -PI * 0.5, -PI * 0.5 + TAU * tf, 40, tc if urgent else col.lightened(0.2), 4.5, true)
		_text("%d" % ceili(left), cc + Vector2(-28, 9), 24, tc, true, HORIZONTAL_ALIGNMENT_CENTER, 56.0, 5)
		_text("CLOCK", Vector2(cc.x - 32, y + 87.0), 10, UiTheme.ACCENT if urgent else UiTheme.DIM, false, HORIZONTAL_ALIGNMENT_CENTER, 64.0, 2)

		# --- Clean Keycap Hint Strip at bottom screen edge ---
		var hints: Array = [
			["L-STICK", "Target" if is_tgt else "Aim / Power"], ["R-STICK", "Move"], ["LT", "Fine"], ["LB/RB", "Weapon"], ["Y", "Arsenal"], ["A", "Fire"]
		] if Pad.using_pad else [
			["A/D", "Target" if is_tgt else "Aim"], ["W/S", "Tilt" if sh == ArcSim.Shell.GIRDER else ("Sweep" if is_tgt else "Power")],
			["Z/X", "Move"], ["SHIFT", "Fine"], ["Q/E", "Weapon"], ["TAB", "Arsenal"], ["SPACE", "Fire"]
		]
		if is_tgt and not sweeps and sh != ArcSim.Shell.GIRDER and not Pad.using_pad:
			hints.remove_at(1)
		_draw_hint_strip(hints, Vector2(sz.x * 0.5, sz.y - 17.0), col)

	## The drawer over the console: four rows of eight, what each has left, and
	## what the one under the cursor does.
	func _arsenal(g: Node, sz: Vector2) -> void:
		var seat: int = g.my_seat()
		var c: ArcSim.Cannon = g.view.sim.cannon(seat)
		if c == null:
			return
		var col: Color = g.seat_color(seat)
		const CW := 92.0
		const CH := 66.0
		const GAP := 6.0
		var w := 176.0 + ArcSim.CAT_SIZE * (CW + GAP) + 14.0
		var h := 54.0 + ArcSim.CATEGORIES.size() * (CH + GAP) + 74.0
		var r := Rect2(sz.x * 0.5 - w * 0.5, sz.y - 164.0 - h, w, h)
		hud._drawer = r
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.38), Color.TRANSPARENT, 16, 0, 0), r.grow(5.0))
		_glass_card(r, col, 0.97, 14)
		_text("ARSENAL", r.position + Vector2(20, 34), 22, col.lightened(0.3), true)
		var how := "STICK  Browse    A  Take    B  Close" if Pad.using_pad else "WASD / MOUSE  Browse    SPACE / CLICK  Take    TAB  Close"
		_text(how, r.position + Vector2(20, 32), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, w - 40.0, 3)
		var cur := hud.arsenal_cursor
		var held := int(g.aim()[2])
		var cells: Array[Rect2] = []
		for k in range(ArcSim.Shell.size()):
			var row := k / ArcSim.CAT_SIZE
			var cell := Rect2(r.position + Vector2(176.0 + (k % ArcSim.CAT_SIZE) * (CW + GAP), 50.0 + row * (CH + GAP)), Vector2(CW, CH))
			cells.append(cell)
			if k % ArcSim.CAT_SIZE == 0:
				_text(ArcSim.CATEGORIES[row], Vector2(r.position.x + 20, cell.get_center().y + 5), 14, ArcHud.AMBER if cur / ArcSim.CAT_SIZE == row else UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, 150.0, 3)
			var have: int = c.ammo[k]
			var a := 1.0 if have != 0 else 0.28
			var edge := ArcHud.GOLD if k == cur else (col.lightened(0.2) if k == held else Color(1, 1, 1, 0.12 if have != 0 else 0.05))
			draw_style_box(UiTheme.box(Color(col, 0.32 if k == cur else (0.18 if k == held else 0.0)) if k == cur or k == held else Color(1, 1, 1, 0.04), edge, 8, 2 if k == cur or k == held else 1, 0), cell)
			draw_set_transform(cell.get_center() + Vector2(0, -9), 0.0, Vector2(1.6, 1.6))
			_icon(k, Vector2.ZERO, a)
			draw_set_transform(Vector2.ZERO)
			_text(ArcSim.SHELL_NAMES[k], Vector2(cell.position.x, cell.end.y - 8), 11, Color(UiTheme.TEXT, maxf(a, 0.45)), false, HORIZONTAL_ALIGNMENT_CENTER, CW, 2)
			_text("∞" if have < 0 else str(have), Vector2(cell.position.x, cell.position.y + 16), 13, Color(ArcHud.GOLD if ArcSim.is_superweapon(k) else ArcHud.AMBER, maxf(a, 0.45)), false, HORIZONTAL_ALIGNMENT_RIGHT, CW - 7.0, 2)
		hud._cells = cells
		var left: int = c.ammo[cur]
		var foot := Rect2(r.position.x + 14, r.end.y - 68, w - 28, 54)
		_pill(foot, Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.1), 8)
		_icon(cur, Vector2(foot.position.x + 28, foot.get_center().y), 1.0)
		var way := "aimed on the map" if ArcSim.is_target_weapon(cur) else ("hits the whole map" if ArcSim.is_global_weapon(cur) else ("flat shot, no wind" if ArcSim.is_flat_weapon(cur) else "lobbed"))
		if cur == ArcSim.Shell.JUMPPACK:
			way = "moves you"
		_text("%s  ·  %s  ·  %s" % [ArcSim.SHELL_NAMES[cur], way, "unlimited" if left < 0 else ("%d left this round" % left if left > 0 else "none left this round")],
			foot.position + Vector2(56, 22), 15, ArcHud.GOLD if left != 0 else UiTheme.ACCENT, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
		_text(ArcSim.SHELL_HELP[cur], foot.position + Vector2(56, 43), 14, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT, foot.size.x - 70.0, 3)

	## As many whole words as fit in `w`, with an ellipsis when some don't.
	func _fit(t: String, size_px: int, w: float) -> String:
		if hud._bold.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x <= w:
			return t
		var words := t.split(" ")
		while words.size() > 1:
			words.remove_at(words.size() - 1)
			var s := " ".join(words).rstrip(",:;.") + "…"
			if hud._bold.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x <= w:
				return s
		return ""

	func _draw_hint_strip(pairs: Array, center: Vector2, accent: Color) -> void:
		var items: Array = []
		var total_w := 0.0
		for pair: Array in pairs:
			var kw := hud._bold.get_string_size(str(pair[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 14.0
			var lw := hud._bold.get_string_size(str(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var iw := kw + 6.0 + lw
			items.append([str(pair[0]), str(pair[1]), kw, iw])
			total_w += iw
		total_w += maxf(0, items.size() - 1) * 16.0
		var bg_r := Rect2(center.x - total_w * 0.5 - 14.0, center.y - 11.0, total_w + 28.0, 22.0)
		_pill(bg_r, Color(0.03, 0.035, 0.055, 0.78), Color(1, 1, 1, 0.08), 6)
		var x := center.x - total_w * 0.5
		for it: Array in items:
			var kw := float(it[2])
			var cap_r := Rect2(x, center.y - 8.0, kw, 16.0)
			var is_fire := str(it[1]) == "Fire"
			_pill(cap_r, Color(accent, 0.25) if is_fire else Color(1, 1, 1, 0.09), Color(accent, 0.7) if is_fire else Color(1, 1, 1, 0.24), 4)
			_text(str(it[0]), Vector2(x, center.y + 4.0), 11, Color.WHITE if is_fire else ArcHud.AMBER, false, HORIZONTAL_ALIGNMENT_CENTER, kw, 2)
			_text(str(it[1]), Vector2(x + kw + 6.0, center.y + 4.5), 12, Color.WHITE if is_fire else UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
			x += float(it[3]) + 16.0

	func _icon(kind: int, c: Vector2, a: float) -> void:
		match kind:
			1, 8:  # SCATTER / CLUSTER
				var bc := Color("#ffcf4a", a) if kind == 1 else Color("#ff7a45", a)
				for k in range(5):
					draw_circle(c + Vector2.from_angle(-PI * 0.5 + (k - 2) * 0.5) * 8.2 + Vector2(0, 5), 2.5, bc)
				draw_circle(c + Vector2(0, -3), 4.5, Color("#3a3c44", a))
				draw_arc(c + Vector2(0, -3), 4.5, 0.3, 2.8, 8, bc, 1.4, true)
			2, 26:  # AUGER / BUSTER
				var dc := Color("#d2d7e2", a) if kind == 2 else Color("#ffd24a", a)
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, 11), c + Vector2(-5.5, -5), c + Vector2(5.5, -5)]), dc)
				draw_line(c + Vector2(-3.2, -2), c + Vector2(3.2, 2), Color("#5a6170", a), 1.4, true)
				draw_line(c + Vector2(0, -5), c + Vector2(0, -11), Color("#ff7a3a", a), 3.0, true)
			3:  # SKIPPER
				draw_arc(c + Vector2(-5, 4), 5.2, PI, TAU, 10, Color("#7be37b", a * 0.65), 1.6, true)
				draw_circle(c + Vector2(3.5, 0), 5.8, Color("#7be37b", a))
				draw_circle(c + Vector2(1.8, -1.8), 1.8, Color(1, 1, 1, 0.65 * a))
			4:  # HOMER
				draw_line(c + Vector2(-6, 6), c + Vector2(5, -5), Color("#eef2f7", a), 4.2, true)
				draw_circle(c + Vector2(6, -6), 2.8, Color("#ff4242", a))
				draw_arc(c, 8.5, 0, TAU, 16, Color("#ff4242", 0.45 * a), 1.2, true)
			5:  # BOOMER
				draw_polyline(PackedVector2Array([c + Vector2(-7, 4), c + Vector2(-1, -5), c + Vector2(8, 2)]), Color("#6fe8ff", a), 3.4, true)
			6:  # FALCON
				draw_colored_polygon(PackedVector2Array([c + Vector2(8, -6), c + Vector2(-7, -3), c + Vector2(-2, 1), c + Vector2(-4, 8)]), Color("#ffd24a", a))
			7:  # TRIPLE
				for k: int in [-1, 0, 1]:
					draw_circle(c + Vector2(k * 5.2, absf(float(k)) * 2.5), 3.2, Color("#ffb35a", a))
			9:  # DYNAMITE
				draw_rect(Rect2(c.x - 3.5, c.y - 6, 7, 13), Color("#e03c2d", a))
				draw_circle(c + Vector2(2.5, -9), 2.4, Color("#fff06a", a))
			10, 22:  # MINE / SENTRY
				draw_circle(c + Vector2(0, 2), 6.0, Color("#49525c", a))
				draw_circle(c + Vector2(0, 2 if kind == 10 else -3), 2.5, Color("#ff4242" if kind == 10 else "#6ef2ff", a))
				if kind == 22:
					draw_line(c + Vector2(0, -3), c + Vector2(8, -6), Color("#cfd6e2", a), 2.4, true)
			11, 19:  # NAPALM / FLAMER
				draw_circle(c + Vector2(0, 2), 6.5, Color(1.0, 0.42, 0.12, a))
				draw_circle(c + Vector2(0, 3), 3.6, Color(1.0, 0.86, 0.32, a))
			12:  # VENOM
				draw_circle(c + Vector2(0, 2), 6.2, Color("#4de868", a))
				draw_circle(c + Vector2(-2, -1), 2.0, Color("#d4ffd8", a))
			13:  # TESLA
				draw_polyline(PackedVector2Array([c + Vector2(3, -9), c + Vector2(-3, -1), c + Vector2(3, 0), c + Vector2(-3, 9)]), Color("#6ef2ff", a), 2.4, true)
			14:  # BANANA
				draw_arc(c + Vector2(-1, -1), 7.0, 0.3, 2.5, 10, Color("#ffe033", a), 3.8, true)
			15:  # HALO
				draw_circle(c + Vector2(0, 2), 6.2, Color("#ffd54a", a))
				draw_line(c + Vector2(0, -9), c + Vector2(0, -4), Color("#fff6b8", a), 2.2)
				draw_line(c + Vector2(-3, -7), c + Vector2(3, -7), Color("#fff6b8", a), 2.2)
			16, 17:  # SHOTGUN / GATLING
				for k: float in ([-2.5, 2.5] if kind == 16 else [-4.0, 0.0, 4.0]):
					draw_line(c + Vector2(-6, k), c + Vector2(6, k), Color("#ffe08a", a), 2.2, true)
			18:  # RAILGUN
				draw_line(c + Vector2(-8, 5), c + Vector2(8, -5), Color("#6ef2ff", 0.55 * a), 5.0, true)
				draw_line(c + Vector2(-8, 5), c + Vector2(8, -5), Color(1, 1, 1, a), 2.2, true)
			20:  # BATTER
				draw_line(c + Vector2(-6, 6), c + Vector2(6, -6), Color("#d99b52", a), 4.2, true)
			21:  # ROVER
				draw_rect(Rect2(c.x - 6, c.y - 2, 12, 6), Color("#ff884a", a))
				draw_circle(c + Vector2(-4, 5), 2.4, Color("#262932", a))
				draw_circle(c + Vector2(4, 5), 2.4, Color("#262932", a))
			23:  # JUMPPACK
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -9), c + Vector2(6, 2), c + Vector2(-6, 2)]), Color("#6fd2ff", a))
				draw_circle(c + Vector2(0, 6), 3.2, Color("#ffb35a", a))
			24, 25:  # AIRSTRIKE / CARPET
				var ac := Color("#cfd8e6", a) if kind == 24 else Color("#ffd24a", a)
				draw_colored_polygon(PackedVector2Array([c + Vector2(9, 0), c + Vector2(-6, -6), c + Vector2(-3, 0), c + Vector2(-6, 6)]), ac)
			27:  # ORBITAL
				draw_line(c + Vector2(0, -10), c + Vector2(0, 9), Color("#6ef2ff", 0.6 * a), 5.0)
				draw_line(c + Vector2(0, -10), c + Vector2(0, 9), Color(1, 1, 1, a), 2.2)
			28:  # DONKEY
				draw_rect(Rect2(c.x - 6.5, c.y - 5, 13, 11), Color("#9aa2b0", a))
				draw_line(c + Vector2(-4, -9), c + Vector2(-2, -5), Color("#9aa2b0", a), 2.4)
				draw_line(c + Vector2(4, -9), c + Vector2(2, -5), Color("#9aa2b0", a), 2.4)
			29:  # ARMAGEDDON
				for off: Vector2 in [Vector2(-4, -3), Vector2(4, -5), Vector2(1, 4)]:
					draw_circle(c + off, 3.2, Color("#ff6a2a", a))
			30:  # TELEPORT
				draw_arc(c, 7.2, 0.4, 5.4, 14, Color("#7ef4ff", a), 2.2, true)
				draw_circle(c, 2.6, Color(1, 1, 1, a))
			31:  # GIRDER
				draw_rect(Rect2(c.x - 8, c.y - 3.5, 16, 7), Color("#8f9ba8", a))
				draw_line(c + Vector2(-6, -3), c + Vector2(6, 3), Color("#464e59", a), 1.6)
			_:  # STANDARD SHELL
				draw_circle(c, 6.6, Color("#262932", a))
				draw_arc(c, 6.6, 0, TAU, 16, Color(1, 1, 1, 0.22 * a), 1.2, true)
				draw_circle(c + Vector2(-2, -2.0), 2.5, Color("#9ba2b0", a))
				draw_circle(c + Vector2(4.8, -4.8), 2.0, Color("#ffb35a", a))

	## Shells above the top of the screen: framed altitude tracker pill + pointer.
	func _markers(g: Node, sz: Vector2) -> void:
		for s: Array in g.view.shells:
			var p: Vector2 = g.to_screen(s[1])
			if p.y < 0.0 and p.x > -40 and p.x < sz.x + 40:
				var x := clampf(p.x, 34.0, sz.x - 34.0)
				var tip := Vector2(x, 82.0)
				var col: Color = [ArcHud.GOLD, Color("#ffcf4a"), Color("#ff884a"), Color("#7be37b")][clampi(int(s[0]) % 4, 0, 3)]
				draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, 10), tip + Vector2(7, 10)]), col)
				var pill_r := Rect2(x - 28.0, 94.0, 56.0, 20.0)
				_pill(pill_r, Color(0.04, 0.05, 0.08, 0.88), Color(col, 0.7), 5)
				_text("%dm" % int(-p.y / 4.0), Vector2(pill_r.position.x, pill_r.position.y + 15.0), 12, col.lightened(0.2), false, HORIZONTAL_ALIGNMENT_CENTER, pill_r.size.x, 3)

	# --- Interstitial cards & match podium ----------------------------------------------

	func _cards(g: Node, sz: Vector2) -> void:
		var t := hud._t
		if g.phase == ArcServer.Phase.WARMUP:
			var cw := 540.0
			var ch: float = 124.0 + (g.roster as Dictionary).size() * 30.0
			var r := Rect2(sz.x * 0.5 - cw * 0.5, sz.y * 0.5 - ch * 0.5, cw, ch)
			draw_style_box(UiTheme.box(Color(0, 0, 0, 0.42), Color.TRANSPARENT, 18, 0, 0), r.grow(6.0))
			_glass_card(r, ArcHud.ORANGE, 0.92, 14)
			_text("ARCLINE", Vector2(0, r.position.y + 42), 36, ArcHud.ORANGE, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 8)
			var sub := "Deploying in %ds  ·  First to %d" % [ceili(g.phase_left), int(g.need)]
			if g.server != null:
				sub += "  ·  [ENTER] Deploy Now"
			_text(sub, Vector2(0, r.position.y + 68), 14, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 3)
			draw_line(Vector2(r.position.x + 24, r.position.y + 82), Vector2(r.end.x - 24, r.position.y + 82), Color(1, 1, 1, 0.09), 1.0)
			var y := r.position.y + 92.0
			for id: int in g.roster:
				var info: Dictionary = g.roster[id]
				var pcol: Color = Player.COLORS[clampi(int(info.color), 0, 7)]
				var rr := Rect2(r.position.x + 34, y, cw - 68, 25)
				_pill(rr, Color(1, 1, 1, 0.035), Color(pcol, 0.28), 6)
				draw_rect(Rect2(rr.position.x + 8, rr.position.y + 6, 12, 12), pcol)
				_text(g.name_of(id), Vector2(rr.position.x + 28, rr.position.y + 18), 15, Color.WHITE if g.is_you(id) else pcol.lightened(0.25), false)
				var tag := "YOU" if g.is_you(id) else ("BOT" if bool(info.bot) else "PLAYER")
				_text(tag, Vector2(rr.position.x, rr.position.y + 17), 11, ArcHud.GOLD if g.is_you(id) else UiTheme.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT, rr.size.x - 12.0, 2)
				y += 30.0

		var ia := t - hud._intro_born
		if ia < 2.8 and g.phase != ArcServer.Phase.RESULTS:
			var a := clampf(minf(ia * 6.0, (2.8 - ia) * 3.0), 0.0, 1.0)
			_callout("ROUND %d" % g.round, sz.y * 0.36, 62, Color(0.94, 0.96, 1.0), a, str(g.round_name).to_upper(), ArcHud.GOLD)

		var ra := t - hud._round_born
		if ra < 4.0 and g.phase == ArcServer.Phase.ROUND_OVER:
			var a := clampf(minf(ra * 6.0, (4.0 - ra) * 3.0), 0.0, 1.0)
			var s := 1.0 + maxf(0.0, 0.25 - ra) * 1.5
			_callout(hud._round_text, sz.y * 0.4, int(50 * s), hud._round_col, a, hud._round_sub)

		if g.my_turn() and g._pass_left > 0.0:
			draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.025, 0.045, 0.84))
			var col: Color = g.seat_color(g.active)
			var card := Rect2(sz.x * 0.5 - 290.0, sz.y * 0.5 - 120.0, 580.0, 240.0)
			_glass_card(card, col, 0.95, 16)
			_text("HOT-SEAT  ·  PASS THE PAD", Vector2(0, card.position.y + 48), 20, ArcHud.AMBER, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)
			_text(str(g.seat_name(g.active)).to_upper(), Vector2(0, card.position.y + 122), 62, col.lightened(0.18), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			var prompt := "Press any button or key when ready"
			_text(prompt, Vector2(0, card.position.y + 178), 16, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 4)
			var pf := clampf(g._pass_left / 2.2, 0.0, 1.0)
			draw_rect(Rect2(card.position.x + 80, card.end.y - 26, (card.size.x - 160) * pf, 4), Color(col, 0.8))

		if not hud._results.is_empty() and not hud._results_hidden and g.phase == ArcServer.Phase.RESULTS:
			_podium(g, sz)

	func _confetti(sz: Vector2, age: float) -> void:
		if age > 6.0:
			return
		var fade := clampf((6.0 - age) * 0.8, 0.0, 1.0)
		for i in range(90):
			var h := float((i * 7919) % 1000) / 1000.0
			var h2 := float((i * 104729) % 1000) / 1000.0
			var fall := 120.0 + h2 * 160.0
			var y := -30.0 + fmod(age * fall + h2 * sz.y, sz.y + 60.0)
			var x := h * sz.x + sin(age * (1.5 + h2 * 2.0) + i) * 30.0
			var col: Color = ArcHud.GOLD if i % 3 == 0 else Player.COLORS[i % 8]
			var w := 5.0 + 4.0 * absf(sin(age * 4.0 + i))
			draw_rect(Rect2(x, y, w, 9.0), Color(col, fade))

	func _podium(g: Node, sz: Vector2) -> void:
		var rows: Array = hud._results
		var age := hud._t - hud._results_born
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.025, 0.045, minf(0.86, age * 2.2)))

		var champ: Array = rows[0]
		var cc: Color = Player.COLORS[clampi(int(champ[2]), 0, 7)]
		var won: bool = g.is_you(int(champ[0]))

		# Subtle radial spotlight glow behind champion plinth.
		draw_circle(Vector2(sz.x * 0.5, sz.y * 0.34), 210.0, Color(ArcHud.GOLD if won else cc, 0.08 * minf(1.0, age * 1.5)))

		if won:
			_confetti(sz, age)
			var pop := 1.0 + maxf(0.0, 0.3 - age) * 1.15
			_text("VICTORY  ·  YOU WIN THE MATCH!", Vector2(0, 62), int(48 * pop), ArcHud.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			_text("1ST PLACE  ·  %d round%s  ·  %d knockout%s  ·  %d total damage" % [
				int(champ[4]), "" if int(champ[4]) == 1 else "s",
				int(champ[5]), "" if int(champ[5]) == 1 else "s", int(champ[6])],
				Vector2(0, 94), 18, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)
		else:
			_text("%s WINS THE MATCH" % g.name_of(int(champ[0])).to_upper(), Vector2(0, 60), 42, cc.lightened(0.2), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 9)
			for i in range(1, rows.size()):
				if g.is_you(int(rows[i][0])):
					var mine := int(rows[i][4])
					var short := int(g.need) - mine
					var place: String = ["", "2ND", "3RD"][i] if i < 3 else "%dTH" % (i + 1)
					var how := ""
					if short == 1 and int(g.need) > 1:
						how = "  ·  one round short — razor close!"
					elif mine > 0:
						how = "  ·  %d of %d rounds" % [mine, int(g.need)]
					else:
						var mine_d := int(rows[i][6])
						var top_d := int(champ[6])
						if mine_d >= top_d:
							how = "  ·  you outshot %s: %d damage to %d" % [g.name_of(int(champ[0])), mine_d, top_d]
						else:
							how = "  ·  %d damage dealt (%s dealt %d)" % [mine_d, g.name_of(int(champ[0])), top_d]
					_text("YOU FINISHED %s%s" % [place, how], Vector2(0, 92), 18, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)

		# Stepped beveled podium plinths: 2nd, 1st, 3rd.
		var base := sz.y * 0.54
		var order := [1, 0, 2]
		var heights := [116.0, 158.0, 88.0]
		var medals := [Color("#cfd8e6"), ArcHud.GOLD, Color("#df935b")]
		for k in range(3):
			var i: int = order[k]
			if i >= rows.size():
				continue
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var rise := clampf((age - 0.16 * k) * 2.6, 0.0, 1.0)
			var h: float = heights[k] * (1.0 - pow(1.0 - rise, 3.0))
			var w := 182.0 if i == 0 else 166.0
			var x := sz.x * 0.5 + (k - 1) * 184.0 - w * 0.5
			var pr := Rect2(x, base - h, w, h)
			draw_style_box(UiTheme.box(col.darkened(0.55), Color(col.lightened(0.2), 0.75 * rise), 8, 2, 0), pr)
			draw_rect(Rect2(pr.position.x + 2, pr.position.y + 2, w - 4, 6), Color(medals[k], rise))
			_text(["2ND", "1ST", "3RD"][k], Vector2(x, base - h + 46), 34, Color(medals[k], 0.92 * rise), true, HORIZONTAL_ALIGNMENT_CENTER, w, 6)
			_text("%d W  ·  %d KO" % [int(row[4]), int(row[5])], Vector2(x, base - h + 70), 13, Color(UiTheme.TEXT, 0.85 * rise), false, HORIZONTAL_ALIGNMENT_CENTER, w, 3)

			# Name & miniature cannon perched atop each plinth.
			_text(g.name_of(int(row[0])), Vector2(x - 16, base - h - 42), 18, col.lightened(0.28), true, HORIZONTAL_ALIGNMENT_CENTER, w + 32, 5)
			var cp := Vector2(x + w * 0.5, base - h)
			draw_rect(Rect2(cp + Vector2(-15, -7), Vector2(30, 7)), Color(0.1, 0.1, 0.13, rise))
			draw_circle(cp + Vector2(0, -12), 9.5, Color(col, rise))
			draw_arc(cp + Vector2(0, -12), 9.5, PI + 0.4, TAU - 0.4, 10, Color(col.lightened(0.35), rise), 2.0)
			draw_line(cp + Vector2(0, -12), cp + Vector2(16 if k != 2 else -16, -26), Color(0.52, 0.55, 0.6, rise), 4.2, true)

		# Framed Match Standings Table below plinths (2-column when > 4 cannons so 720p never overflows).
		var two_col := rows.size() > 4
		var cols_n := 2 if two_col else 1
		var per_col := ceili(rows.size() / float(cols_n))
		var tw := 780.0 if two_col else 560.0
		var th := 36.0 + per_col * 28.0
		var tr := Rect2(sz.x * 0.5 - tw * 0.5, base + 14.0, tw, th)
		_glass_card(tr, ArcHud.ORANGE, 0.90, 12)
		_text("MATCH STANDINGS", Vector2(tr.position.x + 16, tr.position.y + 21), 11, ArcHud.AMBER, false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 2)
		if not two_col:
			_text("ROUNDS      KOs      DAMAGE", Vector2(tr.position.x, tr.position.y + 21), 11, UiTheme.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT, tw - 18.0, 2)

		var col_w := (tw - 28.0) / cols_n
		for idx in range(rows.size()):
			var row: Array = rows[idx]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var ci := idx / per_col if two_col else 0
			var ri := idx % per_col if two_col else idx
			var rx := tr.position.x + 14.0 + ci * col_w
			var ry := tr.position.y + 30.0 + ri * 27.0
			var cell_r := Rect2(rx + 2, ry, col_w - 8.0, 24.0)
			var is_me: bool = g.is_you(int(row[0]))
			if idx == 0 or is_me:
				_pill(cell_r, Color(col, 0.16 if idx == 0 else 0.10), Color(col, 0.45 if idx == 0 else 0.28), 5)
			_text("%d." % (idx + 1), Vector2(cell_r.position.x + 8, ry + 17), 13, ArcHud.GOLD if idx == 0 else UiTheme.MUTED, false)
			draw_rect(Rect2(cell_r.position.x + 28, ry + 7, 10, 10), col)
			_text(g.name_of(int(row[0])), Vector2(cell_r.position.x + 44, ry + 17), 14, Color.WHITE if (idx == 0 or is_me) else UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT, cell_r.size.x - 190.0, 3)
			var stats_str := "%dW · %dKO · %d DMG" % [int(row[4]), int(row[5]), int(row[6])] if two_col else "%d            %d          %d" % [int(row[4]), int(row[5]), int(row[6])]
			_text(stats_str, Vector2(cell_r.position.x, ry + 17), 13, ArcHud.AMBER if idx == 0 else UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, cell_r.size.x - 12.0, 3)

		var hint := "Next match in %ds" % ceili(g.phase_left)
		hint += "  ·  [ENTER] Rematch Now" if g.server != null else "  ·  [ENTER] Inspect Battlefield"
		if Party.active():
			hint += "  ·  [ESC / B] Party Lobby" if Party.get_party().is_host() else "  ·  [ESC / B] Leave Party"
		var hw := hud._bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 40.0
		var hr := Rect2(sz.x * 0.5 - hw * 0.5, sz.y - 40.0, hw, 28.0)
		_pill(hr, Color(0.03, 0.035, 0.055, 0.85), Color(1, 1, 1, 0.14), 7)
		_text(hint, Vector2(0, hr.position.y + 19), 14, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 3)
