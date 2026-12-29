class_name FrontHud
extends Control
## Everything written on Frontline's table: the two scores, lane totals, the line that says
## what is happening, the buttons, and the round and match screens (`over`, on top).

const WIN := Color("#9dff8f")
const LOSE := Color("#ff9080")
const GLASS := Color(0.045, 0.035, 0.040, 0.88)

var view: FrontView
var game: Node
var over := Control.new()
var _t := 0.0
var _say := {}              # {text, icon, col, t}
var _shown := [0.0, 0.0]    # scores on screen: mine, theirs
var _bump := [0.0, 0.0]
var _bump_col := [WIN, WIN]
var _rows := [0.0, 0.0, 0.0, 0.0]
var _ann := {}              # {title, sub, col, t, dur}
var _turn_t := 9.0
var _lead_rect := Rect2()
var _line_rect := Rect2()
var _panel_t := 0.0
var _panel_phase := -1

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.draw.connect(_draw_over)

## One plain line in the middle of the table: who did what, to whom.
func tell(text: String, icon := "", col := FrontArt.PAPER) -> void:
	_say = {"text": text, "icon": icon, "col": col, "t": 0.0}

func announce(title: String, sub: String, col := FrontArt.GOLD_BRIGHT, dur := 2.1) -> void:
	_ann = {"title": title, "sub": sub, "col": col, "t": 0.0, "dur": dur}

func my_turn() -> void:
	_turn_t = 0.0
	_say = {}
	FrontSound.play("turn")

func bump(is_mine: bool, n: int) -> void:
	var i := 0 if is_mine else 1
	_bump[i] = 1.0
	_bump_col[i] = WIN if n > 0 else LOSE

func crest(is_mine: bool) -> Vector2:
	var a := view.row_rect(is_mine, 0)
	var b := view.row_rect(is_mine, 1)
	return Vector2(79.0, (a.get_center().y + b.get_center().y) * 0.5)

## Where text sits on the front line.
func labels() -> PackedVector4Array:
	var out := PackedVector4Array()
	for r: Rect2 in [_lead_rect, _line_rect, view._pass_rect]:
		out.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	return out

func rival_hand() -> Vector2:
	if game.coop:
		return crest(false)
	return Vector2(size.x * 0.5, 8.0)

func _process(delta: float) -> void:
	if game == null or game.paused:
		return
	delta *= FrontConfig.speed
	_t += delta
	_turn_t += delta
	if not _say.is_empty():
		_say.t = float(_say.t) + delta
		if float(_say.t) > 1.7 and not game.is_playing_back() and (game.can_act() or float(_say.t) > 3.5):
			_say = {}
	if not _ann.is_empty():
		_ann.t = float(_ann.t) + delta
		if float(_ann.t) >= float(_ann.dur):
			_ann = {}
	for i in range(2):
		var sd: Dictionary = game.seat_state(game.my_seat if i == 0 else game.target_seat)
		var p := float(sd.get("power", 0))
		_shown[i] = move_toward(_shown[i], p, delta * maxf(7.0, absf(p - _shown[i]) * 5.0))
		_bump[i] = maxf(0.0, _bump[i] - delta * 2.4)
	_panel_t = 0.0 if int(game.phase) != _panel_phase else _panel_t + delta
	_panel_phase = int(game.phase)
	queue_redraw()
	over.queue_redraw()

func _f() -> Font:
	return FrontArt.title_font()

func _line(at: Vector2, s: String, w: float, size_px: int, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, outline := 4, ci: CanvasItem = self) -> void:
	FrontArt.text(ci, _f(), at, s, align, w, size_px, col, outline)

func _glass(r: Rect2, edge: Color, radius := 10.0, ci: CanvasItem = self) -> void:
	FrontArt.draw_round_rect(ci, Rect2(r.position + Vector2(0, 3), r.size), Color(0, 0, 0, 0.45), radius)
	FrontArt.draw_round_rect(ci, r, GLASS, radius, edge, 2.0)
	ci.draw_line(r.position + Vector2(radius, 3), Vector2(r.end.x - radius, r.position.y + 3), Color(1, 0.9, 0.7, 0.12), 1.0)

func _draw() -> void:
	if game == null:
		return
	view._confirm_rect = Rect2()
	var s := size
	_draw_top(s)
	if game.phase == FrontServer.Phase.WARMUP or game.coop and game.phase in [FrontServer.Phase.CAMP, FrontServer.Phase.SPOILS, FrontServer.Phase.ROAD, FrontServer.Phase.SHRINE]:
		return
	for i in range(4):
		_draw_lane(i)
	_draw_crest(true)
	_draw_crest(false)
	_draw_lead()
	_draw_line_text(s)
	_draw_buttons(s)
	_draw_detail(s)
	_draw_guide(s)

func _duel_no() -> int:
	var beaten: bool = game.phase == FrontServer.Phase.RESULTS and not game.results.is_empty() and int(game.results[0].seat) == int(game.my_seat)
	return clampi(int(game.run.at) + (0 if beaten else 1), 1, FrontRun.RIVALS.size())

