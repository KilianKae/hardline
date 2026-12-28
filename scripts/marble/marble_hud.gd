class_name MarbleHud
extends CanvasLayer
## Dropline's HUD. Each local player has a Pane (their place, the course
## clock, checkpoint pips, callouts, the countdown); split screen puts each
## pane in its player's viewport. Over everything: the live standings, the
## event feed, the results between courses, the final standings and the
## pause menu (Esc).

const GO_TIME := 0.9

var race: Node   # marble.gd
var panes: Array = []
var overlay: Overlay
var paused := false
var _gp: GamePause
var _pause_box: VBoxContainer
var _resume: Button
var _feed: Array = []   # [text, color, born]
var _results: Array = []
var _standings: Array = []
var _final := false
var _go_at := -10.0
## On the final standings: leave, or in a party the host's way back to the
## party view ("BACK TO THE PARTY") for everyone.
var _leave_btn: Button

func _ready() -> void:
	layer = 5
	overlay = Overlay.new()
	overlay.hud = self
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_pause()
	_leave_btn = UiTheme.button(Party.leave_label("LEAVE RACE"), func() -> void: race.call("leave_race"), 320)
	_leave_btn.theme = UiTheme.get_theme()
	_leave_btn.custom_minimum_size.y = 48
	_leave_btn.visible = false
	add_child(_leave_btn)

func _process(_d: float) -> void:
	if _leave_btn == null or race == null:
		return
	var show := _final and not _results.is_empty() and not paused and int(race.get("phase")) == MarbleServer.Phase.RESULTS
	if show != _leave_btn.visible:
		_leave_btn.visible = show
		# In a party that's what the host is here for; alone, a stray Enter
		# shouldn't end the evening.
		if show and Party.active():
			_leave_btn.grab_focus.call_deferred()
		elif not show and not paused:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	if show:
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var sz := overlay.size
		var h := minf(620.0, sz.y - 60.0)
		_leave_btn.size = _leave_btn.custom_minimum_size
		_leave_btn.position = Vector2((sz.x - _leave_btn.size.x) * 0.5, (sz.y - h) * 0.5 + h - 74.0)

## A pane for a local player, to parent into its viewport (split) or here.
func make_pane(lv: MarbleLocal) -> Pane:
	var p := Pane.new()
	p.hud = self
	p.lv = lv
	panes.append(p)
	return p

func attach_single(lv: MarbleLocal) -> void:
	var p := make_pane(lv)
	add_child(p)
	move_child(p, 0)
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, now()])
	if _feed.size() > 5:
		_feed.pop_front()

func big_for(lv: MarbleLocal, text: String, col: Color, life := 1.6, scale := 1.0) -> void:
	if lv != null:
		lv.big(text, col, now(), life, scale)

func go() -> void:
	_go_at = now()

func show_results(rows: Array, standings: Array, final: bool) -> void:
	_results = rows
	_standings = standings
	_final = final

func hide_results() -> void:
	_results = []

func set_standings(standings: Array) -> void:
	_standings = standings

func toggle_pause() -> void:
	paused = not paused
	_pause_box.visible = paused
	race.set("paused", paused)
	if paused:
		_resume.grab_focus.call_deferred()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_HIDDEN
	if _gp != null:
		_gp.sync(paused)

