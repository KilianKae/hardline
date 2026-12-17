class_name RaceHud
extends CanvasLayer
## Everything on screen in a race, drawn by one full-screen Control (plus a
## few real buttons for the pause menu): place and lap, the race clock with
## lap splits against your best, the minimap, standings with gaps, the item
## slot and its roulette, the speedometer with boost and drift charge,
## countdown lights, callouts (GO, FINAL LAP, WRONG WAY...), the event feed,
## the warm-up banner, results, the track vote and the Time Trial medals.

const SPEED_KMH := 0.32

var race: Node  # race.gd
var _canvas: HudCanvas
var _pause: Control
var _pause_first: Button
var _heavy: Font
var _bold: Font
var _t := 0.0
# Callouts: [text, color, born, life]
var _bigs: Array = []
var _feed: Array = []
var _banner := ""
var _banner_color := Color.WHITE
var _banner_until := 0.0
# Item slot.
var _roll_until := 0.0
var _roll_tick := 0.0
var _item_flash := 0.0
# Splits.
var _split := 0.0
var _split_until := 0.0
var _last_lap := 0.0
var _finished_text := ""
# Screens.
var _results: Array = []
var _standings: Array = []
var _vote_options := PackedStringArray()
var _votes := {}
var _my_vote := -1
var _vote_thumbs := {}
var _show_board := false
var _medal_got := -1

static func ordinal(n: int) -> String:
	if n <= 0:
		return "-"
	var suffix := "TH"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1: suffix = "ST"
			2: suffix = "ND"
			3: suffix = "RD"
	return "%d%s" % [n, suffix]

static func clock(t: float, cents := true) -> String:
	if t <= 0.0:
		return "--:--.--" if cents else "--:--"
	var m := int(t / 60.0)
	var s := t - m * 60.0
	return "%d:%05.2f" % [m, s] if cents else "%d:%02d" % [m, int(s)]

func _ready() -> void:
	layer = 10
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_canvas = HudCanvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_build_pause()

func blocks_input() -> bool:
	return _pause.visible

func rebuild() -> void:
	_vote_thumbs.clear()

# --- Events from the race ---------------------------------------------------------

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, _t])
	if _feed.size() > 6:
		_feed.pop_front()

func banner(text: String, col: Color, secs := 5.0) -> void:
	_banner = text
	_banner_color = col
	_banner_until = _t + secs

func big(text: String, col: Color, _sound := true, life := 1.6) -> void:
	_bigs.append([text, col, _t, life])
	if _bigs.size() > 3:
		_bigs.pop_front()

func hide_screens() -> void:
	_results.clear()
	_vote_options = PackedStringArray()
	_finished_text = ""

func go() -> void:
	big("GO!", UiTheme.HP_GOOD, true, 1.0)

func new_race() -> void:
	hide_screens()
	_split_until = 0.0
	_last_lap = 0.0
	_medal_got = -1
	_my_vote = -1
	var name := TrackDefs.display_name(race.track_id)
	var rounds := int(race.setup.get("rounds", 1))
	var sub := "%s  ·  %s" % [RaceServer.MODE_NAMES.get(race.mode, "Race"), _laps_text()]
	if rounds > 1:
		sub = "CUP RACE %d / %d  ·  %s" % [int(race.setup.get("round", 1)), rounds, _laps_text()]
	banner("%s\n%s" % [name.to_upper(), sub], Color.WHITE, 4.0)

func _laps_text() -> String:
	if race.mode == "trial":
		return "best lap wins"
	if race.mode == "knockout":
		return "last car out every 15 s"
	return "%d laps" % race.laps

func phase_changed(_old: int, now: int) -> void:
	if now == RaceServer.Phase.WARMUP:
		banner("WARM-UP", UiTheme.ACCENT_2, 3.0)

func lap_done(lap: int, time: float, prev_best: float, pb: bool) -> void:
	_last_lap = time
	if prev_best > 0.0:
		_split = time - prev_best
		_split_until = _t + 3.5
	if race.mode == "trial":
		var m := RaceRecords.medal_for(race.medals, time)
		if m >= 0 and (_medal_got < 0 or m < _medal_got):
			_medal_got = m
			big("%s MEDAL" % RaceRecords.MEDALS[m], RaceRecords.MEDAL_COLORS[m])
	if pb:
		big("NEW BEST LAP", UiTheme.DASH, false, 1.4)
	elif race.laps > 0 and lap <= race.laps and lap > 1:
		big("LAP %d" % lap, Color.WHITE, false, 1.1)

