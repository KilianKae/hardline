class_name SwerveView
extends Node2D
## Draws a Swerveline round from a SwerveSim mirror, in arena units: the
## floor (the theme's colour, a faint grid, a glowing wall and obstacles),
## the trails (a soft additive glow under a bright core with round ends),
## the heads, the orbs (a green ring helps whoever takes it, a red ring hurts
## everyone else, white wipes the floor; each with an icon and a label on a
## plate), sparks and shock rings. The scene sets `cutoff` during the
## replay: only what was laid by then is drawn, and heads come from `ghosts`.

const SELF_COL := Color("#5ef08a")
const RIVAL_COL := Color("#ff4d5e")
const ALL_COL := Color("#f4f6ff")
## The players' colours: Player.COLORS, but the pink (too near the red at a
## glance on a thin trail) is a chartreuse here.
const PALETTE := [Color("#ff5a4a"), Color("#4aa8ff"), Color("#5ee06a"), Color("#ffc93a"),
	Color("#c46bff"), Color("#3ae0d8"), Color("#c8f03a"), Color("#f2f2f2")]
const GRID := 40.0

var sim: SwerveSim
## slot -> Color, slot -> name, slots played at this machine.
var colors := {}
var names := {}
var locals: Array = []
## Draw heads at these positions instead (slot -> [pos, ang, alive]).
var heads_override := {}
## Replay: only trail laid up to this tick (-1: all).
var cutoff := -1
## Countdown: show the start markers (0..1 strength).
var markers := 0.0
## Slot -> where it crashed this round (its cross stays there).
var crash_at := {}
## Cut-offs being shown: [cutter slot, to (crash), colour, born]. The beam's
## near end rides the cutter's head (live, or as the replay has it).
var cut_links: Array = []
var you_label := true
## Couch: slot -> the keys or pad that steer it (under its countdown plate).
var hints := {}
var t := 0.0
var _floor: Floor
var _glow: Glow
var _trails: Trails
var _top: Top
var _sparks: Array = []   # [pos, vel, life, max, color, width]
var _rings: Array = []    # [pos, r0, r1, life, max, color, width]
var _font: Font
var _bold: Font
## Live tips: slot -> PackedVector2Array from the last trail point to the head.
var tips := {}

func _ready() -> void:
	_font = UiTheme.display_font()
	_bold = UiTheme.bold_font()
	_floor = Floor.new()
	_floor.view = self
	add_child(_floor)
	_glow = Glow.new()
	_glow.view = self
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = mat
	add_child(_glow)
	_trails = Trails.new()
	_trails.view = self
	add_child(_trails)
	_top = Top.new()
	_top.view = self
	add_child(_top)

func set_sim(s: SwerveSim) -> void:
	sim = s
	_sparks.clear()
	_rings.clear()
	tips.clear()
	crash_at.clear()
	cut_links.clear()
	_floor.rebuild()
	trails_changed()

func trails_changed() -> void:
	if _trails != null:
		_trails.queue_redraw()
		_glow.queue_redraw()

func color_of(slot: int) -> Color:
	return colors.get(slot, Color("#c9d2e0"))

func theme() -> Array:
	return SwerveArena.THEMES[sim.arena.theme if sim != null and sim.arena != null else 0]

func _process(delta: float) -> void:
	t += delta
	for s: Array in _sparks:
		s[0] = (s[0] as Vector2) + (s[1] as Vector2) * delta
		s[1] = (s[1] as Vector2) * pow(0.06, delta)
		s[2] = float(s[2]) - delta
	_sparks = _sparks.filter(func(s: Array) -> bool: return float(s[2]) > 0.0)
	for r: Array in _rings:
		r[3] = float(r[3]) - delta
	_rings = _rings.filter(func(r: Array) -> bool: return float(r[3]) > 0.0)
	cut_links = cut_links.filter(func(l: Array) -> bool: return t - float(l[3]) < CUT_SHOW)
	_glow.queue_redraw()
	_top.queue_redraw()
	if cutoff >= 0 or not tips.is_empty():
		_trails.queue_redraw()

# --- Effects ---------------------------------------------------------------------------------

func crash_fx(pos: Vector2, col: Color, big := 1.0) -> void:
	for i in range(int(46 * big)):
		var dir := Vector2.from_angle(randf() * TAU)
		var sp := randf_range(60.0, 420.0) * big
		var c := col.lerp(Color.WHITE, randf() * 0.6)
		_sparks.append([pos, dir * sp, randf_range(0.3, 0.9), 0.9, c, randf_range(1.2, 3.0)])
	_rings.append([pos, 6.0, 90.0 * big, 0.55, 0.55, col, 5.0])
	_rings.append([pos, 2.0, 40.0 * big, 0.3, 0.3, Color.WHITE, 3.0])

const CUT_SHOW := 2.2

## A cut-off: a beam of marching chevrons from the cutter's head to where the
## rival died, so the whole table sees who did it. It follows the cutter.
func cut_fx(cutter: int, from: Vector2, to: Vector2, col: Color) -> void:
	cut_links.append([cutter, to, col, t])
	_rings.append([to, 8.0, 120.0, 0.7, 0.7, col, 7.0])
	_rings.append([from, 6.0, 60.0, 0.5, 0.5, Color.WHITE, 4.0])
	for i in range(30):
		var dir := Vector2.from_angle(randf() * TAU)
		_sparks.append([to, dir * randf_range(80.0, 360.0), randf_range(0.4, 0.9), 0.9, col.lerp(Color.WHITE, 0.4), 2.4])

func pickup_fx(pos: Vector2, col: Color) -> void:
	_rings.append([pos, 10.0, 70.0, 0.45, 0.45, col, 4.0])
	for i in range(18):
		var dir := Vector2.from_angle(i * TAU / 18.0)
		_sparks.append([pos, dir * 160.0, 0.4, 0.4, col, 2.0])

