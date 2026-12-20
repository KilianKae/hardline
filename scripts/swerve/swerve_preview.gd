extends Control
## Swerveline's start-screen card picture (`preview` in Games.LIST): a live
## mini round. Three bots steer glowing lines round a freshly generated
## arena, slip through each other's gaps and crash in sparks; when one is
## left the floor clears and a new arena starts.

const COLS := [Color("#3af0ff"), Color("#ff4fb0"), Color("#ffd24a")]

var _sim: SwerveSim
var _bots: Array = []
var _rest := 0.0
var _acc := 0.0
var _sparks: Array = []   # [pos, vel, life, color]
var _font: Font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UiTheme.bold_font()
	_new_round()

func _new_round() -> void:
	var a := SwerveArena.generate(randi(), 3)
	# A card-sized arena: no obstacles crowding it.
	# As wide as the card's picture (about 2.7 : 1).
	a.size = Vector2(680, 250)
	a.obstacles = []
	a.shape = [SwerveArena.Shape.RECT, SwerveArena.Shape.STADIUM][randi() % 2]
	a._place_spawns(3, randf() * TAU, -0.2, 1.0)
	_sim = SwerveSim.new()
	_sim.start(a, [0, 1, 2], randi())
	_bots = [SwerveBot.new(1, randi()), SwerveBot.new(2, randi()), SwerveBot.new(1, randi())]
	_rest = 0.0

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and get_parent().get("hot") == true
	_acc += delta * (1.0 if hot else 0.7)
	var steps := 0
	while _acc >= SwerveSim.DT and steps < 4:
		_acc -= SwerveSim.DT
		steps += 1
		_tick()
	for s: Array in _sparks:
		s[0] = (s[0] as Vector2) + (s[1] as Vector2) * delta
		s[1] = (s[1] as Vector2) * pow(0.05, delta)
		s[2] = float(s[2]) - delta
	_sparks = _sparks.filter(func(s: Array) -> bool: return float(s[2]) > 0.0)
	queue_redraw()

func _tick() -> void:
	if _sim.over():
		_rest += SwerveSim.DT
		if _rest > 1.4:
			_new_round()
		return
	var turns := {}
	for h in _sim.heads:
		if h.alive:
			turns[h.slot] = (_bots[h.slot] as SwerveBot).think(_sim, h, SwerveSim.DT)
	_sim.step(turns)
	for e: Array in _sim.events:
		if int(e[0]) == SwerveSim.Ev.CRASH:
			for i in range(22):
				_sparks.append([e[3], Vector2.from_angle(randf() * TAU) * randf_range(40.0, 260.0), randf_range(0.3, 0.7), COLS[int(e[1]) % 3]])

func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#04060f"))
	if _sim == null:
		return
	var a := _sim.arena
	var k := minf((s.x - 8.0) / a.size.x, (s.y - 8.0) / a.size.y)
	var off := (s - a.size * k) * 0.5
	var xf := Transform2D(0.0, Vector2(k, k), 0.0, off)
	draw_set_transform_matrix(xf)
	var outline := a.outline(64)
	draw_colored_polygon(outline, Color("#0a0f24"))
	var g := 40.0
	var x := g
	while x < a.size.x:
		draw_line(Vector2(x, 8), Vector2(x, a.size.y - 8), Color(0.2, 0.3, 0.7, 0.12), 1.0 / k)
		x += g
	var closed := outline.duplicate()
	closed.append(outline[0])
	draw_polyline(closed, Color(0.3, 0.5, 1.0, 0.25), 8.0, true)
	draw_polyline(closed, Color("#7fa6ff"), 2.2, true)
	var lw := 3.0 / k
	for st in _sim.strokes:
		if st.pts.size() < 2:
			continue
		var c: Color = COLS[st.slot % 3]
		draw_polyline(st.pts, Color(c, 0.18), lw * 3.4, true)
		draw_polyline(st.pts, c.lightened(0.15), lw, true)
	for o in _sim.orbs:
		var c := SwerveView.orb_color(o.kind)
		draw_circle(o.pos, SwerveSim.ORB_R, Color(0.02, 0.03, 0.06))
		draw_arc(o.pos, SwerveSim.ORB_R, 0.0, TAU, 24, c, 2.5 / k * 0.6, true)
	for h in _sim.heads:
		var c: Color = COLS[h.slot % 3]
		if h.alive:
			draw_circle(h.pos, 9.0, Color(c, 0.25))
			draw_circle(h.pos, 4.5, Color.WHITE if not h.in_gap() else Color(c, 0.6))
	for sp: Array in _sparks:
		var p: Vector2 = sp[0]
		var v: Vector2 = sp[1]
		draw_line(p, p - v * 0.05, Color(sp[3] as Color, clampf(float(sp[2]) * 2.0, 0.0, 1.0)), 2.0 / k)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	GamePreview.caption(self, "THREAD THE GAPS", Vector2(10, 8), s.x * 0.5, 11, Color(1, 1, 1, 0.92), _font)
