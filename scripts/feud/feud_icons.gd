extends RefCounted
## The signs on Feudline's screen, drawn in code: stores, buildings, orders, crafts and the
## soldiers' skills. (The soldiers' own signs are in FeudHud.icon, as the field uses them too.)
## All are drawn round `at`, reaching about `r` to each side.

const D = preload("res://scripts/feud/feud_data.gd")
const INK := Color("#17130e")   # what is cut out of a sign

static func _p(on: CanvasItem, at: Vector2, r: float, col: Color, xy: Array) -> void:
	var pts := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		pts.append(at + Vector2(xy[i], xy[i + 1]) * r)
	on.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	on.draw_polyline(pts, col, 0.8, true)   # smooth edges

static func _l(on: CanvasItem, at: Vector2, r: float, col: Color, xy: Array, wide := 0.24) -> void:
	var pts := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		pts.append(at + Vector2(xy[i], xy[i + 1]) * r)
	on.draw_polyline(pts, col, maxf(1.0, wide * r), true)

static func iron(on: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	_p(on, at, r, col, [-0.52, -0.12, -0.32, -0.75, 0.32, -0.75, 0.52, -0.12])
	_p(on, at, r, col.darkened(0.18), [-1.0, 0.75, -0.8, 0.1, -0.2, 0.1, -0.06, 0.75])
	_p(on, at, r, col.darkened(0.18), [0.06, 0.75, 0.2, 0.1, 0.8, 0.1, 1.0, 0.75])

static func food(on: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	_l(on, at, r, col, [0.0, 1.0, 0.0, -0.4], 0.16)
	_p(on, at, r, col, [0.0, -1.05, 0.22, -0.7, 0.0, -0.35, -0.22, -0.7])
	for i in 3:
		var y := -0.3 + i * 0.4
		for s: float in [-1.0, 1.0]:
			_p(on, at, r, col, [s * 0.08, y + 0.2, s * 0.16, y - 0.18, s * 0.62, y - 0.36, s * 0.5, y + 0.06])

static func shield(on: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	_p(on, at, r, col, [-0.75, -0.85, 0.0, -0.98, 0.75, -0.85, 0.72, 0.1, 0.42, 0.62, 0.0, 1.0, -0.42, 0.62, -0.72, 0.1])

static func sword(on: CanvasItem, at: Vector2, r: float, col: Color, s := 1.0) -> void:
	_p(on, at, r, col, [s * 0.95, -0.95, s * 0.88, -0.55, s * -0.32, 0.55, s * -0.55, 0.32, s * 0.55, -0.88])
	_l(on, at, r, col, [s * -0.75, 0.1, s * -0.1, 0.75], 0.2)
	_l(on, at, r, col, [s * -0.45, 0.45, s * -0.88, 0.88], 0.24)

static func arrow(on: CanvasItem, at: Vector2, r: float, col: Color, way: Vector2) -> void:
	var side := way.orthogonal()
	var a := at - way * r
	var tip := at + way * r
	on.draw_line(a, tip - way * r * 0.4, col, maxf(1.0, r * 0.2), true)
	on.draw_colored_polygon(PackedVector2Array([tip, tip - way * r * 0.7 + side * r * 0.36, tip - way * r * 0.7 - side * r * 0.36]), col)
	for s: float in [-1.0, 1.0]:
		on.draw_line(a + way * r * 0.3, a + side * s * r * 0.32, col, maxf(1.0, r * 0.16), true)

static func build(on: CanvasItem, type: int, at: Vector2, r: float, col: Color) -> void:
	match type:
		D.Build.MINE:
			_l(on, at, r, col, [-0.75, 0.95, 0.42, -0.42], 0.24)
			_p(on, at, r, col, [-0.6, -0.85, 0.05, -0.95, 0.62, -0.62, 0.95, -0.05, 0.85, 0.6, 0.55, 0.0, 0.22, -0.32, 0.0, -0.55])
		D.Build.DEEP:
			build(on, D.Build.MINE, at + Vector2(-0.22, -0.12) * r, r * 0.85, col)
			for y: float in [0.3, 0.66]:
				_l(on, at, r, col, [0.3, y, 0.64, y + 0.3, 0.98, y], 0.2)
		D.Build.FARM:
			_p(on, at, r, col, [-0.8, 0.95, -0.8, -0.15, -0.5, -0.65, 0.0, -0.95, 0.5, -0.65, 0.8, -0.15, 0.8, 0.95])
			_p(on, at, r, INK, [-0.32, 0.95, -0.32, 0.2, 0.32, 0.2, 0.32, 0.95])
			_l(on, at, r, col, [-0.32, 0.95, 0.32, 0.2], 0.12)
			_l(on, at, r, col, [0.32, 0.95, -0.32, 0.2], 0.12)
		D.Build.MANOR:
			_p(on, at, r, col, [-1.0, 0.95, -1.0, -0.1, -0.5, -0.7, 0.0, -0.1, 0.0, 0.95])
			_p(on, at, r, col, [0.05, 0.95, 0.05, 0.15, 1.0, 0.15, 1.0, 0.95])
			_p(on, at, r, col, [0.05, 0.02, 0.05, -0.4, 0.8, -0.4, 1.0, 0.02])
			_p(on, at, r, col, [0.4, -0.4, 0.4, -0.95, 0.66, -0.95, 0.66, -0.4])
			_p(on, at, r, INK, [-0.68, 0.95, -0.68, 0.3, -0.32, 0.3, -0.32, 0.95])
		D.Build.YARD:
			_l(on, at, r, col, [-0.6, -1.0, -0.6, 1.0], 0.2)
			_p(on, at, r, col, [-0.5, -0.9, 0.95, -0.9, 0.55, -0.4, 0.95, 0.12, -0.5, 0.12])
		D.Build.TOWER:
			_p(on, at, r, col, [-0.62, -0.95, -0.34, -0.95, -0.34, -0.7, -0.14, -0.7, -0.14, -0.95, 0.14, -0.95, 0.14, -0.7, 0.34, -0.7, 0.34, -0.95, 0.62, -0.95, 0.62, -0.32, 0.42, -0.15, 0.5, 0.95, -0.5, 0.95, -0.42, -0.15, -0.62, -0.32])
			_l(on, at, r, INK, [0.0, 0.05, 0.0, 0.45], 0.18)
		D.Build.CASTLE:
			for s: float in [-1.0, 1.0]:
				_p(on, at, r, col, [s * 1.0, 0.9, s * 1.0, -0.45, s * 0.7, -1.0, s * 0.4, -0.45, s * 0.4, 0.9])
			_p(on, at, r, col, [-0.45, 0.9, -0.45, -0.1, -0.28, -0.1, -0.28, 0.08, -0.1, 0.08, -0.1, -0.1, 0.1, -0.1, 0.1, 0.08, 0.28, 0.08, 0.28, -0.1, 0.45, -0.1, 0.45, 0.9])
			_p(on, at, r, INK, [-0.2, 0.9, -0.2, 0.5, 0.0, 0.32, 0.2, 0.5, 0.2, 0.9])
		D.Build.KEEP:
			_p(on, at, r, col, [-0.8, 0.95, -0.8, -0.5, -0.5, -0.5, -0.5, -0.25, -0.18, -0.25, -0.18, -0.5, 0.18, -0.5, 0.18, -0.25, 0.5, -0.25, 0.5, -0.5, 0.8, -0.5, 0.8, 0.95])
			_l(on, at, r, col, [0.0, -0.3, 0.0, -1.05], 0.12)
			_p(on, at, r, col, [0.0, -1.05, 0.55, -0.88, 0.0, -0.68])
			_p(on, at, r, INK, [-0.22, 0.95, -0.22, 0.4, 0.0, 0.2, 0.22, 0.4, 0.22, 0.95])
		D.Build.SMITHY:
			_p(on, at, r, col, [-1.0, -0.6, -0.4, -0.6, -0.4, -0.72, 0.95, -0.72, 0.95, -0.35, 0.4, -0.05, 0.3, 0.35, 0.65, 0.6, 0.65, 0.85, -0.6, 0.85, -0.6, 0.6, -0.22, 0.35, -0.3, -0.05, -0.75, -0.25])
		D.Build.WORKS:
			on.draw_arc(at, r * 0.52, 0, TAU, 24, col, r * 0.36, true)
			for i in 8:
				var d := Vector2.from_angle(i * TAU / 8.0)
				on.draw_line(at + d * r * 0.6, at + d * r, col, r * 0.3, true)
		D.Build.MARKET:
			_l(on, at, r, col, [0.0, -0.95, 0.0, 0.85], 0.16)
			_l(on, at, r, col, [-0.45, 0.88, 0.45, 0.88], 0.2)
			_l(on, at, r, col, [-0.75, -0.65, 0.75, -0.65], 0.16)
			for s: float in [-0.68, 0.68]:
				_l(on, at, r, col, [s - 0.3, 0.15, s, -0.6, s + 0.3, 0.15], 0.09)
				_p(on, at, r, col, [s - 0.36, 0.12, s + 0.36, 0.12, s + 0.18, 0.4, s - 0.18, 0.4])

static func craft(on: CanvasItem, i: int, at: Vector2, r: float, col: Color) -> void:
	match i:
		D.Craft.BLADES: sword(on, at, r, col)
		D.Craft.ARROWS: arrow(on, at, r * 1.15, col, Vector2(0.707, -0.707))
		D.Craft.MAIL:
			shield(on, at, r, col)
			_l(on, at, r, INK, [0.0, -0.7, 0.0, 0.7], 0.12)
			_l(on, at, r, INK, [-0.55, -0.2, 0.55, -0.2], 0.12)

static func order(on: CanvasItem, what: String, at: Vector2, r: float, col: Color) -> void:
	match what:
		"fight":
			sword(on, at, r, col)
			sword(on, at, r, col, -1.0)
		"collect":   # a tree and a stone
			_p(on, at, r, col, [-0.4, -1.0, 0.1, -0.2, -0.12, -0.2, 0.2, 0.4, -1.0, 0.4, -0.68, -0.2, -0.9, -0.2])
			_l(on, at, r, col, [-0.4, 0.3, -0.4, 0.95], 0.24)
			_p(on, at, r, col, [0.1, 0.95, 0.28, 0.5, 0.65, 0.32, 1.0, 0.6, 1.05, 0.95])
		"stop":
			_p(on, at, r, col, [-0.38, -0.85, 0.38, -0.85, 0.85, -0.38, 0.85, 0.38, 0.38, 0.85, -0.38, 0.85, -0.85, 0.38, -0.85, -0.38])
			_l(on, at, r, INK, [-0.42, 0.0, 0.42, 0.0], 0.24)
		"blow":
			_p(on, at, r, col, [-0.14, -0.35, 0.14, -0.35, 0.14, 0.4, 0.0, 0.68, -0.14, 0.4])
			_l(on, at, r, col, [-0.4, -0.42, 0.4, -0.42], 0.17)
			_l(on, at, r, col, [0.0, -0.4, 0.0, -1.0], 0.18)
			for s: float in [-1.0, 1.0]:
				_l(on, at, r, col, [s * 0.38, 0.5, s * 0.85, 0.12], 0.16)
				_l(on, at, r, col, [s * 0.42, 0.85, s * 1.0, 0.75], 0.16)
		"down":
			_p(on, at, r, col, [-0.8, 0.9, -0.8, -0.05, 0.0, -0.85, 0.8, -0.05, 0.8, 0.9])
			_l(on, at, r, INK, [0.12, -0.85, -0.18, -0.25, 0.2, 0.15, -0.12, 0.95], 0.2)

static func skill(on: CanvasItem, type: int, at: Vector2, r: float, col: Color) -> void:
	match type:
		D.Unit.SPEARS:
			for s: float in [-0.62, 0.62]:
				shield(on, at + Vector2(s, -0.1) * r, r * 0.6, col.darkened(0.3))
			shield(on, at + Vector2(0, 0.08) * r, r * 0.86, INK)
			shield(on, at + Vector2(0, 0.08) * r, r * 0.74, col)
		D.Unit.ARCHERS:
			for o: Vector2 in [Vector2(-0.62, -0.2), Vector2(0.05, 0.25), Vector2(0.7, -0.15)]:
				arrow(on, at + o * r, r * 0.7, col, Vector2(-0.24, 0.97))
		D.Unit.RIDERS:
			for x: float in [-0.75, -0.1, 0.55]:
				_l(on, at, r, col, [x - 0.2, -0.7, x + 0.35, 0.0, x - 0.2, 0.7], 0.26)
		D.Unit.AXES:
			FeudHud.icon(on, type, at + Vector2(0.22, 0) * r, r * 0.85, col)
			for y: float in [-0.35, 0.05, 0.45]:
				_l(on, at, r, col, [-1.0, y, -0.5 - y * 0.3, y], 0.13)
		D.Unit.ARMS:
			shield(on, at, r, col)
			_l(on, at, r, INK, [0.0, -0.62, 0.0, 0.12], 0.24)
			on.draw_circle(at + Vector2(0, 0.45) * r, r * 0.14, INK)
		D.Unit.CROSSBOWS:
			_p(on, at, r, col, [-0.58, -0.8, 0.0, -1.0, 0.58, -0.8, 0.58, 0.95, -0.58, 0.95])
			_l(on, at, r, INK, [-0.2, -0.75, -0.2, 0.8], 0.09)
			_l(on, at, r, INK, [0.2, -0.75, 0.2, 0.8], 0.09)
		D.Unit.KNIGHTS:
			FeudHud.icon(on, type, at + Vector2(0.25, 0) * r, r * 0.88, col)
			for y: float in [-0.4, 0.05, 0.5]:
				_l(on, at, r, col, [-1.05, y, -0.6, y], 0.13)
		D.Unit.TREBUCHET:
			_p(on, at, r, col, [0.1, -1.0, 0.18, -0.45, 0.5, -0.6, 0.75, 0.15, 0.5, 0.75, 0.0, 1.0, -0.5, 0.75, -0.72, 0.2, -0.42, -0.3, -0.22, 0.0])
			_p(on, at, r, INK, [0.02, 0.05, 0.3, 0.5, 0.0, 0.82, -0.28, 0.5])
		D.Unit.MONKS:
			on.draw_arc(at, r * 0.9, 0, TAU, 28, col, r * 0.15, true)
			_l(on, at, r, col, [0.0, -0.6, 0.0, 0.6], 0.24)
			_l(on, at, r, col, [-0.4, -0.18, 0.4, -0.18], 0.24)
