class_name StackHud
extends CanvasLayer
## Teeterline's HUD over the panes: on each local player's pane the next
## piece, the hex meter (and the hex ready to send, with who it would hit),
## callouts; across the top the round, mode and clock; the 3-2-1; the event
## feed; the standings; the results podium; the pause menu.

const FEED_LIFE := 5.0

var game: Node
var _canvas: Canvas
var _pause: PanelContainer
var _pause_first: Button
var _feed: Array = []  # [text, color, born]
var _results_at := 0.0

func _ready() -> void:
	layer = 10
	_canvas = Canvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_pause()

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func big_for(lv: StackLocal, text: String, col: Color, life := 1.6) -> void:
	lv.big(text, col, now(), life)

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, now()])
	if _feed.size() > 5:
		_feed.pop_front()

func round_starting() -> void:
	_results_at = 0.0

func setup_changed() -> void:
	pass

func show_results() -> void:
	_results_at = now()

func blocks_input() -> bool:
	return _pause.visible

func _process(_delta: float) -> void:
	var t := now()
	while not _feed.is_empty() and t - float(_feed[0][2]) > FEED_LIFE:
		_feed.pop_front()
	_canvas.queue_redraw()

# --- Pause -----------------------------------------------------------------------------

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
	v.add_child(UiTheme.label("Your tower keeps standing (and wobbling) while you're here.", 15, UiTheme.MUTED))
	_pause_first = UiTheme.button("RESUME", toggle_pause, 300)
	v.add_child(_pause_first)
	if game != null and game.get("server") != null:
		v.add_child(UiTheme.button("START NOW (SKIP WARM-UP)", func() -> void:
			toggle_pause()
			var s: StackServer = game.get("server")
			if s != null:
				s.skip_warmup(), 300))
	v.add_child(UiTheme.button("INVITE STEAM FRIENDS", func() -> void: Net.invite_friends(), 300))
	v.add_child(UiTheme.button(Party.leave_label("LEAVE GAME"), func() -> void: game.call("leave_game"), 300))

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.set("paused", _pause.visible)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible and not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if _pause.visible:
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()

