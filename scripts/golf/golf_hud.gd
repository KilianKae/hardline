class_name GolfHud
extends CanvasLayer
## Puttline's screen layer: the top bar (hole, par, stroke limit, the hole's
## clock and HURRY), the scoreboard column (everyone's total against par and
## this hole's strokes, live), the power meter and stroke count, callouts
## (BIRDIE!, SPLASH! +1, LIPPED OUT!), the feed, the warm-up card, the hole
## card at each tee, the scorecard after each hole, the podium at the end
## and the pause menu.

const BOARD_W := 250.0
const FEED_LIFE := 5.0
const GOLD := Color("#ffd24a")
const ACCENT := Color("#5fd38a")

var golf: Node
var _canvas: HudCanvas
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
## On the podium in a party: the host's way back to the party view.
var _party_back: Button
var _heavy: Font
var _bold: Font
var _t := 0.0
## [text, color, born]
var _feed: Array = []
## [text, color, born, life, size]
var _bigs: Array = []
var _flash_col := Color.WHITE
var _flash_born := -10.0
var _flash_k := 0.0
## The callout stack sits at the top of the play (else the bottom).
var _callouts_top := true
var _banner := ""
var _banner_col := Color.WHITE
var _banner_until := 0.0
var _intro_born := -10.0
var _go_born := -10.0
var _results: Array = []
var _results_born := 0.0
var _phase_born := 0.0

func _ready() -> void:
	layer = 10
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_canvas = HudCanvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_pause()
	_party_back = Button.new()
	_party_back.text = "BACK TO THE PARTY"
	_party_back.theme = UiTheme.get_theme()
	_party_back.custom_minimum_size = Vector2(300, 48)
	_party_back.visible = false
	_party_back.pressed.connect(func() -> void:
		Audio.flat("ui_click", -4.0)
		golf.leave_game())
	add_child(_party_back)

func blocks_input() -> bool:
	return _pause != null and _pause.visible

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, _t])
	if _feed.size() > 6:
		_feed.pop_front()

func banner(text: String, col: Color, secs := 5.0) -> void:
	_banner = text
	_banner_col = col
	_banner_until = _t + secs

## A callout: at most two show at once (the newest replaces the oldest),
## stacked at the top or the bottom edge of the play, whichever has no
## ball in play and no cup under it (round 5: nothing covers live play).
## [text, color, born, life, size, sub text, sub color]
func big(text: String, col: Color, life := 1.8, size := 1.0) -> void:
	_bigs.append([text, col, _t, life, size, "", Color.WHITE])
	if _bigs.size() > 2:
		_bigs.pop_front()

## Someone else's big moment: a smaller callout in the same stack.
func shout(text: String, col: Color) -> void:
	big(text, col.lerp(Color.WHITE, 0.45), 2.0, 0.56)

## A quick wash of colour over the screen (an ace, a birdie).
func flash(col: Color, k: float) -> void:
	_flash_col = col
	_flash_born = _t
	_flash_k = k

## A second line under the callout made this frame, or a small one of its own.
func sub_big(text: String, col: Color) -> void:
	if not _bigs.is_empty() and float(_bigs[-1][2]) == _t and str(_bigs[-1][5]) == "":
		_bigs[-1][5] = text
		_bigs[-1][6] = col
		_bigs[-1][3] = maxf(float(_bigs[-1][3]), 2.4)
		return
	big(text, col, 2.4, 0.52)

func intro() -> void:
	_intro_born = _t
	_results.clear()
	_bigs.clear()

func go() -> void:
	_go_born = _t

func phase_changed(_old: int, _now: int) -> void:
	_phase_born = _t
	if _now == GolfServer.Phase.INTRO or _now == GolfServer.Phase.WARMUP:
		_results.clear()

func show_results(rows: Array) -> void:
	_results = rows
	_results_born = _t
	var mine := not rows.is_empty() and int(rows[0][0]) == Net.local_id
	Audio.flat("golf_win" if mine else "golf_hole_over", -2.0)
	if mine:
		Audio.flat("golf_cheer", -2.0)
		flash(GOLD, 0.6)

# --- Pause menu --------------------------------------------------------------------------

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
	var note := UiTheme.label("The hole's clock keeps running behind this menu.", 14, UiTheme.MUTED)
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
	_pause_button(v, Party.leave_label("LEAVE GAME"), func() -> void: golf.leave_game())
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The hole's clock keeps running behind this menu.",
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
	golf.paused = _pause.visible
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
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if golf != null and golf.p1_pad() and not _pause.visible else Input.MOUSE_MODE_VISIBLE
	var back: bool = golf != null and golf.phase == GolfServer.Phase.RESULTS and party_host() and not _pause.visible
	if back != _party_back.visible:
		_party_back.visible = back
		if back and golf.p1_pad():
			_party_back.grab_focus()
	if back:
		var sz := get_viewport().get_visible_rect().size
		_party_back.position = Vector2(sz.x * 0.5 - _party_back.size.x * 0.5, sz.y - 150.0)  # under the podium
	_canvas.queue_redraw()

