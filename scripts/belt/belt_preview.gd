extends Control
## Beltline's start-screen card picture (`preview` in Games.LIST), on a loop:
## plates ride a belt into a factory, bots roll out, a tower stops the red
## ones, and the drone fetches what they drop.

const BLUE := Color("#46aaff")
const LOOP := 9.0
var _t := 2.0
var _font: Font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_font = UiTheme.bold_font()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta * (1.0 if get_parent() != null and get_parent().get("hot") == true else 0.7)
	queue_redraw()

func _tex(id: String, at: Vector2, s: float, ang := 0.0, col := Color.WHITE) -> void:
	var t := BeltView.tex(id)
	var k := s / maxf(t.get_width(), t.get_height())
	draw_set_transform(at, ang)
	draw_texture_rect(t, Rect2(-t.get_size() * k * 0.5, t.get_size() * k), false, col)
	draw_set_transform(Vector2.ZERO)

func _belt(a: Vector2, b: Vector2, w: float, item: String) -> void:
	var d := (b - a).normalized()
	var n := a.distance_to(b)
	draw_line(a, b, Color("#2c6a9c"), w)
	draw_line(a, b, Color("#20252c"), w * 0.74)
	var x := fmod(_t * 34.0, w * 0.8)
	while x < n:
		var c := a + d * x
		var g := Vector2(-d.y, d.x) * w * 0.17
		draw_polyline(PackedVector2Array([c - d * w * 0.1 + g, c + d * w * 0.1, c - d * w * 0.1 - g]), Color("#46505e"), 2.0, true)
		x += w * 0.8
	x = fmod(_t * 34.0, w * 1.3)
	while x < n:
		_tex(item, a + d * x, w * 0.5)
		x += w * 1.3

func _draw() -> void:
	var s := size
	var u := s.y / 5.0
	draw_rect(Rect2(Vector2.ZERO, s), Color("#4a4137"))
	for i in range(34):
		draw_circle(Vector2(BeltView._noise(i, 1) * s.x, BeltView._noise(i, 2) * s.y), 5.0 + i % 11, Color("#564c3f", 0.5) if i % 2 == 0 else Color("#3d362e", 0.5))
	for i in range(16):
		var p := Vector2(u * 0.9, u * 1.4) + Vector2(BeltView._noise(i, 7) - 0.5, BeltView._noise(i, 8) - 0.5) * u * 2.3
		draw_circle(p, u * 0.13, Color("#6f8aa5").darkened(BeltView._noise(i, 9) * 0.3))
	var fy := s.y * 0.6
	var fac := Vector2(u * 6.2, fy)
	_belt(Vector2(u * 0.9, u * 2.2), Vector2(u * 0.9, fy + u * 0.3), u * 0.62, "item_0")
	_belt(Vector2(u * 0.6, fy), Vector2(u * 2.6, fy), u * 0.62, "item_0")
	_belt(Vector2(u * 2.6, fy), fac, u * 0.62, "item_2")
	_tex("b_miner", Vector2(u * 0.9, u * 1.35), u * 1.5)
	_tex("drill", Vector2(u * 0.9, u * 1.35), u * 0.85, _t * 3.0)
	_tex("b_smelter", Vector2(u * 2.6, fy), u * 1.45)
	_tex("b_factory", fac, u * 2.1)
	_tex("b_runner", fac, u * 0.75, 0.0, Color(1, 1, 1, 0.5 + 0.5 * fmod(_t, 1.0)))
	# Two blue bots a second roll out; red ones come and burst before the tower.
	var tower := Vector2(s.x * 0.62, u * 1.25)
	var kill := s.x * 0.74
	for k in range(3):
		var f := fposmod(_t * 0.33 + k / 3.0, 1.0)
		_tex("b_runner", Vector2(lerpf(fac.x + u * 1.4, s.x + u, f), fy + u * (0.9 - 0.9 * absf(k - 1))), u * 0.72)
	var aim := tower + Vector2(u, 0)
	for k in range(4):
		var f := fposmod(_t / LOOP * 2.0 + k / 4.0, 1.0)
		var y := u * (0.8 + 0.5 * (k % 3))
		var x := lerpf(s.x + u * 1.2, kill, minf(1.0, f * 1.7))
		if f < 0.588:
			_tex("r_gunner" if k % 2 == 0 else "r_runner", Vector2(x, y), u * 0.8, PI)
			if f > 0.4:
				aim = Vector2(x, y)
				if fmod(_t, 0.16) < 0.08:
					draw_line(tower + (aim - tower).normalized() * u * 0.6, aim, Color(1, 1, 0.85, 0.9), 2.5, true)
		elif f < 0.66:
			var b := (f - 0.588) / 0.072
			draw_arc(Vector2(kill, y), u * (0.2 + 0.7 * b), 0, TAU, 24, Color(1, 0.75, 0.3, 1.0 - b), 4.0, true)
		if f >= 0.6 and f < 0.92:
			_tex("scrap", Vector2(kill, y), u * 0.55)
	_tex("b_turret", tower, u)
	_tex("b_gun", tower, u * 1.15, (aim - tower).angle())
	var dr := Vector2(kill + sin(_t * 1.5) * u * 1.0, u * (1.25 + 0.75 * sin(_t * 2.1)))
	_tex("b_drone", dr + Vector2(6, 9), u * 0.9, 0.0, Color(0, 0, 0, 0.3))
	_tex("b_drone", dr, u * 0.9)
	GamePreview.caption(self, "EVERY WRECK IS METAL", Vector2(s.x * 0.5, s.y - 24), s.x * 0.48, 11, Color(1, 1, 1, 0.92), _font)
