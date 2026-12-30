class_name FrontHud
extends Control
## Everything written on Frontline's table: the two scores, lane totals, the line that says
## what is happening, the buttons, and the round and match screens (`over`, on top).

const WIN := Color("#9dff8f")
const LOSE := Color("#ff9080")
const BLOOD := Color("#ff6248")   # the large words of a loss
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
var _rank := [0.5, 0.5]     # how each medal looks: 0 iron (behind), 0.5 bronze, 1 gold (ahead)
var _power := [0, 0]        # last seen, so every change makes the number jump
var _lift := [0.0, 0.0]     # the numbers make room for a plaque under them
var _tug := 0.0             # the marker under "Ahead by": -1 theirs, 1 mine
var _clock_full := 1.0      # what the running clock started at
var _clock_last := 0.0
var _parts := {}            # name -> Texture2D from assets/frontline/hud
static var _slice_idx := PackedInt32Array()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.draw.connect(_draw_over)
	# The metal is baked at three times its size.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	over.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

## One plain line in the middle of the table: who did what, to whom.
func tell(text: String, icon := "", col := FrontArt.PAPER) -> void:
	_say = {"text": text, "icon": icon, "col": col, "t": 0.0}

func announce(title: String, sub: String, col := FrontArt.GOLD_BRIGHT, dur := 2.1) -> void:
	_ann = {"title": title, "sub": sub, "col": col, "t": 0.0, "dur": dur}

## A headline is over the table.
func announcing() -> bool:
	return not _ann.is_empty()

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
		if int(p) != int(_power[i]):
			bump(i == 0, int(p) - int(_power[i]))
			_power[i] = int(p)
	var lead := roundf(_shown[0]) - roundf(_shown[1])
	for i in range(2):
		_rank[i] = move_toward(_rank[i], 0.5 + 0.5 * signf(lead if i == 0 else -lead), delta * 2.5)
	_tug = lerpf(_tug, clampf(lead / 15.0, -1.0, 1.0), 1.0 - exp(-delta * 6.0))
	var clock := _clock()
	if clock > _clock_last + 0.5 or _clock_full < clock:
		_clock_full = maxf(1.0, clock)
	_clock_last = clock
	_panel_t = 0.0 if int(game.phase) != _panel_phase else _panel_t + delta
	_panel_phase = int(game.phase)
	queue_redraw()
	over.queue_redraw()

func _f() -> Font:
	return FrontArt.title_font()

func _line(at: Vector2, s: String, w: float, size_px: int, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, outline := 4, ci: CanvasItem = self) -> void:
	FrontArt.text(ci, _f(), at, s, align, w, size_px, col, outline)

## A baked piece of the table's metal (tools/gen_frontline_hud.gd).
func _part(what: String) -> Texture2D:
	if not _parts.has(what):
		_parts[what] = load("res://assets/frontline/hud/%s.png" % what)
	return _parts[what]

## A round or fixed piece, `px` table units across its whole picture.
func _piece(ci: CanvasItem, what: String, c: Vector2, px: Vector2, col := Color.WHITE) -> void:
	ci.draw_texture_rect(_part(what), Rect2(c - px * 0.5, px), false, col)

## A piece stretched over `r` with its corners kept, in one draw call. `tile` is its picture's
## size, `pad` the shadow around it, `corner` what is never stretched (all in table units).
func _slice(ci: CanvasItem, what: String, r: Rect2, tile: float, pad: float, corner: float, col: Color) -> void:
	if _slice_idx.is_empty():
		for y in range(3):
			for x in range(3):
				var i := y * 4 + x
				_slice_idx.append_array([i, i + 1, i + 5, i, i + 5, i + 4])
	var k := minf(1.0, minf(r.size.x, r.size.y) * 0.5 / (corner - pad))
	var inner := Vector2.ONE * (corner - pad) * k
	var cut := Vector2.ONE * corner / tile
	for a in range(2):
		# Too short to stretch: the halves meet in the middle, never squeezed into a blur.
		var h := r.size[a] * 0.5
		if k >= 1.0 and h < tile * 0.5 - pad:
			inner[a] = h
			cut[a] = (h + pad) / tile
	var xs := [r.position.x - pad * k, r.position.x + inner.x, r.end.x - inner.x, r.end.x + pad * k]
	var ys := [r.position.y - pad * k, r.position.y + inner.y, r.end.y - inner.y, r.end.y + pad * k]
	var us := [0.0, cut.x, 1.0 - cut.x, 1.0]
	var vs := [0.0, cut.y, 1.0 - cut.y, 1.0]
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for y in range(4):
		for x in range(4):
			pts.append(Vector2(xs[x], ys[y]))
			uvs.append(Vector2(us[x], vs[y]))
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), _slice_idx, pts, PackedColorArray([col]), uvs, PackedInt32Array(), PackedFloat32Array(), _part(what).get_rid())

