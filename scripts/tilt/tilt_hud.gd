class_name TiltHud
extends CanvasLayer
## Tiltline's screen overlay: round clock and phase, and under them your
## machine's star, balls and draining bonus (top left; the close view does
## not show the machine's own display), standings
## (top right), callouts for stars, lost balls and finished constellations
## (centre), the countdown, a feed of what others did (bottom left), the
## controls (bottom), the results card and the pause menu. The machine's
## own amber display carries score, bonus, star and balls in the world.

const GOLD := Color("#ffc93a")
const PANEL := Color(0.03, 0.035, 0.06, 0.88)

var scene: Node
var _phase: Label
var _clock: Label
var _mine: VBoxContainer
var _star: Label
var _balls: Label
var _bonus: Label
var _bonus_fill: ColorRect
var _bonus_back: ColorRect
var _list: VBoxContainer
var _callout: PanelContainer
## The dark side areas beside the playfield (the standing view fills the
## screen's height, centred): callouts and toasts sit in the left one under
## the clock panel, banners and the feed in the right one under the
## standings, so nothing covers the star you are aiming for.
var _left_col: VBoxContainer
var _right_col: VBoxContainer
var _tl: PanelContainer
var _tr: PanelContainer
var _rivals: TiltRivals
var _results_title: Label
var _call_title: Label
var _call_sub: Label
var _call_t := 0.0
var _big: Label
var _big_t := 0.0
var _toast: Label
var _toast_t := 0.0
var _banner: Label
var _banner_t := 0.0
var _feed: VBoxContainer
var _hints: Label
var _play_t := 0.0
var _results: PanelContainer
var _results_rows: VBoxContainer
var _results_leave: Button
var _results_next: Label
var _results_why: Label
var _results_jolts: Label
var _pause: PanelContainer
var _gp: GamePause
var _board_big := false
var _root: Control

## A dark plate under text that sits over the playfield (readable on every
## board style, the brightest TERRACES and ARCHIPELAGO included).
static func plate(pad := 8) -> StyleBoxFlat:
	var s := UiTheme.box(Color(0.02, 0.022, 0.035, 0.9), Color(1, 1, 1, 0.12), 8, 1, pad)
	return s

## "1st", "2nd", "3rd", "4th" ...
static func ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1: suf = "st"
			2: suf = "nd"
			3: suf = "rd"
	return "%d%s" % [n, suf]

static func thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out

