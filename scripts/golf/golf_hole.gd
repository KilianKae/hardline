class_name GolfHole
extends RefCounted
## One Puttline hole built from its data (GolfCourses): the green (a union
## of shapes, railed all round), solid blocks, rails, posts and bumpers as
## capsules in a grid, zones (sand, water, slopes), the moving pieces
## (pinwheels, tide gates), tunnels, loops, kickers, the tee and the cup.
##
## Shapes in the data: a Rect2, a polygon (3+ Vector2), or a circle
## [centre: Vector2, radius: float].

const CELL := 48.0
## Interior rails and posts: capsule radius.
const RAIL_R := 5.0
const TEE_GAP := 27.0

class Spinner:
	var c := Vector2.ZERO
	var arms := 4
	var length := 70.0
	var speed := 1.0
	var phase := 0.0
	var hub_r := 13.0
	var arm_r := 6.0
	func angle(t: float, k: int) -> float:
		return phase + speed * t + k * TAU / arms

class Mover:
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var amp := Vector2.ZERO
	var speed := 1.0
	var phase := 0.0
	var radius := 8.0
	func offset(t: float) -> Vector2:
		return amp * sin(speed * t + phase)
	func velocity(t: float) -> Vector2:
		return amp * speed * cos(speed * t + phase)

class Tunnel:
	var points := PackedVector2Array()
	var cum := PackedFloat32Array()
	var length := 0.0
	func setup(pts: Array) -> void:
		points = PackedVector2Array(pts)
		cum = PackedFloat32Array([0.0])
		for i in range(1, points.size()):
			cum.append(cum[i - 1] + points[i].distance_to(points[i - 1]))
		length = cum[cum.size() - 1]
	func mouth(end: int) -> Vector2:
		return points[0] if end == 0 else points[points.size() - 1]
	## Direction into the tunnel at this end.
	func into(end: int) -> Vector2:
		if end == 0:
			return (points[1] - points[0]).normalized()
		return (points[points.size() - 2] - points[points.size() - 1]).normalized()
	func at(s: float) -> Vector2:
		s = clampf(s, 0.0, length)
		for i in range(1, points.size()):
			if s <= cum[i]:
				var seg := cum[i] - cum[i - 1]
				return points[i - 1].lerp(points[i], (s - cum[i - 1]) / seg if seg > 0.0 else 0.0)
		return points[points.size() - 1]

class Loop:
	var at := Vector2.ZERO
	var dir := Vector2.RIGHT
	var radius := 60.0
	var shift := Vector2(0, 30)
	func side() -> Vector2:
		return Vector2(-dir.y, dir.x)
	func g() -> float:
		return GolfPhysics.LOOP_V * GolfPhysics.LOOP_V / (5.0 * radius)
	## Ground point under the ball at loop angle `a` (0 at the entry, TAU out).
	func ground(a: float) -> Vector2:
		return at + dir * (radius * sin(a)) + shift * clampf(a / TAU, 0.0, 1.0)
	func height(a: float) -> float:
		return radius * (1.0 - cos(a))

var id := ""
var name := ""
var blurb := ""
var par := 3
var limit := 6
var time_limit := 60.0
var green: Array[PackedVector2Array] = []
var blocks: Array[PackedVector2Array] = []
var walls: Array = []  # polylines (PackedVector2Array), rail radius
var posts: Array = []  # [centre, radius]
var bumpers: Array = []  # [centre, radius]
var sand: Array[PackedVector2Array] = []
var water: Array[PackedVector2Array] = []
## [polygon, accel: Vector2]
var slopes: Array = []
var spinners: Array[Spinner] = []
var movers: Array[Mover] = []
var tunnels: Array[Tunnel] = []
var loops: Array[Loop] = []
## [a, b, launch dir]
var jumps: Array = []
var cup := Vector2.ZERO
var tee := Vector2.ZERO
var tee_dir := Vector2.RIGHT
var bounds := Rect2()
## Static capsules (green edges, block edges, rails, posts, bumpers).
var seg_a := PackedVector2Array()
var seg_b := PackedVector2Array()
var seg_r := PackedFloat32Array()
var seg_bump := PackedByteArray()
var grid := {}
var _sand_box: Array[Rect2] = []
var _water_box: Array[Rect2] = []
var _slope_box: Array[Rect2] = []
var _green_box: Array[Rect2] = []
var _block_box: Array[Rect2] = []

