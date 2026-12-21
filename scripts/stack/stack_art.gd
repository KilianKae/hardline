class_name StackArt
extends RefCounted
## Teeterline's drawing, all procedural: glazed clay blocks with a bevel, a
## glossy top and a darker foot; frost glaze, the bloated look and rush
## embers on cursed pieces; four skies (dusk, dawn, noon, night) with
## drifting cloud banks; the stone plinth each tower stands on; the gold
## finish ribbon.

const STONE := Color("#6c6378")
const STONE_DARK := Color("#3a3446")
const GOLD := Color("#ffd166")
## The skies a round can have (picked from its deal): name, top, middle, low,
## cloud, sun (or moon) colour, how high the sun sits (0 horizon, 1 top), stars.
const SKIES := [
	["DUSK", Color("#1d1640"), Color("#5b3a78"), Color("#f08a5d"), Color("#ffd6c2"), Color(1.0, 0.9, 0.7), 0.16, false],
	["DAWN", Color("#27406e"), Color("#b98bb4"), Color("#ffd9a8"), Color("#fff1e8"), Color(1.0, 0.95, 0.8), 0.1, false],
	["NOON", Color("#2f7fcf"), Color("#74b8ec"), Color("#cfeaff"), Color("#ffffff"), Color(1.0, 1.0, 0.92), 0.82, false],
	["NIGHT", Color("#05081a"), Color("#111c44"), Color("#283766"), Color("#7d8bb8"), Color(0.9, 0.93, 1.0), 0.7, true],
]

static func piece_color(kind: int, flags: int) -> Color:
	var c: Color = StackPieces.COLORS[clampi(kind, 0, StackPieces.COUNT - 1)]
	if flags & StackPieces.F_ICE:
		c = Color("#bdf1ff")
	elif flags & StackPieces.F_BLOAT:
		c = c.lerp(Color("#c46bff"), 0.45)
	elif flags & StackPieces.F_MORTAR:
		c = c.lerp(Color("#e8dcc0"), 0.35)
	return c

## One block face, centred at `at` (screen), `size` px, turned `angle`
## (screen radians, clockwise).
static func cell(ci: CanvasItem, at: Vector2, size: float, angle: float, col: Color, flags := 0, alpha := 1.0, scale_xy := Vector2.ONE) -> void:
	ci.draw_set_transform(at, angle, scale_xy)
	var h := size * 0.5
	var ice := flags & StackPieces.F_ICE
	var a := alpha * (0.82 if ice else 1.0)
	var edge := col.darkened(0.55)
	ci.draw_rect(Rect2(-h, -h, size, size), Color(edge, a))
	var inset := maxf(1.0, size * 0.07)
	var r := Rect2(-h + inset, -h + inset, size - inset * 2.0, size - inset * 2.0)
	ci.draw_rect(r, Color(col, a))
	if size >= 7.0:
		var band := r.size.y * 0.26
		ci.draw_rect(Rect2(r.position, Vector2(r.size.x, band)), Color(col.lightened(0.32), a))
		ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - band * 0.8), Vector2(r.size.x, band * 0.8)), Color(col.darkened(0.22), a))
		ci.draw_rect(Rect2(r.position + Vector2(r.size.x * 0.14, r.size.y * 0.1), Vector2(r.size.x * 0.22, r.size.y * 0.1)), Color(1, 1, 1, 0.55 * a))
		if ice:
			ci.draw_line(r.position + Vector2(r.size.x * 0.2, r.size.y * 0.85), r.position + Vector2(r.size.x * 0.85, r.size.y * 0.2), Color(1, 1, 1, 0.7 * a), maxf(1.0, size * 0.06))
		if flags & StackPieces.F_BLOAT:
			var d := size * 0.16
			for p: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				ci.draw_circle(p * (h - d * 1.3), d * 0.35, Color(col.darkened(0.45), a))
		if flags & StackPieces.F_MORTAR:
			ci.draw_rect(Rect2(-h + inset * 0.5, -h + inset * 0.5, size - inset, size - inset), Color(0.98, 0.88, 0.52, 0.75 * a), false, maxf(1.0, size * 0.07))
	if flags & StackPieces.F_RUSH:
		ci.draw_rect(Rect2(-h, -h, size, size), Color(1.0, 0.45, 0.2, 0.8 * alpha), false, maxf(1.0, size * 0.08))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## A whole piece: `to_screen` maps a cell point (y up) to the screen.