## A forged trough with embers in it. `more` is what would be added; at the notch it is full.
func _gauge(ci: CanvasItem, r: Rect2, part: float, more := 0.0, heat := 0.0, col := Color("#ff8a2c"), notch := true) -> void:
	_slice(ci, "chip", r, 44, 8, 18, Color.WHITE)
	var box := r.grow(-2.0)
	var goal := box.size.x - (9.0 if notch else 0.0)
	var had := goal * clampf(part, 0.0, 1.0)
	if more > part:
		ci.draw_rect(Rect2(box.position, Vector2(goal * clampf(more, 0.0, 1.0), box.size.y)), Color(1.0, 0.86, 0.5, 0.40 + 0.18 * sin(_t * 6.0)))
	if had > 1.0:
		var hot := col.lerp(Color("#ffe08a"), 0.55).lerp(Color.WHITE, 0.6 * heat)
		var low := col.darkened(0.72).lerp(Color.WHITE, 0.4 * heat)
		var a := box.position
		var mid := a + Vector2(0, box.size.y * 0.36)
		var end := a + Vector2(0, box.size.y)
		var w := Vector2(had, 0)
		ci.draw_polygon(PackedVector2Array([a, a + w, mid + w, mid]), PackedColorArray([low.lightened(0.12), col, hot, col.darkened(0.12)]))
		ci.draw_polygon(PackedVector2Array([mid, mid + w, end + w, end]), PackedColorArray([col.darkened(0.12), hot, col.darkened(0.35), low]))
		var tip := mid + w
		ci.draw_texture_rect(FrontArt.fx("glow"), Rect2(tip - Vector2(1.2, 0.9) * r.size.y, Vector2(2.4, 1.8) * r.size.y), false, Color(col.lightened(0.3), 0.75))
		ci.draw_line(a + w, end + w, Color(1.0, 0.95, 0.75, 0.9), 1.4)
	_slice(ci, "button_rim", r.grow(1.0), 72, 10, 28, Color("#e0a552"))
	if notch:
		var g := Vector2(box.position.x + goal, r.position.y)
		var lit := part >= 1.0 or more >= 1.0
		ci.draw_line(g, g + Vector2(0, r.size.y), Color(0.05, 0.02, 0.01), 4.0)
		ci.draw_line(g + Vector2(0, 1), g + Vector2(0, r.size.y - 1), FrontArt.GOLD_BRIGHT if lit else FrontArt.GOLD, 1.8)
		for y: float in [0.0, r.size.y]:
			ci.draw_colored_polygon(PackedVector2Array([g + Vector2(-4.6, y), g + Vector2(0, y - 4.6), g + Vector2(4.6, y), g + Vector2(0, y + 4.6)]), Color(0.05, 0.02, 0.01))
			ci.draw_colored_polygon(PackedVector2Array([g + Vector2(-3, y), g + Vector2(0, y - 3), g + Vector2(3, y), g + Vector2(0, y + 3)]), FrontArt.GOLD_BRIGHT)

## Dark leather in a metal frame of the colour `edge`: every panel and chip on the table.
func _glass(r: Rect2, edge: Color, radius := 10.0, ci: CanvasItem = self) -> void:
	var rim := edge.lightened(0.12)
	if radius <= 8.0:
		_slice(ci, "chip", r, 44, 8, 18, Color(1, 1, 1, edge.a))
		_slice(ci, "chip_rim", r, 44, 8, 18, rim)
		return
	_slice(ci, "panel", r, 64, 10, 26, Color(1, 1, 1, edge.a))
	_slice(ci, "panel_rim", r, 64, 10, 26, rim)

func _draw() -> void:
	if game == null:
		return
	view._confirm_rect = Rect2()
	var s := size
	_draw_top(s)
	if game.phase == FrontServer.Phase.WARMUP or game.coop and int(game.phase) >= FrontServer.Phase.CAMP:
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

## A life: red while it beats, an empty dark one when lost.
func _heart(ci: CanvasItem, at: Vector2, r: float, on: bool) -> void:
	if not on:
		FrontArt.icon(ci, "heart", at + Vector2(0, 1), r * 1.28, Color(0.04, 0.02, 0.02, 0.92))
	FrontArt.icon(ci, "heart", at, r, Color("#ff5a48") if on else Color("#4a3a34"))

func _lives(ci: CanvasItem, at: Vector2, r: float) -> void:
	for i in range(FrontRun.LIVES):
		_heart(ci, at + Vector2(i * r * 2.6, 0), r, i < int(game.run.lives))