func _lives(ci: CanvasItem, at: Vector2, r: float) -> void:
	for i in range(FrontRun.LIVES):
		FrontArt.icon(ci, "heart", at + Vector2(i * r * 2.6, 0), r, Color("#ff5a48") if i < int(game.run.lives) else Color(1, 0.9, 0.7, 0.16))

func _draw_top(s: Vector2) -> void:
	_line(Vector2(18, 32), "Frontline", 150, 23, FrontArt.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	if game.coop and int(game.phase) >= FrontServer.Phase.CAMP:
		return  # FrontCamp has the screen
	var rd := maxi(1, int(game.state.get("round", 0)))
	for i in range(FrontSim.MAX_ROUNDS):
		var c := Vector2(148 + i * 22, 25)
		draw_circle(c, 8.0, Color(0.03, 0.02, 0.02, 0.9), true, -1.0, true)
		draw_circle(c, 8.0, FrontArt.GOLD if i < rd else FrontArt.GOLD_DARK.darkened(0.3), false, 1.6, true)
		if i < rd:
			draw_circle(c, 4.4, FrontArt.GOLD_BRIGHT if i == rd - 1 else FrontArt.GOLD_DARK, true, -1.0, true)
	_line(Vector2(208, 30), "Round %d of %d" % [rd, FrontSim.MAX_ROUNDS], 130, 14, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 3)
	if game.run != null:
		# The duel's place in the run. At the result the run has already moved on.
		_line(Vector2(332, 30), "Duel %d of %d" % [_duel_no(), FrontRun.RIVALS.size()], 96, 14, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 3)
		_lives(self, Vector2(442, 25), 9.0)
	elif game.coop and not (game.war as Dictionary).is_empty():
		var moved: bool = game.phase == FrontServer.Phase.RESULTS and game.battle_won()
		_line(Vector2(322, 30), "Battle %d of 6" % clampi(int(game.war.at) + (0 if moved else 1), 1, 6), 84, 13, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 3)
		for i in range(int(game.war.max_lives)):
			FrontArt.icon(self, "heart", Vector2(415 + i * 20, 25), 7.5, Color("#ff5a48") if i < int(game.war.lives) else Color(1, 0.9, 0.7, 0.16))
	_line(Vector2(s.x - 86, 30), "Esc  Menu", 72, 12, Color("#cbb896"), HORIZONTAL_ALIGNMENT_RIGHT, 3)
	if game.coop and not game.timed:
		pass
	elif not bool(game.state.get("no_timer", false)):
		var left := maxf(0.0, game.turn_left if game.phase == FrontServer.Phase.PLAY else game.phase_left)
		var hurry: bool = left <= 4.0 and game.phase == FrontServer.Phase.PLAY
		_line(Vector2(s.x - 160, 34), "%d" % int(ceilf(left)), 60, 24, LOSE if hurry else FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)

	if game.coop:
		return  # FrontWarHud fills the rest
	var foe: Dictionary = game.seat_state(game.target_seat)
	if not foe.is_empty():
		# Their hand, face down: how much they still have to play.
		var n := int(foe.hand_count)
		var tex := FrontFaces.back(int(foe.faction))
		var c := rival_hand()
		if tex != null:
			for i in range(n):
				var off := i - (n - 1) * 0.5
				draw_set_transform(c + Vector2(off * 25.0, -absf(off) * 1.6), PI - off * 0.035, Vector2.ONE)
				draw_texture_rect(tex, Rect2(-21, -29, 42, 58), false, Color(0.86, 0.86, 0.86))
			draw_set_transform(Vector2.ZERO)
	# The other duels of the round, small: who is ahead over there.
	var others: Array = []
	for sd: Dictionary in game.state.get("seats", []):
		if int(sd.seat) < int(sd.foe) and not int(game.my_seat) in [int(sd.seat), int(sd.foe)]:
			others.append([sd, game.seat_state(int(sd.foe))])
	var x := s.x - 172.0
	for k in range(others.size() - 1, -1, -1):
		x -= 114.0
		var r := Rect2(x, 6, 108, 40)
		_glass(r, FrontArt.GOLD_DARK, 8)
		for side in range(2):
			var sd: Dictionary = others[k][side]
			var ahead := int(sd.power) > int((others[k][1 - side] as Dictionary).power)
			var nm := str(game.seat_name(int(sd.seat)))
			var at := r.position + Vector2(5 + side * 50, 0)
			_line(at + Vector2(0, 15), nm, 48, FrontArt.fit_size(_f(), nm, 46, 12), FrontCards.faction_color(int(sd.faction)).lightened(0.5), HORIZONTAL_ALIGNMENT_CENTER, 0)
			_line(at + Vector2(0, 34), str(int(sd.power)), 48, 18, FrontArt.GOLD_BRIGHT if ahead else (Color("#8f836f") if bool(sd.done) else FrontArt.PAPER), HORIZONTAL_ALIGNMENT_CENTER, 2)

func _draw_lane(i: int) -> void:
	var own := i >= 2
	var row: int = [1, 0, 0, 1][i]
	var r := view.row_rect(own, row)
	var sd: Dictionary = game.seat_state(game.my_seat if own else game.target_seat)
	if sd.is_empty():
		return
	var want := float((sd.row_powers as Array)[row])
	_rows[i] = move_toward(_rows[i], want, get_process_delta_time() * maxf(8.0, absf(want - _rows[i]) * 6.0))
	var c := Vector2(r.position.x + 33.0, r.get_center().y)
	var col := FrontCards.faction_color(int(sd.faction))
	var hex := int((sd.hexes as Array)[row])
	draw_circle(c, 23.0, Color(0.03, 0.02, 0.025, 0.86), true, -1.0, true)
	draw_circle(c, 23.0, col.lerp(FrontArt.GOLD, 0.35), false, 2.0, true)
	_line(c + Vector2(-30, 9), str(int(roundf(_rows[i]))), 60, 25, FrontArt.PAPER)
	var ic := c + Vector2(0, -r.size.y * 0.5 + 12.0)
	FrontArt.row_icon(self, ic + Vector2(1, 1.5), 7.5, row, Color(0, 0, 0, 0.8))
	FrontArt.row_icon(self, ic, 7.5, row, col.lerp(FrontArt.PAPER, 0.6))
	_line(Vector2(r.position.x + 3, r.end.y - 8), ["Front", "Back"][row], 60, 12, col.lerp(FrontArt.PAPER, 0.62), HORIZONTAL_ALIGNMENT_CENTER, 3)
	if row == 0 and bool(sd.get("snared", false)):
		var st := "Snare: %s next unit arrives with 1 Power" % ("your" if own else "their")
		var sw := _f().get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 34.0
		var sr := Rect2(r.position.x + 66.0, r.position.y - 7.0, sw, 21)
		_glass(sr, Color("#a4d8ff").darkened(0.25), 7)
		FrontArt.icon(self, "hook", sr.position + Vector2(14, 10.5), 6.5, Color("#a4d8ff"))
		_line(sr.position + Vector2(25, 15), st, sw, 12, Color("#a4d8ff"), HORIZONTAL_ALIGNMENT_LEFT, 0)
	if hex != FrontCards.Hex.NONE:
		var hc: Color = [Color.WHITE, Color("#ffb27a"), Color("#a4d8ff"), WIN, FrontArt.GOLD_BRIGHT][hex]
		var t: String = ["", "Wildfire: strongest burns, -1 each turn", "Blizzard: every unit -2", "Wild Bloom: units played here +1", "Sanctuary: shielded units +2"][hex]
		var w := _f().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 34.0
		var p := Rect2(r.end.x - w - 8.0, r.position.y - 7.0, w, 21)
		_glass(p, hc.darkened(0.25), 7)
		FrontArt.icon(self, "weather", p.position + Vector2(14, 10.5), 6.0, hc)
		_line(p.position + Vector2(25, 15), t, w, 12, hc, HORIZONTAL_ALIGNMENT_LEFT, 0)

func _draw_crest(is_mine: bool) -> void:
	var sd: Dictionary = game.seat_state(game.my_seat if is_mine else game.target_seat)
	if sd.is_empty():
		return
	var i := 0 if is_mine else 1
	var c := crest(is_mine)
	var col := FrontCards.faction_color(int(sd.faction))
	var other := float(_shown[1 - i])
	var ahead := float(_shown[i]) > other
	var k := 1.0 + 0.16 * float(_bump[i])
	draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2.ONE * 105, Vector2.ONE * 210), false, Color(0, 0, 0, 0.75))
	if ahead:
		var a := 0.16 + 0.05 * sin(_t * 2.2)
		draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2.ONE * 92, Vector2.ONE * 184), false, Color(1.0, 0.72, 0.2, a))
	draw_set_transform(c, 0.0, Vector2.ONE * k)
	draw_circle(Vector2.ZERO, 52.0, Color("#1a1110"), true, -1.0, true)
	draw_circle(Vector2.ZERO, 47.0, col.darkened(0.68), true, -1.0, true)
	draw_texture_rect(FrontArt.fx("glow"), Rect2(-46, -62, 92, 92), false, Color(col.lightened(0.3), 0.42))
	draw_circle(Vector2.ZERO, 51.0, (FrontArt.GOLD_BRIGHT if ahead else FrontArt.GOLD_DARK), false, 3.6, true)
	draw_circle(Vector2.ZERO, 46.0, col.lightened(0.12), false, 1.8, true)
	for a in range(12):
		var v := Vector2.from_angle(TAU / 12.0 * a)
		draw_line(v * 48.5, v * 53.5, FrontArt.GOLD_DARK.lightened(0.25), 2.0, true)
	var fs := 50 if float(_shown[i]) < 100.0 else 40
	var nc: Color = FrontArt.PAPER.lerp(_bump_col[i], float(_bump[i]))
	_line(Vector2(-60, fs * 0.36), str(int(roundf(_shown[i]))), 120, fs, nc, HORIZONTAL_ALIGNMENT_CENTER, 9)
	draw_set_transform(Vector2.ZERO)
	if ahead:
		FrontArt.icon(self, "crown", c + Vector2(0, -57), 13.0, Color(0.1, 0.05, 0.0, 0.9))
		FrontArt.icon(self, "crown", c + Vector2(0, -58.5), 11.0, FrontArt.GOLD_BRIGHT)
	var nm: String = ("Warband" if game.coop and view.band.heroes() > 1 else "You") if is_mine else str(game.seat_name(game.target_seat))
	_line(c + Vector2(-76, -72), nm, 152, FrontArt.fit_size(_f(), nm, 140, 17), FrontArt.PAPER)
	# Rounds won.
	var most := crowns_shown()
	for w in range(most):
		var g := c + Vector2(-13 * (most - 1) + w * 26, 66)
		var got := int(sd.crowns) > w
		draw_circle(g, 10.5, Color(0.04, 0.03, 0.03, 0.9), true, -1.0, true)
		draw_circle(g, 10.5, FrontArt.GOLD if got else FrontArt.GOLD_DARK.darkened(0.25), false, 1.5, true)
		FrontArt.icon(self, "crown", g, 6.2, FrontArt.GOLD_BRIGHT if got else Color(1, 0.9, 0.7, 0.13))
	var out := bool(sd.passed)
	if game.coop and is_mine:
		for h in range(view.band.heroes()):
			out = out and bool(game.seat_state(h).passed)
	if out:
		var pr := Rect2(c + Vector2(-42, 27), Vector2(84, 24))
		_glass(pr, FrontArt.GOLD, 6)
		_line(pr.position + Vector2(0, 17), "Passed", 84, 14, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, 0)
	# What the shown card would make of it.
	var focus := view.focus_idx()
	if focus >= 0:
		var d := int(game.forecast(focus, game.shown_option(focus)).get("me" if is_mine else "rival", 0))
		if d != 0:
			var good := (d > 0) == is_mine
			var pr := Rect2(c + Vector2(-50, 28), Vector2(100, 27))
			_glass(pr, WIN if good else LOSE, 8)
			_line(pr.position + Vector2(0, 20), "%+d  =  %d" % [d, int(sd.power) + d], 100, 17, WIN if good else LOSE, HORIZONTAL_ALIGNMENT_CENTER, 0)