static func piece(ci: CanvasItem, kind: int, pos: Vector2, angle: float, flags: int, ppc: float, to_screen: Callable, alpha := 1.0, tint := Color.TRANSPARENT, scale_xy := Vector2.ONE) -> void:
	var col := piece_color(kind, flags)
	if tint.a > 0.0:
		col = col.lerp(tint, tint.a)
	var s := StackPieces.scale_for(flags)
	for c in StackPieces.world_cells(kind, pos, angle, flags):
		cell(ci, to_screen.call(c), ppc * s, -angle, col, flags, alpha, scale_xy)

## The sky behind a pane: dusk gradient, a low sun and slow cloud banks.
## `lift` (cells the view looks up) parallaxes the clouds.
static func _sky_band(top: Color, mid: Color, low: Color, kk: float) -> Color:
	return top.lerp(mid, clampf(kk / 0.62, 0.0, 1.0)) if kk < 0.62 else mid.lerp(low, clampf((kk - 0.62) / 0.38, 0.0, 1.0))

static func sky(ci: CanvasItem, r: Rect2, t: float, lift: float, dim := 0.0, theme := 0) -> void:
	var th: Array = SKIES[posmod(theme, SKIES.size())]
	var top: Color = th[1]
	var mid: Color = th[2]
	var low: Color = th[3]
	var cloud: Color = th[4]
	var sun_c: Color = th[5]
	var lift_off := lift * 0.004
	var k_mid := clampf(0.62 + lift_off, 0.05, 0.95)
	var c_top := _sky_band(top, mid, low, clampf(0.0 - lift_off, 0.0, 1.0)).darkened(dim)
	var c_mid := _sky_band(top, mid, low, clampf(k_mid - lift_off, 0.0, 1.0)).darkened(dim)
	var c_low := _sky_band(top, mid, low, clampf(1.0 - lift_off, 0.0, 1.0)).darkened(dim)
	var y0 := r.position.y
	var y1 := r.position.y + r.size.y * k_mid
	var y2 := r.end.y
	ci.draw_polygon(
		PackedVector2Array([Vector2(r.position.x, y0), Vector2(r.end.x, y0), Vector2(r.end.x, y1), Vector2(r.position.x, y1)]),
		PackedColorArray([c_top, c_top, c_mid, c_mid])
	)
	ci.draw_polygon(
		PackedVector2Array([Vector2(r.position.x, y1), Vector2(r.end.x, y1), Vector2(r.end.x, y2), Vector2(r.position.x, y2)]),
		PackedColorArray([c_mid, c_mid, c_low, c_low])
	)
	if bool(th[7]):
		# Stars, thinning toward the horizon.
		var srng := RandomNumberGenerator.new()
		srng.seed = 11
		for i in range(70):
			var sp := Vector2(srng.randf() * r.size.x, fposmod(srng.randf() * r.size.y * 0.9 + lift * 3.0, r.size.y))
			var tw := 0.5 + 0.5 * sin(t * srng.randf_range(1.0, 3.0) + i)
			ci.draw_circle(r.position + sp, srng.randf_range(0.8, 1.8), Color(1, 1, 1, (0.25 + 0.5 * tw) * (1.0 - sp.y / r.size.y)).darkened(dim))
	# The sun (the moon at night), sinking as the view looks up.
	var sun := Vector2(r.position.x + r.size.x * (0.78 if theme != 1 else 0.2), r.end.y - r.size.y * float(th[6]) + lift * 2.0)
	if sun.y < r.end.y + 60.0:
		for k in range(4):
			ci.draw_circle(sun, r.size.y * (0.05 + k * 0.035), Color(sun_c.lerp(low, 0.3), 0.12 - k * 0.025).darkened(dim))
		ci.draw_circle(sun, r.size.y * 0.035, Color(sun_c, 0.9).darkened(dim))
	# Cloud banks: soft overlapping discs drifting sideways.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(9):
		var depth := rng.randf_range(0.3, 1.0)
		var w := r.size.x * rng.randf_range(0.25, 0.5)
		var x := fposmod(rng.randf() * r.size.x * 1.6 + t * 6.0 * depth, r.size.x + w * 2.0) - w + r.position.x
		var y := r.position.y + r.size.y * rng.randf_range(0.35, 1.05) + lift * depth * 6.0
		if y > r.end.y + 40.0 or y < r.position.y - 40.0:
			continue
		var col := cloud.lerp(mid, 1.0 - depth * 0.7)
		col.a = 0.18 + depth * 0.2
		for k in range(6):
			var cx := x + w * (k / 5.0)
			var rr := w * (0.12 + 0.08 * sin(k * 1.7 + i))
			ci.draw_circle(Vector2(cx, y - rr * 0.3), rr, col.darkened(dim))

