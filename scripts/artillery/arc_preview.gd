extends Control
## Arcline's start-screen card picture (`preview` in Games.LIST): striped
## hills at dusk, two tin mortars, wind streaks; the left one lobs a shell
## that bends on the wind, blows a crater by the right one and knocks it
## down into it. Loops every LOOP seconds.

const LOOP := 4.5
const SKY_TOP := Color("#2a1f4a")
const SKY_LOW := Color("#ff9a5a")
const BANDS := [Color("#c4572e"), Color("#e0843f"), Color("#a8432a"), Color("#d9763a"), Color("#8f3a26")]
const LEFT := Color("#ff5a4a")
const RIGHT := Color("#4aa8ff")
const FLY := 1.6  # seconds of flight

var _t := 0.0

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot: bool = get_parent() != null and get_parent().get("hot") == true
	_t += delta * (1.0 if hot else 0.6)
	queue_redraw()

## The hills' surface (y) at x, with the crater once the shell has landed.
func _ground(x: float, crater: float) -> float:
	var s := size
	var y := s.y * 0.62 + sin(x / s.x * 5.2 + 0.6) * s.y * 0.09 + sin(x / s.x * 11.0) * s.y * 0.03
	var cx := s.x * 0.8
	var r := s.y * 0.13
	if crater > 0.0 and absf(x - cx) < r:
		y += sqrt(r * r - (x - cx) * (x - cx)) * 0.7 * crater
	return y

func _draw() -> void:
	var s := size
	var t := fposmod(_t, LOOP)
	var landed := t > FLY
	var crater := clampf((t - FLY) * 6.0, 0.0, 1.0) if landed else 0.0
	# Sky and sun.
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_LOW, SKY_LOW]))
	var sun := Vector2(s.x * 0.68, s.y * 0.36)
	for k in range(4):
		draw_circle(sun, 22.0 + k * 10.0, Color(1, 0.85, 0.6, 0.06))
	draw_circle(sun, 18.0, Color("#ffe3a0"))
	# Wind streaks blowing right.
	for i in range(6):
		var y := s.y * (0.1 + i * 0.07)
		var x := fposmod(_t * 60.0 * (0.8 + i * 0.1) + i * 97.0, s.x + 80.0) - 40.0
		draw_line(Vector2(x - 34, y), Vector2(x, y), Color(1, 1, 1, 0.22), 2.0)
	# Striped hills: bands that follow the surface.
	var step := 4.0
	var x0 := 0.0
	while x0 < s.x:
		var y0 := _ground(x0 + step * 0.5, crater)
		var depth := s.y - y0
		for b in range(BANDS.size()):
			var top := y0 + depth * (b / float(BANDS.size())) + sin(x0 * 0.03 + b) * 3.0
			draw_rect(Rect2(x0, top, step + 0.5, s.y - top), BANDS[b])
		draw_rect(Rect2(x0, y0 - 1.5, step + 0.5, 3.0), Color("#ffd08a"))
		x0 += step
	# The mortars.
	var lp := Vector2(s.x * 0.18, _ground(s.x * 0.18, 0.0))
	var knock := clampf((t - FLY - 0.15) * 3.0, 0.0, 1.0) if landed else 0.0
	var rx := s.x * 0.8 + 5.0
	var rp := Vector2(rx, lerpf(_ground(rx, 0.0), _ground(rx, crater) + 2.0, knock))
	_mortar(lp, -0.85, LEFT, t < 0.15)
	_mortar(rp, -PI + 0.7 + knock * 0.5, RIGHT, false)
	# The shell: a lob that bends on the wind.
	var a := lp + Vector2(10, -16)
	var b := Vector2(s.x * 0.8, _ground(s.x * 0.8, 0.0))
	if not landed:
		var u := t / FLY
		for k in range(14):
			var w := u - k * 0.025
			if w > 0.0:
				draw_circle(_arc(a, b, w), 2.2 - k * 0.12, Color(1, 1, 1, 0.5 - k * 0.035))
		draw_circle(_arc(a, b, u), 4.0, Color("#26262c"))
		draw_circle(_arc(a, b, u) + Vector2(-1, -1), 1.4, Color(1, 1, 1, 0.6))
	else:
		# The blast: a fireball, a ring, flying clods.
		var e := t - FLY
		if e < 0.6:
			var f := 1.0 - e / 0.6
			draw_circle(b, 10.0 + e * 60.0, Color(1.0, 0.55, 0.2, 0.5 * f))
			draw_circle(b, 6.0 + e * 30.0, Color(1.0, 0.9, 0.5, f))
			draw_arc(b, 14.0 + e * 110.0, 0, TAU, 24, Color(1, 1, 1, 0.5 * f), 2.0)
		if e < 1.4:
			for k in range(9):
				var ang := -PI * (0.15 + 0.7 * k / 8.0)
				var v := Vector2.from_angle(ang) * (90.0 + (k % 3) * 30.0)
				var p := b + v * e + Vector2(0, 160.0 * e * e)
				draw_rect(Rect2(p - Vector2(2.5, 2.5), Vector2(5, 5)), BANDS[k % BANDS.size()].lightened(0.1))
		if e < 2.4:
			draw_circle(b + Vector2(0, -20 - e * 20.0), 10.0 + e * 10.0, Color(0.2, 0.18, 0.2, maxf(0.0, 0.4 - e * 0.17)))

func _arc(a: Vector2, b: Vector2, u: float) -> Vector2:
	var p := a.lerp(b, u) + Vector2(sin(u * PI) * size.x * 0.05, 0)  # the wind's push
	p.y -= sin(u * PI) * size.y * 0.5
	return p

func _mortar(p: Vector2, ang: float, col: Color, flash: bool) -> void:
	var piv := p + Vector2(0, -9)
	var d := Vector2.from_angle(ang)
	draw_line(piv, piv + d * 17.0, Color(0.1, 0.1, 0.12), 6.0)
	draw_line(piv, piv + d * 17.0, Color(0.5, 0.52, 0.56), 3.0)
	if flash:
		draw_circle(piv + d * 20.0, 6.0, Color(1, 0.9, 0.55, 0.9))
	draw_rect(Rect2(p.x - 10, p.y - 5, 20, 5), Color(0.1, 0.1, 0.12))
	draw_colored_polygon(PackedVector2Array([p + Vector2(-11, -5), p + Vector2(11, -5), p + Vector2(8, -9), p + Vector2(-8, -9)]), col.darkened(0.4))
	draw_circle(piv, 6.0, col)
	draw_circle(piv + Vector2(-2, -2), 1.6, Color(1, 1, 1, 0.55))