func finished(place: int, time: float, _best: float) -> void:
	_finished_text = "%s  ·  %s" % [ordinal(place), clock(time)]
	big("FINISHED %s" % ordinal(place), UiTheme.ACCENT_2 if place <= 3 else Color.WHITE, true, 2.5)

func item_rolling() -> void:
	_roll_until = _t + 1.1

func item_rolled(kind: int) -> void:
	if kind < 0:
		return
	_roll_until = maxf(_roll_until, _t + 0.6)
	await get_tree().create_timer(maxf(0.0, _roll_until - _t)).timeout
	Audio.flat("race_item_get", -4.0)
	_item_flash = _t

func item_used(_kind: int) -> void:
	_item_flash = _t

func honk(_car: Node) -> void:
	pass

func show_results(rows: Array, standings: Array) -> void:
	_results = rows
	_standings = standings

func show_votes(options: PackedStringArray, flat: PackedInt32Array) -> void:
	_vote_options = options
	_votes.clear()
	for i in range(0, flat.size() - 1, 2):
		_votes[flat[i]] = flat[i + 1]

func vote(option: int) -> void:
	if _vote_options.is_empty() or option < 0 or option >= _vote_options.size():
		return
	_my_vote = option
	Audio.flat("ui_click", -6.0)
	Net.send_to_host([Proto.R_VOTE, option])

# --- Pause menu ---------------------------------------------------------------------

