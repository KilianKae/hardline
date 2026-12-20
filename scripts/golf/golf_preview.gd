extends Control
## Puttline's start-screen card picture: a little Z-shaped hole on a pier, four
## balls putting at once, a pinwheel in the way, one of them dropping in.
## Drawn over GamePreview (it plays faster while the card is hot).

const BALLS := [Color("#ff5a4a"), Color("#4aa8ff"), Color("#ffd166"), Color("#5ee06a")]

var _t := 0.0

func _process(d: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and bool(get_parent().get("hot"))
	_t += d * (1.0 if hot else 0.55)
	queue_redraw()

func _draw() -> void:
	var s := size
	if s.x < 10.0 or s.y < 10.0:
		return
	draw_rect(Rect2(Vector2.ZERO, s), Color("#0f4a5c"))
	for i in range(6):
		var y := s.y * (i + 0.5) / 6.0
		var pts := PackedVector2Array()
		for k in range(17):
			var x := s.x * k / 16.0
			pts.append(Vector2(x, y + sin(x * 0.05 + _t * 0.8 + i) * 2.0))
		draw_polyline(pts, Color(1, 1, 1, 0.05), 1.5)
	# A Z-shaped green across the card: in along the bottom, up, out along the top.
	var u := minf(s.x / 260.0, s.y / 100.0)
	var o := (s - Vector2(260, 100) * u) * 0.5
	var p := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * u
	var legs: Array[Rect2] = [Rect2(p.call(12, 58), Vector2(128, 32) * u), Rect2(p.call(108, 12), Vector2(32, 78) * u),
		Rect2(p.call(108, 12), Vector2(140, 32) * u)]
	for r: Rect2 in legs:
		draw_rect(r.grow(8.0 * u), Color("#8b5e3c"))
	for r: Rect2 in legs:
		draw_rect(r.grow(2.5 * u), Color("#f3ead8"))
	for r: Rect2 in legs:
		draw_rect(r, Color("#2f9e52"))
	# Sand on the outside of the bend, a bumper on the top leg.
	draw_circle(p.call(132, 82), 10.0 * u, Color("#ead7a4"))
	draw_circle(p.call(186, 22), 6.0 * u, Color("#e23d55"))
	draw_circle(p.call(186, 22), 3.6 * u, Color("#ffd24a"))
	# The cup at the far end of the top leg, with its flag.
	var cup: Vector2 = p.call(232, 30)
	draw_circle(cup, 6.0 * u, Color.WHITE)
	draw_circle(cup, 4.8 * u, Color("#14181e"))
	draw_line(cup, cup + Vector2(3, -20) * u, Color("#e8e8e8"), maxf(1.0, 1.3 * u))
	var flap := sin(_t * 4.0) * 1.5 * u
	draw_colored_polygon(PackedVector2Array([cup + Vector2(3, -20) * u, cup + Vector2(14, -17) * u + Vector2(0, flap), cup + Vector2(3.5, -13) * u]), Color("#ff4d6d"))
	# A pinwheel in the bottom leg.
	var pc: Vector2 = p.call(70, 74)
	for k in range(3):
		var d := Vector2.from_angle(_t * 1.3 + k * TAU / 3.0)
		draw_line(pc + d * 3.0 * u, pc + d * 15.0 * u, Color("#ff6b5a") if k % 2 == 0 else Color("#ffd166"), 4.5 * u)
	draw_circle(pc, 3.5 * u, Color("#f3ead8"))
	# Four balls putting at once along the route; one drops in each lap.
	var route: Array[Vector2] = [p.call(22, 74), p.call(52, 64), p.call(96, 82), p.call(124, 74), p.call(124, 28), p.call(170, 34), p.call(206, 24), cup]
	for i in range(4):
		var f := fmod(_t * 0.2 + i * 0.22, 1.0)
		var e := ease(f, 0.6)
		var pos := _along(route, e) + Vector2(0, (i - 1.5) * 4.0 * u * (1.0 - e))
		var sink := clampf((f - 0.93) / 0.07, 0.0, 1.0)
		var a := 1.0 - sink
		var r := 3.8 * u * lerpf(1.0, 0.5, sink)
		draw_circle(pos + Vector2(1.5, 2.0) * u, r, Color(0, 0, 0, 0.3 * a))
		draw_circle(pos, r, Color(BALLS[i], a))
		draw_circle(pos - Vector2(1.2, 1.2) * u, r * 0.35, Color(1, 1, 1, 0.65 * a))
		if f > 0.9:
			draw_arc(cup, (6.0 + (f - 0.9) * 110.0) * u, 0, TAU, 24, Color(1, 1, 1, 0.45 * (1.0 - (f - 0.9) * 10.0)), 1.5)

static func _along(pts: Array[Vector2], f: float) -> Vector2:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	var want := f * total
	for i in range(pts.size() - 1):
		var l := pts[i].distance_to(pts[i + 1])
		if want <= l:
			return pts[i].lerp(pts[i + 1], want / maxf(l, 0.001))
		want -= l
	return pts[pts.size() - 1]
