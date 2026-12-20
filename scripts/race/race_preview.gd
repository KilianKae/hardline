extends Control
## Skidline's start screen card picture: a real generated circuit (the same
## generator as Random and the Daily Track), in its theme's colours, with a
## small pack racing round it. A new circuit every few laps. Circuits build
## on a worker thread, so opening the start screen never waits on one.
## Same interface as GamePreview: setup(game), `hot`; as GamePreview's
## child it reads `hot` from its parent.

const GROUND := {"meadow": Color("#2e5a32"), "desert": Color("#8a6a3a"), "snow": Color("#aab4c0"),
	"night": Color("#1d1a30"), "harbor": Color("#24506f"), "volcano": Color("#2e1d18")}
const ROAD := {"night": Color("#2b2c3a"), "snow": Color("#5a606a")}
const KERB := {"meadow": Color("#e8443a"), "desert": Color("#d9a441"), "snow": Color("#3a8ae0"),
	"night": Color("#22d6f0"), "harbor": Color("#f2c230"), "volcano": Color("#ff7a2a")}
const CARS := [Color("#ff5a4a"), Color("#3ae0d8"), Color("#ffc93a"), Color("#b06cff")]
## Seconds a circuit stays before the next one (its pack does about two laps).
const SHOW_TIME := 9.0
## Height of the caption strip above the circuit.
const CAPTION_H := 30.0

var game := {}
var color := Color.WHITE
var hot := false
var _t := 0.0
var _shown := 0.0
var _track: RaceTrack
var _next: RaceTrack
var _task := -1
var _seed := 0
var _mutex := Mutex.new()
var _daily := false
var _next_daily := false
var _track_count := 0
var _font: Font

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#3ae0d8")))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_font = UiTheme.display_font()
	# A fresh circuit first, different every launch; today's daily (what
	# the Daily Track button drives) second; then more fresh ones.
	_seed = 1 + randi() % 99999
	_prefetch()

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _prefetch() -> void:
	if _task >= 0:
		return
	_next_daily = _track_count == 1
	var s := (hash(TrackDefs.daily_id()) & 0x7fffffff) if _next_daily else _seed
	_task = WorkerThreadPool.add_task(func() -> void:
		var t := TrackDefs.generate(s, "random:%d" % s)
		_mutex.lock()
		_next = t
		_mutex.unlock())

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var parent_hot: bool = get_parent().get("hot") == true if get_parent() != null else false
	var speed := 1.0 if hot or parent_hot else 0.55
	_t += delta * speed
	_shown += delta
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	_mutex.lock()
	var ready := _next
	_mutex.unlock()
	if ready != null and (_track == null or _shown > SHOW_TIME):
		_mutex.lock()
		_track = ready
		_next = null
		_mutex.unlock()
		_daily = _next_daily
		_track_count += 1
		_shown = 0.0
		_t = 0.0
		if not _daily:
			_seed = 1 + ((_seed * 1103515245 + 12345) & 0x7fffffff) % 99999
		_prefetch()
	queue_redraw()

func _draw() -> void:
	var s := size
	if _track == null:
		draw_rect(Rect2(Vector2.ZERO, s), Color("#2e5a32"))
		return
	var t := _track
	var ground: Color = GROUND.get(t.theme, Color("#2e5a32"))
	draw_rect(Rect2(Vector2.ZERO, s), ground)
	var b := t.bounds.grow(-t.hw - t.runoff - 200.0)
	# The caption has its own strip at the top: the circuit fits below it.
	var top := CAPTION_H
	var k := minf((s.x - 20.0) / b.size.x, (s.y - top - 12.0) / b.size.y)
	var off := Vector2(s.x * 0.5, top + (s.y - top) * 0.5) - b.get_center() * k
	var pts := PackedVector2Array()
	for i in range(0, t.count, 3):
		pts.append(t.pts[i] * k + off)
	pts.append(pts[0])
	var w := t.hw * 2.0 * k
	draw_polyline(pts, KERB.get(t.theme, Color.WHITE).darkened(0.1), w + 4.0, true)
	draw_polyline(pts, ROAD.get(t.theme, Color("#3b3f46")), w, true)
	# Boost pads and item boxes.
	for p: Array in t.boost_pads:
		var at := t.at(float(p[0]) + 20.0, (float(p[2]) + float(p[3])) * 0.5) * k + off
		draw_circle(at, maxf(2.0, w * 0.22), Color("#3ae0d8", 0.9))
	for bx: Dictionary in t.boxes:
		var bp: Vector2 = bx.get("pos", Vector2.ZERO)
		draw_rect(Rect2(bp * k + off - Vector2(1.5, 1.5), Vector2(3, 3)), Color("#ff5ea8"))
	# Start line.
	var p0 := t.pts[0] * k + off
	var r0 := t.rights[0] * (w * 0.5 + 2.0)
	draw_line(p0 - r0, p0 + r0, Color.WHITE, 3.0)
	# The pack: each car on the racing line, a little apart, its own pace.
	for i in range(CARS.size()):
		var lap := 2.0 * t.length / SHOW_TIME * (1.0 - i * 0.03)
		var sd := fposmod(_t * lap - i * 140.0, t.length)
		var idx := int(sd / t.length * t.count) % t.count
		var d := (t.line[idx] if t.line.size() == t.count else 0.0) + (i % 2 - 0.5) * 18.0
		var pos := t.at(sd, d) * k + off
		var ang := t.tangent_at(sd).angle()
		draw_set_transform(pos, ang, Vector2.ONE)
		draw_rect(Rect2(-6, -4, 12, 8), Color(0, 0, 0, 0.4))
		draw_rect(Rect2(-5.5, -3.5, 11, 7), CARS[i])
		draw_rect(Rect2(1, -2.5, 3, 5), Color(0.1, 0.12, 0.16))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var cap := "TODAY'S DAILY TRACK" if _daily else "FRESH CIRCUIT"
	var cw := _font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	# (Same place and plate as GamePreview.caption(), which replaces this on main.)
	draw_rect(Rect2(6, 6, cw + 8, 21), Color(0, 0, 0, 0.62))
	draw_string(_font, Vector2(10, 21), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
