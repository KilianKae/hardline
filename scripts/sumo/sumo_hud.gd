class_name SumoHud
extends CanvasLayer
## Edgeline's HUD, one screen for everyone: the round and the ring's clock
## (top), the board of round wins as pips (right), the knock-out feed
## (bottom left), the countdown, callouts and round banners (middle), your
## dash meter (bottom), sparks on hard knocks, the match podium and the
## pause menu (Esc).

const GO_TIME := 0.9
const GOLD := Color("#ffd23f")

var game: Node   # sumo.gd
var paused := false
var _gp: GamePause
var _overlay: Overlay
var _pause_box: VBoxContainer
var _resume: Button
var _feed: Array = []     # [text, colour, born, colour2]
var _bigs: Array = []     # [text, colour, born, life]
var _sparks: Array = []   # [world pos, born, size, colour]
var _podium: Array = []
var _podium_at := -10.0
var _go_at := -10.0
var _round_at := -10.0
var _round_winner := -2
var _round_over := false
var _sudden_called := false
## The top panel's and the board's rects this frame: plates keep clear of them.
var _keep_clear: Array[Rect2] = []

func _ready() -> void:
	layer = 5
	_overlay = Overlay.new()
	_overlay.hud = self
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_pause()

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func feed(text: String, col: Color, col2 := Color.TRANSPARENT) -> void:
	_feed.append([text, col, now(), col2])
	if _feed.size() > 6:
		_feed.pop_front()

## A callout in the left margin, beside the ring (at most 2: the newest
## replaces the oldest).
func big(text: String, col: Color, life := 1.6) -> void:
	_bigs.append([text, col, now(), life])
	if _bigs.size() > 2:
		_bigs.pop_front()

## A callout for one local player (couch: named by their number).
func big_for(lv: SumoLocal, text: String, col: Color, life := 1.6) -> void:
	if lv == null:
		return
	if game.call("is_couch"):
		text = "P%d  %s" % [lv.slot + 1, text]
		col = game.call("color_of", lv.id)
	big(text, col, life)

func spark(world: Vector3, speed: float, col: Color) -> void:
	_sparks.append([world, now(), clampf(speed / 12.0, 0.4, 1.6), col])
	if _sparks.size() > 12:
		_sparks.pop_front()

func go() -> void:
	_go_at = now()

func new_round() -> void:
	_round_winner = -2
	_round_over = false
	_sudden_called = false

func round_over(winner: int, over: bool) -> void:
	_round_at = now()
	_round_winner = winner
	_round_over = over

func show_podium(rows: Array) -> void:
	_podium = rows
	_podium_at = now()
	# In a party the host decides what's next: another match, or everyone
	# back to the party view.
	if Party.active() and Net.is_host() and _party_box == null:
		_build_party_choice()
	if _party_box != null:
		_party_box.visible = Party.active() and Net.is_host()
		if _party_box.visible:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			_party_rematch.grab_focus.call_deferred()

func hide_podium() -> void:
	_podium = []
	if _party_box != null and _party_box.visible:
		_party_box.visible = false
		if not paused:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

var _party_box: HBoxContainer
var _party_rematch: Button

func _build_party_choice() -> void:
	_party_box = HBoxContainer.new()
	_party_box.add_theme_constant_override("separation", 16)
	add_child(_party_box)
	_party_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_party_box.position -= Vector2(330, 120)
	_party_rematch = UiTheme.button("REMATCH", func() -> void:
		var srv: Variant = game.get("server")
		if srv != null:
			srv.call("skip"), 320)
	_party_box.add_child(_party_rematch)
	var back := UiTheme.button("BACK TO THE PARTY", func() -> void: game.call("leave_match"), 320)
	_party_box.add_child(back)
	_party_rematch.theme = UiTheme.get_theme()
	back.theme = UiTheme.get_theme()

func toggle_pause() -> void:
	paused = not paused
	_pause_box.visible = paused
	game.set("paused", paused)
	if paused:
		_resume.grab_focus.call_deferred()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_HIDDEN
	if _gp != null:
		_gp.sync(paused)

