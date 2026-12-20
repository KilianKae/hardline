class_name TiltRivals
extends Control
## The other machines, live, in the space beside your own: on the left the
## two players just ahead of you (the nearest one is the machine your next
## star jolts), on the right the two just behind. Each is drawn from its
## cabinet: the board in its style's colours, the lit star, the rod and the
## ball, with place, name and score above. A machine flashes red when it is
## jolted and gold when its star jolts you.
##
## A jolt is drawn as an event (audit 4: a colour flash alone went unseen):
## a spark flies from the sender to the machine it hits (from the side of
## your own board when it is your star), then the mini board shakes, JOLT!
## is stamped on it and an arrow shows the ball's kick. If that ball is lost
## soon after, BALL LOST is stamped on it (TiltScene: a knockout).

const SIDE := 2
## Board pixels per metre is set from the screen height; these are the
## column's bounds as shares of the screen.
const TOP := 0.29
const BOTTOM_LEFT := 0.93
const BOTTOM_RIGHT := 0.93

var scene: Node
var _flash := {}   # id -> [seconds left, colour]
var _hit := {}     # id -> {t: seconds since it landed (negative: in flight), dir, col}
var _stamp := {}   # id -> [seconds left, text, colour]
var _zaps: Array = []   # {from: id or 0 for your board, to: id or 0, t, col}
var _rects := {}   # id -> Rect2 of its mini board, last frame
var _t := 0.0

const ZAP_TIME := 0.28

func _init(s: Node) -> void:
	scene = s
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## `id` was jolted (red), or jolted the player at this screen (gold).
func flash(id: int, col: Color) -> void:
	_flash[id] = [1.0, col]

## `id` was jolted by `from` (kick direction `dir`): a spark from the sender
## (your board's edge if it is you, or the sender's mini if it is shown) to
## the machine hit (its mini, or your board's edge), then the hit.
func jolt(id: int, from: int, dir: float) -> void:
	var col := TiltHud.GOLD if from == Net.local_id else UiTheme.ACCENT
	var src := 0 if from == Net.local_id else from
	var dst := 0 if id == Net.local_id else id
	var flies := (src == 0 or _rects.has(src)) and (dst == 0 or _rects.has(dst))
	if flies and _same_side(src, dst):
		_zaps.append({"from": src, "to": dst, "t": 0.0, "col": col})
	if id != Net.local_id:
		_hit[id] = {"t": -ZAP_TIME if flies else 0.0, "dir": dir, "col": col}

## `id`'s ball was lost right after a jolt.
func knockout(id: int, col: Color) -> void:
	_stamp[id] = [1.8, "BALL LOST", col]

func _process(delta: float) -> void:
	_t += delta
	for id: int in _flash.keys():
		_flash[id][0] -= delta
		if _flash[id][0] <= 0.0:
			_flash.erase(id)
	for id: int in _hit.keys():
		_hit[id].t += delta
		if _hit[id].t > 1.1:
			_hit.erase(id)
	for id: int in _stamp.keys():
		_stamp[id][0] -= delta
		if _stamp[id][0] <= 0.0:
			_stamp.erase(id)
	for z: Dictionary in _zaps:
		z.t += delta
	_zaps = _zaps.filter(func(z: Dictionary) -> bool: return z.t < ZAP_TIME + 0.1)
	visible = scene.phase != TiltServer.Phase.RESULTS and not scene.hud.board_big()
	if visible:
		queue_redraw()

func _draw() -> void:
	var rows: Array = scene.standings()
	var me := -1
	for i in range(rows.size()):
		if int(rows[i].id) == Net.local_id:
			me = i
	if me < 0 or rows.size() < 2:
		return
	var ahead: Array = []
	for i in range(me - 1, -1, -1):
		if ahead.size() < SIDE:
			ahead.append(i)
	var behind: Array = []
	for i in range(me + 1, rows.size()):
		if behind.size() < SIDE:
			behind.append(i)
	# Your next star's jolt goes to the one just ahead (the leader's: just behind).
	var target_i: int = ahead[0] if not ahead.is_empty() else behind[0]
	var vs := size
	_rects.clear()
	var font := UiTheme.bold_font()
	var col_w := vs.x * 0.5 - vs.y * 0.29 - 30.0
	# At most 0.36 of the screen tall: above them, the callouts (left) and the
	# banners and feed (right) have the side areas to themselves.
	var h := minf(vs.y * 0.36, (col_w - 16.0) * 0.5 / (TiltSim.W / TiltSim.H))
	h = maxf(h, 120.0)
	var w := h * TiltSim.W / TiltSim.H
	# Left: nearest first, next to your machine.
	for k in range(ahead.size()):
		var x := vs.x * 0.5 - vs.y * 0.29 - 14.0 - w - k * (w + 16.0)
		var y := vs.y * BOTTOM_LEFT - h
		_mini(rows, ahead[k], Rect2(x, y, w, h), font, ahead[k] == target_i)
	for k in range(behind.size()):
		var x := vs.x * 0.5 + vs.y * 0.29 + 14.0 + k * (w + 16.0)
		var y := vs.y * BOTTOM_RIGHT - h
		_mini(rows, behind[k], Rect2(x, y, w, h), font, behind[k] == target_i)
	for z: Dictionary in _zaps:
		_zap(z)

