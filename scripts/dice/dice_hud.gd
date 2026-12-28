class_name DiceHud
extends Control
## Bluffline's screen: everything drawn over the 3D table.
##   - a plate at every seat: name, dice left, whose turn (with the clock),
##     their last bid this round, and at a reveal the dice under their cup
##   - the bid on the table, big at the top; this round's bids on the left
##   - the dock: your dice, and on your turn the bid picker (count, face,
##     BID / LIAR / SPOT ON), keyboard, pad or mouse
##   - the reveal: the call, the count going up die by die, the verdict
##   - emotes, the feed, the pass-the-pad privacy screen, the pause menu
##     and the podium at the end of a match

var game: DiceGame
var _t := 0.0
var _feed: Array = []  # [text, color, t]
var _emotes := {}  # id -> [i, t]
var _bid_t := 10.0
var _splash: Array = []  # [text, color, t, life]
var _count_n := 0
var _count_q := 0
var _count_t := 10.0
var _verdict := {}
var _verdict_t := 10.0
var _lost := {}  # id -> t
var _results_open := false
var _results_t := 0.0
var _pause_open := false
var _pause_sel := 0
## The volume (Audio.VOLUMES id) whose bar the mouse is dragging, "" when none.
var _vol_drag := ""
var _vol_bars := {}  # id -> Rect2, as drawn
var _hits: Array = []  # [Rect2, Callable]
var _stick := Vector2i.ZERO
var _stick_wait := 0.0
var _turn_t := 0.0
var _round_t := 0.0
var _heavy: Font
var _bold: Font
## Confetti when YOU win the match: [pos, vel, color, spin, size].
var _confetti: Array = []

const PLATE := Vector2(176, 56)
## How far a far-side plate moves out past the rim (a fraction of its height),
## so it sits above its cup, not on it. Tune here.
const PLATE_LIFT := 0.6
## The dock (picker, your dice) from the last frame: near-side plates step
## aside from it.
var _dock_rect := Rect2()
## This frame's seat plates: the bid history stops above any in its column.
var _plate_rects: Array = []
var _trim_logged := false
## The bid history's rect from the last frame: bid bubbles keep off it.
var _hist_rect := Rect2()
## Where this verdict's plate sits (picked clear of cups and dice).
var _verdict_pos := Vector2.INF
var _gp: GamePause
const GOLD := Color("#ffcf4a")
const WILD := Color("#5ad2ff")
const RED := Color("#ff5a4a")
const GREEN := Color("#6ee07a")

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_heavy = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_gp = GamePause.attach(self, self, toggle_pause, {
		"countdown": false,
		"handles_unpause": true,
	})

func rebuild() -> void:
	queue_redraw()

func feed(text: String, col: Color) -> void:
	_feed.append([text, col, 0.0])
	if _feed.size() > 5:
		_feed.pop_front()

func emote(id: int, i: int) -> void:
	_emotes[id] = [i, 0.0]

func phase_changed(_old: int) -> void:
	pass

func round_started(_starter: int) -> void:
	_verdict = {}
	_count_n = 0
	_count_q = 0
	_round_t = 0.0
	_splash.clear()

func turn_changed(_prev: int) -> void:
	_turn_t = 0.0

func bid_made(_id: int, _q: int, _f: int) -> void:
	_bid_t = 0.0

func picker_changed() -> void:
	queue_redraw()

func reveal_started(rv: Dictionary) -> void:
	var liar := int(rv.kind) == DiceRules.Call.LIAR
	_splash = [("LIAR!" if liar else "SPOT ON!"), RED if liar else WILD, 0.0, 1.3]
	_count_n = 0
	_count_q = int(rv.q)
	_verdict = {}

func counted(n: int, q: int) -> void:
	_count_n = n
	_count_q = q
	_count_t = 0.0

func verdict(rv: Dictionary) -> void:
	_verdict = rv
	_verdict_t = 0.0
	_verdict_pos = Vector2.INF

func die_lost(id: int, _out: bool) -> void:
	_lost[id] = 0.0

func show_results() -> void:
	_results_open = true
	_results_t = 0.0
	_confetti.clear()
	if _my_place() == 1:
		var vp := get_viewport_rect().size
		var cols := [GOLD, WILD, RED, GREEN, Color.WHITE, Color("#ff8ad8")]
		for i in range(160):
			var from_left := i % 2 == 0
			var p := Vector2(-10.0 if from_left else vp.x + 10.0, vp.y * randf_range(0.25, 0.75))
			var v := Vector2(randf_range(260.0, 760.0) * (1.0 if from_left else -1.0), randf_range(-760.0, -180.0))
			_confetti.append([p, v, cols[i % cols.size()], randf() * TAU, randf_range(5.0, 10.0), randf_range(-0.4, 0.0)])

## Your place in the results (0 if you are not in them, or pass the pad).
func _my_place() -> int:
	if game == null or game.hotseat():
		return 0
	for row: Array in game.results:
		if game.is_local(int(row[0])):
			return int(row[4]) if game.results.size() > 1 else 0
	return 0

func hide_results() -> void:
	_results_open = false

func toggle_pause() -> void:
	_pause_open = not _pause_open
	_pause_sel = 0
	_vol_drag = ""
	if not _pause_open:
		Settings.save()  # the volumes
	game.paused = _pause_open
	if _gp != null:
		_gp.sync(_pause_open)