func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiTheme.get_theme()
	add_child(_root)
	# Top left: phase and clock.
	var tl := PanelContainer.new()
	_tl = tl
	tl.add_theme_stylebox_override("panel", UiTheme.box(PANEL, UiTheme.HUD_EDGE, 10, 1, 10))
	tl.position = Vector2(24, 20)
	_root.add_child(tl)
	var tlv := VBoxContainer.new()
	tlv.add_theme_constant_override("separation", 0)
	tl.add_child(tlv)
	var title := UiTheme.display("TILTLINE", 22, GOLD)
	tlv.add_child(title)
	_phase = UiTheme.label("", 15, UiTheme.MUTED)
	tlv.add_child(_phase)
	_clock = UiTheme.display("", 34, UiTheme.TEXT)
	tlv.add_child(_clock)
	# Your machine: star and balls, then the bonus as a draining bar.
	_mine = VBoxContainer.new()
	_mine.add_theme_constant_override("separation", 3)
	tlv.add_child(_mine)
	var sr := HBoxContainer.new()
	sr.add_theme_constant_override("separation", 10)
	_mine.add_child(sr)
	_star = UiTheme.bold("", 17, GOLD)
	sr.add_child(_star)
	_balls = UiTheme.label("", 14, UiTheme.DASH)
	_balls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sr.add_child(_balls)
	var br := HBoxContainer.new()
	br.add_theme_constant_override("separation", 8)
	_mine.add_child(br)
	_bonus_back = ColorRect.new()
	_bonus_back.color = Color(1, 1, 1, 0.1)
	_bonus_back.custom_minimum_size = Vector2(118, 9)
	_bonus_back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	br.add_child(_bonus_back)
	_bonus_fill = ColorRect.new()
	_bonus_fill.color = GOLD
	_bonus_fill.size = Vector2(118, 9)
	_bonus_back.add_child(_bonus_fill)
	_bonus = UiTheme.bold("", 15, UiTheme.TEXT)
	_bonus.custom_minimum_size.x = 44
	br.add_child(_bonus)
	# Top right: standings.
	var tr := PanelContainer.new()
	_tr = tr
	tr.add_theme_stylebox_override("panel", UiTheme.box(PANEL, UiTheme.HUD_EDGE, 10, 1, 8))
	tr.anchor_left = 1.0
	tr.anchor_right = 1.0
	tr.offset_left = -330
	tr.offset_right = -24
	tr.offset_top = 20
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_root.add_child(tr)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	tr.add_child(_list)
	# The other machines, live, beside yours (under the callouts).
	_rivals = TiltRivals.new(scene)
	_root.add_child(_rivals)
	_root.move_child(_rivals, 0)
	# Left side area: callouts (on a dark plate) and toasts.
	_left_col = VBoxContainer.new()
	_left_col.add_theme_constant_override("separation", 8)
	_left_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_left_col)
	_callout = PanelContainer.new()
	_callout.add_theme_stylebox_override("panel", plate(14))
	_callout.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_callout.modulate.a = 0.0
	_left_col.add_child(_callout)
	var cv := VBoxContainer.new()
	_callout.add_child(cv)
	_call_title = UiTheme.display("", 48, GOLD, 8)
	cv.add_child(_call_title)
	_call_sub = UiTheme.bold("", 20, UiTheme.TEXT, 6)
	_call_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(_call_sub)
	_big = UiTheme.display("", 140, GOLD, 12)
	_big.set_anchors_preset(Control.PRESET_CENTER)
	_big.offset_left = -400
	_big.offset_right = 400
	_big.offset_top = -120
	_big.offset_bottom = 60
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_big.modulate.a = 0.0
	_root.add_child(_big)
	_toast = UiTheme.bold("", 18, UiTheme.TEXT, 5)
	_toast.add_theme_stylebox_override("normal", plate(6))
	_toast.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_toast.modulate.a = 0.0
	_left_col.add_child(_toast)
	# Right side area, under the standings: banners and the feed.
	_right_col = VBoxContainer.new()
	_right_col.add_theme_constant_override("separation", 6)
	_right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_right_col)
	_banner = UiTheme.bold("", 16, UiTheme.ACCENT_2, 5)
	_banner.add_theme_stylebox_override("normal", plate(6))
	_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.modulate.a = 0.0
	_right_col.add_child(_banner)
	_feed = VBoxContainer.new()
	_feed.add_theme_constant_override("separation", 4)
	_right_col.add_child(_feed)
	# Bottom: controls (subtle dark translucent pill nudged clear of the bezel).
	_hints = UiTheme.label("", 13, Color(1, 1, 1, 0.8), 3)
	var hint_pill := UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 12, 1, 4)
	hint_pill.content_margin_left = 14
	hint_pill.content_margin_right = 14
	_hints.add_theme_stylebox_override("normal", hint_pill)
	_hints.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hints.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hints.offset_top = -32
	_hints.offset_bottom = -6
	_hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_hints)
	_build_results()
	_build_pause()
	Pad.device_changed.connect(func(_p: bool) -> void: _sync_hints())
	_sync_hints()
	rebuild()

func _sync_hints() -> void:
	if Pad.using_pad:
		_hints.text = "Left stick: left motor  ·  Right stick: right motor  ·  Y camera  ·  View button: scores  ·  Start menu"
	else:
		_hints.text = "W / S left motor  ·  ↑ / ↓ right motor  ·  both together to lift  ·  C camera  ·  Tab scores  ·  Esc menu"

## The side areas: from the screen's edge to the playfield's (the standing
## view's board is about 0.5 of the screen's height wide, centred), under
## the corner panels.
static func side_width(vs: Vector2) -> float:
	return maxf(220.0, vs.x * 0.5 - vs.y * 0.29 - 48.0)