## Two rounds win a duel; at a bigger table all three count.
func crowns_shown() -> int:
	return FrontSim.DUEL_WIN_CROWNS if game.seat_ids.size() == 2 or game.coop else FrontSim.MAX_ROUNDS

func _draw_lead() -> void:
	var d := int(roundf(_shown[0])) - int(roundf(_shown[1]))
	var s := "Even" if d == 0 else ("Ahead by %d" % d if d > 0 else "Behind by %d" % -d)
	var r := Rect2(15, view.line_y - 14, 128, 28)
	var col := FrontArt.PAPER if d == 0 else (WIN if d > 0 else LOSE)
	_lead_rect = r
	_glass(r, col.darkened(0.35), 8)
	_line(r.position + Vector2(0, 19), s, r.size.x, 14, col, HORIZONTAL_ALIGNMENT_CENTER, 0)

func _draw_line_text(s: Vector2) -> void:
	var text := ""
	var icon := ""
	var col := FrontArt.PAPER
	var age := 1.0
	if not _say.is_empty():
		text = _say.text
		icon = _say.icon
		col = _say.col
		age = float(_say.t)
	else:
		var c := _coach()
		text = c[0]
		col = c[1]
		age = _turn_t
	_line_rect = Rect2()
	if text == "" or not _ann.is_empty():
		return
	var mid := (view.row_rect(true, 0).get_center().x)
	var room := s.x - FrontView.LEFT - FrontView.RIGHT - 30.0
	var fs := FrontArt.fit_size(_f(), text, room - 60.0, 18)
	var w := _f().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 40.0 + (24.0 if icon != "" else 0.0)
	var k := 1.0 + 0.08 * maxf(0.0, 1.0 - age * 7.0)
	_line_rect = Rect2(mid - w * 0.5, view.line_y - 17, w, 34)
	draw_set_transform(Vector2(mid, view.line_y), 0.0, Vector2.ONE * k)
	var r := Rect2(-w * 0.5, -17, w, 34)
	_glass(r, col.darkened(0.3), 9)
	var x := r.position.x + 20.0
	if icon != "":
		FrontArt.icon(self, icon, Vector2(x + 6, 0), 9.0, col)
		x += 24.0
	_line(Vector2(x, fs * 0.35), text, -1, fs, col.lerp(Color.WHITE, 0.25), HORIZONTAL_ALIGNMENT_LEFT, 0)
	draw_set_transform(Vector2.ZERO)

