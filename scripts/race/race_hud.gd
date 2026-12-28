class_name RaceHud
extends CanvasLayer
## Everything on screen in a race, drawn by one full-screen Control (plus a
## few real buttons for the pause menu): place and lap, the race clock with
## lap splits against your best, the minimap, standings with gaps, the item
## slot and its roulette, the speedometer with boost and drift charge,
## countdown lights, callouts (GO, FINAL LAP, WRONG WAY...), the event feed,
## the warm-up banner, results, the track vote and the Time Trial medals.
## Split screen: each local player's pane gets its own HudCanvas (place,
## clock, item, speed, standings, minimap, callouts) and the full-screen one
## keeps only the shared screens (warm-up, lights, results, vote).

const SPEED_KMH := 0.32

var race: Node  # race.gd
var _canvas: HudCanvas
var _pause: Control
var _pause_first: Button
var _pause_trial: Button
var _gp: GamePause
var _heavy: Font
var _bold: Font
var _t := 0.0
var _panes: Array[HudCanvas] = []
var _feed: Array = []
## Results line about the bots of the next quick race (the SkillLadder).
var ladder_text := ""
var _banner := ""
var _banner_color := Color.WHITE
var _banner_until := 0.0
# Screens.
var _results: Array = []
var _standings: Array = []
var _vote_options := PackedStringArray()
var _votes := {}
var _my_vote := -1
var _leave_btn: Button
var _pause_leave: Button
var _vote_thumbs := {}
## Fresh circuits on the vote are generated on a worker (up to ~0.5 s each):
## id -> [task id, {"pts": ...}].
var _thumb_jobs := {}
var _show_board := false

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
	# On the results and vote screens: the way out (in a party, the host's
	# way back to the party view for everyone).
	_leave_btn = Button.new()
	_leave_btn.custom_minimum_size = Vector2(300, 44)
	_leave_btn.focus_mode = Control.FOCUS_NONE
	_leave_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_leave_btn.position = Vector2(-150, -64)
	_leave_btn.visible = false
	_leave_btn.pressed.connect(func() -> void:
		Audio.flat("ui_click", -6.0)
		race.leave_race())
	add_child(_leave_btn)

func blocks_input() -> bool:
	return _pause.visible

## The full-screen canvas draws this player's HUD (solo), or with null only
## the shared screens (split screen).
func attach(lv: RaceLocal) -> void:
	_canvas.lv = lv

## A pane's HUD for one local player (the race puts it in that pane).
func make_pane(lv: RaceLocal) -> HudCanvas:
	var c := HudCanvas.new()
	c.hud = self
	c.lv = lv
	c.pane = true
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panes.append(c)
	return c

func rebuild() -> void:
	_vote_thumbs.clear()

func _exit_tree() -> void:
	for job: Array in _thumb_jobs.values():
		WorkerThreadPool.wait_for_task_completion(int(job[0]))
	_thumb_jobs.clear()

# --- Events from the race ---------------------------------------------------------

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, _t])
	if _feed.size() > 6:
		_feed.pop_front()

func banner(text: String, col: Color, secs := 5.0) -> void:
	_banner = text
	_banner_color = col
	_banner_until = _t + secs

## A callout for every local player.
func big(text: String, col: Color, _sound := true, life := 1.6) -> void:
	for lv: RaceLocal in race.locals:
		lv.big(text, col, _t, life)

## A callout for one local player.
func big_for(lv: RaceLocal, text: String, col: Color, life := 1.6, small := false) -> void:
	lv.big(text, col, _t, life, small)

## "YOU" for the one local player; couch races keep real names.
func who(id: int, pname: String) -> String:
	return "YOU" if race.locals.size() == 1 and race.is_local_id(id) else pname

func hide_screens() -> void:
	_results.clear()
	_vote_options = PackedStringArray()
	ladder_text = ""
	for lv: RaceLocal in race.locals:
		lv.finished_text = ""

func go() -> void:
	big("GO!", UiTheme.HP_GOOD, true, 1.0)

func new_race() -> void:
	hide_screens()
	_my_vote = -1
	# The countdown gantry owns the track title during COUNTDOWN; clear any
	# lingering banner so it never duplicates the gantry or overlaps GO!.
	_banner = ""
	_banner_until = 0.0

func _race_sub() -> String:
	var rounds := int(race.setup.get("rounds", 1))
	if rounds > 1:
		return "CUP RACE %d / %d  ·  %s" % [int(race.setup.get("round", 1)), rounds, _laps_text()]
	return "%s  ·  %s" % [RaceServer.MODE_NAMES.get(race.mode, "Race"), _laps_text()]

## Knockout: when the next car goes out (the host's schedule, from the
## shared race clock).
static func ko_next(t: float) -> float:
	if t < RaceServer.KO_FIRST:
		return RaceServer.KO_FIRST
	return RaceServer.KO_FIRST + (floorf((t - RaceServer.KO_FIRST) / RaceServer.KO_INTERVAL) + 1.0) * RaceServer.KO_INTERVAL

