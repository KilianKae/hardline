class_name PullHud
extends CanvasLayer
## Timberline's HUD, drawn in one pass: the round and the turn order with
## points, whose turn it is and their clock, the GRIP meter (how hard the
## block fights the hand) and the SWAY meter (how much the tower moves)
## while a block is out, control hints on your own turn, callouts, the
## round table and the match podium. The pause menu sits on top.

const WOOD := Color("#e8b36a")
const PINE := Color("#8fd16a")

var game: Node
var _canvas: Canvas
var _pause: PanelContainer
var _pause_first: Button
var _start_now: Button
var _gp: GamePause
var _bigs: Array = []  # [text, color, born, life, sub]
var _feed: Array = []  # [text, color, born]
var results_at := 0.0

func _ready() -> void:
	layer = 10
	_canvas = Canvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_pause()

static func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func big(text: String, col: Color, life := 1.8, sub := "") -> void:
	_bigs = [[text, col, now(), life, sub]]

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, now()])
	# At most two lines at once: the newest replaces the oldest.
	if _feed.size() > 2:
		_feed.pop_front()

## A new turn is starting: whatever callout is up goes within `left` s
## (IT STANDS must not hang over the next player's pull).
func cut_bigs(left := 0.35) -> void:
	for b: Array in _bigs:
		var age := now() - float(b[2])
		b[3] = minf(float(b[3]), age + left)

func show_results() -> void:
	results_at = now()

func blocks_input() -> bool:
	return _pause.visible

func _process(_delta: float) -> void:
	_canvas.queue_redraw()
	if _start_now != null:
		var s: Variant = game.get("server")
		_start_now.visible = s != null and int((s as PullServer).phase) == PullServer.Phase.LOBBY

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.add_theme_stylebox_override("panel", UiTheme.box(Color(0.07, 0.05, 0.04, 0.94), Color("#6b4a2a"), 12, 1, 22))
	_pause.visible = false
	_pause.theme = UiTheme.get_theme()
	add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause.add_child(v)
	v.add_child(UiTheme.display("PAUSED", 30, WOOD))
	var note := UiTheme.label("The table keeps running behind this menu.", 14, UiTheme.MUTED)
	v.add_child(note)
	_pause_first = UiTheme.button("RESUME", toggle_pause, 280)
	v.add_child(_pause_first)
	_start_now = UiTheme.button("START NOW", func() -> void:
		toggle_pause()
		var s: Variant = game.get("server")
		if s != null:
			(s as PullServer).skip_lobby(), 280)
	v.add_child(_start_now)
	v.add_child(UiTheme.button(Party.leave_label("LEAVE GAME"), func() -> void: game.call("leave_game"), 280))
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The table keeps running behind this menu.",
		"countdown": false,
		"party_parent": v,
		"party_width": 280,
	})

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.set("paused", _pause.visible)
	if _pause.visible:
		if _gp != null:
			_gp.sync(true)
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()
	elif _gp != null:
		_gp.sync(false)