## [text, colour]: what the player can do now, when nothing is happening.
func _coach() -> Array:
	if game.coop:
		return view.band.coach()
	if game.phase != FrontServer.Phase.PLAY:
		return ["", FrontArt.PAPER]
	var my_sd: Dictionary = game.seat_state(game.my_seat)
	var rv_sd: Dictionary = game.seat_state(game.target_seat)
	if my_sd.is_empty() or rv_sd.is_empty():
		return ["", FrontArt.PAPER]
	if bool(my_sd.get("done", false)):
		var by := int(my_sd.power) - int(rv_sd.power)
		return ["%s Waiting for the other duels." % ("This round is yours!" if by > 0 else ("A tie: you both take the round." if by == 0 else "%s takes this round." % game.seat_name(game.target_seat))), WIN if by >= 0 else LOSE]
	if bool(my_sd.get("passed", false)):
		return ["You passed. Your %d Power stands while your rival finishes." % int(my_sd.power), FrontArt.PAPER_WARM]
	if not game.can_act():
		return ["%s is thinking" % str(game.seat_name(game.target_seat)), Color("#cbb896")]
	if game.aiming and not game.aim_opts.is_empty():
		return ["%s: choose a target. Right-click to cancel." % str(FrontCards.get_card(int(game.hand[game.cursor])).name), LOSE]
	if game.hand.is_empty():
		return ["Your hand is empty. Pass to end your round.", FrontArt.GOLD_BRIGHT]
	if bool(my_sd.get("again", false)) and view._hover_hand < 0:
		return ["The drums roll on: play another card", FrontArt.GOLD_BRIGHT]
	if int(my_sd.get("plays_left", -1)) == 1 and view._hover_hand < 0:
		return ["The Last Bell has rung: this is your final card. Get past %d Power." % int(rv_sd.power), LOSE]
	if bool(rv_sd.get("passed", false)):
		var lead := int(my_sd.power) - int(rv_sd.power)
		if lead > 0:
			return ["%s has passed and you lead. Pass now to win the round and save your cards!" % game.seat_name(game.target_seat), WIN]
		return ["%s has passed. Get past %d Power to win the round." % [game.seat_name(game.target_seat), int(rv_sd.power)], FrontArt.GOLD_BRIGHT]
	var hi := view._hover_hand
	if hi >= 0 and hi < game.hand.size():
		var d := FrontCards.get_card(int(game.hand[hi]))
		if bool(game.forecast(hi).get("cancelled", false)):
			return ["%s would be cancelled by a Rune Ward there." % str(d.name), LOSE]
		return [str(d.desc), FrontArt.PAPER]
	return ["Your turn: play one card, or pass", FrontArt.GOLD_BRIGHT]

