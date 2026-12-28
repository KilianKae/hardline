class_name FrontView
extends Control
## Tactical war-table renderer for Frontline:
## - Rich illuminated tabletop with metallic row trays
## - One click plays a card with nothing to choose; others open AIM MODE, or are
##   dragged onto their target, with the real outcome shown before you commit
## - Flying card animations, Rival Card Reveal showcase, Strike beams,
##   particle bursts, Turn-1 inline Reroll button, and Card/Keyword Inspector.

var game: Node
var _t := 0.0
var _shake := 0.0
var _banner := ""
var _banner_col := FrontArt.GOLD
var _banner_left := 0.0
var _last_story := ""
var _last_story_col := FrontArt.PAPER
var _round_ann := ""
var _round_sub := ""
var _round_ann_left := 0.0
var _log: Array[String] = []

# Juice & VFX queues
var _popups: Array = []       # {pos, text, col, left, dur}
var _projectiles: Array = []  # {from, to, col, t, dur, popup_text, popup_col}
var _beams: Array = []        # {from, to, col, left, dur}
var _rings: Array = []        # {pos, col, left, dur}
var _particles: Array = []    # {pos, vel, col, r, left, dur}
var _flights: Array = []      # {card_id, from, to, t, dur}
var _deaths: Array = []       # {card_id, pos, t, dur}
var _unit_slam: Dictionary = {}  # uid -> float (1..0)
var _unit_pop: Dictionary = {}   # uid -> float (1..0)
var _score_deltas: Array = []    # {is_own, text, col, left, dur}
var _last_my_p := -1
var _last_rv_p := -1
var _last_div_round := -1
var _my_score_pop := 0.0
var _rv_score_pop := 0.0
var _reveal := {}             # {card_id, who, col, result, left}

# Cached hit-test rects & unit positions
var _hand_rects: Array[Rect2] = []
var _rival_tab_rects: Dictionary = {}
var _rival_unit_rects: Array = []
var _own_unit_rects: Array = []
var _unit_pos: Dictionary = {}
var _own_row_rects: Array[Rect2] = [Rect2(), Rect2()]
var _rival_row_rects: Array[Rect2] = [Rect2(), Rect2()]
var _pass_rect := Rect2()
var _confirm_rect := Rect2()
var _hover_hand := -1
var _hover_unit_card := -1
var _hand_lifts: Array[float] = []
var _swap_rect := Rect2()
var _press_hand := -1        # card under a held mouse button
var _press_at := Vector2.ZERO
var _dragging := false
var _mouse := Vector2(-1, -1)
var _later: Array = []       # {left, cb}
var _unit_wait := {}         # uid -> seconds until its card lands

const FLIGHT_TIME := 0.28
const HIT_TIME := 0.24
const DRAG_START := 14.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

## Runs `cb` after `sec`, for effects that land with a projectile.
func later(sec: float, cb: Callable) -> void:
	_later.append({"left": sec, "cb": cb})

func _process(delta: float) -> void:
	_t += delta
	for i in range(_later.size() - 1, -1, -1):
		_later[i].left = float(_later[i].left) - delta
		if float(_later[i].left) <= 0.0:
			var cb: Callable = _later[i].cb
			_later.remove_at(i)
			cb.call()
	for uid in _unit_wait.keys():
		_unit_wait[uid] = float(_unit_wait[uid]) - delta
		if float(_unit_wait[uid]) <= 0.0:
			_unit_wait.erase(uid)
			_unit_slam[uid] = 1.0
			if _unit_pos.has(uid):
				add_ring(_unit_pos[uid], FrontArt.GOLD)
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 26.0)
	if _banner_left > 0.0:
		_banner_left = maxf(0.0, _banner_left - delta)
	if _round_ann_left > 0.0:
		_round_ann_left = maxf(0.0, _round_ann_left - delta)
	if not _reveal.is_empty():
		_reveal.left = float(_reveal.left) - delta
		if float(_reveal.left) <= 0.0:
			_reveal.clear()
	for i in range(_popups.size() - 1, -1, -1):
		var p: Dictionary = _popups[i]
		p.left = float(p.left) - delta
		p.pos = (p.pos as Vector2) + Vector2(0, -32.0 * delta)
		if float(p.left) <= 0.0:
			_popups.remove_at(i)
	for i in range(_projectiles.size() - 1, -1, -1):
		var pr: Dictionary = _projectiles[i]
		pr.t = float(pr.t) + delta
		if float(pr.t) >= float(pr.dur):
			var dst: Vector2 = pr.to
			var pcol: Color = pr.col
			_rings.append({"pos": dst, "col": pcol, "left": 0.48, "dur": 0.48})
			spawn_burst(dst, pcol, 14)
			var ptxt: String = str(pr.popup_text)
			if ptxt != "":
				add_popup(dst + Vector2(0, -28.0), ptxt, pr.popup_col)
			_projectiles.remove_at(i)
	for i in range(_beams.size() - 1, -1, -1):
		var b: Dictionary = _beams[i]
		b.left = float(b.left) - delta
		if float(b.left) <= 0.0:
			_beams.remove_at(i)
	for i in range(_rings.size() - 1, -1, -1):
		var r: Dictionary = _rings[i]
		r.left = float(r.left) - delta
		if float(r.left) <= 0.0:
			_rings.remove_at(i)
	for i in range(_particles.size() - 1, -1, -1):
		var pt: Dictionary = _particles[i]
		pt.left = float(pt.left) - delta
		pt.pos = (pt.pos as Vector2) + (pt.vel as Vector2) * delta
		pt.vel = (pt.vel as Vector2) * (1.0 - minf(1.0, delta * 3.5))
		if float(pt.left) <= 0.0:
			_particles.remove_at(i)
	for i in range(_flights.size() - 1, -1, -1):
		var fl: Dictionary = _flights[i]
		fl.t = float(fl.t) + delta
		if float(fl.t) >= float(fl.dur):
			_flights.remove_at(i)
	for i in range(_deaths.size() - 1, -1, -1):
		var dt: Dictionary = _deaths[i]
		dt.t = float(dt.t) + delta
		if float(dt.t) >= float(dt.dur):
			_deaths.remove_at(i)
	for uid in _unit_slam.keys():
		var v: float = float(_unit_slam[uid]) - delta * 3.4
		if v <= 0.0:
			_unit_slam.erase(uid)
		else:
			_unit_slam[uid] = v
	for uid in _unit_pop.keys():
		var v: float = float(_unit_pop[uid]) - delta * 2.6
		if v <= 0.0:
			_unit_pop.erase(uid)
		else:
			_unit_pop[uid] = v
	if _my_score_pop > 0.0:
		_my_score_pop = maxf(0.0, _my_score_pop - delta * 3.0)
	if _rv_score_pop > 0.0:
		_rv_score_pop = maxf(0.0, _rv_score_pop - delta * 3.0)
	for i in range(_score_deltas.size() - 1, -1, -1):
		var sd: Dictionary = _score_deltas[i]
		sd.left = float(sd.left) - delta
		if float(sd.left) <= 0.0:
			_score_deltas.remove_at(i)
	# Smooth hand-card hover lift animation
	if game != null:
		var hn: int = game.hand.size()
		while _hand_lifts.size() < hn:
			_hand_lifts.append(0.0)
		if _hand_lifts.size() > hn:
			_hand_lifts.resize(hn)
		for i in range(hn):
			var want: float = -18.0 if (i == _hover_hand or (_hover_hand == -1 and i == game.cursor)) else 0.0
			_hand_lifts[i] = lerpf(_hand_lifts[i], want, minf(1.0, delta * 16.0))
	queue_redraw()

func show_banner(text: String, col: Color = FrontArt.GOLD, dur: float = 2.1) -> void:
	_banner = text
	_banner_col = col
	_banner_left = dur

func show_story(text: String, col: Color = FrontArt.PAPER) -> void:
	_last_story = text
	_last_story_col = col

func show_round_announce(title: String, sub: String) -> void:
	_round_ann = title
	_round_sub = sub
	_round_ann_left = 2.0
	_last_story = ""

func show_rival_reveal(card_id: int, who: String, col: Color, result_txt: String = "") -> void:
	_reveal = {"card_id": card_id, "who": who, "col": col, "result": result_txt, "left": 2.6}

func add_flight(card_id: int, from: Vector2, to: Vector2) -> void:
	_flights.append({"card_id": card_id, "from": from, "to": to, "t": 0.0, "dur": FLIGHT_TIME})

func add_projectile(from: Vector2, to: Vector2, col: Color, popup_text: String = "", popup_col: Color = Color.WHITE, dur: float = 0.26) -> void:
	_projectiles.append({
		"from": from, "to": to, "col": col, "t": 0.0, "dur": dur,
		"popup_text": popup_text, "popup_col": popup_col if popup_col != Color.WHITE else col,
	})