## Which side of your board a machine's mini is on (-1 left, 1 right, 0 yours).
func _side(id: int) -> int:
	if id == 0:
		return 0
	var r: Rect2 = _rects.get(id, Rect2())
	return -1 if r.get_center().x < size.x * 0.5 else 1

## A spark never crosses your board: only between machines on one side.
func _same_side(a: int, b: int) -> bool:
	var sa := _side(a)
	var sb := _side(b)
	return sa == 0 or sb == 0 or sa == sb

## Where a spark leaves or lands: a mini's centre, or the edge of your board
## on the other end's side, two thirds of the way down.
func _end_point(id: int, other: int) -> Vector2:
	if id != 0:
		return (_rects[id] as Rect2).get_center()
	var s := _side(other)
	var x := size.x * 0.5 + (size.y * 0.29 + 6.0) * (s if s != 0 else -1)
	return Vector2(x, size.y * 0.62)

func _zap(z: Dictionary) -> void:
	if (z.from != 0 and not _rects.has(z.from)) or (z.to != 0 and not _rects.has(z.to)):
		return
	var a := _end_point(z.from, z.to)
	var b := _end_point(z.to, z.from)
	var ctrl := (a + b) * 0.5 + Vector2(0.0, -maxf(60.0, a.distance_to(b) * 0.35))
	var k := clampf(z.t / ZAP_TIME, 0.0, 1.0)
	var col: Color = z.col
	if k >= 1.0:
		# Landed: a burst.
		var e: float = (float(z.t) - ZAP_TIME) / 0.1
		draw_arc(b, 10.0 + 30.0 * e, 0.0, TAU, 24, Color(col, 1.0 - e), 4.0, true)
		return
	var pts := PackedVector2Array()
	var k0 := maxf(0.0, k - 0.35)
	for i in range(9):
		var u := lerpf(k0, k, i / 8.0)
		pts.append(a.lerp(ctrl, u).lerp(ctrl.lerp(b, u), u))
	draw_polyline(pts, Color(col, 0.75), 5.0, true)
	draw_polyline(pts, Color(1.0, 1.0, 1.0, 0.8), 2.0, true)
	draw_circle(pts[pts.size() - 1], 8.0, Color.WHITE)
	draw_circle(pts[pts.size() - 1], 12.0, Color(col, 0.5))

