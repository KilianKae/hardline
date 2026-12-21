class_name GamePreview
extends Control
## A start screen card's picture: a tiny animated vignette of the game,
## drawn from code (no assets). The games known here get their own scene;
## a registry entry may bring its own script (`preview` in Games.LIST);
## any other game gets a generated one in its colour, seeded by its id.

var game := {}
var color := Color.WHITE
## The card is focused or hovered: the vignette plays faster and brighter.
var hot := false
var _t := 0.0
var _seed := 0
var _font: Font
var _has_custom := false

func setup(g: Dictionary) -> void:
	game = g
	color = Color(str(g.get("color", "#ffffff")))
	_seed = hash(str(g.get("id", "")))
	_t = float(_seed % 1000) / 100.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_font = UiTheme.display_font()
	# A registry entry's own picture (`preview`): a full-size child that
	# draws over this one; it may read `hot` from its parent.
	var script_path := str(game.get("preview", ""))
	if script_path != "" and ResourceLoader.exists(script_path):
		var pic: Control = (load(script_path) as GDScript).new()
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(pic)
		_has_custom = true
		set_process(false)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta * (1.0 if hot else 0.55)
	queue_redraw()

func _draw() -> void:
	if _has_custom:
		return
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(color.darkened(0.82), 1.0))
	match str(game.get("id", "")):
		"shooter": _shooter()
		"race": _race()
		"tilt": _tilt()
		"keep": _keep()
		"pitline": _pitline()
		"marble": _marble()
		_: _generic()
	# Soft vignette edge.
	var edge := Color(0, 0, 0, 0.35)
	draw_rect(Rect2(0, size.y - 14, size.x, 14), Color(0, 0, 0, 0.18))
	draw_rect(r, edge, false, 2.0)