func add_death(card_id: int, pos: Vector2) -> void:
	_deaths.append({"card_id": card_id, "pos": pos, "t": 0.0, "dur": 0.65})
	_rings.append({"pos": pos, "col": FrontArt.DMG_COL, "left": 0.55, "dur": 0.55})
	spawn_burst(pos, FrontArt.GOLD, 18)
	spawn_burst(pos, FrontArt.DMG_COL, 12)
	add_popup(pos + Vector2(0, -18.0), "DESTROYED!", FrontArt.GOLD)

func add_unit_slam(uid: int) -> void:
	_unit_wait[uid] = FLIGHT_TIME

func add_unit_pop(uid: int) -> void:
	_unit_pop[uid] = 1.0

func add_log(line: String) -> void:
	_log.append(line)
	if _log.size() > 5:
		_log.remove_at(0)

func add_popup(pos: Vector2, text: String, col: Color) -> void:
	var p := pos
	for existing: Dictionary in _popups:
		var ep: Vector2 = existing.pos
		if p.distance_to(ep) < 34.0:
			p.y -= 26.0
	_popups.append({"pos": p, "text": text, "col": col, "left": 1.35, "dur": 1.35})

func add_beam(from: Vector2, to: Vector2, col: Color) -> void:
	_beams.append({"from": from, "to": to, "col": col, "left": 0.45, "dur": 0.45})
	_rings.append({"pos": to, "col": col, "left": 0.5, "dur": 0.5})
	spawn_burst(to, col, 12)

func add_ring(pos: Vector2, col: Color) -> void:
	_rings.append({"pos": pos, "col": col, "left": 0.5, "dur": 0.5})
	spawn_burst(pos, col, 10)

func spawn_burst(pos: Vector2, col: Color, count: int = 12) -> void:
	for i in range(count):
		var ang := float(i) * TAU / float(count) + randf_range(-0.25, 0.25)
		var spd := randf_range(55.0, 175.0)
		_particles.append({
			"pos": pos, "vel": Vector2(cos(ang), sin(ang)) * spd,
			"col": col.lightened(randf_range(0.0, 0.35)),
			"r": randf_range(2.5, 5.5), "left": randf_range(0.32, 0.6), "dur": 0.6,
		})

func kick(amount: float = 6.0) -> void:
	if Settings.screen_shake:
		_shake = maxf(_shake, amount)

func unit_pos_or_row(uid: int, is_own: bool, row: int) -> Vector2:
	if _unit_pos.has(uid):
		return _unit_pos[uid]
	return row_center(is_own, row)

func row_center(is_own: bool, row: int) -> Vector2:
	var r := _own_row_rects[clampi(row, 0, 1)] if is_own else _rival_row_rects[clampi(row, 0, 1)]
	return r.get_center() if r.size.x > 0 else size * 0.5

func hand_card_center(idx: int) -> Vector2:
	if idx >= 0 and idx < _hand_rects.size():
		return _hand_rects[idx].get_center()
	return Vector2(size.x * 0.5, size.y - 100.0)

func _gui_input(event: InputEvent) -> void:
	if game == null:
		return
	if event is InputEventMouseMotion:
		var mp: Vector2 = event.position
		_mouse = mp
		if _press_hand >= 0 and not _dragging and mp.distance_to(_press_at) > DRAG_START:
			game.begin_drag(_press_hand)
			_dragging = game.aiming
			if not _dragging:
				_press_hand = -1
		if game.aiming:
			var hit := _aim_at(mp)
			if hit >= 0:
				game.aim_idx = hit
		_hover_hand = -1
		_hover_unit_card = -1
		for i in range(_hand_rects.size() - 1, -1, -1):
			if _hand_rects[i].has_point(mp):
				_hover_hand = i
				break
		if _hover_hand == -1:
			for item: Dictionary in _rival_unit_rects:
				if (item.rect as Rect2).has_point(mp):
					_hover_unit_card = int(item.card_id)
					break
			if _hover_unit_card == -1:
				for item: Dictionary in _own_unit_rects:
					if (item.rect as Rect2).has_point(mp):
						_hover_unit_card = int(item.card_id)
						break
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(event.position)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_press_hand = -1
			_dragging = false
			game.cancel_aim()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_press_hand = -1
			_dragging = false
			if game.phase == FrontServer.Phase.PLAY:
				_press_hand = _hand_at(event.position)
				_press_at = event.position
			if _press_hand < 0:
				_handle_click(event.position)

func _hand_at(mp: Vector2) -> int:
	for i in range(_hand_rects.size() - 1, -1, -1):
		if _hand_rects[i].has_point(mp):
			return i
	return -1

func _release(mp: Vector2) -> void:
	var idx := _press_hand
	var dragged := _dragging
	_press_hand = -1
	_dragging = false
	if idx < 0:
		return
	if not dragged:
		game.click_hand_card(idx)
		return
	# A drop on a target aims there. With a single choice, anywhere on the table will do.
	var hit := _aim_at(mp)
	if hit < 0 and game.aim_opts.size() == 1 and mp.y < size.y - 236.0:
		hit = 0
	if hit >= 0:
		game.fire_aim(hit)
	else:
		game.cancel_aim()

## The aim choice under the mouse: a unit first, then its row.
func _aim_at(mp: Vector2) -> int:
	for item: Dictionary in _rival_unit_rects + _own_unit_rects:
		if (item.rect as Rect2).has_point(mp):
			var hit: int = game.aim_index(int(item.seat), int(item.uid), int(item.row))
			if hit >= 0:
				return hit
	for r in range(2):
		if _own_row_rects[r].has_point(mp):
			return game.aim_index(game.my_seat, -1, r)
		if _rival_row_rects[r].has_point(mp):
			return game.aim_index(game.target_seat, -1, r)
	return -1

func _handle_click(mp: Vector2) -> void:
	if game.phase == FrontServer.Phase.WARMUP or game.phase == FrontServer.Phase.ROUND_END or game.phase == FrontServer.Phase.RESULTS:
		if _confirm_rect.has_point(mp) or game.phase == FrontServer.Phase.WARMUP:
			game.send_ready()
		return
	if game.phase != FrontServer.Phase.PLAY:
		return
	if _pass_rect.has_point(mp):
		game.action_pass()
		return
	if _swap_rect.has_point(mp):
		game.reroll_selected()
		return
	for s_idx in _rival_tab_rects.keys():
		if (_rival_tab_rects[s_idx] as Rect2).has_point(mp):
			game.select_rival(int(s_idx))
			return
	if game.aiming:
		var hit := _aim_at(mp)
		if hit >= 0:
			game.fire_aim(hit)
		else:
			game.cancel_aim()

# --- Drawing -----------------------------------------------------------------------------

func _draw() -> void:
	if game == null:
		return
	var s := size
	var off := Vector2(sin(_t * 53.0), cos(_t * 47.0)) * _shake if _shake > 0.0 else Vector2.ZERO
	draw_set_transform(off, 0.0, Vector2.ONE)
	_draw_table_bg(s)

	_hand_rects.clear()
	_rival_tab_rects.clear()
	_rival_unit_rects.clear()
	_own_unit_rects.clear()
	_pass_rect = Rect2()
	_swap_rect = Rect2()
	_confirm_rect = Rect2()

	_draw_top_bar(s)
	if game.phase == FrontServer.Phase.WARMUP:
		_draw_warmup(s)
		return
	_draw_boards(s)
	_draw_turn1_guide(s)
	_draw_coach_strip(s)
	_draw_hand_bar(s)
	_draw_target_arrow()
	_draw_vfx()
	_draw_rival_reveal(s)
	if _round_ann_left > 0.0:
		_draw_round_announce(s)

	if game.phase == FrontServer.Phase.ROUND_END:
		_draw_round_end(s)
	elif game.phase == FrontServer.Phase.RESULTS:
		_draw_results(s)

func _draw_table_bg(s: Vector2) -> void:
	# Painted dark mahogany tavern wood surround
	var wtex := FrontArt.tex_wood()
	if wtex != null:
		draw_texture_rect(wtex, Rect2(-Vector2(20, 20), s + Vector2(40, 40)), false, Color(0.58, 0.52, 0.48))
	else:
		draw_rect(Rect2(-Vector2(20, 20), s + Vector2(40, 40)), FrontArt.WOOD_DARK)
	# Painted carved mahogany & woven emerald baize war-table!
	var table_r := Rect2(4, 52, s.x - 8, s.y - 288)
	var ttex := FrontArt.tex_table()
	if ttex != null:
		draw_texture_rect(ttex, table_r, false)
	else:
		FrontArt.draw_round_rect(self, table_r, FrontArt.WOOD, 18, FrontArt.WOOD_TRIM, 3.0)
		FrontArt.draw_round_rect(self, table_r.grow(-12.0), FrontArt.FELT, 12)

