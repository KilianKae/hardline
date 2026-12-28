class_name SwerveHud
extends CanvasLayer
## Swerveline's screen layer: the scoreboard down the right (points, the
## target and the 2-point lead, who is still going), the countdown with the
## arena's name, callouts (always on a solid dark plate), the feed, your
## effects with their time left, the replay tag, the round card (YOU WIN THE
## ROUND! or how close you came), the match podium and the pause menu.

const GOLD := Color("#ffd24a")
const FEED_LIFE := 4.5
const PANEL_W := 290.0
## The HUD's homes: the column right of the arena (scoreboard, callouts, the
## feed at its foot) and the strip under it (the countdown hint, your
## effects, YOU'RE OUT / SPIRIT, banners). Nothing goes over the arena.
const TOP_PAD := 12.0
const STRIP_H := 64.0
## At most this many callouts at once: the newest replaces the oldest.
const MAX_CALLOUTS := 2

## Where the arena is drawn: left of the column, above the strip.
static func play_rect(vp: Vector2) -> Rect2:
	return Rect2(16.0, TOP_PAD, vp.x - PANEL_W - 28.0, vp.y - TOP_PAD - STRIP_H)

## The replay's open screen: under its title, above the round card.
static func replay_rect(vp: Vector2) -> Rect2:
	return Rect2(16.0, 70.0, vp.x - PANEL_W - 28.0, vp.y - 70.0 - 186.0)

var game: Node
var _canvas: Canvas
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _heavy: Font
var _bold: Font
var _t := 0.0
var _feed: Array = []       # [text, color, born]
var _bigs: Array = []       # [text, color, born, life, sub]
var _pops: Array = []       # [world, text, color, born, large]
var _banner := ""
var _banner_col := Color.WHITE
var _banner_until := 0.0
var _arena_name := ""
var _arena_born := -10.0
var _go_born := -10.0
var _count_born := -10.0
var _duel_born := -10.0
var _round_born := -10.0
var _round_title := ""
var _round_sub := ""
var _round_col := Color.WHITE
var _round_rows: Array = []
var _results: Array = []
var _results_born := -10.0
var _results_hidden := false
var _replay := false
var replay_title := "REPLAY  ·  THE FINAL CRASH"
var _point_born := -10.0
## Where the scoreboard ends (screen y): live callouts go under it.
var _board_end := 300.0
var _last_count := -1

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
	if _feed.size() > 3:
		_feed.pop_front()

func banner(text: String, col: Color, secs := 5.0) -> void:
	_banner = text
	_banner_col = col
	_banner_until = _t + secs

func big(text: String, col: Color, life := 1.3, sub := "") -> void:
	_push([text, col, _t, life, sub, false])

## A cut-off: louder and longer than a big, with its sub kept (who got the bonus).
func cut(text: String, col: Color, sub: String) -> void:
	_bigs = _bigs.filter(func(b: Array) -> bool: return not str(b[0]).contains("CRASHED"))
	_push([text, col, _t, 2.4, sub, true])

## A small one about your own head (CLOSE SHAVE!, THREADED IT!): it goes in
## the column too, and never pushes out a cut-off still fresh.
func pop_at(_world: Vector2, text: String, col: Color, _large := false) -> void:
	if _bigs.size() >= MAX_CALLOUTS:
		for b: Array in _bigs:
			if not bool(b[5]) or _t - float(b[2]) > 1.0:
				_bigs.erase(b)
				break
		if _bigs.size() >= MAX_CALLOUTS:
			return
	_push([text, col, _t, 1.1, "", false, true])

## The newest callout replaces the oldest.
func _push(b: Array) -> void:
	_bigs.append(b)
	while _bigs.size() > MAX_CALLOUTS:
		_bigs.pop_front()

func point_pop() -> void:
	_point_born = _t

func duel() -> void:
	_duel_born = _t
	# The duel is the news now: no CRASHED plate stacked over it.
	_bigs = _bigs.filter(func(b: Array) -> bool: return not str(b[0]).contains("CRASHED"))
	big("DUEL!", Color("#ff6a3a"), 1.8, "the last two · the pace picks up")

func round_setup(a: SwerveArena) -> void:
	_arena_name = a.name
	_arena_born = _t
	_round_born = -10.0
	_bigs.clear()
	_duel_born = -10.0

func countdown_start() -> void:
	_count_born = _t
	_last_count = -1

func go() -> void:
	_go_born = _t