func _place_sides() -> void:
	var vs := _root.size
	var w := side_width(vs)
	_left_col.position = Vector2(24.0, _tl.position.y + _tl.size.y + 14.0)
	_left_col.size = Vector2(w, 0.0)
	_left_col.custom_minimum_size.x = w
	_call_title.add_theme_font_size_override("font_size", 48 if w >= 420.0 else 36)
	_call_sub.custom_minimum_size.x = minf(w - 28.0, 460.0)
	_right_col.custom_minimum_size.x = w
	_right_col.position = Vector2(vs.x - 24.0 - w, _tr.position.y + _tr.size.y + 12.0)
	_right_col.size = Vector2(w, 0.0)

func blocks_input() -> bool:
	return _pause.visible

# --- Live -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_fade(_callout, delta, _call_t)
	_call_t -= delta
	_big_t -= delta
	_toast_t -= delta
	_banner_t -= delta
	_place_sides()
	_big.modulate.a = clampf(_big_t * 2.0, 0.0, 1.0)
	_toast.modulate.a = clampf(_toast_t * 2.0, 0.0, 1.0)
	_banner.modulate.a = clampf(_banner_t, 0.0, 1.0)
	# The keys are learnt in practice and the first seconds of a round: after
	# 20 s of play the hints step aside (they sat over the machine's display).
	_play_t = _play_t + delta if scene.phase == TiltServer.Phase.PLAYING else 0.0
	var hide_hints: bool = _play_t > 20.0 and not _pause.visible
	_hints.modulate.a = move_toward(_hints.modulate.a, 0.0 if hide_hints else 1.0, delta * 2.0)
	_sync_mine()
	var p: int = scene.phase
	var left: float = scene.phase_left
	match p:
		TiltServer.Phase.WARMUP:
			_phase.text = "PRACTICE"
			_clock.text = "%d" % ceili(left)
			if Net.is_host():
				_phase.text = "PRACTICE  ·  Enter starts the round"
			if _banner_t <= 0.0:
				_banner.text = "PRACTICE: nothing counts. Round in %d s\nLift the ball into the glowing star." % ceili(left)
				_banner.modulate.a = 0.85
		TiltServer.Phase.COUNTDOWN:
			_phase.text = _round_line()
			_clock.text = "--:--"
			var n := ceili(left)
			if n >= 1 and n <= 3:
				_big.text = str(n)
				_big.modulate.a = 1.0
				_big_t = 0.4
		TiltServer.Phase.PLAYING:
			_phase.text = _round_line()
			if scene.in_frenzy():
				_phase.text = "FRENZY  ·  STARS ×2"
			_phase.add_theme_color_override("font_color", GOLD if scene.in_frenzy() else UiTheme.MUTED)
			var s := ceili(scene.round_left)
			_clock.text = "%d:%02d" % [s / 60, s % 60]
			_clock.add_theme_color_override("font_color", UiTheme.ACCENT if s <= 30 else UiTheme.TEXT)
			var sim: TiltSim = scene.local_sim()
			if sim != null and (sim.ball == TiltSim.Ball.OVER or sim.practice) and _banner_t <= 0.0:
				_banner.text = ("Out of balls: watching. Q / E switch machines" if sim.ball == TiltSim.Ball.OVER else "A round is on: practise until the next one starts. Q / E watch others")
				_banner.modulate.a = 0.85
		TiltServer.Phase.RESULTS:
			_phase.text = "NEXT ROUND IN"
			_phase.add_theme_color_override("font_color", UiTheme.MUTED)
			_clock.add_theme_color_override("font_color", UiTheme.TEXT)
			_clock.text = "%d s" % ceili(left)
			_results_next.text = ("Next round in %d s" % ceili(left)) + ("  ·  Enter: now" if Net.is_host() else "")

