class_name KeepHud
extends CanvasLayer
## Keepline's screen layer: a name plate with round-win pips beside each keep,
## the round clock with what comes next (more sparks, crumbling, shrinking
## wards), callouts, the warm-up card, the 3-2-1 (Hardline's
## CountdownOverlay), the round winner, the match podium and the pause menu.

const FEED_LIFE := 5.0
const GOLD := Color("#ffd24a")

var keep: Node
var _canvas: HudCanvas
var _countdown: CountdownOverlay
var _pause: PanelContainer
var _pause_first: Button
var _gp: GamePause
var _heavy: Font
var _bold: Font
var _t := 0.0
## [text, color, born]
var _feed: Array = []
## [text, color, born, life, seat (-1 centre)]
var _bigs: Array = []
var _banner := ""
var _banner_col := Color.WHITE
var _banner_until := 0.0
var _round_text := ""
var _round_col := Color.WHITE
var _round_born := -10.0
var _round_sub := ""
## The solo player took this round / match: the big gold moment.
var _round_mine := false
var _results: Array = []
var _results_born := 0.0
## The results screen's buttons: PLAY AGAIN (host) and leave (in a party,
## the host's BACK TO THE PARTY takes everyone back).
var _results_bar: HBoxContainer
const RESULTS_ARM := 1.5
var _results_arm_at := -1.0
## Per seat: bricks last frame, when one was last lost, breached last frame.
var _bricks_seen := [-1, -1, -1, -1]
var _hurt_at := [-10.0, -10.0, -10.0, -10.0]
var _breached := [false, false, false, false]

func _ready() -> void:
	layer = 10
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_canvas = HudCanvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_countdown = CountdownOverlay.new()
	add_child(_countdown)
	_build_pause()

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

## A callout across the middle; `sub` is a smaller line under it saying
## what it means.
func big(text: String, col: Color, life := 1.8, sub := "") -> void:
	_bigs.append([text, col, _t, life, -1, sub])
	# Two round callouts at most: the newest replaces the oldest.
	var round_news := _bigs.filter(func(b: Array) -> bool: return int(b[4]) < 0)
	if round_news.size() > 2:
		_bigs.erase(round_news[0])

## A callout next to a keep (the local player's own news). One per keep: a
## new one replaces the last (KEEP FALLEN over BREACH!).
func big_at(seat: int, text: String, col: Color, life := 1.8, size_px := 30) -> void:
	_bigs = _bigs.filter(func(b: Array) -> bool: return int(b[4]) != seat)
	_bigs.append([text, col, _t, life, seat, "", size_px])

func countdown(left: float) -> void:
	_results.clear()
	_round_born = -10.0
	_countdown.start(left, "ROUND %d" % keep.round)
	var bits := ["BEST OF %d" % keep.best_of, KeepSim.VARIANT_NAMES[keep.variant % KeepSim.VARIANT_NAMES.size()]]
	if keep.round > 1:
		var lead := _leader_line()
		if lead != "":
			bits.append(lead)
	_countdown._goal.text = "  ·  ".join(bits)
	_countdown._place()

func go() -> void:
	_countdown.go()
	Audio.flat("keep_launch", -4.0)

func round_over(winner_id: int) -> void:
	var info: Dictionary = keep.roster.get(winner_id, {})
	_round_born = _t
	_round_sub = ""
	var me: int = keep.solo_id()
	_round_mine = me != 0 and winner_id == me
	if info.is_empty():
		_round_text = "NO KEEP STANDS"
		_round_col = UiTheme.MUTED
	elif _round_mine:
		_round_text = "YOU WIN ROUND %d!" % keep.round
		_round_col = GOLD
		var left: int = keep.view.bricks_left(int(info.seat))
		_round_sub = "your keep stood with %d brick%s left" % [left, "" if left == 1 else "s"]
	else:
		_round_text = "%s TAKES ROUND %d" % [str(info.name).to_upper(), keep.round]
		_round_col = Player.COLORS[clampi(int(info.color), 0, 7)]
		if me != 0 and keep.my_fell_with > 0:
			var left: int = keep.view.bricks_left(int(info.seat))
			var close := "%s had %d brick%s left" % [str(info.name), left, "" if left == 1 else "s"]
			if keep.my_fell_with == 2:
				_round_sub = "So close: you were the last keep to fall  ·  " + close
			else:
				_round_sub = "You placed %s of %d  ·  %s" % [["", "1st", "2nd", "3rd", "4th"][clampi(keep.my_fell_with, 0, 4)], keep.view.active_count(), close]