func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.theme = UiTheme.get_theme()
	_pause.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.09, 0.95), UiTheme.PANEL_EDGE, 14, 1, 26))
	_pause.set_anchors_preset(Control.PRESET_CENTER)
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
	var note := UiTheme.label("The race keeps going behind this menu.", 14, UiTheme.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(note)
	_pause_first = _pause_button(v, "RESUME", toggle_pause)
	_pause_button(v, "RESTART LAP (TIME TRIAL)", func() -> void:
		toggle_pause()
		race.restart_trial())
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
	var gas := CheckButton.new()
	gas.text = "Auto-gas (steer only)"
	gas.button_pressed = Settings.auto_gas
	gas.toggled.connect(func(on: bool) -> void: Settings.auto_gas = on)
	v.add_child(gas)
	_pause_button(v, "LEAVE RACE", func() -> void: race.leave_race())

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
	race.paused = _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible and not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if _pause.visible:
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("scoreboard"):
		_show_board = true
	elif event.is_action_released("scoreboard"):
		_show_board = false
	if not _vote_options.is_empty() and not _pause.visible:
		for k in range(4):
			if event is InputEventKey and event.pressed and (event as InputEventKey).physical_keycode == KEY_1 + k:
				vote(k)
		if event.is_action_pressed("ui_left"):
			vote(maxi(0, _my_vote - 1) if _my_vote >= 0 else 0)
		elif event.is_action_pressed("ui_right"):
			vote(mini(_vote_options.size() - 1, _my_vote + 1))
		if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var hit := _canvas.vote_card_at((event as InputEventMouseButton).position)
			if hit >= 0:
				vote(hit)
		if event is InputEventMouseMotion:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _process(delta: float) -> void:
	_t += delta
	if _roll_until > _t:
		_roll_tick -= delta
		if _roll_tick <= 0.0:
			_roll_tick = 0.08
			Audio.flat("race_item_roll", -12.0)
	_canvas.queue_redraw()

func thumb(id: String) -> PackedVector2Array:
	if _vote_thumbs.has(id):
		return _vote_thumbs[id]
	var pts := PackedVector2Array()
	if id != TrackDefs.RANDOM:
		var d := TrackDefs.find(id)
		if not d.is_empty():
			var t := RaceTrack.from_def(d, false)
			for i in range(0, t.count, 4):
				pts.append(t.pts[i])
	_vote_thumbs[id] = pts
	return pts

## The drawing surface.
class HudCanvas extends Control:
	var hud: RaceHud
	var _cards: Array[Rect2] = []

	func vote_card_at(p: Vector2) -> int:
		for i in range(_cards.size()):
			if _cards[i].has_point(p):
				return i
		return -1

	func _text(t: String, at: Vector2, size: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 5) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0:
			draw_string_outline(f, at, t, align, width, size, outline, Color(0, 0, 0, 0.75))
		draw_string(f, at, t, align, width, size, col)

	func _panel(r: Rect2, alpha := 0.74) -> void:
		draw_style_box(UiTheme.box(Color(0.05, 0.06, 0.085, alpha), UiTheme.HUD_EDGE, 10, 1, 0), r)

	func _draw() -> void:
		var race: Node = hud.race
		if race == null or race.track == null:
			return
		var sz := size
		_cards.clear()
		var me: RaceCar = race.local_car
		var racing: bool = race.phase == RaceServer.Phase.RACING
		var phase: int = race.phase
		if phase in [RaceServer.Phase.WARMUP, RaceServer.Phase.COUNTDOWN, RaceServer.Phase.RACING]:
			_draw_place(me)
			_draw_clock(race, me)
			_draw_minimap(race, sz)
			_draw_standings(race)
			if me != null and me.visible:
				_draw_item(me, sz)
				_draw_speed(me, sz)
			if race.mode == "trial":
				_draw_medals(race, sz)
		_draw_feed(sz)
		if phase == RaceServer.Phase.WARMUP:
			_draw_warmup(race, sz)
		if phase == RaceServer.Phase.COUNTDOWN:
			_draw_lights(race, sz)
		if racing and race.wrong_way():
			var a := 0.6 + 0.4 * sin(hud._t * 10.0)
			_text("WRONG WAY", Vector2(0, sz.y * 0.36), 46, Color(UiTheme.ACCENT, a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		if racing and race._spectating() and phase == RaceServer.Phase.RACING:
			var target: RaceCar = race.cars.get(race.spectate_id)
			var who := target.pname if target != null else "?"
			_text("SPECTATING %s   ◂ ▸ switch" % who.to_upper(), Vector2(0, sz.y - 40), 18, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		_draw_bigs(sz)
		if phase != RaceServer.Phase.COUNTDOWN:
			_draw_banner(sz)
		if phase == RaceServer.Phase.RESULTS and not hud._results.is_empty():
			_draw_results(race, sz)
		elif phase == RaceServer.Phase.VOTE and not hud._vote_options.is_empty():
			_draw_vote(race, sz)
		elif hud._show_board:
			_draw_board(race, sz)

	func _draw_place(me: RaceCar) -> void:
		var r := Rect2(20, 18, 200, 104)
		_panel(r)
		var race: Node = hud.race
		var n := 0
		for car: RaceCar in race.cars.values():
			if car.visible:
				n += 1
		var place := me.place if me != null and me.visible else 0
		var num := str(place) if place > 0 else "-"
		var suffix := RaceHud.ordinal(place).trim_prefix(str(place)) if place > 0 else ""
		var col := UiTheme.ACCENT_2 if place == 1 else Color.WHITE
		_text(num, Vector2(34, 86), 64, col, true)
		var w: float = hud._heavy.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
		_text(suffix, Vector2(38 + w, 52), 24, col, true)
		_text("/ %d" % n, Vector2(40 + w, 86), 22, UiTheme.MUTED, true)
		var lap_text := ""
		if race.mode == "trial":
			lap_text = "LAP %d" % maxi(1, me.lap if me != null else 1)
		elif race.mode == "knockout":
			lap_text = "KNOCKOUT"
		else:
			var lap := clampi(me.tracker.crossings if me != null and me.owned and me.tracker != null else 1, 1, race.laps)
			lap_text = "LAP %d/%d" % [lap, race.laps]
		_text(lap_text, Vector2(34, 112), 20, Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 4)

	func _draw_clock(race: Node, me: RaceCar) -> void:
		var sz := size
		var r := Rect2(sz.x * 0.5 - 150, 14, 300, 74)
		_panel(r)
		var t: float = race.race_time if race.phase == RaceServer.Phase.RACING else 0.0
		if me != null and me.finished and race.my_finish > 0.0:
			t = race.my_finish
		var main_text := RaceHud.clock(t)
		if race.mode == "trial" and race.phase == RaceServer.Phase.RACING:
			main_text = RaceHud.clock(race._lap_clock)
		_text(main_text, Vector2(r.position.x, 56), 34, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var sub := "BEST %s" % RaceHud.clock(race.my_best)
		if hud._last_lap > 0.0:
			sub += "   LAST %s" % RaceHud.clock(hud._last_lap)
		if race.mode == "trial" and race.phase == RaceServer.Phase.RACING:
			sub = "TIME LEFT %s   BEST %s" % [RaceHud.clock(race.phase_left, false), RaceHud.clock(race.my_best)]
		elif race.phase == RaceServer.Phase.RACING and race.phase_left > 0.0 and race.mode == "race":
			sub = "RACE ENDS IN %d" % int(ceil(race.phase_left))
		_text(sub, Vector2(r.position.x, 80), 15, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 3)
		if hud._split_until > hud._t:
			var s: float = hud._split
			var col := UiTheme.HP_GOOD if s < 0.0 else UiTheme.ACCENT
			_text("%s%.2f" % ["+" if s >= 0.0 else "", s], Vector2(r.position.x, 116), 26, col, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		if hud._finished_text != "":
			_text(hud._finished_text, Vector2(r.position.x, 116), 24, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

	func _draw_minimap(race: Node, sz: Vector2) -> void:
		var t: RaceTrack = race.track
		var box := Rect2(sz.x - 250, 16, 232, 170)
		_panel(box)
		var b := t.bounds.grow(-200.0)
		var k := minf((box.size.x - 24) / b.size.x, (box.size.y - 24) / b.size.y)
		var off := box.get_center() - b.get_center() * k
		var pts := PackedVector2Array()
		for i in range(0, t.count, 3):
			pts.append(t.pts[i] * k + off)
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.22), 9.0, true)
		draw_polyline(pts, Color(0.75, 0.78, 0.85, 0.9), 4.0, true)
		var s0 := t.pts[0] * k + off
		draw_circle(s0, 4.0, Color.WHITE)
		for fid: int in race.items.rockets:
			draw_circle(race.items.rockets[fid].pos * k + off, 3.0, UiTheme.ACCENT)
		var list: Array = race.standings()
		list.reverse()
		for car: RaceCar in list:
			var p := car.position * k + off
			var big: bool = car == race.local_car
			if car.flags & RaceCar.F_OUT != 0:
				continue
			draw_circle(p, 7.0 if big else 5.0, Color(0, 0, 0, 0.7))
			draw_circle(p, 5.0 if big else 3.6, car.color)
			if big:
				draw_arc(p, 9.0, 0, TAU, 16, Color.WHITE, 2.0)

	func _draw_standings(race: Node) -> void:
		var list: Array = race.standings()
		if list.is_empty():
			return
		var y := 140.0
		var leader: RaceCar = list[0]
		var rows := mini(list.size(), 8)
		_panel(Rect2(20, y - 8, 200, rows * 26 + 14), 0.6)
		for i in range(rows):
			var car: RaceCar = list[i]
			var yy := y + i * 26
			var mine: bool = car == race.local_car
			if mine:
				draw_rect(Rect2(24, yy - 2, 192, 24), Color(1, 1, 1, 0.1))
			_text("%d" % car.place if car.place > 0 else "-", Vector2(30, yy + 17), 16, UiTheme.ACCENT_2 if car.place == 1 else Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
			draw_rect(Rect2(52, yy + 3, 5, 16), car.color)
			var name := car.pname.substr(0, 11)
			_text(name, Vector2(64, yy + 17), 15, Color.WHITE if mine else Color("#d4d9e2"), false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
			var gap := ""
			if car.flags & RaceCar.F_OUT != 0:
				gap = "OUT"
			elif car.finished or car.flags & RaceCar.F_FINISHED != 0:
				gap = "FIN"
			elif car != leader and race.mode != "trial":
				var d: float = leader.dist - car.dist
				gap = "+%.1f" % (d / 480.0) if d < race.track.length else "+%dL" % int(d / race.track.length)
			_text(gap, Vector2(24, yy + 17), 14, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, 188.0, 3)

	func _draw_item(me: RaceCar, sz: Vector2) -> void:
		if not hud.race.setup.get("items", true):
			return
		var r := Rect2(24, sz.y - 124, 100, 100)
		_panel(r)
		var c := r.get_center()
		var rolling: bool = hud._roll_until > hud._t
		var kind := me.item
		if rolling:
			kind = int(hud._t * 14.0) % RaceItems.COUNT
		if kind >= 0:
			var flash := clampf(1.0 - (hud._t - hud._item_flash) * 3.0, 0.0, 1.0)
			if flash > 0.0:
				draw_circle(c, 48.0, Color(1, 1, 1, 0.25 * flash))
			_item_icon(kind, c, 1.0 if not rolling else 0.8)
			if not rolling:
				_text(RaceItems.NAMES[kind], Vector2(r.position.x, r.end.y + 18), 14, RaceItems.COLORS[kind], true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 3)
				if kind == RaceItems.TRIPLE:
					_text("x%d" % me.item_count, r.position + Vector2(70, 26), 16, Color.WHITE, true)
		else:
			_text("ITEM", Vector2(r.position.x, c.y + 6), 14, Color(1, 1, 1, 0.25), true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)
		var key := "LB" if Pad.using_pad else "E"
		draw_style_box(UiTheme.box(Color(1, 1, 1, 0.12), Color.TRANSPARENT, 4, 0, 0), Rect2(r.position + Vector2(6, 6), Vector2(26, 20)))
		_text(key, r.position + Vector2(6, 21), 12, Color.WHITE, false, HORIZONTAL_ALIGNMENT_CENTER, 26.0, 0)

	func _item_icon(kind: int, c: Vector2, k: float) -> void:
		var col: Color = RaceItems.COLORS[kind]
		match kind:
			RaceItems.NITRO, RaceItems.TRIPLE:
				var n := 3 if kind == RaceItems.TRIPLE else 1
				for i in range(n):
					var x := c.x + (i - (n - 1) * 0.5) * 22.0 * k
					draw_rect(Rect2(x - 9 * k, c.y - 18 * k, 18 * k, 34 * k), col)
					draw_rect(Rect2(x - 5 * k, c.y - 26 * k, 10 * k, 9 * k), Color("#d7dde8"))
					draw_colored_polygon(PackedVector2Array([Vector2(x - 6 * k, c.y + 16 * k), Vector2(x, c.y + 30 * k), Vector2(x + 6 * k, c.y + 16 * k)]), Color(1.0, 0.6, 0.15))
			RaceItems.OIL:
				draw_circle(c + Vector2(0, 8) * k, 18 * k, Color("#16161c"))
				draw_colored_polygon(PackedVector2Array([c + Vector2(-15, 2) * k, c + Vector2(0, -26) * k, c + Vector2(15, 2) * k]), Color("#16161c"))
				draw_circle(c + Vector2(-6, 4) * k, 5 * k, col)
			RaceItems.ROCKET:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -30) * k, c + Vector2(10, -12) * k, c + Vector2(10, 16) * k, c + Vector2(-10, 16) * k, c + Vector2(-10, -12) * k]), col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-10, 6) * k, c + Vector2(-20, 22) * k, c + Vector2(-10, 16) * k]), Color.WHITE)
				draw_colored_polygon(PackedVector2Array([c + Vector2(10, 6) * k, c + Vector2(20, 22) * k, c + Vector2(10, 16) * k]), Color.WHITE)
				draw_circle(c + Vector2(0, 24) * k, 6 * k, Color(1.0, 0.8, 0.3))
			RaceItems.SHIELD:
				draw_circle(c, 28 * k, Color(col, 0.25))
				draw_arc(c, 28 * k, 0, TAU, 32, col, 4.0)
				draw_arc(c, 18 * k, PI * 1.1, PI * 1.6, 8, Color(1, 1, 1, 0.8), 3.0)

	func _draw_speed(me: RaceCar, sz: Vector2) -> void:
		var c := Vector2(sz.x - 110, sz.y - 96)
		draw_circle(c, 80.0, Color(0.05, 0.06, 0.085, 0.7))
		var sp := me.st.vel.length()
		var frac := clampf(sp / (CarPhysics.MAX_SPEED * CarPhysics.BOOST_SPEED), 0.0, 1.0)
		var a0 := PI * 0.75
		draw_arc(c, 64.0, a0, a0 + PI * 1.5, 40, Color(1, 1, 1, 0.12), 10.0)
		var boosting := me.st.boost > 0.0 or me.flags & RaceCar.F_BOOST != 0
		var col := UiTheme.DASH if boosting else (UiTheme.ACCENT_2 if me.flags & RaceCar.F_SLIP != 0 else Color.WHITE)
		if frac > 0.01:
			draw_arc(c, 64.0, a0, a0 + PI * 1.5 * frac, 40, col, 10.0)
		_text("%d" % int(sp * RaceHud.SPEED_KMH), Vector2(c.x - 60, c.y + 14), 40, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, 120.0)
		_text("KM/H", Vector2(c.x - 60, c.y + 36), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 0)
		# Drift charge: three pips in the spark colours.
		var lvl := me.st.drift_level
		var pc := [Color("#4ad8ff"), Color("#ffa02a"), Color("#d05cff")]
		for i in range(3):
			var p := Vector2(c.x - 22 + i * 22, c.y + 56)
			draw_circle(p, 6.0, pc[i] if lvl > i else Color(1, 1, 1, 0.15))
		if me.flags & RaceCar.F_SLIP != 0:
			_text("SLIPSTREAM", Vector2(c.x - 80, c.y - 84), 14, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, 160.0)

	func _draw_medals(race: Node, sz: Vector2) -> void:
		var m: PackedFloat32Array = race.medals
		if m.size() < 4:
			return
		var r := Rect2(sz.x - 250, 196, 232, 150)
		_panel(r)
		_text("MEDALS (LAP)", r.position + Vector2(14, 24), 14, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)
		var pb := RaceRecords.best_lap(race.track_id)
		for i in range(4):
			var y := r.position.y + 50 + i * 24
			var got := pb > 0.0 and pb <= m[i]
			draw_circle(Vector2(r.position.x + 22, y - 5), 7.0, RaceRecords.MEDAL_COLORS[i] if got else Color(1, 1, 1, 0.15))
			_text(RaceRecords.MEDALS[i], Vector2(r.position.x + 36, y), 15, RaceRecords.MEDAL_COLORS[i], true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)
			_text(RaceHud.clock(m[i]), Vector2(r.position.x, y), 15, Color.WHITE, false, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 14, 0)
		_text("PB %s" % RaceHud.clock(pb), Vector2(r.position.x, r.end.y - 6), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)

	func _draw_feed(sz: Vector2) -> void:
		var y := 360.0
		for e: Array in hud._feed:
			var age: float = hud._t - float(e[2])
			if age > 6.0:
				continue
			var a := clampf((6.0 - age) / 1.0, 0.0, 1.0)
			_text(str(e[0]), Vector2(0, y), 15, Color(e[1], a), false, HORIZONTAL_ALIGNMENT_RIGHT, sz.x - 24, 4)
			y += 22

	func _draw_warmup(race: Node, sz: Vector2) -> void:
		var r := Rect2(sz.x * 0.5 - 300, sz.y - 150, 600, 120)
		_panel(r, 0.8)
		var n := int(ceil(race.phase_left))
		_text("WARM-UP  ·  RACE STARTS IN %d" % n, Vector2(r.position.x, r.position.y + 38), 26, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var keys := "RT gas · LT brake · stick steer · RB drift · LB item · Y reset" if Pad.using_pad \
			else "W gas · S brake · A D steer · SPACE drift · E item · R reset · H horn"
		_text(keys, Vector2(r.position.x, r.position.y + 70), 16, Color.WHITE, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 3)
		var host_hint := "Press %s to start now" % ("A" if Pad.using_pad else "ENTER") if Net.is_host() else "Waiting for the host"
		_text("Hold DRIFT through corners for a mini-turbo.  " + host_hint, Vector2(r.position.x, r.position.y + 98), 14, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)

	func _draw_lights(race: Node, sz: Vector2) -> void:
		var left: float = race.phase_left
		var lit := clampi(4 - int(ceil(left)), 0, 3)
		var c := Vector2(sz.x * 0.5, sz.y * 0.3)
		var r := Rect2(c.x - 140, c.y - 50, 280, 100)
		draw_style_box(UiTheme.box(Color(0.03, 0.03, 0.04, 0.92), Color(1, 1, 1, 0.15), 16, 2, 0), r)
		for i in range(3):
			var p := Vector2(c.x - 80 + i * 80, c.y)
			draw_circle(p, 30.0, Color(0.12, 0.05, 0.05))
			if i < lit:
				draw_circle(p, 40.0, Color(1, 0.15, 0.1, 0.2))
				draw_circle(p, 28.0, Color("#ff2a1a"))
				draw_circle(p + Vector2(-8, -8), 8.0, Color(1, 0.7, 0.6, 0.7))
		var name := TrackDefs.display_name(race.track_id)
		_text(name.to_upper(), Vector2(0, c.y + 92), 30, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		_text(hud._laps_text(), Vector2(0, c.y + 122), 18, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x)

	func _draw_bigs(sz: Vector2) -> void:
		var y := sz.y * 0.42
		for e: Array in hud._bigs:
			var age: float = hud._t - float(e[2])
			var life: float = e[3]
			if age > life:
				continue
			var pop := clampf(age / 0.12, 0.0, 1.0)
			var a := clampf((life - age) / 0.3, 0.0, 1.0)
			var fs := int(lerpf(80.0, 56.0, pop))
			_text(str(e[0]), Vector2(0, y), fs, Color(e[1], a), true, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 8)
			y += 70

	func _draw_banner(sz: Vector2) -> void:
		if hud._banner_until <= hud._t or hud._banner == "":
			return
		var a := clampf((hud._banner_until - hud._t) / 0.5, 0.0, 1.0)
		var lines := hud._banner.split("\n")
		var y := sz.y * 0.2
		for i in range(lines.size()):
			var fs := 40 if i == 0 else 20
			_text(lines[i], Vector2(0, y), fs, Color(hud._banner_color if i == 0 else UiTheme.MUTED, a), i == 0, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 6)
			y += 36

	func _draw_results(race: Node, sz: Vector2) -> void:
		var rows: Array = hud._results
		var cup := int(race.setup.get("rounds", 1)) > 1
		var left_w := 720.0
		var w := left_w + (350.0 if cup else 0.0)
		var h := 140.0 + rows.size() * 40.0
		var r := Rect2((sz.x - w) * 0.5, maxf(30.0, (sz.y - h) * 0.5), w, h)
		draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 0.94), UiTheme.PANEL_EDGE, 16, 1, 0), r)
		var title := "RESULTS"
		if cup:
			var round := int(race.setup.get("round", 1))
			var rounds := int(race.setup.get("rounds", 1))
			title = "CUP RACE %d / %d" % [round, rounds] if round < rounds else "CUP FINAL"
		_text(title, r.position + Vector2(28, 50), 34, Color.WHITE, true)
		_text(TrackDefs.display_name(race.track_id), r.position + Vector2(0, 50), 18, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, left_w - 28.0, 0)
		var y := r.position.y + 96
		var cols := [28.0, 104.0, 380.0, 500.0, 630.0]
		var heads := ["", "DRIVER", "TIME" if race.mode != "trial" else "LAPS", "BEST LAP", "PTS"]
		for i in range(heads.size()):
			_text(heads[i], Vector2(r.position.x + cols[i], y - 10), 13, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)
		var fastest := INF
		for row: Array in rows:
			if float(row[7]) > 0.0:
				fastest = minf(fastest, float(row[7]))
		for i in range(rows.size()):
			var row: Array = rows[i]
			var yy := y + 14 + i * 40
			var mine := int(row[0]) == Net.local_id
			if mine:
				draw_rect(Rect2(r.position.x + 16, yy - 4, left_w - 32.0, 36), Color(1, 1, 1, 0.08))
			var place := int(row[5])
			var pc: Color = [UiTheme.ACCENT_2, Color("#d7dde8"), Color("#d08a4e")][place - 1] if place <= 3 else Color.WHITE
			_text(RaceHud.ordinal(place), Vector2(r.position.x + cols[0], yy + 24), 22, pc, true)
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			draw_rect(Rect2(r.position.x + cols[1] - 12, yy + 4, 5, 24), col)
			_text(str(row[1]) + ("  BOT" if bool(row[4]) else ""), Vector2(r.position.x + cols[1], yy + 24), 20, Color.WHITE, false)
			var time_text := RaceHud.clock(float(row[6])) if float(row[6]) > 0.0 else ("DNF" if bool(row[10]) else ("OUT" if race.mode == "knockout" and place > 1 else ("WINNER" if race.mode == "knockout" else "-")))
			if race.mode == "trial":
				time_text = "%d" % int(row[11])
			_text(time_text, Vector2(r.position.x + cols[2], yy + 24), 20, Color.WHITE, false)
			var best := float(row[7])
			_text(RaceHud.clock(best), Vector2(r.position.x + cols[3], yy + 24), 20, UiTheme.DASH if best > 0.0 and best == fastest else Color("#c3c9d4"), false)
			_text("+%d" % int(row[8]), Vector2(r.position.x + cols[4], yy + 24), 20, UiTheme.ACCENT_2, true)
		if cup:
			var sx := r.position.x + left_w + 10.0
			draw_rect(Rect2(sx - 20, y - 30, 1, rows.size() * 40.0 + 40.0), Color(1, 1, 1, 0.1))
			_text("CUP STANDINGS", Vector2(sx, y - 10), 13, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)
			for i in range(hud._standings.size()):
				var srow: Array = hud._standings[i]
				var yy := y + 14 + i * 40
				var col: Color = Player.COLORS[clampi(int(srow[2]), 0, 7)]
				_text("%d" % (i + 1), Vector2(sx, yy + 24), 20, UiTheme.ACCENT_2 if i == 0 else Color.WHITE, true)
				draw_rect(Rect2(sx + 30, yy + 4, 5, 24), col)
				_text(str(srow[1]), Vector2(sx + 44, yy + 24), 20, Color.WHITE, false)
				_text("%d" % int(srow[3]), Vector2(sx, yy + 24), 22, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_RIGHT, 310.0)
		var next := "Next race in %d" % int(ceil(race.phase_left))
		if cup and int(race.setup.get("round", 1)) >= int(race.setup.get("rounds", 1)) and not hud._standings.is_empty():
			next = "%s WINS THE CUP!   New cup in %d" % [str(hud._standings[0][1]).to_upper(), int(ceil(race.phase_left))]
		_text(next, Vector2(r.position.x, r.end.y - 18), 16, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, w, 0)

	func _draw_vote(race: Node, sz: Vector2) -> void:
		var opts: PackedStringArray = hud._vote_options
		var cw := 250.0
		var ch := 250.0
		var gap := 22.0
		var total := opts.size() * cw + (opts.size() - 1) * gap
		var x0 := (sz.x - total) * 0.5
		var y0 := sz.y * 0.5 - ch * 0.5 + 20
		_text("VOTE FOR THE NEXT TRACK", Vector2(0, y0 - 40), 32, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		_text("1-4, click, or ◂ ▸   ·   %d s" % int(ceil(race.phase_left)), Vector2(0, y0 - 12), 15, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 0)
		var counts := {}
		for id: int in hud._votes:
			var o := int(hud._votes[id])
			counts[o] = int(counts.get(o, 0)) + 1
		for i in range(opts.size()):
			var r := Rect2(x0 + i * (cw + gap), y0, cw, ch)
			_cards.append(r)
			var mine: bool = hud._my_vote == i
			draw_style_box(UiTheme.box(Color(0.06, 0.07, 0.1, 0.95), UiTheme.ACCENT_2 if mine else UiTheme.PANEL_EDGE, 12, 3 if mine else 1, 0), r)
			var id: String = opts[i]
			var thumb := hud.thumb(id)
			var inner := Rect2(r.position + Vector2(20, 20), Vector2(cw - 40, 130))
			if thumb.is_empty():
				_text("?", Vector2(inner.position.x, inner.get_center().y + 30), 90, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x)
			else:
				var b := Rect2(thumb[0], Vector2.ZERO)
				for p in thumb:
					b = b.expand(p)
				var k := minf(inner.size.x / b.size.x, inner.size.y / b.size.y)
				var off := inner.get_center() - b.get_center() * k
				var pts := PackedVector2Array()
				for p in thumb:
					pts.append(p * k + off)
				pts.append(pts[0])
				draw_polyline(pts, Color(1, 1, 1, 0.85), 4.0, true)
			var d := TrackDefs.find(id)
			_text(TrackDefs.display_name(id), Vector2(r.position.x, r.position.y + 180), 20, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, cw)
			var theme_label := str(TrackDefs.THEMES.get(str(d.get("theme", "")), {}).get("label", "Surprise circuit"))
			_text("%s  ·  PB %s" % [theme_label, RaceHud.clock(RaceRecords.best_lap(id))] if not d.is_empty() else theme_label, Vector2(r.position.x, r.position.y + 204), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, cw, 0)
			var n := int(counts.get(i, 0))
			for k2 in range(n):
				draw_circle(Vector2(r.get_center().x - (n - 1) * 9.0 + k2 * 18.0, r.end.y - 22), 6.0, UiTheme.ACCENT_2)
			_text("%d" % (i + 1), r.position + Vector2(10, 26), 16, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)

	func _draw_board(race: Node, sz: Vector2) -> void:
		var list: Array = race.standings()
		var r := Rect2(sz.x * 0.5 - 260, 120, 520, 70 + list.size() * 34)
		draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 0.92), UiTheme.PANEL_EDGE, 12, 1, 0), r)
		_text("%s  ·  %s" % [TrackDefs.display_name(race.track_id), RaceServer.MODE_NAMES.get(race.mode, "")], r.position + Vector2(20, 36), 20, Color.WHITE, true)
		for i in range(list.size()):
			var car: RaceCar = list[i]
			var yy := r.position.y + 70 + i * 34
			_text(RaceHud.ordinal(car.place), Vector2(r.position.x + 20, yy), 18, Color.WHITE, true)
			draw_rect(Rect2(r.position.x + 80, yy - 16, 5, 20), car.color)
			_text(car.pname + ("  BOT" if car.bot else ""), Vector2(r.position.x + 94, yy), 18, Color.WHITE)
			_text("lap %d" % car.lap, Vector2(r.position.x, yy), 16, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 20, 0)