func _draw_top_bar(s: Vector2) -> void:
	var wtex := FrontArt.tex_wood()
	if wtex != null:
		draw_texture_rect_region(wtex, Rect2(0, 0, s.x, 54), Rect2(0, 0, wtex.get_width(), 96), Color(0.52, 0.46, 0.42))
	else:
		draw_rect(Rect2(0, 0, s.x, 54), FrontArt.WOOD_DARK)
	draw_line(Vector2(0, 54), Vector2(s.x, 54), FrontArt.GOLD_DARK, 2.2)
	var font := UiTheme.bold_font()
	var heavy := UiTheme.display_font()
	var mode_txt := "BRAWL" if game.simultaneous else "DUEL"
	draw_string(heavy, Vector2(18, 34), "FRONTLINE", HORIZONTAL_ALIGNMENT_LEFT, 165, 22, FrontArt.GOLD)
	var rd := int(game.state.get("round", 0))
	draw_string(font, Vector2(184, 33), "ROUND %d of %d · %s" % [maxi(1, rd), FrontSim.MAX_ROUNDS, mode_txt],
		HORIZONTAL_ALIGNMENT_LEFT, 190, 14, Color("#e8d9be"))

	# Rival tabs
	var seats_arr: Array = game.state.get("seats", [])
	var rivals: Array = []
	for sd: Dictionary in seats_arr:
		if int(sd.seat) != game.my_seat:
			rivals.append(sd)
	if not rivals.is_empty():
		var tab_x := 390.0
		var tab_w := maxf(200.0, s.x - 585.0)
		var tw := minf(172.0, (tab_w - float(rivals.size() - 1) * 6.0) / float(rivals.size()))
		var ldr := int(game.state.get("leader", -1))
		for i in range(rivals.size()):
			var sd: Dictionary = rivals[i]
			var si := int(sd.seat)
			var r := Rect2(tab_x + i * (tw + 6.0), 7, tw, 40)
			_rival_tab_rects[si] = r
			var active: bool = si == int(game.target_seat)
			var fcol := FrontCards.faction_color(int(sd.faction))
			FrontArt.draw_round_rect(self, r, Color("#2f1c0e") if active else Color("#22140a"), 7,
				FrontArt.GOLD if active else fcol, 2.0 if active else 1.2)
			var nm: String = str(game.seat_name(si))
			if si == ldr and int(sd.power) > 0:
				nm = "★ " + nm
			draw_string(font, r.position + Vector2(8, 16), nm.left(11), HORIZONTAL_ALIGNMENT_LEFT, tw - 48, 12, FrontArt.PAPER)
			draw_string(font, r.position + Vector2(tw - 42, 27), str(int(sd.power)),
				HORIZONTAL_ALIGNMENT_RIGHT, 34, 18, FrontArt.GOLD)
			var st_txt := "PASS" if bool(sd.passed) else ("LOCK" if bool(sd.locked) else ("%d pts · %s" if rivals.size() > 1 else "★%d · %s") % [int(sd.points) if rivals.size() > 1 else int(sd.crowns), _cards(int(sd.hand_count))])
			var st_col := Color("#ff8a80") if bool(sd.passed) else (Color("#80e29f") if bool(sd.locked) else Color("#cfc0a6"))
			draw_string(font, r.position + Vector2(8, 32), st_txt, HORIZONTAL_ALIGNMENT_LEFT, tw - 46, 10, st_col)

	# Timer (hidden when playing solo against bots so players can take their time!)
	var no_timer := bool(game.state.get("no_timer", false))
	if no_timer and game.phase != FrontServer.Phase.WARMUP:
		draw_string(font, Vector2(s.x - 178, 32), "NO TIMER", HORIZONTAL_ALIGNMENT_RIGHT, 82, 13, Color("#9ee6b4"))
	else:
		var t_left := maxf(0.0, game.turn_left if game.phase == FrontServer.Phase.PLAY else game.phase_left)
		var t_col := Color("#ff7675") if t_left <= 4.0 and game.phase == FrontServer.Phase.PLAY else FrontArt.GOLD
		draw_string(heavy, Vector2(s.x - 160, 34), "%ds" % int(ceilf(t_left)), HORIZONTAL_ALIGNMENT_RIGHT, 62, 22, t_col)
	draw_string(font, Vector2(s.x - 90, 32), "ESC MENU", HORIZONTAL_ALIGNMENT_RIGHT, 76, 11, Color("#bfa98a"))

func _cards(n: int) -> String:
	return "1 card" if n == 1 else "%d cards" % n

func _draw_warmup(s: Vector2) -> void:
	var box := Rect2(s.x * 0.5 - 240, s.y * 0.5 - 90, 480, 180)
	FrontArt.draw_round_rect(self, box, FrontArt.WOOD_DARK, 14, FrontArt.GOLD, 2.2)
	var heavy := UiTheme.display_font()
	var font := UiTheme.bold_font()
	draw_string(heavy, box.position + Vector2(0, 56), "DEPLOYING SQUADS…", HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 28, Color.WHITE)
	draw_string(font, box.position + Vector2(0, 96), "Starting in %.1f s · %d seats" % [maxf(0.0, game.phase_left), game.roster.size()],
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 16, Color("#b8c6db"))
	draw_string(font, box.position + Vector2(0, 136), "Press SPACE or click to deal now",
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 13, FrontArt.GOLD)

func _draw_boards(s: Vector2) -> void:
	# Sit dead-flush inside the emerald baize of table_bg.png so carved mahogany & brass rivets frame the whole board!
	var board_x := 90.0
	var board_w := s.x - 180.0
	var top_y := 100.0
	var coach_y := s.y - 278.0
	var avail_h := maxf(240.0, coach_y - top_y - 4.0)
	var mid_h := 46.0
	var row_h := (avail_h - mid_h - 14.0) * 0.25

	var rival_sd: Dictionary = game.seat_state(game.target_seat)
	var my_sd: Dictionary = game.seat_state(game.my_seat)

	_rival_row_rects[1] = Rect2(board_x, top_y, board_w, row_h)
	_rival_row_rects[0] = Rect2(board_x, top_y + row_h + 5.0, board_w, row_h)
	_draw_row(_rival_row_rects[1], rival_sd, 1, false)
	_draw_row(_rival_row_rects[0], rival_sd, 0, false)

	var mid_y := top_y + row_h * 2.0 + 9.0
	_draw_divider(Rect2(board_x, mid_y, board_w, mid_h), my_sd, rival_sd)

	var my_y := mid_y + mid_h + 5.0
	_own_row_rects[0] = Rect2(board_x, my_y, board_w, row_h)
	_own_row_rects[1] = Rect2(board_x, my_y + row_h + 5.0, board_w, row_h)
	_draw_row(_own_row_rects[0], my_sd, 0, true)
	_draw_row(_own_row_rects[1], my_sd, 1, true)