func blocks_input() -> bool:
	return paused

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
	var note := UiTheme.label("The race goes on without you.", 15, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_box.add_child(note)
	_resume = UiTheme.button("RESUME", toggle_pause, 320)
	_pause_box.add_child(_resume)
	var leave := UiTheme.button(Party.leave_label("LEAVE RACE"), func() -> void: race.call("leave_race"), 320)
	_pause_box.add_child(leave)
	_resume.theme = UiTheme.get_theme()
	leave.theme = UiTheme.get_theme()
	_gp = GamePause.attach(self, _pause_box, toggle_pause, {
		"note": note,
		"online_note": "The race goes on without you.",
		"countdown": true,
		"party_parent": _pause_box,
		"party_width": 320,
	})

static func ordinal(n: int) -> String:
	return RaceHud.ordinal(n)

static func clock(t: float) -> String:
	return RaceHud.clock(t)

## One local player's view: place, clock, checkpoints, callouts, countdown.
class Pane extends Control:
	var hud: MarbleHud
	var lv: MarbleLocal

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var r: Node = hud.race
		if r == null or r.course == null:
			return
		var font := UiTheme.display_font()
		var bold := UiTheme.bold_font()
		var sz := size
		var t := hud.now()
		var phase: int = r.phase
		var course: MarbleCourse = r.course
		# The results table covers the middle: nothing of the pane under it.
		if phase == MarbleServer.Phase.RESULTS and not hud._results.is_empty():
			return
		# Top left: course and clock.
		var panel := Rect2(18, 16, 300, 96)
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1), panel)
		var head := "COURSE %d / %d" % [int(r.setup.get("round", 1)), int(r.setup.get("rounds", 4))]
		draw_string(bold, Vector2(32, 40), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiTheme.MUTED)
		draw_string(font, Vector2(32, 66), course.name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, 280, 22, UiTheme.TEXT)
		var shown_time: float = r.race_time if phase == MarbleServer.Phase.RACING else 0.0
		if lv.finish > 0.0:
			shown_time = lv.finish
		draw_string(font, Vector2(32, 100), MarbleHud.clock(shown_time), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, UiTheme.ACCENT_2 if lv.finish > 0.0 else UiTheme.TEXT)
		# Checkpoint pips and the flag.
		var gates := course.gate_count()
		var gap := minf(26.0, 104.0 / maxf(1.0, gates))
		var x0 := 302.0 - gates * gap
		for i in range(gates + 1):
			var c := Vector2(x0 + i * gap, 92)
			var done := i < lv.cp or (i == gates and lv.finish > 0.0)
			if i == gates:
				draw_rect(Rect2(c - Vector2(8, 8), Vector2(16, 16)), Color.WHITE if done else Color(1, 1, 1, 0.25), done)
				draw_rect(Rect2(c - Vector2(8, 8), Vector2(8, 8)), Color(0.1, 0.1, 0.12))
				draw_rect(Rect2(c, Vector2(8, 8)), Color(0.1, 0.1, 0.12))
			else:
				draw_circle(c, 8.0, Color("#5ee06a") if done else Color(1, 1, 1, 0.18))
				draw_arc(c, 8.0, 0, TAU, 20, Color(1, 1, 1, 0.5), 1.5)
		# Top right: place.
		var me_in := r.call("racing_local", lv) as bool
		if me_in and lv.place > 0:
			var place_text := MarbleHud.ordinal(lv.place).to_upper()
			var w := font.get_string_size(place_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 54).x
			# On a panel like the course box opposite (audit 2: the bare
			# place read poorly over sky and track). Sized for "8TH" so it
			# doesn't jitter as the place changes.
			var bw := maxf(w, font.get_string_size("8TH", HORIZONTAL_ALIGNMENT_LEFT, -1, 54).x) + 34.0
			draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1), Rect2(sz.x - 18 - bw, 16, bw, 96))
			draw_string_outline(font, Vector2(sz.x - 34 - w, 70), place_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 54, 8, Color(0, 0, 0, 0.6))
			draw_string(font, Vector2(sz.x - 34 - w, 70), place_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 54, UiTheme.ACCENT_2 if lv.place == 1 else UiTheme.TEXT)
			var of := "OF %d" % int(r.call("racer_count"))
			# Outlined like the place above it: plain grey vanished on a
			# bright sky (first-time-player audit).
			var w2 := bold.get_string_size(of, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string_outline(bold, Vector2(sz.x - 34 - w2, 94), of, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.6))
			draw_string(bold, Vector2(sz.x - 34 - w2, 94), of, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(UiTheme.TEXT, 0.9))
		# Countdown and GO.
		# Above the marble (it sits mid-screen), never on it.
		var centre := Vector2(sz.x * 0.5, sz.y * 0.28)
		if phase == MarbleServer.Phase.COUNTDOWN:
			var n := int(ceil(float(r.phase_left)))
			if n <= 3 and n >= 1:
				var k := fmod(float(r.phase_left), 1.0)
				_big_text(str(n), centre, 120.0 * (1.0 + k * 0.25), UiTheme.TEXT, 1.0)
			else:
				_big_text("GET READY", centre, 52.0, UiTheme.ACCENT_2, 1.0)
			# The course and what lies ahead (a fresh course is new to
			# everyone), above the number: below it sit the marbles' tags.
			# A quarter of a split screen has no room: the overlay shows it
			# once, on the seam.
			if sz.y >= 600.0:
				# On one solid plate (audit 3: white outlined text on a pale
				# sky was half-transparent and hard to read).
				var top := maxf(110.0, centre.y - 120.0)
				var name_t := course.name.to_upper()
				var nw := font.get_string_size(name_t, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
				var bw2 := bold.get_string_size(course.blurb, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x if course.blurb != "" else 0.0
				var pw := maxf(nw, bw2) + 44.0
				var ph := 76.0 if course.blurb != "" else 50.0
				draw_style_box(UiTheme.box(Color(UiTheme.HUD_PANEL, 0.96), UiTheme.HUD_EDGE, 12, 1), Rect2(centre.x - pw * 0.5, top - 54.0, pw, ph))
				draw_string(font, Vector2(centre.x - nw * 0.5, top - 18.0), name_t, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, UiTheme.ACCENT_2)
				if course.blurb != "":
					draw_string(bold, Vector2(centre.x - bw2 * 0.5, top + 10.0), course.blurb, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, UiTheme.TEXT)
		elif t - hud._go_at < GO_TIME:
			var k := (t - hud._go_at) / GO_TIME
			_big_text("GO!", centre, 110.0 * (1.0 + k * 0.4), Color("#5ee06a"), 1.0 - k)
		# Callouts: in the upper third, clear of your own marble.
		var y := maxf(150.0, sz.y * 0.22)
		for b: Array in lv.bigs:
			var age := t - float(b[2])
			var life := float(b[3])
			if age > life:
				continue
			# Up at full strength at once (audit 4: a plate's first frame
			# was see-through), fading only on the way out.
			var a := clampf((life - age) * 3.0, 0.0, 1.0)
			var px := 44.0 * float(b[4]) if b.size() > 4 else 44.0
			_big_text(str(b[0]), Vector2(sz.x * 0.5, y), px * (1.0 + maxf(0.0, 0.15 - age) * 2.0), b[1], a, true)
			y += px + 22.0
		# Bottom: hints.
		var hint := ""
		if phase == MarbleServer.Phase.WARMUP:
			hint = "WARM-UP · race in %d" % int(ceil(float(r.phase_left)))
			if Net.is_host() and lv.slot == 0:
				hint += " · ENTER starts now"
			hint += " · " + MarbleLocal.device_help(lv.device)
		elif not me_in:
			var who: String = r.call("spectate_name", lv)
			hint = "WATCHING %s · you roll in the next course" % who.to_upper() if who != "" else "You roll in the next course"
		elif lv.finish > 0.0 and phase == MarbleServer.Phase.RACING:
			hint = "FINISHED %s · %s" % [MarbleHud.ordinal(lv.finish_place).to_upper(), MarbleHud.clock(lv.finish)]
		if hint != "":
			var w3 := bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			var rect := Rect2(sz.x * 0.5 - w3 * 0.5 - 14, sz.y - 58, w3 + 28, 34)
			draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 8, 1), rect)
			draw_string(bold, Vector2(rect.position.x + 14, rect.position.y + 23), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, UiTheme.TEXT)

	## Big centred text: a thick dark outline, and with `plate` on a solid
	## dark plate (callouts over the play field, readable on every theme).
	func _big_text(text: String, at: Vector2, px: float, col: Color, alpha: float, plate := false) -> void:
		var font := UiTheme.display_font()
		var s := int(px)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x
		var p := at + Vector2(-w * 0.5, s * 0.35)
		if plate:
			var pad := Vector2(s * 0.45, s * 0.2)
			draw_style_box(UiTheme.box(Color(UiTheme.HUD_PANEL, 0.94 * alpha), Color(UiTheme.HUD_EDGE, alpha), 10, 1),
				Rect2(at.x - w * 0.5 - pad.x, at.y - s * 0.5 - pad.y, w + pad.x * 2.0, s + pad.y * 2.0))
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, s, maxi(5, s / 7), Color(0, 0, 0, 0.92 * alpha))
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, s, Color(col, alpha))