func _button(r: Rect2, title: String, sub: String, base: Color, on: bool, glow := 0.0, ci: CanvasItem = self) -> void:
	var hot := on and r.has_point(view._mouse)
	if glow > 0.0:
		ci.draw_texture_rect(FrontArt.fx("glow"), r.grow(46.0), false, Color(base.lightened(0.3), glow))
	FrontArt.draw_round_rect(ci, Rect2(r.position + Vector2(0, 5), r.size), Color(0, 0, 0, 0.55), 12)
	FrontArt.draw_round_rect(ci, r, base.darkened(0.45), 12, FrontArt.GOLD_BRIGHT if hot else (FrontArt.GOLD if on else FrontArt.GOLD_DARK.darkened(0.45)), 3.0)
	FrontArt.draw_round_rect(ci, Rect2(r.position + Vector2(4, 4), Vector2(r.size.x - 8, r.size.y * 0.52)), Color(base.lightened(0.22 if hot else 0.05), 0.75), 9)
	var one := sub == ""
	_line(r.position + Vector2(0, r.size.y * (0.64 if one else 0.47)), title, r.size.x, FrontArt.fit_size(_f(), title, r.size.x - 18, 25), FrontArt.PAPER if on else Color("#8d7c66"), HORIZONTAL_ALIGNMENT_CENTER, 5, ci)
	if not one:
		_line(r.position + Vector2(0, r.size.y - 11), sub, r.size.x, FrontArt.fit_size(_f(), sub, r.size.x - 14, 12), FrontArt.PAPER_WARM if on else Color("#75654f"), HORIZONTAL_ALIGNMENT_CENTER, 3, ci)