func _mini(rows: Array, i: int, r: Rect2, font: Font, is_target: bool) -> void:
	var row: Dictionary = rows[i]
	var id := int(row.id)
	var cab: TiltCabinet = scene.cabinets.get(id)
	if cab == null or cab.board == null:
		return
	var b := cab.board
	var style := b.style if b.gen >= 2 else 0
	var theme: Array = TiltCabinet.THEMES[style]
	_rects[id] = r
	# Hit by a jolt: the machine shakes (after the spark lands).
	var hit: Dictionary = _hit.get(id, {})
	var ht := float(hit.get("t", -1.0))
	if ht >= 0.0:
		var kk := exp(-ht * 5.0)
		r.position += Vector2(float(hit.dir) * 8.0 * kk * cos(ht * 48.0), 3.0 * kk * sin(ht * 61.0))
	var s := r.size.y / TiltSim.H
	var to := func(p: Vector2) -> Vector2: return Vector2(r.position.x + p.x * s, r.end.y - p.y * s)
	# Plate, board, frame in the player's colour.
	draw_rect(r.grow(5.0), Color(0.02, 0.022, 0.035, 0.92))
	draw_rect(r, (theme[1] as Color).lerp(theme[2], 0.1))
	var fl: Array = _flash.get(id, [])
	var edge: Color = row.color
	var edge_w := 2.0
	if not fl.is_empty():
		var a := clampf(float(fl[0]), 0.0, 1.0)
		edge = (fl[1] as Color)
		edge_w = 2.0 + 5.0 * a
		draw_rect(r, Color(edge, 0.25 * a))
	draw_rect(r.grow(2.0), edge, false, edge_w)
	# Holes; the stars as rings: lit (pulsing), done, still to come.
	var pulse := 0.5 + 0.5 * sin(_t * 7.0)
	for j in range(b.holes.size()):
		var c: Vector2 = to.call(b.holes[j])
		var rad := maxf(1.5, b.radii[j] * s)
		var kind := b.kinds[j]
		draw_circle(c, rad, Color(0.0, 0.0, 0.0, 0.85))
		if kind > 0:
			var rc := Color(0.6, 0.2, 0.12, 0.8)
			if kind == cab.target:
				rc = TiltHud.GOLD.lerp(Color.WHITE, pulse * 0.4)
			elif kind < cab.target:
				rc = Color(0.35, 0.95, 0.75)
			draw_arc(c, rad + 1.5, 0.0, TAU, 20, rc, 2.0 if kind == cab.target else 1.2, true)
	# The rod and the ball.
	var pl: Vector2 = to.call(Vector2(0.0, cab._left))
	var pr: Vector2 = to.call(Vector2(TiltSim.W, cab._right))
	draw_line(pl, pr, Color(0.85, 0.85, 0.95), 2.0, true)
	if cab._state == TiltSim.Ball.ON_BAR or cab._state == TiltSim.Ball.SINKING:
		var bc: Vector2 = to.call(cab._ball_xy)
		draw_circle(bc, maxf(3.0, TiltSim.BALL_R * s * 1.3), Color(0.92, 0.94, 1.0))
		draw_arc(bc, maxf(3.0, TiltSim.BALL_R * s * 1.3) + 1.5, 0.0, TAU, 16, row.color, 1.5, true)
		# The kick: an arrow from the ball the way it was knocked, and a ring.
		if ht >= 0.0 and ht < 0.8:
			var a := 1.0 - ht / 0.8
			var d := signf(float(hit.dir))
			var tip := bc + Vector2(d * (14.0 + 14.0 * ht / 0.8), 0.0)
			var hc := Color(1.0, 0.35, 0.2, a)
			draw_line(bc + Vector2(d * 6.0, 0.0), tip, hc, 3.0, true)
			draw_colored_polygon(PackedVector2Array([tip + Vector2(d * 6.0, 0.0), tip + Vector2(0.0, -5.0), tip + Vector2(0.0, 5.0)]), hc)
			draw_arc(bc, 6.0 + 26.0 * ht, 0.0, TAU, 20, Color(hit.col, a), 2.5, true)
	# Place, name and score above; the jolt target marked.
	var fs := 15
	var line := "%s  %s" % [TiltHud.ordinal(i + 1), str(row.name)]
	draw_string(font, Vector2(r.position.x, r.position.y - 26.0), line, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs, Color.WHITE)
	var sub := "%s  ·  %d★" % [TiltHud.thousands(int(row.score)), TiltHud.stars_sunk(int(row.code))]
	draw_string(font, Vector2(r.position.x, r.position.y - 9.0), sub, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, 13, Color(0.75, 0.78, 0.86))
	# JOLT! / BALL LOST stamped across the board.
	var stamp: Array = _stamp.get(id, [])
	if not stamp.is_empty():
		_stamp_text(r, str(stamp[1]), stamp[2], clampf(float(stamp[0]) / 0.3, 0.0, 1.0), font)
	elif ht >= 0.0 and ht < 0.9:
		_stamp_text(r, "JOLT!", hit.col, clampf((0.9 - ht) / 0.3, 0.0, 1.0), font, ht)
	if is_target:
		var tag := "YOUR STARS JOLT"
		var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		# On the board's top edge: below it sits the footer hint (round 4).
		var tr := Rect2(r.position.x + (r.size.x - tw) * 0.5 - 6.0, r.position.y + 4.0, tw + 12.0, 20.0)
		draw_rect(tr, Color(0.55, 0.1, 0.06, 0.95))
		draw_string(font, Vector2(tr.position.x + 6.0, tr.position.y + 15.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.7))

## Big text across a mini board on a dark band, shrunk to fit its width;
## pops in over its first 0.12 s (`age`).
func _stamp_text(r: Rect2, text: String, col: Color, alpha: float, font: Font, age := 1.0) -> void:
	var fs := 30
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while tw > r.size.x - 12.0 and fs > 12:
		fs -= 2
		tw = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pop := 1.0 + 0.35 * maxf(0.0, 1.0 - age / 0.12)
	var c := r.get_center()
	var band := Rect2(r.position.x, c.y - fs * 0.75, r.size.x, fs * 1.5)
	draw_rect(band, Color(0.02, 0.02, 0.03, 0.8 * alpha))
	draw_set_transform(c, 0.0, Vector2(pop, pop))
	var base := Vector2(-tw * 0.5, fs * 0.35)
	draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.0, 0.0, 0.0, alpha))
	draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
