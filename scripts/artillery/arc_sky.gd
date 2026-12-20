class_name ArcSky
extends Control
## The sky behind Arcline's battlefield, in screen space: the palette's
## gradient, a sun (a moon and stars at night), two ranges of far hills that
## slide a little with the camera, and clouds that drift with the wind (the
## easiest way to feel it before reading the gauge).

var pal: Dictionary = ArcView.PALETTES[0]
var wind := 0.0
## Camera centre in world units and the world width (parallax).
var cam_x := 960.0
var world_w := 1920.0
var _ranges: Array = []  # per range: PackedFloat32Array of heights (0..1)
var _clouds: Array = []  # [x share, y share, scale, speed]
## Wind streaks: [x share, y share, length, speed]; as many show as the
## wind is strong, all moving with it.
var _streaks: Array = []
var _stars: Array = []
var _t := 0.0
var _seed := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func set_style(style: int, seed_v: int) -> void:
	pal = ArcView.PALETTES[style % ArcView.PALETTES.size()]
	_seed = seed_v
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	_ranges.clear()
	for r in range(2):
		var h := PackedFloat32Array()
		var ph := [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
		for i in range(161):
			var x := i / 160.0
			var y := 0.5 + sin(x * (5.0 + r * 3.0) + ph[0]) * 0.22 + sin(x * (13.0 + r * 5.0) + ph[1]) * 0.1 + sin(x * 31.0 + ph[2]) * 0.04
			h.append(y)
		_ranges.append(h)
	_clouds.clear()
	for i in range(7):
		_clouds.append([rng.randf(), rng.randf_range(0.17, 0.42), rng.randf_range(0.6, 1.4), rng.randf_range(0.7, 1.3)])  # below the HUD band
	_stars.clear()
	for i in range(140):
		_stars.append([rng.randf(), rng.randf() * 0.7, rng.randf_range(0.6, 1.8), rng.randf() * TAU])
	queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	for c: Array in _clouds:
		c[0] = fposmod(float(c[0]) + wind * 0.0016 * float(c[3]) * delta + 0.002 * delta, 1.3)
	if _streaks.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		for i in range(24):
			_streaks.append([rng.randf(), rng.randf_range(0.13, 0.55), rng.randf_range(40.0, 110.0), rng.randf_range(0.7, 1.4)])
	for st: Array in _streaks:
		st[0] = fposmod(float(st[0]) + wind * 0.022 * float(st[3]) * delta, 1.2)
	queue_redraw()

func _draw() -> void:
	var sz := size
	var sky: Array = pal.sky
	var cols := PackedColorArray([sky[0], sky[0], sky[1], sky[1]])
	var mid := sz.y * 0.5
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(sz.x, 0), Vector2(sz.x, mid), Vector2(0, mid)]), cols)
	draw_polygon(PackedVector2Array([Vector2(0, mid), Vector2(sz.x, mid), Vector2(sz.x, sz.y), Vector2(0, sz.y)]),
		PackedColorArray([sky[1], sky[1], sky[2], sky[2]]))
	var par := (cam_x / maxf(1.0, world_w) - 0.5)
	if bool(pal.stars):
		for s: Array in _stars:
			var tw := 0.55 + 0.45 * sin(_t * 1.7 + float(s[3]))
			draw_circle(Vector2(fposmod(float(s[0]) - par * 0.02, 1.0) * sz.x, float(s[1]) * sz.y), float(s[2]) * 0.8, Color(1, 1, 1, 0.75 * tw))
	# Sun (or moon) with a soft halo.
	var sun_c: Color = pal.sun
	var sp := Vector2(sz.x * (0.72 - par * 0.03), sz.y * (0.2 if bool(pal.stars) else 0.32))
	for k in range(6):
		draw_circle(sp, 46.0 + k * 22.0, Color(sun_c, 0.05))
	draw_circle(sp, 38.0, sun_c)
	if bool(pal.stars):
		draw_circle(sp + Vector2(12, -8), 33.0, Color(sky[0], 0.85))
	# Clouds.
	var cloud_c: Color = pal.cloud
	for c: Array in _clouds:
		var x := (float(c[0]) - 0.15 - par * 0.05) * sz.x
		var y := float(c[1]) * sz.y
		var k := float(c[2])
		for b in range(5):
			var off := Vector2((b - 2) * 26.0 * k, -absf(b - 2.0) * -6.0 * k - (8.0 * k if b == 2 else 0.0))
			draw_circle(Vector2(x, y) + off, (22.0 - absf(b - 2.0) * 3.0) * k, Color(cloud_c, 0.16 if bool(pal.stars) else 0.32))
	# Wind streaks: none in a calm, a sky full of them in a gale.
	var n := int(round(absf(wind) / 10.0 * _streaks.size()))
	var sc: Color = pal.cloud
	for i in range(mini(n, _streaks.size())):
		var st: Array = _streaks[i]
		var x := (float(st[0]) - 0.1) * sz.x
		var y := float(st[1]) * sz.y
		var ln := float(st[2]) * (0.6 + absf(wind) * 0.06)
		var tail := -signf(wind) * ln
		var a := (0.22 if bool(pal.stars) else 0.34) * clampf(absf(wind) / 3.0, 0.3, 1.0)
		draw_line(Vector2(x + tail, y), Vector2(x, y), Color(sc, a * 0.4), 3.0)
		draw_line(Vector2(x + tail * 0.5, y), Vector2(x, y), Color(sc, a), 2.0)
	# Far ranges, faded into the haze.
	var hills: Array = pal.hills
	for r in range(_ranges.size()):
		var h: PackedFloat32Array = _ranges[r]
		var col: Color = (hills[r] as Color).lerp(sky[2], 0.45 - r * 0.2)
		var base := sz.y * (0.58 + r * 0.1)
		var amp := sz.y * (0.22 - r * 0.05)
		var shift := par * (40.0 + r * 70.0)
		var pts := PackedVector2Array()
		pts.append(Vector2(0, sz.y))
		for i in range(h.size()):
			pts.append(Vector2(i / 160.0 * (sz.x + 160.0) - 80.0 - shift, base - h[i] * amp))
		pts.append(Vector2(sz.x, sz.y))
		draw_colored_polygon(pts, col)
