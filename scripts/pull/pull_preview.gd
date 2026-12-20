extends Control
## Timberline's start-screen card: a timber tower at dusk, a hand easing a
## block out of the middle; now and then it goes on top and the next one
## starts. Plays faster while the card is hot (GamePreview.hot).

const WOOD := [Color("#d9a866"), Color("#c99254"), Color("#e2b678"), Color("#bf8a4e")]
const LAYERS := 9
var _t := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var hot := bool(get_parent().get("hot")) if get_parent() != null else false
	_t += delta * (1.3 if hot else 0.6)
	queue_redraw()

func _draw() -> void:
	var s := size
	# Dusk sky, a forest edge, the ground.
	for i in range(8):
		var f := float(i) / 8.0
		draw_rect(Rect2(0, s.y * f, s.x, s.y / 8.0 + 1), Color("#2a3150").lerp(Color("#d98a5a"), f * f))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(18):
		var x := rng.randf() * s.x
		var h := rng.randf_range(0.18, 0.34) * s.y
		var base := s.y * 0.8
		draw_colored_polygon(PackedVector2Array([Vector2(x - h * 0.28, base), Vector2(x, base - h), Vector2(x + h * 0.28, base)]), Color("#1c2a2a"))
	draw_rect(Rect2(0, s.y * 0.8, s.x, s.y * 0.2), Color("#2d3a26"))
	# The tower: alternate layers seen end-on (three squares) and side-on (one plank).
	var bw := s.y * 0.082
	var cx := s.x * 0.5
	var base_y := s.y * 0.9
	var cycle := 4.0
	var k := fmod(_t, cycle) / cycle
	var moving := 5  # layer whose middle block slides out
	var shake := sin(_t * 23.0) * 0.8 * clampf(1.0 - absf(k - 0.45) * 4.0, 0.0, 1.0)
	draw_rect(Rect2(cx - bw * 2.2, base_y - 4, bw * 4.4, 6), Color(0, 0, 0, 0.35))
	var top := LAYERS + (1 if k > 0.8 else 0)
	for l in range(top):
		var y := base_y - (l + 1) * bw
		var dx := shake if l > moving else 0.0
		var col: Color = WOOD[(l * 3) % WOOD.size()]
		if l % 2 == 0:
			for c in range(3):
				if l == moving and c == 1:
					continue
				_block(Rect2(cx - bw * 1.5 + c * bw + dx, y, bw - 1.5, bw - 1.5), WOOD[(l + c) % WOOD.size()])
		else:
			_block(Rect2(cx - bw * 1.5 + dx, y, bw * 3 - 1.5, bw - 1.5), col)
	# The block being pulled toward us (grows as it comes out), then carried up.
	var my := base_y - (moving + 1) * bw
	if k < 0.6:
		var out := smoothstep(0.1, 0.6, k)
		var g := 1.0 + out * 0.5
		var r := Rect2(cx - bw * 0.5 * g, my - bw * (g - 1.0) * 0.5 + out * bw * 0.4, bw * g - 1.5, bw * g - 1.5)
		_block(r, Color("#f0c27a"))
		draw_rect(r.grow(2), Color(UiTheme.ACCENT_2, 0.9), false, 2.0)
	elif k < 0.8:
		var u := smoothstep(0.6, 0.8, k)
		var p := Vector2(cx - bw * 0.75, lerpf(my + bw * 0.4, base_y - (LAYERS + 1) * bw - bw * 0.6, u))
		_block(Rect2(p.x, p.y, bw * 1.5, bw * 1.5 * (1.0 - u * 0.33)), Color("#f0c27a"))
	# The odd lit window of a cabin far off.
	draw_rect(Rect2(s.x * 0.14, s.y * 0.74, 5, 4), Color(1, 0.8, 0.4, 0.8))

func _block(r: Rect2, c: Color) -> void:
	draw_rect(r, c)
	draw_line(r.position + Vector2(0, r.size.y * 0.35), r.position + Vector2(r.size.x, r.size.y * 0.4), c.darkened(0.12), 1.0)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), c.lightened(0.18))
	draw_rect(r, c.darkened(0.35), false, 1.0)