func _draw_buttons(s: Vector2) -> void:
	var my_sd: Dictionary = game.seat_state(game.my_seat)
	var rv_sd: Dictionary = game.seat_state(game.target_seat)
	var on: bool = game.can_act()
	var wins: bool = on and bool(rv_sd.get("passed", false)) and int(my_sd.get("power", 0)) > int(rv_sd.get("power", 0))
	if wins:
		_button(view._pass_rect, "Win round", "Pass and save cards  [P]", Color("#2f9a4a"), true, 0.45 + 0.15 * sin(_t * 5.0))
	else:
		_button(view._pass_rect, "Pass", "Stop for this round  [P]" if on else ("You passed" if bool(my_sd.get("passed", false)) else "Not your turn"), Color("#a33a26") if on else Color("#3b302a"), on, 0.16 if on else 0.0)
	if view._swap_rect.size.x > 0.0:
		var id := int(game.hand[clampi(game.cursor, 0, game.hand.size() - 1)])
		_button(view._swap_rect, "Swap card", "%s  [R]  %d left" % [FrontArt.board_label(id), int(my_sd.get("rerolls_left", 0))], Color("#2b62a8"), true)
	# The deck, as thick as it is.
	var tex := FrontFaces.back(int(my_sd.get("faction", 0)))
	var c := view.deck_spot() + Vector2(8, 8)
	if tex != null:
		for i in range(clampi(int(game.deck_left / 2.0) + 1, 1, 5)):
			draw_texture_rect(tex, Rect2(c + Vector2(-33 - i * 1.5, -46 - i * 2.5), Vector2(66, 91)), false, Color(0.5, 0.5, 0.5) if i % 2 == 0 else Color(0.85, 0.85, 0.85))
		_line(c + Vector2(-46, 12), str(int(game.deck_left)), 86, 26, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 7)
		_line(c + Vector2(-126, 36), "Used %d" % game.discard.size(), 80, 12, Color("#cbb896"), HORIZONTAL_ALIGNMENT_CENTER, 3)

## The card under the mouse, large, and what its words mean.
func _draw_detail(s: Vector2) -> void:
	var id := -1
	var u: FrontUnit = view.units.get(view.hover_uid)
	var idx := view._hover_hand
	if u != null:
		id = u.cid
	elif idx >= 0 and idx < game.hand.size() and not game.aiming:
		id = int(game.hand[idx])
	if id < 0:
		return
	var d := FrontCards.get_card(id)
	var x := s.x - FrontView.RIGHT + 12.0
	var w := FrontView.RIGHT - 24.0
	var y := FrontView.TOP + 8.0
	if u != null:
		var tex: Texture2D = FrontFaces.cards.get(id)
		if tex != null:
			var h := w * FrontArt.CARD_H / FrontArt.CARD_W
			draw_texture_rect(tex, Rect2(x, y, w, h), false)
			y = view._pass_rect.end.y + 12.0
	else:
		y = view._pass_rect.end.y + 12.0
	if game.coop:
		y = view.band.cry_rect.end.y + 10.0
	var notes: Array = []
	if u != null:
		if u.flag.a > 0.0:
			notes.append(["Played by %s" % ("you" if int(u.data.owner) == int(game.my_seat) else str(game.seat_name(int(u.data.owner)))), "It fights for all of you.", u.flag.lightened(0.3)])
		var eff := int(u.data.eff) if u.data.has("eff") else int(u.data.power)
		if eff != int(u.data.base):
			notes.append(["Power %d" % eff, "Printed %d" % int(u.data.base), WIN if eff > int(u.data.base) else LOSE])
		if bool(u.data.get("shield", false)):
			notes.append(["Shield up", "The next hit does nothing.", Color("#a4d8ff")])
		if bool(u.data.get("ward", false)):
			notes.append(["Rune Ward", "Cancels the next enemy spell on this row.", Color("#a4d8ff")])
		if bool(u.data.get("marked", false)):
			notes.append(["Marked", "Every strike hits it for 2 more.", LOSE])
		if bool(u.data.get("carry", false)):
			notes.append(["Keep", "Stays for the next round%s." % (" with %d Power" % int(u.data.keep) if int(u.data.get("keep", 0)) > 0 else ""), FrontArt.GOLD_BRIGHT])
		if int(u.data.get("timer", 0)) > 0:
			notes.append(["Hatches in %d" % int(u.data.timer), "+%d Power at the end of its owner's turn." % FrontSim.SEED_GROWTH, WIN])
		if FrontCards.base(id) in [FrontCards.C_SENTINEL, FrontCards.C_PHOENIX, FrontCards.C_BEAR]:
			notes.append([str(d.name), str(d.desc), FrontArt.PAPER_WARM])
	if notes.is_empty():
		for kw: String in d.keywords:
			notes.append([kw.capitalize(), str(FrontCards.KEYWORD_HELP.get(kw, "")), FrontArt.keyword_color(kw).lightened(0.45)])
		notes.append(["Front row" if int(d.row) == 0 else "Back row", "Hit first by most strikes." if int(d.row) == 0 else "Safe from Front strikes while the Front holds.", FrontArt.PAPER_WARM] if int(d.kind) == FrontCards.Kind.UNIT else ["Spell" if int(d.kind) == FrontCards.Kind.SPELL else "Weather", "Leaves no unit behind.", FrontArt.PAPER_WARM])
	var bottom := s.y - 128.0
	for n: Array in notes:
		var lines := FrontArt.wrap(FrontArt.body_font(), n[1], w - 20.0, 12)
		var h := 25.0 + lines.size() * 14.0
		if y + h > bottom:
			break
		_glass(Rect2(x, y, w, h), (n[2] as Color).darkened(0.4), 8)
		_line(Vector2(x + 10, y + 17), n[0], w - 20, 14, n[2], HORIZONTAL_ALIGNMENT_LEFT, 0)
		for i in range(lines.size()):
			draw_string(FrontArt.body_font(), Vector2(x + 10, y + 32 + i * 14), lines[i], HORIZONTAL_ALIGNMENT_LEFT, w - 16, 12, FrontArt.PAPER_WARM)
		y += h + 6.0