func _draw_row(rect: Rect2, sd: Dictionary, row: int, is_own: bool) -> void:
	var hex := FrontCards.Hex.NONE
	var rp := 0
	var units: Array = []
	var fcol: Color = FrontCards.faction_color(int(sd.get("faction", 0))) if not sd.is_empty() else FrontArt.WOOD_TRIM
	if not sd.is_empty():
		hex = int((sd.hexes as Array)[row])
		rp = int((sd.row_powers as Array)[row])
		units = (sd.rows as Array)[row]

	# Translucent recessed felt zone so the painted woven emerald baize & gold embroidery shine through!
	var bg := Color(0.02, 0.11, 0.08, 0.24) if is_own else Color(0.02, 0.08, 0.09, 0.26)
	var bcol := Color(0.92, 0.78, 0.42, 0.34) if is_own else Color(0.55, 0.78, 0.96, 0.28)
	var bw := 1.4
	if hex != FrontCards.Hex.NONE:
		var hc: Color = FrontCards.HEX_COLORS[hex]
		bg = Color(hc.r, hc.g, hc.b, 0.22)
		bcol = hc
		bw = 2.2

	var focus_idx: int = _hover_hand if _hover_hand >= 0 else (int(game.cursor) if game.aiming else -1)
	var opt: Dictionary = game.shown_option(focus_idx) if game.can_act() and focus_idx >= 0 else {}
	var row_seat: int = int(game.my_seat) if is_own else int(game.target_seat)
	var aim_ok: bool = game.aim_index(row_seat, -1, row) >= 0
	var shown: bool = not opt.is_empty() and _option_row(focus_idx, opt) == [row_seat, row]
	if shown:
		bcol = FrontArt.GOLD if is_own else Color("#ff8a80")
		bw = 3.0
	elif aim_ok:
		bcol = (FrontArt.GOLD if is_own else Color("#ff6b6b")).lerp(Color.WHITE, 0.15 + 0.15 * sin(_t * 7.0))
		bw = 2.0

	FrontArt.draw_round_rect(self, rect, bg, 10, bcol, bw)
	# Animated weather atmosphere particles when row has an enchantment
	if hex != FrontCards.Hex.NONE:
		_draw_row_weather(rect, hex)
	# Side ownership color strip on left edge
	draw_rect(Rect2(rect.position + Vector2(3, 8), Vector2(4, rect.size.y - 16)), FrontArt.GOLD if is_own else FrontArt.ENERGY_LIGHT)

	var font := UiTheme.bold_font()
	var side_lbl := "YOUR " if is_own else "ENEMY "
	var row_lbl := "FRONT ROW" if row == 0 else "BACK ROW"
	draw_string(font, rect.position + Vector2(16, 18), side_lbl + row_lbl, HORIZONTAL_ALIGNMENT_LEFT, 160, 11,
		FrontArt.GOLD if is_own else Color("#a9d6ff"))
	if hex != FrontCards.Hex.NONE:
		var hx_text := "★ %s — %s" % [FrontCards.HEX_NAMES[hex], FrontCards.HEX_DESCS[hex]]
		draw_string(font, rect.position + Vector2(150, 18), hx_text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 180, 11, FrontArt.GOLD)

	# Row power badge
	var pill := Rect2(rect.position + Vector2(16, rect.size.y - 34), Vector2(54, 26))
	FrontArt.draw_round_rect(self, pill, Color("#0a291f"), 6, FrontArt.GOLD if is_own else FrontArt.ENERGY_LIGHT, 1.5)
	draw_string(font, pill.position + Vector2(0, 19), str(rp), HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, 16, FrontArt.PAPER)

	if units.is_empty():
		if aim_ok:
			var hint := "CLICK TO CAST HERE" if is_own else "CLICK TO CAST ON THIS ROW"
			draw_string(font, rect.position + Vector2(0, rect.size.y * 0.5 + 5), hint,
				HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 13, bcol)
		elif shown:
			draw_string(font, rect.position + Vector2(0, rect.size.y * 0.5 + 5), "PLAYS HERE",
				HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12.5, bcol)
		return

	var sc := clampf((rect.size.y - 12.0) / FrontArt.TOKEN_H, 0.66, 1.0)
	var uw := FrontArt.TOKEN_W * sc
	var gap := 10.0 * sc
	var max_w := rect.size.x - 165.0
	if float(units.size()) * (uw + gap) > max_w:
		gap = maxf(-uw * 0.18, (max_w - float(units.size()) * uw) / maxf(1.0, float(units.size() - 1)))
	var total_w := float(units.size()) * uw + float(maxi(0, units.size() - 1)) * gap
	var start_x := rect.position.x + 125.0 + maxf(0.0, (max_w - total_w) * 0.5) + uw * 0.5
	var cy := rect.get_center().y
	var tags: Dictionary = game.forecast(focus_idx, opt).get("tags", {}) if not opt.is_empty() else {}
	for i in range(units.size()):
		var u: Dictionary = units[i]
		var cx := start_x + float(i) * (uw + gap)
		var pos := Vector2(cx, cy)
		var uid := int(u.uid)
		_unit_pos[uid] = pos
		if _unit_wait.has(uid):
			continue  # its card is still in the air
		var ur := Rect2(Vector2(cx - uw * 0.5, cy - FrontArt.TOKEN_H * sc * 0.5), Vector2(uw, FrontArt.TOKEN_H * sc))
		var is_hov := ur.has_point(_mouse)
		var can_aim: bool = game.aim_index(row_seat, uid, row) >= 0
		var aimed: bool = not opt.is_empty() and int(opt.uid) == uid
		var tag: Dictionary = tags.get(uid, {})
		if tag.is_empty() and aimed:
			tag = {"tag": "TARGET", "col": FrontArt.GOLD}
		var ptag := str(tag.get("tag", ""))
		var pcol: Color = tag.get("col", FrontArt.MARK_COL)
		var slam: float = float(_unit_slam.get(uid, 0.0))
		var pop: float = float(_unit_pop.get(uid, 0.0))
		var draw_sc := sc * (1.0 + slam * 0.28)
		if slam > 0.05:
			draw_circle(pos + Vector2(0, 4.0), FrontArt.TOKEN_W * sc * (0.55 + (1.0 - slam) * 0.35), Color(1.0, 0.9, 0.55, slam * 0.22))
		FrontArt.draw_unit_token(self, u, pos, draw_sc, aimed or can_aim or ptag != "", is_hov, ptag, pcol, pop)
		if is_own:
			_own_unit_rects.append({"rect": ur, "seat": game.my_seat, "uid": uid, "row": row, "card_id": int(u.id)})
		else:
			_rival_unit_rects.append({"rect": ur, "seat": game.target_seat, "uid": uid, "row": row, "card_id": int(u.id)})

func _draw_divider(rect: Rect2, my_sd: Dictionary, rival_sd: Dictionary) -> void:
	var wtex := FrontArt.tex_wood()
	if wtex != null:
		draw_texture_rect_region(wtex, rect, Rect2(0, 120, wtex.get_width(), 96), Color(0.45, 0.38, 0.34, 0.95))
		FrontArt.draw_round_rect(self, rect, Color.TRANSPARENT, 8, FrontArt.GOLD_DARK, 2.0)
	else:
		FrontArt.draw_round_rect(self, rect, Color("#24150b"), 10, FrontArt.WOOD_TRIM, 1.8)
	var heavy := UiTheme.display_font()
	var font := UiTheme.bold_font()
	var my_p := int(my_sd.get("power", 0))
	var rv_p := int(rival_sd.get("power", 0))
	var my_col := FrontCards.faction_color(int(my_sd.get("faction", 0)))
	var rv_col := FrontCards.faction_color(int(rival_sd.get("faction", 1)))
	var brawl: bool = game.seat_ids.size() > 2
	var my_cr := int(my_sd.get("crowns", 0))
	var rv_cr := int(rival_sd.get("crowns", 0))
	var cur_rd := int(game.state.get("round", 0))
	if _last_div_round != cur_rd:
		_last_div_round = cur_rd
		_last_my_p = my_p
		_last_rv_p = rv_p
	else:
		if _last_my_p >= 0 and my_p != _last_my_p:
			var dm := my_p - _last_my_p
			_my_score_pop = 1.0
			_score_deltas.append({"is_own": true, "text": "%+d" % dm, "col": Color("#80e29f") if dm > 0 else FrontArt.DMG_COL, "left": 1.25, "dur": 1.25})
		if _last_rv_p >= 0 and rv_p != _last_rv_p:
			var dr := rv_p - _last_rv_p
			_rv_score_pop = 1.0
			_score_deltas.append({"is_own": false, "text": "%+d" % dr, "col": Color("#80e29f") if dr > 0 else FrontArt.DMG_COL, "left": 1.25, "dur": 1.25})
		_last_my_p = my_p
		_last_rv_p = rv_p

	# Tug-of-war progress bar
	var total := maxi(1, my_p + rv_p)
	var frac := 0.5 if (my_p == 0 and rv_p == 0) else float(my_p) / float(total)
	var bar_r := Rect2(rect.position.x + 10, rect.position.y + 5, rect.size.x - 20, 6)
	draw_rect(bar_r, rv_col)
	draw_rect(Rect2(bar_r.position, Vector2(bar_r.size.x * frac, bar_r.size.y)), my_col)

	# Left: Your Power (+ live hover projection!) & Round Crowns
	# A full table plays for points by place, a duel for two crowns.
	var my_stars := "%s · %d pts" % [_ordinal(game.round_place()), int(my_sd.get("points", 0))] if brawl \
		else "★".repeat(my_cr) + "☆".repeat(maxi(0, 2 - my_cr))
	var focus: int = int(game.cursor) if game.aiming else _hover_hand
	var plan: Dictionary = {}
	if game.can_act() and focus >= 0:
		plan = game.forecast(focus, game.shown_option(focus))
	var delta_p := int(plan.get("me", 0))
	var delta_r := int(plan.get("rival", 0))
	var my_fsize := int(round(23.0 + _my_score_pop * 5.0))
	if delta_p != 0:
		draw_string(heavy, rect.position + Vector2(16, 36), "YOU  %d → %d" % [my_p, my_p + delta_p], HORIZONTAL_ALIGNMENT_LEFT, 210, 22, FrontArt.GOLD)
		draw_string(font, rect.position + Vector2(226, 34), my_stars, HORIZONTAL_ALIGNMENT_LEFT, 120, 14, FrontArt.GOLD)
	else:
		draw_string(heavy, rect.position + Vector2(16, 36), "YOU  %d" % my_p, HORIZONTAL_ALIGNMENT_LEFT, 145, my_fsize, FrontArt.PAPER.lerp(FrontArt.GOLD, _my_score_pop * 0.6))
		draw_string(font, rect.position + Vector2(164, 34), my_stars + ("  PASSED" if bool(my_sd.get("passed", false)) else ("  LOCKED" if bool(my_sd.get("locked", false)) else "")),
			HORIZONTAL_ALIGNMENT_LEFT, 160, 14, FrontArt.GOLD)

	if _banner_left > 0.0:
		var a := clampf(_banner_left / 0.35, 0.0, 1.0)
		draw_string(font, rect.position + Vector2(0, 35), _banner,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 14.5, FrontArt.GOLD * Color(1, 1, 1, a))
	elif _last_story != "":
		draw_string(font, rect.position + Vector2(280, 34), _last_story,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 560, 13, _last_story_col)
	else:
		var diff := my_p - rv_p
		var status_txt := "WINNING ROUND (+%d)" % diff if diff > 0 else ("BEHIND (%d)" % diff if diff < 0 else "TIED — HIGHER POWER WINS ROUND")
		var status_col := Color("#80e29f") if diff > 0 else (Color("#ff8a80") if diff < 0 else Color("#e8d9be"))
		draw_string(font, rect.position + Vector2(0, 35), status_txt, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 14, status_col)

	var rv_name: String = str(game.seat_name(game.target_seat)).left(10).to_upper()
	var rv_stars := "%d pts" % int(rival_sd.get("points", 0)) if brawl else "★".repeat(rv_cr) + "☆".repeat(maxi(0, 2 - rv_cr))
	var rv_txt := "%s  %d" % [rv_name, rv_p]
	if delta_r != 0:
		rv_txt = "%d → %d" % [rv_p, rv_p + delta_r]
	var rv_fsize := int(round(21.0 + _rv_score_pop * 5.0))
	draw_string(heavy, rect.position + Vector2(rect.size.x - 195, 36), rv_txt,
		HORIZONTAL_ALIGNMENT_RIGHT, 180, rv_fsize, FrontArt.GOLD if delta_r != 0 else FrontArt.PAPER.lerp(FrontArt.GOLD, _rv_score_pop * 0.6))
	draw_string(font, rect.position + Vector2(rect.size.x - 265, 34), rv_stars,
		HORIZONTAL_ALIGNMENT_RIGHT, 62, 14, FrontArt.GOLD)

	# Animated score delta pills floating above YOU / RIVAL scores
	for sd: Dictionary in _score_deltas:
		var prog := 1.0 - clampf(float(sd.left) / float(sd.dur), 0.0, 1.0)
		var alpha := clampf(float(sd.left) / 0.35, 0.0, 1.0)
		var is_o := bool(sd.is_own)
		var dx := (rect.position.x + 112.0) if is_o else (rect.end.x - 210.0)
		var dy := rect.position.y - 6.0 - prog * 24.0
		var pr := Rect2(dx - 24.0, dy - 12.0, 48.0, 22.0)
		var col: Color = sd.col
		FrontArt.draw_round_rect(self, pr, Color(0.08, 0.05, 0.03, 0.9 * alpha), 6, Color(col.r, col.g, col.b, alpha), 1.6)
		draw_string(font, pr.position + Vector2(0, 16), str(sd.text), HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 13.5, Color(col.r, col.g, col.b, alpha))