static func build(hole_id: String, d: Dictionary) -> GolfHole:
	var h := GolfHole.new()
	h.id = hole_id
	h.name = str(d.get("name", hole_id))
	h.blurb = str(d.get("blurb", ""))
	h.par = int(d.get("par", 3))
	h.limit = int(d.get("limit", h.par + 3))
	h.time_limit = float(d.get("time", 60.0))
	h.green = _union(d.get("green", []))
	for s: Variant in d.get("blocks", []):
		h.blocks.append(shape(s))
	for w: Variant in d.get("walls", []):
		h.walls.append(PackedVector2Array(w))
	h.posts = d.get("posts", []).duplicate(true)
	h.bumpers = d.get("bumpers", []).duplicate(true)
	for s: Variant in d.get("sand", []):
		h.sand.append(shape(s))
	for s: Variant in d.get("water", []):
		h.water.append(shape(s))
	for s: Array in d.get("slopes", []):
		h.slopes.append([shape(s[0]), s[1] as Vector2])
	for s: Array in d.get("spinners", []):
		var sp := Spinner.new()
		sp.c = s[0]
		sp.arms = int(s[1])
		sp.length = float(s[2])
		sp.speed = float(s[3])
		sp.phase = float(s[4]) if s.size() > 4 else 0.0
		h.spinners.append(sp)
	for s: Array in d.get("movers", []):
		var mv := Mover.new()
		mv.a = s[0]
		mv.b = s[1]
		mv.amp = s[2]
		mv.speed = float(s[3])
		mv.phase = float(s[4]) if s.size() > 4 else 0.0
		h.movers.append(mv)
	for s: Array in d.get("tunnels", []):
		var tn := Tunnel.new()
		tn.setup(s)
		h.tunnels.append(tn)
	for s: Array in d.get("loops", []):
		var lp := Loop.new()
		lp.at = s[0]
		lp.dir = (s[1] as Vector2).normalized()
		lp.radius = float(s[2])
		lp.shift = s[3]
		h.loops.append(lp)
	for s: Array in d.get("jumps", []):
		h.jumps.append([s[0] as Vector2, s[1] as Vector2, (s[2] as Vector2).normalized()])
	h.cup = d.get("cup", Vector2.ZERO)
	var tee: Array = d.get("tee", [Vector2.ZERO, Vector2.RIGHT])
	h.tee = tee[0]
	h.tee_dir = (tee[1] as Vector2).normalized()
	h._finish()
	return h

## A data shape as a polygon.
static func shape(s: Variant) -> PackedVector2Array:
	if s is Rect2:
		var r: Rect2 = s
		return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var a: Array = s
	if a.size() == 2 and (a[1] is float or a[1] is int):
		var c: Vector2 = a[0]
		var rad := float(a[1])
		var pts := PackedVector2Array()
		var n := clampi(int(rad / 4.0), 12, 40)
		for i in range(n):
			pts.append(c + Vector2.from_angle(TAU * i / n) * rad)
		return pts
	return PackedVector2Array(a)

static func _union(shapes: Array) -> Array[PackedVector2Array]:
	var acc: Array[PackedVector2Array] = []
	for s: Variant in shapes:
		var merged := shape(s)
		var keep: Array[PackedVector2Array] = []
		for q: PackedVector2Array in acc:
			var r := Geometry2D.merge_polygons(merged, q)
			var outer: Array = r.filter(func(p: PackedVector2Array) -> bool: return not Geometry2D.is_polygon_clockwise(p))
			if outer.size() == 1:
				merged = outer[0]
			else:
				keep.append(q)
		keep.append(merged)
		acc = keep
	return acc

func _finish() -> void:
	for g: PackedVector2Array in green:
		_add_loop_edges(g, 0.0)
		_green_box.append(_box(g))
	for bl: PackedVector2Array in blocks:
		_add_loop_edges(bl, 0.0)
		_block_box.append(_box(bl))
	for w: PackedVector2Array in walls:
		for i in range(w.size() - 1):
			_add_seg(w[i], w[i + 1], RAIL_R, false)
	for p: Array in posts:
		_add_seg(p[0], p[0], float(p[1]), false)
	for p: Array in bumpers:
		_add_seg(p[0], p[0], float(p[1]), true)
	for s: PackedVector2Array in sand:
		_sand_box.append(_box(s))
	for s: PackedVector2Array in water:
		_water_box.append(_box(s))
	for s: Array in slopes:
		_slope_box.append(_box(s[0]))
	bounds = _green_box[0] if not _green_box.is_empty() else Rect2()
	for r: Rect2 in _green_box:
		bounds = bounds.merge(r)
	_build_grid()

func _add_loop_edges(poly: PackedVector2Array, r: float) -> void:
	for i in range(poly.size()):
		_add_seg(poly[i], poly[(i + 1) % poly.size()], r, false)

func _add_seg(a: Vector2, b: Vector2, r: float, bump: bool) -> void:
	seg_a.append(a)
	seg_b.append(b)
	seg_r.append(r)
	seg_bump.append(1 if bump else 0)