## Three lines for someone who has never played, gone after the first card.
func _draw_guide(_s: Vector2) -> void:
	if game.phase != FrontServer.Phase.PLAY or game.has_played_once or int(game.state.get("round", 0)) != 1 or not _ann.is_empty() or view.focus_idx() >= 0:
		return
	if game.coop and (int(game.state.war.turn) > 1 or not view._row_units(true, 1).is_empty() or view._reserve == [true, 1]):
		return
	if not game.coop and int(game.seat_state(game.my_seat).get("power", 0)) + int(game.seat_state(game.target_seat).get("power", 0)) > 0:
		return
	var many: bool = game.seat_ids.size() > 2
	var steps := [
		["crown", "Hold the most Power", "than your rival. Each round brings a new one." if many else "when both have passed. Win two rounds."],
		["blades", "Play one card a turn", "Click it, or drag it onto its target."],
		["lock", "Pass to save cards", "You get only 2 more for each new round."],
	]
	if game.coop:
		steps = view.band.guide()
	var a := view.row_rect(true, 1 if game.coop else 0)
	var w := (a.size.x - 110.0) / 3.0
	for i in range(3):
		var r := Rect2(a.position.x + 78.0 + i * (w + 8.0), a.get_center().y - 36.0, w, 72)
		_glass(r, FrontArt.GOLD_DARK, 10)
		FrontArt.icon(self, steps[i][0], r.position + Vector2(24, 36), 12.0, FrontArt.GOLD_BRIGHT)
		_line(r.position + Vector2(48, 27), steps[i][1], w - 54, 16, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 0)
		var y := 45.0
		for l in FrontArt.wrap(FrontArt.body_font(), steps[i][2], w - 58.0, 13):
			draw_string(FrontArt.body_font(), r.position + Vector2(48, y), l, HORIZONTAL_ALIGNMENT_LEFT, w - 50, 13, FrontArt.PAPER_WARM)
			y += 15.0

func _ordinal(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n, "th")]

# --- On top of everything ----------------------------------------------------------------

func _draw_over() -> void:
	if game == null:
		return
	var s := size
	match int(game.phase):
		FrontServer.Phase.WARMUP:
			_headline(s * 0.5, "To the front", FrontArt.GOLD_BRIGHT, "%d seats. Starting in %.0f. Press Space to begin now." % [game.roster.size(), maxf(0.0, game.phase_left)], 1.0, 1.0)
		FrontServer.Phase.ROUND_END, FrontServer.Phase.RESULTS:
			if not game.is_playing_back() and not game.coop:
				_draw_result(s)
	if not _ann.is_empty():
		var t := float(_ann.t)
		var fade := minf(clampf(t / 0.16, 0.0, 1.0), clampf((float(_ann.dur) - t) / 0.3, 0.0, 1.0))
		_headline(Vector2(s.x * 0.5, view.line_y), _ann.title, _ann.col, _ann.sub, fade, 1.0 + 0.7 * pow(maxf(0.0, 1.0 - t * 4.5), 2.0) + t * 0.012)

func _headline(c: Vector2, title: String, col: Color, sub: String, fade: float, k: float) -> void:
	var s := size
	for i in range(7):
		var u := absf(i - 3) / 3.5
		over.draw_rect(Rect2(0, c.y - 74 + i * 21, s.x, 21), Color(0.02, 0.012, 0.015, (0.80 - 0.42 * u * u) * fade))
	var g := FrontArt.fx("glow")
	over.draw_texture_rect(g, Rect2(c - Vector2(430, 130), Vector2(860, 260)), false, Color(col.darkened(0.15), 0.30 * fade))
	for y in [-74.0, 72.0]:
		over.draw_texture_rect(FrontArt.fx("streak"), Rect2(c.x - 560, c.y + y - 7, 1120, 14), false, Color(col, 0.95 * fade))
	over.draw_set_transform(c, 0.0, Vector2.ONE * k)
	_line(Vector2(-600, 12), title, 1200, 62, Color(col.lightened(0.2), fade), HORIZONTAL_ALIGNMENT_CENTER, 12, over)
	over.draw_set_transform(Vector2.ZERO)
	_line(c + Vector2(-600, 48), sub, 1200, 19, Color(FrontArt.PAPER, fade), HORIZONTAL_ALIGNMENT_CENTER, 5, over)

