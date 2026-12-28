class_name ArcHud
extends CanvasLayer
## Arcline's screen layer: the wind gauge (top centre), the scoreboard (hp
## and round-win pips per cannon), name plates over the cannons with the
## active one marked, the aim panel on your turn (elevation, power, shell
## picker with ammo, the turn clock), damage numbers, callouts, the round
## cards, the pass-the-pad card, the match podium and the pause menu.

const GOLD := Color("#ffd24a")
const FEED_LIFE := 5.0

var game: Node
var _canvas: Canvas
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _heavy: Font
var _bold: Font
var _t := 0.0
var _feed: Array = []       # [text, color, born]
var _bigs: Array = []       # [text, color, born, life]
var _pops: Array = []       # [world pos, text, color, born, big]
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
	return _pause != null and _pause.visible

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
	var col := Color("#ffd24a") if not fall else Color("#ffa06a")
	_pops.append([world, ("FALL -%d" if fall else "-%d") % dmg, col, _t, fall, seat, dmg])

func round_intro() -> void:
	_intro_born = _t
	_round_born = -10.0
	_results.clear()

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
		_round_sub = "%s held on with only %d HP: so close!" % [nm, hp] if hp <= 30 else "%s held on with %d HP" % [nm, hp]

func phase_changed(_old: int, now: int) -> void:
	if now == ArcServer.Phase.WARMUP:
		_results.clear()

func turn_started() -> void:
	_turn_born = _t
	_last_tick = -1

func shell_changed() -> void:
	_shell_born = _t

func shot_fired(_seat: int, _shell: int) -> void:
	pass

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
	_pause.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.95), UiTheme.PANEL_EDGE, 14, 1, 26))
	_pause.visible = false
	add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(360, 0)
	_pause.add_child(v)
	var title := UiTheme.label("PAUSED", 30, UiTheme.TEXT)
	title.add_theme_font_override("font", _heavy)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var note := UiTheme.label("The turn clock keeps running behind this menu.", 14, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
	_pause_first = _pause_button(v, "RESUME", toggle_pause)
	_pause_button(v, "INVITE STEAM FRIENDS", func() -> void: Net.invite_friends())
	var sl := HBoxContainer.new()
	sl.add_child(UiTheme.label("Music", 15, UiTheme.MUTED))
	var music := HSlider.new()
	music.min_value = 0.0
	music.max_value = 1.0
	music.step = 0.05
	music.value = Settings.music_volume
	music.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	music.value_changed.connect(func(x: float) -> void:
		Settings.music_volume = x
		Audio.apply_volumes())
	sl.add_child(music)
	v.add_child(sl)
	_pause_button(v, Party.leave_label("LEAVE GAME"), func() -> void: game.leave_game())
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The turn clock keeps running behind this menu.",
		"countdown": false,
		"party_parent": v,
		"party_width": 360,
	})

func _pause_button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 44)
	b.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		cb.call())
	parent.add_child(b)
	return b

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.paused = _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible and not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if _pause.visible:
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
	_pops = _pops.filter(func(p: Array) -> bool: return _t - float(p[3]) < 1.4)
	if game.my_turn() and game.turn_left <= 5.0 and game.turn_left > 0.0:
		var s := int(ceil(game.turn_left))
		if s != _last_tick:
			_last_tick = s
			Audio.flat("arc_tick", -6.0, 0.0, 1.0 if s > 1 else 1.3)
	_canvas.queue_redraw()