## A caption inside a card picture that the picture can't overdraw or cut:
## on a dark plate, the font shrunk (down to 8 px) until `text` fits
## `max_w`. `at` is the plate's top-left corner. Draw it last in `_draw()`.
## Returns the plate's rect (to stack another caption under or over it).
static func caption(ci: CanvasItem, text: String, at: Vector2, max_w: float, font_size := 12,
		col := Color(1, 1, 1, 0.9), font: Font = null) -> Rect2:
	var f := font if font != null else ThemeDB.fallback_font
	var fs := font_size
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while w > max_w - 8.0 and fs > 8:
		fs -= 1
		w = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var h := f.get_height(fs)
	var plate := Rect2(at, Vector2(minf(w, max_w - 8.0) + 8.0, h + 4.0))
	ci.draw_rect(plate, Color(0, 0, 0, 0.62))
	ci.draw_string(f, at + Vector2(4, 2 + f.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, max_w - 8.0, fs, col)
	return plate

# --- Vignettes -----------------------------------------------------------------------

func _shooter() -> void:
	var s := size
	for x in range(0, int(s.x), 22):
		draw_line(Vector2(x, 0), Vector2(x, s.y), Color(1, 1, 1, 0.04))
	for y in range(0, int(s.y), 22):
		draw_line(Vector2(0, y), Vector2(s.x, y), Color(1, 1, 1, 0.04))
	draw_rect(Rect2(s.x * 0.46, s.y * 0.3, 26, 26), Color("#5a4a3a"))
	draw_rect(Rect2(s.x * 0.46, s.y * 0.3, 26, 26), Color("#7a6550"), false, 2.0)
	var cols := [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a")]
	var pos: Array[Vector2] = []
	for i in range(3):
		var k := _t * (0.7 + i * 0.23) + i * 2.1
		pos.append(Vector2(s.x * (0.5 + 0.38 * sin(k)), s.y * (0.5 + 0.32 * sin(k * 1.37 + i))))
	for i in range(3):
		var j := (i + 1) % 3
		var phase := fmod(_t * 1.3 + i * 0.37, 1.0)
		if phase < 0.22:
			var a := pos[i]
			var b := pos[j]
			var dir := (b - a).normalized()
			var head := a + dir * (b - a).length() * (phase / 0.22)
			draw_line(head - dir * 16.0, head, Color(1, 0.95, 0.7, 0.9), 2.0)
	for i in range(3):
		draw_circle(pos[i] + Vector2(2, 3), 8.0, Color(0, 0, 0, 0.35))
		draw_circle(pos[i], 8.0, cols[i])
		var aim := (pos[(i + 1) % 3] - pos[i]).normalized()
		draw_line(pos[i], pos[i] + aim * 13.0, Color(0.15, 0.15, 0.18), 4.0)

func _race() -> void:
	var s := size
	var c := s / 2.0
	var rx := s.x * 0.38
	var ry := s.y * 0.3
	draw_rect(Rect2(Vector2.ZERO, s), Color("#2e5a32"))
	var pts := PackedVector2Array()
	for i in range(49):
		var a := TAU * i / 48.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_polyline(pts, Color("#3b3f46"), 22.0, true)
	draw_polyline(pts, Color("#e9e9e9", 0.08), 1.0, true)
	for i in range(0, 48, 3):
		var a := TAU * i / 48.0
		var b := TAU * (i + 1) / 48.0
		draw_line(c + Vector2(cos(a) * rx, sin(a) * ry), c + Vector2(cos(b) * rx, sin(b) * ry), Color(1, 1, 1, 0.5), 1.5)
	# Start line.
	draw_line(c + Vector2(rx - 11, 0), c + Vector2(rx + 11, 0), Color.WHITE, 3.0)
	var cols := [Color("#3ae0d8"), Color("#ff5a4a"), Color("#ffc93a")]
	for i in range(3):
		var a := _t * (1.1 + i * 0.12) + i * 0.7
		var off := (i - 1) * 6.0
		var p := c + Vector2(cos(a) * (rx + off), sin(a) * (ry + off))
		var tangent := Vector2(-sin(a) * rx, cos(a) * ry).normalized()
		var ang := tangent.angle() + 0.25 * sin(_t * 2.0 + i)
		draw_set_transform(p, ang, Vector2.ONE)
		draw_rect(Rect2(-8, -5, 16, 10), Color(0, 0, 0, 0.4))
		draw_rect(Rect2(-7, -4.5, 14, 9), cols[i])
		draw_rect(Rect2(1, -3.5, 4, 7), Color(0.1, 0.12, 0.16))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _tilt() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#141a33"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lit := int(_t * 0.5) % 9
	for i in range(9):
		var p := Vector2(rng.randf_range(0.12, 0.88) * s.x, rng.randf_range(0.12, 0.62) * s.y)
		draw_circle(p, 6.0, Color(0, 0, 0, 0.8))
		if i == lit:
			var glow := 0.5 + 0.5 * sin(_t * 8.0)
			draw_circle(p, 10.0, Color(1, 0.8, 0.2, 0.25 + 0.25 * glow))
			draw_circle(p, 6.0, Color(1, 0.85, 0.3))
	# The rod rises and tilts; the ball rolls along it.
	var rise := fmod(_t * 0.18, 1.0)
	var y := lerpf(s.y * 0.92, s.y * 0.2, rise)
	var tilt := 0.12 * sin(_t * 1.1)
	var l := Vector2(s.x * 0.04, y - tilt * s.x * 0.5)
	var rr := Vector2(s.x * 0.96, y + tilt * s.x * 0.5)
	draw_line(l, rr, Color("#c8ccd6"), 3.0)
	var u := 0.5 + 0.35 * sin(_t * 0.9)
	var bp := l.lerp(rr, u) + Vector2(0, -7)
	draw_circle(bp + Vector2(1.5, 2), 7.0, Color(0, 0, 0, 0.4))
	draw_circle(bp, 7.0, Color("#d8dde6"))
	draw_circle(bp + Vector2(-2, -2), 2.2, Color.WHITE)

func _keep() -> void:
	# The courtyard as the game draws it: a diamond with a keep at each tip
	# (yours at the bottom), wards sliding to meet one spark passed around.
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#0d1220"))
	var c := s * 0.5
	var h := s.y * 0.47
	var tips := [c + Vector2(0, -h), c + Vector2(h, 0), c + Vector2(0, h), c + Vector2(-h, 0)]
	var cols := [Color("#5ee06a"), Color("#ffc93a"), Color("#ff5a4a"), Color("#4aa8ff")]
	draw_colored_polygon(PackedVector2Array(tips), Color("#141c2e"))
	draw_polyline(PackedVector2Array(tips + [tips[0]]), Color(1, 1, 1, 0.16), 2.0)
	# The spark flies tip to tip in turn; each ward slides to meet it.
	var n := int(_t / 0.9)
	var u := _t / 0.9 - n
	var from := n % 4
	var to := (n + 1) % 4
	# Where along its ward hit number m lands.
	var land := func(m: int) -> float: return 0.42 * sin(m * 2.3 + 0.7)
	var offs := [0.0, 0.0, 0.0, 0.0]
	offs[from] = land.call(n)
	offs[to] = land.call(n + 1)
	var ward_r := h * 0.5
	for i in range(4):
		var tip: Vector2 = tips[i]
		var inward := (c - tip).angle()
		# Bricks: two curved rows, one chipped.
		for ring in range(2):
			var r := h * (0.17 + ring * 0.09)
			for b in range(3 + ring):
				if i == 1 and ring == 1 and b == 2:
					continue
				var span := PI * 0.5 / (3 + ring)
				var a0 := inward - PI * 0.25 + b * span + 0.04
				draw_arc(tip, r, a0, a0 + span - 0.08, 6, Color(cols[i], 0.55), h * 0.06)
		draw_circle(tip + Vector2.from_angle(inward) * h * 0.07, h * 0.045, cols[i].lightened(0.3))
		# The ward: it eases toward where the spark will land.
		var o: float = offs[i]
		if i == to:
			o = lerpf(0.0, o, smoothstep(0.0, 0.6, u))
		elif i == from:
			o = lerpf(o, 0.0, smoothstep(0.3, 1.0, u))
		draw_arc(tip, ward_r, inward + o - 0.2, inward + o + 0.2, 10, cols[i], 4.0)
	var p0: Vector2 = tips[from] + Vector2.from_angle((c - tips[from]).angle() + float(offs[from])) * (ward_r + 4.0)
	var p1: Vector2 = tips[to] + Vector2.from_angle((c - tips[to]).angle() + float(offs[to])) * (ward_r + 4.0)
	var sp := p0.lerp(p1, u)
	var trail := (p1 - p0).normalized()
	draw_line(sp - trail * 16.0, sp, Color(1, 0.9, 0.5, 0.35), 3.0)
	draw_circle(sp, 7.0, Color(1, 0.9, 0.5, 0.25))
	draw_circle(sp, 3.5, Color(1, 0.95, 0.75))

func _pitline() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#8a6a45"))
	for y in range(0, int(s.y), 6):
		draw_line(Vector2(0, y), Vector2(s.x, y + 3), Color(0, 0, 0, 0.05))
	var wall := Color("#e8d3ad")
	var w := s.x
	var h := s.y
	var walls := [[Vector2(0.1, 0.25), Vector2(0.7, 0.25)], [Vector2(0.3, 0.5), Vector2(0.9, 0.5)],
		[Vector2(0.1, 0.75), Vector2(0.6, 0.75)], [Vector2(0.7, 0.25), Vector2(0.7, 0.38)],
		[Vector2(0.3, 0.5), Vector2(0.3, 0.62)]]
	for seg: Array in walls:
		draw_line(Vector2(seg[0].x * w, seg[0].y * h), Vector2(seg[1].x * w, seg[1].y * h), wall, 4.0)
	for p: Vector2 in [Vector2(0.82, 0.14), Vector2(0.18, 0.4), Vector2(0.55, 0.38), Vector2(0.8, 0.64), Vector2(0.4, 0.88)]:
		draw_circle(Vector2(p.x * w, p.y * h), 7.0, Color(0.05, 0.03, 0.02))
	draw_circle(Vector2(0.88 * w, 0.88 * h), 9.0, Color(0.05, 0.03, 0.02))
	draw_arc(Vector2(0.88 * w, 0.88 * h), 11.0, 0, TAU, 24, Color("#ffc93a"), 2.0)
	# The ball follows the maze path, back and forth.
	var path := [Vector2(0.06, 0.12), Vector2(0.9, 0.12), Vector2(0.9, 0.38), Vector2(0.12, 0.38),
		Vector2(0.12, 0.62), Vector2(0.9, 0.62), Vector2(0.9, 0.88)]
	var u := fmod(_t * 0.22, 2.0)
	u = u if u < 1.0 else 2.0 - u
	var seg_f := u * (path.size() - 1)
	var i := mini(int(seg_f), path.size() - 2)
	var p: Vector2 = path[i].lerp(path[i + 1], seg_f - i)
	var bp := Vector2(p.x * w, p.y * h)
	draw_circle(bp + Vector2(2, 2), 6.0, Color(0, 0, 0, 0.35))
	draw_circle(bp, 6.0, Color("#d5d9e0"))
	draw_circle(bp + Vector2(-2, -2), 2.0, Color.WHITE)

func _marble() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), Color("#0e1a2b"))
	var tile := Vector2(34, 17)
	for step in range(6):
		var base := Vector2(s.x * 0.12 + step * tile.x * 0.75, s.y * 0.18 + step * tile.y * 0.95)
		for k in range(2):
			var c := base + Vector2(k * tile.x * 0.5, -k * tile.y * 0.5)
			var top := PackedVector2Array([c + Vector2(0, -tile.y / 2), c + Vector2(tile.x / 2, 0), c + Vector2(0, tile.y / 2), c + Vector2(-tile.x / 2, 0)])
			draw_colored_polygon(top, Color("#7ad8ff").darkened(0.35 + 0.06 * step))
			draw_polyline(top + PackedVector2Array([top[0]]), Color(1, 1, 1, 0.15), 1.0)
			draw_colored_polygon(PackedVector2Array([top[3], top[2], top[2] + Vector2(0, 8), top[3] + Vector2(0, 8)]), Color("#1d3550"))
			draw_colored_polygon(PackedVector2Array([top[2], top[1], top[1] + Vector2(0, 8), top[2] + Vector2(0, 8)]), Color("#16293f"))
	var cols := [Color("#ff5a4a"), Color("#ffc93a"), Color("#5ee06a")]
	for i in range(3):
		var u := fmod(_t * 0.25 + i * 0.31, 1.0)
		var p := Vector2(s.x * 0.12, s.y * 0.14).lerp(Vector2(s.x * 0.12 + 5.5 * tile.x * 0.75, s.y * 0.14 + 5.5 * tile.y * 0.95), u)
		p.y -= absf(sin(u * PI * 6.0)) * 6.0
		p.x += (i - 1) * 6.0
		draw_circle(p + Vector2(1, 3), 5.0, Color(0, 0, 0, 0.35))
		draw_circle(p, 5.0, cols[i])
		draw_circle(p + Vector2(-1.5, -1.5), 1.6, Color(1, 1, 1, 0.8))

## Any other game: floating shapes in its colour around its initial.
func _generic() -> void:
	var s := size
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	for i in range(14):
		var base := Vector2(rng.randf() * s.x, rng.randf() * s.y)
		var drift := Vector2(sin(_t * rng.randf_range(0.3, 0.9) + i), cos(_t * rng.randf_range(0.3, 0.9) + i * 1.7)) * 10.0
		var r := rng.randf_range(4.0, 16.0)
		var c := Color(color, rng.randf_range(0.12, 0.4))
		match rng.randi() % 3:
			0: draw_circle(base + drift, r, c)
			1: draw_rect(Rect2(base + drift - Vector2(r, r), Vector2(r, r) * 2.0), c)
			_:
				var p := base + drift
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, r), p + Vector2(-r, r)]), c)
	var letter := str(game.get("title", "?")).left(1)
	var fs := int(s.y * 0.62)
	var tw := _font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(_font, Vector2((s.x - tw) / 2.0 + 3, s.y * 0.72 + 3), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.4))
	draw_string(_font, Vector2((s.x - tw) / 2.0, s.y * 0.72), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
