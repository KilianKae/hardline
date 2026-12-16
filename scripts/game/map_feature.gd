class_name MapFeature
extends Node2D
## Floor marks for a map's special tiles, drawn as clean vector shapes:
## teleporters (swirl in the pair's colour), jump pads (chevrons pointing at
## the landing), landings, power weapon and power-up pads, hill zones. The
## metal base is lit like the floor; the coloured marks sit on an unshaded,
## additive child so they read in the dark. Pads and hills look dormant
## until `set_active(true)` (game modes and the arsenal light them up).

enum Kind { TELEPORTER, JUMP_PAD, LANDING, POWER_PAD, POWERUP_PAD, HILL }

const PLATE := Color(0.11, 0.12, 0.15)
const RIM := Color(0.34, 0.37, 0.44)
const BOLT := Color(0.52, 0.55, 0.62)
const JUMP_COLOR := Color("#ffb43a")
const POWER_COLOR := Color("#ff5a3a")
const POWERUP_COLOR := Color("#b48cff")
const HILL_COLOR := Color("#ffe14a")

var kind := Kind.TELEPORTER
var color := Color.WHITE
## Jump pads: direction to the landing (radians).
var angle := 0.0
## Hill zones: size in px (the node sits at the zone's centre).
var size := Vector2(64, 64)
var active := false
var _t := 0.0
var _glow: Node2D
var _light: PointLight2D

func setup(feature_kind: Kind, pos: Vector2, tint: Color) -> MapFeature:
	kind = feature_kind
	position = pos
	color = tint
	_t = Fx.rng.randf() * 10.0
	_glow = Node2D.new()
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_glow.material = mat
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	if kind in [Kind.TELEPORTER, Kind.JUMP_PAD]:
		_light = PointLight2D.new()
		_light.texture = Fx.tex("light")
		_light.texture_scale = 0.9 if kind == Kind.TELEPORTER else 0.6
		_light.color = color
		_light.energy = 0.7 if kind == Kind.TELEPORTER else 0.45
		add_child(_light)
	return self

## Pads and hills: lit (live) or dormant.
func set_active(on: bool) -> void:
	active = on
	queue_redraw()
	_glow.queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	if kind != Kind.HILL or active:
		_glow.queue_redraw()
	if _light != null and kind == Kind.TELEPORTER:
		_light.energy = 0.6 + 0.15 * sin(_t * 3.0)

# --- Base (lit) ----------------------------------------------------------------

func _draw() -> void:
	match kind:
		Kind.TELEPORTER:
			draw_circle(Vector2(3, 4), 30.0, Color(0, 0, 0, 0.3))
			draw_circle(Vector2.ZERO, 29.0, RIM)
			draw_circle(Vector2.ZERO, 25.0, PLATE)
			for i in range(4):
				draw_circle(Vector2.RIGHT.rotated(TAU * i / 4.0 + PI / 4.0) * 27.0, 2.0, BOLT)
		Kind.JUMP_PAD:
			var r := Rect2(-27, -27, 54, 54)
			draw_rect(Rect2(r.position + Vector2(3, 4), r.size), Color(0, 0, 0, 0.3))
			draw_rect(r, RIM)
			# Hazard rim: amber and dark stripes around the plate.
			for i in range(8):
				var a := Vector2(-27 + i * 6.75, -27)
				draw_colored_polygon(PackedVector2Array([a, a + Vector2(3.4, 0), a + Vector2(3.4, 5), a + Vector2(0, 5)]),
					JUMP_COLOR.darkened(0.35))
				var b := Vector2(-27 + i * 6.75, 22)
				draw_colored_polygon(PackedVector2Array([b, b + Vector2(3.4, 0), b + Vector2(3.4, 5), b + Vector2(0, 5)]),
					JUMP_COLOR.darkened(0.35))
			draw_rect(r.grow(-5.0), PLATE)
		Kind.LANDING:
			pass
		Kind.POWER_PAD:
			var hex := _ngon(6, 31.0, PI / 6.0)
			draw_colored_polygon(_shifted(hex, Vector2(3, 4)), Color(0, 0, 0, 0.3))
			draw_colored_polygon(hex, RIM)
			draw_colored_polygon(_ngon(6, 26.0, PI / 6.0), PLATE)
			for p in _ngon(6, 28.5, 0.0):
				draw_circle(p, 1.8, BOLT)
		Kind.POWERUP_PAD:
			var oct := _ngon(8, 30.0, PI / 8.0)
			draw_colored_polygon(_shifted(oct, Vector2(3, 4)), Color(0, 0, 0, 0.3))
			draw_colored_polygon(oct, RIM)
			draw_colored_polygon(_ngon(8, 25.0, PI / 8.0), PLATE)
			for p in _ngon(4, 27.5, PI / 4.0):
				draw_circle(p, 1.8, BOLT)
		Kind.HILL:
			draw_rect(Rect2(-size / 2.0, size), Color(HILL_COLOR, 0.05 if not active else 0.1))

