class_name PitHud
extends CanvasLayer
## Pitline's HUD. Each local player gets a canvas (the whole screen solo, a
## pane on split screen) showing: the round and maze, their race clock,
## checkpoints and falls; every player's progress along the line with their
## round wins; the warm-up and countdown; callouts; the event feed; and the
## round results. The pause menu sits on top of everything.

const FEED_LIFE := 5.0
## Seconds the round table fills the screen before it shrinks to a strip.
const RESULTS_FULL := 3.5

var game: Node
var _canvas: HudCanvas
var _panes: Array[HudCanvas] = []
var _pause: PanelContainer
var _pause_first: Button
var _pause_leave: Button
var _gp: GamePause
var _feed: Array = []  # [text, color, born]
var _results_at := 0.0

func _ready() -> void:
	layer = 10
	_canvas = HudCanvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_pause()

## Solo: the full-screen canvas draws P1. Split: panes draw, the canvas none.
func attach(lv: PitLocal, _root: Control) -> void:
	_canvas.lv = lv

func make_pane(lv: PitLocal) -> HudCanvas:
	var c := HudCanvas.new()
	c.hud = self
	c.lv = lv
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panes.append(c)
	return c

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func big_for(lv: PitLocal, text: String, col: Color, life := 1.6) -> void:
	lv.big(text, col, now(), life)

## You won it (first in the cup, the round, the match): a gold burst.
func cheer(lv: PitLocal) -> void:
	if lv != null:
		lv.cheer_at = now()

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, now()])
	if _feed.size() > 5:
		_feed.pop_front()

func rebuild() -> void:
	pass

func maze_changed() -> void:
	pass

func round_starting() -> void:
	_results_at = 0.0

func show_results() -> void:
	_results_at = now()

func blocks_input() -> bool:
	return _pause.visible

func _process(_delta: float) -> void:
	var t := now()
	while not _feed.is_empty() and t - float(_feed[0][2]) > FEED_LIFE:
		_feed.pop_front()
	_canvas.queue_redraw()
	for p in _panes:
		p.queue_redraw()

# --- Pause -------------------------------------------------------------------------

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PANEL, UiTheme.PANEL_EDGE, 12, 1, 22))
	_pause.visible = false
	_pause.theme = UiTheme.get_theme()
	add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause.add_child(v)
	v.add_child(UiTheme.display("PAUSED", 34, UiTheme.ACCENT_2))
	var note := UiTheme.label("The race goes on while you're here.", 15, UiTheme.MUTED)
	v.add_child(note)
	_pause_first = UiTheme.button("RESUME", toggle_pause, 280)
	v.add_child(_pause_first)
	if game != null and game.get("server") != null:
		v.add_child(UiTheme.button("START NOW (SKIP WARM-UP)", func() -> void:
			toggle_pause()
			var s: PitServer = game.get("server")
			if s != null:
				s.skip_warmup(), 280))
	v.add_child(UiTheme.button("INVITE STEAM FRIENDS", func() -> void: Net.invite_friends(), 280))
	_pause_leave = UiTheme.button(Party.leave_label("LEAVE GAME"), func() -> void: game.call("leave_game"), 280)
	v.add_child(_pause_leave)
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The race goes on while you're here.",
		"countdown": true,
		"party_parent": v,
		"party_width": 280,
	})

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.set("paused", _pause.visible)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible and not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if _pause.visible:
		if _gp != null:
			_gp.sync(true)
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		# In a party, ESC on the results takes you straight to the way back.
		var at_results := game != null and int(game.get("phase")) == PitServer.Phase.RESULTS
		_pause_leave.text = Party.leave_label("LEAVE GAME")
		(_pause_leave if at_results and Party.active() else _pause_first).grab_focus()
	elif _gp != null:
		_gp.sync(false)