static func _box(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r

func _build_grid() -> void:
	grid.clear()
	var pad := GolfPhysics.R + 2.0
	for i in range(seg_a.size()):
		var lo := Vector2(minf(seg_a[i].x, seg_b[i].x), minf(seg_a[i].y, seg_b[i].y)) - Vector2.ONE * (seg_r[i] + pad)
		var hi := Vector2(maxf(seg_a[i].x, seg_b[i].x), maxf(seg_a[i].y, seg_b[i].y)) + Vector2.ONE * (seg_r[i] + pad)
		for cx in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
			for cy in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
				# Only cells the capsule really comes near.
				var cc := Vector2((cx + 0.5) * CELL, (cy + 0.5) * CELL)
				var q := GolfPhysics._closest(seg_a[i], seg_b[i], cc)
				if q.distance_to(cc) > CELL * 0.7072 + seg_r[i] + pad:
					continue
				var key := _key(cx, cy)
				var arr: PackedInt32Array = grid.get(key, PackedInt32Array())
				arr.append(i)
				grid[key] = arr

static func _key(cx: int, cy: int) -> int:
	return (cx + 512) * 4096 + (cy + 512)

func cell_of(p: Vector2) -> int:
	return _key(floori(p.x / CELL), floori(p.y / CELL))

# --- Queries -------------------------------------------------------------------

static func _in(p: Vector2, polys: Array[PackedVector2Array], boxes: Array[Rect2]) -> bool:
	for i in range(polys.size()):
		if boxes[i].has_point(p) and Geometry2D.is_point_in_polygon(p, polys[i]):
			return true
	return false

func in_sand(p: Vector2) -> bool:
	return _in(p, sand, _sand_box)

func in_water(p: Vector2) -> bool:
	return _in(p, water, _water_box)

func in_block(p: Vector2) -> bool:
	return _in(p, blocks, _block_box)

func on_green(p: Vector2) -> bool:
	return _in(p, green, _green_box) and not in_block(p)

func slope_at(p: Vector2) -> Vector2:
	var a := Vector2.ZERO
	for i in range(slopes.size()):
		if _slope_box[i].has_point(p) and Geometry2D.is_point_in_polygon(p, slopes[i][0]):
			a += slopes[i][1] as Vector2
	return a

## Tee spot for start slot `i` (0-7): two rows of four across the tee line.
func tee_slot(i: int) -> Vector2:
	var side := Vector2(-tee_dir.y, tee_dir.x)
	var col := i % 4
	var row := i / 4
	return tee + side * ((col - 1.5) * TEE_GAP) - tee_dir * (row * TEE_GAP)

## Free of every static capsule and on the green.
func clear_at(p: Vector2, margin := 0.5) -> bool:
	if not on_green(p) or in_water(p):
		return false
	var near: PackedInt32Array = grid.get(cell_of(p), PackedInt32Array())
	for i in near:
		if GolfPhysics._closest(seg_a[i], seg_b[i], p).distance_to(p) < GolfPhysics.R + seg_r[i] + margin:
			return false
	return true

## First static hit along a ray: [point, normal] or [] (the aim guide).
func raycast(from: Vector2, dir: Vector2, max_len: float) -> Array:
	var best := max_len
	var nrm := Vector2.ZERO
	var r := GolfPhysics.R
	for i in range(seg_a.size()):
		var a := seg_a[i]
		var b := seg_b[i]
		var rad := seg_r[i] + r
		var hit := _ray_capsule(from, dir, a, b, rad)
		if hit.size() > 0 and float(hit[0]) < best:
			best = float(hit[0])
			nrm = hit[1]
	if nrm == Vector2.ZERO:
		return []
	return [from + dir * best, nrm, best]

## Ray against a capsule (swept disc against a segment): [t, normal] or [].
static func _ray_capsule(o: Vector2, d: Vector2, a: Vector2, b: Vector2, rad: float) -> Array:
	var best := INF
	var nrm := Vector2.ZERO
	var ab := b - a
	var l := ab.length()
	if l > 0.001:
		var u := ab / l
		var n := Vector2(-u.y, u.x)
		for s in [1.0, -1.0]:
			var nn: Vector2 = n * s
			var off := a + nn * rad
			var denom := d.dot(nn)
			if denom >= -0.0001:
				continue
			var t := (off - o).dot(nn) / denom
			if t < 0.0 or t >= best:
				continue
			var p := o + d * t
			var along := (p - off).dot(u)
			if along >= 0.0 and along <= l:
				best = t
				nrm = nn
	for c: Vector2 in [a, b]:
		var m := o - c
		var bq := m.dot(d)
		var cq := m.dot(m) - rad * rad
		if cq > 0.0 and bq > 0.0:
			continue
		var disc := bq * bq - cq
		if disc < 0.0:
			continue
		var t := -bq - sqrt(disc)
		if t >= 0.0 and t < best:
			best = t
			nrm = ((o + d * t) - c).normalized()
	if nrm == Vector2.ZERO:
		return []
	return [best, nrm]