## "ROUND 2  ·  BOARD 3": the round, and the board your machine is on.
func _round_line() -> String:
	var sim: TiltSim = scene.local_sim()
	var r := "ROUND %d" % int(scene.setup.get("round", 1))
	return r if sim == null else r + "  ·  BOARD %d" % sim.board.number

## Star, balls and bonus of the machine at this screen.
func _sync_mine() -> void:
	var sim: TiltSim = scene.local_sim()
	_mine.visible = sim != null and sim.ball != TiltSim.Ball.OVER and scene.phase != TiltServer.Phase.RESULTS
	if not _mine.visible:
		return
	_star.text = "%s  ·  STAR %d / 10" % [sim.board.board_name(), sim.target]
	_balls.text = "practice" if sim.practice else "●".repeat(clampi(sim.balls, 0, TiltSim.MAX_BALLS))
	var full := TiltSim.bonus_start(sim.target)
	var f := clampf((sim.bonus - TiltSim.BONUS_FLOOR) / (full - TiltSim.BONUS_FLOOR), 0.0, 1.0)
	_bonus_fill.size = Vector2(_bonus_back.custom_minimum_size.x * f, _bonus_back.custom_minimum_size.y)
	var col := GOLD if f > 0.5 else (Color("#ff9a3a") if f > 0.2 else UiTheme.ACCENT)
	if f <= 0.0:
		col = UiTheme.MUTED
	_bonus_fill.color = col
	_bonus.text = str(int(sim.bonus))
	_bonus.add_theme_color_override("font_color", col if f < 0.2 else UiTheme.TEXT)

func _fade(c: Control, delta: float, t: float) -> void:
	var want := 1.0 if t > 0.0 else 0.0
	c.modulate.a = move_toward(c.modulate.a, want, delta * (6.0 if want > 0.0 else 2.5))

func callout(title: String, sub: String, col: Color, secs := 1.8) -> void:
	_call_title.text = title
	_call_title.add_theme_color_override("font_color", col)
	_call_sub.text = sub
	_call_t = secs
	_callout.scale = Vector2(1.08, 1.08)
	_callout.pivot_offset = Vector2(0.0, _callout.size.y * 0.5)
	var tw := create_tween()
	tw.tween_property(_callout, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func big(text: String, col: Color) -> void:
	_big.text = text
	_big.add_theme_color_override("font_color", col)
	_big_t = 1.2

func toast(text: String) -> void:
	_toast.text = text
	_toast_t = 1.6

func banner(text: String, col: Color) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", col)
	_banner_t = 5.0

func feed(text: String, col: Color) -> void:
	var l := UiTheme.bold(text, 15, col, 4)
	l.add_theme_stylebox_override("normal", plate(4))
	l.size_flags_horizontal = Control.SIZE_SHRINK_END
	_feed.add_child(l)
	while _feed.get_child_count() > 3:
		_feed.get_child(0).queue_free()
		_feed.remove_child(_feed.get_child(0))
	var tw := create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)

## Standings: rank, colour, name, score, constellation and star, balls.
func rebuild() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	var head := UiTheme.section("STANDINGS", 12)
	_list.add_child(head)
	var rank := 1
	for r: Dictionary in scene.standings():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var n := UiTheme.bold("%d" % rank, 15, UiTheme.MUTED)
		n.custom_minimum_size.x = 18
		row.add_child(n)
		var dot := ColorRect.new()
		dot.color = r.color
		dot.custom_minimum_size = Vector2(8, 18)
		row.add_child(dot)
		var name := UiTheme.bold(scene.name_of(int(r.id)) + (" (bot)" if r.bot else ""), 15, UiTheme.TEXT if int(r.id) != Net.local_id else GOLD)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.clip_text = true
		name.custom_minimum_size.x = 100
		row.add_child(name)
		var code := int(r.code)
		var info := UiTheme.label("%d★" % stars_sunk(code), 14, UiTheme.MUTED)
		info.tooltip_text = "stars sunk"
		info.custom_minimum_size.x = 30
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(info)
		var balls := UiTheme.label("●".repeat(clampi(int(r.balls), 0, 5)), 12, UiTheme.DASH)
		balls.custom_minimum_size.x = 44
		row.add_child(balls)
		var sc := UiTheme.bold(thousands(int(r.score)), 15, UiTheme.TEXT)
		sc.custom_minimum_size.x = 62
		sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(sc)
		_list.add_child(row)
		rank += 1
		if rank > (8 if _board_big else 5):
			break