func replay(on: bool) -> void:
	_replay = on
	if on:
		# The live round's callouts are old news by now.
		_bigs.clear()
		_pops.clear()
		_duel_born = -10.0

func phase_changed(_old: int, now: int) -> void:
	if now == SwerveServer.Phase.WARMUP or now == SwerveServer.Phase.COUNTDOWN:
		# A new round (or the rematch, which goes straight to its countdown):
		# the podium and last round's feed are gone.
		_results.clear()
		_results_hidden = false
		_feed.clear()

func round_over(rows: Array, winner: int) -> void:
	_round_rows = rows
	_round_born = _t
	_round_col = game.color_of_id(winner) if winner > 0 else UiTheme.MUTED
	var mine: Array = []
	for r: Array in rows:
		if game.is_local_id(int(r[0])):
			mine = r
	if winner <= 0:
		_round_title = "NOBODY MADE IT"
		_round_sub = "everyone crashed at once"
		return
	if game.is_you(winner):
		_round_title = "YOU WIN THE ROUND!"
		_round_col = GOLD
		_round_sub = "last one going  ·  +%d" % int(mine[1]) if not mine.is_empty() else "last one going"
		return
	var nm: String = game.name_of(winner)
	_round_title = "%s TAKES THE ROUND" % nm.to_upper()
	if not mine.is_empty() and not game.is_couch():
		var place := int(mine[3])
		var n := rows.size()
		_round_sub = "you were %s of %d  ·  +%d" % [RaceHud.ordinal(place).to_lower(), n, int(mine[1])]
		if place == 2 and n == 2:
			_round_sub = "%s outlasted you this time" % nm
		elif place == 2:
			_round_sub = "so close: you were the last one out  ·  +%d" % int(mine[1])
	else:
		_round_sub = "last one going"

func show_results(rows: Array) -> void:
	_results = rows
	_results_born = _t
	_results_hidden = false
	_round_born = -10.0
	# The podium stands alone: no round plates left behind it.
	_bigs.clear()
	_pops.clear()
	_feed.clear()
	_banner = ""

func hide_results() -> void:
	_results_hidden = true

# --- Pause -------------------------------------------------------------------------------------

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.theme = UiTheme.get_theme()
	_pause.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.96), UiTheme.PANEL_EDGE, 14, 1, 26))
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
	var note := UiTheme.label("The round keeps going behind this menu.", 14, UiTheme.MUTED)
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
		"online_note": "The round keeps going behind this menu.",
		"countdown": true,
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
	_pops = _pops.filter(func(p: Array) -> bool: return _t - float(p[3]) < 1.1)
	if game.phase == SwerveServer.Phase.COUNTDOWN:
		var n := int(ceil(game.phase_left / (SwerveServer.COUNTDOWN_TIME / 3.0)))
		n = clampi(n, 1, 3)
		if n != _last_count:
			_last_count = n
			Audio.flat("sw_beep", -6.0, 0.0, 1.0)
	_canvas.queue_redraw()