# --- Glow (unshaded, additive) --------------------------------------------------

func _draw_glow() -> void:
	match kind:
		Kind.TELEPORTER: _glow_teleporter()
		Kind.JUMP_PAD: _glow_jump()
		Kind.LANDING: _glow_landing()
		Kind.POWER_PAD: _glow_pad(_ngon(6, 22.0, PI / 6.0), POWER_COLOR)
		Kind.POWERUP_PAD: _glow_pad(_ngon(4, 20.0, 0.0), POWERUP_COLOR)
		Kind.HILL: _glow_hill()

func _glow_teleporter() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 3.0)
	_glow.draw_arc(Vector2.ZERO, 24.0, 0.0, TAU, 40, Color(color, 0.55 + 0.25 * pulse), 2.5, true)
	# Three swirl arms turning inward.
	for arm in range(3):
		var base := _t * 2.6 + TAU * arm / 3.0
		var pts := PackedVector2Array()
		for s in range(10):
			var k := s / 9.0
			pts.append(Vector2.RIGHT.rotated(base + k * 2.2) * lerpf(21.0, 5.0, k))
		_glow.draw_polyline(pts, Color(color, 0.85), 3.0, true)
	_glow.draw_circle(Vector2.ZERO, 5.0 + 2.0 * pulse, Color(color.lerp(Color.WHITE, 0.5), 0.8))

func _glow_jump() -> void:
	var dir := Vector2.RIGHT.rotated(angle)
	var side := dir.orthogonal()
	for i in range(3):
		var k := pow(maxf(0.0, sin(_t * 6.0 - i * 1.1)), 2.0)
		var tip := dir * (-8.0 + i * 9.0 + 6.0)
		var pts := PackedVector2Array([tip - dir * 8.0 + side * 11.0, tip, tip - dir * 8.0 - side * 11.0])
		_glow.draw_polyline(pts, Color(JUMP_COLOR, 0.3 + 0.7 * k), 4.0, true)

func _glow_landing() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 2.4)
	var segs := 12
	for i in range(segs):
		var a := _t * 0.6 + TAU * i / segs
		_glow.draw_arc(Vector2.ZERO, 25.0, a, a + TAU / segs * 0.55, 4, Color(JUMP_COLOR, 0.35 + 0.2 * pulse), 2.5, true)
	_glow.draw_circle(Vector2.ZERO, 3.0, Color(JUMP_COLOR, 0.5))

func _glow_pad(shape: PackedVector2Array, tint: Color) -> void:
	var closed := shape.duplicate()
	closed.append(shape[0])
	if active:
		var pulse := 0.5 + 0.5 * sin(_t * 4.0)
		_glow.draw_polyline(closed, Color(tint, 0.6 + 0.4 * pulse), 3.0, true)
		_glow.draw_arc(Vector2.ZERO, 28.0, _t * 2.0, _t * 2.0 + PI * 0.6, 12, Color(tint, 0.9), 2.5, true)
		_glow.draw_arc(Vector2.ZERO, 28.0, _t * 2.0 + PI, _t * 2.0 + PI * 1.6, 12, Color(tint, 0.9), 2.5, true)
	else:
		# Dormant: a dim outline that breathes slowly.
		_glow.draw_polyline(closed, Color(tint, 0.22 + 0.08 * sin(_t * 1.2)), 2.0, true)
		_glow.draw_circle(Vector2.ZERO, 3.0, Color(tint, 0.3))

func _glow_hill() -> void:
	var r := Rect2(-size / 2.0, size).grow(-4.0)
	var a := 0.75 if active else 0.35
	var dash := 12.0
	var edges := [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
		[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]
	var shift := fmod(_t * 18.0, dash * 2.0) if active else 0.0
	for e: Array in edges:
		var from: Vector2 = e[0]
		var to: Vector2 = e[1]
		var length := from.distance_to(to)
		var d := (to - from) / length
		var s := shift - dash * 2.0
		while s < length:
			var s0 := maxf(0.0, s)
			var s1 := minf(length, s + dash)
			if s1 > s0:
				_glow.draw_line(from + d * s0, from + d * s1, Color(HILL_COLOR, a * 0.6), 2.0, true)
			s += dash * 2.0
	# Corner brackets.
	for c: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var sx := 1.0 if c.x < 0.0 else -1.0
		var sy := 1.0 if c.y < 0.0 else -1.0
		_glow.draw_polyline(PackedVector2Array([c + Vector2(18 * sx, 0), c, c + Vector2(0, 18 * sy)]),
			Color(HILL_COLOR, a), 3.0, true)

# --- Shapes ----------------------------------------------------------------------

static func _ngon(n: int, radius: float, phase: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(n):
		pts.append(Vector2.RIGHT.rotated(phase + TAU * i / n) * radius)
	return pts

static func _shifted(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p + by)
	return out
