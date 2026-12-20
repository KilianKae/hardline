extends Control
## Pitline's start-screen card picture (`preview` in Games.LIST): real fresh
## mazes from PitGen seen from above, one after another, each with a ball
## rolling its racing line to the cup. The boards are built on a worker
## thread so the start screen never waits for them.

const BOARDS := 4
const HOLD := 6.0
## Share of the width the tag column on the left takes.
const SIDE := 0.24

var game := {}
var color := Color("#e0b97a")
## The card is focused or hovered: the ball rolls faster (the parent
## GamePreview's own `hot` counts too).
var hot := false
var _t := 0.0
var _task := -1
var _job := {"mazes": []}
var _mazes: Array = []
var _font: Font

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#e0b97a")))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_font = ThemeDB.fallback_font
	var base := randi_range(1, 999999)
	var job := _job
	_task = WorkerThreadPool.add_task(func() -> void:
		var out: Array = []
		for i in range(BOARDS):
			out.append(PitMazes.build_fresh(PitMazes.fresh_id(i % 3, base + i * 7717)))
		job.mazes = out, false, "pitline preview")

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_mazes = _job.mazes
		_t = 0.0
	if not is_visible_in_tree():
		return
	var p := get_parent()
	var lit := hot or (p != null and bool(p.get("hot")))
	_t += delta * (1.0 if lit else 0.6)
	queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color("#2b1b10"))
	if _mazes.is_empty():
		draw_rect(r.grow(-8), Color("#c99a62"))
		return
	var k := int(_t / HOLD) % _mazes.size()
	var m: PitMaze = _mazes[k]
	var u := fmod(_t, HOLD) / HOLD
	# The whole board, in its frame, on the table.
	# The board on the right, full height; its tag in a column of its own
	# on the left, clear of the drawing.
	var side := size.x * SIDE
	var cell := minf((size.x - side - 16.0) / PitMaze.COLS, (size.y - 16.0) / PitMaze.ROWS)
	var off := Vector2(side, 0) + (size - Vector2(side, 0) - Vector2(PitMaze.COLS, PitMaze.ROWS) * cell) * 0.5
	var floor_col := Color(str(PitBoardView.WOODS.get(m.theme, PitBoardView.WOODS.maple)[0]))
	var wall_col := Color(str(PitBoardView.WOODS.get(m.theme + "_wall", PitBoardView.WOODS.maple_wall)[1]))
	var frame_col := Color(str(PitBoardView.WOODS.get(m.theme + "_frame", PitBoardView.WOODS.maple_frame)[0]))
	draw_rect(Rect2(off - Vector2(6, 6), Vector2(PitMaze.COLS, PitMaze.ROWS) * cell + Vector2(12, 12)), frame_col)
	draw_rect(Rect2(off, Vector2(PitMaze.COLS, PitMaze.ROWS) * cell), floor_col.darkened(0.12))
	for y in range(PitMaze.ROWS):
		draw_line(off + Vector2(0, (y + 0.3) * cell), off + Vector2(PitMaze.COLS * cell, (y + 0.5) * cell), Color(0, 0, 0, 0.04), 1.0)
	for row in range(PitMaze.ROWS):
		for col in range(PitMaze.COLS):
			if m.is_wall(col, row):
				draw_rect(Rect2(off + Vector2(col, row) * cell, Vector2(cell, cell) + Vector2(0.5, 0.5)), wall_col)
	var to_px := func(p: Vector2) -> Vector2:
		return off + (p + Vector2(PitMaze.W, PitMaze.H) * 0.5) / PitMaze.CELL * cell
	var hr := PitMaze.HOLE_R / PitMaze.CELL * cell
	for i in range(m.holes.size()):
		var c: Vector2 = to_px.call(m.holes[i])
		draw_circle(c, hr, Color(0.06, 0.035, 0.02))
	var goal: Vector2 = to_px.call(m.goal)
	draw_arc(goal, hr * 1.3, 0, TAU, 24, Color("#ffc93a"), maxf(1.5, cell * 0.25))
	for i in range(m.checkpoints.size()):
		var c: Vector2 = to_px.call(m.checkpoints[i])
		draw_arc(c, cell * 0.9, 0, TAU, 20, Color("#2ad4ff", 0.8), maxf(1.2, cell * 0.18))
	# The ball rolls the racing line, start to cup, then the next board.
	var roll := clampf(u * 1.15, 0.0, 1.0)
	var bp: Vector2 = to_px.call(m.point_at(roll * m.length))
	var br := PitSim.BALL_R / PitMaze.CELL * cell
	draw_circle(bp + Vector2(1.5, 1.5), br, Color(0, 0, 0, 0.35))
	draw_circle(bp, br, Color("#d5d9e0"))
	draw_circle(bp - Vector2(br, br) * 0.35, br * 0.35, Color.WHITE)
	# Fade between boards.
	var fade := maxf(0.0, 1.0 - fmod(_t, HOLD) / 0.35)
	if fade > 0.0:
		draw_rect(r, Color(0.17, 0.1, 0.06, fade))
	var tier := str(PitGen.TIER_NAMES[m.difficulty - 1]).to_upper()
	var tx := 10.0
	var tw := off.x - 6.0 - 2.0 * tx
	draw_string(_font, Vector2(tx, size.y * 0.5 - 14.0), "FRESH", HORIZONTAL_ALIGNMENT_LEFT, tw, 11, Color(1, 1, 1, 0.7))
	draw_string(_font, Vector2(tx, size.y * 0.5), "MAZE", HORIZONTAL_ALIGNMENT_LEFT, tw, 11, Color(1, 1, 1, 0.7))
	draw_string(_font, Vector2(tx, size.y * 0.5 + 20.0), tier, HORIZONTAL_ALIGNMENT_LEFT, tw, 15, Color("#ffc93a"))