func _build_pause() -> void:
	_pause_box = VBoxContainer.new()
	_pause_box.add_theme_constant_override("separation", 12)
	_pause_box.visible = false
	add_child(_pause_box)
	_pause_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause_box.custom_minimum_size = Vector2(320, 0)
	_pause_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	# A panel behind it: the volume labels need it over a bright scene.
	_pause_box.draw.connect(func() -> void:
		_pause_box.draw_style_box(UiTheme.box(Color(0.05, 0.06, 0.09, 0.95), UiTheme.PANEL_EDGE, 14, 1),
			Rect2(Vector2.ZERO, _pause_box.size).grow(26.0)))
	var title := UiTheme.display("PAUSED", 40, UiTheme.TEXT, 8)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_box.add_child(title)
	var note := UiTheme.label("The ring keeps crumbling without you.", 15, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_box.add_child(note)
	_resume = UiTheme.button("RESUME", toggle_pause, 320)
	_pause_box.add_child(_resume)
	var leave := UiTheme.button(Party.leave_label("LEAVE MATCH"), func() -> void: game.call("leave_match"), 320)
	_pause_box.add_child(leave)
	_resume.theme = UiTheme.get_theme()
	leave.theme = UiTheme.get_theme()
	_gp = GamePause.attach(self, _pause_box, toggle_pause, {
		"note": note,
		"online_note": "The ring keeps crumbling without you.",
		"countdown": true,
		"party_parent": _pause_box,
		"party_width": 320,
	})

class Overlay extends Control:
	var hud: SumoHud

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var g: Node = hud.game
		if g == null or g.arena == null:
			return
		var sz := size
		var t := hud.now()
		var phase: int = g.phase
		_draw_sparks(g, t)
		if not hud._podium.is_empty() and phase == SumoServer.Phase.MATCH_END:
			_draw_podium(g, sz, t)
			return
		hud._keep_clear.clear()
		# Confetti for your round win falls behind the panels, not over their text.
		if phase == SumoServer.Phase.ROUND_END and hud._round_winner >= 0 and g.call("shown_name", hud._round_winner) == "YOU":
			_confetti(sz, t - hud._round_at)
		_draw_top(g, sz, phase)
		_draw_board(g, sz)
		_draw_feed(sz, t)
		_draw_middle(g, sz, t, phase)
		_draw_bottom(g, sz, phase)

	func _text(text: String, at: Vector2, px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 0) -> void:
		var font := UiTheme.display_font() if heavy else UiTheme.bold_font()
		if outline > 0:
			draw_string_outline(font, at, text, align, width, px, outline, Color(0.02, 0.025, 0.04, col.a))
		draw_string(font, at, text, align, width, px, col)

	func _big_text(text: String, at: Vector2, px: float, col: Color, alpha: float) -> void:
		var font := UiTheme.display_font()
		var s := int(px)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x
		var p := at + Vector2(-w * 0.5, s * 0.35)
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, s, maxi(6, s / 6), Color(0.02, 0.025, 0.04, alpha))
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, s, Color(col, alpha))

	## Lines of text on one solid dark plate, centred on `at` (the plate's
	## middle): readable on the palest and the darkest ring alike. Each line
	## is [text, px, colour, heavy]. `pop` scales the plate up as it lands.
	func _plate(lines: Array, at: Vector2, alpha: float, edge := Color(1, 1, 1, 0.14), pop := 1.0) -> void:
		if alpha <= 0.0:
			return
		var w := 0.0
		var h := 0.0
		for ln: Array in lines:
			var px := int(float(ln[1]) * pop)
			var font := UiTheme.display_font() if bool(ln[3]) else UiTheme.bold_font()
			w = maxf(w, font.get_string_size(str(ln[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
			h += px * 1.18
		var pad := Vector2(30, 16) * pop
		var rect := Rect2(at - Vector2(w, h) * 0.5 - pad, Vector2(w, h) + pad * 2.0)
		# Never over the top panel or the board: step down below them.
		for k in range(3):
			for r: Rect2 in hud._keep_clear:
				if rect.grow(4.0).intersects(r):
					rect.position.y = r.end.y + 10.0
		draw_style_box(UiTheme.box(Color(0.035, 0.04, 0.06, 0.96 * alpha), Color(edge, edge.a * alpha), 12, 2), rect)
		var y := rect.position.y + pad.y
		for ln: Array in lines:
			var px := int(float(ln[1]) * pop)
			var font := UiTheme.display_font() if bool(ln[3]) else UiTheme.bold_font()
			y += px * 0.92
			draw_string(font, Vector2(rect.position.x, y), str(ln[0]), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, px, Color(ln[2], alpha))
			y += px * 0.26

	## Top centre: round, first to N, the ring's clock, who is still on.
	func _draw_top(g: Node, sz: Vector2, phase: int) -> void:
		var w := 420.0
		var rect := Rect2(sz.x * 0.5 - w * 0.5, 14, w, 78)
		hud._keep_clear.append(rect)
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1), rect)
		var round_i := int(g.setup.get("round", 1))
		var need := int(g.setup.get("need", SumoConfig.wins))
		var head := "WARM-UP" if phase == SumoServer.Phase.WARMUP else "ROUND %d" % round_i
		_text(head, rect.position + Vector2(18, 34), 26, UiTheme.TEXT, true)
		_text("FIRST TO %d" % need, rect.position + Vector2(18, 60), 14, UiTheme.MUTED)
		_text(g.arena.name.to_upper(), rect.position + Vector2(0, 34), 18, Color(SumoView.theme_of(g.arena).accent), false, HORIZONTAL_ALIGNMENT_RIGHT, w - 18)
		if phase == SumoServer.Phase.FIGHT or phase == SumoServer.Phase.ROUND_END:
			var alive := int(g.call("alive_count"))
			var total: int = g.fighters.size()
			var duel: float = g.call("duel_time")
			var share: float = g.call("sudden_share")
			if phase == SumoServer.Phase.FIGHT and share > 0.0:
				_text("SUDDEN DEATH · KNOCKS ×%.1f" % (1.0 + share), rect.position + Vector2(0, 60), 14, UiTheme.ACCENT, true, HORIZONTAL_ALIGNMENT_RIGHT, w - 18)
				if not hud._sudden_called:
					hud._sudden_called = true
					hud.big("SUDDEN DEATH!", UiTheme.ACCENT, 2.2)
					Audio.flat("sumo_go", -5.0, 0.0, 1.3)
			elif phase == SumoServer.Phase.FIGHT and duel >= 0.0 and total > 1:
				_text("DUEL · SUDDEN DEATH IN %d" % ceili(SumoPhysics.SUDDEN_GRACE - duel), rect.position + Vector2(0, 60), 14, GOLD, false, HORIZONTAL_ALIGNMENT_RIGHT, w - 18)
			else:
				_text("%d / %d ON THE RING" % [alive, total], rect.position + Vector2(0, 60), 14, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_RIGHT, w - 18)
			# The ring's clock: how much stone is left.
			var clock: float = g.call("arena_clock")
			var k := clampf(g.arena.standing_share(clock), 0.0, 1.0)
			var bar := Rect2(rect.position.x + 14, rect.end.y - 10, w - 28, 5)
			draw_rect(bar, Color(1, 1, 1, 0.12))
			var col := UiTheme.ACCENT if k < 0.35 else (GOLD if k < 0.7 else Color("#5ee06a"))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * k, bar.size.y)), col)
		elif phase == SumoServer.Phase.WARMUP:
			_text("starts in %d" % int(ceil(float(g.phase_left))), rect.position + Vector2(0, 60), 14, UiTheme.ACCENT_2, false, HORIZONTAL_ALIGNMENT_RIGHT, w - 18)

	## Right: every player, round wins as pips, KOs, out ones dimmed.
	func _draw_board(g: Node, sz: Vector2) -> void:
		var rows: Array = g.call("board")
		if rows.is_empty():
			return
		var need := int(g.setup.get("need", SumoConfig.wins))
		var w := 268.0
		var x := sz.x - w - 16.0
		var y := 14.0
		var h := 28.0 * rows.size() + 30.0
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1), Rect2(x, y, w, h))
		hud._keep_clear.append(Rect2(x, y, w, h))
		# What the columns are: round wins (one pip each, out of what the
		# match needs) and knockouts.
		_text("ROUNDS", Vector2(x + 146, y + 15), 10, UiTheme.MUTED, false)
		_text("KO", Vector2(x, y + 15), 10, Color(UiTheme.ACCENT, 0.8), false, HORIZONTAL_ALIGNMENT_RIGHT, w - 10)
		y += 42.0
		for row: Array in rows:
			# [id, name, colour, wins, kos, out, local, bot]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var gone: bool = bool(row[5]) and int(g.phase) != SumoServer.Phase.WARMUP
			var a := 0.45 if gone else 1.0
			if bool(row[6]):
				draw_rect(Rect2(x + 4, y - 19, w - 8, 26), Color(col, 0.16))
			draw_circle(Vector2(x + 18, y - 6), 7.0, Color(col, a))
			_text(str(row[1]), Vector2(x + 32, y), 15, Color(UiTheme.TEXT, a), false, HORIZONTAL_ALIGNMENT_LEFT, 112)
			if gone:
				draw_line(Vector2(x + 30, y - 6), Vector2(x + 32 + minf(112, UiTheme.bold_font().get_string_size(str(row[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x), y - 6), Color(1, 1, 1, 0.5), 1.5)
			for p in range(need):
				var c := Vector2(x + 152 + p * 13.0, y - 6)
				if p < int(row[3]):
					draw_circle(c, 5.0, GOLD)
				else:
					draw_arc(c, 4.5, 0, TAU, 12, Color(1, 1, 1, 0.5), 1.5)
			if int(row[4]) > 0:
				_text("%d" % int(row[4]), Vector2(x, y), 13, Color(UiTheme.ACCENT, a), false, HORIZONTAL_ALIGNMENT_RIGHT, w - 10)
			y += 28.0

	func _draw_feed(sz: Vector2, t: float) -> void:
		var y := sz.y - 26.0
		for i in range(hud._feed.size() - 1, -1, -1):
			var f: Array = hud._feed[i]
			var age := t - float(f[2])
			if age > 6.0:
				continue
			var a := clampf((6.0 - age) * 1.5, 0.0, 1.0)
			var text := str(f[0])
			var col2: Color = f[3]
			if col2.a > 0.0 and text.contains("▸"):
				# "Knocker ▸ Victim": each in their own colour.
				var parts := text.split("▸")
				var font := UiTheme.bold_font()
				var x := 22.0
				_text(parts[0], Vector2(x, y), 17, Color(f[1], a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 6)
				x += font.get_string_size(parts[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
				_text("▸", Vector2(x, y), 17, Color(1, 1, 1, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 6)
				x += font.get_string_size("▸", HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
				_text(parts[1], Vector2(x, y), 17, Color(col2, a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 6)
			else:
				_text(text, Vector2(22, y), 17, Color(f[1], a), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 6)
			y -= 26.0

	func _draw_middle(g: Node, sz: Vector2, t: float, phase: int) -> void:
		var centre := Vector2(sz.x * 0.5, sz.y * 0.36)
		if phase == SumoServer.Phase.COUNTDOWN:
			var n := int(ceil(float(g.phase_left)))
			if n >= 1 and n <= 3:
				var k := fmod(float(g.phase_left), 1.0)
				_big_text(str(n), centre, 130.0 * (1.0 + k * 0.25), UiTheme.TEXT, 1.0)
			var accent := Color(SumoView.theme_of(g.arena).accent)
			_plate([[g.arena.name.to_upper(), 30, accent.lightened(0.15), true], [g.arena.blurb, 19, UiTheme.TEXT, false]],
				Vector2(sz.x * 0.5, sz.y - 70), 1.0, Color(accent, 0.5))
		elif t - hud._go_at < GO_TIME and phase == SumoServer.Phase.FIGHT:
			var k := (t - hud._go_at) / GO_TIME
			_big_text("SHOVE!", centre, 116.0 * (1.0 + k * 0.4), GOLD, 1.0 - k)
		if phase == SumoServer.Phase.ROUND_END or (phase == SumoServer.Phase.MATCH_END and hud._podium.is_empty()):
			var age := t - hud._round_at
			var a := clampf(age * 4.0, 0.0, 1.0)
			var w: int = hud._round_winner
			var pop := 1.0 + maxf(0.0, 0.25 - age) * 1.6
			# Clear of the winner: the half of the screen they aren't on.
			var at := centre + Vector2(0, 20)
			if w >= 0:
				var wy := _screen_y(g, w)
				if wy >= 0.0:
					at = Vector2(sz.x * 0.5, sz.y * (0.25 if wy > sz.y * 0.5 else 0.72))
			if w >= 0:
				var col: Color = g.call("color_of", w)
				var wins := int(g.roster.get(w, {}).get("wins", 0))
				var need := int(g.setup.get("need", 5))
				var lines: Array = []
				if g.call("shown_name", w) == "YOU":
					# The win moment: loud, gold, and confetti.
					lines.append(["YOU WIN THE MATCH!" if hud._round_over else "YOU WIN THE ROUND!", 56, GOLD, true])
					lines.append(["%d / %d rounds" % [wins, need], 26, UiTheme.TEXT, false])
				else:
					lines.append(["%s TAKES THE ROUND" % str(g.call("name_of", w)).to_upper(), 46, col.lightened(0.25), true])
					lines.append(["%d / %d rounds" % [wins, need], 26, GOLD, false])
					var close: String = g.call("how_close")
					if close != "":
						lines.append([close, 22, UiTheme.TEXT, false])
				_plate(lines, at, a, Color(GOLD if g.call("shown_name", w) == "YOU" else col, 0.8), pop)
			elif w == -1:
				_plate([["DRAW", 64, UiTheme.TEXT, true], ["nobody scores", 22, UiTheme.MUTED, false]], centre + Vector2(0, 20), a, Color(1, 1, 1, 0.3), pop)
		# Callouts sit in the left margin, beside the ring, never over it.
		var y := sz.y * 0.42
		var font := UiTheme.display_font()
		for b: Array in hud._bigs:
			var age := t - float(b[2])
			var life := float(b[3])
			if age > life:
				continue
			# Solid while it lasts; a quick pop in and snap out, no slow fade.
			var a := 1.0 if age < life - 0.12 else clampf((life - age) / 0.12, 0.0, 1.0)
			var bc: Color = b[1]
			var bw := font.get_string_size(str(b[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x + 64.0
			var cx := maxf(bw * 0.5 + 14.0, sz.x * 0.13)
			_plate([[str(b[0]), 30, bc.lightened(0.2), true]], Vector2(cx, y), a, Color(bc, 0.8), 1.0 + maxf(0.0, 0.12 - age) * 2.0)
			y += 64.0

	## Bottom: the warm-up hint, or your dash meter.
	func _draw_bottom(g: Node, sz: Vector2, phase: int) -> void:
		var bold := UiTheme.bold_font()
		var lv: SumoLocal = g.locals[0]
		var hint := ""
		if phase == SumoServer.Phase.WARMUP:
			hint = "WARM-UP · round 1 in %d" % int(ceil(float(g.phase_left)))
			if Net.is_host():
				hint += " · ENTER starts now"
			hint += " · " + SumoLocal.device_help(lv.device)
		elif not g.fighters.has(lv.id) and not g.call("is_couch"):
			hint = "Watching · you roll in next round"
		elif lv.out and not g.call("is_couch"):
			hint = "OUT · %s this round · watching" % RaceHud.ordinal(lv.place)
		if hint != "":
			var w3 := bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			var rect := Rect2(sz.x * 0.5 - w3 * 0.5 - 14, sz.y - 60, w3 + 28, 34)
			draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 8, 1), rect)
			draw_string(bold, Vector2(rect.position.x + 14, rect.position.y + 23), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, UiTheme.TEXT)
			return
		if g.call("is_couch") or phase == SumoServer.Phase.COUNTDOWN:
			return  # (the countdown's ring plate sits here)
		var st: SumoPhysics.SumoState = g.call("state_of", lv.id)
		if st == null or not st.alive():
			return
		var k := 1.0 - clampf(st.dash_cd / SumoPhysics.DASH_COOLDOWN, 0.0, 1.0)
		var w := 220.0
		# Bottom right, beside the ring: the ring's near edge (and your
		# marble on it) can reach the bottom middle once the camera creeps in.
		var rect := Rect2(sz.x - w - 18, sz.y - 50, w, 26)
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 8, 1), rect)
		var inner := Rect2(rect.position + Vector2(70, 8), Vector2(w - 84, 10))
		draw_rect(inner, Color(1, 1, 1, 0.12))
		var col: Color = g.call("color_of", lv.id)
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * k, inner.size.y)), col.lightened(0.3) if k >= 1.0 else Color(col, 0.6))
		_text("DASH" if k >= 1.0 else "DASH…", rect.position + Vector2(12, 19), 15, GOLD if k >= 1.0 else UiTheme.MUTED)

	func _draw_sparks(g: Node, t: float) -> void:
		var cam: Camera3D = g.camera
		for s: Array in hud._sparks:
			var age := t - float(s[1])
			if age > 0.35 or cam.is_position_behind(s[0]):
				continue
			var p := cam.unproject_position(s[0])
			var k := age / 0.35
			var r := (18.0 + 46.0 * k) * float(s[2])
			var col: Color = s[3]
			for i in range(8):
				var d := Vector2.from_angle(i * TAU / 8.0 + float(s[1]) * 7.0)
				draw_line(p + d * r * 0.45, p + d * r, Color(col.lightened(0.4), 1.0 - k), 3.0 * (1.0 - k) + 1.0)
			draw_circle(p, r * 0.3 * (1.0 - k), Color(1, 1, 1, 0.8 * (1.0 - k)))

	## Where marble `id` is on screen, top to bottom (-1: not drawn).
	func _screen_y(g: Node, id: int) -> float:
		var balls: Dictionary = g.get("balls")
		if not balls.has(id):
			return -1.0
		var p: Vector3 = (balls[id] as Node3D).global_position
		var cam: Camera3D = g.camera
		if cam.is_position_behind(p) or p.y < -2.0:
			return -1.0
		return cam.unproject_position(p).y

	## Gold and every marble colour raining down for a few seconds (you won).
	func _confetti(sz: Vector2, age: float) -> void:
		if age > 3.2:
			return
		var fade := clampf((3.2 - age) * 1.5, 0.0, 1.0)
		for i in range(90):
			var seed_x := fposmod(sin(i * 12.9898) * 43758.5453, 1.0)
			var speed := 260.0 + 220.0 * fposmod(sin(i * 78.233) * 9631.17, 1.0)
			var y := -30.0 + (age - 0.05 * (i % 7)) * speed
			if y < -30.0 or y > sz.y + 20.0:
				continue
			var x := seed_x * sz.x + sin(age * 3.0 + i) * 26.0
			var col: Color = SumoHud.GOLD if i % 3 == 0 else Player.COLORS[i % Player.COLORS.size()]
			var spin := age * 6.0 + i
			draw_set_transform(Vector2(x, y), spin, Vector2.ONE)
			draw_rect(Rect2(-6, -3, 12, 6), Color(col, fade))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	## The match podium: the champion on top, then the table.
	func _draw_podium(g: Node, sz: Vector2, t: float) -> void:
		var rows: Array = hud._podium
		var age := t - hud._podium_at
		var a := clampf(age / 0.35, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.025, 0.04, 0.8 * a))
		var champ: Array = rows[0]
		var ccol: Color = Player.COLORS[clampi(int(champ[2]), 0, 7)]
		var you_won: bool = g.call("shown_name", int(champ[0])) == "YOU"
		if you_won:
			_text("YOU WIN THE MATCH!", Vector2(0, 100), 60, Color(SumoHud.GOLD, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			_confetti(sz, age)
		else:
			_text("%s WINS THE MATCH" % str(champ[1]).to_upper(), Vector2(0, 100), 52, Color(ccol.lightened(0.2), a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
		var rematch := "Rematch in %d" % ceili(float(g.phase_left))
		if Party.active():
			rematch += "  ·  " + ("REMATCH, or everyone BACK TO THE PARTY" if Net.is_host() else "or the party host takes everyone back")
		elif Net.is_host():
			rematch += "  ·  ENTER now"
		var line2: String = "" if you_won else g.call("match_close", rows)
		if line2 != "":
			_text(line2, Vector2(0, 140), 22, Color(UiTheme.TEXT, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 4)
		_text(rematch, Vector2(0, 170 if line2 != "" else 136), 17, Color(UiTheme.MUTED, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		var order := [1, 0, 2]
		var heights := [110.0, 160.0, 80.0]
		var bw := 170.0
		var base_y := sz.y * 0.6
		for i in range(3):
			var idx: int = order[i]
			if idx >= rows.size():
				continue
			var rise := clampf((age - 0.3 - i * 0.15) / 0.4, 0.0, 1.0)
			var row: Array = rows[idx]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var hgt: float = heights[i] * ease(rise, 0.4)
			var x := sz.x * 0.5 + (i - 1) * (bw + 14.0) - bw * 0.5
			var r := Rect2(x, base_y - hgt, bw, hgt)
			draw_style_box(UiTheme.box(col.darkened(0.45), col, 6, 2, 0), r)
			_text(str(idx + 1), Vector2(x, base_y - 14), 40, Color(1, 1, 1, 0.5 * rise), true, HORIZONTAL_ALIGNMENT_CENTER, bw)
			if rise > 0.0:
				# Their marble, bouncing on top.
				var bounce := absf(sin(t * 4.0 + i)) * (10.0 if idx == 0 else 4.0)
				var c := Vector2(x + bw * 0.5, base_y - hgt - 30.0 - bounce)
				draw_circle(c + Vector2(4, 30 + bounce - 4), 22.0, Color(0, 0, 0, 0.3 * rise))
				draw_circle(c, 26.0, Color(col, rise))
				draw_arc(c, 16.0, 0.4 + t, 2.4 + t, 16, Color(1, 1, 1, 0.7 * rise), 4.0)
				draw_circle(c + Vector2(-9, -10), 6.0, Color(1, 1, 1, 0.7 * rise))
				if idx == 0:
					draw_circle(c, 40.0 + 3.0 * sin(t * 4.0), Color(SumoHud.GOLD, 0.15 * rise))
				_text(str(g.call("shown_name", int(row[0]), str(row[1]))), Vector2(x - 20, c.y - 40), 19, Color(1, 1, 1, rise), false, HORIZONTAL_ALIGNMENT_CENTER, bw + 40, 4)
		var tx := sz.x * 0.5 - 300
		var ty := base_y + 34.0
		_text("ROUNDS", Vector2(tx + 300, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
		_text("KNOCKOUTS", Vector2(tx + 390, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 110)
		_text("FALLS", Vector2(tx + 500, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
		ty += 8.0
		for i in range(mini(rows.size(), 8)):
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var y := ty + 28.0 * (i + 1)
			if g.call("is_local_id", int(row[0])):
				draw_rect(Rect2(tx - 10, y - 20, 620, 27), Color(col, 0.18))
			draw_circle(Vector2(tx + 10, y - 7), 7.0, col)
			_text("%d.  %s%s" % [i + 1, str(g.call("shown_name", int(row[0]), str(row[1]))), "  (bot)" if bool(row[3]) else ""], Vector2(tx + 28, y), 17, Color.WHITE)
			_text(str(row[4]), Vector2(tx + 300, y), 17, SumoHud.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, 90)
			_text(str(row[5]), Vector2(tx + 390, y), 17, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 110)
			_text(str(row[6]), Vector2(tx + 500, y), 17, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
