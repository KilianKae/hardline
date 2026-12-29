extends Control
## Feudline's start-screen card picture (`preview` in Games.LIST), a little war on a loop: fields
## sprout round the mill, two lines meet, the red one breaks and drops its iron, and a mason fetches it.

const BLUE := Color("#4d86ff")
const RED := Color("#ff5348")
const LOOP := 11.0
var _t := 3.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t = fmod(_t + delta * (1.0 if get_parent() != null and get_parent().get("hot") == true else 0.7), LOOP)
	queue_redraw()

func _man(at: Vector2, col: Color, dir: float, spear := true) -> void:
	draw_circle(at + Vector2(1.5, 2.5), 4.2, Color(0, 0, 0, 0.3))
	if spear:
		draw_line(at + Vector2(-3 * dir, 2), at + Vector2(13 * dir, 1), Color("#d8c9a4"), 1.5, true)
	draw_circle(at, 4.4, col.darkened(0.25))
	draw_circle(at, 2.4, Color("#cfd6dd"))

func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#5d7032"))
	for i in 26:
		var p := Vector2(fposmod(sin(i * 91.7) * 4375.5, 1.0) * s.x, fposmod(sin(i * 47.3) * 2175.3, 1.0) * s.y)
		draw_circle(p, 7.0 + i % 9, Color("#6d7c3a") if i % 2 == 0 else Color("#52652c"))
	# Farm: a mill and its fields.
	var u := s.y / 5.2
	var mill := Vector2(u * 1.7, s.y * 0.5)
	var plots := [Vector2(-1, -1.1), Vector2(0, -1.1), Vector2(1, -1.1), Vector2(-1, 1.1), Vector2(0, 1.1), Vector2(1, 1.1), Vector2(1.05, 0), Vector2(-1.05, 0)]
	for i in plots.size():
		var grown := clampf(_t * 0.9 - i * 0.7, 0.0, 1.0)
		if grown <= 0.0:
			continue
		var r := Rect2(mill + plots[i] * u * 1.08 - Vector2(u, u) * 0.48, Vector2(u, u) * 0.96)
		draw_rect(r, Color("#5a3d24"))
		for k in 4:
			draw_rect(Rect2(r.position + Vector2(2, 2 + k * (r.size.y - 2) / 4.0), Vector2((r.size.x - 4) * grown, r.size.y / 4.0 - 2.5)), Color("#7f9a3c").lerp(Color("#dbab3f"), grown))
	draw_circle(mill + Vector2(2, 3), u * 0.42, Color(0, 0, 0, 0.3))
	draw_circle(mill, u * 0.4, Color("#a5532f"))
	for k in 4:
		draw_line(mill, mill + Vector2.from_angle(_t * 1.6 + k * PI * 0.5) * u * 0.75, Color("#efe4cc"), 3.0, true)
	# The fight.
	var mid := Vector2(s.x * 0.66, s.y * 0.5)
	var close := smoothstep(0.5, 3.2, _t)
	var falls := clampf((_t - 3.6) / 2.6, 0.0, 1.0)
	var away := smoothstep(6.6, 9.5, _t)
	for i in 10:
		var row := (i % 5 - 2) * u * 0.8
		var back := float(i / 5) * u * 0.62
		var sway := sin(_t * 9.0 + i * 1.7) * 2.0 * float(_t > 3.0 and falls < 1.0)
		_man(mid + Vector2(-lerpf(s.x * 0.17, u * 0.35, close) - back + sway + away * u * 1.6, row), BLUE, 1.0)
		var red := mid + Vector2(lerpf(s.x * 0.3, u * 0.35, close) + back - sway, row)
		if falls < (i + 1) / 10.0:
			_man(red, RED, -1.0)
		elif _t < 7.2 + i * 0.22:
			draw_circle(red, 3.8, Color("#6d747c"))
			draw_circle(red, 2.8, Color("#7d5230"))
			draw_line(red + Vector2(-5, 4), red + Vector2(5, -4), Color("#dfe6ee"), 1.6, true)
	if _t > 6.0:
		var k := smoothstep(6.0, 9.6, _t)
		_man(Vector2(lerpf(mill.x + u * 2.0, mid.x + u * 0.8, minf(1.0, k * 1.5)), mid.y + sin(_t * 1.8) * u * 1.5), Color("#c9b68d"), 1.0, false)
		if _t > 7.2 and _t < 10.4:
			draw_string_outline(UiTheme.bold_font(), mid + Vector2(-16, -u * 1.75 - (_t - 7.2) * 2.0), "+%d IRON" % int((_t - 7.2) * 28.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.7))
			draw_string(UiTheme.bold_font(), mid + Vector2(-16, -u * 1.75 - (_t - 7.2) * 2.0), "+%d IRON" % int((_t - 7.2) * 28.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("#d6e6f5"))
	var fade := maxf(1.0 - _t * 2.0, (_t - LOOP + 0.5) * 2.0)
	if fade > 0.0:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.05, 0.03, fade))