func board_big() -> bool:
	return _board_big

## A rival's star jolted `id`: flash its live board (gold: it jolted you).
func rivals_jolt(id: int, from: int, dir: float) -> void:
	_rivals.flash(id, UiTheme.ACCENT)
	if id == Net.local_id:
		_rivals.flash(from, GOLD)
	_rivals.jolt(id, from, dir)

func rivals_knockout(id: int, col: Color) -> void:
	_rivals.knockout(id, col)

func show_board(on: bool) -> void:
	_board_big = on
	rebuild()

# --- Results -----------------------------------------------------------------------------

func _build_results() -> void:
	_results = PanelContainer.new()
	_results.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.06, 0.94), GOLD, 14, 2, 24))
	_results.set_anchors_preset(Control.PRESET_CENTER)
	_results.offset_left = -300
	_results.offset_right = 300
	_results.offset_top = -245
	_results.offset_bottom = 245
	_results.visible = false
	_root.add_child(_results)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_results.add_child(v)
	_results_title = UiTheme.display("ROUND OVER", 44, GOLD, 6)
	_results_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_results_title)
	_results_why = UiTheme.label("", 16, UiTheme.MUTED)
	_results_jolts = UiTheme.label("", 15, UiTheme.MUTED)
	_results_why.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_jolts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_results_why)
	v.add_child(_results_jolts)
	_results_rows = VBoxContainer.new()
	_results_rows.add_theme_constant_override("separation", 6)
	_results_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_results_rows)
	_results_next = UiTheme.label("", 15, UiTheme.MUTED)
	_results_next.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_results_next)
	# The next round starts by itself; this takes you (a party host: everyone)
	# out instead. Party members follow their host, so they get none.
	_results_leave = UiTheme.button("", func() -> void: scene.leave())
	_results_leave.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_results_leave)

## Stars sunk so far, from a machine's code (board * 16 + the star it is on).
static func stars_sunk(code: int) -> int:
	return maxi(0, (code / 16 - 1) * TiltBoard.TARGETS + code % 16 - 1)