## Knockout: the last car still running, or null when no knockout is due.
static func ko_last(race: Node) -> RaceCar:
	if race.mode != "knockout":
		return null
	var last: RaceCar = null
	var running := 0
	for car: RaceCar in race.standings():
		if car.flags & RaceCar.F_OUT != 0 or car.out:
			continue
		running += 1
		last = car
	return last if running > 1 else null

func _laps_text() -> String:
	if race.mode == "trial":
		return "best lap wins"
	if race.mode == "knockout":
		return "last car out every 15 s"
	return "1 lap" if race.laps == 1 else "%d laps" % race.laps

func phase_changed(_old: int, now: int) -> void:
	if now == RaceServer.Phase.WARMUP:
		banner("WARM-UP", UiTheme.ACCENT_2, 3.0)
	elif now == RaceServer.Phase.COUNTDOWN or now == RaceServer.Phase.RACING:
		_banner = ""
		_banner_until = 0.0

func lap_done(lv: RaceLocal, lap: int, time: float, prev_best: float, pb: bool) -> void:
	lv.last_lap = time
	if prev_best > 0.0:
		lv.split = time - prev_best
		lv.split_until = _t + 3.5
	if race.mode == "trial":
		var m := RaceRecords.medal_for(race.medals, time)
		if m >= 0 and (lv.medal_got < 0 or m < lv.medal_got):
			lv.medal_got = m
			big_for(lv, "%s MEDAL" % RaceRecords.MEDALS[m], RaceRecords.MEDAL_COLORS[m])
	if pb:
		big_for(lv, "NEW BEST LAP", UiTheme.DASH, 1.4)
	elif race.laps > 0 and lap <= race.laps and lap > 1:
		big_for(lv, "LAP %d" % lap, Color.WHITE, 1.1)

## How long the finish plates stay over the track (audit 4: a 4 s YOU WIN!
## covered a third of the road while the rest still raced the grace
## period). The pill under the clock keeps saying it after.
const FINISH_PLATE := 1.6
const FINISH_PLATE_LOSS := 2.2

func finished(lv: RaceLocal, place: int, time: float) -> void:
	var solo: bool = race.locals.size() == 1
	var me := "YOU" if solo else lv.car.pname.to_upper()
	var won: bool = place == 1 and race.mode != "trial"
	lv.finished_text = ("YOU WIN!  ·  %s" % clock(time)) if won and solo else "%s  ·  %s" % [ordinal(place), clock(time)]
	# The finish owns the screen: no lap or best-lap callout piled on top.
	lv.bigs.clear()
	if race.mode == "trial":
		big_for(lv, "FINISHED %s" % ordinal(place), UiTheme.ACCENT_2, FINISH_PLATE_LOSS)
	elif won:
		big_for(lv, "YOU WIN!" if solo else "%s WINS!" % me, UiTheme.ACCENT_2, FINISH_PLATE)
	else:
		big_for(lv, "%s FINISHED %s" % [me, ordinal(place)], Color.WHITE if place > 3 else Color("#d7dde8"), FINISH_PLATE_LOSS)
		var ahead: RaceCar = null
		for c: RaceCar in race.cars.values():
			if c.finished and c != lv.car and c.place == place - 1:
				ahead = c
		if ahead != null and ahead.finish_time > 0.0:
			var gap := maxf(0.0, time - ahead.finish_time)
			big_for(lv, "%.2f s behind %s" % [gap, who(ahead.id, ahead.pname)], Color("#d4d9e2"), FINISH_PLATE_LOSS, true)

func item_rolling(lv: RaceLocal) -> void:
	lv.roll_until = _t + 1.1

func item_rolled(lv: RaceLocal, kind: int) -> void:
	if kind < 0:
		return
	lv.roll_until = maxf(lv.roll_until, _t + 0.6)
	await get_tree().create_timer(maxf(0.0, lv.roll_until - _t)).timeout
	Audio.flat("race_item_get", -4.0)
	lv.item_flash = _t

func item_used(lv: RaceLocal) -> void:
	lv.item_flash = _t

func honk(_car: Node) -> void:
	pass

func show_results(rows: Array, standings: Array) -> void:
	_results = rows
	_standings = standings

func show_votes(options: PackedStringArray, flat: PackedInt64Array) -> void:
	_vote_options = options
	_votes.clear()
	for i in range(0, flat.size() - 1, 2):
		_votes[flat[i]] = flat[i + 1]

