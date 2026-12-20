class_name GunfireIndicator
extends Control
## Soft fog (SoftFog.GUNFIRE_RANGE): gunfire the local player cannot see.
## A shot from off screen puts a small chevron at the screen edge, pointing
## toward where it came from, in the shooter's colour; a hidden shooter on
## screen gets a brief ping ring at the muzzle. Each mark fades over LIFE;
## repeated shots from the same spot refresh it instead of stacking.
## Chevrons stop at the edge of the HUD's panels (`blockers`), along the
## same direction, instead of drawing over the numbers.

const LIFE := 1.3
const MAX_MARKS := 10
## Edge inset (px) and the merge distance for repeated shots (world px).
const INSET := 30.0
const MERGE := 160.0
## Room (px) kept between a chevron's centre and a HUD panel.
const PANEL_GAP := 22.0

var arena: Node
## Returns the HUD panels' global rects (hud.gd panel_rects).
var blockers: Callable
var _marks: Array = []  # [world_pos, color, life, seen]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## A shot from `origin` by a player of `color`; `seen` when the shooter is
## in sight (then only off-screen shots get a mark).
func add(origin: Vector2, color: Color, seen: bool) -> void:
	if seen and _on_screen(origin, 0.0):
		return
	for m: Array in _marks:
		if (m[0] as Vector2).distance_to(origin) < MERGE:
			m[0] = origin
			m[1] = color
			m[2] = LIFE
			m[3] = seen
			return
	_marks.append([origin, color, LIFE, seen])
	if _marks.size() > MAX_MARKS:
		_marks.pop_front()

func _canvas() -> Transform2D:
	return get_viewport().get_canvas_transform()

func _on_screen(world: Vector2, margin: float) -> bool:
	var p := _canvas() * world
	return Rect2(Vector2.ZERO, size).grow(-margin).has_point(p)

func _process(delta: float) -> void:
	if _marks.is_empty():
		return
	var i := 0
	while i < _marks.size():
		_marks[i][2] = float(_marks[i][2]) - delta
		if float(_marks[i][2]) <= 0.0:
			_marks.remove_at(i)
		else:
			i += 1
	queue_redraw()

func _draw() -> void:
	if _marks.is_empty():
		return
	var me: Player = arena.get("local_player") if arena != null else null
	var center := size / 2.0
	if me != null and me.alive:
		center = me.get_global_transform_with_canvas().origin
	var inner := Rect2(Vector2.ZERO, size).grow(-INSET)
	var blocks: Array[Rect2] = []
	if blockers.is_valid():
		for r: Rect2 in blockers.call():
			if r.has_area():
				blocks.append(Rect2(r.position - global_position, r.size).grow(PANEL_GAP))
	for m: Array in _marks:
		var world: Vector2 = m[0]
		var color: Color = (m[1] as Color).lerp(Color.WHITE, 0.25)
		var life := float(m[2]) / LIFE
		var a := clampf(life * 1.6, 0.0, 1.0)
		var p := _canvas() * world
		if inner.has_point(p):
			if not bool(m[3]):
				_ping(p, color, life, a)
			continue
		var dir := (p - center).normalized()
		var edge := _edge_point(center, dir, inner, blocks)
		var dist := 1.0
		if me != null:
			dist = clampf(1.0 - me.global_position.distance_to(world) / SoftFog.GUNFIRE_RANGE, 0.0, 1.0)
		_chevron(edge, dir, color, a, 0.75 + 0.5 * dist, life)

## Where the ray from `from` along `dir` leaves `r`, or first meets one of
## `blocks` (HUD panels) on the way.
static func _edge_point(from: Vector2, dir: Vector2, r: Rect2, blocks: Array[Rect2] = []) -> Vector2:
	var t := INF
	if dir.x > 0.0001:
		t = minf(t, (r.end.x - from.x) / dir.x)
	elif dir.x < -0.0001:
		t = minf(t, (r.position.x - from.x) / dir.x)
	if dir.y > 0.0001:
		t = minf(t, (r.end.y - from.y) / dir.y)
	elif dir.y < -0.0001:
		t = minf(t, (r.position.y - from.y) / dir.y)
	if not is_finite(t):
		t = 0.0
	for b: Rect2 in blocks:
		if b.has_point(from):
			continue
		var hit := _ray_entry(from, dir, b)
		if hit >= 0.0 and hit < t:
			t = hit
	return (from + dir * maxf(0.0, t)).clamp(r.position, r.end)

## Distance along the ray to where it enters `b`, or -1 when it misses.
static func _ray_entry(from: Vector2, dir: Vector2, b: Rect2) -> float:
	var near := -INF
	var far := INF
	for axis in range(2):
		var o := from[axis]
		var d := dir[axis]
		var lo := b.position[axis]
		var hi := b.end[axis]
		if absf(d) < 0.0001:
			if o < lo or o > hi:
				return -1.0
			continue
		var t1 := (lo - o) / d
		var t2 := (hi - o) / d
		near = maxf(near, minf(t1, t2))
		far = minf(far, maxf(t1, t2))
	if near > far or far < 0.0:
		return -1.0
	return maxf(near, 0.0)

func _chevron(at: Vector2, dir: Vector2, color: Color, a: float, k: float, life: float) -> void:
	var side := dir.orthogonal()
	var pop := 1.0 + maxf(0.0, life - 0.82) * 2.2
	var s := 15.0 * k * pop
	var tip := at + dir * s
	var back := at - dir * s * 0.55
	var pts := PackedVector2Array([tip, back + side * s * 0.95, at - dir * s * 0.05, back - side * s * 0.95])
	draw_circle(at - dir * 3.0, s * 1.5, Color(0.03, 0.03, 0.05, 0.55 * a))
	draw_arc(at - dir * 3.0, s * 1.5, 0.0, TAU, 24, Color(color, 0.35 * a), 2.0, true)
	draw_colored_polygon(pts, Color(color, 0.95 * a))
	var outline := pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, Color(0, 0, 0, 0.8 * a), 2.0, true)
	# A second, fainter chevron behind: reads as "from over there".
	var off := -dir * s * 0.9
	var pts2 := PackedVector2Array()
	for q in pts:
		pts2.append(q + off)
	draw_colored_polygon(pts2, Color(color, 0.35 * a))

func _ping(p: Vector2, color: Color, life: float, a: float) -> void:
	var grow := 1.0 - life
	draw_arc(p, 10.0 + grow * 26.0, 0.0, TAU, 28, Color(0, 0, 0, 0.5 * a), 5.0, true)
	draw_arc(p, 10.0 + grow * 26.0, 0.0, TAU, 28, Color(color, 0.95 * a), 3.0, true)
	draw_arc(p, 4.0 + grow * 12.0, 0.0, TAU, 20, Color(color, 0.6 * a), 2.0, true)
