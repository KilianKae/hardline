class_name TiltRivals
extends Control
## The other machines, live, in the space beside your own: on the left the
## two players just ahead of you (the nearest one is the machine your next
## star jolts), on the right the two just behind. Each is drawn from its
## cabinet: the board in its style's colours, the lit star, the rod and the
## ball, with place, name and score above. A machine flashes red when it is
## jolted and gold when its star jolts you.

const SIDE := 2
## Board pixels per metre is set from the screen height; these are the
## column's bounds as shares of the screen.
const TOP := 0.29
const BOTTOM_LEFT := 0.93
const BOTTOM_RIGHT := 0.93

var scene: Node
var _flash := {}   # id -> [seconds left, colour]
var _t := 0.0

func _init(s: Node) -> void:
	scene = s
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## `id` was jolted (red), or jolted the player at this screen (gold).
func flash(id: int, col: Color) -> void:
	_flash[id] = [1.0, col]

func _process(delta: float) -> void:
	_t += delta
	for id: int in _flash.keys():
		_flash[id][0] -= delta
		if _flash[id][0] <= 0.0:
			_flash.erase(id)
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

func _mini(rows: Array, i: int, r: Rect2, font: Font, is_target: bool) -> void:
	var row: Dictionary = rows[i]
	var id := int(row.id)
	var cab: TiltCabinet = scene.cabinets.get(id)
	if cab == null or cab.board == null:
		return
	var b := cab.board
	var style := b.style if b.gen >= 2 else 0
	var theme: Array = TiltCabinet.THEMES[style]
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
	# Place, name and score above; the jolt target marked.
	var fs := 15
	var line := "%s  %s" % [TiltHud.ordinal(i + 1), str(row.name)]
	draw_string(font, Vector2(r.position.x, r.position.y - 26.0), line, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs, Color.WHITE)
	var sub := "%s  ·  %d★" % [TiltHud.thousands(int(row.score)), TiltHud.stars_sunk(int(row.code))]
	draw_string(font, Vector2(r.position.x, r.position.y - 9.0), sub, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, 13, Color(0.75, 0.78, 0.86))
	if is_target:
		var tag := "YOUR STARS JOLT"
		var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		# On the board's top edge: below it sits the footer hint (round 4).
		var tr := Rect2(r.position.x + (r.size.x - tw) * 0.5 - 6.0, r.position.y + 4.0, tw + 12.0, 20.0)
		draw_rect(tr, Color(0.55, 0.1, 0.06, 0.95))
		draw_string(font, Vector2(tr.position.x + 6.0, tr.position.y + 15.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.7))