func vote(option: int) -> void:
	if _vote_options.is_empty() or option < 0 or option >= _vote_options.size():
		return
	_my_vote = option
	Audio.flat("ui_click", -6.0)
	race.cast_vote(option)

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
	_pause_trial = _pause_button(v, "RESTART LAP", func() -> void:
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
	_pause_leave = _pause_button(v, "LEAVE RACE", func() -> void: race.leave_race())
	_gp = GamePause.attach(self, _pause, toggle_pause, {
		"note": note,
		"online_note": "The race keeps going behind this menu.",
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
	race.paused = _pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _pause.visible and not Pad.using_pad else Input.MOUSE_MODE_HIDDEN
	if _pause.visible:
		_pause_leave.text = Party.leave_label("LEAVE RACE")
		_pause_trial.visible = race.mode == "trial"
		if _gp != null:
			_gp.sync(true)
		_pause.reset_size()
		_pause.position = (_canvas.size - _pause.size) * 0.5
		_pause_first.grab_focus()
	elif _gp != null:
		_gp.sync(false)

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

## The rocket hunting this player's car (its position), or null.
func rocket_on(lv: RaceLocal) -> Variant:
	if lv == null or lv.car == null or race.items == null:
		return null
	var best: Variant = null
	var best_d := INF
	for fid: int in race.items.rockets:
		var rk: Dictionary = race.items.rockets[fid]
		if int(rk.target) != lv.car.id:
			continue
		var d: float = (rk.pos as Vector2).distance_to(lv.car.position)
		if d < best_d:
			best_d = d
			best = rk.pos
	return best

func _process(delta: float) -> void:
	_t += delta
	var after: bool = race.phase == RaceServer.Phase.RESULTS or race.phase == RaceServer.Phase.VOTE
	_leave_btn.visible = after and not _pause.visible
	if _leave_btn.visible:
		_leave_btn.text = Party.leave_label("LEAVE RACE") + "   (Esc: menu)"
		_leave_btn.position = Vector2((_canvas.size.x - _leave_btn.size.x) * 0.5, _canvas.size.y - 64.0)
	for lv: RaceLocal in race.locals:
		# Incoming rocket: a quickening beep (time to fire a shield).
		var rk: Variant = rocket_on(lv)
		if rk != null:
			lv.rocket_beep -= delta
			if lv.rocket_beep <= 0.0:
				var d: float = (rk as Vector2).distance_to(lv.car.position)
				lv.rocket_beep = clampf(d / 1600.0, 0.13, 0.45)   # quickening, never a buzz
				Audio.flat("race_beep_low", -12.0, 0.0, 1.9)
		else:
			lv.rocket_beep = 0.0
		if lv.roll_until > _t:
			lv.roll_tick -= delta
			if lv.roll_tick <= 0.0:
				lv.roll_tick = 0.08
				Audio.flat("race_item_roll", -12.0)
	_canvas.queue_redraw()
	for c: HudCanvas in _panes:
		c.queue_redraw()

## The outline of a vote option; empty for a random pick, and while a fresh
## circuit's shape is still being worked out (thumb_pending()).
func thumb(id: String) -> PackedVector2Array:
	if _vote_thumbs.has(id):
		return _vote_thumbs[id]
	if TrackDefs.generated(id):
		# A fresh circuit on the vote: build it (once, off the main thread).
		if not _thumb_jobs.has(id):
			var out := {}
			var task := WorkerThreadPool.add_task(func() -> void:
				out.pts = _outline(TrackDefs.generate(TrackDefs.seed_of(id), id)), false, "skidline vote thumb")
			_thumb_jobs[id] = [task, out]
		var job: Array = _thumb_jobs[id]
		if not WorkerThreadPool.is_task_completed(int(job[0])):
			return PackedVector2Array()
		WorkerThreadPool.wait_for_task_completion(int(job[0]))
		_thumb_jobs.erase(id)
		_vote_thumbs[id] = job[1].get("pts", PackedVector2Array())
		return _vote_thumbs[id]
	var pts := PackedVector2Array()
	var d := TrackDefs.find(id)
	if id != TrackDefs.RANDOM and not d.is_empty():
		pts = _outline(RaceTrack.from_def(d, false))
	_vote_thumbs[id] = pts
	return pts

func thumb_pending(id: String) -> bool:
	return _thumb_jobs.has(id)

static func _outline(t: RaceTrack) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(0, t.count, 4):
		pts.append(t.pts[i])
	return pts

## The drawing surface.
class HudCanvas extends Control:
	var hud: RaceHud
	## Whose HUD this is (null: the shared full-screen layer in split screen).
	var lv: RaceLocal
	## A split-screen pane: personal parts only, smaller minimap.
	var pane := false
	var _cards: Array[Rect2] = []

	func vote_card_at(p: Vector2) -> int:
		for i in range(_cards.size()):
			if _cards[i].has_point(p):
				return i
		return -1

	func _text(t: String, at: Vector2, size: int, col: Color, heavy := false, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 5) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		if outline > 0:
			draw_string_outline(f, at, t, align, width, size, outline, Color(0, 0, 0, 0.85 * col.a))
		draw_string(f, at, t, align, width, size, col)

	## Lowest y of the clock and its pills, this frame (callouts go below).
	var _clock_bottom := 146.0

	func _panel(r: Rect2, alpha := 0.86) -> void:
		draw_style_box(UiTheme.box(Color(0.05, 0.06, 0.085, alpha), UiTheme.HUD_EDGE, 10, 1, 0), r)

	## A callout on a solid dark plate, centred in [x, x + width]: it reads
	## on snow, sand and night alike. `at_y` is the baseline.
	func _plated(t: String, at_y: float, size: int, col: Color, heavy := true, x := 0.0, width := -1.0) -> void:
		var f: Font = hud._heavy if heavy else hud._bold
		var w := width if width > 0.0 else self.size.x
		var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var pad := maxf(12.0, size * 0.35)
		var plate := Rect2(x + (w - tw) * 0.5 - pad, at_y - size * 0.92, tw + pad * 2.0, size * 1.22)
		draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.88 * col.a), Color(1, 1, 1, 0.1 * col.a), 8, 1, 0), plate)
		_text(t, Vector2(x, at_y), size, col, heavy, HORIZONTAL_ALIGNMENT_CENTER, w, maxi(3, size / 10))

	func _draw() -> void:
		var race: Node = hud.race
		if race == null or race.track == null:
			return
		var sz := size
		_cards.clear()
		var me: RaceCar = lv.car if lv != null else null
		var racing: bool = race.phase == RaceServer.Phase.RACING
		var phase: int = race.phase
		var split: bool = race.is_split()
		if phase in [RaceServer.Phase.WARMUP, RaceServer.Phase.COUNTDOWN, RaceServer.Phase.RACING]:
			if lv != null:
				_draw_place(me)
				_draw_clock(race, me)
				_draw_minimap(race, sz)
				if race.mode != "trial":
					_draw_standings(race)
				if me != null and me.visible:
					_draw_item(me, sz)
					_draw_speed(me, sz)
				if race.mode == "trial":
					_draw_medals(race, sz)
			elif split and race.locals.size() == 3:
				_draw_overview(race, race.pane_rects(4, sz)[3])
		if pane:
			# A coloured edge tells the panes apart at a glance.
			if me != null:
				draw_rect(Rect2(Vector2.ZERO, sz), Color(me.color, 0.8), false, 6.0)
				_text("P%d" % (lv.slot + 1), Vector2(228, 56), 30, me.color, true)
		else:
			if not split:
				_draw_feed(sz)
			if phase == RaceServer.Phase.WARMUP:
				_draw_warmup(race, sz)
			if phase == RaceServer.Phase.COUNTDOWN:
				_draw_lights(race, sz)
		if lv != null:
			if racing and lv.wrong_way > 1.0:
				var a := 0.6 + 0.4 * sin(hud._t * 10.0)
				_plated("WRONG WAY", sz.y * 0.36, 46, Color(UiTheme.ACCENT.lightened(0.1), maxf(a, 0.75)))
			if racing and race.spectating(lv):
				var target: RaceCar = race.cars.get(lv.spectate_id)
				var who := target.pname if target != null else "?"
				var hint := "   ◂ ▸ switch" if not split else ""
				_plated("SPECTATING %s%s" % [who.to_upper(), hint], sz.y - 40, 18, Color("#d4d9e2"), false)
			_draw_rocket_warning(sz)
			# The results and vote panels own the screen.
			if phase != RaceServer.Phase.RESULTS and phase != RaceServer.Phase.VOTE:
				_draw_bigs(sz)
		if pane:
			return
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
		if race.mode == "trial":
			# Alone on the track: the lap you are on, not a place.
			_text("LAP %d" % maxi(1, me.lap if me != null else 1), Vector2(34, 82), 48, Color.WHITE, true)
			_text("TIME TRIAL", Vector2(34, 112), 20, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 4)
			return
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
		if me != null and me.finished and lv.finish > 0.0:
			t = lv.finish
		var main_text := RaceHud.clock(t)
		if race.mode == "trial" and race.phase == RaceServer.Phase.RACING:
			main_text = RaceHud.clock(lv.lap_clock)
		_text(main_text, Vector2(r.position.x, 56), 34, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var what := "LAP" if race.mode == "trial" and race.phase == RaceServer.Phase.RACING else "RACE"
		_text(what, Vector2(r.position.x + 12, 30), 11, UiTheme.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)
		var sub := "BEST %s" % RaceHud.clock(lv.best)
		if lv.last_lap > 0.0:
			sub += "   LAST %s" % RaceHud.clock(lv.last_lap)
		if race.mode == "trial" and race.phase == RaceServer.Phase.RACING:
			sub = "TIME LEFT %s   BEST %s" % [RaceHud.clock(race.phase_left, false), RaceHud.clock(lv.best)]
		elif race.phase == RaceServer.Phase.RACING and race.phase_left > 0.0 and race.mode == "race":
			sub = "RACE ENDS IN %d" % int(ceil(race.phase_left))
		elif race.phase == RaceServer.Phase.RACING and race.mode == "knockout" and RaceHud.ko_last(race) != null:
			sub = "LAST PLACE OUT IN %d" % int(ceil(RaceHud.ko_next(race.race_time) - race.race_time))
		_text(sub, Vector2(r.position.x, 80), 15, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 3)
		# Under the clock: the finish pill, then the lap split (stacked, never
		# one over the other; audit 4).
		var y := 118.0
		if lv.finished_text != "":
			_plated(lv.finished_text, y, 22, UiTheme.ACCENT_2, true, r.position.x, r.size.x)
			y += 38.0
		if lv.split_until > hud._t:
			var s: float = lv.split
			var col := UiTheme.HP_GOOD if s < 0.0 else UiTheme.ACCENT
			_plated("%s%.2f" % ["+" if s >= 0.0 else "", s], y, 26, col.lightened(0.15), true, r.position.x, r.size.x)
			y += 38.0
		_clock_bottom = 146.0 + maxf(0.0, y - 156.0)

	func _draw_minimap(race: Node, sz: Vector2) -> void:
		var box := Rect2(sz.x - 250, 16, 232, 170) if not pane else Rect2(sz.x - 198, 16, 180, 132)
		_draw_map_in(race, box)

	## The field in the empty quarter of a three-player split screen.
	func _draw_overview(race: Node, r: Rect2) -> void:
		draw_rect(r, Color(0.04, 0.05, 0.07, 1.0))
		_text("THE FIELD", r.position + Vector2(24, 44), 24, Color.WHITE, true)
		_draw_map_in(race, Rect2(r.position + Vector2(r.size.x * 0.38, 20), Vector2(r.size.x * 0.6 - 20, r.size.y - 40)))
		var list: Array = race.standings()
		for i in range(mini(list.size(), 8)):
			var car: RaceCar = list[i]
			var yy := r.position.y + 84 + i * 32
			_text("%d" % car.place if car.place > 0 else "-", Vector2(r.position.x + 24, yy), 20, UiTheme.ACCENT_2 if car.place == 1 else Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
			draw_rect(Rect2(r.position.x + 52, yy - 16, 5, 20), car.color)
			var tag := ("P%d " % (car.local_slot + 1)) if car.local_slot >= 0 else ""
			_text(tag + car.pname.substr(0, 11), Vector2(r.position.x + 64, yy), 18, Color.WHITE if car.local_slot >= 0 else Color("#c3c9d4"), false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)

	func _draw_map_in(race: Node, box: Rect2) -> void:
		var t: RaceTrack = race.track
		_panel(box, 0.97)   # nearly solid: bright name tags and cars showed through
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
			var big: bool = car == lv.car if lv != null else car.local_slot >= 0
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
		# Knockout: the car that goes out next, if nothing changes.
		var drop: RaceCar = RaceHud.ko_last(race) if race.phase == RaceServer.Phase.RACING else null
		var y := 140.0
		var leader: RaceCar = list[0]
		var rows := mini(list.size(), 8)
		_panel(Rect2(20, y - 8, 200, rows * 26 + 14), 0.86)
		for i in range(rows):
			var car: RaceCar = list[i]
			var yy := y + i * 26
			var mine: bool = lv != null and car == lv.car
			if car == drop:
				draw_rect(Rect2(24, yy - 2, 192, 24), Color(UiTheme.ACCENT, 0.22 + 0.12 * sin(hud._t * 6.0)))
			elif mine:
				draw_rect(Rect2(24, yy - 2, 192, 24), Color(1, 1, 1, 0.1))
			_text("%d" % car.place if car.place > 0 else "-", Vector2(30, yy + 17), 16, UiTheme.ACCENT_2 if car.place == 1 else Color.WHITE, true, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
			draw_rect(Rect2(52, yy + 3, 5, 16), car.color)
			var name := (hud.who(car.id, car.pname) if mine else car.pname).substr(0, 11)
			_text(name, Vector2(64, yy + 17), 15, Color.WHITE if mine else Color("#d4d9e2"), false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 3)
			var gap := ""
			if car.flags & RaceCar.F_OUT != 0:
				gap = "OUT"
			elif car.finished or car.flags & RaceCar.F_FINISHED != 0:
				gap = "FIN"
			elif car != leader and race.mode != "trial":
				var d: float = leader.dist - car.dist
				gap = "+%.1f" % (d / 480.0) if d < race.track.length else "+%dL" % int(d / race.track.length)
			if car == drop:
				gap = "KO"
			_text(gap, Vector2(24, yy + 17), 14, UiTheme.ACCENT if car == drop else UiTheme.MUTED, car == drop, HORIZONTAL_ALIGNMENT_RIGHT, 188.0, 3)

	func _draw_item(me: RaceCar, sz: Vector2) -> void:
		if not hud.race.setup.get("items", true):
			return
		var r := Rect2(24, sz.y - 146, 100, 100)
		_panel(r)
		var c := r.get_center()
		var rolling: bool = lv.roll_until > hud._t
		var kind := me.item
		if rolling:
			kind = int(hud._t * 14.0) % RaceItems.COUNT
		if kind >= 0:
			var flash := clampf(1.0 - (hud._t - lv.item_flash) * 3.0, 0.0, 1.0)
			if flash > 0.0:
				draw_circle(c, 48.0, Color(1, 1, 1, 0.25 * flash))
			_item_icon(kind, c, 1.0 if not rolling else 0.8)
			if not rolling:
				var name_col: Color = RaceItems.COLORS[kind]
				if name_col.get_luminance() < 0.35:
					name_col = Color("#d7dde8")   # the oil's own colour is near black
				# Light and outlined: it sits on whatever ground is below.
				_plated(RaceItems.NAMES[kind], r.end.y + 24, 15, name_col.lightened(0.4), true, r.position.x - 30, r.size.x + 60)
				if kind == RaceItems.TRIPLE:
					_text("x%d" % me.item_count, r.position + Vector2(70, 26), 16, Color.WHITE, true)
		else:
			_text("ITEM", Vector2(r.position.x, c.y + 6), 14, Color(1, 1, 1, 0.25), true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)
		var key := lv.label("item")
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
		# Drift charge: three segments in the spark colours, the next one
		# filling while you drift; the mini-turbo fires when you let go.
		var lvl := me.st.drift_level
		var pc := [Color("#4ad8ff"), Color("#ffa02a"), Color("#d05cff")]
		var drifting: bool = me.st.drifting
		var levels: Array = CarPhysics.DRIFT_LEVELS
		var bw := 30.0
		var x0 := c.x - bw * 1.5 - 4.0
		var by := c.y + 50.0
		for i in range(3):
			var seg := Rect2(x0 + i * (bw + 4.0), by, bw, 9.0)
			draw_rect(seg, Color(1, 1, 1, 0.14))
			var fill := 0.0
			if lvl > i:
				fill = 1.0
			elif drifting and lvl == i:
				var lo: float = 0.0 if i == 0 else float(levels[i - 1])
				fill = clampf((me.st.drift_time - lo) / (float(levels[i]) - lo), 0.0, 1.0)
			if fill > 0.0:
				draw_rect(Rect2(seg.position, Vector2(bw * fill, 9.0)), Color(pc[i], 1.0 if lvl > i else 0.55))
		var cap := "DRIFT TURBO"
		var cap_col := UiTheme.MUTED
		if lvl > 0 and drifting:
			cap = "LET GO: TURBO %d" % lvl
			cap_col = pc[lvl - 1]
		elif drifting:
			cap = "DRIFTING"
			cap_col = Color.WHITE
		_text(cap, Vector2(c.x - 80, by + 26), 12, cap_col, true, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 3)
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
		var pb_line := "PB %s" % RaceHud.clock(pb)
		if RaceRecords.legacy_lap(race.track_id) > 0.0:
			pb_line += "   OLD %s" % RaceHud.clock(RaceRecords.legacy_lap(race.track_id))
		_text(pb_line, Vector2(r.position.x, r.end.y - 6), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)

	func _draw_feed(sz: Vector2) -> void:
		var y := 360.0
		for e: Array in hud._feed:
			var age: float = hud._t - float(e[2])
			if age > 6.0:
				continue
			var a := clampf((6.0 - age) / 0.35, 0.0, 1.0)   # a quick fade: no ghost text
			# A strip behind each line, so it reads on any ground.
			var tw: float = hud._bold.get_string_size(str(e[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_style_box(UiTheme.box(Color(0.03, 0.04, 0.06, 0.88 * a), Color.TRANSPARENT, 6, 0, 0), Rect2(sz.x - 24 - tw - 10, y - 17, tw + 20, 23))
			_text(str(e[0]), Vector2(0, y), 15, Color(e[1].lightened(0.15), a), false, HORIZONTAL_ALIGNMENT_RIGHT, sz.x - 24, 3)
			y += 25

	func _draw_warmup(race: Node, sz: Vector2) -> void:
		var split: bool = race.is_split()
		var extra: float = (race.locals.size() * 24.0 - 6.0) if split else 0.0
		var w := 720.0 if split else 600.0
		var r := Rect2(sz.x * 0.5 - w * 0.5, sz.y - 150 - extra, w, 120 + extra)
		_panel(r, 0.85)
		var n := int(ceil(race.phase_left))
		_text("WARM-UP  ·  RACE STARTS IN %d" % n, Vector2(r.position.x, r.position.y + 38), 26, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		var y := r.position.y + 70
		if split:
			# One line per player, on their own device.
			for p: RaceLocal in race.locals:
				var col: Color = p.car.color if p.car != null else Color.WHITE
				_text("P%d   %s" % [p.slot + 1, RaceLocal.device_help(p.device).replace("\n", " · ")], Vector2(r.position.x, y), 15, col, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 3)
				y += 24
		else:
			var keys := "RT gas · LT brake · stick steer · RB drift · LB item · Y reset" if Pad.using_pad \
				else "W gas · S brake · A D steer · SPACE drift · E item · R reset · H horn"
			_text(keys, Vector2(r.position.x, y), 16, Color.WHITE, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 3)
			y += 28
		var host_hint := "Press %s to start now" % ("A" if Pad.using_pad else "ENTER") if Net.is_host() else "Waiting for the host"
		_text("Hold DRIFT through corners for a mini-turbo.  " + host_hint, Vector2(r.position.x, y), 14, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 0)

	func _draw_lights(race: Node, sz: Vector2) -> void:
		var left: float = race.phase_left
		var lit := clampi(4 - int(ceil(left)), 0, 3)
		# On the side of the screen the field is not: the cars ahead on the
		# grid lie along your heading from the middle of the screen.
		var up := lv != null and lv.car != null and Vector2.from_angle(lv.car.st.rot).y < 0.0
		var c := Vector2(sz.x * 0.5, sz.y - 230.0 if up else 160.0)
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
		_plated("%s  ·  %s" % [name.to_upper(), hud._race_sub()], c.y + 84, 20, Color.WHITE)
		if left <= 1.25:
			var primed := lv != null and lv.start_boost == 1
			var hint_col := UiTheme.DASH if primed else UiTheme.ACCENT_2
			var hint_txt := "BOOST PRIMED!" if primed else "GAS NOW FOR START BOOST"
			_plated(hint_txt, c.y + 116, 15, hint_col, false)

	## "ROCKET!" over the car's side of the screen, with an arrow toward it.
	func _draw_rocket_warning(sz: Vector2) -> void:
		var rk: Variant = hud.rocket_on(lv)
		if rk == null or not hud.race.racing_now():
			return
		var car: RaceCar = lv.car
		var dir := ((rk as Vector2) - car.position).normalized()
		var flash := 0.55 + 0.45 * sin(hud._t * 16.0)
		var c := Vector2(sz.x * 0.5, sz.y * 0.62)
		var col := Color(UiTheme.ACCENT, flash)
		_plated("ROCKET!", c.y, 30, Color(UiTheme.ACCENT.lightened(0.15), 0.75 + 0.25 * flash))
		# A slim pointer circling the text, on the rocket's side.
		var mid := c + Vector2(0, -12)
		var tip := mid + Vector2(dir.x * 120.0, dir.y * 62.0) + dir * 16.0
		var side := Vector2(-dir.y, dir.x)
		var back := tip - dir * 30.0
		draw_colored_polygon(PackedVector2Array([tip, back + side * 9.0, back + dir * 6.0, back - side * 9.0]), Color(0, 0, 0, 0.7))
		draw_colored_polygon(PackedVector2Array([tip - dir * 3.0, back + side * 7.0 + dir * 2.0, back + dir * 7.0, back - side * 7.0 + dir * 2.0]), UiTheme.ACCENT.lightened(0.15))
		var key := lv.label("item")
		if car.item == RaceItems.SHIELD and key != "":
			_plated("%s  SHIELD UP" % key, c.y + 32, 16, Color(RaceItems.COLORS[RaceItems.SHIELD].lightened(0.2), 0.75 + 0.25 * flash))

	func _draw_bigs(sz: Vector2) -> void:
		# Above your car (it sits mid-screen), under the clock.
		var y := sz.y * 0.27
		for e: Array in lv.bigs:
			var age: float = hud._t - float(e[2])
			var life: float = e[3]
			if age > life:
				continue
			var pop := clampf(age / 0.12, 0.0, 1.0)
			var a := clampf((life - age) / 0.3, 0.0, 1.0)
			var fs := int(lerpf(80.0, 56.0, pop))
			if e.size() > 4 and bool(e[4]):
				fs = 28
			elif str(e[0]) == "YOU WIN!" or str(e[0]).ends_with(" WINS!"):
				fs = int(lerpf(120.0, 92.0, pop) * (1.0 + 0.03 * sin(age * 6.0)))
			# Clear of the clock and the pills under it.
			y = maxf(y, _clock_bottom + fs * 0.92)
			_plated(str(e[0]), y, fs, Color(e[1], a))
			y += fs + 22.0

	func _draw_banner(sz: Vector2) -> void:
		if hud._banner_until <= hud._t or hud._banner == "":
			return
		var a := clampf((hud._banner_until - hud._t) / 0.5, 0.0, 1.0)
		var lines := hud._banner.split("\n")
		var y := sz.y * 0.2
		for i in range(lines.size()):
			var fs := 40 if i == 0 else 20
			_plated(lines[i], y, fs, Color(hud._banner_color if i == 0 else Color("#d4d9e2"), a), i == 0)
			y += 50 if i == 0 else 32

	func _draw_results(race: Node, sz: Vector2) -> void:
		var rows: Array = hud._results
		var cup := int(race.setup.get("rounds", 1)) > 1
		var left_w := 720.0
		var w := left_w + (350.0 if cup else 0.0)
		var h := 180.0 + rows.size() * 40.0 + (24.0 if hud.ladder_text != "" else 0.0)
		var r := Rect2((sz.x - w) * 0.5, maxf(30.0, (sz.y - h) * 0.5), w, h)
		# Opaque: name tags in the world showed through the rows (audit 4).
		draw_style_box(UiTheme.box(Color(0.04, 0.05, 0.07, 1.0), UiTheme.PANEL_EDGE, 16, 1, 0), r)
		var where := TrackDefs.display_name(race.track_id)
		if cup:
			var round := int(race.setup.get("round", 1))
			var rounds := int(race.setup.get("rounds", 1))
			where = ("CUP RACE %d / %d" % [round, rounds] if round < rounds else "CUP FINAL") + "  ·  " + where
		var head := _headline(race, rows)
		var pulse := 1.0 + 0.04 * sin(hud._t * 5.0) if head[2] else 1.0
		_text(str(head[0]), r.position + Vector2(28, 54), int(40 * pulse), head[1], true)
		_text(where, r.position + Vector2(0, 50), 17, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT, w - 28.0, 0)
		_text(str(head[3]), r.position + Vector2(30, 86), 17, Color("#d4d9e2"), false, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0)
		var y := r.position.y + 136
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
			var mine: bool = race.is_local_id(int(row[0]))
			if mine:
				draw_rect(Rect2(r.position.x + 16, yy - 4, left_w - 32.0, 36), Color(1, 1, 1, 0.08))
			var place := int(row[5])
			var pc: Color = [UiTheme.ACCENT_2, Color("#d7dde8"), Color("#d08a4e")][place - 1] if place <= 3 else Color.WHITE
			_text(RaceHud.ordinal(place), Vector2(r.position.x + cols[0], yy + 24), 22, pc, true)
			var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
			draw_rect(Rect2(r.position.x + cols[1] - 12, yy + 4, 5, 24), col)
			_text(hud.who(int(row[0]), str(row[1])) + ("  BOT" if bool(row[4]) else ""), Vector2(r.position.x + cols[1], yy + 24), 20, UiTheme.ACCENT_2 if mine else Color.WHITE, mine)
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
				_text(hud.who(int(srow[0]), str(srow[1])), Vector2(sx + 44, yy + 24), 20, Color.WHITE, false)
				_text("%d" % int(srow[3]), Vector2(sx, yy + 24), 22, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_RIGHT, 310.0)
		var next := "Next race in %d" % int(ceil(race.phase_left))
		if cup and int(race.setup.get("round", 1)) >= int(race.setup.get("rounds", 1)) and not hud._standings.is_empty():
			var champ := hud.who(int(hud._standings[0][0]), str(hud._standings[0][1])).to_upper()
			next = "%s WIN%s THE CUP!   New cup in %d" % [champ, "" if champ == "YOU" else "S", int(ceil(race.phase_left))]
		if hud.ladder_text != "":
			_text(hud.ladder_text, Vector2(r.position.x, r.end.y - 42), 16, UiTheme.ACCENT_2, true, HORIZONTAL_ALIGNMENT_CENTER, w, 0)
		_text(next, Vector2(r.position.x, r.end.y - 16), 16, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, w, 0)

	## [headline, colour, pulse, sub line]: who won, and how close you were.
	func _headline(race: Node, rows: Array) -> Array:
		if race.mode == "trial" or rows.is_empty():
			return ["RESULTS", Color.WHITE, false, ""]
		var solo: bool = race.locals.size() == 1
		var by_place := {}
		var mine: Array = []
		for row: Array in rows:
			by_place[int(row[5])] = row
			if solo and race.is_local_id(int(row[0])):
				mine = row
		var first: Array = by_place.get(1, rows[0])
		var second: Array = by_place.get(2, [])
		var first_name := hud.who(int(first[0]), str(first[1]))
		if not mine.is_empty() and int(mine[5]) == 1:
			var sub := "First across the line."
			if not second.is_empty() and float(second[6]) > 0.0 and float(first[6]) > 0.0:
				sub = "Won by %.2f s over %s." % [float(second[6]) - float(first[6]), str(second[1])]
			elif race.mode == "knockout":
				sub = "Last car standing."
			return ["YOU WIN!", UiTheme.ACCENT_2, true, sub]
		if mine.is_empty():
			return ["%s WINS!" % first_name.to_upper(), UiTheme.ACCENT_2, false, "%s took 1st on %s." % [first_name, TrackDefs.display_name(race.track_id)]]
		var place := int(mine[5])
		var t := float(mine[6])
		var head := "YOU FINISHED %s" % RaceHud.ordinal(place) if t > 0.0 else ("KNOCKED OUT  ·  %s" % RaceHud.ordinal(place) if race.mode == "knockout" else "DID NOT FINISH")
		var ahead: Array = by_place.get(place - 1, [])
		var sub := "%s won." % first_name
		if t > 0.0 and not ahead.is_empty() and float(ahead[6]) > 0.0:
			sub = "%.2f s behind %s in %s." % [t - float(ahead[6]), str(ahead[1]), RaceHud.ordinal(place - 1)]
			if place > 2 and float(first[6]) > 0.0:
				sub += "  %s won, %.2f s ahead." % [first_name, t - float(first[6])]
		return [head, Color("#d7dde8") if place <= 3 else Color.WHITE, false, sub]

	func _draw_vote(race: Node, sz: Vector2) -> void:
		var opts: PackedStringArray = hud._vote_options
		var cw := 250.0
		var ch := 250.0
		var gap := 22.0
		var total := opts.size() * cw + (opts.size() - 1) * gap
		var x0 := (sz.x - total) * 0.5
		var y0 := sz.y * 0.5 - ch * 0.5 + 20
		draw_rect(Rect2(0, y0 - 96, sz.x, ch + 130), Color(0.02, 0.03, 0.05, 0.62))
		_text("VOTE FOR THE NEXT TRACK", Vector2(0, y0 - 40), 32, Color.WHITE, true, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
		_text("1-4, click, or ◂ ▸   ·   %d s" % int(ceil(race.phase_left)), Vector2(0, y0 - 12), 15, Color("#c3c9d4"), false, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 3)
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
			if thumb.is_empty() and hud.thumb_pending(id):
				pass  # its shape is on the way
			elif thumb.is_empty():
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
			var theme_label := str(TrackDefs.THEMES.get(str(d.get("theme", "")), {}).get("label", "Fresh circuit, never raced"))
			var pb_t := RaceRecords.best_lap(id)
			var pb_s := RaceHud.clock(pb_t) if pb_t > 0.0 or RaceRecords.legacy_lap(id) <= 0.0 else "old " + RaceHud.clock(RaceRecords.legacy_lap(id))
			_text("%s  ·  PB %s" % [theme_label, pb_s] if not d.is_empty() else theme_label, Vector2(r.position.x, r.position.y + 204), 13, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER, cw, 0)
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