## One player's HUD (or, with no player, nothing but the shared feed).
class HudCanvas extends Control:
	var hud: PitHud
	var lv: PitLocal

	func _draw() -> void:
		if lv == null or hud == null or hud.game == null:
			return
		var g: Node = hud.game
		# Split panes are narrow: size by width there, never below 0.75.
		var k := clampf(minf(size.x / 1280.0, size.y / 720.0), 0.55, 1.6)
		if g.call("is_split"):
			k = clampf(size.x / 1050.0, 0.75, 1.6)
		_cheer(k)
		_top_left(g, k)
		_standings(g, k)
		_centre(g, k)
		_bigs(k)
		_feed(k)
		_help(k)
		if int(g.get("phase")) == PitServer.Phase.RESULTS:
			_results(g, k)

	static func ordinal(n: int) -> String:
		var suf := "TH"
		if n % 100 < 11 or n % 100 > 13:
			suf = ["TH", "ST", "ND", "RD", "TH", "TH", "TH", "TH", "TH", "TH"][n % 10]
		return "%d%s" % [n, suf]

	func _panel(r: Rect2) -> void:
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1, 0), r)

	func _text(p: Vector2, text: String, sz: float, col: Color, font: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
		var f := font if font != null else UiTheme.bold_font()
		draw_string_outline(f, p, text, align, w, int(sz), maxi(3, int(sz * 0.16)), Color(0, 0, 0, 0.85 * col.a))
		draw_string(f, p, text, align, w, int(sz), col)

	## Text on a solid dark plate sized to it, centred on `cx` (callouts over
	## the board: readable on the palest birch and the darkest cherry).
	func _plated(cx: float, base: float, text: String, sz: float, col: Color, font: Font = null, a := 1.0) -> void:
		var f := font if font != null else UiTheme.bold_font()
		var ts := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz))
		var pad := Vector2(sz * 0.5, sz * 0.18)
		var r := Rect2(Vector2(cx - ts.x * 0.5 - pad.x, base - f.get_ascent(int(sz)) - pad.y), Vector2(ts.x + pad.x * 2.0, f.get_height(int(sz)) + pad.y * 2.0))
		draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.05, 0.95 * a), Color(1, 1, 1, 0.14 * a), int(sz * 0.3), 1, 0), r)
		var c := col
		c.a = a
		_text(Vector2(cx - ts.x * 0.5, base), text, sz, c, f)

	## The win burst: a gold frame round the screen and confetti falling,
	## for a couple of seconds after you win something.
	func _cheer(k: float) -> void:
		var age := hud.now() - lv.cheer_at
		if age < 0.0 or age > 2.4:
			return
		var a := clampf(1.0 - age / 2.4, 0.0, 1.0)
		var gold := UiTheme.ACCENT_2
		var edge := 10.0 * k * (1.0 + 0.6 * maxf(0.0, 1.0 - age * 3.0))
		var fc := Color(gold, 0.85 * a)
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, edge)), fc)
		draw_rect(Rect2(Vector2(0, size.y - edge), Vector2(size.x, edge)), fc)
		draw_rect(Rect2(Vector2.ZERO, Vector2(edge, size.y)), fc)
		draw_rect(Rect2(Vector2(size.x - edge, 0), Vector2(edge, size.y)), fc)
		var cols := [gold, UiTheme.ACCENT, Color("#5ad1ff"), Color("#7ee081"), Color.WHITE]
		for i in range(70):
			var h := float((i * 7919) % 1000) / 1000.0
			var h2 := float((i * 104729) % 1000) / 1000.0
			var x := size.x * h + sin(age * 3.0 + i) * 30.0 * k
			var y := -20.0 * k + (age * (260.0 + 240.0 * h2) + h2 * 140.0) * k
			var c: Color = cols[i % cols.size()]
			c.a = a
			var sz := Vector2(9, 5) * k * (0.8 + h2)
			draw_set_transform(Vector2(x, y), age * (3.0 + 6.0 * h) + i, Vector2.ONE)
			draw_rect(Rect2(-sz * 0.5, sz), c)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _top_left(g: Node, k: float) -> void:
		var s: PitSim = lv.sim
		var m: PitMaze = g.get("maze")
		var setup: Dictionary = g.get("setup")
		var r := Rect2(Vector2(18, 16) * k, Vector2(370, 128) * k)
		_panel(r)
		var x := r.position.x + 16 * k
		_text(Vector2(x, r.position.y + 26 * k), "ROUND %d  ·  %s" % [int(setup.get("round", 1)), m.name.to_upper()], 15 * k, UiTheme.MUTED)
		var clock := s.finish_time if s.state == PitSim.State.DONE else s.clock
		var col := UiTheme.ACCENT_2 if s.state == PitSim.State.DONE else UiTheme.TEXT
		_text(Vector2(x, r.position.y + 72 * k), PitConfig.time_text(clock), 42 * k, col, UiTheme.display_font())
		# Your place in the race, head to head.
		if lv.place > 0:
			var n := (g.get("roster") as Dictionary).size()
			var pc := UiTheme.ACCENT_2 if lv.place == 1 else UiTheme.TEXT
			_text(Vector2(r.end.x - 116 * k, r.position.y + 70 * k), ordinal(lv.place), 38 * k, pc, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_RIGHT, 100 * k)
			_text(Vector2(r.end.x - 116 * k, r.position.y + 96 * k), "OF %d" % n, 13 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT, 100 * k)
		var cps := "NEXT: CHECKPOINT %d OF %d" % [s.cp + 1, m.checkpoints.size()]
		if s.state == PitSim.State.DONE:
			cps = "IN THE CUP"
		elif s.cp >= m.checkpoints.size():
			cps = "NEXT: THE CUP!"
		var flash := lv.cp_flash
		_text(Vector2(x, r.position.y + 98 * k), cps, 16 * k, UiTheme.TEXT.lerp(UiTheme.ACCENT_2, flash))
		var best := PitConfig.best(m.id)
		var line := "falls %d" % s.falls
		if m.fresh:
			line += "   ·   fresh maze, %s" % PitGen.TIER_NAMES[m.difficulty - 1]
		elif best > 0.0:
			line += "   ·   best %s" % PitConfig.time_text(best)
		if lv.new_best:
			line = "NEW BEST!   falls %d" % s.falls
		_text(Vector2(x, r.position.y + 118 * k), line, 13 * k, UiTheme.ACCENT if lv.fall_flash > 0.0 else UiTheme.MUTED)
		var below := r.end.y + 20 * k
		# The device this pane listens to (split screen).
		if lv.device != "":
			_text(Vector2(x, below), "P%d  ·  %s" % [lv.slot + 1, PitLocal.device_name(lv.device)], 13 * k, g.call("color_of", lv.id))
			below += 22 * k
		# What just shook your board: the feed says "jolt!", this says why.
		var ja := hud.now() - lv.jolt_at
		if ja >= 0.0 and ja < 2.2:
			var jr := Rect2(Vector2(r.position.x, below - 16 * k), Vector2(r.size.x, 26 * k))
			var al := clampf((2.2 - ja) / 0.4, 0.0, 1.0)
			draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.05, 0.9 * al), Color(UiTheme.ACCENT, 0.6 * al), 8, 1, 0), jr)
			var jt := "JOLT!  %s hit a checkpoint: your board shook" % str(lv.jolt_by)
			_text(Vector2(x, below + 2 * k), jt, 14 * k, Color(UiTheme.ACCENT_2, al), null, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24 * k)

	func _standings(g: Node, k: float) -> void:
		var rows: Array = g.call("standings")
		var setup: Dictionary = g.get("setup")
		var wins := int(setup.get("wins", 3))
		var w := 330.0 * k
		var rh := 30.0 * k
		var r := Rect2(Vector2(size.x - w - 18 * k, 16 * k), Vector2(w, 34 * k + rh * rows.size()))
		_panel(r)
		_text(r.position + Vector2(14, 22) * k, "FIRST TO %d WIN%s" % [wins, "" if wins == 1 else "S"], 13 * k, UiTheme.MUTED)
		_text(r.position + Vector2(142, 22) * k, "HOW FAR", 11 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT, 120 * k)
		var y := r.position.y + 34 * k
		var place := 0
		for row: Array in rows:
			place += 1
			var id := int(row[0])
			var col: Color = g.call("color_of", id)
			var me := id == lv.id
			var name := str(g.call("who", id))
			var x := r.position.x + 14 * k
			_text(Vector2(x - 6 * k, y + rh * 0.68), str(place), 12 * k, UiTheme.MUTED)
			draw_circle(Vector2(x + 8 * k, y + rh * 0.5), 6.0 * k, col)
			_text(Vector2(x + 18 * k, y + rh * 0.68), name.left(12), 15 * k, Color.WHITE if me else UiTheme.TEXT)
			# Progress along the line, with checkpoint ticks.
			var bx := x + 128 * k
			var bw := 120.0 * k
			var bar := Rect2(bx, y + rh * 0.38, bw, rh * 0.26)
			draw_rect(bar, Color(1, 1, 1, 0.1))
			var pr := clampf(float(row[1]), 0.0, 1.0)
			draw_rect(Rect2(bar.position, Vector2(bw * pr, bar.size.y)), col.lightened(0.15) if me else col)
			var m: PitMaze = g.get("maze")
			for i in range(m.checkpoints.size()):
				var tx := bx + bw * m.cp_s[i] / m.length
				draw_line(Vector2(tx, bar.position.y - 2 * k), Vector2(tx, bar.end.y + 2 * k), Color(1, 1, 1, 0.35), 1.0)
			var ft := float(row[4])
			var tail := PitConfig.time_text(ft) if ft > 0.0 else ""
			if int(row[3]) == PitSim.State.AWAY or int(row[3]) == PitSim.State.SINK:
				tail = "HOLE"
			_text(Vector2(bx + bw + 8 * k, y + rh * 0.68), tail, 12 * k, UiTheme.ACCENT_2 if ft > 0.0 else UiTheme.ACCENT)
			# Round wins as pips.
			var rw := int((g.get("roster") as Dictionary).get(id, {}).get("wins", 0))
			for i in range(wins):
				var c := Vector2(x + 22 * k + i * 12 * k, y + rh * 0.95)
				if i < rw:
					draw_circle(c, 4.5 * k, UiTheme.ACCENT_2)
				else:
					draw_arc(c, 4.0 * k, 0, TAU, 14, Color(1, 1, 1, 0.45), maxf(1.0, 1.4 * k))
			y += rh

	func _centre(g: Node, k: float) -> void:
		var phase := int(g.get("phase"))
		var left := float(g.get("phase_left"))
		match phase:
			PitServer.Phase.WARMUP:
				var wt := "WARM-UP  ·  roll around, the race starts in %d" % int(ceil(left))
				var wp := strip_row(k, 0)
				_plated(wp.x, wp.y, wt, minf(22 * k, _fit(wt, 22 * k, strip_width(k)) * 0.9), UiTheme.ACCENT_2)
			PitServer.Phase.COUNTDOWN:
				# One panel low on the screen, off the board's checkpoints:
				# the maze and its hint on the left, the count on the right.
				var n := int(ceil(left))
				var f := left - floorf(left)
				var m: PitMaze = g.get("maze")
				var w := minf(660.0 * k, size.x - 40.0 * k)
				var h := 84.0 * k
				var r := Rect2(Vector2((size.x - w) * 0.5, size.y - h - 44 * k), Vector2(w, h))
				draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.05, 0.93), UiTheme.HUD_EDGE, 10, 1, 0), r)
				var tw := w - 130 * k
				_text(r.position + Vector2(20, 34) * k, m.name.to_upper(), 24 * k, UiTheme.ACCENT_2, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_LEFT, tw)
				_text(r.position + Vector2(20, 62) * k, m.blurb, 15 * k, UiTheme.TEXT, null, HORIZONTAL_ALIGNMENT_LEFT, tw)
				var sz := (60.0 + 18.0 * f) * k
				_text(Vector2(r.end.x - 120 * k, r.position.y + h * 0.5 + sz * 0.36), str(maxi(n, 1)), sz, UiTheme.ACCENT_2, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, 110 * k)
			PitServer.Phase.RACE:
				if _clock_shown(g) and not (narrow(k) and not _live_bigs().is_empty()):
					# In the strip above the board, on a dark backing.
					var lp := strip_row(k, 0)
					_plated(lp.x, lp.y, "%d s LEFT" % int(ceil(left)), 30 * k, UiTheme.ACCENT, UiTheme.display_font())

	## The callout strip: between the two top panels, above the board, so a
	## shout never covers the maze or a ball. Two rows; `row` 0 or 1. A
	## split pane has no room up there: one row along its bottom, under the
	## board (the feed sits above it).
	func strip_row(k: float, row: int) -> Vector2:
		if narrow(k):
			return Vector2(size.x * 0.5, size.y - 50.0 * k)
		var l := (18.0 + 370.0) * k
		var r := size.x - (330.0 + 18.0) * k
		return Vector2((l + r) * 0.5, (48.0 + 50.0 * row) * k)

	func strip_width(k: float) -> float:
		if narrow(k):
			return size.x - 40.0 * k
		return size.x - (18.0 + 370.0 + 330.0 + 18.0 + 24.0) * k

	func narrow(k: float) -> bool:
		return size.x - (18.0 + 370.0 + 330.0 + 18.0 + 24.0) * k < 300.0 * k

	func strip_rows(k: float) -> int:
		return 1 if narrow(k) else 2

	func _live_bigs() -> Array:
		var t := hud.now()
		var live: Array = []
		for b: Array in lv.bigs:
			if t - float(b[2]) <= float(b[3]):
				live.append(b)
		return live

	func _bigs(k: float) -> void:
		var t := hud.now()
		var g := hud.game
		var live := _live_bigs()
		# The last-chance count holds the top row while it runs (in a split
		# pane's one row, a shout goes first).
		var row := 1 if _clock_shown(g) and not (narrow(k) and not live.is_empty()) else 0
		# Newest last; only as many as there are rows left.
		live = live.slice(maxi(0, live.size() - (strip_rows(k) - row)))
		for b: Array in live:
			var age := t - float(b[2])
			var life := float(b[3])
			var a := clampf((life - age) / 0.3, 0.0, 1.0)
			var col: Color = b[1]
			var pop := 1.0 + 0.2 * maxf(0.0, 1.0 - age / 0.15)
			# "1ST!" is the one shout that gets to be huge (it clears the rest).
			var big := 1.5 if str(b[0]) == "1ST!" else 1.0
			var p := strip_row(k, row)
			if big > 1.0 and not narrow(k):
				p.y += 10 * k
			_plated(p.x, p.y, str(b[0]), _fit(str(b[0]), 34 * k * pop * big, strip_width(k)), col, UiTheme.display_font(), a)
			row += 1

	## The font size that fits `text` (plate and all) into `w`.
	func _fit(text: String, sz: float, w: float) -> float:
		var f := UiTheme.display_font()
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz)).x + sz
		return sz if tw <= w else maxf(12.0, sz * w / tw)

	func _clock_shown(g: Node) -> bool:
		var left := float(g.get("phase_left"))
		return int(g.get("phase")) == PitServer.Phase.RACE and left < 10.5 and left > 0.0

	func _feed(k: float) -> void:
		# A split pane: the newest two, above the callout row.
		var y := size.y - (90 if narrow(k) else 70) * k
		var t := hud.now()
		var lo := maxi(0, hud._feed.size() - 2) if narrow(k) else 0
		for i in range(hud._feed.size() - 1, lo - 1, -1):
			var f: Array = hud._feed[i]
			var a := clampf((FEED_LIFE - (t - float(f[2]))) / 0.6, 0.0, 1.0)
			var col: Color = f[1]
			col.a = a
			var tw := UiTheme.bold_font().get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(15 * k)).x
			draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.05, 0.85 * a), Color(1, 1, 1, 0.0), 6, 0, 0), Rect2(Vector2(14 * k, y - 16 * k), Vector2(tw + 16 * k, 22 * k)))
			_text(Vector2(22 * k, y), str(f[0]), 15 * k, col)
			y -= 25 * k

	func _help(k: float) -> void:
		var txt := PitLocal.device_help(lv.device)
		_plated(size.x * 0.5, size.y - 14 * k, txt, 13 * k, UiTheme.MUTED.lightened(0.2), null, 0.9)

	func _results(g: Node, k: float) -> void:
		var rows: Array = g.get("results")
		if rows.is_empty():
			return
		var over := bool(g.get("match_over"))
		# The full table for a few seconds, then a strip at the bottom so
		# the board shows again (the standings keep the round wins).
		# A match win holds the full panel twice as long as a round.
		var full := RESULTS_FULL * (2.0 if over else 1.0)
		if hud.now() - hud._results_at > full and hud._results_at > 0.0:
			_results_strip(g, rows, over, k)
			return
		var won := bool(rows[0][7]) and int(rows[0][0]) == lv.id
		# The match: a taller head with the score, a gold edge when it's yours.
		var extra := 50.0 if over else 0.0
		var w := 620.0 * k
		var h := (176.0 + extra + 34.0 * rows.size()) * k
		var r := Rect2((size - Vector2(w, h)) * 0.5 + Vector2(0, 40 * k), Vector2(w, h))
		r.position.y = maxf(r.position.y, 8 * k)
		var edge := UiTheme.ACCENT_2 if over and won else UiTheme.PANEL_EDGE
		draw_style_box(UiTheme.box(UiTheme.PANEL, edge, 14, 3 if over and won else 1, 0), r)
		var head: Array = _title(rows, over)
		var hs := 34.0 * k
		if over:
			hs = _fit(str(head[0]), 46.0 * k, w - 20 * k)
		_text(r.position + Vector2(0, (52 + extra * 0.3) * k), str(head[0]), hs, head[1], UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, w)
		if over:
			_text(r.position + Vector2(0, (82 + extra * 0.4) * k), _score_line(rows), 20 * k, UiTheme.ACCENT_2 if won else UiTheme.TEXT, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, w)
		_text(r.position + Vector2(0, (82 + extra) * k), _close_line(g, rows), 17 * k, UiTheme.TEXT, null, HORIZONTAL_ALIGNMENT_CENTER, w)
		var y := r.position.y + (118 + extra) * k
		var x := r.position.x + 30 * k
		_text(Vector2(x, y), "#", 13 * k, UiTheme.MUTED)
		_text(Vector2(x + 40 * k, y), "PLAYER", 13 * k, UiTheme.MUTED)
		_text(Vector2(x + 290 * k, y), "TIME", 13 * k, UiTheme.MUTED)
		_text(Vector2(x + 410 * k, y), "FALLS", 13 * k, UiTheme.MUTED)
		_text(Vector2(x + 490 * k, y), "WINS", 13 * k, UiTheme.MUTED)
		y += 30 * k
		for row: Array in rows:
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var me := int(row[0]) == lv.id
			_text(Vector2(x, y), str(int(row[3])), 18 * k, UiTheme.TEXT)
			draw_circle(Vector2(x + 48 * k, y - 6 * k), 6 * k, col)
			var nm := "YOU" if me and not g.call("is_split") else str(row[1]).left(16)
			_text(Vector2(x + 62 * k, y), nm, 18 * k, UiTheme.ACCENT_2 if me else UiTheme.TEXT)
			var tt := PitConfig.time_text(float(row[4])) if bool(row[7]) else ("reached %d of %d" % [int(row[8]), (g.get("maze") as PitMaze).checkpoints.size()] if bool(row[9]) else "watching")
			_text(Vector2(x + 290 * k, y), tt, (18 if bool(row[7]) else 15) * k, UiTheme.ACCENT_2 if bool(row[7]) else UiTheme.MUTED)
			_text(Vector2(x + 420 * k, y), str(int(row[5])), 18 * k, UiTheme.TEXT)
			_text(Vector2(x + 500 * k, y), str(int(row[6])), 18 * k, UiTheme.ACCENT_2)
			y += 34 * k
		_text(Vector2(r.position.x, r.end.y - 18 * k), _next_line(g, over), 14 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _title(rows: Array, over: bool) -> Array:
		var top: Array = rows[0]
		if not bool(top[7]):
			return ["NOBODY MADE IT", UiTheme.MUTED]
		var won := int(top[0]) == lv.id
		# A couch race keeps everyone's names; one player at a machine is YOU.
		var you: bool = won and not bool(hud.game.call("is_split"))
		var who := "YOU WIN" if you else "%s WINS" % str(top[1]).to_upper()
		var title := "%s THE %s%s" % [who, "MATCH" if over else "ROUND", "!" if won else ""]
		return [title, UiTheme.ACCENT_2 if won else Player.COLORS[clampi(int(top[2]), 0, 7)]]

	## How close it was, from this board's player: the margin they won by,
	## or how far behind they were (time, or checkpoints if they never got
	## to the cup).
	static func gap_text(t: float) -> String:
		return "%.2f s" % t if t < 1.0 else "%.1f s" % t

	func _close_line(g: Node, rows: Array, short := false) -> String:
		var top: Array = rows[0]
		if not bool(top[7]):
			return ""
		var mine: Array = []
		for row: Array in rows:
			if int(row[0]) == lv.id:
				mine = row
		if mine.is_empty():
			return ""
		var split := bool(g.call("is_split"))
		var me := str(mine[1]) if split else "You"
		var n := (g.get("maze") as PitMaze).checkpoints.size()
		if int(top[0]) == lv.id:
			if rows.size() > 1 and bool(rows[1][7]):
				var by := gap_text(float(rows[1][4]) - float(top[4]))
				return "BY %s" % by if short else "%s won by %s over %s" % [me, by, str(rows[1][1])]
			if rows.size() > 1:
				return "" if short else ("%s were the only one in the cup" % me if not split else "%s was the only one in the cup" % me)
			return ""
		if bool(mine[7]):
			var gap := float(mine[4]) - float(top[4])
			if short:
				return "%s BEHIND" % gap_text(gap)
			return "%s %s %s behind %s%s" % [me, "were" if not split else "was", gap_text(gap), str(top[1]), ": so close!" if gap < 1.0 else ""]
		if bool(mine[9]):
			var got := int(mine[8])
			if short:
				return "%d OF %d CHECKPOINTS" % [got, n]
			return "%s reached %d of %d checkpoints%s" % [me, got, n, ": nearly there!" if got >= n else ""]
		return ""

	func _next_line(g: Node, over: bool) -> String:
		var cur := g.get("maze") as PitMaze
		var setup: Dictionary = g.get("setup")
		var next := PitMazes.display_name(PitMazes.next_id(cur.id))
		if cur.fresh:
			var tier := PitMazes.tier_for(1 if over else int(setup.get("round", 1)) + 1, int(setup.get("wins", 3)))
			next = "a fresh %s maze" % PitGen.TIER_NAMES[tier]
		var what := "New match" if over else "Round %d" % (int(setup.get("round", 1)) + 1)
		var line := "%s: %s in %d s  ·  %s" % [what, next, int(ceil(float(g.get("phase_left")))), "ENTER starts it now" if g.get("server") != null else "ENTER hides this"]
		if Party.active():
			line += "  ·  ESC: %s" % Party.leave_label("").to_lower()
		return line

	## The match score from the winner's side: "3 ROUNDS TO 1".
	func _score_line(rows: Array) -> String:
		var top := int(rows[0][6])
		var next := 0
		for i in range(1, rows.size()):
			next = maxi(next, int(rows[i][6]))
		return "%d ROUND%s TO %d" % [top, "" if top == 1 else "S", next]

	## The round result, small, along the bottom of the board (a match
	## result in gold, bigger).
	func _results_strip(g: Node, rows: Array, over: bool, k: float) -> void:
		var won := bool(rows[0][7]) and int(rows[0][0]) == lv.id
		var w := minf(640.0 * k, size.x - 24 * k)
		var h := (78.0 if over else 62.0) * k
		var r := Rect2(Vector2((size.x - w) * 0.5, size.y - h - 40 * k), Vector2(w, h))
		var edge := UiTheme.ACCENT_2 if over and won else UiTheme.HUD_EDGE
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, edge, 12, 3 if over and won else 1, 0), r)
		var tt: Array = _title(rows, over)
		var close := _score_line(rows) if over else _close_line(g, rows, true)
		var line := str(tt[0]) + ("  ·  " + close if close != "" else "")
		var ts := _fit(line, (30.0 if over else 22.0) * k, w - 16 * k)
		_text(r.position + Vector2(0, (36 if over else 28) * k), line, ts, tt[1], UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, w)
		var nl := _next_line(g, over)
		_text(Vector2(r.position.x, r.end.y - 12 * k), nl, minf(13 * k, _fit_body(nl, 13 * k, w - 16 * k)), UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _fit_body(text: String, sz: float, w: float) -> float:
		var tw := UiTheme.bold_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz)).x
		return sz if tw <= w else maxf(9.0, sz * w / tw)