func _ordinal(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n, "th")]

## The [seat, row] an option lights up: the row it is cast on, or the one the unit joins.
func _option_row(hand_idx: int, opt: Dictionary) -> Array:
	if hand_idx < 0 or hand_idx >= game.hand.size():
		return [-1, 0]
	var d := FrontCards.get_card(int(game.hand[hand_idx]))
	if int(d.kind) == FrontCards.Kind.UNIT and int(d.target) != FrontCards.Tgt.RIVAL_SEAT:
		return [int(game.my_seat), int(d.row)]
	if int(d.target) == FrontCards.Tgt.NONE and FrontCards.Op.BOUNTY == int((d.ops as Array)[0].op):
		return [-1, 0]
	if int(d.target) == FrontCards.Tgt.NONE:
		return [int(game.my_seat), int(opt.row)]
	return [int(opt.seat), int(opt.row)] if int(opt.uid) < 0 else [-1, 0]

## Non-blocking Turn-1 parchment Quick Guide that auto-hides after your 1st play.
func _draw_turn1_guide(s: Vector2) -> void:
	if game.phase != FrontServer.Phase.PLAY or game.has_played_once or int(game.state.get("round", 0)) != 1:
		return
	var my_sd: Dictionary = game.seat_state(game.my_seat)
	var rv_sd: Dictionary = game.seat_state(game.target_seat)
	if int(my_sd.get("power", 0)) > 0 or int(rv_sd.get("power", 0)) > 0 or _round_ann_left > 0.0:
		return
	var box := Rect2(s.x * 0.5 - 325, s.y * 0.25, 650, 118)
	FrontArt.draw_round_rect(self, box, Color(0.14, 0.08, 0.04, 0.96), 12, FrontArt.GOLD, 2.4)
	FrontArt.draw_round_rect(self, box.grow(-5.0), FrontArt.PAPER, 8, FrontArt.GOLD_DARK, 1.4)
	var font := UiTheme.bold_font()
	var reg := ThemeDB.fallback_font
	draw_string(font, box.position + Vector2(20, 28), "HOW TO PLAY", HORIZONTAL_ALIGNMENT_CENTER, box.size.x - 40, 13, FrontArt.GOLD_DARK)
	draw_string(reg, box.position + Vector2(24, 51), "1. GOAL: " + ("Finish each round with more Power than the others: 3, 2 or 1 points for the top three." if game.seat_ids.size() > 2 else "Have more total Power than your rival when both have passed. Win 2 of 3 rounds."), HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 48, 12, FrontArt.INK)
	draw_string(reg, box.position + Vector2(24, 72), "2. PLAY: One card per turn. Click it, then click a target if it needs one, or drag it there.", HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 48, 12, FrontArt.INK)
	draw_string(reg, box.position + Vector2(24, 93), "3. PASS: You draw only 2 more cards per round. Pass to keep your score and save the rest.", HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 48, 12, FrontArt.INK)

func _draw_coach_strip(s: Vector2) -> void:
	var y := s.y - 236.0
	draw_rect(Rect2(0, y, s.x, 26), Color(0.09, 0.05, 0.03, 0.92))
	draw_line(Vector2(0, y), Vector2(s.x, y), FrontArt.GOLD_DARK, 1.8)
	var font := UiTheme.bold_font()
	var col := Color("#ff8a80") if game.aiming else (FrontArt.GOLD if game.can_act() else Color("#d8c8ae"))
	draw_string(font, Vector2(18, y + 18), _coach_message(), HORIZONTAL_ALIGNMENT_CENTER, s.x - 36, 12.5, col)

func _coach_message() -> String:
	if game.phase != FrontServer.Phase.PLAY:
		return "Most Power takes the round: 3, 2 or 1 points for the top three." if game.seat_ids.size() > 2 else "Most Power takes the round. First to 2 rounds wins."
	var my_sd: Dictionary = game.seat_state(game.my_seat)
	var rv_sd: Dictionary = game.seat_state(game.target_seat)
	if bool(my_sd.get("passed", false)):
		return "You PASSED — your Power (%d) is locked while your rival finishes." % int(my_sd.get("power", 0))
	if bool(my_sd.get("locked", false)):
		return "Card locked! Waiting for the rest of the table…"
	if not game.can_act():
		return "%s's turn… Hover any card to read what it does." % str(game.seat_name(int(game.state.get("turn_seat", 0))))
	var my_p := int(my_sd.get("power", 0))
	var rv_p := int(rv_sd.get("power", 0))
	if bool(rv_sd.get("passed", false)) and my_p > rv_p and (game.state.get("seats", []) as Array).size() == 2:
		return "%s PASSED and you lead %d–%d! Click WIN ROUND [P] to take the Crown & save your cards!" % [str(game.seat_name(game.target_seat)), my_p, rv_p]
	if game.aiming and not game.aim_opts.is_empty():
		var ad := FrontCards.get_card(int(game.hand[game.cursor]))
		return "%s: pick a target. Click the card again for the marked one, right-click to cancel." % str(ad.name)
	if game.hand.is_empty():
		return "Your hand is empty — click PASS [P] to end this round."
	var hi: int = _hover_hand if _hover_hand >= 0 else int(game.cursor)
	if hi >= 0 and hi < game.hand.size():
		var d := FrontCards.get_card(int(game.hand[hi]))
		if bool(game.forecast(hi).get("cancelled", false)):
			return "%s would be cancelled by a Rune Ward there." % str(d.name)
		return "YOUR TURN: %s — %s" % [str(d.name), str(d.desc)]
	return "YOUR TURN: Click ANY card below to play it, or click PASS [P] to save cards for next round."