class Canvas extends Control:
	var hud: SwerveHud

	func _text(t: String, at: Vector2, size_px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 6) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0:
			draw_string_outline(f, at, t, align, width, size_px, outline, Color(0, 0, 0, 0.95 * col.a))
		draw_string(f, at, t, align, width, size_px, col)

	func _panel(r: Rect2, alpha := 0.9, edge := Color(1, 1, 1, 0.1), radius := 10) -> void:
		draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.06, alpha), edge, radius, 1, 0), r)

	## A callout on a solid dark plate with a coloured edge and top stripe.
	## With max_w the title shrinks to fit and the sub wraps (up to 2 lines).
	func _callout(t: String, cx: float, y: float, size_px: int, col: Color, a: float, sub := "", sub_col := UiTheme.TEXT, plate := 0.95, max_w := -1.0, sub_px := 20) -> Rect2:
		if a <= 0.01:
			return Rect2()
		if max_w > 0.0:
			while size_px > 14 and hud._heavy.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > max_w - 40.0:
				size_px -= 1
		var w := hud._heavy.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var lines: Array = []
		if sub != "":
			lines = [sub] if max_w <= 0.0 else _wrap(sub, sub_px, max_w - 36.0, 2)
			for ln: String in lines:
				w = maxf(w, hud._bold.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_px).x)
		w += 72.0 if max_w <= 0.0 else 36.0
		if max_w > 0.0:
			w = minf(w, max_w)
		var line_h := sub_px + 8.0
		var h := size_px * 1.15 + 22.0 + (14.0 + line_h * lines.size() if not lines.is_empty() else 0.0)
		var r := Rect2(cx - w * 0.5, y - size_px * 0.95 - 12.0, w, h)
		_panel(r, plate * a, Color(col, 0.9 * a))
		draw_rect(Rect2(r.position.x + 12, r.position.y, w - 24, 4), Color(col, a))
		_text(t, Vector2(r.position.x, y), size_px, Color(col.lightened(0.15), a), true, HORIZONTAL_ALIGNMENT_CENTER, w, 8 if size_px > 30 else 5)
		var ly := y + 14.0 + line_h
		for ln: String in lines:
			_text(ln, Vector2(r.position.x, ly - 6.0), sub_px, Color(sub_col, a), false, HORIZONTAL_ALIGNMENT_CENTER, w, 4)
			ly += line_h
		return r

	## Words into lines no wider than `w` (the last one cut with an ellipsis).
	func _wrap(text: String, px: int, w: float, most: int) -> Array:
		var out: Array = []
		var cur := ""
		for word: String in text.split(" ", false):
			var next := word if cur == "" else cur + " " + word
			if cur != "" and hud._bold.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
				out.append(cur)
				cur = word
			else:
				cur = next
		if cur != "":
			out.append(cur)
		if out.size() > most:
			var last := " ".join(out.slice(most - 1))
			while last.length() > 1 and hud._bold.get_string_size(last + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
				last = last.substr(0, last.length() - 1)
			out = out.slice(0, most - 1)
			out.append(last.strip_edges() + "…")
		return out

	## A plate in the strip under the arena, centred on it (text shrunk to fit,
	## kept clear of `left`, where your effect chips are).
	func _strip(label: String, col: Color, edge: Color, left := 0.0, a := 1.0) -> void:
		var sz := size
		var play := SwerveHud.play_rect(sz)
		var room := play.size.x - maxf(0.0, left - play.position.x) - 10.0
		var fs := 18
		while fs > 12 and hud._bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 40.0 > room:
			fs -= 1
		var w := minf(room, hud._bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 40.0)
		var x := clampf(play.get_center().x - w * 0.5, maxf(play.position.x, left + 10.0), play.end.x - w)
		var y := sz.y - SwerveHud.STRIP_H + 10.0
		_panel(Rect2(x, y, w, 42), 0.94 * a, Color(edge, edge.a * a))
		_text(label, Vector2(x, y + 28), fs, Color(col, a), false, HORIZONTAL_ALIGNMENT_CENTER, w, 4)

	func _draw() -> void:
		var g: Node = hud.game
		var sz := size
		var t := hud._t
		var play := SwerveHud.play_rect(sz)
		var cx := play.get_center().x
		_duel_edge(g, sz)
		_board(g, sz)
		var chips_end := _effects(g, sz)
		var feed_top := _feed_lines(sz)
		var phase: int = g.phase
		# The strip under the arena: one plate at a time, most important first.
		var strip := ""
		var strip_col := UiTheme.TEXT
		var strip_edge := Color(1, 1, 1, 0.2)
		var strip_a := 1.0
		var round_label := "ROUND %d  ·  %s" % [g.round, hud._arena_name.to_upper()] if hud._arena_name != "" else "ROUND %d" % g.round
		if phase == SwerveServer.Phase.COUNTDOWN:
			strip = round_label
			if g.watching():
				strip += "  ·  you're watching this round"
			elif g.round <= 2 and not g.is_couch():
				strip += "  ·  steer with A / D, ← / → or the stick"
		elif phase == SwerveServer.Phase.PLAY and not hud._replay and t - hud._arena_born < 4.5:
			strip = round_label
			strip_a = clampf((4.5 - (t - hud._arena_born)) / 0.6, 0.0, 1.0)
		# Out, but the round goes on: say so, and how many are left.
		if phase == SwerveServer.Phase.PLAY and not hud._replay and not g.local_slots().is_empty() and not g.lv0_alive() and g.view.sim != null:
			var left_n: int = g.view.sim.alive_count()
			var ff: bool = g.fast_forwarding()
			var spirit := false
			var idle := false
			for slot: int in g.local_slots():
				var sh: SwerveSim.Head = g.view.sim.head(slot)
				if sh != null and sh.spirit:
					spirit = true
					idle = SwerveSim.spirit_idle(g.view.sim.burst_state(sh))
			strip = "YOU'RE OUT  ·  %d still going" % left_n if not g.is_couch() else "%d still going" % left_n
			if spirit:
				if g.is_couch():
					strip = "SPIRITS: keep steering to drop walls that cut them off  ·  %d left" % left_n
				elif idle:
					strip = "YOU'RE A SPIRIT  ·  STEER to drop walls in their path  ·  %d left" % left_n
				else:
					strip = "YOU'RE A SPIRIT  ·  keep steering: your walls still cut them off  ·  %d left" % left_n
			if ff:
				strip += "  ·  ONLY BOTS LEFT: FAST FORWARD ×2"
			strip_col = SwerveHud.GOLD if ff else UiTheme.TEXT
			strip_edge = Color(SwerveHud.GOLD if ff else UiTheme.MUTED, 0.7)
			strip_a = 1.0
		if hud._banner != "" and t < hud._banner_until:
			strip = hud._banner
			strip_col = hud._banner_col
			strip_edge = Color(hud._banner_col, 0.6)
			strip_a = 1.0
		if strip != "" and strip_a > 0.01:
			_strip(strip, strip_col, strip_edge, chips_end, strip_a)
		if phase == SwerveServer.Phase.COUNTDOWN:
			var n := clampi(int(ceil(g.phase_left / (SwerveServer.COUNTDOWN_TIME / 3.0))), 1, 3)
			# The middle of the arena: every start spot is out on the ring.
			# Just the number, on a small see-through plate, so whatever stands
			# in the middle shows before GO.
			_callout(str(n), cx, play.get_center().y + 10.0, 48, UiTheme.TEXT, 1.0, "", UiTheme.TEXT, 0.55)
		var go_age := t - hud._go_born
		if go_age < 0.6 and phase == SwerveServer.Phase.PLAY:
			# Where the countdown was, for a moment: nobody is near the middle yet.
			_callout("GO!", cx, play.get_center().y + 10.0, 64, SwerveView.SELF_COL, clampf((0.6 - go_age) / 0.25, 0.0, 1.0), "", UiTheme.TEXT, 0.7)
		# Callouts: in the column under the scoreboard, never over the arena.
		# At most MAX_CALLOUTS, the newest replacing the oldest.
		var col_x := sz.x - SwerveHud.PANEL_W * 0.5 - 2.0
		var col_w := SwerveHud.PANEL_W - 22.0
		var y := hud._board_end + 14.0
		for b: Array in hud._bigs:
			var age := t - float(b[2])
			var life := float(b[3])
			var a := clampf(minf(age / 0.08, (life - age) / 0.3), 0.0, 1.0)
			var label := str(b[0])
			var loud := bool(b[5])
			var minor := b.size() > 6 and bool(b[6])
			var size_px := 28 if loud else (20 if minor else 24)
			if loud:
				# Pops in: a quick overshoot so the whole table looks up.
				size_px = int(size_px * (1.0 + 0.3 * clampf(1.0 - age / 0.18, 0.0, 1.0)))
			var sub := str(b[4])
			# Room for it above the feed? Drop the sub first, then the callout.
			var need := size_px * 1.15 + 22.0 + (56.0 if sub != "" else 0.0)
			if y + need > feed_top - 6.0:
				sub = ""
				need = size_px * 1.15 + 22.0
				if y + need > feed_top - 6.0:
					break
			var r := _callout(label, col_x, y + size_px * 0.95 + 12.0, size_px, b[1] as Color, a, sub, UiTheme.TEXT, 0.97, col_w, 16)
			y += r.size.y + 10.0
		if hud._replay:
			var pulse := 0.6 + 0.4 * sin(t * 6.0)
			var label := hud.replay_title
			var fs := 22
			while fs > 14 and hud._heavy.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 60.0 > play.size.x:
				fs -= 1
			var w := hud._heavy.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 60.0
			_panel(Rect2(cx - w * 0.5, 16, w, 42), 0.95, Color(1, 0.3, 0.3, 0.8))
			draw_circle(Vector2(cx - w * 0.5 + 18, 37), 6.0, Color(1, 0.25, 0.25, pulse))
			_text(label, Vector2(cx - w * 0.5 + 12, 45), fs, UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_CENTER, w - 12, 5)
		# The round card, low, under the replay's open screen.
		if phase == SwerveServer.Phase.ROUND_END and hud._results.is_empty():
			var age := t - hud._round_born
			var a := clampf(age / 0.2, 0.0, 1.0)
			_callout(hud._round_title, cx, sz.y - 128.0, 40, hud._round_col, a, hud._round_sub, UiTheme.TEXT, 0.95, play.size.x)
		if phase == SwerveServer.Phase.WARMUP:
			var host: bool = g.server != null
			_callout("WAITING FOR PLAYERS", cx, play.get_center().y - 40.0, 40, UiTheme.TEXT, 1.0,
				"ENTER starts now" if host else "the host starts the match soon", UiTheme.MUTED)
		if not hud._results.is_empty() and not hud._results_hidden:
			_podium(g, sz)

	## Two left: the screen's edge pulses.
	func _duel_edge(g: Node, sz: Vector2) -> void:
		if g.phase != SwerveServer.Phase.PLAY or hud._duel_born < 0.0 or g.view.sim == null or g.view.sim.alive_count() != 2:
			return
		var pulse := 0.5 + 0.5 * sin(hud._t * 7.0)
		var c := Color(1.0, 0.35, 0.2, 0.18 + 0.14 * pulse)
		for i in range(6):
			var k := float(i) / 6.0
			var w := 6.0 + i * 6.0
			var cc := Color(c, c.a * (1.0 - k))
			draw_rect(Rect2(0, 0, sz.x, w), cc)
			draw_rect(Rect2(0, sz.y - w, sz.x, w), cc)
			draw_rect(Rect2(0, 0, w, sz.y), cc)
			draw_rect(Rect2(sz.x - w, 0, w, sz.y), cc)

	## The scoreboard down the right.
	func _board(g: Node, sz: Vector2) -> void:
		if not hud._results.is_empty() and not hud._results_hidden:
			return  # the podium has the table
		var x := sz.x - SwerveHud.PANEL_W + 6.0
		var w := SwerveHud.PANEL_W - 22.0
		var ids: Array = g.roster.keys()
		ids.sort_custom(func(a: int, b: int) -> bool:
			var ra: Dictionary = g.roster[a]
			var rb: Dictionary = g.roster[b]
			if int(ra.score) != int(rb.score):
				return int(ra.score) > int(rb.score)
			return a < b)
		var row_h := 50.0 if ids.size() <= 6 else 42.0
		if sz.y < 800.0:
			row_h = 44.0 if ids.size() <= 6 else 34.0
		var top := 16.0
		var h := 70.0 + ids.size() * (row_h + 6.0) + 8.0
		_panel(Rect2(x, top, w, h), 0.98)
		_text("SWERVELINE", Vector2(x + 16, top + 28), 20, Color("#7cf8ff"), true, HORIZONTAL_ALIGNMENT_LEFT, -1, 4)
		if int(g.round) > 0 and g.phase != SwerveServer.Phase.WARMUP:
			_text("ROUND %d" % g.round, Vector2(x + w - 116, top + 27), 15, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_RIGHT, 100, 3)
		var top_score := 0
		var second_score := 0
		for id2: int in ids:
			var sc := int((g.roster[id2] as Dictionary).score)
			if sc > top_score:
				second_score = top_score
				top_score = sc
			elif sc > second_score:
				second_score = sc
		var rule := "first to %d  ·  win by 2" % g.target
		var rule_col := UiTheme.MUTED
		if g.phase == SwerveServer.Phase.MATCH_END:
			rule = "MATCH OVER"
			rule_col = SwerveHud.GOLD
		elif top_score >= g.target:
			# Past the target: say what still decides it.
			var sudden: int = int(g.target) + maxi(4, ids.size() - 1)
			rule = "MATCH POINT  ·  win by 2  ·  any lead wins at %d" % sudden
			rule_col = SwerveHud.GOLD
		var rule_fs := 15
		while rule_fs > 10 and hud._bold.get_string_size(rule, HORIZONTAL_ALIGNMENT_LEFT, -1, rule_fs).x > w - 30:
			rule_fs -= 1
		_text(rule, Vector2(x + 16, top + 52), rule_fs, rule_col, false, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
		var y := top + 66.0
		var sim: SwerveSim = g.view.sim
		var leader := -1
		if not ids.is_empty():
			leader = int(ids[0])
		for id: int in ids:
			var info: Dictionary = g.roster[id]
			var col: Color = g.color_of_id(id)
			var mine: bool = g.is_local_id(id)
			var r := Rect2(x + 8, y, w - 16, row_h)
			draw_rect(r, Color(1, 1, 1, 0.07 if mine else 0.03))
			if mine:
				draw_rect(r, Color(col, 0.8), false, 2.0)
			draw_rect(Rect2(r.position, Vector2(6, row_h)), col)
			var slot: int = g.slot_of(id)
			var status := ""
			var alive := false
			if sim != null and slot >= 0 and slot < sim.heads.size() and g.phase in [SwerveServer.Phase.COUNTDOWN, SwerveServer.Phase.PLAY, SwerveServer.Phase.ROUND_END]:
				var hd := sim.head(slot)
				alive = hd != null and hd.alive
				# At the round's end the points just won take that spot.
				status = "" if alive or g.phase == SwerveServer.Phase.ROUND_END else "OUT"
			elif not bool(info.in_round) and g.phase == SwerveServer.Phase.PLAY:
				status = "WATCHING"
			# Upper case: the display font's lower-case i reads as an l.
			var nm: String = g.name_of(id).to_upper()
			_text(nm, Vector2(r.position.x + 16, r.position.y + row_h * 0.5 + 2), 19 if mine else 17, col.lightened(0.45) if mine else UiTheme.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT, w - 150, 3)
			if status != "":
				_text(status, Vector2(r.end.x - 170, r.position.y + row_h * 0.5 + 5), 11, SwerveView.RIVAL_COL if status == "OUT" else UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_RIGHT, 60, 2)
			# Score and its bar towards the target.
			# The total counts up live: points earned this round so far (one per
			# rival out while this head is still going) go straight onto it.
			var score := int(info.score)
			var live := false
			if g.phase == SwerveServer.Phase.PLAY and sim != null and slot >= 0 and slot < sim.heads.size():
				var hd2 := sim.head(slot)
				if hd2 != null:
					var gained := (sim.heads.size() - sim.alive_count()) if hd2.alive else maxi(0, sim.heads.size() - hd2.place)
					live = gained > 0
					score += gained
			_text(str(score), Vector2(r.end.x - 60, r.position.y + row_h * 0.5 + 9), 26, SwerveView.SELF_COL.lightened(0.3) if live else (SwerveHud.GOLD if id == leader and score > 0 else UiTheme.TEXT), true, HORIZONTAL_ALIGNMENT_RIGHT, 50, 4)
			var frac := clampf(float(score) / maxf(1.0, g.target), 0.0, 1.0)
			draw_rect(Rect2(r.position.x + 16, r.end.y - 5, (r.size.x - 30) * frac, 3), Color(col, 0.9))
			# Points this round so far (banked when it ends): one per rival
			# out while this head is still going.

			# A point for you as a rival goes out: it pops up by your score.
			var pa := hud._t - hud._point_born
			if mine and pa < 0.9 and g.phase == SwerveServer.Phase.PLAY:
				var ka := clampf(1.0 - pa / 0.9, 0.0, 1.0)
				var lbl := "+1"
				var lw := hud._heavy.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 16.0
				var pr := Rect2(r.end.x - 70 - lw, r.position.y + row_h * 0.5 - 13 - pa * 8.0, lw, 26)
				_panel(pr, ka, Color(SwerveView.SELF_COL, ka), 6)
				_text(lbl, Vector2(pr.position.x, pr.position.y + 20), 18, Color(SwerveView.SELF_COL, ka), true, HORIZONTAL_ALIGNMENT_CENTER, lw, 3)
			# This round's points just in.
			if g.phase == SwerveServer.Phase.ROUND_END:
				for rr: Array in hud._round_rows:
					if int(rr[0]) == id and int(rr[1]) > 0:
						_text("+%d" % int(rr[1]), Vector2(r.end.x - 110, r.position.y + row_h * 0.5 + 7), 18, SwerveView.SELF_COL, true, HORIZONTAL_ALIGNMENT_RIGHT, 40, 4)
			y += row_h + 6.0
		hud._board_end = top + h

	## Your effects, bottom left, with time left.
	## What an effect on you is called (a rival's orb on you reads as what it does to you).
	const FX_LABEL := ["FAST", "SLOW", "THIN", "GHOST", "WRAP", "SPED UP", "FAT TRAIL", "REVERSED", "WIPE"]

	## Returns where the chips end (screen x; 0 with none).
	func _effects(g: Node, sz: Vector2) -> float:
		var sim: SwerveSim = g.view.sim
		if sim == null or g.phase != SwerveServer.Phase.PLAY:
			return 0.0
		var slots: Array = g.local_slots()
		if slots.is_empty():
			return 0.0
		var h := sim.head(slots[0])
		if h == null or not h.alive or h.fx.is_empty():
			return 0.0
		var x := 18.0
		for k: int in h.fx:
			if k >= SwerveSim.ORB_TIME.size():
				continue
			var left := float(h.fx[k])
			var full := maxf(0.1, float(SwerveSim.ORB_TIME[k]))
			var col := SwerveView.orb_color(k)
			var label: String = FX_LABEL[k]
			var bw := maxf(128.0, hud._heavy.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 56.0)
			var r := Rect2(x, sz.y - SwerveHud.STRIP_H + 10.0, bw, 42)
			_panel(r, 0.92, Color(col, 0.8), 8)
			SwerveView.icon(self, k, r.position + Vector2(22, 22), 11.0, col)
			_text(label, r.position + Vector2(42, 22), 15, col, true, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
			draw_rect(Rect2(r.position.x + 42, r.position.y + 30, (bw - 54.0) * clampf(left / full, 0.0, 1.0), 5), col)
			x += bw + 10.0
		return x - 10.0

	## The feed at the foot of the column, newest at the bottom. Returns its top.
	func _feed_lines(sz: Vector2) -> float:
		if not hud._results.is_empty() and not hud._results_hidden:
			return sz.y
		var x := sz.x - SwerveHud.PANEL_W + 6.0
		var w := SwerveHud.PANEL_W - 22.0
		var y := sz.y - 14.0 - hud._feed.size() * 30.0
		var top := y
		for f: Array in hud._feed:
			var age := hud._t - float(f[2])
			var a := clampf((SwerveHud.FEED_LIFE - age) / 0.5, 0.0, 1.0)
			var label := str(f[0])
			var fs := 15
			while fs > 11 and hud._bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w - 20.0:
				fs -= 1
			_panel(Rect2(x, y, w, 26), 0.85 * a, Color(f[1] as Color, 0.5 * a), 6)
			_text(label, Vector2(x + 10, y + 19), fs, Color(f[1] as Color, a).lightened(0.25), false, HORIZONTAL_ALIGNMENT_LEFT, w - 16.0, 3)
			y += 30.0
		return top

	func _podium(g: Node, sz: Vector2) -> void:
		var rows := hud._results
		var age := hud._t - hud._results_born
		var a := clampf(age / 0.3, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.72 * a))
		var champ := int((rows[0] as Array)[0])
		var you_won: bool = g.is_you(champ)
		var cx := sz.x * 0.5
		if you_won:
			_confetti(sz, age)
			var lead := int((rows[0] as Array)[4]) - (int((rows[1] as Array)[4]) if rows.size() > 1 else 0)
			_callout("YOU WIN THE MATCH!", cx, 120, 56, SwerveHud.GOLD, a, "%d points  ·  %d clear of the next" % [int((rows[0] as Array)[4]), lead])
		else:
			var nm: String = g.name_of(champ)
			var sub := ""
			for i in range(rows.size()):
				var row: Array = rows[i]
				if g.is_you(int(row[0])):
					var short := int((rows[0] as Array)[4]) - int(row[4])
					sub = "you finished %s  ·  %d point%s behind" % [RaceHud.ordinal(i + 1).to_lower(), short, "" if short == 1 else "s"]
					if rows.size() == 2:
						sub = "%d to %d" % [int(row[4]), int((rows[0] as Array)[4])]
						if short == 1:
							sub = "so close: %d to %d" % [int(row[4]), int((rows[0] as Array)[4])]
					elif short == 1:
						sub = "so close: %s, just 1 point behind" % RaceHud.ordinal(i + 1).to_lower()
			if g.is_couch():
				# One line for the whole sofa: where each of you finished.
				var bits: Array = []
				for i in range(rows.size()):
					var cid := int((rows[i] as Array)[0])
					if g.is_local_id(cid) and cid != champ:
						bits.append("P%d %s, %d behind" % [g._local_index(cid) + 1, RaceHud.ordinal(i + 1).to_lower(), int((rows[0] as Array)[4]) - int((rows[i] as Array)[4])])
				sub = "  ·  ".join(bits)
			_callout("%s WINS THE MATCH" % nm.to_upper(), cx, 120, 48, g.color_of_id(champ), a, sub)
		var w := 560.0
		var top := 200.0 if sz.y >= 800.0 else 184.0
		var rs := 46.0 if sz.y >= 800.0 or rows.size() <= 5 else 40.0
		var h := 50.0 + rows.size() * rs
		_panel(Rect2(cx - w * 0.5, top, w, h), 0.95 * a)
		_text("PLAYER", Vector2(cx - w * 0.5 + 60, top + 32), 14, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
		_text("ROUNDS WON", Vector2(cx - 44, top + 32), 14, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
		_text("CUT-OFFS", Vector2(cx + 78, top + 32), 14, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
		_text("POINTS", Vector2(cx + w * 0.5 - 100, top + 32), 14, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
		for i in range(rows.size()):
			var row: Array = rows[i]
			var y := top + 50.0 + i * rs
			var col: Color = SwerveView.PALETTE[clampi(int(row[2]), 0, 7)]
			var id := int(row[0])
			if g.is_local_id(id):
				draw_rect(Rect2(cx - w * 0.5 + 10, y, w - 20, 40), Color(1, 1, 1, 0.08 * a))
			_text(str(i + 1), Vector2(cx - w * 0.5 + 24, y + 29), 22, Color(SwerveHud.GOLD if i == 0 else UiTheme.TEXT, a), true, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
			draw_rect(Rect2(cx - w * 0.5 + 50, y + 8, 6, 24), Color(col, a))
			_text(g.name_of(id).to_upper(), Vector2(cx - w * 0.5 + 64, y + 28), 20, Color(UiTheme.TEXT, a), true, HORIZONTAL_ALIGNMENT_LEFT, 200, 3)
			_text(str(int(row[5])), Vector2(cx - 6, y + 28), 20, Color(UiTheme.TEXT, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
			var most_cuts := true
			for o: Array in rows:
				if o.size() > 8 and int(o[8]) > int(row[8] if row.size() > 8 else 0):
					most_cuts = false
			var cuts := int(row[8]) if row.size() > 8 else 0
			_text(str(cuts), Vector2(cx + 106, y + 28), 20, Color(SwerveHud.GOLD if most_cuts and cuts > 0 else UiTheme.TEXT, a), most_cuts and cuts > 0, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
			_text(str(int(row[4])), Vector2(cx + w * 0.5 - 100, y + 28), 24, Color(SwerveHud.GOLD if i == 0 else UiTheme.TEXT, a), true, HORIZONTAL_ALIGNMENT_LEFT, -1, 3)
		# The match's other title: whoever cut off the most rivals.
		var best_cuts := 0
		var cutters: Array = []
		for row: Array in rows:
			var c := int(row[8]) if row.size() > 8 else 0
			if c > best_cuts:
				best_cuts = c
				cutters = [int(row[0])]
			elif c == best_cuts and c > 0:
				cutters.append(int(row[0]))
		if best_cuts > 0:
			var who: Array = []
			for cid: int in cutters:
				who.append("YOU" if g.is_you(cid) and not g.is_couch() else g.name_of(cid).to_upper())
			var title_col: Color = g.color_of_id(cutters[0]) if cutters.size() == 1 else SwerveHud.GOLD
			var r := _callout("MOST CUT-OFFS:  %s" % " & ".join(who), cx, top + h + 52, 24, title_col, a,
				"%d rival%s ran into %s trail" % [best_cuts, "" if best_cuts == 1 else "s", "your" if who == ["YOU"] else ("their" if cutters.size() > 1 else g.name_of(cutters[0]) + "'s")], UiTheme.TEXT, 0.95, w, 16)
			h += r.size.y + 18.0
		var secs := int(ceil(float(g.phase_left)))
		var hint := ("next match in %d s  ·  ENTER: now  ·  ESC: pause" % secs) if g.server != null else ("next match in %d s  ·  ESC: pause" % secs)
		if Party.active():
			hint = "the host picks what's next" if not Party.can_end_game() else "ENTER: rematch  ·  ESC / B: back to the party"
		var hw := hud._bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 30.0
		_panel(Rect2(cx - hw * 0.5, top + h + 14, hw, 32), 0.9 * a)
		_text(hint, Vector2(cx - hw * 0.5, top + h + 36), 16, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_CENTER, hw, 0)

	func _confetti(sz: Vector2, age: float) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		for i in range(90):
			var x := rng.randf() * sz.x
			var sp := rng.randf_range(80.0, 220.0)
			var y := fposmod(rng.randf() * sz.y + age * sp, sz.y + 40.0) - 20.0
			var c: Color = Player.COLORS[i % 8]
			var rot := age * rng.randf_range(2.0, 6.0)
			var d := Vector2.from_angle(rot) * 5.0
			draw_line(Vector2(x, y) - d, Vector2(x, y) + d, Color(c, 0.9), 3.0)