## A place for a won round: a dark hole the shape of a crown, or a shining crown on gold.
func _socket(ci: CanvasItem, c: Vector2, r: float, won: bool, a := 1.0) -> void:
	var px := Vector2.ONE * 36.0 * r / 11.7
	if won:
		ci.draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2.ONE * r * 2.2, Vector2.ONE * r * 4.4), false, Color(1.0, 0.75, 0.25, 0.42 * a))
	_piece(ci, "socket_won" if won else "socket", c, px, Color(1, 1, 1, a))
	if not won:
		FrontArt.icon(ci, "crown", c + Vector2(0, 1.0), r * 0.64, Color(0, 0, 0, 0.8 * a))
	FrontArt.icon(ci, "crown", c, r * (0.64 if won else 0.58), Color(Color("#fff2b0") if won else Color("#8d6c4f"), a))

func _clock() -> float:
	return maxf(0.0, float(game.turn_left if game.phase == FrontServer.Phase.PLAY else game.phase_left))

## The seconds left in a dial whose light runs out, red at the end.
func _draw_clock(c: Vector2) -> void:
	var left := _clock()
	var hurry: bool = left <= 4.0 and game.phase == FrontServer.Phase.PLAY
	var beat := maxf(0.0, 1.0 - fposmod(-left, 1.0) * 3.0) if hurry and left > 0.0 else 0.0
	var col: Color = Color("#ff5a40") if hurry else FrontArt.GOLD
	if hurry:
		draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2.ONE * 40, Vector2.ONE * 80), false, Color(col, 0.35 + 0.3 * beat))
	_piece(self, "dial", c, Vector2.ONE * 56.0)
	var part := clampf(left / _clock_full, 0.0, 1.0)
	draw_arc(c, 15.4, 0.0, TAU, 40, Color(1, 0.9, 0.7, 0.10), 2.6, true)
	if part > 0.004:
		draw_arc(c, 15.4, -PI * 0.5 - TAU * part, -PI * 0.5, 40, col, 2.8, true)
	_line(c + Vector2(-20, 6.6), "%d" % int(ceilf(left)), 40, 18 + int(3.0 * beat), LOSE.lightened(0.35) if hurry else FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 4)