func show_results(rows: Array) -> void:
	for c in _results_rows.get_children():
		c.queue_free()
	var why := "Time's up" if scene.round_left <= 1.0 else "Every ball is gone"
	# The win moment: YOU WIN, or how close it was.
	var mine := -1
	for i in range(rows.size()):
		if int(rows[i][0]) == Net.local_id:
			mine = i
	_results_title.text = "ROUND OVER"
	_results_title.add_theme_color_override("font_color", GOLD)
	_results_why.text = why
	var j: Vector2i = scene.my_jolts()
	_results_jolts.text = ("Your jolts: %d landed" % j.x) + ("  ·  %d KNOCKOUT%s" % [j.y, "" if j.y == 1 else "S"] if j.y > 0 else "")
	_results_jolts.visible = j.x > 0
	if mine == 0 and rows.size() > 1:
		var lead := int(rows[0][2]) - int(rows[1][2])
		_results_title.text = "YOU WIN!"
		_results_why.text = "%s  ·  %s ahead of %s" % [why, thousands(lead), str(rows[1][1])]
		Audio.flat("tilt_win", 0.0)
	elif mine > 0:
		var gap := int(rows[mine - 1][2]) - int(rows[mine][2])
		_results_title.text = "YOU: %s" % ordinal(mine + 1).to_upper()
		_results_title.add_theme_color_override("font_color", UiTheme.TEXT)
		_results_why.text = "%s  ·  %s behind %s%s" % [why, thousands(gap), str(rows[mine - 1][1]),
			"  ·  so close!" if gap < 600 else ""]
		Audio.flat("tilt_over", -4.0)
	var place := 1
	for row: Array in rows:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		var pl := UiTheme.display("%d" % place, 30 if place == 1 else 22, GOLD if place == 1 else UiTheme.TEXT)
		pl.custom_minimum_size.x = 36
		h.add_child(pl)
		var dot := ColorRect.new()
		dot.color = Player.COLORS[clampi(int(row[4]), 0, 7)]
		dot.custom_minimum_size = Vector2(10, 26)
		h.add_child(dot)
		var who: Dictionary = scene.roster.get(int(row[0]), {})
		var nm := UiTheme.bold(("YOU" if int(row[0]) == Net.local_id else str(row[1])) + (" (bot)" if bool(who.get("bot", false)) else ""), 22, GOLD if int(row[0]) == Net.local_id else UiTheme.TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(nm)
		var code := int(row[3])
		var sunk := stars_sunk(code)
		h.add_child(UiTheme.label("%d star%s · reached board %d" % [sunk, "" if sunk == 1 else "s", maxi(1, code / 16)], 14, UiTheme.MUTED))
		var sc := UiTheme.display(thousands(int(row[2])), 24, UiTheme.TEXT)
		sc.custom_minimum_size.x = 110
		sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(sc)
		_results_rows.add_child(h)
		place += 1
	_results_leave.text = Party.leave_label("Back to the Tiltline menu")
	_results_leave.visible = not Party.active() or Party.get_party().is_host()
	_results.visible = true
	if Pad.using_pad and _results_leave.visible:
		_results_leave.grab_focus()
	# The card says it all: the side areas' callouts, banners and feed would
	# sit half under it (round 5), so they step aside until the next round.
	_left_col.visible = false
	_right_col.visible = false

func hide_results() -> void:
	_results.visible = false
	_left_col.visible = true
	_right_col.visible = true
	_call_t = 0.0
	_toast_t = 0.0
	_banner_t = 0.0
	for c in _feed.get_children():
		c.queue_free()

# --- Pause -------------------------------------------------------------------------------

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.add_theme_stylebox_override("panel", UiTheme.box(Color(0.03, 0.035, 0.06, 0.95), UiTheme.PANEL_EDGE, 14, 1, 24))
	_pause.set_anchors_preset(Control.PRESET_CENTER)
	_pause.offset_left = -260
	_pause.offset_right = 260
	_pause.offset_top = -230
	_pause.offset_bottom = 230
	_pause.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause.visible = false
	_pause.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause.add_child(v)
	v.add_child(UiTheme.display("MENU", 34, GOLD))
	var note := UiTheme.label("The game keeps running while this is open.", 14, UiTheme.MUTED)
	v.add_child(note)
	var resume := UiTheme.button("Resume", toggle_pause)
	v.add_child(resume)
	v.add_child(UiTheme.button("Camera: next view (C)", func() -> void: scene.set_cam_mode(scene.cam_mode + 1)))
	if Net.is_steam():
		v.add_child(UiTheme.button("Invite Steam friends", func() -> void: Net.invite_friends()))
	var how := UiTheme.label(
		"Each joystick drives one end of the rod. Push both up to lift the ball, " +
		"tilt to roll it sideways. Drop it into the lit star; every other hole costs a ball. " +
		"Sink stars 1 to 10 in order to clear the board: +3,000, an extra ball and a new board. " +
		"The bonus drains while you think.", 14, UiTheme.TEXT)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	how.custom_minimum_size.x = 440
	v.add_child(how)
	var leave := UiTheme.button(Party.leave_label("Leave to the Tiltline menu"), func() -> void: scene.leave())
	v.add_child(leave)
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The game keeps running while this is open.",
		"countdown": true,
		"party_parent": v,
		"party_width": 440,
	})

func toggle_pause() -> void:
	_pause.visible = not _pause.visible
	scene.paused = _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible or not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if _pause.visible:
		(_pause.get_child(0).get_child(2) as Control).grab_focus()
	if _gp != null:
		_gp.sync(_pause.visible)
	Audio.flat("ui_click", -6.0)
