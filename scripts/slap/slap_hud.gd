class_name SlapHud
extends CanvasLayer
## Slapline's HUD over the table: the clock and phase (top left), the active
## slap rules as chips with example cards (left), joins and knock-outs
## (top right), the big callouts ("PAIR!") above the pile, the lobby card,
## the pause menu and the results podium with the rematch countdown.

const RULE_EXAMPLES := {
	SlapRules.JACK: [10], SlapRules.PAIR: [6, 19], SlapRules.SANDWICH: [4, 47, 30], SlapRules.TENS: [2, 45],
	SlapRules.RUN: [3, 17, 31], SlapRules.ROYALS: [11, 25],
}

var game: Node
var canvas: HudCanvas
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _big := {}
var _feed: Array = []
var _results_t := 0.0
## In a party: the results screen's way back (host: everyone to the party view).
var _party_btn: Button

func _ready() -> void:
	layer = 5
	canvas = HudCanvas.new()
	canvas.hud = self
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	_build_pause()
	if Party.active():
		# Mouse only (no focus): Space is the slap key and would press it. Esc / Start work too.
		_party_btn = UiTheme.button(Party.leave_label("LEAVE GAME") + "  (ESC)", func() -> void: game.call("leave_game"), 300)
		_party_btn.focus_mode = Control.FOCUS_NONE
		_party_btn.visible = false
		add_child(_party_btn)

func rebuild() -> void:
	canvas.queue_redraw()

## A callout over the pile: `text` huge, `cards` (the proof: the pattern, or
## what was slapped) raised above the hands under it, then `sub`.
func big(text: String, col: Color, life: float, sub := "", sub_col := UiTheme.TEXT, cards: Array = []) -> void:
	_big = {"text": text, "color": col, "t": 0.0, "life": life, "sub": sub, "sub_color": sub_col, "cards": cards}

func feed(text: String, col: Color) -> void:
	_feed.append({"text": text, "color": col, "t": 0.0})
	if _feed.size() > 5:
		_feed.pop_front()

## The podium waits a beat, so the slap that won the game gets its callout.
const PODIUM_DELAY := 1.6

func show_results() -> void:
	_results_t = -PODIUM_DELAY