func _draw_top(s: Vector2) -> void:
	_line(Vector2(18, 32), "Frontline", 150, 23, FrontArt.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	if game.coop and int(game.phase) >= FrontServer.Phase.CAMP:
		return  # FrontCamp has the screen
	var rd := maxi(1, int(game.state.get("round", 0)))
	# Rounds behind us are filled, the one we play burns, those to come are empty.
	for i in range(FrontSim.MAX_ROUNDS):
		var c := Vector2(146 + i * 23, 24.5)
		if i == rd - 1:
			draw_texture_rect(FrontArt.fx("glow"), Rect2(c - Vector2.ONE * 25, Vector2.ONE * 50), false, Color(1.0, 0.62, 0.18, 0.75 + 0.15 * sin(_t * 2.6)))
			_piece(self, "pip_now", c, Vector2.ONE * 44.0)
			continue
		_piece(self, "pip", c, Vector2.ONE * 34.0, Color.WHITE if i < rd else Color(0.8, 0.8, 0.85, 0.75))
		if i < rd:
			_piece(self, "pip_lit", c, Vector2.ONE * 25.0, Color(0.88, 0.80, 0.72))
	_line(Vector2(210, 30), "Round %d of %d" % [rd, FrontSim.MAX_ROUNDS], 130, 14, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 4)
	if game.run != null:
		# The duel's place in the run. At the result the run has already moved on.
		_line(Vector2(332, 30), "Duel %d of %d" % [_duel_no(), FrontRun.RIVALS.size()], 96, 14, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 4)
		_lives(self, Vector2(442, 25), 9.0)
	elif game.coop and not (game.war as Dictionary).is_empty():
		_line(Vector2(322, 22), "Act %d" % (int(game.war_act()) + 1), 84, 14, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT, 4)
		if int(game.war_stop()) >= 0:
			_line(Vector2(322, 38), str(FrontCampaign.STOPS[int(game.war_stop())].name), 84, 12, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_LEFT, 3)
		for i in range(int(game.war.max_lives)):
			_heart(self, Vector2(415 + i * 20, 25), 7.5, i < int(game.war.lives))
	_glass(Rect2(s.x - 84, 14, 30, 21), FrontArt.GOLD_DARK, 7)
	_line(Vector2(s.x - 84, 29), "Esc", 30, 12, FrontArt.PAPER_WARM, HORIZONTAL_ALIGNMENT_CENTER, 0)
	_line(Vector2(s.x - 50, 29), "Menu", 40, 13, Color("#dccaa8"), HORIZONTAL_ALIGNMENT_LEFT, 4)
	if not (game.coop and not game.timed) and not bool(game.state.get("no_timer", false)):
		_draw_clock(Vector2(s.x - 118, 25))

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
			if side == 1:
				draw_line(Vector2(r.get_center().x, r.position.y + 7), Vector2(r.get_center().x, r.end.y - 7), Color(1, 0.85, 0.6, 0.2), 1.0)
			_line(at + Vector2(0, 15), nm, 48, FrontArt.fit_size(_f(), nm, 46, 12), FrontCards.faction_color(int(sd.faction)).lightened(0.55), HORIZONTAL_ALIGNMENT_CENTER, 0)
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
	var col := FrontCards.faction_color(int(sd.faction))
	var hex := int((sd.hexes as Array)[row])
	# One forged tag: the row's mark on top, its Power, its name.
	var k := minf(1.0, r.size.y / 105.0)
	draw_set_transform(Vector2(r.position.x + 33.0, r.get_center().y + 0.5), 0.0, Vector2.ONE * k)
	_piece(self, "plaque_face", Vector2.ZERO, Vector2(80, 124), col.lightened(0.18))
	_piece(self, "plaque", Vector2.ZERO, Vector2(80, 124))
	FrontArt.row_icon(self, Vector2(0, -35), 8.2, row, FrontArt.PAPER)
	var n := str(int(roundf(_rows[i])))
	_line(Vector2(-30, 18), n, 60, 37 if n.length() < 3 else 27, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 7)
	_line(Vector2(-30, 44.6), ["Front", "Back"][row], 60, 13, FrontArt.PAPER, HORIZONTAL_ALIGNMENT_CENTER, 4)
	draw_set_transform(Vector2.ZERO)
	if row == 0 and bool(sd.get("snared", false)):
		var st := "Snare: %s next unit arrives with 1 Power" % ("your" if own else "their")
		st = _tag_fit(st, view.lane_span(own, row).x - r.position.x - 68.0)
		_tag(Vector2(r.position.x + 68.0, r.position.y - 7.0), st, "hook", Color("#a4d8ff"))
	if hex != FrontCards.Hex.NONE:
		var hc: Color = [Color.WHITE, Color("#ffb27a"), Color("#a4d8ff"), WIN, FrontArt.GOLD_BRIGHT][hex]
		var t: String = ["", "Wildfire: strongest burns, -1 each turn", "Blizzard: every unit -2", "Wild Bloom: units played here +1", "Sanctuary: shielded units +2"][hex]
		t = _tag_fit(t, r.end.x - 8.0 - view.lane_span(own, row).y)
		_tag(Vector2(r.end.x - _tag_w(t) - 8.0, r.position.y - 7.0), t, FrontArt.hex_icon(hex), hc)

## As much of a chip's text as fits beside the units: all of it, its name, or only the badge.
func _tag_fit(t: String, room: float) -> String:
	if _tag_w(t) <= room:
		return t
	var short := t.get_slice(":", 0)
	return short if _tag_w(short) <= room else ""

func _tag_w(t: String) -> float:
	return 26.0 if t == "" else _f().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 44.0

## A chip on a lane's edge: what lies on the lane, its badge a little larger than the chip.
func _tag(at: Vector2, t: String, icon: String, col: Color) -> void:
	if t != "":
		_glass(Rect2(at, Vector2(_tag_w(t), 22)), col.darkened(0.3), 7)
		_line(at + Vector2(32, 15.5), t, -1, 12, col.lightened(0.35), HORIZONTAL_ALIGNMENT_LEFT, 0)
	FrontArt.badge(self, icon, at + Vector2(13, 11), 13.5, col.darkened(0.15), col.lightened(0.25))

func _draw_crest(is_mine: bool) -> void:
	var sd: Dictionary = game.seat_state(game.my_seat if is_mine else game.target_seat)
	if sd.is_empty():
		return
	var i := 0 if is_mine else 1
	var c := crest(is_mine)
	var col := FrontCards.faction_color(int(sd.faction))
	var rank := float(_rank[i])
	var gold := clampf(rank * 2.0 - 1.0, 0.0, 1.0)
	var iron := clampf(1.0 - rank * 2.0, 0.0, 1.0)
	var hit := float(_bump[i])
	var glow := FrontArt.fx("glow")
	draw_texture_rect(glow, Rect2(c - Vector2.ONE * 105, Vector2.ONE * 210), false, Color(0, 0, 0, 0.8))
	if gold > 0.0:
		draw_texture_rect(glow, Rect2(c - Vector2.ONE * 100, Vector2.ONE * 200), false, Color(1.0, 0.70, 0.2, (0.36 + 0.08 * sin(_t * 2.2)) * gold))
	draw_set_transform(c, 0.0, Vector2.ONE * (1.0 + 0.03 * gold - 0.05 * iron + 0.07 * hit * hit))
	# Enamel in the faction's colour, its crest cut into it; dull on the side that is behind.
	var enamel := col.lerp(Color(col.v, col.v, col.v), 0.16 * iron).darkened(0.04 + 0.14 * iron)
	_piece(self, "enamel", Vector2.ZERO, Vector2.ONE * 96.0, enamel)
	# Cut deep enough to show around the number: a lit lower edge, a dark floor.
	FrontArt.emblem(self, int(sd.faction), Vector2(1.0, 1.4), 41.0, Color(col.lightened(0.62), 0.50 - 0.12 * iron))
	FrontArt.emblem(self, int(sd.faction), Vector2.ZERO, 41.0, Color(enamel.darkened(0.66), 0.88))
	var full := Vector2.ONE * 144.0
	if gold < 1.0:
		_piece(self, "ring_iron" if iron >= 1.0 else "ring_bronze", Vector2.ZERO, full)
		if iron > 0.0 and iron < 1.0:
			_piece(self, "ring_iron", Vector2.ZERO, full, Color(1, 1, 1, iron))
	if gold > 0.0:
		_piece(self, "ring_gold", Vector2.ZERO, full, Color(1, 1, 1, gold))
		draw_set_transform(c, _t * 0.8, Vector2.ONE * (1.03 + 0.07 * hit * hit))
		_piece(self, "sheen", Vector2.ZERO, full, Color(1, 1, 1, 0.8 * gold))
	if hit > 0.0:
		draw_set_transform(c, 0.0, Vector2.ONE)
		var wave := Vector2.ONE * (126.0 + 80.0 * (1.0 - hit))
		draw_texture_rect(FrontArt.fx("ring"), Rect2(-wave * 0.5, wave), false, Color(_bump_col[i], 0.8 * hit))
	var out := bool(sd.passed)
	if game.coop and is_mine:
		for h in range(view.band.heroes()):
			out = out and bool(game.seat_state(h).passed)
	# What the shown card would make of it.
	var focus := view.focus_idx()
	var d := int(game.forecast(focus, game.shown_option(focus)).get("me" if is_mine else "rival", 0)) if focus >= 0 else 0
	_lift[i] = move_toward(_lift[i], 1.0 if out or d != 0 else 0.0, get_process_delta_time() * 8.0)
	draw_set_transform(c - Vector2(0, 7.0 * float(_lift[i])), 0.0, Vector2.ONE * (1.0 - 0.08 * float(_lift[i]) + 0.42 * hit * hit))
	var fs := 56 if float(_shown[i]) < 100.0 else 43
	var nc: Color = FrontArt.PAPER.lerp(_bump_col[i], minf(1.0, hit * 1.3))
	_line(Vector2(-60, fs * 0.35), str(int(roundf(_shown[i]))), 120, fs, nc, HORIZONTAL_ALIGNMENT_CENTER, 12)
	draw_set_transform(Vector2.ZERO)
	if gold > 0.0:
		var up := 1.0 + 0.5 * (1.0 - gold)
		FrontArt.icon(self, "crown", c + Vector2(0, -57), 13.5 * up, Color(FrontArt.GOLD_BRIGHT, gold))
	var nm: String = ("Warband" if game.coop and view.band.heroes() > 1 else "You") if is_mine else str(game.war_foe().get("name", game.seat_name(game.target_seat)))
	_line(c + Vector2(-76, -74), nm, 152, FrontArt.fit_size(_f(), nm, 140, 17), FrontArt.PAPER)
	# Rounds won.
	var most := crowns_shown()
	for w in range(most):
		_socket(self, c + Vector2(-14.0 * (most - 1) + w * 28.0, 67), 12.5, int(sd.crowns) > w)
	if d != 0:
		var good := (d > 0) == is_mine
		var pr := Rect2(c + Vector2(-52, 27), Vector2(104, 27))
		_glass(pr, WIN if good else LOSE, 8)
		_line(pr.position + Vector2(0, 20), "%+d  =  %d" % [d, int(sd.power) + d], 104, 18, WIN.lightened(0.2) if good else LOSE.lightened(0.25), HORIZONTAL_ALIGNMENT_CENTER, 0)
	elif out:
		var pr := Rect2(c + Vector2(-42, 29), Vector2(84, 24))
		_glass(pr, FrontArt.GOLD, 6)
		_line(pr.position + Vector2(0, 17), "Passed", 84, 14, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, 0)

## Two rounds win a duel; at a bigger table all three count.
func crowns_shown() -> int:
	return FrontSim.DUEL_WIN_CROWNS if game.seat_ids.size() == 2 or game.coop else FrontSim.MAX_ROUNDS

func _draw_lead() -> void:
	var d := int(roundf(_shown[0])) - int(roundf(_shown[1]))
	var s := "Even" if d == 0 else ("Ahead by %d" % d if d > 0 else "Behind by %d" % -d)
	var r := Rect2(13, view.line_y - 17, 132, 34)
	var col := FrontArt.PAPER_WARM if d == 0 else (WIN if d > 0 else LOSE)
	_lead_rect = r
	_glass(r, FrontArt.GOLD_DARK if d == 0 else col.darkened(0.3), 9)
	_line(r.position + Vector2(0, 18), s, r.size.x, 15, col.lightened(0.2), HORIZONTAL_ALIGNMENT_CENTER, 0)
	# A tug-of-war under the words: the stud leaves the middle for the side that leads.
	var m := Vector2(r.get_center().x, r.end.y - 9.0)
	var half := r.size.x * 0.5 - 15.0
	draw_line(m - Vector2(half, 0), m + Vector2(half, 0), Color(0, 0, 0, 0.9), 5.0)
	draw_line(m - Vector2(half, 0), m + Vector2(half, 0), Color(1, 0.85, 0.65, 0.20), 2.6)
	var to := m + Vector2(half * signf(_tug) * sqrt(absf(_tug)), 0)
	draw_line(m, to, col, 3.0)
	draw_line(m - Vector2(0, 4), m + Vector2(0, 4), Color(1, 0.85, 0.65, 0.5), 1.4)
	_piece(self, "pip_lit", to, Vector2.ONE * 26.0)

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
	_glass(r, col.darkened(0.25), 9)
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
	if not game.lesson_page().is_empty() and view._hover_hand < 0:
		return ["", FrontArt.PAPER]  # FrontCoach says it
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
	var ahead := int(my_sd.power) - int(rv_sd.power)
	if game.lesson != null and ahead >= FrontBot.PASS_LEAD:
		return ["You are far ahead. You could pass now, and let %s use up cards to catch you." % FrontLesson.RIVAL, WIN]
	return ["Your turn: play one card, or pass", FrontArt.GOLD_BRIGHT]

func _button(r: Rect2, title: String, sub: String, base: Color, on: bool, glow := 0.0, ci: CanvasItem = self) -> void:
	var hot := on and r.has_point(view._mouse)
	if glow > 0.0:
		ci.draw_texture_rect(FrontArt.fx("glow"), r.grow(46.0), false, Color(base.lightened(0.3), glow))
	_slice(ci, "button", r, 72, 10, 28, base.lightened(0.28 if hot else 0.10))
	_slice(ci, "button_rim", r, 72, 10, 28, FrontArt.GOLD_BRIGHT if hot else (FrontArt.GOLD if on else Color("#6d5a45")))
	var one := sub == ""
	_line(r.position + Vector2(0, r.size.y * (0.64 if one else 0.47)), title, r.size.x, FrontArt.fit_size(_f(), title, r.size.x - 22, 25 if r.size.y > 60.0 else 22), FrontArt.PAPER if on else Color("#8d7c66"), HORIZONTAL_ALIGNMENT_CENTER, 5, ci)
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
		_button(view._pass_rect, "Pass", "Stop for this round  [P]" if on else ("You passed" if bool(my_sd.get("passed", false)) else ("The cards are landing" if int(my_sd.get("turn", -1)) == int(game.my_seat) else "Not your turn")), Color("#a33a26") if on else Color("#3b302a"), on, 0.16 if on else 0.0)
	if view._swap_rect.size.x > 0.0:
		var id := int(game.hand[clampi(game.cursor, 0, game.hand.size() - 1)])
		_button(view._swap_rect, "Swap card", "%s  [R]  %d left" % [FrontArt.board_label(id), int(my_sd.get("rerolls_left", 0))], Color("#2b62a8"), true)
	view.draw_deck(self)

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
			notes.append(["Played by %s" % ("you" if int(u.data.owner) == int(game.my_seat) else str(game.seat_name(int(u.data.owner)))), "It fights for all of you.", u.flag.lightened(0.3), "hand"])
		var eff := int(u.data.eff) if u.data.has("eff") else int(u.data.power)
		if eff != int(u.data.base):
			notes.append(["Power %d" % eff, "Printed %d" % int(u.data.base), WIN if eff > int(u.data.base) else LOSE, "up" if eff > int(u.data.base) else "sword"])
		if bool(u.data.get("shield", false)):
			notes.append(["Shield up", "The next hit does nothing.", Color("#a4d8ff"), "shield"])
		if bool(u.data.get("ward", false)):
			notes.append(["Rune Ward", "Cancels the next enemy spell on this row.", Color("#a4d8ff"), "tower"])
		if bool(u.data.get("marked", false)):
			notes.append(["Marked", "Every strike hits it for 2 more.", LOSE, "target"])
		if bool(u.data.get("carry", false)):
			notes.append(["Keep", "Stays for the next round%s." % (" with %d Power" % int(u.data.keep) if int(u.data.get("keep", 0)) > 0 else ""), FrontArt.GOLD_BRIGHT, "lock"])
		if int(u.data.get("timer", 0)) > 0:
			notes.append(["Hatches in %d" % int(u.data.timer), "+%d Power at the end of its owner's turn." % FrontSim.SEED_GROWTH, WIN, "seed"])
		if FrontCards.base(id) == FrontCards.C_HILL_COMMANDER:
			var left := FrontSim.DRUID_TOTAL - int(u.data.get("given", 0))
			notes.append(["%d Power left to give" % left, "+1 to your 2 weakest Front allies each turn." if left > 0 else "It has given all it had.", WIN, "up"])
		if FrontCards.base(id) in [FrontCards.C_SENTINEL, FrontCards.C_PHOENIX, FrontCards.C_BEAR]:
			notes.append([str(d.name), str(d.desc), FrontArt.PAPER_WARM, "star" if (d.keywords as Array).is_empty() else FrontArt.keyword_icon(str(d.keywords[0]))])
	if notes.is_empty():
		for kw: String in d.keywords:
			notes.append([kw.capitalize(), str(FrontCards.KEYWORD_HELP.get(kw, "")), FrontArt.keyword_color(kw).lightened(0.45), FrontArt.keyword_icon(kw)])
		if int(d.kind) == FrontCards.Kind.UNIT:
			var front := int(d.row) == 0
			notes.append(["Front row" if front else "Back row", "Hit first by most strikes." if front else "Safe from Front strikes while the Front holds.", FrontArt.PAPER_WARM, "blades" if front else "bow"])
		else:
			var spell := int(d.kind) == FrontCards.Kind.SPELL
			notes.append(["Spell" if spell else "Weather", "Leaves no unit behind.", FrontArt.PAPER_WARM, "spell" if spell else FrontArt.hex_icon(FrontFaces._hex(d))])
	var bottom := s.y - 123.0
	for n: Array in notes:
		var lines := FrontArt.wrap(FrontArt.body_font(), n[1], w - 20.0, 12)
		var h := 25.0 + lines.size() * 14.0
		if y + h > bottom:
			break
		_glass(Rect2(x, y, w, h), (n[2] as Color).darkened(0.4), 8)
		var nc: Color = n[2]
		FrontArt.badge(self, n[3], Vector2(x + 14.5, y + 11.5), 10.5, nc.darkened(0.2), nc.lightened(0.3), nc.darkened(0.82))
		_line(Vector2(x + 30, y + 17), n[0], w - 36, FrontArt.fit_size(_f(), n[0], w - 38, 14), nc, HORIZONTAL_ALIGNMENT_LEFT, 0)
		for i in range(lines.size()):
			draw_string(FrontArt.body_font(), Vector2(x + 10, y + 32 + i * 14), lines[i], HORIZONTAL_ALIGNMENT_LEFT, w - 16, 12, FrontArt.PAPER_WARM)
		y += h + 4.0

## Three lines for someone who has never played, gone after the first card.
func _draw_guide(_s: Vector2) -> void:
	if game.lesson != null or game.phase != FrontServer.Phase.PLAY or game.has_played_once or int(game.state.get("round", 0)) != 1 or not _ann.is_empty() or view.focus_idx() >= 0:
		return
	if game.coop and (int(game.state.war.turn) > 1 or not view._row_units(true, 1).is_empty() or view._reserve == [true, 1]):
		return
	if not game.coop and int(game.seat_state(game.my_seat).get("power", 0)) + int(game.seat_state(game.target_seat).get("power", 0)) > 0:
		return
	var many: bool = game.seat_ids.size() > 2
	var steps := [
		["crown", "Hold the most Power", "than your rival. Each round brings a new one." if many else "when both have passed. Win two rounds."],
		["blades", "Play one card a turn", "Click it, or drag it onto its target."],
		["flag", "Pass to save cards", "You get only 2 more for each new round."],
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
	# Nearly solid behind the words, whatever burns there; soft above and below.
	var dark := Color(0.02, 0.012, 0.015, 0.93 * fade)
	var none := Color(dark, 0.0)
	over.draw_rect(Rect2(0, c.y - 74, s.x, 146), dark)
	for e: Array in [[-74.0, -112.0], [72.0, 110.0]]:
		over.draw_polygon(PackedVector2Array([Vector2(0, c.y + e[0]), Vector2(s.x, c.y + e[0]), Vector2(s.x, c.y + e[1]), Vector2(0, c.y + e[1])]), PackedColorArray([dark, dark, none, none]))
	var g := FrontArt.fx("glow")
	over.draw_texture_rect(g, Rect2(c - Vector2(430, 130), Vector2(860, 260)), false, Color(col.darkened(0.15), 0.20 * fade))
	for y in [-74.0, 72.0]:
		over.draw_texture_rect(FrontArt.fx("streak"), Rect2(c.x - 560, c.y + y - 7, 1120, 14), false, Color(col, 0.95 * fade))
	over.draw_set_transform(c, 0.0, Vector2.ONE * k)
	_line(Vector2(-600, 12), title, 1200, FrontArt.fit_size(_f(), title, 1040.0, 62), Color(col.lightened(0.2), fade), HORIZONTAL_ALIGNMENT_CENTER, 12, over)
	over.draw_set_transform(Vector2.ZERO)
	_line(c + Vector2(-600, 50), sub, 1200, 20, Color(FrontArt.PAPER, fade), HORIZONTAL_ALIGNMENT_CENTER, 7, over)

## Light behind a victory: soft beams that turn slowly.
func rays(ci: CanvasItem, c: Vector2, far: float, a: float) -> void:
	var on := Color(1.0, 0.8, 0.35, a)
	var off := Color(1.0, 0.7, 0.2, 0.0)
	for i in range(18):
		var v := Vector2.from_angle(TAU / 18.0 * i + _t * 0.06)
		var n := v.orthogonal() * (0.12 + 0.05 * sin(i * 2.3))
		var half := Color(on, a * 0.55)
		for side: float in [-1.0, 1.0]:
			# Bright along the middle, nothing at the edges and the far end.
			var e := v + n * 1.5 * side
			var near := c + v * far * 0.05
			var mid := c + v * far * 0.6
			ci.draw_primitive(PackedVector2Array([near, c + e * far * 0.05, mid]), PackedColorArray([on, off, half]), PackedVector2Array())
			ci.draw_primitive(PackedVector2Array([c + e * far * 0.05, c + e * far * 0.6, mid]), PackedColorArray([off, off, half]), PackedVector2Array())
			ci.draw_primitive(PackedVector2Array([mid, c + e * far * 0.6, c + v * far]), PackedColorArray([half, off, off]), PackedVector2Array())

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
		title = ("All six duels won" if game.run.is_won() else "The duels are lost") if game.run != null and game.run.over else "Victory" if place == 1 else ("%s place" % _ordinal(place) if many else "Defeat")
	else:
		title = "Round tied" if tie else ("Round won" if good else "Round lost")
	var col := FrontArt.GOLD_BRIGHT if good or tie else BLOOD
	var u := clampf(_panel_t / 0.45, 0.0, 1.0)
	var ease_u := 1.0 - pow(1.0 - u, 3.0)
	over.draw_rect(Rect2(Vector2.ZERO, s), Color(0.02, 0.012, 0.015, 0.66 * ease_u))
	var h := 200.0 + rows.size() * 40.0
	var c := Vector2(s.x * 0.5, s.y * 0.5)
	var top := c.y - h * 0.5 + 26.0
	if good:
		rays(over, Vector2(c.x, top - 20), 560.0 * ease_u, 0.42)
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
		FrontPlate.plate(over, line, fc.darkened(0.12 if me else 0.42), FrontPlate.Rim.GOLD if me else FrontPlate.Rim.IRON, FrontPlate.BRONZE.darkened(0.35))
		_line(line.position + Vector2(8, 25), str(int(r.place)), 24, 20, FrontArt.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER, 5, over)
		FrontPlate.crest(over, int(r.faction), line.position + Vector2(50, 18), 14.0)
		var nm := "You" if me else str(r.name)
		_line(line.position + Vector2(74, 25), nm, 150, FrontArt.fit_size(_f(), nm, 146, 18), FrontArt.PAPER, HORIZONTAL_ALIGNMENT_LEFT, 5, over)
		_line(line.position + Vector2(228, 24), FrontCards.faction_name(int(r.faction)).capitalize(), 70, 14, fc.lightened(0.6), HORIZONTAL_ALIGNMENT_LEFT, 4, over)
		var rp: Array = r.get("round_powers", [])
		for i in range(rp.size()):
			_line(line.position + Vector2(300 + i * 54, 26 if i == rp.size() - 1 else 25), str(int(rp[i])), 50, 23 if i == rp.size() - 1 else 16, FrontArt.PAPER if i == rp.size() - 1 else Color("#cbb896"), HORIZONTAL_ALIGNMENT_CENTER, 5, over)
		var most := crowns_shown()
		for i in range(most):
			_socket(over, line.position + Vector2(572 - (most - 1 - i) * 29, 18), 12.0, int(r.crowns) > i)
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
	if done and game.lesson != null:
		label = "Finish" if good else "Try again"
		sub = "Space"
	view._confirm_rect = Rect2(c.x - 120, box.end.y + 16, 240, 62)
	_button(view._confirm_rect, label, sub, Color("#a8761d"), true, 0.22 + 0.08 * sin(_t * 3.0), over)