class Canvas extends Control:
	var hud: StackHud

	func _draw() -> void:
		if hud == null or hud.game == null:
			return
		var g: Node = hud.game
		var k := clampf(minf(size.x / 1280.0, size.y / 720.0), 0.6, 1.6)
		for lv: StackLocal in g.locals:
			_pane(g, lv, g.pane_rect(lv.id), k)
		_top(g, k)
		_centre(g, k)
		_feed(k)
		if g.phase == StackServer.Phase.RESULTS and not g.results.is_empty():
			_results(g, k)

	func _text(p: Vector2, s: String, fs: float, col: Color, font: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0, outline := 5) -> void:
		var f := font if font != null else UiTheme.bold_font()
		draw_string_outline(f, p, s, align, w, int(fs), outline, Color(0, 0, 0, 0.7))
		draw_string(f, p, s, align, w, int(fs), col)

	func _panel(r: Rect2, a := 0.55) -> void:
		draw_style_box(UiTheme.box(Color(0.04, 0.03, 0.08, a), Color(1, 1, 1, 0.08), 8, 1, 0), r)

	## One local player's corner: next piece, hex meter, callouts.
	func _pane(g: Node, lv: StackLocal, r: Rect2, k: float) -> void:
		if r.size.x < 10.0:
			return
		var t := lv.tower
		var s := clampf(r.size.x / 520.0, 0.62, 1.3) * k
		# Next piece.
		var box := Rect2(r.end.x - 96.0 * s - 10.0, r.position.y + 40.0 * s, 96.0 * s, 84.0 * s)
		_panel(box, 1.0)  # opaque: the ribbon tucks behind it
		_text(box.position + Vector2(8, 18) * s, "NEXT", 13.0 * s, UiTheme.MUTED)
		if t.on_beat() and t.running and not t.out and t.active == null:
			_text(box.position + Vector2(8, 18 * s), "in %.1f s" % t.beat_left(), 13.0 * s, Color("#ffb86b"), null, HORIZONTAL_ALIGNMENT_RIGHT, box.size.x - 16)
		if t.deal.size() > 0:
			var kind: int = t.deal[t.next_n % t.deal.size()]
			var fl := 0
			if not t.pending.is_empty():
				fl |= t.pending[0]
			if t.rush_left > 0:
				fl |= StackPieces.F_RUSH
			var cs := 15.0 * s / StackPieces.scale_for(fl)
			var c := StackPieces.centroid(kind) * StackPieces.scale_for(fl)
			var mid := box.get_center() + Vector2(0, 8 * s)
			StackArt.piece(self, kind, -c, 0.0, fl, cs, func(p: Vector2) -> Vector2: return mid + Vector2(p.x, -p.y) * cs)
		# Survival's shared beat: the bar fills until the next block comes.
		if t.on_beat() and t.running and not t.out:
			var full := clampf(1.0 - t.beat_left() / t.beat(), 0.0, 1.0)
			var bar := Rect2(box.position + Vector2(8, box.size.y - 9 * s), Vector2(box.size.x - 16, 4 * s))
			draw_rect(bar, Color(1, 1, 1, 0.12))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * full, bar.size.y)), Color("#ffb86b"))
		# Hex meter.
		if bool(g.setup.get("hexes", true)):
			var b: Dictionary = g.board.get(lv.id, {})
			var curse := int(b.get("curse", -1))
			var charge := int(b.get("charge", 0))
			var mr := Rect2(r.position.x + 10.0, r.position.y + 40.0 * s, (40.0 + StackCurses.PIPS * 22.0 + 72.0) * s, 58.0 * s)
			_panel(mr, 1.0)
			if curse >= 0:
				var pulse := 0.6 + 0.4 * sin(hud.now() * 8.0)
				var cc := StackCurses.color_of(curse)
				draw_style_box(UiTheme.box(Color(cc, 0.12 * pulse), Color(cc, pulse), 8, 2, 0), mr)
				_text(mr.position + Vector2(10, 22) * s, "HEX: " + StackCurses.name_of(curse), 17.0 * s, cc, UiTheme.display_font())
				var target: int = g.hex_target(lv.id)
				var key := StackLocal.hex_key(lv.device)
				_text(mr.position + Vector2(10, 44) * s, ("%s → %s" % [key, g.name_of(target)]) if target >= 0 else "no target", 13.0 * s, Color.WHITE)
			else:
				_text(mr.position + Vector2(10, 20) * s, "HEX METER", 13.0 * s, UiTheme.MUTED)
				for i in range(StackCurses.PIPS):
					var on := i < charge
					var pc := mr.position + Vector2(20 + i * 22, 40) * s
					draw_circle(pc, 9.0 * s, Color(1, 1, 1, 0.12))
					if on:
						draw_circle(pc, 7.5 * s, Color("#e9d8ff"))
				_text(mr.position + Vector2(12 + StackCurses.PIPS * 22, 45) * s, "clean drops", 11.0 * s, UiTheme.MUTED)
		# Pending curses on this tower.
		var warn := ""
		if not t.pending.is_empty():
			warn = "ICY PIECE NEXT" if t.pending[0] & StackPieces.F_ICE else "BLOATED PIECE NEXT"
		elif t.rush_left > 0:
			warn = "RUSH ×%d" % t.rush_left
		elif t.gust_left > 0.0:
			warn = "GUST  %.0f" % ceil(t.gust_left)
		if warn != "":
			# Tucked under the NEXT box it describes, on its own dark tab (it
			# used to float over the ribbon).
			var wf := UiTheme.display_font()
			var wfs := int(14.0 * s)
			var ww := wf.get_string_size(warn, HORIZONTAL_ALIGNMENT_LEFT, -1, wfs).x + 16.0
			var wr := Rect2(box.end.x - ww, box.end.y + 4.0, ww, 22.0 * s)
			_panel(wr, 1.0)
			_text(Vector2(wr.position.x, wr.position.y + 16.0 * s), warn, 14.0 * s, Color("#ffc890"), wf, HORIZONTAL_ALIGNMENT_CENTER, wr.size.x)
		# Callouts.
		var now := hud.now()
		var y := r.position.y + 150.0 * s + 30.0
		for i in range(lv.bigs.size() - 1, -1, -1):
			var bg: Array = lv.bigs[i]
			var age := now - float(bg[2])
			if age > float(bg[3]):
				lv.bigs.remove_at(i)
				continue
			var a := clampf(1.0 - (age - float(bg[3]) + 0.4) / 0.4, 0.0, 1.0)
			var pop := 1.0 + 0.25 * maxf(0.0, 1.0 - age * 6.0)
			var fs := clampf(r.size.x * 0.055, 18.0, 34.0) * pop
			# On a dark strip, in a lighter tint of the hex's colour: pale
			# colours (FROST) were lost on the purple sky and the ribbon.
			var c: Color = Color(bg[1]).lerp(Color.WHITE, 0.3)
			var cf := UiTheme.display_font()
			var cw := minf(r.size.x - 8.0, cf.get_string_size(str(bg[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x + 28.0)
			draw_style_box(UiTheme.box(Color(0.04, 0.03, 0.08, 0.78 * a), Color(c, 0.5 * a), 8, 1, 0),
				Rect2(r.position.x + (r.size.x - cw) * 0.5, y - fs * 0.95, cw, fs * 1.25))
			_text(Vector2(r.position.x, y), str(bg[0]), fs, Color(c, a), cf, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 8)
			y += fs * 1.4
		# Warm-up help (also through the count: the practice tower runs on).
		if g.phase == StackServer.Phase.WARMUP or g.phase == StackServer.Phase.COUNTDOWN:
			var help := StackLocal.device_help(lv.device)
			_text(Vector2(r.position.x, r.end.y - 62.0 * s), help, 14.0 * s, Color(1, 1, 1, 0.85), null, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

	func _top(g: Node, k: float) -> void:
		var m: String = g.mode()
		var title := "RACE TO THE RIBBON" if m == "race" else "SURVIVAL · 3 LIVES"
		var round_no := int(g.setup.get("round", 1))
		var line := ""
		match g.phase:
			StackServer.Phase.WARMUP:
				line = "WARM-UP  ·  %d  ·  %s" % [ceili(g.phase_left), "SPACE starts now" if g.server != null else "next: " + title]
			StackServer.Phase.COUNTDOWN:
				line = "ROUND %d  ·  %s" % [round_no, title]
			StackServer.Phase.BUILD:
				var left: float = g.phase_left
				line = "ROUND %d  ·  %s  ·  %d:%02d" % [round_no, title, int(left) / 60, int(left) % 60]
			StackServer.Phase.RESULTS:
				line = "ROUND %d RESULTS" % round_no
		var w := 560.0 * k
		var main: Rect2 = g.pane_rect(g.locals[0].id) if not g.is_split() else Rect2(Vector2.ZERO, size)
		var x: float = main.position.x + (main.size.x - w) * 0.5
		var r := Rect2(x, size.y - 40.0 * k, w, 32.0 * k)
		_panel(r, 0.6)
		_text(Vector2(r.position.x, r.position.y + 22.0 * k), line, 16.0 * k, Color.WHITE, null, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _centre(g: Node, k: float) -> void:
		if g.phase != StackServer.Phase.COUNTDOWN:
			return
		var n := ceili(g.phase_left)
		var main: Rect2 = g.pane_rect(g.locals[0].id) if not g.is_split() else Rect2(Vector2.ZERO, size)
		var fs := 140.0 * k
		var frac: float = g.phase_left - floorf(g.phase_left)
		_text(Vector2(main.position.x, main.position.y + main.size.y * 0.45), str(n) if n > 0 else "GO", fs * (0.8 + 0.4 * frac), UiTheme.ACCENT_2, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, main.size.x, 12)
		var sub := "First to stand over the ribbon for 3 seconds wins" if g.mode() == "race" else "A collapse (blocks falling off close together) costs a life. Last tower standing wins"
		_text(Vector2(main.position.x, main.position.y + main.size.y * 0.45 + 50.0 * k), sub, 20.0 * k, Color.WHITE, null, HORIZONTAL_ALIGNMENT_CENTER, main.size.x)

	func _feed(k: float) -> void:
		var y := size.y - 56.0 * k
		for i in range(hud._feed.size() - 1, -1, -1):
			var f: Array = hud._feed[i]
			var age := hud.now() - float(f[2])
			var a := clampf((FEED_LIFE - age) / 0.6, 0.0, 1.0)
			# A dark strip under each line: the sunset behind is orange too.
			var w := UiTheme.bold_font().get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(15.0 * k)).x
			draw_rect(Rect2(8, y - 16.0 * k, w + 12, 20.0 * k), Color(0.03, 0.02, 0.06, 0.6 * a))
			_text(Vector2(14, y), str(f[0]), 15.0 * k, Color(Color(f[1]).lerp(Color.WHITE, 0.35), a))
			y -= 20.0 * k

	## One line under the title: how the round was won.
	static func why_won(rows: Array, surv: bool) -> String:
		if rows.is_empty():
			return ""
		var top: Array = rows[0]
		if surv:
			var standing := 0
			for r: Array in rows:
				if bool(r[11]) and not bool(r[9]):
					standing += 1
			if standing <= 1:
				return "%s is the last tower standing" % str(top[1])
			return "Time up: %d towers still standing, most lives left wins (then height)" % standing
		if bool(top[8]):
			return "%s held the ribbon for %d s" % [str(top[1]), int(StackTower.HOLD)]
		return "Time up: nobody held the ribbon, the tallest tower wins"

	## The podium: the top three on stone steps, everyone else in a list.
	func _results(g: Node, k: float) -> void:
		var age := hud.now() - hud._results_at
		var a := clampf(age * 3.0, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.02, 0.06, 0.86 * a))
		var cx := size.x * 0.5
		var title := "MATCH WINNER" if g.match_over else "ROUND %d" % int(g.setup.get("round", 1))
		_text(Vector2(0, 80.0 * k), title, 48.0 * k, UiTheme.ACCENT_2, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 10)
		var surv: bool = g.mode() == "survival"
		var rows: Array = g.results
		_text(Vector2(0, 116.0 * k), why_won(rows, surv), 18.0 * k, Color(1, 1, 1, 0.85 * a), null, HORIZONTAL_ALIGNMENT_CENTER, size.x)
		var step_h := [150.0, 105.0, 70.0]
		var order := [1, 0, 2]
		var sw := 190.0 * k
		var base_y := size.y * 0.62
		for slot in range(3):
			var i: int = order[slot]
			if i >= rows.size():
				continue
			var row: Array = rows[i]
			var x := cx + (slot - 1) * (sw + 16.0 * k) - sw * 0.5
			var rise := clampf((age - 0.15 * (2 - i)) * 3.0, 0.0, 1.0)
			var h: float = step_h[i] * k * rise
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var step := Rect2(x, base_y - h, sw, h)
			StackArt.plinth(self, step.position, sw, 26.0 * k, h, col)
			_text(Vector2(x, base_y - h + 44.0 * k), str(i + 1), 40.0 * k, Color.WHITE, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, sw, 8)
			var name_y := base_y - h - 46.0 * k
			_text(Vector2(x, name_y), str(row[1]), 22.0 * k, col.lightened(0.3), UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, sw)
			var stat := ("♥".repeat(int(row[5])) + "  %.1f m" % float(row[4])) if surv else ("%.1f m" % float(row[4]))
			if bool(row[8]):
				stat = "RIBBON  " + stat
			_text(Vector2(x, name_y + 22.0 * k), stat, 15.0 * k, Color.WHITE, null, HORIZONTAL_ALIGNMENT_CENTER, sw)
			# Round wins as gold pips.
			var wins := int(row[7])
			for wi in range(int(g.setup.get("wins", 3))):
				var pc := Vector2(x + sw * 0.5 + (wi - (int(g.setup.get("wins", 3)) - 1) * 0.5) * 18.0 * k, name_y - 34.0 * k)
				draw_circle(pc, 6.0 * k, StackArt.GOLD if wi < wins else Color(1, 1, 1, 0.15))
		var y := base_y + 40.0 * k
		for i in range(3, rows.size()):
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			_text(Vector2(cx - 220.0 * k, y), "%d.  %s" % [i + 1, str(row[1])], 17.0 * k, col.lightened(0.2))
			_text(Vector2(cx + 40.0 * k, y), "%.1f m  ·  %d pieces  ·  %d wins" % [float(row[4]), int(row[6]), int(row[7])], 15.0 * k, UiTheme.MUTED)
			y += 24.0 * k
		var foot := "Next round in %d" % ceili(g.phase_left)
		foot += "  ·  ENTER / A to go now" if g.server != null else "  ·  ENTER / A hides this"
		if g.match_over:
			foot = "New match in %d" % ceili(g.phase_left) + ("  ·  ENTER / A to go now" if g.server != null else "")
			if g.party_host_back():
				foot = "Rematch in %d  ·  ENTER / A: rematch now  ·  ESC / B: back to the party" % ceili(g.phase_left)
		_text(Vector2(0, size.y - 70.0 * k), foot, 17.0 * k, Color(1, 1, 1, 0.8), null, HORIZONTAL_ALIGNMENT_CENTER, size.x)