## Full screen: standings, feed, results.
class Overlay extends Control:
	var hud: MarbleHud

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var r: Node = hud.race
		if r == null:
			return
		var bold := UiTheme.bold_font()
		var sz := size
		# Three or four on split screen: the course and what's on it, once,
		# on the seam between the top and bottom quarters.
		if r.phase == MarbleServer.Phase.COUNTDOWN and r.call("is_split") and (r.get("locals") as Array).size() >= 3 and r.course != null:
			var line := (r.course as MarbleCourse).name.to_upper()
			if (r.course as MarbleCourse).blurb != "":
				line += "  ·  " + (r.course as MarbleCourse).blurb
			var lw := bold.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			var box := Rect2(sz.x * 0.5 - lw * 0.5 - 18.0, sz.y * 0.5 - 20.0, lw + 36.0, 40.0)
			draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1), box)
			draw_string(bold, Vector2(box.position.x + 18.0, sz.y * 0.5 + 6.0), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.TEXT)
		var results_up: bool = not hud._results.is_empty() and r.phase == MarbleServer.Phase.RESULTS
		if results_up:
			_draw_results(sz)
		elif not r.call("is_split"):
			_draw_standings(Vector2(sz.x - 248.0, 116.0))
		else:
			# Three on split screen: the leader's quarter carries the standings.
			var wr: Rect2 = r.call("watch_rect")
			if wr.size.x > 0.0:
				var rows: Array = r.call("live_rows")
				var top := wr.position + Vector2(wr.size.x - 248.0, 16.0)
				draw_string_outline(bold, wr.position + Vector2(22, 38), "LEADER", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 4, Color(0, 0, 0, 0.6))
				draw_string(bold, wr.position + Vector2(22, 38), "LEADER", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.ACCENT_2)
				if 26.0 * rows.size() + 32.0 > wr.size.y - 30.0:
					top.y = wr.position.y + 8.0
				_draw_standings(top)
		# Not over the results: the panel says it all, and at 1280x720 the
		# feed ran into its corner.
		if not results_up:
			_draw_feed(sz)

	## The event feed, bottom left (not while the results show).
	func _draw_feed(sz: Vector2) -> void:
		var bold := UiTheme.bold_font()
		var t := hud.now()
		var y := sz.y - 24.0
		for i in range(hud._feed.size() - 1, -1, -1):
			var f: Array = hud._feed[i]
			var age := t - float(f[2])
			if age > 6.0:
				continue
			var a := clampf((6.0 - age) * 1.5, 0.0, 1.0)
			# On a dark strip: a red name on an orange canyon floor was
			# unreadable (first-time-player audit). Colours lifted a little.
			var line := str(f[0])
			var lw := bold.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_rect(Rect2(14, y - 17, lw + 16, 23), Color(UiTheme.HUD_PANEL, 0.82 * a))
			draw_string(bold, Vector2(22, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color((f[1] as Color).lightened(0.2), a))
			y -= 24.0

	## The field in live order with the points each place earns now; before
	## a race, the match so far (none before the first course).
	func _draw_standings(at: Vector2) -> void:
		var racing: bool = int(hud.race.phase) == MarbleServer.Phase.RACING
		var rows: Array = hud.race.call("live_rows") if racing else hud.race.call("match_rows")
		if rows.is_empty():
			return
		if not racing:
			var any := false
			for row: Array in rows:
				any = any or int(row[3]) > 0
			if not any:
				return
		var bold := UiTheme.bold_font()
		var w := 230.0
		var x := at.x
		var y := at.y
		var h := 26.0 * rows.size() + 12.0 + 20.0
		draw_style_box(UiTheme.box(UiTheme.HUD_PANEL, UiTheme.HUD_EDGE, 10, 1), Rect2(x, y, w, h))
		# Rows are in race order; the number on the right is what that
		# place earns now (audit 3: match totals beside a race order read oddly).
		draw_string(bold, Vector2(x + 12, y + 20), "THIS RACE" if racing else "MATCH SO FAR", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.MUTED)
		var head := "PTS NOW" if racing else "PTS"
		var hw := bold.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(bold, Vector2(x + w - 14 - hw, y + 20), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.MUTED)
		y += 20.0
		y += 24.0
		for row: Array in rows:
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var mine := bool(row[4])
			if mine:
				draw_rect(Rect2(x + 4, y - 18, w - 8, 24), Color(1, 1, 1, 0.08))
			draw_string(bold, Vector2(x + 12, y), str(row[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiTheme.MUTED)
			draw_circle(Vector2(x + 40, y - 5), 7.0, col)
			var name_col := UiTheme.TEXT if row.size() < 6 or not bool(row[5]) else UiTheme.MUTED
			draw_string(bold, Vector2(x + 54, y), str(row[1]), HORIZONTAL_ALIGNMENT_LEFT, 120, 15, name_col)
			# What this place earns if the race ended now (it runs down
			# with the order; the match totals are on the results).
			var p_i := int(row[0]) - 1
			var pts := "+%d" % (int(MarbleServer.POINTS[p_i]) if p_i < MarbleServer.POINTS.size() else 0) if racing else str(row[3])
			var pw := bold.get_string_size(pts, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string(bold, Vector2(x + w - 14 - pw, y), pts, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiTheme.ACCENT_2)
			y += 26.0

	func _draw_results(sz: Vector2) -> void:
		var r: Node = hud.race
		var font := UiTheme.display_font()
		var bold := UiTheme.bold_font()
		var w := minf(1100.0, sz.x - 60.0)
		var h := minf(620.0, sz.y - 60.0)
		var rect := Rect2((sz.x - w) * 0.5, (sz.y - h) * 0.5, w, h)
		draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.05, 0.9), UiTheme.PANEL_EDGE, 14, 1), rect)
		var round_i := int(r.setup.get("round", 1))
		var rounds := int(r.setup.get("rounds", 4))
		var title := "FINAL STANDINGS" if hud._final else "COURSE %d / %d RESULTS" % [round_i, rounds]
		draw_string(font, rect.position + Vector2(34, 58), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, UiTheme.TEXT)
		var verdict: Array = r.call("verdict", hud._results, hud._standings, hud._final)
		var vcol: Color = UiTheme.ACCENT_2 if bool(verdict[1]) else UiTheme.TEXT
		draw_string(bold, rect.position + Vector2(36, 92), str(verdict[0]), HORIZONTAL_ALIGNMENT_LEFT, w - 70, 22, vcol)
		var next := "New match in %d" % int(ceil(float(r.phase_left))) if hud._final else "Next course in %d" % int(ceil(float(r.phase_left)))
		var nw := bold.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(bold, rect.position + Vector2(w - 34 - nw, 58), next, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.ACCENT_2)
		# Left: this course.
		var x := rect.position.x + 34.0
		var y := rect.position.y + 130.0
		var cols := [0.0, 50.0, 300.0, 410.0]
		draw_string(bold, Vector2(x + cols[1], y), "THIS COURSE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.MUTED)
		draw_string(bold, Vector2(x + cols[2], y), "TIME", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.MUTED)
		draw_string(bold, Vector2(x + cols[3], y), "PTS", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.MUTED)
		y += 30.0
		for row: Array in hud._results:
			# [id, name, color, bot, place, time, dnf, gained, total, falls]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var mine := bool(r.call("is_local_id", int(row[0])))
			if mine:
				draw_rect(Rect2(x - 10, y - 22, 500, 30), Color(1, 1, 1, 0.07))
			draw_string(font, Vector2(x, y), str(row[4]), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, UiTheme.ACCENT_2 if int(row[4]) == 1 else UiTheme.TEXT)
			draw_circle(Vector2(x + cols[1] + 8, y - 7), 8.0, col)
			var who: String = r.call("display_name", int(row[0]), str(row[1]))
			draw_string(bold, Vector2(x + cols[1] + 24, y), who + (" (bot)" if bool(row[3]) else ""), HORIZONTAL_ALIGNMENT_LEFT, 220, 18, UiTheme.TEXT)
			# A bot still rolling at the end: its projected time (row[10]).
			var proj := row.size() > 10 and bool(row[10])
			var tm := "DNF" if bool(row[6]) else ("~" if proj else "") + MarbleHud.clock(float(row[5]))
			draw_string(bold, Vector2(x + cols[2], y), tm, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.MUTED if bool(row[6]) or proj else UiTheme.TEXT)
			draw_string(bold, Vector2(x + cols[3], y), "+%d" % int(row[7]), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiTheme.ACCENT_2)
			y += 34.0
		# Right: the match.
		x = rect.position.x + w * 0.56
		y = rect.position.y + 130.0
		draw_string(bold, Vector2(x, y), "MATCH", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.MUTED)
		y += 30.0
		var i := 0
		for row: Array in hud._standings:
			i += 1
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var lead := i == 1
			var px := 26 if lead and hud._final else 18
			draw_circle(Vector2(x + 8, y - 7), 8.0, col)
			draw_string(bold if not (lead and hud._final) else font, Vector2(x + 26, y), str(r.call("display_name", int(row[0]), str(row[1]))), HORIZONTAL_ALIGNMENT_LEFT, 220, px, UiTheme.ACCENT_2 if lead else UiTheme.TEXT)
			var pts := "%d" % int(row[3])
			var pw := bold.get_string_size(pts, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			draw_string(bold, Vector2(rect.end.x - 40 - pw, y), pts, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, UiTheme.ACCENT_2 if lead else UiTheme.TEXT)
			y += 34.0 if not (lead and hud._final) else 42.0
		if hud._final and not hud._standings.is_empty():
			var wname: String = r.call("display_name", int(hud._standings[0][0]), str(hud._standings[0][1]))
			var winner := "YOU WIN THE MATCH!" if wname == "YOU" else "%s WINS THE MATCH" % wname.to_upper()
			var ww := font.get_string_size(winner, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
			draw_string(font, Vector2(rect.position.x + (w - ww) * 0.5, rect.end.y - 92), winner, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, UiTheme.ACCENT_2)