# --- Input -----------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _pause_open:
		_pause_input(event)
		return
	var key := event as InputEventKey
	var btn := event as InputEventJoypadButton
	if (key != null and key.pressed and key.physical_keycode == KEY_ESCAPE and not key.echo) or (btn != null and btn.pressed and btn.button_index == JOY_BUTTON_START):
		toggle_pause()
		_handled()
		return
	if game.curtain_for() != 0:
		if _is_accept(event):
			game.peek()
			_handled()
		return
	if _results_open and Party.active() and ((key != null and key.pressed and not key.echo and key.physical_keycode == KEY_BACKSPACE) \
			or (btn != null and btn.pressed and btn.button_index == JOY_BUTTON_B)):
		game.leave_game()  # back to the party view (everyone, from the host)
		_handled()
		return
	if _results_open or game.phase == DiceServer.Phase.WAIT:
		if _is_accept(event):
			game.press_continue()
			_handled()
			return
	if key != null and key.pressed:
		var k := key.physical_keycode
		if k >= KEY_1 and k <= KEY_6 and not key.echo:
			game.send_emote(k - KEY_1)
			_handled()
			return
		match k:
			KEY_UP, KEY_W: _step(1, 0)
			KEY_DOWN, KEY_S: _step(-1, 0)
			KEY_LEFT, KEY_A: _step(0, -1)
			KEY_RIGHT, KEY_D: _step(0, 1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not key.echo:
					game.submit_bid()
			KEY_L, KEY_C:
				if not key.echo:
					game.call_liar(DiceRules.Call.LIAR)
			KEY_E, KEY_X:
				if not key.echo:
					game.call_liar(DiceRules.Call.EXACT)
			_: return
		_handled()
	elif btn != null and btn.pressed:
		match btn.button_index:
			JOY_BUTTON_DPAD_UP: _step(1, 0)
			JOY_BUTTON_DPAD_DOWN: _step(-1, 0)
			JOY_BUTTON_DPAD_LEFT: _step(0, -1)
			JOY_BUTTON_DPAD_RIGHT: _step(0, 1)
			JOY_BUTTON_A: game.submit_bid()
			JOY_BUTTON_Y: game.call_liar(DiceRules.Call.LIAR)
			JOY_BUTTON_X: game.call_liar(DiceRules.Call.EXACT)
			JOY_BUTTON_LEFT_SHOULDER: game.send_emote(0)
			JOY_BUTTON_RIGHT_SHOULDER: game.send_emote(1)
			JOY_BUTTON_LEFT_STICK: game.send_emote(3)
			JOY_BUTTON_RIGHT_STICK: game.send_emote(5)
			JOY_BUTTON_BACK: game.send_emote(2)
			_: return
		_handled()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = (event as InputEventMouseButton).position
		for h: Array in _hits:
			if (h[0] as Rect2).has_point(p):
				(h[1] as Callable).call()
				_handled()
				return

func _step(dq: int, df: int) -> void:
	game.picker_step(dq, df)

func _handled() -> void:
	get_viewport().set_input_as_handled()

static func _is_accept(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	var key := event as InputEventKey
	if key != null and key.pressed and key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		return true
	var btn := event as InputEventJoypadButton
	return btn != null and btn.pressed and btn.button_index == JOY_BUTTON_A

func _pause_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	var btn := event as InputEventJoypadButton
	var up := (key != null and key.pressed and key.physical_keycode in [KEY_UP, KEY_W]) or (btn != null and btn.pressed and btn.button_index == JOY_BUTTON_DPAD_UP)
	var down := (key != null and key.pressed and key.physical_keycode in [KEY_DOWN, KEY_S]) or (btn != null and btn.pressed and btn.button_index == JOY_BUTTON_DPAD_DOWN)
	var back := (key != null and key.pressed and key.physical_keycode == KEY_ESCAPE) or (btn != null and btn.pressed and btn.button_index in [JOY_BUTTON_B, JOY_BUTTON_START])
	var left := (key != null and key.pressed and key.physical_keycode in [KEY_LEFT, KEY_A]) or (btn != null and btn.pressed and btn.button_index == JOY_BUTTON_DPAD_LEFT)
	var right := (key != null and key.pressed and key.physical_keycode in [KEY_RIGHT, KEY_D]) or (btn != null and btn.pressed and btn.button_index == JOY_BUTTON_DPAD_RIGHT)
	var click := event as InputEventMouseButton
	if click != null and not click.pressed:
		_vol_drag = ""
	if event is InputEventMouseMotion and _vol_drag != "":
		_drag_volume((event as InputEventMouseMotion).position.x)
	elif left or right:
		var id: Variant = Audio.VOLUMES.find_key(_pause_items()[_pause_sel])
		if id != null:
			_set_volume(id, Audio.volume(id) + (0.05 if right else -0.05))
	elif up or down:
		_pause_sel = posmod(_pause_sel + (1 if down else -1), _pause_items().size())
		Audio.flat("ui_hover", -14.0)
	elif back:
		toggle_pause()
	elif _is_accept(event):
		_pause_pick(_pause_sel)
	elif click != null and click.pressed:
		for h: Array in _hits:
			if (h[0] as Rect2).has_point(click.position):
				(h[1] as Callable).call()
				break
		if _vol_drag != "":
			_drag_volume(click.position.x)
	else:
		return
	_handled()

func _pause_items() -> Array:
	var items := ["RESUME"]
	if game.server != null and game.phase == DiceServer.Phase.WAIT:
		items.append("START NOW")
	if Party.can_pause_party():
		items.append("RESUME FOR EVERYONE" if Party.is_party_paused() else "PAUSE FOR EVERYONE")
	items.append_array(Audio.VOLUMES.values())
	items.append(Party.leave_label("LEAVE TABLE"))
	return items

func _drag_volume(x: float) -> void:
	var bar: Rect2 = _vol_bars.get(_vol_drag, Rect2())
	if bar.size.x > 0.0:
		_set_volume(_vol_drag, (x - bar.position.x) / bar.size.x)

func _set_volume(id: String, x: float) -> void:
	var v := snappedf(clampf(x, 0.0, 1.0), 0.05)
	if is_equal_approx(v, Audio.volume(id)):
		return
	Audio.set_volume(id, v)
	if id != "music":
		Audio.flat("ui_click", -6.0)

func _pause_pick(i: int) -> void:
	var item: String = _pause_items()[i]
	if Audio.VOLUMES.values().has(item):
		return  # left / right or the mouse set these
	Audio.flat("ui_click", -6.0)
	match item:
		"RESUME": toggle_pause()
		"START NOW":
			toggle_pause()
			game.press_continue()
		"PAUSE FOR EVERYONE":
			Party.set_party_paused(true)
		"RESUME FOR EVERYONE":
			Party.set_party_paused(false)
			if _pause_open:
				toggle_pause()
		_ when i == _pause_items().size() - 1: game.leave_game()

# --- Frame -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if get_tree().paused:
		queue_redraw()
		return
	_t += delta
	_bid_t += delta
	_count_t += delta
	_verdict_t += delta
	_turn_t += delta
	_round_t += delta
	_results_t += delta
	for f: Array in _feed.duplicate():
		f[2] = float(f[2]) + delta
		if float(f[2]) > 6.0:
			_feed.erase(f)
	for id: int in _emotes.keys():
		_emotes[id][1] = float(_emotes[id][1]) + delta
		if float(_emotes[id][1]) > 2.4:
			_emotes.erase(id)
	for id: int in _lost.keys():
		_lost[id] = float(_lost[id]) + delta
		if float(_lost[id]) > 2.0:
			_lost.erase(id)
	for c: Array in _confetti:
		c[5] = float(c[5]) + delta
		if float(c[5]) < 0.0:
			continue
		c[1] = (c[1] as Vector2) * pow(0.35, delta) + Vector2(0, 520.0 * delta)
		c[0] = (c[0] as Vector2) + (c[1] as Vector2) * delta
		c[3] = float(c[3]) + delta * 9.0
	if not _splash.is_empty():
		_splash[2] = float(_splash[2]) + delta
		if float(_splash[2]) > float(_splash[3]):
			_splash.clear()
	_pad_stick(delta)
	queue_redraw()

## The left stick steps the picker too, with a hold repeat.
func _pad_stick(delta: float) -> void:
	var v := Vector2.ZERO
	for joy in Input.get_connected_joypads():
		var s := Vector2(Input.get_joy_axis(joy, JOY_AXIS_LEFT_X), Input.get_joy_axis(joy, JOY_AXIS_LEFT_Y))
		if s.length() > v.length():
			v = s
	var dir := Vector2i.ZERO
	if v.length() > 0.6:
		dir = Vector2i(signi(roundi(v.x)), 0) if absf(v.x) > absf(v.y) else Vector2i(0, signi(roundi(v.y)))
	if dir != _stick:
		_stick = dir
		_stick_wait = 0.32
		if dir != Vector2i.ZERO:
			_stick_go(dir)
	elif dir != Vector2i.ZERO:
		_stick_wait -= delta
		if _stick_wait <= 0.0:
			_stick_wait = 0.09
			_stick_go(dir)

func _stick_go(dir: Vector2i) -> void:
	if _pause_open or game.curtain_for() != 0:
		return
	_step(-dir.y, dir.x)

## Camera3D.unproject_position already answers in canvas units.
func _canvas(p: Vector2) -> Vector2:
	return p

# --- Drawing -------------------------------------------------------------------------------

func _draw() -> void:
	_hits.clear()
	if game == null or game.view == null:
		return
	var vp := get_viewport_rect().size
	# A vignette so the table glows in the dark.
	for i in range(6):
		var w := 70.0 + i * 26.0
		var a := 0.07
		draw_rect(Rect2(0, 0, vp.x, w), Color(0, 0, 0, a))
		draw_rect(Rect2(0, vp.y - w, vp.x, w), Color(0, 0, 0, a))
	if _results_open and not game.results.is_empty():
		_draw_results(vp)
		_draw_feed(vp)
		return
	_draw_plates()
	_draw_bid_banner(vp)
	_draw_history(vp)
	_draw_feed(vp)
	_draw_dock(vp)
	_draw_reveal(vp)
	_draw_emotes()
	_draw_phase(vp)
	var who: int = game.curtain_for()
	if who != 0:
		_draw_curtain(vp, who)
	if _pause_open:
		_draw_pause(vp)

func _text(pos: Vector2, s: String, sz: int, col: Color, font: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 0) -> void:
	var f := font if font != null else _bold
	if outline > 0:
		draw_string_outline(f, pos, s, align, width, sz, outline, Color(0, 0, 0, 0.75 * col.a))
	draw_string(f, pos, s, align, width, sz, col)

func _center_text(c: Vector2, s: String, sz: int, col: Color, font: Font = null, outline := 0) -> void:
	_text(Vector2(c.x - 600, c.y), s, sz, col, font, HORIZONTAL_ALIGNMENT_CENTER, 1200, outline)

func _panel(r: Rect2, bg := Color(0.04, 0.035, 0.03, 0.82), edge := Color(1, 1, 1, 0.1), radius := 10, border := 1) -> void:
	draw_style_box(UiTheme.box(bg, edge, radius, border, 0), r)

func _draw_plates() -> void:
	_plate_rects.clear()
	var rv: Dictionary = game.reveal
	var counted_set := {}
	if not rv.is_empty():
		var order: Array = game.view.count_order()
		for k in range(mini(_count_n, order.size())):
			counted_set["%d:%d" % [int(order[k][0]), int(order[k][1])]] = bool(order[k][2])
	var faces_by := {}
	if not rv.is_empty() and game.view.reveal_time() > DiceRules.LIFT * 0.6:
		for row: Array in rv.dice:
			faces_by[int(row[0])] = row[1]
	var last_bid := {}
	for h: Array in game.history:
		last_bid[int(h[0])] = h
	for s: Dictionary in game.seats:
		var id := int(s.id)
		var c := _canvas(game.view.screen_pos(id, "plate"))
		var is_viewer: bool = id == game.viewer and game.is_local(id)
		if is_viewer and not game.shown_dice().is_empty() and rv.is_empty():
			continue
		var vp := get_viewport_rect().size
		var tc := _canvas(game.view.camera.unproject_position(Vector3.ZERO))
		if c.y < tc.y - 20.0:
			c.y -= PLATE.y * PLATE_LIFT * clampf((tc.y - c.y) / maxf(1.0, tc.y), 0.0, 1.0) * 1.4
		var r := Rect2(c - PLATE * 0.5, PLATE)
		# The reveal's camera push must not shove a plate off the screen.
		r.position = r.position.clamp(Vector2(14, 8), vp - PLATE - Vector2(14, 8))
		# A far-side plate pinned to the top edge can still sit on its cup
		# (the reveal pushes the camera in): then it moves beside the cup.
		if c.y < tc.y - 20.0:
			var cup := _canvas(game.view.screen_pos(id, "cup"))
			var base := _canvas(game.view.screen_pos(id, "cup_base"))
			var hit := r.grow_individual(0, 0, 0, 30)
			if hit.has_point(base):
				cup = base
			if hit.has_point(cup):
				var right := cup.x >= tc.x - 4.0
				r.position.x = cup.x + 34.0 if right else cup.x - 34.0 - PLATE.x
				# Never onto a neighbour's plate (8 seats): stop just short of it.
				for o: Dictionary in game.seats:
					if int(o.id) == id:
						continue
					var oc := _canvas(game.view.screen_pos(int(o.id), "plate"))
					var orr := Rect2(oc - PLATE * 0.5, PLATE)
					if absf(orr.get_center().y - r.get_center().y) > PLATE.y + 30.0:
						continue
					if right and orr.position.x > c.x and r.end.x > orr.position.x - 4.0:
						r.position.x = orr.position.x - 4.0 - PLATE.x
					elif not right and orr.end.x < c.x and r.position.x < orr.end.x + 4.0:
						r.position.x = orr.end.x + 4.0
				r.position = r.position.clamp(Vector2(14, 8), vp - PLATE - Vector2(14, 8))
		# A plate under the bid history (top left, 6+ seats at 720p) steps
		# right of it.
		if _hist_rect.size.x > 0.0 and r.intersects(_hist_rect.grow(4.0)):
			r.position.x = _hist_rect.end.x + 8.0
		# A near-side plate under the picker steps aside (at 8 seats the picker
		# used to hide two names), or above it when there is no room.
		if _dock_rect.size.x > 0.0 and r.intersects(_dock_rect.grow(6.0)):
			if r.get_center().x < _dock_rect.get_center().x:
				r.position.x = _dock_rect.position.x - PLATE.x - 12.0
			else:
				r.position.x = _dock_rect.end.x + 12.0
			if r.position.x < 14.0 or r.end.x > vp.x - 14.0:
				r.position.x = clampf(r.position.x, 14.0, vp.x - PLATE.x - 14.0)
				r.position.y = _dock_rect.position.y - PLATE.y - 8.0
		_plate_rects.append(r)
		var col: Color = s.color
		var out := bool(s.out)
		var on_turn: bool = int(game.turn) == id and game.phase == DiceServer.Phase.BID
		var lost := float(_lost.get(id, -1.0))
		var bg := Color(0.05, 0.045, 0.04, 0.86)
		if on_turn:
			bg = Color(col.darkened(0.55), 0.92)
		if lost >= 0.0:
			bg = bg.lerp(Color(0.6, 0.08, 0.05, 0.95), clampf(1.0 - lost, 0.0, 1.0))
		var edge := Color(col, 0.9) if on_turn else Color(1, 1, 1, 0.12)
		if out:
			bg = Color(0.04, 0.04, 0.045, 0.6)
			edge = Color(1, 1, 1, 0.06)
		var grow := 3.0 * (0.5 + 0.5 * sin(_t * 6.0)) if on_turn else 0.0
		_panel(r.grow(grow), bg, edge, 10, 2 if on_turn else 1)
		draw_rect(Rect2(r.position + Vector2(0, 8), Vector2(5, r.size.y - 16)), Color(col, 0.5 if out else 1.0))
		var nm := "YOU" if _is_you(id) else str(s.name)
		_text(r.position + Vector2(14, 22), nm, 16, Color(1, 1, 1, 0.45) if out else Color.WHITE, _bold, HORIZONTAL_ALIGNMENT_LEFT, PLATE.x - 50)
		if bool(s.bot):
			_text(r.position + Vector2(PLATE.x - 38, 20), "BOT", 13, Color(1, 1, 1, 0.4))
		if int(s.wins) > 0:
			_text(r.position + Vector2(PLATE.x - 38, 46), "★%d" % int(s.wins), 13, GOLD)
		if out:
			_text(r.position + Vector2(14, 45), "OUT  ·  %s" % _place_word(int(s.place)), 13, Color(1, 1, 1, 0.4))
		elif faces_by.has(id):
			var f: PackedInt32Array = faces_by[id]
			for i in range(f.size()):
				var key := "%d:%d" % [id, i]
				var hl := Color(0, 0, 0, 0)
				var alpha := 1.0
				if counted_set.has(key):
					hl = Color(WILD if bool(counted_set[key]) else GOLD, 1.0)
				elif game.view.reveal_time() > DiceRules.LIFT and not DiceRules.matches(f[i], int(rv.f), bool(rv.get("wild", false))):
					alpha = 0.35
				DiceArt.draw_die(self, r.position + Vector2(22 + i * 24, 40), 19, f[i], col, alpha, hl)
		else:
			var start := int(game.rules.get("start", 5))
			for i in range(maxi(start, int(s.count))):
				var have := i < int(s.count)
				var box := Rect2(r.position + Vector2(14 + i * 17, 33), Vector2(13, 13))
				if have:
					draw_style_box(UiTheme.box(Color(DiceArt.IVORY, 0.95), Color(0, 0, 0, 0.3), 3, 1, 0), box)
					draw_circle(box.get_center(), 1.8, DiceArt.PIP)
				else:
					draw_style_box(UiTheme.box(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.18), 3, 1, 0), box)
			_text(r.position + Vector2(18 + maxi(start, int(s.count)) * 17, 45), "%d" % int(s.count), 14, Color(1, 1, 1, 0.75))
		# Their last bid this round, in a bubble above the plate.
		if last_bid.has(id) and rv.is_empty() and not out:
			var h: Array = last_bid[id]
			var top: bool = int(game.bidder) == id
			# Above the plate, or below it when the plate sits at the top edge.
			var by := r.position.y - 34 if r.position.y >= 44 else r.end.y + 4
			var br := Rect2(Vector2(r.get_center().x - 40, by), Vector2(80, 30))
			if br.intersects(_hist_rect.grow(4.0)):
				br.position.y = r.end.y + 4
			_panel(br, Color(0.97, 0.94, 0.86, 0.96) if top else Color(0.2, 0.18, 0.16, 0.85), Color(col, 1.0) if top else Color(0, 0, 0, 0), 8, 2 if top else 0)
			_text(br.position + Vector2(10, 22), "%d ×" % int(h[1]), 18, DiceArt.PIP if top else Color(1, 1, 1, 0.6), _heavy)
			DiceArt.draw_die(self, br.position + Vector2(60, 15), 20, int(h[2]), Color.WHITE, 1.0 if top else 0.6)
		# The clock of the player in turn.
		if on_turn and not bool(s.bot):
			var frac := clampf(float(game.turn_left) / maxf(1.0, float(game.turn_max)), 0.0, 1.0)
			draw_rect(Rect2(r.position + Vector2(10, r.size.y - 6), Vector2((r.size.x - 20) * frac, 3)), GOLD if frac > 0.25 else RED)
		elif on_turn:
			var dots := ".".repeat(1 + int(_t * 3.0) % 3)
			_text(r.position + Vector2(PLATE.x - 40, r.size.y - 6), dots, 18, Color(1, 1, 1, 0.8))

static func _place_word(p: int) -> String:
	return ["", "1st", "2nd", "3rd"][p] if p >= 1 and p <= 3 else "%dth" % p

func _draw_bid_banner(vp: Vector2) -> void:
	var rv: Dictionary = game.reveal
	if not rv.is_empty():
		return
	# The bid sits in the middle of the table, inside the brass ring.
	var c := game.view.camera.unproject_position(Vector3.ZERO)
	if game.bid_q <= 0:
		if game.phase == DiceServer.Phase.BID and game.turn != 0:
			var who := absi(game.turn)
			if game.my_turn() != 0:
				# Never just "<your own generated name> opens": say it is you.
				var pulse := 0.85 + 0.15 * sin(_t * 5.0)
				var top := "YOUR TURN" if not game.hotseat() else "YOUR TURN, %s" % game.name_of(who).to_upper()
				_center_text(c + Vector2(0, -2), top, 28, Color(GOLD, pulse), _heavy, 4)
				_center_text(c + Vector2(0, 26), "open the bidding", 17, Color(1, 1, 1, 0.85), _bold, 3)
			else:
				_center_text(c + Vector2(0, -6), "NO BID YET", 16, Color(1, 1, 1, 0.45), _bold)
				_center_text(c + Vector2(0, 22), "%s opens" % game.name_of(who), 22, Color(game.color_of(who), 0.95), _heavy, 3)
		return
	var pop := 1.0 + 0.25 * maxf(0.0, 1.0 - _bid_t * 4.0)
	var col: Color = game.color_of(game.bidder)
	var wild_on: bool = game.wild() and game.bid_f != 1
	var h := 160.0 if wild_on else 132.0
	var r := Rect2(c.x - 150, c.y - 74, 300, h)
	_panel(r, Color(0.03, 0.06, 0.04, 0.96), Color(col, 0.85), 14, 2)  # solid: the table ring never shows through
	_center_text(Vector2(c.x, r.position.y + 20), ("YOU BID" if _is_you(game.bidder) else "%s BIDS" % game.name_of(game.bidder).to_upper()), 13, Color(col.lightened(0.3), 0.95), _bold)
	_text(Vector2(c.x - 128, c.y + 10), str(game.bid_q), int(58 * pop), Color.WHITE, _heavy, HORIZONTAL_ALIGNMENT_RIGHT, 100, 2)
	_text(Vector2(c.x - 18, c.y), "×", 28, Color(1, 1, 1, 0.6), _heavy)
	DiceArt.draw_die(self, Vector2(c.x + 54, c.y - 12), 52.0 * pop, game.bid_f, Color.WHITE)
	# What a bid means, every time: newcomers read it off the table.
	_center_text(Vector2(c.x, c.y + 36), "at least %d %s under ALL the cups" % [game.bid_q, DiceRules.face_word(game.bid_f, game.bid_q != 1)], 14, Color(1, 1, 1, 0.9), _bold)
	_center_text(Vector2(c.x, c.y + 54), "%d dice in play" % game.total_dice(), 13, Color(1, 1, 1, 0.55))
	if wild_on:
		var pill := Rect2(c.x - 92, c.y + 61, 184, 20)
		_panel(pill, Color(WILD.darkened(0.6), 0.95), Color(WILD, 0.9), 8, 1)
		_center_text(Vector2(c.x, c.y + 76), "1s WILD: every 1 counts as a %d" % game.bid_f, 13, WILD.lightened(0.4), _bold)
	if vp.x < 0:
		pass

func _draw_history(vp: Vector2) -> void:
	var h: Array = game.history
	var top := 46.0
	var x := 18.0
	var hw := _bold.get_string_size("THIS ROUND", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_panel(Rect2(x - 6, top - 30, hw + 16, 24), Color(0.03, 0.025, 0.02, 0.9), Color(1, 1, 1, 0.08), 6, 1)
	_text(Vector2(x + 2, top - 12), "THIS ROUND", 14, Color(1, 1, 1, 0.8))
	if h.is_empty():
		_hist_rect = Rect2(x - 6, top - 30, 140, 62)
		_panel(Rect2(x - 6, top + 2, 140, 30), Color(0.03, 0.025, 0.02, 0.85), Color(0, 0, 0, 0), 6, 0)
		_text(Vector2(x + 4, top + 23), "no bids yet", 15, Color(1, 1, 1, 0.7))
		return
	# Big enough to read across a room: 32 px die faces.
	var limit := get_viewport_rect().size.y
	for pr: Rect2 in _plate_rects:
		if pr.position.x < x + 236 and pr.end.y > top:
			limit = minf(limit, pr.position.y - 6.0)
	var rows := clampi(floori((limit - top + 4.0) / 44.0), 2, 5)
	var shown := h.slice(maxi(0, h.size() - rows))
	_hist_rect = Rect2(x - 6, top - 30, 236, 30 + shown.size() * 44.0)
	if h.size() > rows and not _trim_logged and DiceConfig.shots != "":
		_trim_logged = true
		print("[dice-hud] history shows %d of %d bids: stops above a plate at y %d" % [rows, h.size(), int(limit)])
		game.moment_shot("history", 0.1)
	for i in range(shown.size()):
		var row: Array = shown[i]
		var y := top + i * 44.0
		var newest := i == shown.size() - 1
		var col: Color = game.color_of(int(row[0]))
		_panel(Rect2(x - 6, y, 236, 40), Color(0.05, 0.045, 0.04, 0.94 if newest else 0.86), Color(col, 0.8) if newest else Color(1, 1, 1, 0.06), 8, 2 if newest else 1)
		draw_circle(Vector2(x + 7, y + 20), 6, col)
		_text(Vector2(x + 20, y + 27), _who(int(row[0])), 17, Color(1, 1, 1, 1.0 if newest else 0.75), _bold, HORIZONTAL_ALIGNMENT_LEFT, 104)
		_text(Vector2(x + 128, y + 29), "%d ×" % int(row[1]), 22, Color.WHITE if newest else Color(1, 1, 1, 0.75), _heavy)
		DiceArt.draw_die(self, Vector2(x + 204, y + 20), 32, int(row[2]), Color.WHITE, 1.0 if newest else 0.85)
	if vp.x < 0:
		pass

func _draw_feed(vp: Vector2) -> void:
	# On the podium the top belongs to the headline: the feed sits lower right.
	var y := 24.0 if not _results_open else 236.0
	for f: Array in _feed:
		var a := clampf(6.0 - float(f[2]), 0.0, 1.0)
		var tw := _bold.get_string_size(str(f[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_panel(Rect2(vp.x - 20 - tw - 12, y - 17, tw + 24, 24), Color(0.03, 0.025, 0.02, 0.9 * a), Color(f[1], 0.35 * a), 6, 1)
		_text(Vector2(vp.x - 420, y), str(f[0]), 15, Color(f[1].lightened(0.15), a), _bold, HORIZONTAL_ALIGNMENT_RIGHT, 400)
		y += 28.0

func _draw_dock(vp: Vector2) -> void:
	_dock_rect = Rect2()
	var mine: PackedInt32Array = game.shown_dice()
	var me: int = game.my_turn()
	var cx := vp.x * 0.5
	var face: int = game.pick_f if me != 0 else int(game.bid_f)
	var dock_y := vp.y - 18.0
	var pick_x := cx
	var strip := Rect2()
	if not mine.is_empty() and game.reveal.is_empty():
		var sz := 44.0
		var w := mine.size() * (sz + 10) + 140
		var r := Rect2(cx - w * 0.5, dock_y - sz - 22, w, sz + 22)
		if me != 0:
			# Picking: your dice sit beside the picker, not under it, so the
			# picker (and its rules line) stays low, clear of the dice you
			# spilled by your cup.
			var total := PICK_W + 12.0 + w
			r.position.x = cx - total * 0.5
			pick_x = r.position.x + w + 12.0 + PICK_W * 0.5
			strip = r
		_panel(r, Color(0.05, 0.04, 0.035, 0.85), Color(1, 1, 1, 0.1), 12, 1)
		_text(r.position + Vector2(14, 20), "YOUR", 13, Color(1, 1, 1, 0.6))
		_text(r.position + Vector2(14, 35), "DICE", 13, Color(1, 1, 1, 0.6))
		# Your plate is hidden while your dice are out: the count lives here.
		_text(r.position + Vector2(14, 54), "%d left" % mine.size(), 13, GOLD, _bold)
		var held := 0
		for i in range(mine.size()):
			var m := face > 0 and DiceRules.matches(mine[i], face, game.wild())
			if m:
				held += 1
			var hl := Color(WILD if mine[i] == 1 and face != 1 else GOLD, 0.9) if m else Color(0, 0, 0, 0)
			DiceArt.draw_die(self, r.position + Vector2(84 + i * (sz + 10), r.size.y * 0.5), sz, mine[i], Color.WHITE, 1.0, hl)
		if face > 0:
			_text(r.position + Vector2(r.size.x - 50, 30), "%d" % held, 24, GOLD, _heavy)
			_text(r.position + Vector2(r.size.x - 54, 46), "of %ds" % face, 13, Color(1, 1, 1, 0.55))
		if me == 0:
			dock_y = r.position.y - 10
	elif game.reveal.is_empty() and not game.seat_of(game.viewer).is_empty():
		dock_y -= 66.0  # the viewer's own plate sits at the bottom
	if me != 0:
		_draw_picker(Vector2(pick_x, dock_y), vp)
		if strip.size.x > 0.0:
			_dock_rect = _dock_rect.merge(strip)
	elif game.phase == DiceServer.Phase.BID and game.turn != 0 and game.reveal.is_empty():
		var who := absi(int(game.turn))
		# A local seat with no picker is a pass-the-pad player still behind the
		# curtain (or the test autopilot): nothing has been sent yet.
		var msg := "%s is thinking…" % game.name_of(who)
		if game.is_local(who):
			msg = "%s's turn: take the pad" % game.name_of(who) if game.hotseat() else ""
		if msg != "":
			var mw := _bold.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			_panel(Rect2(cx - mw * 0.5 - 14, dock_y - 30, mw + 28, 34), Color(0.03, 0.025, 0.02, 0.9), Color(game.color_of(who), 0.6), 8, 1)
			_center_text(Vector2(cx, dock_y - 6), msg, 18, Color(game.color_of(who).lightened(0.2), 1.0), _bold)

const PICK_W := 600.0

func _draw_picker(bottom: Vector2, vp: Vector2) -> void:
	var w := PICK_W
	var h := 122.0
	var r := Rect2(bottom.x - w * 0.5, bottom.y - h, w, h)
	_dock_rect = r.grow_individual(0, 34, 0, 0)  # and the hint strip above it
	var glow := 0.5 + 0.5 * sin(_t * 4.0)
	_panel(r, Color(0.06, 0.05, 0.04, 0.94), Color(GOLD, 0.5 + 0.4 * glow), 14, 2)
	_text(r.position + Vector2(16, 20), "YOUR BID", 13, GOLD)
	var total: int = game.total_dice()
	# Count: ▲ number ▼
	var qc := r.position + Vector2(74, 56)
	_arrow(qc + Vector2(0, -30), 0, func() -> void: game.picker_step(1, 0))
	_arrow(qc + Vector2(0, 32), 2, func() -> void: game.picker_step(-1, 0))
	_text(Vector2(qc.x - 60, qc.y + 19), str(game.pick_q), 50, Color.WHITE, _heavy, HORIZONTAL_ALIGNMENT_CENTER, 120, 2)
	_text(qc + Vector2(48, 12), "×", 28, Color(1, 1, 1, 0.55), _heavy)
	# Face: ◀ die ▶
	var fc := r.position + Vector2(218, 56)
	_arrow(fc + Vector2(-48, 0), 3, func() -> void: game.picker_step(0, -1))
	_arrow(fc + Vector2(48, 0), 1, func() -> void: game.picker_step(0, 1))
	DiceArt.draw_die(self, fc, 56, game.pick_f, Color.WHITE)
	var mine: PackedInt32Array = game.dice.get(game.my_turn(), PackedInt32Array())
	var held := DiceRules.count_in(mine, game.pick_f, game.wild())
	_text(Vector2(r.position.x + 16, r.end.y - 11), "you hold %d of them  ·  %d dice in play" % [held, total], 13, Color(1, 1, 1, 0.5), _bold, HORIZONTAL_ALIGNMENT_LEFT, 290)
	# Moves.
	var bx := r.position.x + 310
	var ok := DiceRules.is_raise(game.pick_q, game.pick_f, game.bid_q, game.bid_f, game.wild(), total)
	var can_call: bool = game.bid_q > 0
	var pad := Pad.using_pad
	_move_button(Rect2(bx, r.position.y + 12, 134, 44), "BID", "A" if pad else "ENTER", GOLD, ok, func() -> void: game.submit_bid())
	_move_button(Rect2(bx + 142, r.position.y + 12, 134, 44), "LIAR!", "Y" if pad else "L", RED, can_call, func() -> void: game.call_liar(DiceRules.Call.LIAR))
	if bool(game.rules.get("exact", false)):
		_move_button(Rect2(bx, r.position.y + 64, 276, 36), "SPOT ON", "X" if pad else "E", WILD, can_call, func() -> void: game.call_liar(DiceRules.Call.EXACT))
	else:
		_text(Vector2(bx, r.position.y + 86), "↑↓ how many   ←→ which face", 13, Color(1, 1, 1, 0.45), _bold, HORIZONTAL_ALIGNMENT_CENTER, 276)
	# The clock.
	var frac := clampf(float(game.turn_left) / maxf(1.0, float(game.turn_max)), 0.0, 1.0)
	draw_rect(Rect2(r.position + Vector2(14, r.size.y - 4), Vector2((r.size.x - 28) * frac, 3)), GOLD if frac > 0.25 else RED)
	_text(Vector2(r.position.x + 96, r.position.y + 20), "%ds left" % ceili(float(game.turn_left)), 13, GOLD if frac > 0.25 else RED, _bold)
	# What the choices mean, right where they are made.
	var hint := "Raise: more dice, or as many of a higher face.   LIAR: the last bid is too high."
	if game.bid_q <= 0:
		hint = "You open: how many of one face are under ALL the cups? Count yours, guess the rest."
	elif bool(game.rules.get("exact", false)):
		hint += "   SPOT ON: it is exact."
	var hw := _bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var strip := Rect2(bottom.x - hw * 0.5 - 12, r.position.y - 30, hw + 24, 24)
	_dock_rect = _dock_rect.merge(strip)  # plates step aside from the whole line
	_panel(strip, Color(0.03, 0.025, 0.02, 0.92), Color(1, 1, 1, 0.08), 8, 1)
	_center_text(Vector2(bottom.x, r.position.y - 13), hint, 13, Color(1, 1, 1, 0.85), _bold)
	if vp.x < 0:
		pass

func _arrow(c: Vector2, dir: int, cb: Callable) -> void:
	var pts := PackedVector2Array()
	var s := 11.0
	match dir:
		0: pts = [c + Vector2(-s, s * 0.6), c + Vector2(s, s * 0.6), c + Vector2(0, -s * 0.7)]
		2: pts = [c + Vector2(-s, -s * 0.6), c + Vector2(s, -s * 0.6), c + Vector2(0, s * 0.7)]
		1: pts = [c + Vector2(-s * 0.6, -s), c + Vector2(-s * 0.6, s), c + Vector2(s * 0.7, 0)]
		3: pts = [c + Vector2(s * 0.6, -s), c + Vector2(s * 0.6, s), c + Vector2(-s * 0.7, 0)]
	draw_colored_polygon(pts, Color(1, 1, 1, 0.75))
	_hits.append([Rect2(c - Vector2(18, 18), Vector2(36, 36)), cb])

## The one person at this screen (not pass the pad, where names matter).
func _is_you(id: int) -> bool:
	return game.is_local(id) and not game.hotseat()

func _who(id: int) -> String:
	return "You" if _is_you(id) else game.name_of(id)

## The words of a reveal's verdict: [title, line, sub, kind] (kind: 0 the
## bid holds or spot on, 1 caught or missed). `who` names a seat, "You" for
## the one person at this screen; the sentences turn to "you" with it.
static func verdict_words(rv: Dictionary, who: Callable) -> Array:
	var q := int(rv.q)
	var f := int(rv.f)
	var n := int(rv.count)
	var loser: String = who.call(int(rv.loser))
	var caller: String = who.call(int(rv.caller))
	var bidder: String = who.call(int(rv.bidder))
	var out := bool(rv.out)
	var pays := ("you're OUT" if out else "you lose a die") if loser == "You" else ("is OUT" if out else "loses a die")
	var title := ""
	var sub := ""
	var bad := 0
	if int(rv.kind) == DiceRules.Call.EXACT:
		if n == q:
			title = "SPOT ON!"
			var right := "You were dead right" if caller == "You" else "%s was dead right" % caller
			if int(rv.change) > 0:
				sub = right + (": you win a die back" if caller == "You" else ": wins a die back")
			elif bidder == "You":
				sub = right + (": you're OUT" if out else ": you pay a die")
			else:
				sub = "%s: %s %s" % [right, bidder, "is OUT" if out else "pays a die"]
		else:
			title = "NOT EXACTLY"
			bad = 1
			sub = "%s called SPOT ON, off by %d: %s" % [caller, absi(n - q), pays]
	elif n >= q:
		title = "THE BID HOLDS"
		sub = "%s called LIAR and %s wrong: %s" % [caller, "were" if caller == "You" else "was", pays]
	else:
		title = "CAUGHT BLUFFING"
		bad = 1
		sub = "%s bid too high: %s" % [bidder, pays]
	var fw := DiceRules.face_word(f, n != 1)
	var line := "%d %s on the table: exactly the %d bid" % [n, fw, q]
	if n > q:
		line = "%d %s on the table: more than the %d bid" % [n, fw, q]
	elif n == 0:
		line = "no %s on the table, the bid was %d" % [DiceRules.face_word(f, true), q]
	elif n < q:
		line = "only %d %s on the table, the bid was %d" % [n, fw, q]
	return [title, line, sub, bad]

## The splash under LIAR! / SPOT ON!: who called on whose bid.
static func call_words(rv: Dictionary, who: Callable) -> String:
	var caller: String = who.call(int(rv.caller))
	var bidder: String = who.call(int(rv.bidder))
	var call := "LIAR" if int(rv.kind) == DiceRules.Call.LIAR else "SPOT ON"
	var whose := "your" if bidder == "You" else bidder + "'s"
	return "%s %s %s on %s %s" % [caller, "call" if caller == "You" else "calls", call, whose, DiceRules.bid_text(int(rv.q), int(rv.f))]

func _move_button(r: Rect2, label: String, keys: String, col: Color, enabled: bool, cb: Callable) -> void:
	var a := 1.0 if enabled else 0.3
	_panel(r, Color(col.darkened(0.55), 0.95 * a), Color(col, a), 8, 2)
	var sz := 20 if r.size.y >= 40 else 16
	_text(Vector2(r.position.x + 8, r.position.y + r.size.y * 0.5 + sz * 0.36), label, sz, Color(1, 1, 1, a), _heavy, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 40)
	# The key, as a little cap at the right.
	var kw := _bold.get_string_size(keys, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10
	var kr := Rect2(r.end.x - kw - 8, r.position.y + r.size.y * 0.5 - 9, kw, 18)
	draw_style_box(UiTheme.box(Color(0, 0, 0, 0.35 * a), Color(1, 1, 1, 0.3 * a), 4, 1, 0), kr)
	_text(Vector2(kr.position.x, kr.position.y + 13), keys, 13, Color(1, 1, 1, 0.8 * a), _bold, HORIZONTAL_ALIGNMENT_CENTER, kw)
	if enabled:
		_hits.append([r, cb])

func _draw_reveal(vp: Vector2) -> void:
	var rv: Dictionary = game.reveal
	var tc := game.view.camera.unproject_position(Vector3.ZERO)
	var cx := tc.x
	var cy := tc.y - 10.0
	if not _splash.is_empty():
		var k := float(_splash[2]) / float(_splash[3])
		var sc := 1.0 + 0.6 * maxf(0.0, 1.0 - float(_splash[2]) * 5.0)
		var a := clampf((1.0 - k) * 3.0, 0.0, 1.0)
		_center_text(Vector2(cx, cy + 30), str(_splash[0]), int(96 * sc), Color(_splash[1], a), _heavy, 6)
		if not rv.is_empty():
			var who := call_words(rv, _who)
			var tw := _bold.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
			_panel(Rect2(cx - tw * 0.5 - 14, cy + 54, tw + 28, 30), Color(0, 0, 0, 0.7 * a), Color(1, 1, 1, 0.1 * a), 8, 1)
			_center_text(Vector2(cx, cy + 75), who, 19, Color(1, 1, 1, a), _bold, 3)
	if rv.is_empty():
		return
	var t: float = game.view.reveal_time()
	if t < DiceRules.LIFT:
		return
	var q := int(rv.q)
	var f := int(rv.f)
	var reached := _count_n >= q
	if _verdict.is_empty():
		# The count, die by die.
		var r := Rect2(cx - 120, cy - 58, 240, 124)
		_panel(r, Color(0.04, 0.035, 0.03, 0.8), Color(1, 1, 1, 0.12), 16, 1)
		var pulse := 1.0 + 0.35 * maxf(0.0, 1.0 - _count_t * 5.0)
		_text(Vector2(cx - 130, cy + 22), str(_count_n), int(72 * pulse), GREEN if reached else Color.WHITE, _heavy, HORIZONTAL_ALIGNMENT_CENTER, 190, 3)
		DiceArt.draw_die(self, Vector2(cx + 66, cy - 4), 40, f, Color.WHITE)
		_center_text(Vector2(cx, cy + 50), "the bid: %s" % DiceRules.bid_text(q, f), 15, Color(1, 1, 1, 0.75))
		if bool(rv.get("wild", false)) and f != 1:
			_center_text(Vector2(cx, cy - 40), "1s count as %ds" % f, 13, WILD)
	else:
		var k := clampf(_verdict_t * 4.0, 0.0, 1.0)
		var sc := 1.0 + 0.15 * maxf(0.0, 1.0 - _verdict_t * 4.0)
		var words := verdict_words(rv, _who)
		var title: String = words[0]
		var line: String = words[1]
		var sub: String = words[2]
		var vc := RED if int(words[3]) == 1 else (WILD if int(rv.kind) == DiceRules.Call.EXACT else GREEN)
		# One plate. When it was your call it speaks to you, loud, and the
		# table's verdict moves into its second line (audit 4: two plates
		# said the same thing twice, over the side cups).
		var mine: int = game.my_call_result(rv)
		if mine != 0:
			line = "%s  ·  %s" % [title, line]
			vc = GOLD if mine > 0 else RED
			if mine > 0:
				title = "YOU WIN THE CALL!"
			else:
				title = ("YOU'RE OUT  ·  %s" % _place_word(int(rv.get("place", 0))).to_upper()) if bool(rv.out) else "YOU LOSE A DIE"
		var ts := 34 if mine != 0 else 30
		var tw := maxf(_bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x, _bold.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x)
		tw = maxf(tw, _heavy.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x)
		var vw := clampf(tw + 48.0, 340.0, vp.x - 40.0)
		var vh := 128.0
		if _verdict_t < 0.35 or _verdict_pos == Vector2.INF:
			_verdict_pos = _clear_spot(Vector2(vw, vh), cx, vp, rv)
		var c := _verdict_pos
		var vr := Rect2(c.x - vw * 0.5 * sc, c.y - vh * 0.5 * sc, vw * sc, vh * sc)
		_panel(vr, Color(vc.darkened(0.75), 0.96 * k), Color(vc, k), 14, 3)
		_center_text(Vector2(c.x, vr.position.y + 42 * sc), title, int(ts * sc), Color(vc.lightened(0.3), k), _heavy, 3)
		_center_text(Vector2(c.x, vr.position.y + 74 * sc), line, 15, Color(1, 1, 1, 0.9 * k), _bold)
		_center_text(Vector2(c.x, vr.position.y + 106 * sc), sub, 17, Color(game.color_of(int(rv.loser)).lightened(0.35), k), _bold, 3)
	# Count numbers over the counted dice.
	var order: Array = game.view.count_order()
	for i in range(mini(_count_n, order.size())):
		var o: Array = order[i]
		var p := _canvas(game.view.die_screen(int(o[0]), int(o[1])))
		var fresh := i == _count_n - 1
		var s := 22 if not fresh else int(22 + 14 * maxf(0.0, 1.0 - _count_t * 4.0))
		_text(Vector2(p.x - 40, p.y - 6), str(i + 1), s, WILD if bool(o[2]) else GOLD, _heavy, HORIZONTAL_ALIGNMENT_CENTER, 80, 4)

## Where the verdict plate covers nothing that matters: no cup, no die on
## the felt, no seat plate. Tries the table's centre line from the bottom
## margin up; the spot that covers least wins.
func _clear_spot(size: Vector2, cx: float, vp: Vector2, rv: Dictionary) -> Vector2:
	var keep: Array = _plate_rects.duplicate()
	for st: Dictionary in game.seats:
		var id := int(st.id)
		keep.append(Rect2(_canvas(game.view.screen_pos(id, "cup")) - Vector2(46, 52), Vector2(92, 104)))
		keep.append(Rect2(_canvas(game.view.screen_pos(id, "cup_base")) - Vector2(46, 30), Vector2(92, 60)))
	for row: Array in rv.get("dice", []):
		var faces: PackedInt32Array = row[1]
		for i in range(faces.size()):
			keep.append(Rect2(_canvas(game.view.die_screen(int(row[0]), i)) - Vector2(24, 24), Vector2(48, 48)))
	var x := clampf(cx, size.x * 0.5 + 14.0, vp.x - size.x * 0.5 - 14.0)
	var best := Vector2(x, vp.y * 0.5)
	var least := INF
	var y := vp.y - 12.0 - size.y * 0.5
	while y > size.y * 0.5 + 10.0:
		var r := Rect2(Vector2(x, y) - size * 0.5, size)
		var cover := 0.0
		for o: Rect2 in keep:
			var hit := r.intersection(o)
			cover += hit.get_area()
		if cover < least - 1.0:
			least = cover
			best = Vector2(x, y)
			if cover <= 0.0:
				break
		y -= 8.0
	return best

func _draw_emotes() -> void:
	for id: int in _emotes:
		var e: Array = _emotes[id]
		var t := float(e[1])
		var p := _canvas(game.view.screen_pos(id, "cup"))
		var a := clampf(2.4 - t, 0.0, 1.0) * clampf(t * 8.0, 0.0, 1.0)
		var txt: String = game.EMOTES[int(e[0])]
		var w := _bold.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 24
		var r := Rect2(p.x - w * 0.5, p.y - 44 - t * 12.0, w, 32)
		_panel(r, Color(0.98, 0.96, 0.9, 0.95 * a), Color(game.color_of(id), a), 14, 2)
		draw_colored_polygon(PackedVector2Array([Vector2(p.x - 7, r.end.y), Vector2(p.x + 7, r.end.y), Vector2(p.x, r.end.y + 9)]), Color(0.98, 0.96, 0.9, 0.95 * a))
		_text(Vector2(r.position.x, r.position.y + 23), txt, 18, Color(0.1, 0.08, 0.08, a), _bold, HORIZONTAL_ALIGNMENT_CENTER, w)

func _draw_phase(vp: Vector2) -> void:
	var cx := vp.x * 0.5
	match game.phase:
		DiceServer.Phase.WAIT:
			var r := Rect2(cx - 260, vp.y * 0.42 - 56, 520, 112)
			_panel(r, Color(0.04, 0.035, 0.03, 0.88), Color(GOLD, 0.5), 14, 1)
			var n: int = game.seats.size()
			_center_text(Vector2(cx, r.position.y + 42), "BLUFFLINE", 34, GOLD, _heavy)
			var line := "%d at the table  ·  first roll in %d" % [n, ceili(game.phase_left)] if n >= 2 else "Waiting for a second player…"
			_center_text(Vector2(cx, r.position.y + 72), line, 17, Color.WHITE)
			var rules: Dictionary = game.rules
			var parts := ["%d dice each" % int(rules.get("start", 5))]
			if bool(rules.get("wild", false)):
				parts.append("1s wild")
			if bool(rules.get("exact", false)):
				parts.append("spot on")
			var hint := "  ·  ENTER / A starts now" if game.server != null and n >= 2 else ""
			_center_text(Vector2(cx, r.position.y + 96), "  ·  ".join(parts) + hint, 14, Color(1, 1, 1, 0.55))
		DiceServer.Phase.ROLL:
			# Pops in, holds through most of the shake, then fades (the shake is
			# about 2.4 s at normal speed).
			var rt := _round_t * float(game.rate())
			if rt < 2.2:
				var a := clampf(minf(rt / 0.12, (2.2 - rt) / 0.4), 0.0, 1.0)
				var pop := 1.0 + 0.18 * clampf(1.0 - rt / 0.18, 0.0, 1.0)
				var tc := game.view.camera.unproject_position(Vector3.ZERO)
				var half := Vector2(130, 44) * pop
				_panel(Rect2(tc - half + Vector2(0, -6), half * 2.0), Color(0.03, 0.03, 0.04, 0.82 * a), Color(GOLD, 0.7 * a), 14, 2)
				_center_text(tc + Vector2(0, -16), "ROUND %d" % int(game.round_no), 19, Color(1, 1, 1, 0.92 * a), _bold, 3)
				_center_text(tc + Vector2(0, 22), "SHAKE!", int(38 * pop), Color(GOLD, a), _heavy, 5)
	if float(game.speed) > 1.0 and game.phase != DiceServer.Phase.RESULTS:
		var ft := "▶▶ playing on fast (no humans left with dice)"
		var fw := _bold.get_string_size(ft, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_panel(Rect2(vp.x - 20 - fw - 10, vp.y - 32, fw + 20, 24), Color(0.03, 0.025, 0.02, 0.9), Color(1, 1, 1, 0.08), 6, 1)
		_text(Vector2(vp.x - 300, vp.y - 14), ft, 13, Color(1, 1, 1, 0.8), _bold, HORIZONTAL_ALIGNMENT_RIGHT, 280)
	if game.phase == DiceServer.Phase.BID and game.my_turn() == 0 and game.curtain_for() == 0 and game.is_local(int(game.turn)) == false:
		pass
	# Controls, small, bottom left.
	var hint := "1-6 emotes  ·  ESC menu" if not Pad.using_pad else "LB / RB / BACK emotes  ·  START menu"
	var hw := _bold.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_panel(Rect2(8, vp.y - 30, hw + 16, 24), Color(0.03, 0.025, 0.02, 0.85), Color(0, 0, 0, 0), 6, 0)
	_text(Vector2(16, vp.y - 12), hint, 13, Color(1, 1, 1, 0.6), _bold)

func _draw_curtain(vp: Vector2, who: int) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.02, 0.015, 0.012, 0.96))
	var col: Color = game.color_of(who)
	for i in range(12):
		var x := fmod(i * 140.0 + _t * 12.0, vp.x + 140.0) - 70.0
		draw_line(Vector2(x, 0), Vector2(x - 120, vp.y), Color(col, 0.035), 40.0)
	var cy := vp.y * 0.45
	_center_text(Vector2(vp.x * 0.5, cy - 60), "PASS THE PAD TO", 22, Color(1, 1, 1, 0.6), _bold)
	_center_text(Vector2(vp.x * 0.5, cy + 10), str(game.name_of(who)).to_upper(), 72, col, _heavy, 4)
	var a := 0.6 + 0.4 * sin(_t * 4.0)
	_center_text(Vector2(vp.x * 0.5, cy + 70), "Press A / ENTER to peek at your dice", 22, Color(1, 1, 1, a), _bold)
	var bid := "Bid on the table: %s by %s" % [DiceRules.bid_text(game.bid_q, game.bid_f), game.name_of(game.bidder)] if game.bid_q > 0 else "You open the bidding."
	_center_text(Vector2(vp.x * 0.5, cy + 110), bid, 17, Color(1, 1, 1, 0.5))
	_hits.append([Rect2(Vector2.ZERO, vp), func() -> void: game.peek()])

func _draw_pause(vp: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, 0.6))
	var items := _pause_items()
	var r := Rect2(vp.x * 0.5 - 170, vp.y * 0.5 - 40 - items.size() * 26, 340, 70 + items.size() * 52)
	_panel(r, Color(0.05, 0.045, 0.04, 0.97), Color(GOLD, 0.5), 14, 1)
	_center_text(Vector2(vp.x * 0.5, r.position.y + 40), "PAUSED", 26, GOLD, _heavy)
	_hits.clear()
	for i in range(items.size()):
		var br := Rect2(r.position.x + 30, r.position.y + 60 + i * 52, r.size.x - 60, 42)
		var sel := i == _pause_sel
		_panel(br, Color(GOLD.darkened(0.6), 0.9) if sel else Color(1, 1, 1, 0.04), GOLD if sel else Color(1, 1, 1, 0.1), 8, 2 if sel else 1)
		var idx := i
		var vol: Variant = Audio.VOLUMES.find_key(items[i])
		if vol != null:
			_draw_volume(br, vol)
			_hits.append([br, func() -> void:
				_pause_sel = idx
				_vol_drag = vol])
			continue
		_text(Vector2(br.position.x, br.position.y + 28), items[i], 18, Color.WHITE, _heavy, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)
		_hits.append([br, func() -> void: _pause_pick(idx)])

func _draw_volume(r: Rect2, id: String) -> void:
	var v := Audio.volume(id)
	_text(r.position + Vector2(12, 27), str(Audio.VOLUMES[id]), 15, Color(1, 1, 1, 0.75), _bold)
	_text(r.position + Vector2(r.size.x - 58, 27), "%d%%" % roundi(v * 100.0), 14, Color.WHITE, _bold, HORIZONTAL_ALIGNMENT_RIGHT, 48)
	var bar := Rect2(r.position + Vector2(88, r.size.y * 0.5 - 4), Vector2(r.size.x - 88 - 70, 8))
	_vol_bars[id] = bar
	_panel(bar, Color(0, 0, 0, 0.6), Color(1, 1, 1, 0.15), 4, 1)
	if v > 0.0:
		_panel(Rect2(bar.position, Vector2(bar.size.x * v, bar.size.y)), GOLD, Color.TRANSPARENT, 4, 0)
	draw_circle(Vector2(bar.position.x + bar.size.x * v, bar.get_center().y), 8.0, Color.WHITE)

func _draw_results(vp: Vector2) -> void:
	var k := clampf(_results_t * 2.5, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.02, 0.015, 0.01, 0.86 * k))
	var rows: Array = game.results
	var cx := vp.x * 0.5
	var win: Array = rows[0]
	var wcol: Color = Player.COLORS[clampi(int(win[2]), 0, 7)]
	var mine := _my_place()
	# Confetti behind the words.
	for c: Array in _confetti:
		if float(c[5]) < 0.0:
			continue
		var p: Vector2 = c[0]
		var sz := float(c[4])
		var w := sz * absf(cos(float(c[3])))
		draw_rect(Rect2(p - Vector2(w * 0.5, sz * 0.3), Vector2(maxf(1.5, w), sz * 0.6)), c[2])
	var words := results_words(rows, mine, game.exit_info(), _who)
	if mine == 1:
		# YOU WIN: the loudest thing in the game.
		var pop := 1.0 + 0.5 * clampf(1.0 - _results_t * 3.0, 0.0, 1.0) + 0.03 * sin(_t * 5.0)
		var gw := 520.0 * pop
		# Solid from the first frame: the pop is the animation, not a fade.
		_panel(Rect2(cx - gw * 0.5, 26, gw, 104 * pop), Color(GOLD.darkened(0.8), 1.0), GOLD, 18, 4)
		_center_text(Vector2(cx, 26 + 84 * pop), str(words[0]), int(84 * pop), GOLD.lightened(0.25), _heavy, 6)
		var sub := str(words[1])
		var sw := _bold.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 32.0
		_panel(Rect2(cx - sw * 0.5, 26 + 104 * pop + 8, sw, 32), Color(0.03, 0.025, 0.02, 0.95), Color(GOLD, 0.4), 8, 1)
		_center_text(Vector2(cx, 26 + 104 * pop + 31), sub, 19, Color.WHITE, _bold)
	else:
		_center_text(Vector2(cx, 96), str(words[0]), 58, Color(wcol.lightened(0.2), k), _heavy, 5)
		if mine >= 2:
			# How close it was, and the call that cost it, on its own plate.
			var t1 := str(words[1])
			var t2 := str(words[2])
			var t3 := str(words[3])
			var tw := maxf(_heavy.get_string_size(t1, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x, _bold.get_string_size(t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
			tw = minf(vp.x - 40.0, maxf(tw, _bold.get_string_size(t3, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x) + 48.0)
			var col := GOLD if mine == 2 else Color(1, 1, 1)
			var ph := 70.0 + (24.0 if t3 != "" else 0.0)
			_panel(Rect2(cx - tw * 0.5, 116, tw, ph), Color(0.04, 0.035, 0.03, 0.97), Color(col, 0.7), 12, 2)
			_center_text(Vector2(cx, 148), t1, 26, col, _heavy, 3)
			_center_text(Vector2(cx, 174), t2, 17, Color(1, 1, 1, 0.9), _bold)
			if t3 != "":
				_center_text(Vector2(cx, 198), t3, 16, RED.lightened(0.35), _bold)
		else:
			_center_text(Vector2(cx, 130), str(words[1]), 17, Color(1, 1, 1, 0.7 * k))
	# The podium: 2nd, 1st, 3rd.
	var heights := {1: 190.0, 2: 140.0, 3: 105.0}
	var xs := {1: cx, 2: cx - 200, 3: cx + 200}
	var base := vp.y * 0.78
	for row: Array in rows:
		var place := int(row[4])
		if place > 3:
			continue
		var col: Color = Player.COLORS[clampi(int(row[2]), 0, 7)]
		var hgt: float = heights[place] * clampf(_results_t * 2.0 - (3 - place) * 0.25, 0.0, 1.0)
		var x: float = xs[place]
		var r := Rect2(x - 85, base - hgt, 170, hgt)
		_panel(r, Color(col.darkened(0.5), 0.95), col, 8, 2)
		if hgt > 60:
			_center_text(Vector2(x, r.position.y + 50), str(place), 44, Color(1, 1, 1, 0.9), _heavy)
		var you := _is_you(int(row[0])) and rows.size() > 1
		var calls := int(row[6])
		var bids := int(row[8])
		var stats := "%d right call%s  ·  %d bid%s" % [calls, "" if calls == 1 else "s", bids, "" if bids == 1 else "s"]
		# Two short lines, never wider than the block (they ran into the next one).
		var lift := 18.0 if int(row[7]) > 0 else 0.0
		_center_text(Vector2(x, r.position.y - 40 - lift), "YOU" if you else str(row[1]), 26 if you else 22, GOLD if you else Color.WHITE, _heavy, 3)
		_center_text(Vector2(x, r.position.y - 16 - lift), stats, 13, Color(1, 1, 1, 0.75))
		if int(row[7]) > 0:
			_center_text(Vector2(x, r.position.y - 16), "caught bluffing %d×" % int(row[7]), 13, Color(RED.lightened(0.3), 0.85))
		if int(row[5]) > 0:
			if hgt > 90:
				_center_text(Vector2(x, r.position.y + 80), "★ %d match%s won" % [int(row[5]), "" if int(row[5]) == 1 else "es"], 15, GOLD)
	var y := base + 34
	var rest: Array = []
	for row: Array in rows:
		if int(row[4]) > 3:
			rest.append("%s %s" % [_place_word(int(row[4])), "YOU" if _is_you(int(row[0])) else str(row[1])])
	if not rest.is_empty():
		_center_text(Vector2(cx, y), "   ".join(rest), 15, Color(1, 1, 1, 0.6))
	var left := ceili(float(game.phase_left))
	var foot := ("ENTER / A: rematch now  ·  next match in %d" % left) if game.server != null else ("next match in %d  ·  ENTER / A hides this" % left)
	if Party.active():
		# In a party the podium is where the host takes everyone back.
		var pad := Pad.using_pad
		var br := Rect2(cx - 160, vp.y - 108, 320, 42)
		_move_button(br, Party.leave_label("LEAVE TABLE"), "B" if pad else "BKSP", UiTheme.ACCENT_2, true, func() -> void: game.leave_game())
	_center_text(Vector2(cx, vp.y - 30), foot, 18, Color(GOLD, 0.8 + 0.2 * sin(_t * 3.0)), _bold, 3)

## The podium's headline for the one person at this screen (`mine` is your
## place, 0 for pass the pad or a watcher): [title, line, line2, line3].
## When you lost it says how close you came and which call cost you it:
## `exit` is DiceGame.exit_info(), `who` names a seat ("You" for you).
static func results_words(rows: Array, mine: int, exit := {}, who := Callable()) -> Array:
	var win: Array = rows[0]
	var left_w := int(win[9])
	var dice_w := "%d %s left" % [left_w, "die" if left_w == 1 else "dice"]
	if mine == 1:
		return ["YOU WIN!", "1ST of %d  ·  the last cup with dice under it  ·  %s" % [rows.size(), dice_w], "", ""]
	var title := "%s WINS" % str(win[1]).to_upper()
	if mine < 2:
		return [title, "the last cup with dice under it  ·  %s" % dice_w, "", ""]
	var head := "SO CLOSE!  YOU FINISHED 2ND" if mine == 2 else "YOU FINISHED %s" % _place_word(mine).to_upper()
	var close := ""
	if mine == 2:
		close = "one die from the win: %s had 1 left" % str(win[1]) if left_w == 1 else "%s had %s at the end" % [str(win[1]), dice_w]
	if exit.is_empty() or not who.is_valid():
		if mine >= 3:
			var more := mine - 1
			close = "%d %s outlasted yours" % [more, "cup" if more == 1 else "cups"]
		return [title, head, close, ""]
	var r := int(exit.round)
	var total := int(exit.rounds)
	if mine >= 3:
		var gap := int(exit.above_round) - r
		var above: String = who.call(int(exit.above_id))
		close = "out in round %d of %d  ·  %s, in %s, lasted %s" % [r, total, above, _place_word(mine - 1),
			"just one round more" if gap == 1 else "%d rounds more" % gap]
	return [title, head, close, "lost it on " + lost_it_words(exit.rv, who)]

## The call that put you out, in a few words: "your LIAR on Sal's four 3s:
## there were 4".
static func lost_it_words(rv: Dictionary, who: Callable) -> String:
	var q := int(rv.q)
	var f := int(rv.f)
	var n := int(rv.count)
	var bid := DiceRules.bid_text(q, f)
	var bidder: String = who.call(int(rv.bidder))
	var caller: String = who.call(int(rv.caller))
	var whose := "your" if bidder == "You" else bidder + "'s"
	var there := "there were none" if n == 0 else ("there was 1" if n == 1 else "there were %d" % n)
	if int(rv.kind) == DiceRules.Call.EXACT:
		if caller == "You":
			return "your SPOT ON on %s %s: %s" % [whose, bid, there]
		return "%s's SPOT ON on your %s: exactly %d" % [caller, bid, n]
	if caller == "You":
		return "your LIAR on %s %s: %s" % [whose, bid, there]
	var only := "there were none" if n == 0 else ("there was only 1" if n == 1 else "there were only %d" % n)
	return "your bid of %s: %s" % [bid, only]