func _draw_result(s: Vector2) -> void:
	var rows: Array = game.results
	var done: bool = game.phase == FrontServer.Phase.RESULTS
	var many := rows.size() > 2
	var place := 1
	for r: Dictionary in rows:
		if int(r.seat) == int(game.my_seat):
			place = int(r.place)
	var mine := int(game.seat_state(game.my_seat).get("power", 0))
	var theirs := int(game.seat_state(game.target_seat).get("power", 0))
	var good: bool = place == 1 if done else (mine > theirs)
	var tie := not done and mine == theirs
	var title := ""
	if done:
		title = ("Conquest won" if game.run.is_won() else "Conquest lost") if game.run != null and game.run.over else "Victory" if place == 1 else ("%s place" % _ordinal(place) if many else "Defeat")
	else:
		title = "Round tied" if tie else ("Round won" if good else "Round lost")
	var col := FrontArt.GOLD_BRIGHT if good or tie else LOSE
	var u := clampf(_panel_t / 0.45, 0.0, 1.0)
	var ease_u := 1.0 - pow(1.0 - u, 3.0)
	over.draw_rect(Rect2(Vector2.ZERO, s), Color(0.02, 0.012, 0.015, 0.66 * ease_u))
	var h := 200.0 + rows.size() * 40.0
	var c := Vector2(s.x * 0.5, s.y * 0.5)
	var top := c.y - h * 0.5 + 26.0
	if good:
		over.draw_set_transform(Vector2(c.x, top - 20))
		for i in range(18):
			var a := TAU / 18.0 * i + _t * 0.06
			var v := Vector2.from_angle(a)
			var n := v.orthogonal() * (0.10 + 0.05 * sin(i * 2.3))
			var far := 520.0 * ease_u
			over.draw_polygon(PackedVector2Array([Vector2.ZERO, (v + n) * far, (v - n) * far]), PackedColorArray([Color(1, 0.8, 0.35, 0.30), Color(1, 0.7, 0.2, 0), Color(1, 0.7, 0.2, 0)]))
		over.draw_set_transform(Vector2.ZERO)
	over.draw_texture_rect(FrontArt.fx("glow"), Rect2(c.x - 360, top - 150, 720, 260), false, Color(col.darkened(0.2), 0.4 * ease_u))
	over.draw_set_transform(Vector2(c.x, top), 0.0, Vector2.ONE * (1.0 + 0.8 * pow(1.0 - u, 2.0)))
	FrontArt.icon(over, "crown" if good or tie else "skull", Vector2(0, -78), 26.0, Color(col, u))
	_line(Vector2(-500, 0), title, 1000, 66, Color(col, u), HORIZONTAL_ALIGNMENT_CENTER, 13, over)
	over.draw_set_transform(Vector2.ZERO)
	var box := Rect2(c.x - 310, top + 24, 620, 26.0 + rows.size() * 40.0)
	box.position.y += 30.0 * (1.0 - ease_u)
	_glass(box, FrontArt.GOLD_DARK, 14, over)
	var y := box.position.y + 13.0
	for r: Dictionary in rows:
		var fc := FrontCards.faction_color(int(r.faction))
		var me: bool = int(r.seat) == int(game.my_seat)
		var line := Rect2(box.position.x + 12, y, box.size.x - 24, 36)
		FrontArt.draw_round_rect(over, line, Color(fc.darkened(0.55), 0.9 if me else 0.4), 8, FrontArt.GOLD if me else Color.TRANSPARENT, 1.6)
		_line(line.position + Vector2(14, 25), str(int(r.place)), 24, 20, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 3, over)
		_line(line.position + Vector2(46, 25), "You" if me else str(r.name), 170, 18, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 3, over)
		_line(line.position + Vector2(206, 24), FrontCards.faction_name(int(r.faction)).capitalize(), 90, 14, fc.lightened(0.45), HORIZONTAL_ALIGNMENT_LEFT, 3, over)
		var rp: Array = r.get("round_powers", [])
		for i in range(rp.size()):
			_line(line.position + Vector2(300 + i * 54, 25), str(int(rp[i])), 50, 19 if i == rp.size() - 1 else 15, FrontArt.PAPER if i == rp.size() - 1 else Color("#a8977a"), HORIZONTAL_ALIGNMENT_CENTER, 3, over)
		var most := crowns_shown()
		for i in range(most):
			FrontArt.icon(over, "crown", line.position + Vector2(572 - (most - 1 - i) * 28, 18), 10.0, FrontArt.GOLD_BRIGHT if int(r.crowns) > i else Color(1, 0.9, 0.7, 0.14))
		y += 40.0
	var final := bool(game.state.get("match_over", false))
	var label := "Play again" if done else ("See the result" if final else "Next round")
	var sub := "Space" if bool(game.state.get("no_timer", false)) else "Space, or in %.0f" % maxf(0.0, game.phase_left)
	if done and game.run != null:
		var run: FrontRun = game.run
		sub = "Space"
		if run.over:
			label = "Finish"
		elif not run.reward.is_empty():
			label = "Take reward"
		elif good:
			label = "Next duel"
		else:
			label = "Try again"
			sub = "One life left. Space"
	view._confirm_rect = Rect2(c.x - 120, box.end.y + 16, 240, 62)
	_button(view._confirm_rect, label, sub, Color("#a8761d"), true, 0.22 + 0.08 * sin(_t * 3.0), over)
