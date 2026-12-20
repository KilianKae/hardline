extends Control
## Tiltline's start screen card picture: a real generated board (a new one
## every few stars, each style in its own enamel), seen through a window
## that follows the ball as the rod carries it, tilting, to the lit star.
## Same interface as GamePreview: setup(game), `hot`; as GamePreview's
## child it reads `hot` from its parent. Boards build on a worker thread
## (TiltBoard.prefetch), so opening the start screen never waits on one.

const LIT := Color(1.0, 0.78, 0.3)
const DONE := Color(0.35, 0.95, 0.75)

var game := {}
var color := Color.WHITE
var hot := false
var _t := 0.0
var _board: TiltBoard
var _seed := 4242
var _star := 1
var _path := PackedVector2Array()
var _along := 0.0
var _ball := Vector2(0.23, 0.047)
var _slope := 0.0
var _sinking := 0.0
var _view_y := 0.0
## Height of board in the window (m): enough for the ball and its star.
var _view_h := 0.2
var _waiting := false

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#ffc93a")))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_new_board()

func _new_board() -> void:
	_seed += 1
	TiltBoard.prefetch(_seed, 1 + _seed % 6)
	TiltBoard.prefetch(_seed + 1, 1 + (_seed + 1) % 6)
	_waiting = true

## Takes the next board once its worker has built it (the old one stays up).
func _take_board() -> void:
	var b := TiltBoard.peek(_seed, 1 + _seed % 6)
	if b == null:
		return
	_board = b
	_waiting = false
	_star = 1
	_plan()

func _plan() -> void:
	_ball = Vector2(TiltBoard.START_MM) * 0.001
	_path = _board.path_to(_star, _ball)
	_along = 0.0
	_sinking = 0.0

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var parent := get_parent()
	if parent != null and parent.get("hot") != null:
		hot = bool(parent.get("hot"))
	if _waiting:
		_take_board()
	if _board == null or _waiting:
		return
	var dt := delta * (1.6 if hot else 1.0)
	_t += dt
	if _sinking > 0.0:
		_sinking -= dt
		if _sinking <= 0.0:
			_star += 1
			if _star > 3:
				_new_board()
			else:
				_plan()
	elif _path.size() > 1:
		_along += dt * 0.16
		var prev := _ball
		_ball = _point_at(_along)
		var vx := (_ball.x - prev.x) / maxf(dt, 0.001)
		_slope = lerpf(_slope, clampf(-vx * 1.6, -0.16, 0.16), minf(1.0, dt * 6.0))
		if _along >= _length():
			_sinking = 0.6
	else:
		_new_board()
	var goal := _board.target_pos(mini(_star, TiltBoard.TARGETS))
	var want_h := clampf(goal.y - _ball.y + 0.1, 0.2, 0.46)
	_view_h = lerpf(_view_h, want_h, minf(1.0, dt * 2.0))
	var want := _ball.y - 0.04
	_view_y = lerpf(_view_y, want, minf(1.0, dt * 3.0)) if _view_y != 0.0 else want
	queue_redraw()

func _length() -> float:
	var l := 0.0
	for i in range(1, _path.size()):
		l += _path[i].distance_to(_path[i - 1])
	return l

func _point_at(d: float) -> Vector2:
	var left := d
	for i in range(1, _path.size()):
		var seg := _path[i].distance_to(_path[i - 1])
		if left <= seg:
			return _path[i - 1].lerp(_path[i], left / maxf(seg, 0.0001))
		left -= seg
	return _path[_path.size() - 1]

func _draw() -> void:
	var s := size
	if _board == null or s.x <= 0.0:
		return
	var sc := minf(s.x / TiltSim.W, s.y / _view_h)
	var ox := maxf(0.0, s.x - TiltSim.W * sc - 12.0)
	var to_px := func(p: Vector2) -> Vector2: return Vector2(ox + p.x * sc, s.y - (p.y - _view_y) * sc)
	var base: Color = (TiltCabinet.THEMES[_board.style][1] as Color).lerp(TiltCabinet.THEMES[_board.style][2], 0.12)
	# The cabinet round the playfield, then the enamel.
	draw_rect(Rect2(Vector2.ZERO, s), Color("#17120e"))
	draw_rect(Rect2(ox - 4, 0, 4, s.y), color.darkened(0.3))
	draw_rect(Rect2(ox + TiltSim.W * sc, 0, 4, s.y), color.darkened(0.3))
	for i in range(6):
		draw_rect(Rect2(ox, s.y * i / 6.0, TiltSim.W * sc, s.y / 6.0 + 1), base.lerp(base.lightened(0.18), float(i) / 6.0), true)
	# Holes: plain ones dark with a lit rim, targets ringed, the lit one glowing.
	for i in range(_board.holes.size()):
		var p: Vector2 = to_px.call(_board.holes[i])
		var r := _board.radii[i] * sc
		if p.y < -r * 2 or p.y > s.y + r * 2:
			continue
		var k := _board.kinds[i]
		draw_circle(p, r, Color(0, 0, 0, 0.9))
		draw_arc(p, r, 0, TAU, 18, Color(1, 1, 1, 0.12), 1.0)
		if k > 0:
			var c := LIT if k == _star else (DONE if k < _star else Color(0.8, 0.82, 0.9, 0.55))
			if k == _star:
				var glow := 0.5 + 0.5 * sin(_t * 7.0)
				draw_circle(p, r * 1.9, Color(LIT, 0.12 + 0.12 * glow))
				draw_circle(p, r * 0.6, Color(LIT, 0.5 + 0.4 * glow))
			draw_arc(p, r * 1.25, 0, TAU, 20, c, 1.5)
	# The rod across the board through the ball's foot, and the ball.
	var bp: Vector2 = to_px.call(_ball)
	var br := TiltSim.BALL_R * sc
	var foot := bp + Vector2(0, br)
	if _sinking <= 0.0:
		var x1 := ox + TiltSim.W * sc
		var l := Vector2(ox, foot.y - _slope * (ox - foot.x))
		var rr := Vector2(x1, foot.y - _slope * (x1 - foot.x))
		draw_line(l, rr, Color("#9aa0ac"), 2.5)
		draw_line(l + Vector2(0, -1), rr + Vector2(0, -1), Color(1, 1, 1, 0.35), 1.0)
		draw_circle(bp + Vector2(1, 1.5), br, Color(0, 0, 0, 0.35))
		draw_circle(bp, br, Color("#cfd4dc"))
		draw_circle(bp + Vector2(-br * 0.35, -br * 0.35), br * 0.35, Color.WHITE)
	else:
		var f := clampf(_sinking / 0.6, 0.0, 1.0)
		draw_circle(bp, br * f, Color("#cfd4dc", f))
	# Style name, bottom right, as on the machine.
	var font := ThemeDB.fallback_font
	if ox > 50.0:
		# The name shrinks to fit the strip left of the board (ARCHIPELAGO, HERRINGBONE).
		var nm := _board.board_name()
		var fs := 12
		while fs > 7 and font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > ox - 14:
			fs -= 1
		draw_string(font, Vector2(8, s.y - 10), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(color, 0.85))
		draw_string(font, Vector2(8, s.y - 26), "BOARD %d" % _board.number, HORIZONTAL_ALIGNMENT_LEFT, ox - 14, 10, Color(1, 1, 1, 0.5))
		draw_string(font, Vector2(8, 18), "STAR %d" % mini(_star, 10), HORIZONTAL_ALIGNMENT_LEFT, ox - 14, 11, Color(LIT, 0.9))
	draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.35), false, 2.0)