class Canvas extends Control:
	var hud: PullHud

	func _draw() -> void:
		var g: Node = hud.game
		if g == null:
			return
		var k := minf(size.x / 1280.0, size.y / 720.0)
		_order(g, k)
		_banner(g, k)
		_meters(g, k)
		_marker(g, k)
		_hints(g, k)
		_bigs(k)
		_feed(k)
		_results(g, k)

	func _text(p: Vector2, text: String, sz: float, col: Color, font: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
		var f := font if font != null else UiTheme.bold_font()
		# Right or centre aligned with no width: anchor at p (draw_string
		# needs a width to align in).
		if w < 0.0 and align != HORIZONTAL_ALIGNMENT_LEFT:
			var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz)).x
			p.x -= tw if align == HORIZONTAL_ALIGNMENT_RIGHT else tw * 0.5
			align = HORIZONTAL_ALIGNMENT_LEFT
		draw_string_outline(f, p, text, align, w, int(sz), maxi(2, int(sz * 0.14)), Color(0, 0, 0, 0.6))
		draw_string(f, p, text, align, w, int(sz), col)

	static func _tp(n: int) -> String:
		return "no topples" if n == 0 else ("1 topple" if n == 1 else "%d topples" % n)

	## Text with a thick, solid outline (callouts over the play field).
	func _loud(p: Vector2, text: String, sz: float, col: Color, w: float, a := 1.0) -> void:
		var f := UiTheme.display_font()
		draw_string_outline(f, p, text, HORIZONTAL_ALIGNMENT_CENTER, w, int(sz), maxi(4, int(sz * 0.2)), Color(0.03, 0.02, 0.01, a))
		draw_string(f, p, text, HORIZONTAL_ALIGNMENT_CENTER, w, int(sz), Color(col, a))

	func _panel(r: Rect2, a := 0.72) -> void:
		draw_style_box(UiTheme.box(Color(0.06, 0.045, 0.035, a), Color(1, 0.85, 0.6, 0.12), int(10), 1, 0), r)

	## Turn order down the left: who is up, everyone's points.
	func _order(g: Node, k: float) -> void:
		var rows: Array = g.call("order_rows")
		if rows.is_empty():
			return
		# The results table has the standings (and the podium is wider than the gap).
		if int(g.get("phase")) == PullServer.Phase.RESULTS and not (g.get("results") as Array).is_empty():
			return
		var setup: Dictionary = g.get("setup")
		var x := 22.0 * k
		var y := 22.0 * k
		var w := 262.0 * k
		var h := (58.0 + 30.0 * rows.size()) * k
		_panel(Rect2(x, y, w, h))
		_text(Vector2(x + 14 * k, y + 28 * k), "TIMBERLINE", 20 * k, PullHud.WOOD, UiTheme.display_font())
		_text(Vector2(x + w - 14 * k, y + 27 * k), "ROUND %d/%d" % [int(setup.get("round", 1)), int(setup.get("rounds", 3))],
			14 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT, -1)
		var cur := int(g.get("current"))
		var ty := y + 56 * k
		var cur_i := -1
		for i in range(rows.size()):
			if int(rows[i][0]) == cur:
				cur_i = i
		var turning := int(g.get("phase")) == PullServer.Phase.TURN
		for ri in range(rows.size()):
			var row: Array = rows[ri]
			var id := int(row[0])
			var col: Color = row[2]
			var on := id == cur and int(g.get("phase")) == PullServer.Phase.TURN
			if on:
				draw_rect(Rect2(x + 6 * k, ty - 20 * k, w - 12 * k, 27 * k), Color(col, 0.22))
				_text(Vector2(x + 10 * k, ty), "▸", 16 * k, col)
			draw_circle(Vector2(x + 30 * k, ty - 6 * k), 6 * k, col)
			var name := str(row[1])
			_text(Vector2(x + 44 * k, ty), name, 16 * k, Color.WHITE if on else (UiTheme.ACCENT_2 if bool(row[5]) else UiTheme.TEXT), null, HORIZONTAL_ALIGNMENT_LEFT, 120 * k)
			# Who's up next, and how many turns until yours.
			var dist := posmod(ri - cur_i, rows.size()) if cur_i >= 0 and turning else -1
			var tag := ""
			if bool(row[5]) and dist > 1:
				tag = "in %d" % dist
			elif dist == 1:
				tag = "NEXT"
			if tag != "":
				_text(Vector2(x + w - 58 * k, ty - 1 * k), tag, 12 * k, UiTheme.ACCENT_2 if dist == 1 or bool(row[5]) else UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT, -1)
			# Points so far (+1 pull, +2 risky, -3 topple).
			var pts := int(row[3])
			var pcol := PullHud.PINE if pts > 0 else (UiTheme.ACCENT if pts < 0 else UiTheme.MUTED)
			var ptxt := "+%d" % pts if pts > 0 else str(pts)
			_text(Vector2(x + w - 14 * k, ty), ptxt, 16 * k, pcol, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_RIGHT, -1)
			ty += 30 * k

	## Top middle: whose turn, the clock; the lobby and build in between.
	func _banner(g: Node, k: float) -> void:
		var phase := int(g.get("phase"))
		var c := Vector2(size.x * 0.5, 0)
		var left := float(g.get("phase_left"))
		match phase:
			PullServer.Phase.LOBBY:
				var host := g.get("server") != null
				_panel(Rect2(c.x - 360 * k, 18 * k, 720 * k, 88 * k))
				_text(Vector2(c.x - 400 * k, 54 * k), "WAITING FOR PLAYERS", 30 * k, PullHud.WOOD, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, 800 * k)
				var sub := "Starting in %d  ·  %s" % [int(ceil(maxf(0.0, left))), "ENTER / A to start now" if host else "the host starts the game"]
				_text(Vector2(c.x - 400 * k, 84 * k), sub, 17 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_CENTER, 800 * k)
			PullServer.Phase.BUILD:
				_panel(Rect2(c.x - 360 * k, 18 * k, 720 * k, 88 * k))
				_text(Vector2(c.x - 400 * k, 54 * k), "STACKING A FRESH TOWER", 30 * k, PullHud.WOOD, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, 800 * k)
				_text(Vector2(c.x - 400 * k, 84 * k), "Pull blocks for points (+1, +2 risky). Topple it: -3. Most points wins.", 17 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_CENTER, 800 * k)
			PullServer.Phase.TURN, PullServer.Phase.FALL:
				var cur := int(g.get("current"))
				var col: Color = g.call("color_of", cur)
				var mine := bool(g.call("is_my_turn"))
				var who_name := str(g.call("name_of", cur))
				var title := "YOUR TURN" if mine or who_name == "YOU" else "%s'S TURN" % who_name.to_upper()
				if bool(g.call("hotseat")) and mine:
					title = "%s · YOUR TURN" % str(g.call("name_of", cur)).to_upper()
				var w := 520 * k
				# Top right, clear of the tower's top (where the block goes).
				c.x = size.x - 24 * k - w * 0.5
				_panel(Rect2(c.x - w * 0.5, 16 * k, w, 86 * k), 0.6)
				draw_rect(Rect2(c.x - w * 0.5, 16 * k, 6 * k, 86 * k), col)
				_text(Vector2(c.x - w * 0.5 + 24 * k, 54 * k), title, 30 * k, col.lightened(0.25), UiTheme.display_font(), HORIZONTAL_ALIGNMENT_LEFT, w - 140 * k)
				var stage := int(g.call("view_stage"))
				var what: String = ["Picking a block", "Sliding it out…", "Lifting it clear", "Choosing where it goes", "Setting it down", "Will it stand?", "It stands", "TIMBER!"][clampi(stage, 0, 7)]
				_text(Vector2(c.x - w * 0.5 + 24 * k, 84 * k), what, 16 * k, UiTheme.MUTED)
				# The clock.
				var clock := float(g.get("clock"))
				var stopped := bool(g.get("clock_stopped")) or phase == PullServer.Phase.FALL
				var limit := maxf(1.0, float(g.get("turn_limit")))
				var cc := Vector2(c.x + w * 0.5 - 50 * k, 59 * k)
				var frac := clampf(clock / limit, 0.0, 1.0)
				var ccol := PullHud.PINE if frac > 0.4 else (UiTheme.ACCENT_2 if frac > 0.2 else UiTheme.ACCENT)
				if stopped:
					ccol = UiTheme.MUTED
				draw_arc(cc, 30 * k, 0.0, TAU, 48, Color(1, 1, 1, 0.12), 6 * k, true)
				draw_arc(cc, 30 * k, -PI * 0.5, -PI * 0.5 + TAU * frac, 48, ccol, 6 * k, true)
				var secs := int(ceil(maxf(0.0, clock)))
				var pop := 1.0
				if not stopped and secs <= 5:
					pop = 1.0 + 0.25 * maxf(0.0, 1.0 - fmod(clock, 1.0) * 3.0)
				_text(cc + Vector2(-40 * k, 10 * k * pop), "%d" % secs if not stopped else "–", 28 * k * pop, ccol, UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, 80 * k)

	## GRIP and SWAY on the right while a block is out.
	func _meters(g: Node, k: float) -> void:
		var stage := int(g.call("view_stage"))
		if int(g.get("phase")) != PullServer.Phase.TURN or stage < PullTurn.Stage.PULL or stage > PullTurn.Stage.SETTLE:
			return
		var strain := float(g.call("view_strain"))
		var sway := clampf(float(g.call("view_sway")), 0.0, 1.0)
		var x := size.x - 120 * k
		var y := size.y * 0.5 - 150 * k
		_panel(Rect2(x - 18 * k, y - 40 * k, 120 * k, 400 * k), 0.55)
		var pairs := [["GRIP", strain if stage == PullTurn.Stage.PULL else 0.0, x], ["SWAY", sway, x + 46 * k]]
		for p: Array in pairs:
			var v: float = p[1]
			var bx: float = p[2]
			var hh := 250 * k
			draw_rect(Rect2(bx, y, 26 * k, hh), Color(1, 1, 1, 0.08))
			var col := Color("#7cd26a").lerp(UiTheme.ACCENT_2, clampf(v * 1.8, 0.0, 1.0)).lerp(UiTheme.ACCENT, clampf((v - 0.55) * 2.2, 0.0, 1.0))
			var fh := hh * clampf(v, 0.0, 1.0)
			draw_rect(Rect2(bx, y + hh - fh, 26 * k, fh), col)
			for t in range(1, 4):
				draw_line(Vector2(bx, y + hh * t / 4.0), Vector2(bx + 26 * k, y + hh * t / 4.0), Color(0, 0, 0, 0.35), 1.0)
			_text(Vector2(bx - 12 * k, y + hh + 26 * k), str(p[0]), 13 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_CENTER, 50 * k)
		# Blocks down this turn: TOPPLE_BLOCKS of them and the tower is down.
		var downs := int(g.call("view_downs"))
		var py := y + 250 * k + 62 * k
		_text(Vector2(x - 18 * k, py), "DOWN", 13 * k, UiTheme.MUTED, null, HORIZONTAL_ALIGNMENT_CENTER, 120 * k)
		for i in range(PullTower.TOPPLE_BLOCKS):
			var c := Vector2(x + 13 * k + i * 30 * k, py + 20 * k)
			draw_circle(c, 10 * k, Color(1, 1, 1, 0.1))
			if i < downs:
				draw_circle(c, 8 * k, UiTheme.ACCENT if downs >= 2 else UiTheme.ACCENT_2)
		if stage == PullTurn.Stage.PULL and strain > 0.85:
			var blink := 0.5 + 0.5 * sin(PullHud.now() * 14.0)
			_text(Vector2(x - 40 * k, y - 12 * k), "IT'S PINCHED", 13 * k, Color(UiTheme.ACCENT, 0.5 + 0.5 * blink), null, HORIZONTAL_ALIGNMENT_CENTER, 150 * k)

	## Watching someone else: call whether it stands (side points, your own).
	func _call_hint(g: Node, k: float) -> void:
		if int(g.get("phase")) != PullServer.Phase.TURN:
			return
		var c := int(g.get("my_call"))
		var pts := int(g.get("call_points"))
		var text := ""
		var col := UiTheme.TEXT
		if bool(g.call("can_call")):
			var pad := Pad.using_pad
			text = "CALL IT:   %s  IT STANDS (+%d)   ·   %s  IT FALLS (+%d)" % ["▲" if pad else "W / ↑", 1, "▼" if pad else "S / ↓", 3]
		elif c != 0:
			text = "Your call: %s" % ("IT STANDS" if c > 0 else "IT FALLS")
			col = UiTheme.ACCENT_2
		else:
			return
		if pts > 0 or int(g.get("calls_made")) > 0:
			text += "      CALLS %d / %d  ·  %d pt%s" % [int(g.get("calls_right")), int(g.get("calls_made")), pts, "" if pts == 1 else "s"]
		var w := 820 * k
		_panel(Rect2(size.x * 0.5 - w * 0.5, size.y - 66 * k, w, 44 * k), 0.6)
		_text(Vector2(size.x * 0.5 - w * 0.5, size.y - 37 * k), text, 16 * k, col, null, HORIZONTAL_ALIGNMENT_CENTER, w)

	## Under the podium: the rematch, and the way back to the party, and your calls.
	func _final_footer(g: Node) -> String:
		var t := "New match in %d  ·  ENTER / A to go on" % int(ceil(float(g.get("phase_left"))))
		if Party.active():
			t += "  ·  ESC: %s" % Party.leave_label("leave").to_lower()
		if int(g.get("calls_made")) > 0:
			t += "  ·  your calls %d / %d, %d pts" % [int(g.get("calls_right")), int(g.get("calls_made")), int(g.get("call_points"))]
		return t

	## A pulsing ring and arrow on the block being picked (anyone's turn).
	func _marker(g: Node, k: float) -> void:
		if int(g.get("phase")) != PullServer.Phase.TURN or int(g.call("view_stage")) != PullTurn.Stage.SELECT:
			return
		var tw: PullTower = g.get("tower")
		var sel := int(g.call("view_sel"))
		var cam := get_viewport().get_camera_3d()
		if tw == null or cam == null or sel < 0 or sel >= tw.count():
			return
		# The end or side of the block that faces the camera (its centre is
		# deep inside the tower when you look at its end).
		var b: Node3D = tw.blocks[sel]
		var p3: Vector3 = b.global_position
		var ax := b.global_transform.basis.x.normalized()
		var to_cam := (cam.global_position - p3).normalized()
		if absf(ax.dot(to_cam)) > 0.55:
			p3 += ax * signf(ax.dot(to_cam)) * PullTower.L * 0.5
		if cam.is_position_behind(p3):
			return
		var p := cam.unproject_position(p3)
		var t := Time.get_ticks_msec() / 1000.0
		var col := Color(0.3, 0.92, 1.0)
		var r := (20.0 + 4.0 * sin(t * 5.0)) * k
		draw_arc(p, r, 0, TAU, 40, Color(col, 0.95), 3.0 * k, true)
		var tip := p + Vector2(0, -r - 6 * k)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, -18) * k, tip + Vector2(11, -18) * k]), col)

	func _hints(g: Node, k: float) -> void:
		if bool(g.get("paused")):
			return
		if not bool(g.call("is_my_turn")):
			_call_hint(g, k)
			return
		var stage := int(g.call("view_stage"))
		# The mouse's rubber band: from where the button went down to the pointer.
		var inp: PullInput = g.get("input")
		if stage == PullTurn.Stage.PULL and inp != null and inp.dragging():
			var a := inp.drag_from
			var b := inp.mouse_pos()
			var m := absf(inp.drag_amount())
			var bc := Color("#7cd26a").lerp(UiTheme.ACCENT_2, m)
			draw_circle(a, 7 * k, Color(1, 1, 1, 0.5))
			draw_line(a, b, Color(bc, 0.85), 3.0 * k, true)
			draw_circle(b, 9 * k, Color(bc, 0.9))
		var pad := Pad.using_pad
		var text := ""
		match stage:
			PullTurn.Stage.SELECT:
				text = "D-PAD / STICK choose   ·   LB RB turn the tower   ·   A take hold" if pad \
					else "ARROWS / WASD or the MOUSE choose   ·   Q E turn the tower   ·   SPACE or CLICK take hold"
			PullTurn.Stage.PULL:
				text = "STICK DOWN pull it out   ·   UP push it through   ·   B let go" if pad \
					else "S / ↓ pull it out   ·   W / ↑ push it through   ·   or HOLD the mouse and draw it down   ·   ESC let go"
			PullTurn.Stage.PLACE:
				text = "◂ ▸ choose a spot   ·   A set it down" if pad else "◂ ▸ or the MOUSE choose a spot   ·   SPACE or CLICK set it down"
		if text == "":
			return
		var w := 980 * k
		_panel(Rect2(size.x * 0.5 - w * 0.5, size.y - 66 * k, w, 44 * k), 0.6)
		_text(Vector2(size.x * 0.5 - w * 0.5, size.y - 37 * k), text, 16 * k, UiTheme.TEXT, null, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _bigs(k: float) -> void:
		var t := PullHud.now()
		var keep: Array = []
		for b: Array in hud._bigs:
			var age := t - float(b[2])
			if age > float(b[3]):
				continue
			keep.append(b)
			# Snap in, stay solid, and fade only in the last 0.2 s.
			var a := clampf(minf(age * 8.0, (float(b[3]) - age) * 5.0), 0.0, 1.0)
			var pop := 1.0 + 0.15 * maxf(0.0, 1.0 - age * 5.0)
			var col: Color = b[1]
			# Left of the tower, under the order panel (8 rows end near 0.36).
			# In the left margin, under the order panel, on a solid dark plate
			# sized to the words (the forest behind is dark and busy). Left
			# anchored, so it never reaches in over the tower.
			var bx := 22 * k
			var by := size.y * 0.5
			# Sized with the pop, so the plate always holds the whole word.
			var sz := 50 * k * pop
			var sub := str(b[4])
			var tw := UiTheme.display_font().get_string_size(str(b[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz)).x
			if sub != "":
				tw = maxf(tw, UiTheme.bold_font().get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, int(18 * k)).x)
			var pw := tw + 44 * k
			_panel(Rect2(bx, by - 54 * k, pw, (78.0 if sub == "" else 104.0) * k), 0.9 * a)
			_loud(Vector2(bx, by), str(b[0]), sz, col, pw, a)
			if sub != "":
				_text(Vector2(bx, by + 32 * k), sub, 18 * k, Color(UiTheme.TEXT, a), null, HORIZONTAL_ALIGNMENT_CENTER, pw)
		hud._bigs = keep

	func _feed(k: float) -> void:
		var t := PullHud.now()
		var y := size.y - 90 * k
		for i in range(hud._feed.size() - 1, -1, -1):
			var f: Array = hud._feed[i]
			var age := t - float(f[2])
			if age > 5.0:
				continue
			var a := clampf((5.0 - age) * 2.0, 0.0, 1.0)
			var fw := UiTheme.bold_font().get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(17 * k)).x
			_panel(Rect2(16 * k, y - 22 * k, fw + 20 * k, 30 * k), 0.8 * a)
			_text(Vector2(26 * k, y), str(f[0]), 17 * k, Color(f[1], a))
			y -= 34 * k

	## The round table, or the podium after the last round.
	func _results(g: Node, k: float) -> void:
		var rows: Array = g.get("results")
		if rows.is_empty() or int(g.get("phase")) != PullServer.Phase.RESULTS:
			return
		var final := bool(g.get("final"))
		var age := PullHud.now() - hud.results_at
		var a := clampf(age * 3.0, 0.0, 1.0)
		var w := 640 * k
		var top := size.y * 0.15
		if final:
			_podium(g, rows, k, a)
			return
		var hh := (178 + 34 * rows.size()) * k
		_panel(Rect2(size.x * 0.5 - w * 0.5, top, w, hh), 0.92 * a)
		var setup: Dictionary = g.get("setup")
		var head: Array = g.call("result_headline")
		var pop := 1.0 + 0.25 * maxf(0.0, 1.0 - age * 4.0)
		_text(Vector2(size.x * 0.5 - w * 0.5, top + 30 * k), "ROUND %d OF %d" % [int(setup.get("round", 1)), int(setup.get("rounds", 3))], 15 * k, Color(PullHud.WOOD, a), null, HORIZONTAL_ALIGNMENT_CENTER, w)
		_loud(Vector2(size.x * 0.5 - w * 0.5, top + 78 * k), str(head[0]), 44 * k * pop, head[1], w, a)
		_text(Vector2(size.x * 0.5 - w * 0.5, top + 110 * k), str(head[2]), 17 * k, Color(UiTheme.TEXT, a), null, HORIZONTAL_ALIGNMENT_CENTER, w)
		var y := top + 152 * k
		_text(Vector2(size.x * 0.5 + 10 * k, y - 4 * k), "PTS", 12 * k, Color(UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, 76 * k)
		_text(Vector2(size.x * 0.5 + 96 * k, y - 4 * k), "PULLS", 12 * k, Color(UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, 76 * k)
		_text(Vector2(size.x * 0.5 + 182 * k, y - 4 * k), "TOPPLES", 12 * k, Color(UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, 76 * k)
		y += 22 * k
		for row: Array in rows:
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			draw_circle(Vector2(size.x * 0.5 - w * 0.5 + 46 * k, y - 6 * k), 7 * k, Color(col, a))
			_text(Vector2(size.x * 0.5 - w * 0.5 + 20 * k, y), "%d" % int(row[7]), 16 * k, Color(UiTheme.MUTED, a))
			var me := bool(g.call("shown_name", int(row[0]), "") == "YOU")
			if me:
				draw_rect(Rect2(size.x * 0.5 - w * 0.5 + 12 * k, y - 24 * k, w - 24 * k, 32 * k), Color(UiTheme.ACCENT_2, 0.14 * a))
			_text(Vector2(size.x * 0.5 - w * 0.5 + 62 * k, y), str(g.call("shown_name", int(row[0]), str(row[1]))) + ("   toppled it" if bool(row[8]) else ""), 18 * k, Color(UiTheme.ACCENT if bool(row[8]) else (UiTheme.ACCENT_2 if me else UiTheme.TEXT), a))
			var pts := int(row[3])
			var pcol := PullHud.PINE if pts > 0 else (UiTheme.ACCENT if pts < 0 else UiTheme.TEXT)
			_text(Vector2(size.x * 0.5 + 10 * k, y), "+%d" % pts if pts > 0 else "%d" % pts, 20 * k, Color(pcol, a), UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, 76 * k)
			_text(Vector2(size.x * 0.5 + 96 * k, y), "%d" % int(row[4]), 18 * k, Color(UiTheme.TEXT, a), null, HORIZONTAL_ALIGNMENT_CENTER, 76 * k)
			_text(Vector2(size.x * 0.5 + 182 * k, y), "%d" % int(row[5]), 18 * k, Color(UiTheme.ACCENT if int(row[5]) > 0 else UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, 76 * k)
			y += 34 * k
		_text(Vector2(size.x * 0.5 - w * 0.5, top + hh - 16 * k), "Next round in %d  ·  ENTER / A to go on" % int(ceil(float(g.get("phase_left")))), 14 * k, Color(UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, w)

	func _podium(g: Node, rows: Array, k: float, a: float) -> void:
		var cx := size.x * 0.5
		var base := size.y * 0.68
		_panel(Rect2(cx - 380 * k, size.y * 0.1, 760 * k, size.y * 0.82), 0.92 * a)
		var head: Array = g.call("result_headline")
		var age := PullHud.now() - hud.results_at
		var pop := 1.0 + 0.35 * maxf(0.0, 1.0 - age * 3.0)
		_text(Vector2(cx - 380 * k, size.y * 0.1 + 30 * k), "MATCH OVER", 15 * k, Color(PullHud.WOOD, a), null, HORIZONTAL_ALIGNMENT_CENTER, 760 * k)
		_loud(Vector2(cx - 380 * k, size.y * 0.1 + 88 * k), str(head[0]), 58 * k * pop, head[1], 760 * k, a)
		_text(Vector2(cx - 380 * k, size.y * 0.1 + 122 * k), str(head[2]), 18 * k, Color(UiTheme.TEXT, a), null, HORIZONTAL_ALIGNMENT_CENTER, 760 * k)
		var spots := [[0, 0.0, 190.0], [1, -220.0, 150.0], [2, 220.0, 110.0]]
		# rows are in final order; places may tie.
		for s: Array in spots:
			var i: int = s[0]
			if i >= rows.size():
				continue
			var row: Array = rows[i]
			var x := cx + float(s[1]) * k
			var hh := float(s[2]) * k * clampf(a * 1.4 - 0.2 * i, 0.0, 1.0)
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			draw_rect(Rect2(x - 80 * k, base - hh, 160 * k, hh), Color(col.darkened(0.35), a))
			draw_rect(Rect2(x - 80 * k, base - hh, 160 * k, 6 * k), Color(col, a))
			_text(Vector2(x - 80 * k, base - hh + 44 * k), "%d" % int(row[7]), 34 * k, Color(1, 1, 1, a), UiTheme.display_font(), HORIZONTAL_ALIGNMENT_CENTER, 160 * k)
			_text(Vector2(x - 120 * k, base - hh - 40 * k), str(g.call("shown_name", int(row[0]), str(row[1]))), 22 * k, Color(col.lightened(0.3), a), null, HORIZONTAL_ALIGNMENT_CENTER, 240 * k)
			_text(Vector2(x - 120 * k, base - hh - 16 * k), "%d pts · %d pulls · %s" % [int(row[3]), int(row[4]), _tp(int(row[5]))], 14 * k, Color(UiTheme.TEXT, a), null, HORIZONTAL_ALIGNMENT_CENTER, 240 * k)
		var y := base + 34 * k
		for i in range(3, rows.size()):
			var row: Array = rows[i]
			_text(Vector2(cx - 300 * k, y), "%d.  %s   %d pts · %s" % [int(row[7]), str(g.call("shown_name", int(row[0]), str(row[1]))), int(row[3]), _tp(int(row[5]))], 16 * k, Color(UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, 600 * k)
			y += 22 * k
		_text(Vector2(cx - 380 * k, size.y * 0.92 - 18 * k), _final_footer(g), 14 * k, Color(UiTheme.MUTED, a), null, HORIZONTAL_ALIGNMENT_CENTER, 760 * k)