func wipe_fx() -> void:
	if sim == null:
		return
	var c := sim.arena.size * 0.5
	_rings.append([c, 10.0, sim.arena.size.length() * 0.6, 0.8, 0.8, ALL_COL, 10.0])

func spark_line(pos: Vector2, col: Color) -> void:
	for i in range(8):
		var dir := Vector2.from_angle(randf() * TAU)
		_sparks.append([pos, dir * randf_range(40.0, 140.0), 0.35, 0.35, col, 1.5])

static func orb_color(kind: int) -> Color:
	match int(SwerveSim.ORB_FOR[kind]):
		0: return SELF_COL
		1: return RIVAL_COL
	return ALL_COL

# --- Layers ----------------------------------------------------------------------------------

## The floor: rebuilt once per arena.
class Floor extends Node2D:
	var view: SwerveView
	var _outline := PackedVector2Array()
	var _lines: Array = []

	func rebuild() -> void:
		var a := view.sim.arena
		_outline = a.outline(120)
		_lines.clear()
		var x := SwerveView.GRID
		while x < a.size.x:
			var span := _span(a, Vector2(x, 0), Vector2(0, 1), a.size.y)
			if not span.is_empty():
				_lines.append(span)
			x += SwerveView.GRID
		var y := SwerveView.GRID
		while y < a.size.y:
			var span := _span(a, Vector2(0, y), Vector2(1, 0), a.size.x)
			if not span.is_empty():
				_lines.append(span)
			y += SwerveView.GRID
		queue_redraw()

	## The inside part of a line (shapes are convex: one piece).
	static func _span(a: SwerveArena, from: Vector2, dir: Vector2, length: float) -> Array:
		var first := -1.0
		var last := -1.0
		var s := 0.0
		while s <= length:
			if a.inside(from + dir * s):
				if first < 0.0:
					first = s
				last = s
			s += 4.0
		if first < 0.0:
			return []
		return [from + dir * first, from + dir * last]

	func _draw() -> void:
		if view.sim == null:
			return
		var a := view.sim.arena
		var th := view.theme()
		var floor_col: Color = th[1]
		var grid_col: Color = th[2]
		var wall: Color = th[3]
		draw_rect(Rect2(Vector2(-2000, -2000), a.size + Vector2(4000, 4000)), floor_col.darkened(0.55))
		# Subtle shape-conforming radial arena vignette (darker edges, slightly lifted center).
		var ctr := a.center()
		draw_colored_polygon(_outline, floor_col.darkened(0.22))
		var rings := [[0.94, floor_col.darkened(0.13)], [0.85, floor_col.darkened(0.05)], [0.73, floor_col], [0.54, floor_col.lightened(0.05)]]
		for rg: Array in rings:
			draw_colored_polygon(_scaled_outline(ctr, float(rg[0])), rg[1])
		for l: Array in _lines:
			draw_line(l[0], l[1], Color(grid_col, 0.55), 1.0)
		# Faint geometric center emblem matching the arena's shape.
		_center_emblem(a, wall, grid_col)
		var closed := _outline.duplicate()
		closed.append(_outline[0])
		draw_polyline(closed, Color(wall, 0.14), 10.0, true)
		draw_polyline(closed, Color(wall, 0.36), 4.8, true)
		# A crisp bright core right on the collision boundary, with tick marks
		# outside the wall so nothing intrudes into the playable floor.
		draw_polyline(closed, wall.lightened(0.75), 2.4, true)
		_ticks(closed, wall)
		for o: Array in a.obstacles:
			_obstacle(o, wall.lightened(0.45), floor_col)

	## Short ticks along the inside of the wall, every 22 units.
	func _scaled_outline(ctr: Vector2, scale_f: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		out.resize(_outline.size())
		for i in range(_outline.size()):
			out[i] = ctr + (_outline[i] - ctr) * scale_f
		return out

	func _center_emblem(a: SwerveArena, wall: Color, grid_col: Color) -> void:
		var ctr := a.center()
		var r := minf(a.size.x, a.size.y) * 0.16
		var col_outer := Color(wall, 0.11)
		var col_inner := Color(grid_col.lightened(0.35), 0.16)
		match a.shape:
			SwerveArena.Shape.HEX:
				for k in range(2):
					var rr := r * (1.0 if k == 0 else 0.62)
					var pts := PackedVector2Array()
					for i in range(7):
						pts.append(ctr + Vector2.from_angle(i * TAU / 6.0) * rr)
					draw_polyline(pts, col_outer if k == 0 else col_inner, 1.8 if k == 0 else 1.2, true)
				for i in range(6):
					var d := Vector2.from_angle(i * TAU / 6.0)
					draw_line(ctr + d * (r * 0.62), ctr + d * r, col_inner, 1.1, true)
			SwerveArena.Shape.OCTA:
				for k in range(2):
					var rr := r * (1.0 if k == 0 else 0.64)
					var pts := PackedVector2Array()
					for i in range(9):
						pts.append(ctr + Vector2.from_angle(PI / 8.0 + i * TAU / 8.0) * rr)
					draw_polyline(pts, col_outer if k == 0 else col_inner, 1.8 if k == 0 else 1.2, true)
				for i in range(4):
					var d := Vector2.from_angle(PI * 0.25 + i * PI * 0.5)
					draw_line(ctr + d * (r * 0.35), ctr + d * (r * 0.92), col_inner, 1.1, true)
			SwerveArena.Shape.ELLIPSE:
				var rx := r * 1.25
				var ry := r * 0.85
				for k in range(2):
					var f := 1.0 if k == 0 else 0.62
					var pts := PackedVector2Array()
					for i in range(49):
						var ang := i * TAU / 48.0
						pts.append(ctr + Vector2(cos(ang) * rx * f, sin(ang) * ry * f))
					draw_polyline(pts, col_outer if k == 0 else col_inner, 1.8 if k == 0 else 1.2, true)
				draw_line(ctr + Vector2(-rx * 0.4, 0), ctr + Vector2(rx * 0.4, 0), col_inner, 1.1, true)
				draw_line(ctr + Vector2(0, -ry * 0.4), ctr + Vector2(0, ry * 0.4), col_inner, 1.1, true)
			SwerveArena.Shape.STADIUM:
				var half := r * 0.6
				var rad := r * 0.65
				for k in range(2):
					var f := 1.0 if k == 0 else 0.64
					var h := half * f
					var rr := rad * f
					var pts := PackedVector2Array()
					for i in range(17):
						var ang := -PI * 0.5 + i * PI / 16.0
						pts.append(ctr + Vector2(h + cos(ang) * rr, sin(ang) * rr))
					for i in range(17):
						var ang := PI * 0.5 + i * PI / 16.0
						pts.append(ctr + Vector2(-h + cos(ang) * rr, sin(ang) * rr))
					pts.append(pts[0])
					draw_polyline(pts, col_outer if k == 0 else col_inner, 1.8 if k == 0 else 1.2, true)
				draw_arc(ctr, rad * 0.35, 0.0, TAU, 24, col_inner, 1.2, true)
			_:
				var rx := r * 1.15
				var ry := r * 0.82
				draw_rect(Rect2(ctr - Vector2(rx, ry), Vector2(rx * 2.0, ry * 2.0)), col_outer, false, 1.8)
				draw_rect(Rect2(ctr - Vector2(rx * 0.65, ry * 0.65), Vector2(rx * 1.3, ry * 1.3)), col_inner, false, 1.2)
				var dm := r * 0.42
				draw_polyline(PackedVector2Array([ctr + Vector2(0, -dm), ctr + Vector2(dm, 0), ctr + Vector2(0, dm), ctr + Vector2(-dm, 0), ctr + Vector2(0, -dm)]), col_inner, 1.2, true)

	func _ticks(closed: PackedVector2Array, wall: Color) -> void:
		var inside := view.sim.arena.size * 0.5
		var carry := 0.0
		for i in range(closed.size() - 1):
			var p0 := closed[i]
			var p1 := closed[i + 1]
			var seg := p1 - p0
			var l := seg.length()
			if l < 0.01:
				continue
			var d := seg / l
			var n := d.orthogonal()
			if n.dot(inside - p0) < 0.0:
				n = -n
			var at := carry
			while at < l:
				var q := p0 + d * at
				# Ticks point outward from the wall so the inner collision edge stays clean.
				draw_line(q - n * 3.0, q - n * 8.5, Color(wall.lightened(0.5), 0.55), 1.6)
				at += 22.0
			carry = at - l

	func _obstacle(o: Array, wall: Color, floor_col: Color) -> void:
		var c: Vector2 = o[1]
		if int(o[0]) == SwerveArena.Ob.DISC:
			var r := float(o[2])
			draw_circle(c, r + 6.0, Color(wall, 0.15))
			draw_circle(c, r, floor_col.darkened(0.6))
			draw_arc(c, r, 0.0, TAU, 48, wall.lightened(0.3), 2.5, true)
			# Hatched solid, so a post never reads as an empty orb ring.
			var k := -r + 6.0
			while k < r:
				var half := sqrt(maxf(0.0, r * r - k * k)) - 2.0
				if half > 2.0:
					var d := Vector2(1, -1).normalized()
					var nrm := Vector2(1, 1).normalized()
					draw_line(c + nrm * k - d * half, c + nrm * k + d * half, Color(wall, 0.4), 1.4)
				k += 7.0
		else:
			var dir := Vector2.from_angle(float(o[4])) * float(o[2])
			var w := float(o[3])
			draw_line(c - dir, c + dir, Color(wall, 0.15), w * 2.0 + 12.0)
			for e: Vector2 in [c - dir, c + dir]:
				draw_circle(e, w + 6.0, Color(wall, 0.15))
			draw_line(c - dir, c + dir, floor_col.darkened(0.6), w * 2.0)
			for e: Vector2 in [c - dir, c + dir]:
				draw_circle(e, w, floor_col.darkened(0.6))
			var n := dir.normalized().orthogonal() * w
			# Hatched like the posts.
			var steps := int(dir.length() * 2.0 / 7.0)
			for i in range(steps + 1):
				var q := c - dir + dir * (2.0 * i / maxf(1.0, steps))
				draw_line(q - n * 0.7 - dir.normalized() * w * 0.5, q + n * 0.7 + dir.normalized() * w * 0.5, Color(wall, 0.4), 1.4)
			draw_line(c - dir + n, c + dir + n, wall.lightened(0.3), 2.2, true)
			draw_line(c - dir - n, c + dir - n, wall.lightened(0.3), 2.2, true)
			draw_arc(c + dir, w, dir.angle() - PI * 0.5, dir.angle() + PI * 0.5, 12, wall.lightened(0.3), 2.2, true)
			draw_arc(c - dir, w, dir.angle() + PI * 0.5, dir.angle() + PI * 1.5, 12, wall.lightened(0.3), 2.2, true)

## Additive: trail glow, head and orb halos, sparks and rings.
class Glow extends Node2D:
	var view: SwerveView

	func _draw() -> void:
		var sim := view.sim
		if sim == null:
			return
		for s in sim.strokes:
			var pts := view.visible_points(s)
			if pts.size() < 2:
				continue
			var c := view.color_of(s.slot)
			if s.spirit:
				# A spirit's wall: a faint haze, no glow of a live trail.
				draw_polyline(pts, Color(c.lightened(0.5), 0.06), s.width + 6.0, true)
				continue
			draw_polyline(pts, Color(c, 0.07), s.width + 9.0, true)
			draw_polyline(pts, Color(c, 0.14), s.width + 3.5, true)
		for slot: int in view.tips:
			var tp: PackedVector2Array = view.tips[slot]
			if tp.size() >= 2:
				var c := view.color_of(slot)
				var w := view.tip_width(slot)
				draw_polyline(tp, Color(c, 0.07), w + 9.0, true)
				draw_polyline(tp, Color(c, 0.14), w + 3.5, true)
		for hp: Array in view.head_list():
			if not bool(hp[3]):
				continue
			var c := view.color_of(int(hp[0]))
			var r := SwerveSim.hit_radius(float(hp[4]))
			var pulse := 0.85 + 0.15 * sin(view.t * 9.0 + int(hp[0]))
			# Soft feathered bloom only — no hard-edged outer disc that reads as a hitbox.
			draw_circle(hp[1], r + 8.0, Color(c, 0.045 * pulse))
			draw_circle(hp[1], r + 5.0, Color(c, 0.07 * pulse))
			draw_circle(hp[1], r + 2.5, Color(c, 0.11 * pulse))
		for o in sim.orbs:
			var c := SwerveView.orb_color(o.kind)
			var pulse := 0.75 + 0.25 * sin(view.t * 5.0 + o.id)
			draw_circle(o.pos, SwerveSim.ORB_R * 1.8, Color(c, 0.055 * pulse))
			draw_circle(o.pos, SwerveSim.ORB_R * 1.35, Color(c, 0.11 * pulse))
		for s: Array in view._sparks:
			var k := float(s[2]) / float(s[3])
			var p: Vector2 = s[0]
			var v: Vector2 = s[1]
			draw_line(p, p - v * 0.04, Color(s[4] as Color, k), float(s[5]))
		for l: Array in view.cut_links:
			_beam(l)
		for r: Array in view._rings:
			var k := 1.0 - float(r[3]) / float(r[4])
			var rad := lerpf(float(r[1]), float(r[2]), 1.0 - pow(1.0 - k, 2.0))
			draw_arc(r[0], rad, 0.0, TAU, 64, Color(r[5] as Color, (1.0 - k) * 0.9), float(r[6]) * (1.0 - k * 0.5), true)

	## A cut-off beam: chevrons marching from the cutter's head (wherever it
	## is now) to the crash, nothing like a trail's solid line.
	func _beam(l: Array) -> void:
		var age := view.t - float(l[3])
		var fade := 1.0 - clampf((age - 1.4) / (CUT_SHOW - 1.4), 0.0, 1.0)
		var a: Vector2 = view.head_pos(int(l[0]))
		var b: Vector2 = l[1]
		var c: Color = l[2]
		var hot := c.lerp(Color.WHITE, 0.55)
		var span := a.distance_to(b)
		if span < 4.0:
			return
		var d := (b - a) / span
		var n := d.orthogonal()
		var reach := span * clampf(age / 0.25, 0.0, 1.0)
		var gap := 22.0
		var off := fmod(age * 140.0, gap)
		var x := off
		while x < reach - 6.0:
			var p := a + d * x
			var w := 7.0
			draw_polyline(PackedVector2Array([p - d * 6.0 + n * w, p, p - d * 6.0 - n * w]), Color(hot, 0.95 * fade), 3.0, true)
			x += gap
		# A ring on the cutter and a burning cross where the rival died.
		var pulse := 0.5 + 0.5 * sin(view.t * 10.0)
		draw_arc(a, 16.0 + pulse * 4.0, 0.0, TAU, 28, Color(hot, 0.85 * fade), 2.5, true)
		if reach >= span - 6.0:
			var r := 12.0
			draw_arc(b, r + 4.0, 0.0, TAU, 28, Color(c, 0.9 * fade), 3.0, true)
			draw_line(b + Vector2(-r, -r) * 0.6, b + Vector2(r, r) * 0.6, Color(hot, fade), 3.0, true)
			draw_line(b + Vector2(-r, r) * 0.6, b + Vector2(r, -r) * 0.6, Color(hot, fade), 3.0, true)

## The trails' bright cores (normal blend, round ends like the collision shape).
class Trails extends Node2D:
	var view: SwerveView

	func _draw() -> void:
		var sim := view.sim
		if sim == null:
			return
		for s in sim.strokes:
			var pts := view.visible_points(s)
			if pts.is_empty():
				continue
			if s.spirit:
				_spirit_wall(pts, view.color_of(s.slot), s.width)
				continue
			_core(pts, view.color_of(s.slot), s.width, true, s.closed or view.cutoff >= 0)
		for slot: int in view.tips:
			var tp: PackedVector2Array = view.tips[slot]
			if tp.size() >= 2:
				_core(tp, view.color_of(slot), view.tip_width(slot), false, false)

	## A spirit's wall: pale dashes over a faint line, drawn at its true
	## collision width so its solid boundary is never understated.
	func _spirit_wall(pts: PackedVector2Array, c: Color, w: float) -> void:
		var pale := c.lerp(Color.WHITE, 0.45)
		if pts.size() >= 2:
			draw_polyline(pts, Color(0.02, 0.03, 0.06, 0.55), w + 1.2, true)
			draw_polyline(pts, Color(pale, 0.28), w, true)
		for dash: PackedVector2Array in SwerveView.dashes(pts, 9.0, 6.0):
			draw_polyline(dash, Color(pale, 0.92), w, true)
		if not pts.is_empty():
			draw_circle(pts[0], w * 0.5, Color(pale, 0.55))
			draw_circle(pts[pts.size() - 1], w * 0.5, Color(pale, 0.55))

	func _core(pts: PackedVector2Array, c: Color, w: float, cap_start: bool, cap_end: bool) -> void:
		var core := c.lightened(0.12)
		var edge := Color(0.02, 0.03, 0.06, 0.65)
		# Crisp dark edge separates the exact collision core from the additive glow.
		if pts.size() >= 2:
			draw_polyline(pts, edge, w + 1.4, true)
		if cap_start:
			draw_circle(pts[0], w * 0.5 + 0.7, edge)
		if cap_end:
			draw_circle(pts[pts.size() - 1], w * 0.5 + 0.7, edge)
		if pts.size() >= 2:
			draw_polyline(pts, core, w, true)
			draw_polyline(pts, Color(1, 1, 1, 0.45), maxf(0.8, w * 0.3), true)
		if cap_start:
			draw_circle(pts[0], w * 0.5, core)
		if cap_end:
			draw_circle(pts[pts.size() - 1], w * 0.5, core)

## Heads, orbs, start markers.
class Top extends Node2D:
	var view: SwerveView

	func _draw() -> void:
		var sim := view.sim
		if sim == null:
			return
		for o in sim.orbs:
			_orb(o)
		for hp: Array in view.head_list():
			_head(hp)
		if view.markers > 0.01:
			for hp: Array in view.head_list():
				_marker(hp)

	func _orb(o: SwerveSim.OrbRec) -> void:
		var c := SwerveView.orb_color(o.kind)
		var age := (view.sim.tick - o.born) * SwerveSim.DT
		var grow := clampf(age * 4.0, 0.0, 1.0) if age >= 0.0 else 1.0
		var fade := clampf((SwerveSim.ORB_LIFE - age) / 2.0, 0.25, 1.0)
		if SwerveSim.ORB_LIFE - age < 2.0 and int(view.t * 8.0) % 2 == 0:
			fade *= 0.5
		var r := SwerveSim.ORB_R * grow
		# The shape says who it's for, whatever the players' colours: a round
		# orb helps you, a spiked diamond hits everyone else, a hexagon wipes.
		var forwho := int(SwerveSim.ORB_FOR[o.kind])
		if forwho == 0:
			draw_circle(o.pos, r, Color(0.02, 0.03, 0.06, 0.92 * fade))
			draw_arc(o.pos, r, 0.0, TAU, 40, Color(c, fade), 2.6, true)
			draw_arc(o.pos, r + 3.5, view.t * 2.0, view.t * 2.0 + PI * 1.2, 24, Color(c, 0.6 * fade), 1.4, true)
			draw_arc(o.pos, r + 1.6, 0.0, TAU, 40, Color(1, 1, 1, 0.85 * fade), 1.5, true)
		else:
			var sides := 4 if forwho == 1 else 6
			var spin := view.t * 0.8
			var poly := PackedVector2Array()
			for k in range(sides):
				poly.append(o.pos + Vector2.from_angle(spin + k * TAU / sides) * r * (1.25 if forwho == 1 else 1.1))
			draw_colored_polygon(poly, Color(0.02, 0.03, 0.06, 0.92 * fade))
			var ring := poly.duplicate()
			ring.append(poly[0])
			draw_polyline(ring, Color(1, 1, 1, 0.85 * fade), 4.6, true)
			draw_polyline(ring, Color(c, fade), 2.6, true)
			if forwho == 1:
				for k in range(sides):
					var d := Vector2.from_angle(spin + k * TAU / sides)
					draw_line(o.pos + d * r * 1.25, o.pos + d * (r * 1.25 + 5.0), Color(c, fade), 2.0, true)
		SwerveView.icon(self, o.kind, o.pos, r * 0.62, Color(c.lightened(0.3), fade))
		# Its label on a plate under it.
		var label: String = SwerveSim.ORB_SHORT[o.kind]
		var fs := 9
		var w := view._bold.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var plate := Rect2(o.pos + Vector2(-w * 0.5 - 3.0, r + 3.0), Vector2(w + 6.0, fs + 4.0))
		draw_rect(plate, Color(0.02, 0.03, 0.06, 0.85 * fade))
		draw_string(view._bold, plate.position + Vector2(3.0, fs + 0.5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(c, fade))

	func _head(hp: Array) -> void:
		var slot := int(hp[0])
		var p: Vector2 = hp[1]
		var ang := float(hp[2])
		var alive := bool(hp[3])
		var w := float(hp[4])
		var flags := int(hp[5])
		var c := view.color_of(slot)
		if not alive:
			# Where it crashed: a burnt cross (it stays there; a spirit moves on).
			var cp: Vector2 = view.crash_at.get(slot, p)
			var k := w * 1.3
			draw_line(cp + Vector2(-k, -k), cp + Vector2(k, k), Color(c.darkened(0.2), 0.9), 2.0)
			draw_line(cp + Vector2(-k, k), cp + Vector2(k, -k), Color(c.darkened(0.2), 0.9), 2.0)
			if flags & SwerveServer.F_SPIRIT != 0:
				_spirit(slot, p, ang, c)
			return
		var ghost := flags & SwerveServer.F_GHOST != 0
		var in_gap := flags & SwerveServer.F_GAP != 0
		var mine := view.locals.has(slot)
		# Your own head never fades: a ghost of yours flickers between bright and white.
		var a := (0.45 + 0.25 * sin(view.t * 20.0) if not mine else 1.0) if ghost else 1.0
		# Exact collision radius from SwerveSim.hit_radius(w) so the visible head IS the hitbox.
		var r := SwerveSim.hit_radius(w)
		var dir := Vector2.from_angle(ang)
		var side_v := dir.orthogonal()
		if mine and view.you_label and view.markers < 0.01:
			var label: String = str(view.names.get(slot, "YOU"))
			var fs := 11
			var lw := view._font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			# Beside the head, on its upper side: off the floor ahead and off
			# your own trail behind, with a small pointer aimed at the head.
			var side := side_v
			if side.y > 0.0:
				side = -side
			var half_p := Vector2(lw * 0.5 + 4.0, (fs + 5.0) * 0.5)
			var ex := (half_p.x / absf(side.x)) if absf(side.x) > 0.001 else 1e9
			var ey := (half_p.y / absf(side.y)) if absf(side.y) > 0.001 else 1e9
			var edge_d := minf(ex, ey)
			var center_at := p + side * (r + 10.5 + edge_d)
			var at := center_at - half_p
			var plate := Rect2(at, half_p * 2.0)
			draw_rect(plate, Color(0.02, 0.03, 0.06, 0.85))
			draw_rect(plate, Color(c, 0.9), false, 1.2)
			draw_string(view._font, at + Vector2(4.0, fs + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c.lightened(0.5))
			var base_p := center_at - side * (edge_d + 0.5)
			var tip_p := p + side * (r + 4.5)
			var perp := side.orthogonal() * 3.2
			draw_colored_polygon(PackedVector2Array([tip_p, base_p + perp, base_p - perp]), Color(c.lightened(0.4), 0.92))
		var rim_w := 1.3 if mine else 1.05
		var rim_r := maxf(0.8, r - rim_w * 0.5)
		var rim_col := Color(1, 1, 1, (0.96 if not (mine and ghost) else (0.65 + 0.35 * sin(view.t * 20.0))) * a) if mine else Color(c.lightened(0.75), 0.92 * a)
		if in_gap or ghost:
			# Hollow interior signals no trail is laid, while keeping the exact hitbox rim sharp.
			draw_arc(p, r + 0.55, 0.0, TAU, 28, Color(0.02, 0.03, 0.06, 0.85 * a), 1.6, true)
			draw_circle(p, maxf(0.6, r - rim_w), Color(0.02, 0.03, 0.06, 0.55 * a))
			draw_arc(p, rim_r, 0.0, TAU, 28, rim_col, rim_w, true)
		else:
			# Dark contrast halo right outside `r` makes the exact hitbox edge unmistakable.
			draw_circle(p, r + 0.9, Color(0.02, 0.03, 0.06, 0.88 * a))
			draw_circle(p, r, Color(c.darkened(0.1), a))
			draw_arc(p, rim_r, 0.0, TAU, 28, rim_col, rim_w, true)
		# Heading dart sits strictly inside the hitbox (tip flush with `r`, never protruding).
		var tip := p + dir * maxf(0.8, r - 0.35)
		var tail := p - dir * (r * 0.38)
		var wing := side_v * (r * 0.44)
		var dart_col := Color(1, 1, 1, (0.95 if not (in_gap or ghost) else 0.82) * a)
		draw_colored_polygon(PackedVector2Array([tip, tail + wing, p - dir * (r * 0.12), tail - wing]), dart_col)
		var hd := view.sim.head(slot)
		# Trailing speed-line streaks / chevron pulses under active orb buffs (speed / thin / reverse).
		if hd != null:
			var is_fast := hd.fx.has(SwerveSim.Orb.BOOST) or hd.fx.has(SwerveSim.Orb.RIVAL_FAST)
			if is_fast:
				var scol := SwerveView.SELF_COL if hd.fx.has(SwerveSim.Orb.BOOST) else SwerveView.RIVAL_COL
				for k2 in range(2):
					var sgn := -1.0 if k2 == 0 else 1.0
					var phase := fmod(view.t * 9.0 + k2 * 0.5, 1.0)
					var back := r + 3.0 + phase * 10.0
					var lat := side_v * sgn * (r + 3.5)
					var p0 := p - dir * back + lat
					var p1 := p - dir * (back + 11.0) + lat
					draw_line(p0, p1, Color(scol.lightened(0.35), (1.0 - phase) * 0.85 * a), 1.7, true)
				var cphase := fmod(view.t * 6.0, 1.0)
				var cp2 := p - dir * (r + 5.0 + cphase * 9.0)
				draw_polyline(PackedVector2Array([cp2 - dir * 4.5 + side_v * 5.0, cp2, cp2 - dir * 4.5 - side_v * 5.0]),
					Color(scol.lightened(0.4), (1.0 - cphase) * 0.8 * a), 1.8, true)
			if hd.fx.has(SwerveSim.Orb.THIN):
				var tphase := fmod(view.t * 5.0, 1.0)
				var tp2 := p - dir * (r + 4.0 + tphase * 8.0)
				draw_polyline(PackedVector2Array([tp2 - dir * 4.0 + side_v * 3.5, tp2, tp2 - dir * 4.0 - side_v * 3.5]),
					Color(SwerveView.SELF_COL.lightened(0.45), (1.0 - tphase) * 0.75 * a), 1.4, true)
		if flags & SwerveServer.F_WRAP != 0:
			draw_arc(p, r + 4.5, view.t * 4.0, view.t * 4.0 + PI * 0.75, 16, Color(SwerveView.SELF_COL, 0.8), 1.3, true)
			draw_arc(p, r + 4.5, view.t * 4.0 + PI, view.t * 4.0 + PI * 1.75, 16, Color(SwerveView.SELF_COL, 0.8), 1.3, true)
		if flags & SwerveServer.F_REVERSE != 0:
			if hd != null and SwerveSim.reverse_telegraphing(hd):
				# Brief 0.4s telegraph warning before controls invert: flashing ring + flip icon.
				var flash := 0.5 + 0.5 * sin(view.t * 38.0)
				var wcol := Color("#ffd24a").lerp(SwerveView.RIVAL_COL, flash)
				draw_arc(p, r + 8.0 + flash * 4.0, 0.0, TAU, 24, Color(wcol, 0.95), 2.4, true)
				var ic := p + Vector2(0.0, -(r + 15.0))
				draw_circle(ic, 8.0, Color(0.02, 0.03, 0.06, 0.88))
				draw_arc(ic, 8.0, 0.0, TAU, 20, wcol, 1.6, true)
				SwerveView.icon(self, SwerveSim.Orb.RIVAL_REVERSE, ic, 5.5, wcol)
			else:
				var sw := view.t * -6.0
				for k2 in range(3):
					var q := p + Vector2.from_angle(sw + k2 * TAU / 3.0) * (r + 6.0)
					draw_circle(q, 1.6, SwerveView.RIVAL_COL)
				var rphase := fmod(view.t * 6.5, 1.0)
				var rp2 := p - dir * (r + 5.0 + rphase * 9.0)
				draw_polyline(PackedVector2Array([rp2 + dir * 4.0 + side_v * 4.8, rp2, rp2 + dir * 4.0 - side_v * 4.8]),
					Color(SwerveView.RIVAL_COL.lightened(0.2), (1.0 - rphase) * 0.85 * a), 1.8, true)

	## A spirit: a pale flickering ring with a charge arc that fills towards
	## its next wall (and pulses hot in the last BURST_WARN s), so the heads
	## still going can see a wall coming.
	func _spirit(slot: int, p: Vector2, ang: float, c: Color) -> void:
		var hd := view.sim.head(slot)
		var st := view.sim.burst_state(hd) if hd != null else 0.0
		var mine := view.locals.has(slot)
		var flick := 0.55 + 0.2 * sin(view.t * 9.0 + slot)
		var r := 9.0
		draw_circle(p, r, Color(c.lightened(0.6), 0.16))
		draw_arc(p, r, 0.0, TAU, 24, Color(c.lightened(0.5), flick), 1.6, true)
		var dir := Vector2.from_angle(ang)
		draw_line(p + dir * r, p + dir * (r + 6.0), Color(1, 1, 1, flick), 1.6)
		if SwerveSim.spirit_idle(st):
			# Nobody steering it: no charge, no wall. Dim, dotted ring.
			for i in range(8):
				var a0 := view.t * 1.5 + i * TAU / 8.0
				draw_arc(p, r + 5.0, a0, a0 + 0.25, 4, Color(c.lightened(0.4), 0.45), 1.4, true)
		elif st > 1.0:
			# Laying its wall now.
			draw_arc(p, r + 6.0, 0.0, TAU, 28, Color(c.lightened(0.3), 0.95), 3.0, true)
		elif st > 0.0:
			var warn := st > 1.0 - SwerveSim.BURST_WARN / SwerveSim.BURST_EVERY
			var col := Color(1, 0.35, 0.3, 0.6 + 0.4 * sin(view.t * 24.0)) if warn else Color(c.lightened(0.4), 0.7)
			draw_arc(p, r + 5.0, -PI * 0.5, -PI * 0.5 + TAU * st, 28, col, 2.4 if warn else 1.6, true)
		if mine and view.you_label:
			var label := "SPIRIT"
			var fs := 11
			var lw := view._font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var side := dir.orthogonal()
			if side.y > 0.0:
				side = -side
			var at := p + side * (r + 18.0) + Vector2(-lw * 0.5 - 4.0, -(fs + 5.0) * 0.5)
			draw_rect(Rect2(at, Vector2(lw + 8.0, fs + 5.0)), Color(0.02, 0.03, 0.06, 0.85))
			draw_rect(Rect2(at, Vector2(lw + 8.0, fs + 5.0)), Color(c, 0.9), false, 1.2)
			draw_string(view._font, at + Vector2(4.0, fs + 1.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c.lightened(0.5))

	## Countdown: where each head starts and which way it goes; yours says YOU.
	func _marker(hp: Array) -> void:
		var slot := int(hp[0])
		var p: Vector2 = hp[1]
		var dir := Vector2.from_angle(float(hp[2]))
		var c := view.color_of(slot)
		var k := view.markers
		var mine := view.locals.has(slot)
		var length := (70.0 if mine else 38.0) * k
		var pulse := 0.5 + 0.5 * sin(view.t * 8.0)
		var tip := p + dir * (16.0 + length)
		var width := 4.0 if mine else 2.4
		draw_line(p + dir * 10.0, tip, Color(c, 0.85 * k), width, true)
		var side := dir.orthogonal() * (9.0 if mine else 6.0)
		draw_colored_polygon(PackedVector2Array([tip + dir * (12.0 if mine else 8.0), tip + side, tip - side]), Color(c, k))
		if mine:
			draw_arc(p, 16.0 + pulse * 6.0, 0.0, TAU, 32, Color(c.lightened(0.4), 0.9 * k), 2.5, true)
			if view.you_label:
				var label: String = str(view.names.get(slot, "YOU"))
				var fs := 22
				var w := view._font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				# Above the head, or below when the arrow points up.
				var up := Vector2(0, -44.0) if dir.y > -0.5 else Vector2(0, 40.0)
				var at := p + up
				var plate := Rect2(at - Vector2(w * 0.5 + 10.0, fs * 0.5 + 6.0), Vector2(w + 20.0, fs + 12.0))
				draw_rect(plate, Color(0.02, 0.03, 0.06, 0.92 * k))
				draw_rect(plate, Color(c, k), false, 2.5)
				draw_string_outline(view._font, plate.position + Vector2(10.0, fs + 2.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, k))
				draw_string(view._font, plate.position + Vector2(10.0, fs + 2.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(c.lightened(0.5), k))
				var hint := str(view.hints.get(slot, ""))
				if hint != "":
					var hs := 16
					var hw := view._font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs).x
					# On the far side of the label from the head.
					var hp_at := plate.position + Vector2(plate.size.x * 0.5 - hw * 0.5 - 8.0, -hs - 14.0) if up.y < 0.0 \
						else plate.position + Vector2(plate.size.x * 0.5 - hw * 0.5 - 8.0, plate.size.y + 4.0)
					var hr := Rect2(hp_at, Vector2(hw + 16.0, hs + 10.0))
					draw_rect(hr, Color(0.02, 0.03, 0.06, 0.92 * k))
					draw_string(view._font, hr.position + Vector2(8.0, hs + 1.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs, Color(1, 1, 1, 0.9 * k))

## Heads to draw: [slot, pos, ang, alive, width, flags].
func head_list() -> Array:
	var out: Array = []
	if sim == null:
		return out
	for h in sim.heads:
		var flags := 0
		if h.in_gap():
			flags |= SwerveServer.F_GAP
		if h.fx.has(SwerveSim.Orb.GHOST):
			flags |= SwerveServer.F_GHOST
		if h.fx.has(SwerveSim.Orb.WRAP):
			flags |= SwerveServer.F_WRAP
		if h.fx.has(SwerveSim.Orb.RIVAL_REVERSE):
			flags |= SwerveServer.F_REVERSE
		if h.spirit:
			flags |= SwerveServer.F_SPIRIT
		if heads_override.has(h.slot):
			var o: Array = heads_override[h.slot]
			out.append([h.slot, o[0], o[1], o[2], SwerveSim.width_of(h), int(o[3]) if o.size() > 3 else flags])
		else:
			out.append([h.slot, h.pos, h.ang, h.alive, SwerveSim.width_of(h), flags])
	return out

## Where a head is drawn now (the replay's spot during the replay).
func head_pos(slot: int) -> Vector2:
	if heads_override.has(slot):
		return (heads_override[slot] as Array)[0]
	var h := sim.head(slot) if sim != null else null
	return h.pos if h != null else Vector2.ZERO

## A polyline cut into dashes (spirit walls).
static func dashes(pts: PackedVector2Array, on: float, off: float) -> Array:
	var out: Array = []
	var cur := PackedVector2Array()
	var pos := 0.0
	var period := on + off
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg <= 0.0001:
			continue
		var done := 0.0
		while done < seg:
			var phase := fmod(pos, period)
			var drawing := phase < on
			var left := (on - phase) if drawing else (period - phase)
			var step := minf(left, seg - done)
			var p0 := a.lerp(b, done / seg)
			var p1 := a.lerp(b, (done + step) / seg)
			if drawing:
				if cur.is_empty():
					cur.append(p0)
				cur.append(p1)
			elif cur.size() >= 2:
				out.append(cur)
				cur = PackedVector2Array()
			else:
				cur = PackedVector2Array()
			done += step
			pos += step
	if cur.size() >= 2:
		out.append(cur)
	return out

func tip_width(slot: int) -> float:
	var h := sim.head(slot) if sim != null else null
	return SwerveSim.width_of(h) if h != null else SwerveSim.WIDTH

## A stroke's points up to `cutoff` (all of them outside the replay).
func visible_points(s: SwerveSim.Stroke) -> PackedVector2Array:
	if cutoff < 0 or s.ticks.is_empty() or s.ticks[s.ticks.size() - 1] <= cutoff:
		return s.pts
	if s.ticks[0] > cutoff:
		return PackedVector2Array()
	var lo := 0
	var hi := s.ticks.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if s.ticks[mid] <= cutoff:
			lo = mid
		else:
			hi = mid - 1
	return s.pts.slice(0, lo + 1)

## An orb's icon, drawn with lines (also the HUD's effect chips).
static func icon(ci: CanvasItem, kind: int, c: Vector2, r: float, col: Color) -> void:
	var lw := maxf(1.4, r * 0.2)
	match kind:
		SwerveSim.Orb.BOOST, SwerveSim.Orb.RIVAL_FAST:
			for k: float in [-0.45, 0.25]:
				var x := c.x + k * r
				ci.draw_polyline(PackedVector2Array([Vector2(x, c.y - r * 0.6), Vector2(x + r * 0.5, c.y), Vector2(x, c.y + r * 0.6)]), col, lw, true)
		SwerveSim.Orb.SLOW:
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.6, -r * 0.7), c + Vector2(r * 0.6, -r * 0.7), c + Vector2(-r * 0.6, r * 0.7), c + Vector2(r * 0.6, r * 0.7), c + Vector2(-r * 0.6, -r * 0.7)]), col, lw, true)
		SwerveSim.Orb.THIN:
			ci.draw_line(c + Vector2(-r * 0.8, r * 0.5), c + Vector2(r * 0.8, -r * 0.5), col, maxf(1.0, lw * 0.5), true)
		SwerveSim.Orb.RIVAL_FAT:
			ci.draw_line(c + Vector2(-r * 0.6, r * 0.35), c + Vector2(r * 0.6, -r * 0.35), col, r * 0.75, true)
		SwerveSim.Orb.GHOST:
			var pts := PackedVector2Array()
			for i in range(13):
				pts.append(c + Vector2.from_angle(PI + i * PI / 12.0) * r * 0.62 + Vector2(0, -r * 0.1))
			pts.append(c + Vector2(r * 0.62, r * 0.6))
			pts.append(c + Vector2(r * 0.2, r * 0.35))
			pts.append(c + Vector2(-r * 0.2, r * 0.6))
			pts.append(c + Vector2(-r * 0.62, r * 0.35))
			pts.append(pts[0])
			ci.draw_polyline(pts, col, lw * 0.8, true)
			ci.draw_circle(c + Vector2(-r * 0.22, -r * 0.15), r * 0.1, col)
			ci.draw_circle(c + Vector2(r * 0.22, -r * 0.15), r * 0.1, col)
		SwerveSim.Orb.WRAP:
			ci.draw_rect(Rect2(c - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), col, false, lw * 0.7)
			ci.draw_line(c + Vector2(-r * 1.0, 0), c + Vector2(r * 1.0, 0), col, lw * 0.7)
			ci.draw_polyline(PackedVector2Array([c + Vector2(r * 0.65, -r * 0.3), c + Vector2(r, 0), c + Vector2(r * 0.65, r * 0.3)]), col, lw * 0.7)
		SwerveSim.Orb.RIVAL_REVERSE:
			ci.draw_line(c + Vector2(-r * 0.7, -r * 0.3), c + Vector2(r * 0.7, -r * 0.3), col, lw * 0.8)
			ci.draw_polyline(PackedVector2Array([c + Vector2(r * 0.35, -r * 0.65), c + Vector2(r * 0.7, -r * 0.3), c + Vector2(r * 0.35, r * 0.05)]), col, lw * 0.8)
			ci.draw_line(c + Vector2(-r * 0.7, r * 0.35), c + Vector2(r * 0.7, r * 0.35), col, lw * 0.8)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.35, 0.0), c + Vector2(-r * 0.7, r * 0.35), c + Vector2(-r * 0.35, r * 0.7)]), col, lw * 0.8)
		SwerveSim.Orb.WIPE:
			for i in range(4):
				var d := Vector2.from_angle(i * PI * 0.25 * 2.0 + PI * 0.25)
				ci.draw_line(c - d * r * 0.75, c + d * r * 0.75, col, lw * 0.8)
			ci.draw_circle(c, r * 0.22, col)