func phase_changed(_old: int, now: int) -> void:
	if now == KeepServer.Phase.WARMUP:
		_results.clear()
	if now != KeepServer.Phase.RESULTS:
		_hide_results_bar()

func show_results(rows: Array) -> void:
	_results = rows
	_results_born = _t
	_round_born = -10.0
	var mine := false
	if not rows.is_empty():
		for lv: KeepLocal in keep.locals:
			mine = mine or int(rows[0][0]) == lv.id
	Audio.flat("keep_match_win" if mine else "keep_round_lose", 0.0 if mine else -2.0)
	if mine:
		Audio.flat("keep_round_win", -3.0)
	_show_results_bar()

func _show_results_bar() -> void:
	if _results_bar == null:
		_results_bar = HBoxContainer.new()
		_results_bar.theme = UiTheme.get_theme()
		_results_bar.add_theme_constant_override("separation", 16)
		add_child(_results_bar)
	for c in _results_bar.get_children():
		_results_bar.remove_child(c)
		c.queue_free()
	var first: Button = null
	if keep.server != null:
		first = _pause_button(_results_bar, "PLAY AGAIN", func() -> void: keep.server.skip_results())
	var leave := _pause_button(_results_bar, Party.leave_label("LEAVE GAME"), func() -> void: keep.leave_game())
	for b: Button in _results_bar.get_children():
		b.custom_minimum_size = Vector2(250, 48)
		# A catch press (SPACE / ENTER / A) still held from the last rally
		# must not skip the podium: the buttons wake after a moment.
		b.disabled = true
	_results_arm_at = _t + RESULTS_ARM
	_results_bar.visible = true
	_results_bar.reset_size()
	_results_bar.position = Vector2((_canvas.size.x - _results_bar.size.x) * 0.5, _canvas.size.y - 80.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	(first if first != null else leave).grab_focus()

func _hide_results_bar() -> void:
	if _results_bar != null and _results_bar.visible:
		_results_bar.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

func _leader_line() -> String:
	var best: Dictionary = {}
	var best_id := 0
	for id: int in keep.roster:
		var r: Dictionary = keep.roster[id]
		if best.is_empty() or int(r.wins) > int(best.wins):
			best = r
			best_id = id
	if best.is_empty() or int(best.wins) == 0:
		return ""
	var nm: String = keep.display_name(best_id)
	return "%s %s %d-%d" % [nm.to_upper(), "LEAD" if nm == "YOU" else "LEADS", int(best.wins), _second_wins(best)]

func _second_wins(top: Dictionary) -> int:
	var w := 0
	for id: int in keep.roster:
		var r: Dictionary = keep.roster[id]
		if r != top:
			w = maxi(w, int(r.wins))
	return w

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
	_pause_button(v, Party.leave_label("LEAVE GAME"), func() -> void: keep.leave_game())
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
	keep.paused = _pause.visible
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
	if _results_arm_at >= 0.0 and _t >= _results_arm_at:
		_results_arm_at = -1.0
		if _results_bar != null:
			for b: Button in _results_bar.get_children():
				b.disabled = false
	_watch_keeps()
	_feed = _feed.filter(func(f: Array) -> bool: return _t - float(f[2]) < FEED_LIFE)
	_bigs = _bigs.filter(func(b: Array) -> bool: return _t - float(b[2]) < float(b[3]))
	_canvas.queue_redraw()

## Notices bricks lost (the plate's bar flashes) and a keep that becomes
## breached (a warning for its owner, news for everyone else).
func _watch_keeps() -> void:
	if keep == null or keep.view == null:
		return
	for seat in range(KeepSim.SEATS):
		var row: Array = keep.view.seats[seat] if seat < keep.view.seats.size() else []
		if row.is_empty():
			continue
		var bricks := int(row[1])
		var alive := int(row[2]) & KeepServer.S_ALIVE != 0
		if _bricks_seen[seat] >= 0 and KeepSim._bits(bricks) < KeepSim._bits(_bricks_seen[seat]):
			_hurt_at[seat] = _t
		_bricks_seen[seat] = bricks
		# Once sparks burn hot a spark smashes through a brick, so one brick
		# left in a line to the heart is already a breach.
		var depth := 1 if keep.round_time >= KeepSim.HOT_AT else 0
		var br: bool = alive and keep.phase == KeepServer.Phase.PLAY and KeepSim.breached(bricks, depth)
		if br and not _breached[seat]:
			if keep.is_local_seat(seat):
				big_at(seat, "BREACH!", KeepView.BREACH, 1.4)
				Audio.flat("keep_breach", -4.0)
			else:
				feed("%s's keep is breached" % keep.seat_name(seat), keep.seat_color(seat))
		_breached[seat] = br

## Whether the plate of this seat shows BREACH.
func breached(seat: int) -> bool:
	return _breached[seat]

static func clock(t: float) -> String:
	var s := maxi(0, int(t))
	return "%d:%02d" % [s / 60, s % 60]

## Everything drawn on the screen layer.
class HudCanvas extends Control:
	var hud: KeepHud

	func _text(t: String, at: Vector2, size_px: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 6) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0:
			draw_string_outline(f, at, t, align, width, size_px, outline, Color(0, 0, 0, 0.7 * col.a))
		draw_string(f, at, t, align, width, size_px, col)

	## A solid dark plate behind a callout whose baseline sits at `at`
	## (centred on at.x), edged in its colour, so it reads over any spark,
	## ward or brick (and a sub line under it).
	func _plate_for(t: String, at: Vector2, size_px: int, heavy: bool, col: Color, a: float, sub := "", sub_px := 19) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var h := float(size_px)
		if sub != "":
			w = maxf(w, hud._bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_px).x)
		var r := Rect2(at.x - w * 0.5 - 16.0, at.y - h * 0.95, w + 32.0, h * 1.3 + (sub_px * 1.9 if sub != "" else 0.0))
		draw_style_box(UiTheme.box(Color(0.03, 0.035, 0.05, 0.92 * a), Color(col, 0.75 * a), 10, 2, 0), r)

	func _panel(r: Rect2, alpha := 0.74) -> void:
		draw_style_box(UiTheme.box(Color(0.05, 0.06, 0.085, alpha), Color(1, 1, 1, 0.09), 10, 1, 0), r)

	func _draw() -> void:
		var k: Node = hud.keep
		if k == null:
			return
		var sz := size
		_draw_clock(k)
		_draw_queue(k)
		_draw_plates(k, sz)
		_draw_orb_label(k)
		_draw_feed(sz)
		_draw_controls(k, sz)
		_draw_bigs(k, sz)
		if hud._t < hud._banner_until:
			var a := clampf(hud._banner_until - hud._t, 0.0, 1.0)
			_text(hud._banner, Vector2(0, sz.y - 70), 20, Color(hud._banner_col, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		match k.phase:
			KeepServer.Phase.WARMUP:
				_draw_warmup(k, sz)
			KeepServer.Phase.ROUND_OVER:
				_draw_round_over(k, sz)
			KeepServer.Phase.RESULTS:
				_draw_results(k, sz)

	func _draw_clock(k: Node) -> void:
		var r := Rect2(18, 18, 250, 104)
		_panel(r)
		_text("KEEPLINE", Vector2(34, 46), 18, KeepView.identity().lightened(0.15), true)
		var rnd: String = "WARM-UP" if k.phase == KeepServer.Phase.WARMUP else "ROUND %d  ·  BEST OF %d" % [maxi(1, k.round), k.best_of]
		_text(rnd, Vector2(34, 70), 14, UiTheme.MUTED)
		var t: float = k.round_time
		_text(KeepHud.clock(t), Vector2(34, 104), 30, UiTheme.TEXT, true)
		if k.phase == KeepServer.Phase.PLAY:
			var next := _next_pace(k, t)
			if next != "":
				_text(next, Vector2(124, 100), 13, UiTheme.ACCENT_2, false, HORIZONTAL_ALIGNMENT_LEFT, 140)

	func _next_pace(k: Node, t: float) -> String:
		var steps := [[KeepSim.HOT_AT, "sparks burn hot"]]
		var active := 0
		for row: Array in k.view.seats:
			if int(row[2]) & KeepServer.S_ACTIVE != 0:
				active += 1
		if active < KeepSim.SEATS:
			steps.append([KeepSim.EXTRA_AT, "%s spark" % ["", "", "2nd", "3rd", "4th"][clampi(active + 1, 0, 4)]])
		steps.append([KeepSim.SHRINK_AT, "wards shrink"])
		steps.append([KeepSim.CRUMBLE_AT, "keeps crumble"])
		if k._crumbling:
			return "sudden death"
		for s: Array in steps:
			if t < float(s[0]):
				return "%s in %d" % [s[1], ceili(float(s[0]) - t)]
		return "sudden death"

	## A plate beside each keep: name, round wins, YOU / P2..., OUT.
	## What the orb gives, under it: newcomers can't read the icon alone.
	func _draw_orb_label(k: Node) -> void:
		var orb: Array = k.view.orb
		var kind := int(orb[0])
		if kind < 0 or k.phase != KeepServer.Phase.PLAY:
			return
		if float(orb[2]) < 3.0 and fmod(hud._t, 0.3) < 0.12:
			return
		var col: Color = KeepView.ORB_COLORS[kind % KeepView.ORB_COLORS.size()]
		var at: Vector2 = k.to_screen(orb[1])
		_text(KeepSim.POWER_NAMES[kind % KeepSim.POWER_NAMES.size()], at + Vector2(-100, 36), 15, col, true, HORIZONTAL_ALIGNMENT_CENTER, 200.0, 5)
		# Short lines: the label stays clear of the wards around the middle.
		var what := ""
		match kind:
			KeepSim.Power.WIDE: what = "longer ward %d s" % int(KeepSim.WIDE_TIME)
			KeepSim.Power.MEND: what = "%d bricks back" % KeepSim.MEND_BRICKS
			KeepSim.Power.CURVE: what = "your shots bend %d s" % int(KeepSim.CURVE_TIME)
			KeepSim.Power.SPLIT: what = "one more spark"
		_text(what, at + Vector2(-100, 52), 12, Color(1, 1, 1, 0.8), false, HORIZONTAL_ALIGNMENT_CENTER, 200.0, 4)
		_text("hit it with a spark", at + Vector2(-100, 66), 12, Color(1, 1, 1, 0.6), false, HORIZONTAL_ALIGNMENT_CENTER, 200.0, 4)

	func _draw_queue(k: Node) -> void:
		var q: PackedInt64Array = k.queue_ids
		if q.is_empty():
			return
		var h := 38.0 + q.size() * 22.0
		var r := Rect2(18, 132, 250, h)
		_panel(r, 0.72)
		_text("ON DECK (NEXT ROUND)", Vector2(34, 154), 12, UiTheme.ACCENT_2, true)
		for i in range(q.size()):
			var id := int(q[i])
			var info: Dictionary = k.roster.get(id, {})
			var nm: String = k.display_name(id)
			var col: Color = Player.COLORS[clampi(int(info.get("color", 0)), 0, Player.COLORS.size() - 1)]
			_text("%d. %s" % [i + 1, nm], Vector2(34, 178 + i * 22), 14, col)

	## Where a seat's name plate sits: beside its corner, never over the
	## courtyard.
	func plate_rect(k: Node, seat: int, sz: Vector2) -> Rect2:
		var corner: Vector2 = k.to_screen(KeepSim.corner(seat))
		var out := (corner - sz * 0.5).normalized()
		var w := 200.0
		var h := 76.0
		var pos := corner + out * 26.0
		if absf(out.x) > 0.6:
			pos.x += 12.0 * signf(out.x) + (0.0 if out.x > 0 else -w)
			pos.y -= h * 0.5
		else:
			# Top and bottom keeps: clear of the brick rows that run down
			# the courtyard's edges from the tip.
			var reach: float = (k.to_screen(KeepSim.corner(seat) + Vector2.from_angle(KeepSim.base_angle(seat)) * float(KeepSim.RINGS[2][1])) - corner).length()
			pos.x += reach * 0.72 + 18.0
			pos.y += -h * 0.5
		pos.x = clampf(pos.x, 8.0, sz.x - w - 8.0)
		pos.y = clampf(pos.y, 8.0, sz.y - h - 8.0)
		return Rect2(pos, Vector2(w, h))

	func _draw_plates(k: Node, sz: Vector2) -> void:
		for seat in range(KeepSim.SEATS):
			var id: int = k.seat_ids[seat]
			if id == 0:
				continue
			var info: Dictionary = k.roster.get(id, {})
			if info.is_empty():
				continue
			var col: Color = Player.COLORS[clampi(int(info.color), 0, 7)]
			var row: Array = k.view.seats[seat] if seat < k.view.seats.size() else [0.0, 0, 0, 1.0, 0.0, 0.0]
			var alive: bool = int(row[2]) & KeepServer.S_ALIVE != 0 or k.phase == KeepServer.Phase.WARMUP
			var r := plate_rect(k, seat, sz)
			var pos := r.position
			var w := r.size.x
			var h := r.size.y
			draw_style_box(UiTheme.box(Color(col.darkened(0.75), 0.82 if alive else 0.45), Color(col, 0.9 if alive else 0.3), 8, 2, 0), r)
			var tag := ""
			for lv: KeepLocal in k.locals:
				if lv.id == id:
					tag = "YOU" if k.locals.size() == 1 else "P%d" % (lv.slot + 1)
			if bool(info.bot):
				tag = "BOT"
			var name_col := Color.WHITE if alive else Color(1, 1, 1, 0.45)
			_text(str(info.name), pos + Vector2(12, 26), 18, name_col, false, HORIZONTAL_ALIGNMENT_LEFT, w - 60.0)
			if tag != "":
				_text(tag, pos + Vector2(w - 50, 24), 12, col.lightened(0.4) if tag != "BOT" else UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_RIGHT, 40.0, 4)
			# Round-win pips.
			for p in range(int(k.need)):
				var c := pos + Vector2(20 + p * 22, 44)
				if p < int(info.wins):
					draw_circle(c, 7.0, KeepHud.GOLD)
					draw_arc(c, 7.0, 0.0, TAU, 16, Color.WHITE, 1.5, true)
				else:
					draw_arc(c, 7.0, 0.0, TAU, 16, Color(1, 1, 1, 0.35), 1.5, true)
			var breach := alive and hud.breached(seat)
			if breach:
				# A breached keep's plate border flashes red.
				var fl := 0.5 + 0.5 * sin(hud._t * 11.0)
				draw_style_box(UiTheme.box(Color.TRANSPARENT, Color(KeepView.BREACH, 0.5 + 0.5 * fl), 8, 3, 0), r.grow(2.0))
			if not alive:
				_text("OUT", pos + Vector2(w - 50, 52), 14, UiTheme.ACCENT, true, HORIZONTAL_ALIGNMENT_RIGHT, 40.0, 4)
			elif breach:
				_text("BREACH", pos + Vector2(w - 110, 52), 13, KeepView.BREACH, true, HORIZONTAL_ALIGNMENT_RIGHT, 100.0, 4)
			elif k.phase == KeepServer.Phase.PLAY and float(row[5]) <= 0.0 and k.is_local_seat(seat):
				_text("CATCH READY", pos + Vector2(w - 130, 53), 14, UiTheme.DASH, true, HORIZONTAL_ALIGNMENT_RIGHT, 120.0, 4)
			_draw_bricks(pos + Vector2(12, h - 14), w - 24.0, int(row[1]), alive, col, hud._t - float(hud._hurt_at[seat]), breach)

	## The keep's health: one segment per brick (inner ring first), flashing
	## white for a moment when one breaks.
	func _draw_bricks(at: Vector2, width: float, bricks: int, alive: bool, col: Color, since_hurt: float, breach: bool) -> void:
		var n := KeepSim.brick_count()
		var gap := 2.0
		var seg := (width - gap * (n - 1)) / n
		var flash := clampf(1.0 - since_hurt / 0.4, 0.0, 1.0)
		var left := KeepSim._bits(bricks)
		for b in range(n):
			var r := Rect2(at + Vector2(b * (seg + gap), 0), Vector2(seg, 6))
			# Fill from the left: the bar shows how many stand, not which.
			if alive and b < left:
				var c := col.lightened(0.15) if not breach else col.lerp(KeepView.BREACH, 0.5)
				draw_rect(r, c.lerp(Color.WHITE, flash * 0.7))
			else:
				draw_rect(r, Color(1, 1, 1, 0.08 + 0.3 * flash if alive else 0.05))

	func _draw_feed(sz: Vector2) -> void:
		var y := 150.0
		for f: Array in hud._feed:
			var age: float = hud._t - float(f[2])
			var a := clampf((KeepHud.FEED_LIFE - age) / 1.0, 0.0, 1.0)
			_text(str(f[0]), Vector2(sz.x - 380, y), 15, Color(f[1], a), false, HORIZONTAL_ALIGNMENT_RIGHT, 360.0)
			y += 24.0

	func _draw_controls(k: Node, sz: Vector2) -> void:
		if k.phase == KeepServer.Phase.RESULTS:
			return
		var lines: Array = []
		var play: bool = k.phase == KeepServer.Phase.PLAY
		if k.locals.size() == 1 and play and k.locals[0].seat >= 0 and not k.view.alive(k.locals[0].seat):
			_text("YOUR KEEP FELL  ·  your ghost ward still bounces sparks", Vector2(18, sz.y - 22.0), 15, Color(KeepView.BREACH, 0.9), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 4)
			return
		if k.locals.size() == 1:
			var pad := Pad.using_pad
			lines.append(("Stick: slide your ward  ·  hold A: catch, steer to aim, let go to fire" if pad
				else "← → / A D: slide your ward  ·  hold SPACE: catch, steer to aim, let go to fire"))
		else:
			for lv: KeepLocal in k.locals:
				var out: bool = play and lv.seat >= 0 and not k.view.alive(lv.seat)
				lines.append("P%d  %s" % [lv.slot + 1, "OUT: your ghost ward still bounces sparks" if out else KeepLocal.device_help(lv.device)])
		var y := sz.y - 22.0 - (lines.size() - 1) * 20.0
		for l: String in lines:
			_text(l, Vector2(18, y), 13, Color(1, 1, 1, 0.55), false, HORIZONTAL_ALIGNMENT_LEFT, -1, 4)
			y += 20.0

	## Callouts never cover the courtyard: the round's news stacks in the
	## left margin under the clock (two at most, newest on top), a keep's
	## own news sits beside its name plate.
	func _draw_bigs(k: Node, sz: Vector2) -> void:
		var stack := 0.0
		var margin := _margin_width(k, sz)
		var list: Array = hud._bigs.duplicate()
		list.reverse()
		for b: Array in list:
			var age: float = hud._t - float(b[2])
			var life := float(b[3])
			var a := clampf((life - age) / 0.4, 0.0, 1.0)
			var pop := 1.0 + 0.12 * maxf(0.0, 1.0 - age / 0.18)
			var seat := int(b[4])
			var col: Color = b[1]
			if seat >= 0:
				var pr := plate_rect(k, seat, sz)
				var px: int = mini(int(b[6]) if b.size() > 6 else 30, 22)
				var size_px := int(px * pop)
				var tw: float = hud._heavy.get_string_size(str(b[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
				# Clear of the courtyard: right of a top or bottom keep's plate
				# (those sit beside the diamond's tips), under a side plate.
				var x := 0.0
				var y := 0.0
				if absf(pr.get_center().x - sz.x * 0.5) < sz.x * 0.3:
					x = pr.end.x + 16.0
					y = pr.get_center().y + size_px * 0.35
				else:
					var right_side := pr.get_center().x > sz.x * 0.5
					x = pr.position.x if right_side else pr.end.x - tw
					y = pr.end.y + 18.0 + size_px
				x = clampf(x, 28.0, sz.x - tw - 28.0)
				_plate_for(str(b[0]), Vector2(x + tw * 0.5, y), size_px, true, col, a)
				_text(str(b[0]), Vector2(x, y), size_px, Color(col, a), true, HORIZONTAL_ALIGNMENT_LEFT, -1, 8)
			else:
				var sub := str(b[5]) if b.size() > 5 else ""
				# Both lines shrink to fit the margin (plate padding included).
				var room := margin - 40.0
				var size_px := 30
				while size_px > 18 and hud._heavy.get_string_size(str(b[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(size_px * 1.12)).x > room:
					size_px -= 2
				var sub_px := 15
				while sub != "" and sub_px > 10 and hud._bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_px).x > room:
					sub_px -= 1
				var y := 186.0 + stack
				var cx := 18.0 + margin * 0.5
				_plate_for(str(b[0]), Vector2(cx, y), int(size_px * pop), true, col, a, sub, sub_px)
				_text(str(b[0]), Vector2(cx - 300.0, y), int(size_px * pop), Color(col, a), true, HORIZONTAL_ALIGNMENT_CENTER, 600.0, 8)
				stack += size_px * 1.3 + 22.0
				if sub != "":
					_text(sub, Vector2(cx - 300.0, y + sub_px * 1.7), sub_px, Color(1, 1, 1, a), false, HORIZONTAL_ALIGNMENT_CENTER, 600.0, 4)
					stack += sub_px * 1.6

	## The free strip left of the courtyard (from the screen edge to the
	## diamond's left tip, less a gap).
	func _margin_width(k: Node, sz: Vector2) -> float:
		var left := sz.x
		for seat in range(KeepSim.SEATS):
			left = minf(left, k.to_screen(KeepSim.corner(seat)).x)
		return clampf(left - 36.0, 220.0, 520.0)

	func _draw_warmup(k: Node, sz: Vector2) -> void:
		var r := Rect2(sz.x * 0.5 - 220, sz.y * 0.5 - 92, 440, 184)
		_panel(r, 0.86)
		_text("WARM-UP", Vector2(r.position.x, r.position.y + 46), 34, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		_text("First to %d round wins  ·  match starts in %d" % [k.need, ceili(k.phase_left)], Vector2(r.position.x, r.position.y + 80), 16, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var names: Array = []
		for id: int in k.roster:
			names.append(str(k.roster[id].name))
		_text(" · ".join(names), Vector2(r.position.x + 20, r.position.y + 112), 14, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 40)
		var hint := "Slide your ward now to get the feel of it."
		if k.server != null:
			hint = "%s: start now  ·  friends on your network can still join" % ("A" if Pad.using_pad else "ENTER")
		_text(hint, Vector2(r.position.x + 10, r.position.y + 150), 13, UiTheme.DASH, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 20)

	func _draw_round_over(k: Node, sz: Vector2) -> void:
		var age: float = hud._t - hud._round_born
		if age > 10.0:
			return
		var a := clampf(age / 0.25, 0.0, 1.0)
		var big: bool = hud._round_mine
		var pop := 1.0 + (0.6 if big else 0.35) * maxf(0.0, 1.0 - age / 0.25)
		var y := sz.y * 0.42
		if big:
			# Your win: a gold flash over the whole screen, then rings.
			draw_rect(Rect2(Vector2.ZERO, sz), Color(KeepHud.GOLD, 0.35 * maxf(0.0, 1.0 - age / 0.5)))
			for q in range(3):
				var ra := age - q * 0.18
				if ra > 0.0 and ra < 1.2:
					draw_arc(Vector2(sz.x * 0.5, y - 16), 60.0 + ra * 700.0, 0.0, TAU, 96, Color(KeepHud.GOLD, 0.6 * (1.0 - ra / 1.2)), 6.0, true)
		var band_h := 150.0 if hud._round_sub != "" else 118.0
		draw_rect(Rect2(0, y - 66, sz.x, band_h), Color(0.02, 0.025, 0.04, 0.9 * a))
		draw_rect(Rect2(0, y - 66, sz.x, 3), Color(hud._round_col, a))
		draw_rect(Rect2(0, y - 66 + band_h - 3, sz.x, 3), Color(hud._round_col, a))
		_text(hud._round_text, Vector2(0, y), int((58 if big else 46) * pop), Color(hud._round_col, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
		var parts: Array = []
		for id: int in k.roster:
			var r: Dictionary = k.roster[id]
			if int(r.seat) >= 0 or int(r.wins) > 0:
				parts.append("%s %d" % [k.display_name(id), int(r.wins)])
		var ly := y + 36
		if hud._round_sub != "":
			_text(hud._round_sub, Vector2(0, ly), 19, Color(1, 1, 1, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
			ly += 30
		_text("  ·  ".join(parts) + "   (first to %d)" % k.need, Vector2(0, ly), 16, Color(1, 1, 1, 0.8 * a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)

	## The match podium: champion in the middle, then the table.
	func _draw_results(k: Node, sz: Vector2) -> void:
		var rows: Array = hud._results
		if rows.is_empty():
			return
		var age: float = hud._t - hud._results_born
		var a := clampf(age / 0.35, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.025, 0.04, 0.82 * a))
		var champ: Array = rows[0]
		var ccol: Color = Player.COLORS[clampi(int(champ[2]), 0, 7)]
		var me: int = k.solo_id()
		var won: bool = me != 0 and int(champ[0]) == me
		if won:
			draw_rect(Rect2(Vector2.ZERO, sz), Color(KeepHud.GOLD, 0.3 * maxf(0.0, 1.0 - age / 0.6)))
			var pop := 1.0 + 0.5 * maxf(0.0, 1.0 - age / 0.3)
			_text("YOU WIN THE MATCH!", Vector2(0, 96), int(56 * pop), Color(KeepHud.GOLD, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			_text("1ST  ·  %d round%s won  ·  next match in %d" % [int(champ[4]), "" if int(champ[4]) == 1 else "s", ceili(k.phase_left)], Vector2(0, 132), 18, Color(UiTheme.TEXT, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		else:
			_text("%s WINS THE MATCH" % str(champ[1]).to_upper(), Vector2(0, 96), 48, Color(ccol, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)
			var line := "Next match in %d" % ceili(k.phase_left)
			for i in range(rows.size()):
				if me != 0 and int(rows[i][0]) == me:
					var off: int = int(champ[4]) - int(rows[i][4])
					var how := ""
					if k.need > 1 and off == 1:
						how = "one round off the win"
					elif int(rows[i][5]) > 0:
						how = "you broke %d keep%s" % [int(rows[i][5]), "" if int(rows[i][5]) == 1 else "s"]
						if int(rows[i][6]) > 0:
							how += " and %d brick%s" % [int(rows[i][6]), "" if int(rows[i][6]) == 1 else "s"]
					else:
						how = "you smashed %d brick%s" % [int(rows[i][6]), "" if int(rows[i][6]) == 1 else "s"]
					line = "You came %s of %d  ·  %s  ·  next match in %d" % [["1st", "2nd", "3rd", "4th"][clampi(i, 0, 3)], rows.size(), how, ceili(k.phase_left)]
			_text(line, Vector2(0, 132), 18, Color(UiTheme.TEXT, a), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		# Podium: 2nd, 1st, 3rd.
		var order := [1, 0, 2]
		var heights := [110.0, 160.0, 80.0]
		var bw := 170.0
		var base_y := 420.0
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
			# A little keep on top: the winner's crystal.
			var top := Vector2(x + bw * 0.5, base_y - hgt - 34.0)
			if rise > 0.0:
				var pts := PackedVector2Array()
				for q in range(6):
					pts.append(top + Vector2.from_angle(hud._t * 0.8 + q * TAU / 6.0) * (22.0 if q % 2 == 0 else 17.0))
				draw_colored_polygon(pts, Color(col.lightened(0.2), rise))
				if idx == 0:
					draw_circle(top, 34.0 + 3.0 * sin(hud._t * 4.0), Color(KeepHud.GOLD, 0.18 * rise))
				var you: bool = k.solo_id() != 0 and int(row[0]) == k.solo_id()
				_text("YOU" if you else str(row[1]), Vector2(x - 20, top.y - 32), 22 if you else 18, Color(KeepHud.GOLD if you else Color.WHITE, rise), you, HORIZONTAL_ALIGNMENT_CENTER, bw + 40)
		# Table.
		var tx := sz.x * 0.5 - 300
		var ty := base_y + 40.0
		_text("ROUNDS", Vector2(tx + 300, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
		_text("KEEPS BROKEN", Vector2(tx + 390, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 110)
		_text("BRICKS", Vector2(tx + 500, ty), 12, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
		ty += 10.0
		for i in range(rows.size()):
			var row: Array = rows[i]
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			var y := ty + 30.0 * (i + 1)
			var mine := false
			for lv: KeepLocal in k.locals:
				mine = mine or lv.id == int(row[0])
			if mine:
				draw_rect(Rect2(tx - 10, y - 21, 620, 28), Color(col, 0.18))
			draw_circle(Vector2(tx + 10, y - 7), 7.0, col)
			var nm: String = "YOU" if k.solo_id() != 0 and int(row[0]) == k.solo_id() else str(row[1])
			_text("%d.  %s%s" % [i + 1, nm, "  (bot)" if bool(row[3]) else ""], Vector2(tx + 28, y), 17, Color.WHITE)
			_text(str(row[4]), Vector2(tx + 300, y), 17, KeepHud.GOLD, true, HORIZONTAL_ALIGNMENT_CENTER, 90)
			_text(str(row[5]), Vector2(tx + 390, y), 17, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 110)
			_text(str(row[6]), Vector2(tx + 500, y), 17, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER, 90)