## The stone plinth under the base, the player's banner on it.
static func plinth(ci: CanvasItem, top_left: Vector2, w: float, ppc: float, depth: float, banner: Color) -> void:
	var h := depth
	ci.draw_rect(Rect2(top_left, Vector2(w, h)), STONE_DARK)
	ci.draw_rect(Rect2(top_left + Vector2(ppc * 0.12, 0), Vector2(w - ppc * 0.24, h)), STONE)
	# Courses of stone.
	var row := ppc * 0.75
	var y := top_left.y + row
	var odd := false
	while y < top_left.y + h:
		ci.draw_line(Vector2(top_left.x, y), Vector2(top_left.x + w, y), STONE_DARK, maxf(1.0, ppc * 0.05))
		var x := top_left.x + (ppc * 0.6 if odd else ppc * 1.2)
		while x < top_left.x + w:
			ci.draw_line(Vector2(x, y - row), Vector2(x, y), STONE_DARK, maxf(1.0, ppc * 0.05))
			x += ppc * 1.25
		odd = not odd
		y += row
	# Cap stone.
	ci.draw_rect(Rect2(top_left - Vector2(ppc * 0.15, ppc * 0.18), Vector2(w + ppc * 0.3, ppc * 0.3)), STONE.lightened(0.2))
	# Banner hanging off the front.
	var bw := w * 0.36
	var bx := top_left.x + (w - bw) * 0.5
	var by := top_left.y + ppc * 0.2
	var pts := PackedVector2Array([Vector2(bx, by), Vector2(bx + bw, by), Vector2(bx + bw, by + ppc * 1.4), Vector2(bx + bw * 0.5, by + ppc * 1.0), Vector2(bx, by + ppc * 1.4)])
	ci.draw_colored_polygon(pts, banner.darkened(0.1))
	ci.draw_polyline(pts + PackedVector2Array([pts[0]]), banner.darkened(0.5), maxf(1.0, ppc * 0.05))

## The race's finish ribbon across the pane at screen height y.
static func ribbon(ci: CanvasItem, x0: float, x1: float, y: float, ppc: float, t: float, lit := 0.0) -> void:
	var col := GOLD.lerp(Color.WHITE, lit * 0.6)
	var seg := maxf(6.0, ppc * 0.5)
	var x := x0
	var i := 0
	while x < x1:
		var wob := sin(t * 3.0 + x * 0.05) * ppc * 0.05
		var c := col if i % 2 == 0 else Color(0.15, 0.1, 0.2)
		ci.draw_rect(Rect2(x, y - ppc * 0.09 + wob, minf(seg, x1 - x), ppc * 0.18), Color(c, 0.85))
		x += seg
		i += 1
	ci.draw_line(Vector2(x0, y), Vector2(x1, y), Color(col, 0.25 + 0.4 * lit), maxf(1.0, ppc * 0.04))