func _process(delta: float) -> void:
	if not _big.is_empty():
		_big.t = float(_big.t) + delta
		if float(_big.t) > float(_big.life):
			_big = {}
	var keep: Array = []
	for f: Dictionary in _feed:
		f.t = float(f.t) + delta
		if float(f.t) < 7.0:
			keep.append(f)
	_feed = keep
	_results_t += delta
	if _party_btn != null:
		_party_btn.visible = int(game.phase) == SlapServer.Phase.RESULTS and _results_t >= 0.0
		_party_btn.position = Vector2((canvas.size.x - _party_btn.size.x) * 0.5, canvas.size.y - 96.0)
	canvas.queue_redraw()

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
	var note := UiTheme.label("The cards keep flipping while you're here.", 15, UiTheme.MUTED)
	v.add_child(note)
	_pause_first = UiTheme.button("RESUME", toggle_pause, 300)
	v.add_child(_pause_first)
	if game != null and game.get("server") != null:
		v.add_child(UiTheme.button("DEAL NOW (SKIP THE LOBBY)", func() -> void:
			toggle_pause()
			var s: SlapServer = game.get("server")
			if s != null:
				s.skip_lobby(), 300))
	v.add_child(UiTheme.button("INVITE STEAM FRIENDS", func() -> void: Net.invite_friends(), 300))
	v.add_child(UiTheme.button(Party.leave_label("LEAVE GAME"), func() -> void: game.call("leave_game"), 300))
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The cards keep flipping while you're here.",
		"countdown": true,
		"party_parent": v,
		"party_width": 300,
	})

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	game.set("paused", _pause.visible)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible and not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if not _pause.visible and game.locals.size() <= 1 and not Settings.bot:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _pause.visible:
		if _gp != null:
			_gp.sync(true)
		_pause.reset_size()
		_pause.position = (canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()
	elif _gp != null:
		_gp.sync(false)

class HudCanvas extends Control:
	var hud: SlapHud
	var _font: Font
	var _bold: Font
	var _faces := {}

	func _ready() -> void:
		_font = UiTheme.display_font()
		_bold = UiTheme.bold_font()

	func _face(c: int) -> Texture2D:
		if not _faces.has(c):
			_faces[c] = load("res://assets/slap/card_%d.svg" % c)
		return _faces[c]

	func _draw() -> void:
		var g: Node = hud.game
		if g == null:
			return
		# What to slap leads; the clock sits under it.
		_clock(g, _rules(g))
		_feed()
		_lobby(g)
		_watching(g)
		_callout()
		if int(g.phase) == SlapServer.Phase.RESULTS and not (g.results as Array).is_empty() and hud._results_t >= 0.0:
			_podium(g)

	func _panel(r: Rect2, edge := UiTheme.HUD_EDGE) -> void:
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, edge, 10, 1, 0), r)

	const CLOCK_SHOW := 30.0

	func _clock(g: Node, top: float) -> void:
		var ph: int = g.phase
		var sudden := SlapServer.sudden(ph)
		# Hidden in most of the main round (the rules lead); it shows for the
		# last CLOCK_SHOW seconds, small, and grows for the last 10.
		if ph == SlapServer.Phase.PLAY and float(g.left) > CLOCK_SHOW:
			return
		var quiet := ph == SlapServer.Phase.PLAY and float(g.left) > 10.0
		var r := Rect2(16, top, 226, 54 if quiet else 70)
		_panel(r, UiTheme.ACCENT if sudden else UiTheme.HUD_EDGE)
		var l := float(g.left)
		var big := "%d:%02d" % [int(l) / 60, int(l) % 60]
		var cap := ""
		var col := UiTheme.TEXT
		match ph:
			SlapServer.Phase.LOBBY:
				cap = "LOBBY · DEAL IN"
				big = "%d" % int(ceil(l))
			SlapServer.Phase.DEAL:
				cap = "DEALING"
				big = "%d CARDS" % (52 * 2)
			SlapServer.Phase.PLAY:
				cap = "SUDDEN DEATH IN"
				if l <= 10.0:
					col = UiTheme.ACCENT if int(l * 4.0) % 2 == 0 else UiTheme.ACCENT_2
			SlapServer.Phase.SUDDEN:
				cap = "SUDDEN DEATH · NEXT CUT"
				big = "%.1f" % l if l < 5.0 else "%d" % int(ceil(l))
				col = UiTheme.ACCENT
			SlapServer.Phase.FINAL:
				cap = "FINAL SLAP · 2 LEFT"
				big = "NEXT PILE WINS"
				col = UiTheme.ACCENT_2
			SlapServer.Phase.RESULTS:
				cap = "REMATCH IN"
				big = "%d" % int(ceil(l))
		draw_string(_bold, r.position + Vector2(14, 20), cap, HORIZONTAL_ALIGNMENT_LEFT, 200, 12, UiTheme.MUTED)
		var by := 44.0 if quiet else 58.0
		# Shrink to fit the box ("NEXT PILE WINS" was cut to "NEXT PILE WI").
		var fs := 22 if quiet else 34
		var room := r.size.x - 28.0 - (100.0 if g.playing() and ph != SlapServer.Phase.FINAL else 0.0)
		while fs > 14 and _font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs -= 1
		draw_string(_font, r.position + Vector2(14, by), big, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col if not quiet else UiTheme.MUTED.lightened(0.2))
		if g.playing() and ph != SlapServer.Phase.FINAL:
			var pile := (g.up as Array).size() + int(g.down)
			draw_string(_bold, r.position + Vector2(120, by), "PILE %d" % pile, HORIZONTAL_ALIGNMENT_RIGHT, 92, 16, UiTheme.ACCENT_2)

	## Draws SLAP ON and its rule chips from the top; returns the y below them.
	func _rules(g: Node) -> float:
		var list := SlapRules.rule_list(int(g.rules))
		var y := 12.0
		draw_string(_bold, Vector2(18, y + 12), "SLAP ON", HORIZONTAL_ALIGNMENT_LEFT, 200, 13, UiTheme.MUTED)
		y += 20.0
		for rule: int in list:
			var r := Rect2(16, y, 226, 50)
			var col: Color = SlapRules.COLORS[rule]
			_panel(r, Color(col, 0.45))
			var cards: Array = RULE_EXAMPLES[rule]
			var x := r.position.x + 8.0
			for c: int in cards:
				_mini(Vector2(x, r.position.y + 7), c)
				x += 17.0
			x += 14.0
			draw_string(_font, Vector2(x, r.position.y + 23), SlapRules.NAMES[rule], HORIZONTAL_ALIGNMENT_LEFT, 236 - x, 18, col)
			draw_string(_bold, Vector2(x, r.position.y + 41), SlapRules.HELP[rule], HORIZONTAL_ALIGNMENT_LEFT, 232 - x, 11, UiTheme.MUTED)
			y += 56.0
		if SlapRules.has_challenge(int(g.rules)):
			var r := Rect2(16, y, 226, 48)
			_panel(r, Color(UiTheme.ACCENT_2, 0.55))
			draw_string(_font, Vector2(r.position.x + 12, r.position.y + 21), "FACE CHALLENGE", HORIZONTAL_ALIGNMENT_LEFT, 202, 16, UiTheme.ACCENT_2)
			draw_string(_bold, Vector2(r.position.x + 12, r.position.y + 39), "A:4  K:3  Q:2  J:1 · slaps interrupt", HORIZONTAL_ALIGNMENT_LEFT, 202, 11, UiTheme.MUTED)
			y += 54.0
		var hot := SlapServer.sudden(int(g.phase))
		var foot := "Wrong slap: 2 cards under the pile" if hot else "Wrong slap: 1 card under the pile"
		draw_string(_bold, Vector2(18, y + 12), foot, HORIZONTAL_ALIGNMENT_LEFT, 226, 12, UiTheme.ACCENT if hot else UiTheme.MUTED)
		return y + 26.0

	## A tiny card for a rule chip: white, its rank big in its suit colour.
	func _mini(at: Vector2, c: int) -> void:
		var r := Rect2(at, Vector2(26, 36))
		draw_style_box(UiTheme.box(Color("#fbf5e6"), Color(0, 0, 0, 0.5), 4, 1, 0), r)
		var col: Color = SlapRules.SUIT_COLORS[SlapRules.suit(c)].darkened(0.15)
		var txt: String = SlapRules.RANK_TEXT[SlapRules.rank(c)]
		draw_string(_font, at + Vector2(0, 26), txt, HORIZONTAL_ALIGNMENT_CENTER, 26, 19 if txt.length() == 1 else 14, col)

	func _feed() -> void:
		var y := 30.0
		for f: Dictionary in hud._feed:
			var a := clampf(7.0 - float(f.t), 0.0, 1.0)
			# Each line on a solid dark plate: the feed can reach over the table's rail.
			var w := _bold.get_string_size(str(f.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 20.0
			draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.92 * a), Color(0, 0, 0, 0), 6, 0, 0),
				Rect2(Vector2(size.x - 20 - w + 10, y - 16), Vector2(w, 22)))
			draw_string(_bold, Vector2(size.x - 600, y), str(f.text), HORIZONTAL_ALIGNMENT_RIGHT, 580, 15, Color(f.color, a))
			y += 25.0

	func _lobby(g: Node) -> void:
		var ph: int = g.phase
		if ph != SlapServer.Phase.LOBBY:
			return
		var c := Vector2(SlapTable.CENTER.x, 368)
		var r := Rect2(c - Vector2(270, 104), Vector2(540, 208))
		_panel(r, UiTheme.ACCENT_2)
		draw_string(_font, r.position + Vector2(0, 46), "SLAPLINE", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 40, UiTheme.ACCENT_2)
		var n: int = (g.roster as Dictionary).size()
		draw_string(_bold, r.position + Vector2(0, 80), "%d at the table · up to 8" % n, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 18, UiTheme.TEXT)
		# Who is in: names in their colours, a local player's slap key after it.
		var names: Array = []
		for id: int in g.roster:
			var lv: Variant = g.local_by_id(id)
			names.append([str(g.name_of(id)) + ("  [%s]" % g.key_label(lv) if lv != null else ""), g.color_of(id)])
		var line := ""
		for nm: Array in names:
			line += ("  ·  " if line != "" else "") + str(nm[0])
		var fs := 15 if line.length() < 64 else 12
		var total := _bold.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var x := r.position.x + maxf(10.0, (r.size.x - total) * 0.5)
		for i in range(names.size()):
			var piece := ("  ·  " if i > 0 else "") + str(names[i][0])
			draw_string(_bold, Vector2(x, r.position.y + 108), piece, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, names[i][1])
			x += _bold.get_string_size(piece, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var how := "First to slap a pattern takes the pile. Wrong slap: lose a card."
		draw_string(_bold, r.position + Vector2(0, 140), how, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 15, UiTheme.MUTED)
		var hint := "Waiting for the host to deal…"
		if g.get("server") != null:
			var first: Variant = g.local_by_id(g.locals[0].id) if not (g.locals as Array).is_empty() else null
			hint = "%s: press %s to deal now" % [g.name_of(first.id), g.key_label(first)] if first != null else "Host: SLAP to deal now"
		if n < 2:
			hint = "Waiting for a second player…"
		draw_string(_bold, r.position + Vector2(0, 178), hint, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 16, UiTheme.ACCENT_2)

	func _callout() -> void:
		var b: Dictionary = hud._big
		if b.is_empty():
			return
		var t := float(b.t)
		var life := float(b.life)
		var pop := 1.0 + 0.7 * maxf(0.0, 1.0 - t / 0.12)
		var a := 1.0 if t < life - 0.3 else maxf(0.0, (life - t) / 0.3)
		var c := Vector2(SlapTable.CENTER.x, 330)
		var sz := int(82 * pop)
		var col: Color = b.color
		draw_string_outline(_font, c + Vector2(-600, sz * 0.36), str(b.text), HORIZONTAL_ALIGNMENT_CENTER, 1200, sz, 16, Color(0, 0, 0, 0.85 * a))
		draw_string(_font, c + Vector2(-600, sz * 0.36), str(b.text), HORIZONTAL_ALIGNMENT_CENTER, 1200, sz, Color(col, a))
		var sub_y := 60.0
		var cards: Array = b.get("cards", [])
		if not cards.is_empty():
			# The proof: the cards that made it (or the ones slapped), lifted
			# over the hands so everyone sees why.
			var cw := Vector2(70, 98)
			var gap := 10.0
			var rise := clampf(t / 0.16, 0.0, 1.0)
			var x0 := c.x - (cards.size() * cw.x + (cards.size() - 1) * gap) * 0.5
			var y0 := c.y + 52.0 + 12.0 * (1.0 - rise)
			var edge: Color = col if not bool(b.get("wrong", false)) else UiTheme.ACCENT
			for i in range(cards.size()):
				var r := Rect2(Vector2(x0 + i * (cw.x + gap), y0), cw)
				draw_style_box(UiTheme.box(Color(0, 0, 0, 0.45 * a), Color(edge, a), 8, 4, 0), r.grow(5))
				draw_texture_rect(_face(int(cards[i]) % 52), r, false, Color(1, 1, 1, a))
			sub_y = 52.0 + cw.y + 34.0
		var sub := str(b.sub)
		if sub != "":
			# A dark pill keeps the line readable over hands and table text.
			var sw := _bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 36.0
			draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.94 * a), Color(0, 0, 0, 0), 16, 0, 0),
				Rect2(c + Vector2(-sw * 0.5, sub_y - 26), Vector2(sw, 36)))
			draw_string_outline(_bold, c + Vector2(-600, sub_y), sub, HORIZONTAL_ALIGNMENT_CENTER, 1200, 22, 8, Color(0, 0, 0, 0.8 * a))
			draw_string(_bold, c + Vector2(-600, sub_y), sub, HORIZONTAL_ALIGNMENT_CENTER, 1200, 22, Color(b.sub_color, a))

	## Joined mid-game: say so, or the slap key seems broken.
	func _watching(g: Node) -> void:
		if not g.playing() or g.seat_of(int(g.locals[0].id)) >= 0:
			return
		var txt := "WATCHING  ·  you are dealt in at the next game"
		var r := Rect2(Vector2(SlapTable.CENTER.x - 250, size.y - 64), Vector2(500, 40))
		_panel(r, UiTheme.ACCENT_2)
		draw_string(_bold, r.position + Vector2(0, 27), txt, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 17, UiTheme.ACCENT_2)

	func _podium(g: Node) -> void:
		var k := clampf(hud._results_t / 0.35, 0.0, 1.0)
		# Nearly opaque: the table under it must not show through the stats.
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.04, 0.97 * k))
		var rows: Array = g.results
		var cx := size.x * 0.5
		var win_id := int(rows[0][0])
		var you_won: bool = g.is_you(win_id)
		var wcol: Color = g.color_of(win_id)
		if you_won:
			# Your win: gold, bigger, a burst of rays behind it.
			var pulse := 1.0 + 0.06 * sin(hud._results_t * 5.0)
			_rays(Vector2(cx, 74), UiTheme.ACCENT_2, k)
			var ws := int(72 * pulse * (1.0 + 0.5 * maxf(0.0, 1.0 - hud._results_t / 0.2)))
			draw_string_outline(_font, Vector2(0, 74 + ws * 0.36), "YOU WIN!", HORIZONTAL_ALIGNMENT_CENTER, size.x, ws, 14, Color(0, 0, 0, k))
			draw_string(_font, Vector2(0, 74 + ws * 0.36), "YOU WIN!", HORIZONTAL_ALIGNMENT_CENTER, size.x, ws, Color(UiTheme.ACCENT_2, k))
			var r0: Array = rows[0]
			var line := "1st of %d  ·  %d pile%s" % [rows.size(), int(r0[5]), "" if int(r0[5]) == 1 else "s"]
			if int(r0[7]) > 0:
				line += "  ·  best %.2f s" % (int(r0[7]) / 1000.0)
			_plate_line(Vector2(cx, 134), line, Color(1, 1, 1, k))
		else:
			draw_string_outline(_font, Vector2(0, 92), "%s WINS!" % str(g.who(win_id)).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 54, 12, Color(0, 0, 0, k))
			draw_string(_font, Vector2(0, 92), "%s WINS!" % str(g.who(win_id)).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 54, Color(wcol, k))
			var close: String = g.close_line
			if close != "":
				_plate_line(Vector2(cx, 134), close, Color(UiTheme.TEXT, k))
		# The podium: 2nd left, 1st middle, 3rd right.
		var spots := [[1, Vector2(cx - 220, 0), 150.0], [0, Vector2(cx, 0), 210.0], [2, Vector2(cx + 220, 0), 110.0]]
		var base := 470.0
		for sp: Array in spots:
			var i: int = sp[0]
			if i >= rows.size():
				continue
			var row: Array = rows[i]
			var col: Color = g.color_of(int(row[0]))
			var hgt: float = float(sp[2]) * (0.3 + 0.7 * clampf((hud._results_t - 0.2 * i) / 0.4, 0.0, 1.0))
			var r := Rect2(Vector2(sp[1].x - 95, base - hgt), Vector2(190, hgt))
			draw_style_box(UiTheme.box(col.darkened(0.62), col, 8, 2, 0), r)
			draw_string(_font, Vector2(r.position.x, base - 16), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 190, 52, Color(col, 0.8))
			var nm := "YOU" if g.is_you(int(row[0])) else str(row[1])
			draw_string(_font, Vector2(r.position.x - 30, r.position.y - 46), nm, HORIZONTAL_ALIGNMENT_CENTER, 250, 26,
				UiTheme.ACCENT_2 if nm == "YOU" else Color.WHITE)
			var piles := "1 pile" if int(row[5]) == 1 else "%d piles" % int(row[5])
			var stat := "%s · best %.2f s" % [piles, int(row[7]) / 1000.0] if int(row[7]) > 0 else piles
			draw_string(_bold, Vector2(r.position.x - 30, r.position.y - 20), stat, HORIZONTAL_ALIGNMENT_CENTER, 250, 14, UiTheme.MUTED)
			if i == 0:
				_crown(Vector2(sp[1].x, r.position.y - 92), col)
		# Everyone, in order.
		var y := base + 34.0
		var xs := [0, 66, 236, 302, 370, 440, 506]
		var head := ["PLACE", "PLAYER", "PILES", "BEST s", "AVG s", "WRONG", "WINS"]
		for j in range(head.size()):
			draw_string(_bold, Vector2(cx - 275 + xs[j], y), head[j], HORIZONTAL_ALIGNMENT_LEFT, 170, 13, UiTheme.MUTED)
		y += 22.0
		for row: Array in rows:
			var col: Color = g.color_of(int(row[0]))
			var cells := [_ord(int(row[3])), "YOU" if g.is_you(int(row[0])) else str(row[1]), str(row[5]), _secs(int(row[7])), _secs(int(row[8])), str(row[6]), str(row[9])]
			for j in range(cells.size()):
				draw_string(_bold, Vector2(cx - 275 + xs[j], y), cells[j], HORIZONTAL_ALIGNMENT_LEFT, 170, 15,
					col if j == 1 else (Color.WHITE if g.is_local(int(row[0])) else UiTheme.TEXT))
			y += 19.0
			if y > size.y - 40:
				break
		var again := "Rematch in %d  ·  SLAP to deal now" % int(ceil(float(g.left))) if g.get("server") != null else "Rematch in %d" % int(ceil(float(g.left)))
		draw_string(_bold, Vector2(0, size.y - 18), again, HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, UiTheme.ACCENT_2)

	## A line of text on a solid dark plate, centred on `c` (its baseline).
	func _plate_line(c: Vector2, text: String, col: Color, fs := 20) -> void:
		var w := _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 36.0
		draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.95 * col.a), Color(1, 1, 1, 0.12 * col.a), 14, 1, 0),
			Rect2(c + Vector2(-w * 0.5, -fs - 6), Vector2(w, fs + 18)))
		draw_string(_bold, c + Vector2(-w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_CENTER, w, fs, col)

	## Gold rays turning slowly behind YOU WIN.
	func _rays(c: Vector2, col: Color, k: float) -> void:
		var spin := hud._results_t * 0.4
		for i in range(14):
			var a := spin + i * TAU / 14.0
			var pts := PackedVector2Array([c, c + Vector2(cos(a - 0.09), sin(a - 0.09)) * 420.0, c + Vector2(cos(a + 0.09), sin(a + 0.09)) * 420.0])
			draw_colored_polygon(pts, Color(col, 0.10 * k))

	func _crown(c: Vector2, col: Color) -> void:
		var pts := PackedVector2Array([c + Vector2(-34, 20), c + Vector2(-34, -8), c + Vector2(-17, 6), c + Vector2(0, -20),
			c + Vector2(17, 6), c + Vector2(34, -8), c + Vector2(34, 20)])
		draw_colored_polygon(pts, UiTheme.ACCENT_2)
		draw_polyline(pts + PackedVector2Array([pts[0]]), col.darkened(0.4), 3.0, true)

	static func _secs(ms: int) -> String:
		return "—" if ms <= 0 else "%.2f" % (ms / 1000.0)

	static func _ord(n: int) -> String:
		if n <= 0:
			return "—"
		var suf := "th"
		if n % 100 < 11 or n % 100 > 13:
			suf = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
		return "%d%s" % [n, suf]