func _draw_hand_bar(s: Vector2) -> void:
	var y := s.y - 210.0
	var h := 210.0
	var wtex := FrontArt.tex_wood()
	if wtex != null:
		draw_texture_rect_region(wtex, Rect2(0, y, s.x, h), Rect2(0, 220, wtex.get_width(), 360), Color(0.62, 0.56, 0.50))
	else:
		draw_rect(Rect2(0, y, s.x, h), FrontArt.WOOD_DARK)
	draw_line(Vector2(0, y), Vector2(s.x, y), FrontArt.GOLD_DARK, 2.2)
	var font := UiTheme.bold_font()
	var heavy := UiTheme.display_font()

	# Left column: Clean Card Count + Big Smart PASS button (NO Mana clutter!)
	var my_sd: Dictionary = game.seat_state(game.my_seat)
	draw_string(font, Vector2(18, y + 24), "HAND %d · DECK %d · USED %d" % [game.hand.size(), game.deck_left, game.discard.size()],
		HORIZONTAL_ALIGNMENT_LEFT, 175, 11, Color("#c2b093"))
	var swaps := int(my_sd.get("rerolls_left", 0))
	if game.can_swap():
		_swap_rect = Rect2(18, y + 36, 158, 66)
		var over := _swap_rect.has_point(_mouse)
		FrontArt.draw_round_rect(self, _swap_rect, FrontArt.ENERGY.darkened(0.35 if over else 0.55), 8, FrontArt.GOLD if over else FrontArt.ENERGY_LIGHT, 2.0)
		draw_string(heavy, _swap_rect.position + Vector2(0, 28), "SWAP CARD", HORIZONTAL_ALIGNMENT_CENTER, _swap_rect.size.x, 18, FrontArt.PAPER)
		var picked := str(FrontCards.get_card(int(game.hand[game.cursor])).get("name", ""))
		draw_string(font, _swap_rect.position + Vector2(4, 44), picked, HORIZONTAL_ALIGNMENT_CENTER, _swap_rect.size.x - 8, 11, FrontArt.GOLD)
		draw_string(font, _swap_rect.position + Vector2(0, 58), "%d left this match [R]" % swaps, HORIZONTAL_ALIGNMENT_CENTER, _swap_rect.size.x, 10, Color("#d3e6ff"))
	elif game.phase == FrontServer.Phase.PLAY:
		draw_string(font, Vector2(18, y + 62), "PLAY 1 CARD" if game.can_act() else "WAIT", HORIZONTAL_ALIGNMENT_LEFT, 160, 13, FrontArt.GOLD)
		draw_string(font, Vector2(18, y + 82), "or pass the round" if game.can_act() else "for your turn", HORIZONTAL_ALIGNMENT_LEFT, 160, 12, Color("#d8c8ae"))

	# Smart PASS button: glows BRIGHT GREEN ("WIN ROUND!") when rival passed and you lead!
	_pass_rect = Rect2(18, y + 118, 158, 72)
	var can_pass: bool = game.can_act()
	var rv_sd: Dictionary = game.seat_state(game.target_seat)
	var win_on_pass: bool = can_pass and (not game.simultaneous) and bool(rv_sd.get("passed", false)) and int(my_sd.get("power", 0)) > int(rv_sd.get("power", 0))
	var pbg := FrontArt.BUFF_COL.darkened(0.25) if win_on_pass else (Color("#7d2222") if can_pass else Color("#24150a"))
	FrontArt.draw_round_rect(self, _pass_rect, pbg, 8, Color("#9ee6b4") if win_on_pass else (FrontArt.GOLD if can_pass else FrontArt.WOOD_TRIM), 2.5 if win_on_pass else 2.2)
	var pass_title := "WIN ROUND!" if win_on_pass else "PASS"
	var pass_sub := "Save your cards [P]" if win_on_pass else "Save cards for next round"
	draw_string(heavy, _pass_rect.position + Vector2(0, 36), pass_title, HORIZONTAL_ALIGNMENT_CENTER, _pass_rect.size.x, 19 if win_on_pass else 24,
		FrontArt.PAPER if can_pass else Color("#7d6a54"))
	draw_string(font, _pass_rect.position + Vector2(0, 56), pass_sub, HORIZONTAL_ALIGNMENT_CENTER, _pass_rect.size.x, 10.5,
		Color.WHITE if win_on_pass else (FrontArt.GOLD if can_pass else Color("#6e5c48")))

	# Center: Hand cards (EVERY card is bright and playable!)
	var n: int = game.hand.size()
	if n > 0:
		var area_x := 190.0
		var area_w := maxf(300.0, s.x - 458.0)
		var sc := clampf(area_w / (float(maxi(5, n)) * (FrontArt.CARD_W + 8.0)), 0.72, 0.96)
		var cw := FrontArt.CARD_W * sc
		var ch := FrontArt.CARD_H * sc
		var gap := minf(10.0 * sc, (area_w - float(n) * cw) / maxf(1.0, float(n - 1)))
		var total_w := float(n) * cw + float(maxi(0, n - 1)) * gap
		var sx := area_x + (area_w - total_w) * 0.5 + cw * 0.5
		var base_y := y + h * 0.54
		for i in range(n):
			var cid := int(game.hand[i])
			var glow: bool = game.can_act()
			var is_sel: bool = (i == _hover_hand) or (_hover_hand == -1 and i == game.cursor)
			var lift: float = _hand_lifts[i] if i < _hand_lifts.size() else (-16.0 if is_sel else 0.0)
			var pos := Vector2(sx + float(i) * (cw + gap), base_y + lift)
			_hand_rects.append(Rect2(pos - Vector2(cw * 0.5, ch * 0.5), Vector2(cw, ch)))
			FrontArt.draw_card(self, cid, pos, sc * (1.05 if is_sel else 1.0), is_sel, true, glow)

	# Right panel: Card & Keyword Inspector with clear action footer
	var insp_rect := Rect2(s.x - 254.0, y + 10.0, 240.0, h - 20.0)
	var insp_id := _hover_unit_card
	var insp_hand: int = _hover_hand if _hover_hand >= 0 else int(game.cursor)
	var insp_from_board := insp_id >= 0
	if insp_id < 0 and _hover_hand >= 0 and _hover_hand < game.hand.size():
		insp_id = int(game.hand[_hover_hand])
	elif insp_id < 0 and game.cursor >= 0 and game.cursor < game.hand.size():
		insp_id = int(game.hand[game.cursor])
	if insp_id >= 0:
		var act_txt := "ON BATTLEFIELD" if insp_from_board else (("PICK A TARGET" if game.aiming else ("CLICK, THEN AIM" if insp_hand >= 0 and game.options(insp_hand).size() > 1 else "CLICK TO PLAY")) if game.can_act() else "WAIT FOR YOUR TURN")
		var act_col := FrontArt.WOOD if (insp_from_board or not game.can_act()) else FrontArt.BUFF_COL
		FrontArt.draw_inspector(self, insp_rect, insp_id, act_txt, act_col)
	else:
		FrontArt.draw_round_rect(self, insp_rect, FrontArt.PAPER, 10, FrontArt.PAPER_EDGE, 1.8)
		draw_string(font, insp_rect.position + Vector2(12, 22), "BATTLE LOG", HORIZONTAL_ALIGNMENT_LEFT, insp_rect.size.x - 24, 11, FrontArt.INK_SOFT)
		for i in range(_log.size()):
			draw_string(ThemeDB.fallback_font, insp_rect.position + Vector2(12, 42 + i * 20), _log[i].left(32),
				HORIZONTAL_ALIGNMENT_LEFT, insp_rect.size.x - 24, 11, FrontArt.INK)

## Animated row weather particles (snowflakes for Blizzard, embers for Wildfire, sparkles for Bloom/Sanctuary).
func _draw_row_weather(rect: Rect2, hex: int) -> void:
	var count := 18
	for i in range(count):
		var seed_f := float(i) * 1.6180339
		var fx := fmod(seed_f * 7.3 + (0.04 * _t if hex == FrontCards.Hex.EMP else 0.0), 1.0)
		match hex:
			FrontCards.Hex.EMP:
				# Falling icy snowflakes
				var fy := fmod(seed_f * 3.1 + _t * (0.28 + fmod(seed_f, 0.22)), 1.0)
				var px := rect.position.x + 12.0 + fx * (rect.size.x - 24.0) + sin(_t * 2.5 + float(i)) * 8.0
				var py := rect.position.y + 6.0 + fy * (rect.size.y - 12.0)
				var r := 2.0 + fmod(seed_f, 2.2)
				draw_circle(Vector2(px, py), r, Color(0.75, 0.94, 1.0, 0.55))
				draw_line(Vector2(px - r * 1.3, py), Vector2(px + r * 1.3, py), Color(0.88, 0.98, 1.0, 0.45), 1.0)
			FrontCards.Hex.NAPALM:
				# Rising flickering wildfire embers
				var fy := 1.0 - fmod(seed_f * 2.7 + _t * (0.36 + fmod(seed_f, 0.28)), 1.0)
				var px := rect.position.x + 12.0 + fx * (rect.size.x - 24.0) + sin(_t * 4.2 + float(i)) * 6.0
				var py := rect.position.y + 6.0 + fy * (rect.size.y - 12.0)
				var r := 2.0 + fmod(seed_f, 2.4)
				var col := Color("#ff6b2b") if i % 2 == 0 else Color("#ffd166")
				draw_circle(Vector2(px, py), r, Color(col.r, col.g, col.b, 0.65 * (0.4 + 0.6 * fy)))
			FrontCards.Hex.HASTE:
				# Drifting emerald sparkles
				var fy := 1.0 - fmod(seed_f * 2.1 + _t * (0.24 + fmod(seed_f, 0.18)), 1.0)
				var px := rect.position.x + 12.0 + fx * (rect.size.x - 24.0) + cos(_t * 2.8 + float(i)) * 10.0
				var py := rect.position.y + 6.0 + fy * (rect.size.y - 12.0)
				draw_circle(Vector2(px, py), 2.6, Color(0.55, 0.96, 0.65, 0.55))
			FrontCards.Hex.FORTIFY:
				# Rising sacred golden motes
				var fy := 1.0 - fmod(seed_f * 2.3 + _t * (0.20 + fmod(seed_f, 0.16)), 1.0)
				var px := rect.position.x + 12.0 + fx * (rect.size.x - 24.0)
				var py := rect.position.y + 6.0 + fy * (rect.size.y - 12.0)
				draw_circle(Vector2(px, py), 2.4, Color(1.0, 0.88, 0.45, 0.55))