class Canvas extends Control:
	var hud: ArcHud

	func _text(t: String, at: Vector2, size_px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 6) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0:
			draw_string_outline(f, at, t, align, width, size_px, outline, Color(0, 0, 0, 0.9 * col.a))
		draw_string(f, at, t, align, width, size_px, col)

	func _panel(r: Rect2, alpha := 0.72, edge := Color(1, 1, 1, 0.09)) -> void:
		var sb := UiTheme.box(Color(0.04, 0.05, 0.07, alpha), edge, 10, 1, 0)
		draw_style_box(sb, r)

	## A callout over the field: on a solid dark plate with a colored edge
	## and top stripe, readable on every sky. `a` fades the whole thing.
	func _callout(t: String, y: float, size_px: int, col: Color, a: float, sub := "", sub_col := UiTheme.TEXT) -> void:
		if a <= 0.01:
			return
		var w := hud._heavy.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		if sub != "":
			w = maxf(w, hud._bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x)
		w += 72.0
		var h := size_px * 1.15 + 22.0 + (34.0 if sub != "" else 0.0)
		var lift := size_px * 0.95 + 12.0
		y = _free_y(w, h, y - lift) + lift
		var r := Rect2(size.x * 0.5 - w * 0.5, y - lift, w, h)
		_used.append(r)
		_panel(r, 0.93 * a, Color(col, 0.9 * a))
		draw_rect(Rect2(r.position.x + 12, r.position.y, w - 24, 4), Color(col, a))
		_text(t, Vector2(0, y), size_px, Color(col.lightened(0.15), a), true, HORIZONTAL_ALIGNMENT_CENTER, size.x, 8)
		if sub != "":
			_text(sub, Vector2(0, y + 34), 20, Color(sub_col, a), false, HORIZONTAL_ALIGNMENT_CENTER, size.x, 5)

	## Screen boxes a callout must not cover this frame (cannons with their
	## tags, shells in the air) and the plates already drawn.
	var _avoid: Array = []
	var _used: Array = []

	func _find_avoid(g: Node) -> void:
		_avoid.clear()
		_used.clear()
		var v: ArcView = g.view
		var clock := v.play_clock()
		for c: ArcSim.Cannon in v.sim.cannons:
			var l: ArcView.Look = v.looks.get(c.seat)
			if not c.alive or l == null or l.dead:
				continue
			var y := v.cannon_y(c.seat, clock)
			var tag: Vector2 = g.to_screen(Vector2(c.x, y - 66.0))
			var body: Vector2 = g.to_screen(Vector2(c.x, y))
			_avoid.append(Rect2(tag.x - 75.0, tag.y - 26.0, 150.0, body.y - tag.y + 46.0))
		for s: Array in v.shells:
			var p: Vector2 = g.to_screen(s[1] as Vector2)
			_avoid.append(Rect2(p - Vector2(30, 30), Vector2(60, 60)))
		# The scoreboard and the feed (HUD the plates must not hide either).
		_avoid.append(Rect2(16, 14, 262 if v.sim.heat <= 1.01 else 320, 34 + v.sim.cannons.size() * 24))
		if not hud._feed.is_empty():
			_avoid.append(Rect2(size.x - 440, 96, 430, hud._feed.size() * 29 + 8))

	## The top of a centered plate w x h nearest `want`: clear of every box
	## above, below the wind panel and above the turn panel.
	func _free_y(w: float, h: float, want: float) -> float:
		var lo := 86.0
		var hi := size.y - 132.0 - h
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
		var sz := size
		var t := hud._t
		_find_avoid(g)
		_plates(g)
		_wind(g, sz)
		_board(g)
		_turn_panel(g, sz)
		_markers(g, sz)
		for p: Array in hud._pops:
			var age := t - float(p[3])
			var at: Vector2 = g.to_screen(p[0]) + Vector2(0, -age * 46.0)
			var a := clampf(1.6 - age * 1.2, 0.0, 1.0)
			var col: Color = p[2]
			var sz_px := 30 if bool(p[4]) else 26
			_text(str(p[1]), at + Vector2(-60, 0), sz_px, Color(col, a), true, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 7)
		var fy := 120.0
		for f: Array in hud._feed:
			var a := clampf((ArcHud.FEED_LIFE - (t - float(f[2]))) * 2.0, 0.0, 1.0)
			var fw := hud._bold.get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 24.0
			_panel(Rect2(sz.x - 20 - fw + 12, fy - 18, fw, 25), 0.82 * a)
			_text(str(f[0]), Vector2(sz.x - 420, fy), 17, Color(Color(f[1]).lightened(0.2), a), false, HORIZONTAL_ALIGNMENT_RIGHT, 400.0, 5)
			fy += 29.0
		var by := sz.y * 0.32
		for b: Array in hud._bigs:
			var age := t - float(b[2])
			var life := float(b[3])
			var s := 1.0 + maxf(0.0, 0.18 - age) * 2.5
			var a := clampf(minf(age * 8.0, (life - age) * 3.0), 0.0, 1.0)
			_callout(str(b[0]), by, int(40 * s), b[1], a)
			by += 80.0
		if hud._banner != "" and t < hud._banner_until:
			# On a dark plate: it sits over busy terrain.
			var bw := hud._bold.get_string_size(hud._banner, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 48.0
			var ba := clampf((hud._banner_until - t) * 2.0, 0.0, 1.0)
			_panel(Rect2(sz.x * 0.5 - bw * 0.5, sz.y - 186, bw, 42), 0.82 * ba, Color(hud._banner_col, 0.7 * ba))
			_text(hud._banner, Vector2(0, sz.y - 158), 20, Color(hud._banner_col.lightened(0.35), ba), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		_cards(g, sz)

	# Name plates over every cannon; the one on its turn gets a bouncing marker.
	func _plates(g: Node) -> void:
		var v: ArcView = g.view
		for c in v.sim.cannons:
			var l: ArcView.Look = v.looks.get(c.seat)
			if l == null:
				continue
			var at: Vector2 = g.to_screen(Vector2(c.x, v.cannon_y(c.seat, v.play_clock()) - 66.0))
			var col: Color = g.seat_color(c.seat)
			var name: String = g.seat_name(c.seat)
			if l.dead:
				_text(name, at + Vector2(-70, 0), 13, Color(UiTheme.MUTED, 0.7), false, HORIZONTAL_ALIGNMENT_CENTER, 140.0, 4)
				continue
			_text(name, at + Vector2(-80, -4), 15, col.lightened(0.25), false, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 5)
			var w := 46.0
			var r := Rect2(at.x - w * 0.5, at.y + 2, w, 6)
			draw_rect(r.grow(1.5), Color(0, 0, 0, 0.65))
			var f := clampf(l.hp / 100.0, 0.0, 1.0)
			var hc := UiTheme.HP_GOOD if f > 0.55 else (UiTheme.HP_WARN if f > 0.28 else UiTheme.HP_LOW)
			draw_rect(Rect2(r.position, Vector2(w * f, r.size.y)), hc.lerp(Color.WHITE, l.hurt * 0.7))
			if c.seat == v.active:
				var bob := sin(hud._t * 6.0) * 4.0
				var tip := at + Vector2(0, -26 + bob)
				draw_colored_polygon(PackedVector2Array([tip + Vector2(-9, -12), tip + Vector2(9, -12), tip]), col)
				draw_polyline(PackedVector2Array([tip + Vector2(-9, -12), tip + Vector2(9, -12), tip, tip + Vector2(-9, -12)]), Color(0, 0, 0, 0.6), 2.0)

	# Wind: an arrow as long as it blows, the number, and a ticker of chevrons.
	func _wind(g: Node, sz: Vector2) -> void:
		var w: float = g.wind
		var cx := sz.x * 0.5
		var r := Rect2(cx - 150, 14, 300, 60)
		_panel(r, 0.9)
		_text("WIND", Vector2(r.position.x + 14, r.position.y + 24), 14, UiTheme.MUTED)
		var strength := absf(w) / ArcSim.WIND_MAX
		var col := Color("#9fe6ff").lerp(Color("#ff9a5a"), strength)
		_text("%d" % roundi(absf(w)) if absf(w) >= 0.5 else "CALM", Vector2(r.position.x + 14, r.position.y + 50), 22, col, true)
		var mid := Vector2(cx + 30, r.position.y + 30)
		draw_line(mid + Vector2(-90, 0), mid + Vector2(90, 0), Color(1, 1, 1, 0.12), 6.0)
		draw_line(mid + Vector2(0, -10), mid + Vector2(0, 10), Color(1, 1, 1, 0.25), 2.0)
		if absf(w) >= 0.5:
			var len := 90.0 * strength
			var dir := signf(w)
			var end := mid + Vector2(len * dir, 0)
			draw_line(mid, end, col, 6.0)
			draw_colored_polygon(PackedVector2Array([end + Vector2(10 * dir, 0), end + Vector2(-4 * dir, -9), end + Vector2(-4 * dir, 9)]), col)
			# Chevrons flowing with it.
			var n := 1 + int(strength * 3.0)
			for k in range(n):
				var ph := fposmod(hud._t * (0.6 + strength) + k / float(n), 1.0)
				var px := mid.x + (ph - 0.5) * 170.0 * dir
				var a := sin(ph * PI) * 0.8
				var tip := Vector2(px, mid.y + 18)
				draw_polyline(PackedVector2Array([tip + Vector2(-5 * dir, -5), tip, tip + Vector2(-5 * dir, 5)]), Color(col, a), 2.0)

	func _board(g: Node) -> void:
		var v: ArcView = g.view
		var seats: Array = []
		for c in v.sim.cannons:
			seats.append(c.seat)
		if seats.is_empty():
			return
		var x := 16.0
		var y := 14.0
		var h := 24.0
		# Wider while shells hit harder: the ×DMG tag goes beside the title.
		var r := Rect2(x, y, 262 if v.sim.heat <= 1.01 else 320, 34 + seats.size() * h)
		_panel(r, 0.9)
		_text("ROUND %d  ·  FIRST TO %d" % [g.round, g.need], Vector2(x + 12, y + 22), 14, UiTheme.MUTED)
		if v.sim.heat > 1.01:
			_text("×%.2f DMG" % v.sim.heat, Vector2(x + 12, y + 22), 14, Color("#ffb35a"), true, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 24.0, 4)
		var yy := y + 30.0
		for seat: int in seats:
			var l: ArcView.Look = v.looks.get(seat)
			var info: Dictionary = g.seat_info(seat)
			var col: Color = g.seat_color(seat)
			var dead := l != null and l.dead
			if seat == v.active:
				draw_rect(Rect2(x + 4, yy + 1, r.size.x - 8, h - 2), Color(col, 0.16))
			draw_rect(Rect2(x + 12, yy + 7, 10, 10), col if not dead else col.darkened(0.6))
			var name: String = g.seat_name(seat)
			_text(name, Vector2(x + 30, yy + 17), 15, (UiTheme.TEXT if not dead else UiTheme.MUTED), false, HORIZONTAL_ALIGNMENT_LEFT, 104.0, 4)
			var hp := l.hp if l != null else 0
			var bw := 54.0
			var br := Rect2(x + 138, yy + 9, bw, 6)
			draw_rect(br, Color(0, 0, 0, 0.5))
			if not dead:
				var f := clampf(hp / 100.0, 0.0, 1.0)
				draw_rect(Rect2(br.position, Vector2(bw * f, 6)), UiTheme.HP_GOOD if f > 0.55 else (UiTheme.HP_WARN if f > 0.28 else UiTheme.HP_LOW))
			else:
				_text("OUT", Vector2(x + 150, yy + 17), 12, UiTheme.ACCENT, false)
			var wins := int(info.get("wins", 0))
			for k in range(int(g.need)):
				var pc := Vector2(x + 206 + k * 13, yy + 12)
				if k < wins:
					draw_circle(pc, 4.5, ArcHud.GOLD)
				else:
					draw_arc(pc, 4.0, 0, TAU, 12, Color(1, 1, 1, 0.3), 1.5)
			yy += h

	func _turn_panel(g: Node, sz: Vector2) -> void:
		if g.phase != ArcServer.Phase.AIM or not g._shot.is_empty() or g.active < 0:
			return
		var seat: int = g.active
		var col: Color = g.seat_color(seat)
		var name: String = g.seat_name(seat)
		var left: float = g.turn_left
		var since := hud._t - hud._turn_born
		if not g.my_turn():
			var r := Rect2(sz.x * 0.5 - 200, sz.y - 70, 400, 50)
			_panel(r)
			# Your own seat after the shot is away (or the clock fired it).
			var who := "YOUR SHOT IS AWAY" if g.is_local_seat(seat) and not g.hotseat() else "%s IS AIMING" % name.to_upper()
			_text(who, Vector2(r.position.x + 18, r.position.y + 33), 20, col.lightened(0.2), true)
			_text("%d" % ceili(left), Vector2(r.end.x - 70, r.position.y + 34), 24, UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_RIGHT, 52.0)
			return
		var c: ArcSim.Cannon = g.view.sim.cannon(seat)
		if c == null:
			return
		var aim: Array = g.aim()
		var ang := float(aim[0])
		var elev := ang if ang <= 90.0 else 180.0 - ang
		var face := "▶" if ang < 89.5 else ("◀" if ang > 90.5 else "▲")
		var w := 720.0
		var r := Rect2(sz.x * 0.5 - w * 0.5, sz.y - 122, w, 92)
		_panel(r, 0.8, Color(col, 0.6))
		# The title stays all turn: big as the turn starts, then settled.
		var pop := clampf(1.0 - since / 0.6, 0.0, 1.0)
		var title := "YOUR TURN" if not g.hotseat() else "%s'S TURN" % name.to_upper()
		_text(title, Vector2(0, r.position.y - 14), int(22 + 8 * pop), col.lightened(0.3), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 8)
		var x := r.position.x + 20
		var y := r.position.y
		_text("ANGLE", Vector2(x, y + 26), 13, UiTheme.MUTED)
		_text("%d° %s" % [roundi(elev), face], Vector2(x, y + 60), 30, UiTheme.TEXT, true)
		x += 150
		_text("POWER", Vector2(x, y + 26), 13, UiTheme.MUTED)
		var pw := float(aim[1])
		_text("%d" % roundi(pw), Vector2(x, y + 60), 30, UiTheme.TEXT, true)
		var bar := Rect2(x + 62, y + 40, 110, 14)
		draw_rect(bar, Color(0, 0, 0, 0.5))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * pw / 100.0, bar.size.y)), col)
		x += 196
		var sh := int(aim[2])
		for k in range(ArcSim.Shell.size()):
			var cell := Rect2(x + k * 58, y + 12, 52, 54)
			var have: int = c.ammo[k]
			var on := k == sh
			var pulse := clampf(1.0 - (hud._t - hud._shell_born) * 3.0, 0.0, 1.0) if on else 0.0
			draw_style_box(UiTheme.box(Color(col, 0.22 + pulse * 0.3) if on else Color(1, 1, 1, 0.04), col if on else Color(1, 1, 1, 0.1), 8, 2 if on else 1, 0), cell.grow(pulse * 3.0))
			_icon(k, cell.get_center() + Vector2(0, -6), 1.0 if have != 0 else 0.3)
			var txt := "∞" if have < 0 else str(have)
			_text(txt, Vector2(cell.position.x, cell.end.y - 5), 13, UiTheme.TEXT if have != 0 else UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, 3)
		_text(ArcSim.SHELL_NAMES[sh], Vector2(x, y + 84), 13, col.lightened(0.3), false)
		_text(ArcSim.SHELL_HELP[sh], Vector2(x + 76, y + 84), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, 280.0, 3)
		# The clock: a ring that empties.
		var cc := Vector2(r.end.x - 46, y + 46)
		var tf := clampf(left / maxf(1.0, float(g.timer)), 0.0, 1.0)
		var tc := UiTheme.TEXT if left > 5.0 else UiTheme.ACCENT
		draw_arc(cc, 28.0, 0, TAU, 40, Color(0, 0, 0, 0.5), 6.0)
		draw_arc(cc, 28.0, -PI * 0.5, -PI * 0.5 + TAU * tf, 40, tc, 5.0)
		_text("%d" % ceili(left), cc + Vector2(-30, 10), 26, tc, true, HORIZONTAL_ALIGNMENT_CENTER, 60.0)
		var keys := "A / D swing · W / S power (tap: one step, hold: keep going) · Q / E shell · SPACE fire"
		if Pad.using_pad:
			keys = "Stick swing / power (flick: one step) · LT slow · LB / RB shell · A fire"
		_text(keys, Vector2(0, sz.y - 6), 13, Color(UiTheme.MUTED, 0.9), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 3)

	func _icon(kind: int, c: Vector2, a: float) -> void:
		match kind:
			ArcSim.Shell.CLUSTER:
				for k in range(5):
					draw_circle(c + Vector2.from_angle(-PI * 0.5 + (k - 2) * 0.5) * 9.0 + Vector2(0, 6), 3.0, Color("#ffcf4a", a))
				draw_circle(c + Vector2(0, -3), 5.0, Color("#3a3a40", a))
			ArcSim.Shell.DIGGER:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, 12), c + Vector2(-6, -6), c + Vector2(6, -6)]), Color("#c9ced8", a))
				draw_line(c + Vector2(0, -6), c + Vector2(0, -12), Color("#ff7a3a", a), 3.0)
			ArcSim.Shell.BOUNCER:
				draw_arc(c + Vector2(-6, 4), 6.0, PI, TAU, 8, Color("#7be37b", a * 0.6), 1.5)
				draw_circle(c + Vector2(4, 0), 6.5, Color("#7be37b", a))
			_:
				draw_circle(c, 7.0, Color("#26272c", a))
				draw_circle(c + Vector2(2, -2), 3.0, Color("#8a8d96", a))

	## Shells above the top of the screen: an arrow at the edge with the height.
	func _markers(g: Node, sz: Vector2) -> void:
		for s: Array in g.view.shells:
			var p: Vector2 = g.to_screen(s[1])
			if p.y < 0.0 and p.x > -40 and p.x < sz.x + 40:
				var x := clampf(p.x, 20, sz.x - 20)
				var tip := Vector2(x, 84)
				draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-8, 12), tip + Vector2(8, 12)]), Color("#ffd24a"))
				_text("%dm" % int(-p.y / 4.0), tip + Vector2(-40, 30), 13, Color("#ffd24a"), false, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 4)

	func _cards(g: Node, sz: Vector2) -> void:
		var t := hud._t
		match g.phase:
			ArcServer.Phase.WARMUP:
				var r := Rect2(sz.x * 0.5 - 260, sz.y * 0.3, 520, 90 + g.roster.size() * 26)
				_panel(r, 0.85)
				_text("ARCLINE", Vector2(0, r.position.y + 44), 34, Color("#ffb35a"), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
				_text("Starting in %d" % ceili(g.phase_left) + ("  ·  ENTER to start now" if g.server != null else ""), Vector2(0, r.position.y + 70), 15, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
				var y := r.position.y + 100
				for id: int in g.roster:
					var info: Dictionary = g.roster[id]
					_text(g.name_of(id) + ("  (bot)" if bool(info.bot) else ""), Vector2(0, y), 17, Player.COLORS[clampi(int(info.color), 0, 7)], false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
					y += 26
		var ia := t - hud._intro_born
		if ia < 2.8 and g.phase != ArcServer.Phase.RESULTS:
			var a := clampf(minf(ia * 6.0, (2.8 - ia) * 3.0), 0.0, 1.0)
			_callout("ROUND %d" % g.round, sz.y * 0.36, 64, Color(0.92, 0.94, 1.0), a, str(g.round_name).to_upper(), ArcHud.GOLD)
		var ra := t - hud._round_born
		if ra < 4.0 and g.phase == ArcServer.Phase.ROUND_OVER:
			var a := clampf(minf(ra * 6.0, (4.0 - ra) * 3.0), 0.0, 1.0)
			var s := 1.0 + maxf(0.0, 0.25 - ra) * 1.5
			_callout(hud._round_text, sz.y * 0.4, int(52 * s), hud._round_col, a, hud._round_sub)
		if g.my_turn() and g._pass_left > 0.0:
			var r := Rect2(0, 0, sz.x, sz.y)
			draw_rect(r, Color(0.02, 0.02, 0.04, 0.72))
			var col: Color = g.seat_color(g.active)
			_text("PASS THE PAD", Vector2(0, sz.y * 0.42), 30, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
			_text(str(g.seat_name(g.active)).to_upper(), Vector2(0, sz.y * 0.42 + 70), 64, col, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			_text("press any key when you have it", Vector2(0, sz.y * 0.42 + 110), 16, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		if not hud._results.is_empty() and not hud._results_hidden and g.phase == ArcServer.Phase.RESULTS:
			_podium(g, sz)

	## Gold and team-colored paper falling for a while after YOU WIN.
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
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.02, 0.04, minf(0.78, age * 2.0)))
		var champ: Array = rows[0]
		var cc: Color = Player.COLORS[clampi(int(champ[2]), 0, 7)]
		var won: bool = g.is_you(int(champ[0]))
		if won:
			_confetti(sz, age)
			var pop := 1.0 + maxf(0.0, 0.3 - age) * 1.2
			_text("YOU WIN THE MATCH!", Vector2(0, 84), int(58 * pop), ArcHud.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 12)
			_text("1ST  ·  %d round%s  ·  %d knockout%s" % [int(champ[4]), "" if int(champ[4]) == 1 else "s", int(champ[5]), "" if int(champ[5]) == 1 else "s"],
				Vector2(0, 118), 20, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)
		else:
			_text("%s WINS THE MATCH" % g.name_of(int(champ[0])).to_upper(), Vector2(0, 80), 44, cc.lightened(0.15), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			for i in range(1, rows.size()):
				if g.is_you(int(rows[i][0])):
					var mine := int(rows[i][4])
					var short := int(g.need) - mine
					var place: String = ["", "2ND", "3RD"][i] if i < 3 else "%dTH" % (i + 1)
					var how := ""
					if short == 1 and int(g.need) > 1:
						how = "  ·  one round short: so close!"
					elif mine > 0:
						how = "  ·  %d of %d rounds" % [mine, int(g.need)]
					else:
						# No round: say how close the shooting was instead.
						var mine_d := int(rows[i][6])
						var top_d := int(champ[6])
						if mine_d >= top_d:
							how = "  ·  you outshot %s: %d damage to %d" % [g.name_of(int(champ[0])), mine_d, top_d]
						else:
							how = "  ·  your shells did %d damage, %s's %d" % [mine_d, g.name_of(int(champ[0])), top_d]
					_text("YOU CAME %s%s" % [place, how], Vector2(0, 112), 20, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)
		# Podium blocks: 2nd, 1st, 3rd.
		var base := sz.y * 0.62
		var order := [1, 0, 2]
		var heights := [150.0, 210.0, 110.0]
		for k in range(3):
			var i: int = order[k]
			if i >= rows.size():
				continue
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var rise := clampf((age - 0.2 * k) * 2.5, 0.0, 1.0)
			var h: float = heights[k] * (1.0 - pow(1.0 - rise, 3.0))
			var w := 170.0
			var x := sz.x * 0.5 + (k - 1) * (w + 12) - w * 0.5
			var r := Rect2(x, base - h, w, h)
			draw_rect(r, col.darkened(0.35))
			draw_rect(Rect2(r.position, Vector2(w, 6)), col)
			_text(str(i + 1), Vector2(x, base - h + 58), 46, Color(1, 1, 1, 0.85 * rise), true, HORIZONTAL_ALIGNMENT_CENTER, w, 6)
			_text(g.name_of(int(row[0])), Vector2(x - 20, base - h - 66), 20, col.lightened(0.2), true, HORIZONTAL_ALIGNMENT_CENTER, w + 40, 6)
			_text("%d win%s · %d KO" % [int(row[4]), "" if int(row[4]) == 1 else "s", int(row[5])], Vector2(x - 20, base - h - 44), 14, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, w + 40, 4)
			# A little cannon on each step.
			var cp := Vector2(x + w * 0.5, base - h)
			draw_rect(Rect2(cp + Vector2(-14, -7), Vector2(28, 7)), Color(0.1, 0.1, 0.12, rise))
			draw_circle(cp + Vector2(0, -12), 9.0, Color(col, rise))
			draw_line(cp + Vector2(0, -12), cp + Vector2(16, -26), Color(0.4, 0.42, 0.46, rise), 4.0)
		var y := base + 34
		for i in range(rows.size()):
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var line := "%d.  %s   ·   %d round%s   ·   %d knockout%s   ·   %d damage" % [i + 1, g.name_of(int(row[0])), int(row[4]), "" if int(row[4]) == 1 else "s",
				int(row[5]), "" if int(row[5]) == 1 else "s", int(row[6])]
			_text(line, Vector2(0, y), 16, col.lightened(0.2) if i == 0 else UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 4)
			y += 24
		var hint := "Rematch in %d" % ceili(g.phase_left)
		hint += "  ·  ENTER for a rematch now" if g.server != null else "  ·  ENTER to look at the field"
		if Party.active():
			hint += "  ·  ESC / B: back to the party" if Party.get_party().is_host() else "  ·  ESC / B: leave the party"
		_text(hint, Vector2(0, sz.y - 30), 16, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
