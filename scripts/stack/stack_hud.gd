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
var _gp: GamePause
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

func big_for(lv: StackLocal, text: String, col: Color, life := 1.6, sub := "", tag := "") -> void:
	lv.big(text, col, now(), life, sub, tag)
	# For screenshot runs: when each callout went up (seconds since launch).
	print("[stack-callout] %.1f P%d %s%s" % [game._elapsed, lv.slot + 1, text, (" / " + sub) if sub != "" else ""])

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
	var note := UiTheme.label("Your tower keeps standing (and wobbling) while you're here.", 15, UiTheme.MUTED)
	v.add_child(note)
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
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "Your tower keeps standing (and wobbling) while you're here.",
		"countdown": true,
		"party_parent": v,
		"party_width": 300,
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
		_pause_first.grab_focus()
	elif _gp != null:
		_gp.sync(false)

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

	## A line of text on its own solid dark plate, centred in [x, x + w] with
	## its baseline at y, shrunk until it fits. Returns the size it used.
	func _plated(x: float, w: float, y: float, s: String, fs: float, col: Color, font: Font = null, edge := Color(1, 1, 1, 0.1), a := 1.0) -> float:
		var f := font if font != null else UiTheme.bold_font()
		var tw := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
		var room := w - 28.0
		if tw > room and tw > 0.0:
			fs = maxf(10.0, floorf(fs * room / tw))
			tw = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
		var pw := tw + 24.0
		draw_style_box(UiTheme.box(Color(0.04, 0.03, 0.08, a), Color(edge, edge.a * a), 8, 1, 0),
			Rect2(x + (w - pw) * 0.5, y - fs * 0.95, pw, fs * 1.3))
		_text(Vector2(x, y), s, fs, Color(col, col.a * a), f, HORIZONTAL_ALIGNMENT_CENTER, w, 6)
		return fs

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
				var is_self := StackCurses.is_self(curse)
				draw_style_box(UiTheme.box(Color(cc, 0.12 * pulse), Color(cc, pulse), 8, 2, 0), mr)
				_text(mr.position + Vector2(10, 22) * s, ("BOON: " if is_self else "HEX: ") + StackCurses.name_of(curse), 17.0 * s, cc, UiTheme.display_font())
				var key := StackLocal.hex_key(lv.device)
				if is_self:
					_text(mr.position + Vector2(10, 44) * s, "%s → SELF" % key, 13.0 * s, Color.WHITE)
				else:
					var target: int = g.hex_target(lv.id)
					_text(mr.position + Vector2(10, 44) * s, ("%s → %s" % [key, g.name_of(target)]) if target >= 0 else "rivals shielded", 13.0 * s, Color.WHITE)
			else:
				_text(mr.position + Vector2(10, 20) * s, "HEX METER", 13.0 * s, UiTheme.MUTED)
				for i in range(StackCurses.PIPS):
					var on := i < charge
					var pc := mr.position + Vector2(20 + i * 22, 40) * s
					draw_circle(pc, 9.0 * s, Color(1, 1, 1, 0.12))
					if on:
						draw_circle(pc, 7.5 * s, Color("#e9d8ff"))
				_text(mr.position + Vector2(12 + StackCurses.PIPS * 22, 45) * s, "clean drops", 11.0 * s, UiTheme.MUTED)
		# Pending curses/boons on this tower.
		var warn := ""
		var warn_col := Color("#ffc890")
		if not t.pending.is_empty():
			if t.pending[0] & StackPieces.F_MORTAR:
				warn = "MORTAR PIECE NEXT"
				warn_col = Color("#f5d782")
			else:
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
			_text(Vector2(wr.position.x, wr.position.y + 16.0 * s), warn, 14.0 * s, warn_col, wf, HORIZONTAL_ALIGNMENT_CENTER, wr.size.x)
		# Callouts: in a column beside the tower, never over it (or the
		# ribbon), at most two plates (StackLocal.MAX_CALLOUTS).
		var now := hud.now()
		for i in range(lv.bigs.size() - 1, -1, -1):
			if now - float(lv.bigs[i][2]) > float(lv.bigs[i][3]):
				lv.bigs.remove_at(i)
		var plates: Array = []  # [head, colour, sub, alpha, pop, head font scale]
		if g.phase == StackServer.Phase.BUILD and g.mode() == "race" and t.hold_t > 0.0 and not t.finished:
			plates.append(["HOLD ON %.1f\u00a0s" % maxf(0.0, StackTower.HOLD - t.hold_t), StackArt.GOLD.lerp(Color.WHITE, 0.4), "stay over the ribbon", 1.0, 1.0, 1.0])
		var from := maxi(0, lv.bigs.size() - (StackLocal.MAX_CALLOUTS - plates.size()))
		for i in range(from, lv.bigs.size()):
			var bg: Array = lv.bigs[i]
			var age := now - float(bg[2])
			# Solid until its last quarter second, then a quick fade.
			var a := clampf((float(bg[3]) - age) / 0.25, 0.0, 1.0)
			var pop := 1.0 + 0.2 * maxf(0.0, 1.0 - age * 6.0)
			plates.append([str(bg[0]), Color(bg[1]).lerp(Color.WHITE, 0.3), str(bg[4]), a, pop, 1.0])
		# The key list: only until this player has moved and turned, and never
		# after the first round has started. In the column too, off the plinth.
		if (g.phase == StackServer.Phase.WARMUP or g.phase == StackServer.Phase.COUNTDOWN) and not lv.hint_done \
				and not (lv.moves >= 2 and lv.turns >= 1):
			plates.append(["KEYS", UiTheme.MUTED, StackLocal.device_help(lv.device), 1.0, 1.0, 0.6])
		if not plates.is_empty():
			_column(g, lv, r, s, plates)
		# Race: where you stand right now, by height (or by finish).
		if g.phase == StackServer.Phase.BUILD and g.mode() == "race" and g.standings().size() > 1 and not t.practice:
			var place: int = g.place_of(lv.id)
			var n: int = g.standings().size()
			var pc := StackArt.GOLD if place == 1 else Color.WHITE
			# A tab under the hex meter, like the curse note under NEXT.
			var ps := "%s of %d" % [StackView._ordinal(place), n]
			var pf := UiTheme.display_font()
			var pw := pf.get_string_size(ps, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17.0 * s)).x + 20.0
			var py := r.position.y + (102.0 if bool(g.setup.get("hexes", true)) else 40.0) * s
			var pr := Rect2(r.position.x + 10.0, py, pw, 26.0 * s)
			draw_style_box(UiTheme.box(Color(0.04, 0.03, 0.08, 1.0), Color(pc, 0.5), 8, 1, 0), pr)
			_text(Vector2(pr.position.x, pr.position.y + 19.0 * s), ps, 17.0 * s, pc, pf, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x)

	## The callout column: the side of the pane with more room beside the
	## tower (sticky, so it doesn't flip each step), plates hugging the pane's
	## edge, each one a headline and its explanation wrapped to the room.
	func _column(g: Node, lv: StackLocal, r: Rect2, s: float, plates: Array) -> void:
		var v: StackView = g.views.get(lv.id)
		if v == null:
			return
		var hexes := bool(g.setup.get("hexes", true))
		var placed: bool = g.phase == StackServer.Phase.BUILD and g.mode() == "race" and g.standings().size() > 1
		var top_l := ((102.0 + 26.0) if placed else (98.0 if hexes else 40.0)) * s + 10.0
		var top_r := 158.0 * s
		var hfs := clampf(r.size.x * 0.045, 15.0, 30.0)
		var span_h := 2.0 * hfs * 2.6 + 12.0
		# Clear of the ribbon: below it when it crosses the column.
		var px := v.cell_px()
		if g.mode() == "race":
			var ry := v.ribbon_y()
			for i in 2:
				var top := top_l if i == 0 else top_r
				if ry > top - px * 0.6 and ry < top + span_h:
					top = ry + px * 0.5 + 6.0
				if i == 0:
					top_l = top
				else:
					top_r = top
		var y0 := minf(top_l, top_r)
		var sp := v.play_span(y0 - px, maxf(top_l, top_r) + span_h + px)
		# Grows at once (a piece comes near), shrinks back slowly.
		var dt := clampf(hud.now() - lv.col_t, 0.0, 0.2)
		lv.col_t = hud.now()
		var ease := 1.0 - exp(-dt * 2.5)
		lv.col_lo = sp.x if sp.x < lv.col_lo or lv.col_lo == INF else lerpf(lv.col_lo, sp.x, ease)
		lv.col_hi = sp.y if sp.y > lv.col_hi or lv.col_hi == -INF else lerpf(lv.col_hi, sp.y, ease)
		var gap := 14.0
		var room_l := lv.col_lo - gap - 10.0
		var room_r := r.size.x - 10.0 - (lv.col_hi + gap)
		if lv.col_side == 0:
			lv.col_side = -1 if room_l >= room_r else 1
		elif lv.col_side < 0 and (room_r > room_l * 1.5 + 40.0 or (room_l < 130.0 and room_r > room_l)):
			lv.col_side = 1
		elif lv.col_side > 0 and (room_l > room_r * 1.5 + 40.0 or (room_r < 130.0 and room_l > room_r)):
			lv.col_side = -1
		var left := lv.col_side < 0
		var w := maxf(120.0, room_l if left else room_r)
		var x := r.position.x + 10.0 if left else r.position.x + r.size.x - 10.0 - w
		var y := r.position.y + (top_l if left else top_r)
		for p: Array in plates:
			y += _callout(x, w, y, left, str(p[0]), Color(p[1]), str(p[2]), float(p[3]), hfs * float(p[4]) * float(p[5]), maxf(13.0, hfs * 0.58)) + 8.0

	## One callout plate at the top of [x, x + w] from y, against the pane's
	## edge (`left`): the headline (at most 2 lines) and the explanation (at
	## most 3), wrapped, shrunk only if a word won't fit. Returns its height.
	func _callout(x: float, w: float, y: float, left: bool, head: String, col: Color, sub: String, a: float, fs: float, sfs: float) -> float:
		var hf := UiTheme.display_font()
		var sf := UiTheme.bold_font()
		var room := w - 24.0
		# One line if it fits at three quarters size or more, else two lines.
		var full := fs
		var hl := _wrap(hf, head, fs, room, 1)
		while hl.is_empty() and fs > full * 0.75:
			fs *= 0.92
			hl = _wrap(hf, head, fs, room, 1)
		if hl.is_empty():
			fs = full
			hl = _wrap(hf, head, fs, room, 2)
		while hl.is_empty() and fs > 12.0:
			fs = maxf(12.0, fs * 0.9)
			hl = _wrap(hf, head, fs, room, 2)
		var sl := PackedStringArray()
		if sub != "":
			sl = _wrap(sf, sub, sfs, room, 3)
			while sl.is_empty() and sfs > 11.0:
				sfs = maxf(11.0, sfs * 0.9)
				sl = _wrap(sf, sub, sfs, room, 3)
		if hl.is_empty():
			hl = PackedStringArray([head])
		var tw := 0.0
		for l in hl:
			tw = maxf(tw, hf.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x)
		for l in sl:
			tw = maxf(tw, sf.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sfs)).x)
		var pw := minf(w, tw + 24.0)
		var hlh := fs * 1.12
		var slh := sfs * 1.25
		var ph := 10.0 + hl.size() * hlh + sl.size() * slh + 6.0
		var px := x if left else x + w - pw
		draw_style_box(UiTheme.box(Color(0.04, 0.03, 0.08, a), Color(col, 0.55 * a), 8, 1, 0), Rect2(px, y, pw, ph))
		var ty := y + 6.0
		for l in hl:
			ty += hlh
			_text(Vector2(px + 12.0, ty - fs * 0.2), l, fs, Color(col, a), hf, HORIZONTAL_ALIGNMENT_LEFT, -1, 5)
		for l in sl:
			ty += slh
			_text(Vector2(px + 12.0, ty - sfs * 0.3), l, sfs, Color(1, 1, 1, 0.92 * a), sf, HORIZONTAL_ALIGNMENT_LEFT, -1, 4)
		return ph

	## `s` broken into lines no wider than `w` at size `fs` (words kept whole,
	## " · " lists broken between items); empty when it needs more than `most`
	## lines or a single word is wider than `w`.
	static func _wrap(f: Font, s: String, fs: float, w: float, most: int) -> PackedStringArray:
		var joiner := " · " if s.contains(" · ") else " "
		var words := s.split(joiner, false)
		var out := PackedStringArray()
		var line := ""
		for word in words:
			var tryl := word if line == "" else line + joiner + word
			if f.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x <= w:
				line = tryl
				continue
			if line == "":
				return PackedStringArray()
			out.append(line)
			line = word
			if f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x > w:
				if joiner == " ":
					return PackedStringArray()
				# A list item too wide alone: break it on spaces.
				var parts := _wrap(f, line, fs, w, most)
				if parts.is_empty():
					return parts
				for k in range(parts.size() - 1):
					out.append(parts[k])
				line = parts[parts.size() - 1]
		if line != "":
			out.append(line)
		return out if out.size() <= most else PackedStringArray()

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
		_panel(r, 0.9)
		_text(Vector2(r.position.x, r.position.y + 22.0 * k), line, 16.0 * k, Color.WHITE, null, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _centre(g: Node, k: float) -> void:
		if g.phase != StackServer.Phase.COUNTDOWN:
			return
		var n := ceili(g.phase_left)
		var main: Rect2 = g.pane_rect(g.locals[0].id) if not g.is_split() else Rect2(Vector2.ZERO, size)
		var fs := 140.0 * k
		var frac: float = g.phase_left - floorf(g.phase_left)
		_text(Vector2(main.position.x, main.position.y + main.size.y * 0.45), str(n) if n > 0 else "GO", fs * (0.8 + 0.4 * frac), UiTheme.ACCENT_2, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, main.size.x, 12)
		# The round's rule, two short lines on plates, shrunk to fit the pane.
		var lines := ["First to stand over the ribbon for 3 s wins", "Hexes from rivals can knock you down"] if g.mode() == "race" \
			else ["Last tower standing wins: you have 3 lives", "A collapse (blocks falling off close together) costs one"]
		var y := main.position.y + main.size.y * 0.45 + 56.0 * k
		for i in range(lines.size()):
			var used: float = _plated(main.position.x, main.size.x, y, lines[i], (22.0 if i == 0 else 17.0) * k, Color.WHITE if i == 0 else Color(1, 1, 1, 0.85))
			y += used * 1.6

	func _feed(k: float) -> void:
		var y := size.y - 56.0 * k
		for i in range(hud._feed.size() - 1, -1, -1):
			var f: Array = hud._feed[i]
			var age := hud.now() - float(f[2])
			var a := clampf((FEED_LIFE - age) / 0.6, 0.0, 1.0)
			# A dark strip under each line: the sunset behind is orange too.
			var w := UiTheme.bold_font().get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(15.0 * k)).x
			draw_rect(Rect2(8, y - 16.0 * k, w + 12, 20.0 * k), Color(0.03, 0.02, 0.06, 0.9 * a))
			_text(Vector2(14, y), str(f[0]), 15.0 * k, Color(Color(f[1]).lerp(Color.WHITE, 0.35), a))
			y -= 20.0 * k

	## One line under the title: how the round was won. `who`: the winner as
	## the screen names them ("YOU" for this machine's player).
	static func why_won(rows: Array, surv: bool, who := "") -> String:
		if rows.is_empty():
			return ""
		var top: Array = rows[0]
		var w := who if who != "" else str(top[1])
		var you := w == "YOU"
		if surv:
			var standing := 0
			for r: Array in rows:
				if bool(r[11]) and not bool(r[9]):
					standing += 1
			if standing <= 1:
				return "%s %s the last tower standing" % [w, "are" if you else "is"]
			return "Time up: %d towers still standing, most lives left wins (then height)" % standing
		if bool(top[8]):
			return "%s held the ribbon for %d s" % [w, int(StackTower.HOLD)]
		return "Time up: nobody held the ribbon, the tallest tower wins"

	## For a lone local player who didn't win: how close it was.
	static func how_close(rows: Array, surv: bool, me: int, finish: float, wins_needed: int, match_over: bool) -> String:
		var mine: Array = []
		for r: Array in rows:
			if int(r[0]) == me:
				mine = r
		if mine.is_empty() or rows.is_empty() or int(rows[0][0]) == me:
			return ""
		var place := StackView._ordinal(int(mine[3]))
		var top: Array = rows[0]
		var line := ""
		if not bool(mine[11]):
			line = "YOU sat this round out"
		elif surv:
			if not bool(mine[9]):
				line = "YOU: %s, still standing with %d %s" % [place, int(mine[5]), "life" if int(mine[5]) == 1 else "lives"]
			elif int(mine[3]) == 2:
				line = "YOU: 2ND, the last tower to fall"
			else:
				line = "YOU: %s, %d %s outlasted you" % [place, int(mine[3]) - 1, "tower" if int(mine[3]) == 2 else "towers"]
		elif bool(mine[8]):
			line = "YOU: %s, over the ribbon too" % place
		elif float(mine[4]) >= finish:
			# Over the line when time ran out (or the winner got there first),
			# just not for the full hold.
			line = "YOU: %s, over the ribbon but not for %d s" % [place, int(StackTower.HOLD)]
		elif bool(top[8]):
			line = "YOU: %s, %.1f m short of the ribbon" % [place, maxf(0.1, finish - float(mine[4]))]
		else:
			line = "YOU: %s, %.1f m below the winner" % [place, maxf(0.1, float(top[4]) - float(mine[4]))]
		if match_over:
			line += "  ·  %d of %d round wins" % [int(mine[7]), wins_needed]
		return line

	## The podium: the top three on stone steps, everyone else in a list.
	func _results(g: Node, k: float) -> void:
		var age := hud.now() - hud._results_at
		var a := clampf(age * 3.0, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.02, 0.06, 0.86 * a))
		var cx := size.x * 0.5
		var surv: bool = g.mode() == "survival"
		var rows: Array = g.results
		var round_no := int(g.setup.get("round", 1))
		var win_id := int(rows[0][0])
		var winner: String = g.shown_name(win_id, str(rows[0][1]))
		var you_won := winner == "YOU"
		var title := ""
		if you_won:
			title = "YOU WIN THE MATCH!" if g.match_over else "YOU WIN ROUND %d!" % round_no
		else:
			title = ("%s WINS THE MATCH" if g.match_over else "%s WINS ROUND " + str(round_no)) % winner.to_upper()
		if you_won:
			_confetti(age, k)
		var pulse := 1.0 + (0.12 * maxf(0.0, 1.0 - age * 2.5) if you_won else 0.0)
		_text(Vector2(0, 84.0 * k), title, 52.0 * k * pulse, StackArt.GOLD if you_won else UiTheme.ACCENT_2, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 12)
		_text(Vector2(0, 120.0 * k), why_won(rows, surv, winner), 18.0 * k, Color(1, 1, 1, 0.85 * a), null, HORIZONTAL_ALIGNMENT_CENTER, size.x)
		if g.locals.size() == 1:
			var close := how_close(rows, surv, g.locals[0].id, g.finish_height(), int(g.setup.get("wins", 3)), g.match_over)
			if close != "":
				_plated(0, size.x, 156.0 * k, close, 22.0 * k, Color("#ffd9a8"), UiTheme.display_font(), Color(1, 0.85, 0.6, 0.4), a)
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
			_text(Vector2(x, name_y), g.shown_name(int(row[0]), str(row[1])), 22.0 * k, col.lightened(0.3), UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, sw)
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
			# One row: the name, and its numbers right after it (they used to
			# sit 260 px apart and read as two unrelated things).
			var nm := "%d.  %s" % [i + 1, g.shown_name(int(row[0]), str(row[1]))]
			var st := "%.1f m  ·  %d pieces  ·  %d %s" % [float(row[4]), int(row[6]), int(row[7]), "win" if int(row[7]) == 1 else "wins"]
			var bf := UiTheme.bold_font()
			var nw := bf.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17.0 * k)).x
			var sw2 := bf.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, int(15.0 * k)).x
			var rx := cx - (nw + 18.0 * k + sw2) * 0.5
			draw_rect(Rect2(rx - 10.0 * k, y - 18.0 * k, nw + 18.0 * k + sw2 + 20.0 * k, 24.0 * k), Color(1, 1, 1, 0.05))
			_text(Vector2(rx, y), nm, 17.0 * k, col.lightened(0.2))
			_text(Vector2(rx + nw + 18.0 * k, y), st, 15.0 * k, Color(1, 1, 1, 0.7))
			y += 28.0 * k
		var foot := "Next round in %d" % ceili(g.phase_left)
		foot += "  ·  ENTER / A to go now" if g.server != null else "  ·  ENTER / A hides this"
		if g.match_over:
			foot = "New match in %d" % ceili(g.phase_left) + ("  ·  ENTER / A to go now" if g.server != null else "")
			if g.party_host_back():
				foot = "Rematch in %d  ·  ENTER / A: rematch now  ·  ESC / B: back to the party" % ceili(g.phase_left)
		_text(Vector2(0, size.y - 70.0 * k), foot, 17.0 * k, Color(1, 1, 1, 0.8), null, HORIZONTAL_ALIGNMENT_CENTER, size.x)

	## Gold and colour flakes falling over the results when you won.
	func _confetti(age: float, k: float) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for i in range(90):
			var x0 := rng.randf() * size.x
			var speed := rng.randf_range(90.0, 220.0) * k
			var delay := rng.randf_range(0.0, 1.2)
			var t := age - delay
			if t < 0.0:
				continue
			var y := -20.0 + t * speed
			if y > size.y + 20.0:
				continue
			var x := x0 + sin(t * rng.randf_range(1.5, 3.5) + i) * 24.0 * k
			var c: Color = [StackArt.GOLD, Color("#ff7a90"), Color("#7ae0ff"), Color("#b6ff7a"), Color.WHITE][i % 5]
			var sz := rng.randf_range(5.0, 10.0) * k
			draw_set_transform(Vector2(x, y), t * rng.randf_range(2.0, 6.0), Vector2.ONE)
			draw_rect(Rect2(-sz * 0.5, -sz * 0.25, sz, sz * 0.5), Color(c, clampf(3.0 - t * 0.4, 0.0, 1.0)))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