## Curved arrow from the card to where it will go: the aimed or default choice, or the
## mouse while a card is being dragged with no target under it.
func _draw_target_arrow() -> void:
	if not game.can_act():
		return
	var idx: int = int(game.cursor) if game.aiming else _hover_hand
	if idx < 0 or idx >= _hand_rects.size() or idx >= game.hand.size():
		return
	var opt: Dictionary = game.shown_option(idx)
	if opt.is_empty():
		return
	var own: bool = int(opt.seat) == int(game.my_seat)
	var col := FrontArt.BUFF_COL if own else FrontArt.DMG_COL
	var dst := Vector2.ZERO
	if _dragging and _aim_at(_mouse) < 0:
		dst = _mouse
		col = FrontArt.PAPER_EDGE
	elif int(opt.uid) >= 0:
		dst = unit_pos_or_row(int(opt.uid), own, int(opt.row))
	else:
		var where := _option_row(idx, opt)
		if int(where[0]) < 0:
			return
		own = int(where[0]) == int(game.my_seat)
		col = FrontArt.GOLD if own else FrontArt.DMG_COL
		dst = row_center(own, int(where[1]))
	var start := _hand_rects[idx].get_center() + Vector2(0, -_hand_rects[idx].size.y * 0.48)
	var mid := (start + dst) * 0.5 + Vector2(0, -48.0)
	var pts := PackedVector2Array()
	for step in range(17):
		var u := float(step) / 16.0
		pts.append(start.lerp(mid, u).lerp(mid.lerp(dst, u), u))
	draw_polyline(pts, Color(col, 0.28), 7.0, true)
	draw_polyline(pts, Color(col, 0.85), 2.8, true)
	var tangent := (dst - mid).normalized()
	if tangent.length_squared() < 0.01:
		tangent = Vector2.UP
	var perp := tangent.orthogonal()
	draw_colored_polygon(PackedVector2Array([dst, dst - tangent * 13.0 + perp * 7.5, dst - tangent * 13.0 - perp * 7.5]), col)
	draw_arc(dst, 12.0 + 2.5 * (1.0 + sin(_t * 7.5)), 0, TAU, 20, Color(col, 0.7), 2.0)

