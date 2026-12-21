extends Control
## Keepline's start-screen card picture (`preview` in Games.LIST): a live
## animated miniature courtyard with four corner keeps, curved wards sliding
## along their tracks, glowing sparks with comet tails, and a pulsing power orb.

const COLORS := [Color("#ff5cf0"), Color("#3ae0d8"), Color("#ffd24a"), Color("#5ee06a")]

var game := {}
var color := Color("#ff5cf0")
var hot := false
var _t := 0.0

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#ff5cf0")))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var p := get_parent()
	var lit := hot or (p != null and bool(p.get("hot")))
	_t += delta * (1.25 if lit else 0.75)
	queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color("#0b0f17"))
	var pad := 10.0
	var side := minf(size.x, size.y) - pad * 2.0
	var ox := (size.x - side) * 0.5
	var oy := (size.y - side) * 0.5
	var court := Rect2(ox, oy, side, side)
	# Courtyard wall and tiled floor.
	draw_rect(court.grow(4.0), Color("#2b3445"))
	draw_rect(court, Color("#121821"))
	for i in range(1, 6):
		var u := side * i / 6.0
		draw_line(Vector2(ox + u, oy), Vector2(ox + u, oy + side), Color(1, 1, 1, 0.04), 1.0)
		draw_line(Vector2(ox, oy + u), Vector2(ox + side, oy + u), Color(1, 1, 1, 0.04), 1.0)
	draw_rect(court, Color("#4a566c"), false, 1.5)
	var mid := court.get_center()
	# Center compass rose and pulsing power orb.
	draw_arc(mid, side * 0.14, 0.0, TAU, 28, Color(1.0, 0.8, 0.45, 0.14), 1.5, true)
	var orb_p := mid + Vector2(cos(_t * 0.9), sin(_t * 1.1)) * (side * 0.05)
	var orb_col := Color("#c06eff").lerp(Color("#3ae0d8"), 0.5 + 0.5 * sin(_t * 0.8))
	draw_circle(orb_p, side * 0.055, Color(orb_col, 0.22))
	draw_circle(orb_p, side * 0.032, orb_col.darkened(0.4))
	draw_arc(orb_p, side * 0.036, _t * 2.5, _t * 2.5 + TAU * 0.75, 16, orb_col, 1.8, true)
	# Four corner keeps: hearts, brick arcs, and sliding curved wards.
	var corners := [
		Vector2(ox, oy),
		Vector2(ox + side, oy),
		Vector2(ox + side, oy + side),
		Vector2(ox, oy + side),
	]
	var ward_r := side * 0.27
	for i in range(4):
		var c: Vector2 = corners[i]
		var base := i * PI * 0.5
		var mid_a := base + PI * 0.25
		var col: Color = COLORS[i]
		# Corner glow and heart gem.
		draw_circle(c + Vector2.from_angle(mid_a) * (side * 0.065), side * 0.055, Color(col, 0.16))
		var hp := c + Vector2.from_angle(mid_a) * (side * 0.065)
		var hpts := PackedVector2Array()
		for k in range(6):
			hpts.append(hp + Vector2.from_angle(_t * 0.8 + i + k * TAU / 6.0) * (side * (0.036 if k % 2 == 0 else 0.026)))
		draw_colored_polygon(hpts, col.lightened(0.2))
		# Two rings of bricks.
		for ring in range(2):
			var br := side * (0.13 + ring * 0.052)
			var n := 3 + ring * 2
			var span := (PI * 0.5) / n
			for j in range(n):
				var a0 := base + j * span + 0.03
				var a1 := base + (j + 1) * span - 0.03
				draw_arc(c, br, a0, a1, 8, col.darkened(0.32 + ring * 0.12), side * 0.032, true)
		# Track and sliding ward.
		draw_arc(c, ward_r, base + 0.04, base + PI * 0.5 - 0.04, 20, Color(col, 0.2), 1.2, true)
		var off := sin(_t * (1.7 + i * 0.31) + i * 1.6) * 0.42
		var wa := mid_a + off
		var half := 0.22
		draw_arc(c, ward_r, wa - half, wa + half, 14, Color(col, 0.28), side * 0.055, true)
		draw_arc(c, ward_r, wa - half, wa + half, 14, col.lightened(0.1), side * 0.028, true)
	# Two lively sparks ricocheting inside the courtyard with comet tails.
	for s in range(2):
		var col: Color = COLORS[(s * 2 + int(_t * 0.5)) % 4]
		var pts := PackedVector2Array()
		for k in range(8):
			var tt := _t - float(7 - k) * 0.035
			var px := ox + side * (0.2 + 0.6 * absf(fmod(tt * (0.48 + s * 0.13) + s * 0.37, 2.0) - 1.0))
			var py := oy + side * (0.2 + 0.6 * absf(fmod(tt * (0.37 - s * 0.09) + 0.25 + s * 0.5, 2.0) - 1.0))
			pts.append(Vector2(px, py))
		for k in range(pts.size() - 1):
			var f := float(k + 1) / pts.size()
			draw_line(pts[k], pts[k + 1], Color(col, 0.65 * f), side * 0.035 * f, true)
		var sp := pts[pts.size() - 1]
		draw_circle(sp, side * 0.042, Color(col, 0.3))
		draw_circle(sp, side * 0.022, Color("#fff6d8"))
		draw_circle(sp, side * 0.011, Color.WHITE)