## This machine hosts the party the game runs in.
static func party_host() -> bool:
	return Party.active() and Party.get_party().is_host()

## Why the top two of a match tied on strokes are in this order ("" if
## they are not tied), the way GolfServer.ranking breaks it: more holes
## holed, then countback from the last hole.
static func tie_reason(g: Node, rows: Array) -> String:
	if rows.size() < 2 or int(rows[0][4]) != int(rows[1][4]):
		return ""
	var a: Array = rows[0]
	var b: Array = rows[1]
	var sa: PackedInt32Array = (g.roster.get(int(a[0]), {}) as Dictionary).get("scores", PackedInt32Array())
	var sb: PackedInt32Array = (g.roster.get(int(b[0]), {}) as Dictionary).get("scores", PackedInt32Array())
	return GolfSim.tie_reason(int(a[4]), int(b[4]), int(a[6]), int(b[6]), sa, sb,
		g.label_of(int(a[0]), str(a[1])), g.label_of(int(b[0]), str(b[1])), g.plan.count)

static func place(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dTH" % n
	return "%d%s" % [n, ["TH", "ST", "ND", "RD", "TH", "TH", "TH", "TH", "TH", "TH"][n % 10]]

static func clock(t: float) -> String:
	var s := maxi(0, ceili(t))
	return "%d:%02d" % [s / 60, s % 60]

## Everything drawn on the screen layer.
class HudCanvas extends Control:
	var hud: GolfHud

	func _text(t: String, at: Vector2, size_px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 6) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0:
			draw_string_outline(f, at, t, align, width, size_px, outline, Color(0, 0, 0, 0.85 * col.a))
		draw_string(f, at, t, align, width, size_px, col)

	func _panel(r: Rect2, alpha := 0.94, edge := Color(1, 1, 1, 0.09)) -> void:
		draw_style_box(UiTheme.box(Color(0.04, 0.06, 0.08, alpha), edge, 10, 1, 0), r)

	## Text on a solid dark plate, edged in its colour: readable on every theme.
	func _plated(t: String, center_x: float, base_y: float, size_px: int, col: Color, a: float) -> void:
		var w := hud._heavy.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x + size_px * 1.1
		var hgt := size_px * 1.3
		var r := Rect2(center_x - w * 0.5, base_y - size_px * 0.98, w, hgt)
		draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.08, 0.92 * a), Color(col, 0.85 * a), int(hgt * 0.5), 3, 0), r)
		_text(t, Vector2(center_x - w * 0.5, base_y), size_px, Color(col, a), true, HORIZONTAL_ALIGNMENT_CENTER, w, maxi(4, size_px / 9))

	func _draw() -> void:
		var g: Node = hud.golf
		if g == null or g.hole == null:
			return
		var sz := size
		var fage: float = hud._t - hud._flash_born
		if fage < 0.6:
			draw_rect(Rect2(Vector2.ZERO, sz), Color(hud._flash_col, 0.28 * hud._flash_k * (1.0 - fage / 0.6)))
		_draw_top(g, sz)
		_draw_board(g, sz)
		if g.phase != GolfServer.Phase.RESULTS:
			_draw_feed(g, sz)
		_draw_meter(g, sz)
		# Callouts belong to the hole in play: never over the scorecard or the podium.
		if g.phase != GolfServer.Phase.HOLE_OVER and g.phase != GolfServer.Phase.RESULTS:
			_draw_bigs(sz)
		if hud._t < hud._banner_until:
			var a := clampf(hud._banner_until - hud._t, 0.0, 1.0)
			_text(hud._banner, Vector2(0, sz.y - 70), 18, Color(hud._banner_col, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x - GolfHud.BOARD_W)
		match g.phase:
			GolfServer.Phase.WARMUP:
				_draw_warmup(g, sz)
			GolfServer.Phase.INTRO:
				_draw_intro(g, sz)
			GolfServer.Phase.HOLE_OVER:
				_draw_card(g, sz)
			GolfServer.Phase.RESULTS:
				_draw_results(g, sz)
				_draw_feed(g, sz)  # over the podium's dark layer: "Next match: normal bots" was grey on grey
		if g.phase == GolfServer.Phase.PLAY and hud._t - hud._go_born < 1.0:
			var age: float = hud._t - hud._go_born
			var a := clampf((1.0 - age) / 0.3, 0.0, 1.0)
			_plated("PUTT!", (sz.x - GolfHud.BOARD_W) * 0.5, sz.y * 0.42, int(56 * (1.0 + 0.3 * maxf(0.0, 1.0 - age / 0.2))), GolfHud.GOLD, a)

	func _draw_top(g: Node, sz: Vector2) -> void:
		var w := sz.x - GolfHud.BOARD_W - 30.0
		var r := Rect2(14, 10, w, 46)
		_panel(r)
		_text("PUTTLINE", Vector2(28, 42), 20, GolfHud.ACCENT, true)
		var h: GolfHole = g.hole
		var n: int = g.plan.count
		var head := "HOLE %d / %d   %s" % [g.hole_no + 1, n, h.name.to_upper()]
		if g.phase == GolfServer.Phase.WARMUP:
			head = "WARM-UP  ·  PRACTICE GREEN" if g.practice else "WARM-UP  ·  practice on hole 1"
		_text(head, Vector2(160, 41), 19, UiTheme.TEXT)
		_text("PAR %d   ·   LIMIT %d" % [h.par, h.limit], Vector2(r.end.x - 360, 41), 16, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, 220)
		var left: float = g.phase_left
		var playing: bool = g.phase == GolfServer.Phase.PLAY
		var col := UiTheme.TEXT
		if playing and left < 10.0:
			col = UiTheme.ACCENT if fmod(hud._t, 0.5) < 0.3 else UiTheme.TEXT
		elif playing and g.hurried:
			col = UiTheme.ACCENT_2
		var t := ""
		if playing or g.phase == GolfServer.Phase.WARMUP:
			t = GolfHud.clock(left)
		elif g.phase == GolfServer.Phase.INTRO:
			t = GolfHud.clock(h.time_limit)  # the clock this hole gets, waiting to start
			col = UiTheme.MUTED
		if t != "":
			_text(t, Vector2(r.end.x - 120, 44), 28, col, true, HORIZONTAL_ALIGNMENT_RIGHT, 106)
		if playing and g.hurried:
			_text("HURRY!", Vector2(r.end.x - 120, 72), 14, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_RIGHT, 106, 5)

	## The scoreboard: everyone, best total first; this hole live.
	func _draw_board(g: Node, sz: Vector2) -> void:
		var x := sz.x - GolfHud.BOARD_W - 10.0
		var ids: Array = g.roster.keys()
		var strokes := {}
		var state := {}
		for r: Array in g.rows:
			strokes[int(r[0])] = int(r[4])
			state[int(r[0])] = int(r[3])
		var live: bool = g.phase == GolfServer.Phase.PLAY or g.phase == GolfServer.Phase.INTRO
		ids.sort_custom(func(a: int, b: int) -> bool:
			var ta: int = g.to_par_of(a)
			var tb: int = g.to_par_of(b)
			if ta != tb:
				return ta < tb
			return int(strokes.get(a, 0)) < int(strokes.get(b, 0)) if live else a < b)
		var h := 58.0 + ids.size() * 34.0
		var r := Rect2(x, 10, GolfHud.BOARD_W, h)
		_panel(r)
		_text("SCORES", Vector2(x + 16, 34), 14, UiTheme.MUTED, true)
		_text("PUTTS", Vector2(x + 150, 34), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 40)
		_text("VS PAR", Vector2(x + 192, 34), 11, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 50)
		var y := 66.0
		var place := 0
		var last_tp := -999
		for i in range(ids.size()):
			var id: int = ids[i]
			var info: Dictionary = g.roster[id]
			var col: Color = g.color_of(id)
			var tp: int = g.to_par_of(id)
			if tp != last_tp:
				place = i + 1
				last_tp = tp
			if g.is_local(id):
				draw_rect(Rect2(x + 4, y - 22, GolfHud.BOARD_W - 8, 30), Color(col, 0.2))
			_text(str(place), Vector2(x + 10, y), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 16, 3)
			draw_circle(Vector2(x + 38, y - 6), 8.0, col.darkened(0.3))
			draw_circle(Vector2(x + 37, y - 7), 6.8, col)
			var nm: String = g.label_of(id)
			_text(nm, Vector2(x + 52, y), 15, Color.WHITE if not bool(info.bot) else Color(1, 1, 1, 0.78), false, HORIZONTAL_ALIGNMENT_LEFT, 98, 4)
			# This hole.
			var st: int = state.get(id, -1)
			var s: int = strokes.get(id, 0)
			var cell := ""
			var ccol := UiTheme.TEXT
			if g.phase == GolfServer.Phase.HOLE_OVER or g.phase == GolfServer.Phase.RESULTS:
				var sc: PackedInt32Array = info.scores
				if g.hole_no < sc.size() and sc[g.hole_no] > 0:
					cell = str(sc[g.hole_no])
					ccol = _score_col(sc[g.hole_no], g.hole.par)
			elif g.phase != GolfServer.Phase.WARMUP:
				cell = str(s)
				if st == GolfPhysics.State.SUNK:
					ccol = _score_col(s, g.hole.par)
					draw_circle(Vector2(x + 182, y - 6), 4.0, GolfHud.GOLD)
				elif st == GolfPhysics.State.OUT:
					cell = str(GolfPhysics.unfinished_score(s, g.hole.limit))
					ccol = UiTheme.ACCENT
				elif st == GolfPhysics.State.REST or st == -1:
					ccol = UiTheme.MUTED
			_text(cell, Vector2(x + 150, y), 16, ccol, true, HORIZONTAL_ALIGNMENT_CENTER, 40, 4)
			_text(GolfConfig.to_par_text(tp), Vector2(x + 192, y), 17, _par_col(tp), true, HORIZONTAL_ALIGNMENT_CENTER, 50, 4)
			y += 34.0

	func _score_col(s: int, par: int) -> Color:
		if s == 1:
			return GolfHud.GOLD
		if s < par:
			return GolfHud.ACCENT
		if s == par:
			return UiTheme.TEXT
		return Color("#ff9a7a")

	func _par_col(d: int) -> Color:
		return GolfHud.ACCENT if d < 0 else (UiTheme.TEXT if d == 0 else Color("#ffb59e"))

	func _draw_feed(g: Node, sz: Vector2) -> void:
		var y: float = 90.0 + g.roster.size() * 34.0
		var x := sz.x - GolfHud.BOARD_W - 10.0
		for f: Array in hud._feed:
			var age: float = hud._t - float(f[2])
			var a := clampf((GolfHud.FEED_LIFE - age) / 1.0, 0.0, 1.0)
			# On a dark strip: bright theme backdrops (the dunes) swallowed gold text.
			# The player's colour as a bar, the text light: a blue name on the navy strip was hard to read.
			var tw := minf(GolfHud.BOARD_W, hud._bold.get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 22.0)
			draw_style_box(UiTheme.box(Color(0.04, 0.06, 0.08, 0.9 * a), Color.TRANSPARENT, 6, 0, 0), Rect2(x, y - 16, tw, 22))
			draw_rect(Rect2(x, y - 16, 5, 22), Color(f[1], a))
			_text(str(f[0]), Vector2(x + 13, y), 14, Color((f[1] as Color).lerp(Color.WHITE, 0.6), a), false, HORIZONTAL_ALIGNMENT_LEFT, GolfHud.BOARD_W - 22, 4)
			y += 25.0

	## Bottom bar: power meter, the stroke, the controls.
	func _draw_meter(g: Node, sz: Vector2) -> void:
		if g.phase == GolfServer.Phase.RESULTS:
			return
		var w := sz.x - GolfHud.BOARD_W - 30.0
		var r := Rect2(14, sz.y - 50, w, 40)
		_panel(r)
		var me: Array = g.my_row()
		var strokes := int(me[4]) if not me.is_empty() else 0
		var st := int(me[3]) if not me.is_empty() else -1
		var label := ""
		if g.phase == GolfServer.Phase.WARMUP:
			label = "PRACTICE"
		elif st == GolfPhysics.State.SUNK:
			label = "IN THE CUP  ·  %d" % strokes
		elif st == GolfPhysics.State.OUT:
			label = "PICKED UP"
		else:
			label = "STROKE %d / %d" % [mini(strokes + 1, g.hole.limit), g.hole.limit]
		_text(label, Vector2(28, sz.y - 23), 16, GolfHud.ACCENT if st == GolfPhysics.State.SUNK else UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT, 200, 4)
		# The meter.
		var mr := Rect2(230, sz.y - 40, 260, 20)
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.2), 6, 1, 0), mr)
		var pw: float = g.power if g.charging else 0.0
		if pw > 0.0:
			var fill := Rect2(mr.position + Vector2(2, 2), Vector2((mr.size.x - 4) * pw, mr.size.y - 4))
			draw_style_box(UiTheme.box(Color(1.0, 1.0 - pw * 0.65, 0.3 - pw * 0.25), Color.TRANSPARENT, 4, 0, 0), fill)
		for k in range(1, 4):
			var tx := mr.position.x + mr.size.x * k / 4.0
			draw_line(Vector2(tx, mr.position.y + 3), Vector2(tx, mr.end.y - 3), Color(1, 1, 1, 0.18), 1.0)
		_text("POWER", Vector2(mr.position.x, mr.position.y - 2), 10, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
		var help := ""
		if not g.seats.is_empty():
			# The couch: everyone's keys, short.
			var bits: Array = ["P1 mouse / W A S D"]
			for seat: GolfSeat in g.seats:
				bits.append("P%d %s" % [seat.slot + 1, {"keys_b": "arrows", "keys_c": "I J K L"}.get(seat.device, "pad %d" % (seat.pad() + 1))])
			help = "  ·  ".join(bits) + ":  hold to power, let go to putt"
		elif g.p1_pad():
			help = "Stick: aim  ·  hold A / RT: power, let go: putt  ·  B: cancel"
		else:
			help = "Mouse or A D: aim  ·  hold click / SPACE: power, let go: putt  ·  right click: cancel"
		_text(help, Vector2(505, sz.y - 24), 13, Color(1, 1, 1, 0.6), false, HORIZONTAL_ALIGNMENT_LEFT, w - 500, 4)

	func _draw_bigs(sz: Vector2) -> void:
		var g: Node = hud.golf
		var cx := sz.x - GolfHud.BOARD_W
		# Lay the stack out: [size px, alpha, entry] with each plate's height.
		var items: Array = []
		var total := 0.0
		for b: Array in hud._bigs:
			var age: float = hud._t - float(b[2])
			var a := clampf((float(b[3]) - age) / 0.4, 0.0, 1.0)
			var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - age / 0.16)
			var px := int(46 * float(b[4]) * pop)
			var hgt := px * 1.3 + (44.0 if str(b[5]) != "" else 0.0)
			items.append([px, a, b, hgt])
			total += hgt + 8.0
		if items.is_empty():
			return
		# Where the play is: balls still rolling or to putt, and the cup while anyone plays.
		var live: Array = []
		for r: Array in g.rows:
			var st := int(r[3])
			if st != GolfPhysics.State.SUNK and st != GolfPhysics.State.OUT:
				live.append(g.to_screen(r[1]))
		if not live.is_empty():
			live.append(g.to_screen(g.hole.cup))
		var top_y := 66.0
		var bottom_y := sz.y - 58.0 - total
		var hits_top := _hits(live, top_y, total, cx)
		var hits_bottom := _hits(live, bottom_y, total, cx)
		if hud._callouts_top and hits_top > 0 and hits_bottom < hits_top:
			hud._callouts_top = false
		elif not hud._callouts_top and hits_bottom > 0 and hits_top < hits_bottom:
			hud._callouts_top = true
		var y := top_y if hud._callouts_top else bottom_y
		for it: Array in items:
			var b: Array = it[2]
			var px: int = it[0]
			_plated(str(b[0]), cx * 0.5, y + px * 0.98, px, b[1], float(it[1]))
			if str(b[5]) != "":
				var sub: String = b[5]
				var w := hud._heavy.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 48.0
				var pr := Rect2(cx * 0.5 - w * 0.5, y + px * 1.3 + 6.0, w, 38)
				var a: float = it[1]
				draw_style_box(UiTheme.box(Color(0.05, 0.06, 0.09, 0.92 * a), Color(b[6], 0.8 * a), 19, 2, 0), pr)
				_text(sub, Vector2(pr.position.x, pr.position.y + 28), 24, Color(b[6], a), true, HORIZONTAL_ALIGNMENT_CENTER, w, 6)
			y += float(it[3]) + 8.0

	## How many of `pts` a callout stack from `y`, `h` tall, would cover.
	func _hits(pts: Array, y: float, h: float, cx: float) -> int:
		var band := Rect2(cx * 0.5 - 340.0, y - 22.0, 680.0, h + 44.0)
		var n := 0
		for p: Vector2 in pts:
			if band.has_point(p):
				n += 1
		return n

	func _draw_warmup(g: Node, sz: Vector2) -> void:
		var cx := (sz.x - GolfHud.BOARD_W) * 0.5
		var holes: int = g.plan.count
		var plan: GolfPlan = g.plan
		var when := "tee off in %d" % ceili(g.phase_left)
		if g.phase_left <= 0.0 and not plan.ready(g.hole_no if g.server == null else g.server.hole_no):
			when = "laying out hole 1 ..."
		var what := "%s: a new %d-hole course" % [plan.title(), holes] if plan.is_generated() else "%d holes" % holes
		var line := "Practice putts  ·  %s  ·  %s" % [what, when]
		# The panel fits the line (course names differ in length).
		var w := maxf(460.0, hud._bold.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 48.0)
		var r := Rect2(cx - w * 0.5, 74, w, 96)
		_panel(r, 0.82)
		_text("WARM-UP", Vector2(r.position.x, r.position.y + 38), 30, GolfHud.ACCENT, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		_text(line, Vector2(r.position.x, r.position.y + 64), 15, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var hint := "Friends on your network can join now."
		if g.server != null:
			hint = "%s: start now  ·  friends on your network can still join" % ("X" if g.p1_pad() else "ENTER")
		_text(hint, Vector2(r.position.x, r.position.y + 86), 13, UiTheme.DASH, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

	func _draw_intro(g: Node, sz: Vector2) -> void:
		var age: float = hud._t - hud._intro_born
		var a := clampf(age / 0.25, 0.0, 1.0) * clampf(g.phase_left / 0.4, 0.0, 1.0)
		var cx := (sz.x - GolfHud.BOARD_W) * 0.5
		var slide := (1.0 - ease(clampf(age / 0.35, 0.0, 1.0), 0.3)) * 60.0
		var h: GolfHole = g.hole
		# A long hint wraps to a second line (the card grows) rather than running off it.
		var two := hud._bold.get_string_size(h.blurb, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x > 480.0
		var r := Rect2(cx - 260 + slide, sz.y * 0.5 - 92, 520, 184 + (20 if two else 0))
		_panel(Rect2(r.position, r.size), 0.94 * a, Color(GolfHud.ACCENT, 0.6 * a))
		_text("HOLE %d" % (g.hole_no + 1), Vector2(r.position.x, r.position.y + 58), 50, Color(GolfHud.GOLD, a), true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 8)
		_text(h.name.to_upper(), Vector2(r.position.x, r.position.y + 94), 24, Color(1, 1, 1, a), true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 6)
		_text("PAR %d   ·   %d STROKES MAX   ·   %d SECONDS" % [h.par, h.limit, int(h.time_limit)], Vector2(r.position.x, r.position.y + 126), 15, Color(UiTheme.ACCENT_2, a), false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var bcol := Color(UiTheme.MUTED.lightened(0.2), a)
		var bat := Vector2(r.position.x + 20, r.position.y + 156)
		draw_multiline_string_outline(hud._bold, bat, h.blurb, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 40, 15, 2, 6, Color(0, 0, 0, 0.7 * a))
		draw_multiline_string(hud._bold, bat, h.blurb, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 40, 15, 2, bcol)

	## The scorecard after a hole: every hole so far, this one lit.
	func _draw_card(g: Node, sz: Vector2) -> void:
		var age: float = hud._t - hud._phase_born
		var a := clampf(age / 0.3, 0.0, 1.0)
		var cw := sz.x - GolfHud.BOARD_W - 60.0
		var n: int = g.plan.count
		var col_w := minf(54.0, (cw - 260.0) / (n + 1))
		var ids: Array = g.roster.keys()
		ids.sort_custom(func(x: int, y: int) -> bool: return g.to_par_of(x) < g.to_par_of(y) if g.to_par_of(x) != g.to_par_of(y) else x < y)
		var tw := 200.0 + col_w * (n + 1) + 60.0
		var r := Rect2((sz.x - GolfHud.BOARD_W - tw) * 0.5, 80, tw, 156 + ids.size() * 34.0)
		_panel(r, 0.9 * a)
		_text("SCORECARD", Vector2(r.position.x + 20, r.position.y + 36), 22, Color(GolfHud.ACCENT, a), true)
		_text(g.plan.title().to_upper(), Vector2(r.position.x + 200, r.position.y + 34), 14, Color(UiTheme.MUTED, a))
		# Who took this hole, loud.
		var best := 99
		var who: Array = []
		for id: int in ids:
			var hs: PackedInt32Array = g.roster[id].scores
			if g.hole_no < hs.size() and hs[g.hole_no] > 0:
				if hs[g.hole_no] < best:
					best = hs[g.hole_no]
					who = [id]
				elif hs[g.hole_no] == best:
					who.append(id)
		if not who.is_empty():
			var won := "HOLE %d TO %s  ·  %d" % [g.hole_no + 1, g.label_of(who[0]).to_upper(), best]
			if who.size() > 1:
				won = "HOLE %d SHARED BY %d  ·  %d" % [g.hole_no + 1, who.size(), best]
			if who.size() > 1 and who.has(Net.local_id) and g.couch.is_empty():
				won = "HOLE %d SHARED: YOU AND %d MORE  ·  %d" % [g.hole_no + 1, who.size() - 1, best]
			var mine_too: bool = who.has(Net.local_id)
			_text(won, Vector2(r.position.x, r.end.y - 40), 20, Color(GolfHud.GOLD if mine_too else UiTheme.TEXT, a), true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 5)
		var hx := r.position.x + 200.0
		var hy := r.position.y + 66.0
		for i in range(n):
			var hc := UiTheme.TEXT if i == g.hole_no else UiTheme.MUTED
			_text(str(i + 1), Vector2(hx + i * col_w, hy), 14, Color(hc, a), true, HORIZONTAL_ALIGNMENT_CENTER, col_w, 3)
			_text("par %d" % g.plan.par(i), Vector2(hx + i * col_w, hy + 14), 10, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_CENTER, col_w, 2)
		_text("TOT", Vector2(hx + n * col_w, hy), 14, Color(UiTheme.TEXT, a), true, HORIZONTAL_ALIGNMENT_CENTER, col_w + 20, 3)
		draw_rect(Rect2(hx + g.hole_no * col_w + 2, hy - 18, col_w - 4, 40 + ids.size() * 34.0), Color(1, 1, 1, 0.06 * a))
		var y := hy + 48.0
		for id: int in ids:
			var info: Dictionary = g.roster[id]
			var col: Color = g.color_of(id)
			if g.is_local(id):
				draw_rect(Rect2(r.position.x + 8, y - 22, r.size.x - 16, 30), Color(col, 0.16 * a))
			draw_circle(Vector2(r.position.x + 30, y - 6), 7.0, Color(col, a))
			_text(g.label_of(id), Vector2(r.position.x + 46, y), 16, Color(1, 1, 1, a), false, HORIZONTAL_ALIGNMENT_LEFT, 150, 4)
			var sc: PackedInt32Array = info.scores
			for i in range(mini(n, sc.size())):
				if sc[i] <= 0:
					continue
				var c := _score_col(sc[i], g.plan.par(i))
				var pop := 1.0
				if i == g.hole_no:
					pop = 1.0 + 0.4 * maxf(0.0, 1.0 - (age - 0.2) / 0.2) if age > 0.2 else 0.0
				if pop > 0.0:
					_text(str(sc[i]), Vector2(hx + i * col_w, y), int(17 * pop), Color(c, a), true, HORIZONTAL_ALIGNMENT_CENTER, col_w, 4)
			_text("%d" % g.total_of(id), Vector2(hx + n * col_w, y), 17, Color(1, 1, 1, a), true, HORIZONTAL_ALIGNMENT_CENTER, col_w + 20, 4)
			_text(GolfConfig.to_par_text(g.to_par_of(id)), Vector2(hx + n * col_w + 40, y), 15, Color(_par_col(g.to_par_of(id)), a), false, HORIZONTAL_ALIGNMENT_CENTER, 50, 4)
			y += 34.0
		var next := "Next: hole %d in %d" % [g.hole_no + 2, ceili(g.phase_left)] if g.hole_no + 1 < n else "Final standings in %d" % ceili(g.phase_left)
		if g.hole_no + 1 < n and g.phase_left <= 0.0 and not (g.plan as GolfPlan).ready(g.hole_no + 1):
			next = "Laying out hole %d ..." % (g.hole_no + 2)
		_text(next, Vector2(r.position.x, r.end.y - 14), 14, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

	## The podium: the winner in the middle, then the table.
	func _draw_results(g: Node, sz: Vector2) -> void:
		var rows: Array = hud._results
		if rows.is_empty():
			return
		var age: float = hud._t - hud._results_born
		var a := clampf(age / 0.35, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.03, 0.04, 0.84 * a))
		var champ: Array = rows[0]
		var ccol: Color = Player.COLORS[clampi(int(champ[2]), 0, 7)]
		var cx := sz.x * 0.5
		var me_won: bool = int(champ[0]) == Net.local_id and g.couch.is_empty()
		var why := GolfHud.tie_reason(g, rows)
		var dead_heat := why.begins_with("level on every hole")
		if dead_heat:
			# Level on every hole too: say so, first place is shared.
			var names := "%s AND %s" % [g.label_of(int(champ[0]), str(champ[1])).to_upper(), g.label_of(int(rows[1][0]), str(rows[1][1])).to_upper()]
			_text("YOU TIE FOR 1ST!" if names.contains("YOU") else names + " TIE", Vector2(0, 92), 52, Color(GolfHud.GOLD if names.contains("YOU") else ccol, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
		elif me_won:
			# Confetti over the whole podium.
			for i in range(70):
				var px := fmod(i * 137.5 + sin(hud._t + i) * 14.0, sz.x)
				var py := fmod(i * 91.0 + age * (110.0 + (i % 5) * 35.0), sz.y + 40.0) - 20.0
				var pc: Color = [GolfHud.GOLD, Color("#ff7aa8"), Color("#5fd3ff"), GolfHud.ACCENT, Color.WHITE][i % 5]
				var d := Vector2.from_angle(hud._t * 3.0 + i) * 5.0
				draw_line(Vector2(px, py) - d, Vector2(px, py) + d, Color(pc, a), 4.0)
			var pulse := 1.0 + 0.04 * sin(hud._t * 5.0)
			_text("YOU WIN!", Vector2(0, 98), int(68 * pulse), Color(GolfHud.GOLD, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 12)
		if not me_won and not dead_heat:
			_text("%s WINS" % g.label_of(int(champ[0]), str(champ[1])).to_upper(), Vector2(0, 92), 52, Color(ccol, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
		var sub := "%d strokes  ·  %s  ·  %s" % [int(champ[4]), GolfConfig.to_par_text(int(champ[5])), g.plan.title()]
		if me_won and rows.size() > 1:
			var by := int(rows[1][4]) - int(champ[4])
			sub = "%d strokes  ·  %s  ·  %s" % [int(champ[4]), "won by %d stroke%s" % [by, "" if by == 1 else "s"] if by > 0 else "level on strokes", g.plan.title()]
		if not me_won and g.couch.is_empty():
			# How close it was.
			for i in range(1, rows.size()):
				if int(rows[i][0]) == Net.local_id:
					var behind := int(rows[i][4]) - int(champ[4])
					sub = "YOU: %s  ·  %s" % [GolfHud.place(i + 1), "level on strokes" if behind <= 0 else "%d stroke%s behind" % [behind, "" if behind == 1 else "s"]]
		_text(sub, Vector2(0, 128), 20 if sub.begins_with("YOU") else 18, Color(GolfHud.GOLD if sub.begins_with("YOU") else UiTheme.TEXT, a), sub.begins_with("YOU"), HORIZONTAL_ALIGNMENT_CENTER, sz.x, 5)
		var line_y := 152.0
		if why != "":
			# A tie on strokes is settled out loud (audit 4: Bogey got gold over Tee on 7 each, no reason given).
			_text(why, Vector2(0, line_y), 16, Color(GolfHud.GOLD.lerp(Color.WHITE, 0.4), a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 4)
			line_y += 22.0
		var again := "Rematch in %d" % ceili(g.phase_left)
		if g.phase_left <= 0.0 and g.server != null and g.server.next_plan != null and not g.server.next_plan.ready(0):
			again = "Laying out the next course ..."
		if g.server != null:
			again += "  ·  %s: rematch now" % ("X" if g.p1_pad() else "ENTER")
		elif Party.active():
			again += "  ·  the party host picks: rematch, or back to the party"
		_text(again, Vector2(0, line_y), 14, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		var order := [1, 0, 2]
		var heights := [110.0, 160.0, 80.0]
		var bw := 170.0
		var base_y := 400.0 + (line_y - 152.0)  # below the tie line when there is one
		for i in range(3):
			var idx: int = order[i]
			if idx >= rows.size():
				continue
			var rise := clampf((age - 0.3 - i * 0.15) / 0.4, 0.0, 1.0)
			var row: Array = rows[idx]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var hgt: float = heights[i] * ease(rise, 0.4)
			var x := cx + (i - 1) * (bw + 14.0) - bw * 0.5
			var pr := Rect2(x, base_y - hgt, bw, hgt)
			draw_style_box(UiTheme.box(col.darkened(0.45), col, 6, 2, 0), pr)
			_text(str(idx + 1), Vector2(x, base_y - 14), 40, Color(1, 1, 1, 0.5 * rise), true, HORIZONTAL_ALIGNMENT_CENTER, bw)
			if rise > 0.0:
				var top := Vector2(x + bw * 0.5, base_y - hgt - 24.0)
				if idx == 0:
					draw_circle(top, 30.0 + 3.0 * sin(hud._t * 4.0), Color(GolfHud.GOLD, 0.2 * rise))
				draw_circle(top + Vector2(3, 4), 16.0, Color(0, 0, 0, 0.35 * rise))
				draw_circle(top, 16.0, Color(col.darkened(0.3), rise))
				draw_circle(top - Vector2(1, 1), 14.0, Color(col, rise))
				draw_circle(top - Vector2(5, 6), 5.0, Color(1, 1, 1, 0.7 * rise))
				_text(g.label_of(int(row[0]), str(row[1])), Vector2(x - 20, top.y - 26), 18, Color(1, 1, 1, rise), false, HORIZONTAL_ALIGNMENT_CENTER, bw + 40)
				_text("%d  (%s)" % [int(row[4]), GolfConfig.to_par_text(int(row[5]))], Vector2(x, base_y - hgt + 26), 16, Color(1, 1, 1, 0.85 * rise), true, HORIZONTAL_ALIGNMENT_CENTER, bw, 4)
		var tx := cx - 260.0
		var ty := base_y + 36.0
		_text("STROKES", Vector2(tx + 300, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
		_text("TO PAR", Vector2(tx + 390, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 70)
		_text("HOLED", Vector2(tx + 460, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 70)
		for i in range(rows.size()):
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var y := ty + 10.0 + 28.0 * (i + 1)
			if int(row[0]) == Net.local_id:
				draw_rect(Rect2(tx - 10, y - 20, 560, 27), Color(col, 0.18))
			draw_circle(Vector2(tx + 10, y - 7), 7.0, col)
			_text("%d.  %s%s" % [i + 1, g.label_of(int(row[0]), str(row[1])), "  (bot)" if bool(row[3]) else ""], Vector2(tx + 28, y), 16, Color.WHITE)
			_text(str(row[4]), Vector2(tx + 300, y), 16, GolfHud.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, 90)
			_text(GolfConfig.to_par_text(int(row[5])), Vector2(tx + 390, y), 16, _par_col(int(row[5])), false, HORIZONTAL_ALIGNMENT_CENTER, 70)
			_text("%d/%d" % [int(row[6]), g.plan.count], Vector2(tx + 460, y), 16, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 70)