func _draw_vfx() -> void:
	# Shattering ghost-card death animations (so killed units visibly shatter!)
	for dt: Dictionary in _deaths:
		var prog := clampf(float(dt.t) / float(dt.dur), 0.0, 1.0)
		var alpha := 1.0 - prog
		var pos: Vector2 = dt.pos
		var sc := 0.85 * (1.0 + prog * 0.25)
		var w := FrontArt.TOKEN_W * sc
		var h := FrontArt.TOKEN_H * sc
		var gr := Rect2(pos - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
		var flash := Color(1.0, 0.35, 0.2, alpha * 0.72) if prog < 0.35 else Color(0.25, 0.12, 0.08, alpha * 0.55)
		FrontArt.draw_round_rect(self, gr, flash, 7, Color(1.0, 0.82, 0.35, alpha), 2.2)
		# Jagged shatter cracks
		var c := gr.get_center()
		for k in range(5):
			var ang := float(k) * TAU / 5.0 + 0.3
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(c, c + dir * (w * 0.45 * (0.4 + prog * 0.9)), Color(1.0, 0.95, 0.75, alpha), 2.0)
	# Flying played cards
	for fl: Dictionary in _flights:
		var u := clampf(float(fl.t) / float(fl.dur), 0.0, 1.0)
		var ease_u := 1.0 - pow(1.0 - u, 3.0)
		var pos := (fl.from as Vector2).lerp(fl.to as Vector2, ease_u) + Vector2(0, -sin(u * PI) * 42.0)
		FrontArt.draw_card(self, int(fl.card_id), pos, lerpf(0.85, 0.55, ease_u), true, true, false)
	# Arcing glowing projectiles with tapered comet trails
	for pr: Dictionary in _projectiles:
		var u := clampf(float(pr.t) / float(pr.dur), 0.0, 1.0)
		var src: Vector2 = pr.from
		var dst: Vector2 = pr.to
		var mid := (src + dst) * 0.5 + Vector2(0, -48.0)
		var col: Color = pr.col
		var segs := 7
		for s_i in range(segs):
			var su := clampf(u - float(s_i) * 0.055, 0.0, 1.0)
			var pt := src.lerp(mid, su).lerp(mid.lerp(dst, su), su)
			var frac := 1.0 - float(s_i) / float(segs)
			draw_circle(pt, 9.5 * frac, Color(col.r, col.g, col.b, 0.45 * frac))
		var head := src.lerp(mid, u).lerp(mid.lerp(dst, u), u)
		draw_circle(head, 14.0, Color(col.r, col.g, col.b, 0.35))
		draw_circle(head, 8.5, col)
		draw_circle(head, 4.2, Color.WHITE)
	for b: Dictionary in _beams:
		var a := clampf(float(b.left) / float(b.dur), 0.0, 1.0)
		var col: Color = b.col
		draw_line(b.from, b.to, Color(col.r, col.g, col.b, a), 6.0 * a + 1.5)
		draw_line(b.from, b.to, Color(1, 1, 1, a * 0.85), 2.2 * a)
	for r: Dictionary in _rings:
		var prog := 1.0 - clampf(float(r.left) / float(r.dur), 0.0, 1.0)
		var col: Color = r.col
		draw_arc(r.pos, 10.0 + prog * 44.0, 0, TAU, 24, Color(col.r, col.g, col.b, 1.0 - prog), 3.4 * (1.0 - prog))
	for pt: Dictionary in _particles:
		var a := clampf(float(pt.left) / float(pt.dur), 0.0, 1.0)
		var col: Color = pt.col
		draw_circle(pt.pos, float(pt.r) * a, Color(col.r, col.g, col.b, a))
	for p: Dictionary in _popups:
		var a := clampf(float(p.left) / 0.4, 0.0, 1.0)
		var pos: Vector2 = p.pos
		var txt := str(p.text)
		var col: Color = p.col
		# Dark outline pill behind popup so damage/buff numbers pop clearly
		var pw := maxf(54.0, float(txt.length()) * 11.5 + 16.0)
		var pr := Rect2(pos.x - pw * 0.5, pos.y - 20.0, pw, 26.0)
		FrontArt.draw_round_rect(self, pr, Color(0.08, 0.04, 0.02, 0.84 * a), 7, Color(col.r, col.g, col.b, 0.9 * a), 1.6)
		draw_string(UiTheme.bold_font(), Vector2(pr.position.x, pr.position.y + 19.0), txt,
			HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 16, Color(col.r, col.g, col.b, a))

## Shows the rival's played card + crisp outcome pill cleanly on the upper right!
func _draw_rival_reveal(s: Vector2) -> void:
	if _reveal.is_empty() or game.phase != FrontServer.Phase.PLAY:
		return
	var a := clampf(float(_reveal.left) / 0.3, 0.0, 1.0)
	var pos := Vector2(s.x - 102.0, 144.0)
	var hdr := Rect2(pos.x - 64, pos.y - 84, 128, 19)
	FrontArt.draw_round_rect(self, hdr, Color(0.14, 0.08, 0.04, 0.94 * a), 6, FrontArt.GOLD * Color(1, 1, 1, a), 1.5)
	draw_string(UiTheme.bold_font(), hdr.position + Vector2(0, 14), str(_reveal.who).to_upper() + " PLAYED",
		HORIZONTAL_ALIGNMENT_CENTER, hdr.size.x, 10.0, FrontArt.GOLD * Color(1, 1, 1, a))
	FrontArt.draw_card(self, int(_reveal.card_id), pos, 0.68, true, true, false)
	var res_txt := str(_reveal.get("result", ""))
	if res_txt != "":
		var pill := Rect2(pos.x - 74, pos.y + 66, 148, 22)
		FrontArt.draw_round_rect(self, pill, Color(0.12, 0.06, 0.03, 0.95 * a), 6, FrontArt.GOLD * Color(1, 1, 1, a), 1.5)
		draw_string(UiTheme.bold_font(), pill.position + Vector2(4, 15), res_txt.left(24),
			HORIZONTAL_ALIGNMENT_CENTER, pill.size.x - 8, 10.0, FrontArt.PAPER * Color(1, 1, 1, a))

func _draw_round_announce(s: Vector2) -> void:
	var a := clampf(_round_ann_left / 0.35, 0.0, 1.0)
	var box := Rect2(s.x * 0.5 - 250, s.y * 0.36 - 44, 500, 88)
	FrontArt.draw_round_rect(self, box, Color(0.05, 0.08, 0.15, 0.94 * a), 12, FrontArt.GOLD * Color(1, 1, 1, a), 2.4)
	draw_string(UiTheme.display_font(), box.position + Vector2(0, 38), _round_ann,
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 26, FrontArt.GOLD * Color(1, 1, 1, a))
	draw_string(UiTheme.bold_font(), box.position + Vector2(0, 68), _round_sub,
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 14, Color.WHITE * Color(1, 1, 1, a))

func _round_title(rows: Array) -> String:
	var rd := int(game.state.get("round", 1))
	if rows.size() > 2:
		return "ROUND %d: YOU CAME %s" % [rd, _ordinal(game.round_place()).to_upper()]
	var mine := int(game.seat_state(game.my_seat).get("power", 0))
	var theirs := int(game.seat_state(game.target_seat).get("power", 0))
	var word := "WON" if mine > theirs else ("LOST" if mine < theirs else "TIED")
	return "YOU %s ROUND %d · %d TO %d" % [word, rd, mine, theirs]

func _draw_round_end(s: Vector2) -> void:
	var rows: Array = game.results
	var is_final := bool(game.state.get("match_over", false))
	var h := 154.0 + float(rows.size()) * 34.0
	var box := Rect2(s.x * 0.5 - 280, s.y * 0.5 - h * 0.5 - 22, 560, h)
	FrontArt.draw_round_rect(self, box, FrontArt.WOOD_DARK, 14, FrontArt.GOLD, 2.5)
	var ptex := FrontArt.tex_parchment()
	if ptex != null:
		draw_texture_rect(ptex, box.grow(-6.0), false)
	else:
		FrontArt.draw_round_rect(self, box.grow(-6.0), FrontArt.PAPER, 10, FrontArt.PAPER_EDGE, 1.5)
	var heavy := UiTheme.display_font()
	var font := UiTheme.bold_font()
	draw_string(heavy, box.position + Vector2(0, 48), _round_title(rows),
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 22, FrontArt.INK)
	var ry := box.position.y + 78.0
	for row: Dictionary in rows:
		var fcol := FrontCards.faction_dark(int(row.faction))
		var is_me: bool = int(row.seat) == int(game.my_seat)
		if is_me:
			FrontArt.draw_round_rect(self, Rect2(box.position.x + 18, ry - 20, box.size.x - 36, 28), Color(0.95, 0.76, 0.31, 0.25), 6)
		var lbl_name := "YOU" if is_me else str(row.name)
		draw_string(font, Vector2(box.position.x + 48, ry), "#%d  %s" % [int(row.place), lbl_name],
			HORIZONTAL_ALIGNMENT_LEFT, 210, 15, FrontArt.INK)
		draw_string(font, Vector2(box.position.x + 240, ry), FrontCards.faction_name(int(row.faction)),
			HORIZONTAL_ALIGNMENT_LEFT, 96, 12.5, fcol)
		var rp: Array = row.get("round_powers", [])
		var last_p := int(rp[rp.size() - 1]) if not rp.is_empty() else 0
		draw_string(font, Vector2(box.position.x + 338, ry), ("Power %d · %d pts" if rows.size() > 2 else "Power %d · ★%d") % [last_p, int(row.points) if rows.size() > 2 else int(row.crowns)],
			HORIZONTAL_ALIGNMENT_RIGHT, 174, 13.5, FrontArt.INK)
		ry += 34.0
	_confirm_rect = Rect2(box.position.x + box.size.x * 0.5 - 140, box.position.y + box.size.y - 52, 280, 38)
	FrontArt.draw_round_rect(self, _confirm_rect, FrontArt.WOOD, 8, FrontArt.GOLD, 2.0)
	var no_t := bool(game.state.get("no_timer", false))
	var btn_lbl := ("FINAL RESULTS [SPACE]" if is_final else "NEXT ROUND [SPACE]") if no_t else (("FINAL RESULTS (%.0fs) [SPACE]" if is_final else "NEXT ROUND (%.0fs) [SPACE]") % maxf(0.0, game.phase_left))
	draw_string(font, _confirm_rect.position + Vector2(0, 24), btn_lbl,
		HORIZONTAL_ALIGNMENT_CENTER, _confirm_rect.size.x, 13.5, FrontArt.PAPER)

func _match_title(rows: Array) -> String:
	for row: Dictionary in rows:
		if int(row.seat) == int(game.my_seat):
			if int(row.place) == 1:
				return "VICTORY!"
			return "DEFEAT" if rows.size() == 2 else "YOU CAME %s" % _ordinal(int(row.place)).to_upper()
	return "MATCH COMPLETE"

func _draw_results(s: Vector2) -> void:
	var rows: Array = game.results
	var h := 174.0 + float(rows.size()) * 36.0
	var box := Rect2(s.x * 0.5 - 300, s.y * 0.5 - h * 0.5 - 18, 600, h)
	FrontArt.draw_round_rect(self, box, FrontArt.WOOD_DARK, 14, FrontArt.GOLD, 3.0)
	var ptex := FrontArt.tex_parchment()
	if ptex != null:
		draw_texture_rect(ptex, box.grow(-6.0), false)
	else:
		FrontArt.draw_round_rect(self, box.grow(-6.0), FrontArt.PAPER, 10, FrontArt.PAPER_EDGE, 1.5)
	var heavy := UiTheme.display_font()
	var font := UiTheme.bold_font()
	var won: bool = not rows.is_empty() and int(rows[0].seat) == int(game.my_seat)
	draw_string(heavy, box.position + Vector2(0, 46), _match_title(rows),
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 30, FrontArt.BUFF_COL if won else FrontArt.INK)
	var ry := box.position.y + 86.0
	for row: Dictionary in rows:
		var fcol := FrontCards.faction_dark(int(row.faction))
		var is_me: bool = int(row.seat) == int(game.my_seat)
		if is_me:
			FrontArt.draw_round_rect(self, Rect2(box.position.x + 18, ry - 20, box.size.x - 36, 30), Color(0.95, 0.76, 0.31, 0.28), 6)
		var lbl_name := "YOU" if is_me else str(row.name)
		draw_string(font, Vector2(box.position.x + 48, ry), "#%d  %s" % [int(row.place), lbl_name],
			HORIZONTAL_ALIGNMENT_LEFT, 210, 15.5, FrontArt.GOLD_DARK if int(row.place) == 1 else FrontArt.INK)
		draw_string(font, Vector2(box.position.x + 240, ry), FrontCards.faction_name(int(row.faction)),
			HORIZONTAL_ALIGNMENT_LEFT, 96, 12.5, fcol)
		draw_string(font, Vector2(box.position.x + 338, ry), ("%d pts · rounds %s" if rows.size() > 2 else "★%d · rounds %s") % [int(row.points) if rows.size() > 2 else int(row.crowns), " / ".join((row.round_powers as Array).map(func(p: int) -> String: return str(p)))],
			HORIZONTAL_ALIGNMENT_RIGHT, 214, 13.5, FrontArt.INK_SOFT)
		ry += 36.0
	_confirm_rect = Rect2(box.position.x + box.size.x * 0.5 - 135, box.position.y + box.size.y - 54, 270, 40)
	FrontArt.draw_round_rect(self, _confirm_rect, FrontArt.WOOD, 8, FrontArt.GOLD, 2.2)
	var no_t := bool(game.state.get("no_timer", false))
	var rem_lbl := "PLAY AGAIN [SPACE]" if no_t else ("REMATCH (%.0fs) [SPACE]" % maxf(0.0, game.phase_left))
	draw_string(font, _confirm_rect.position + Vector2(0, 26), rem_lbl,
		HORIZONTAL_ALIGNMENT_CENTER, _confirm_rect.size.x, 14, FrontArt.PAPER)
