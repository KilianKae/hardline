class_name KeepView
extends Node2D
## Draws the courtyard in world units (the scene sets this node's transform:
## turned so the local player's keep sits at the bottom, scaled to fit).
## Reads the round as rows (KeepServer.view_rows: the host's live sim, or a
## client's interpolated snapshots) and owns the particles.

const FLOOR := Color("#121821")
const FLOOR_LINE := Color(1, 1, 1, 0.035)
const WALL := Color("#2b3445")
const WALL_EDGE := Color("#4a566c")
const STONE := Color("#3a4252")
const STONE_EDGE := Color("#596377")
const SPARK := Color("#fff6d8")
const ORB_COLORS := [Color("#3ae0d8"), Color("#5ee06a")]
## Sparks that burn hot (break through a brick), and a breached heart.
const HOT := Color("#ff9a3c")
const BREACH := Color("#ff4a4a")
## Seconds the wards flash when they start to shrink.
const SHRINK_FLASH := 2.5

var keep: Node
## seat rows [off, bricks, flags, ward_mul, aim, catch_cd]
var seats: Array = []
## ball rows [id, pos, vel, held_by, last, wait, pierce]
var balls: Array = []
## [kind, pos, left]
var orb: Array = [-1, Vector2.ZERO, 0.0]
var round_time := 0.0
var _t := 0.0
## Particles: [pos, vel, life, max_life, size, color, drag, kind]
var _parts: Array = []
## Rings: [pos, radius, grow, life, max_life, color, width]
var _rings: Array = []
var _trails := {}
## When each trail point was laid, so a trail is the same length at any fps.
var _trail_t := {}
## Sparks are drawn this much bigger than they collide, so they read on a TV.
const SPARK_DRAW := 1.75
## How far back a spark's trail reaches, in seconds (power shots: longer).
const TRAIL_TIME := 0.26
const TRAIL_POWER := 0.4
## Bricks just broken: [seat, bit, t] (a flash where they stood).
var _flash: Array = []
## Hearts just knocked out: seat -> time.
var _shattered := {}

func _ready() -> void:
	z_index = 0

func _process(delta: float) -> void:
	_t += delta
	for p: Array in _parts:
		p[0] += p[1] * delta
		p[1] *= maxf(0.0, 1.0 - float(p[6]) * delta)
		p[2] -= delta
	_parts = _parts.filter(func(p: Array) -> bool: return float(p[2]) > 0.0)
	for r: Array in _rings:
		r[1] += float(r[2]) * delta
		r[3] -= delta
	_rings = _rings.filter(func(r: Array) -> bool: return float(r[3]) > 0.0)
	_flash = _flash.filter(func(f: Array) -> bool: return _t - float(f[2]) < 0.35)
	# Trails follow live sparks.
	var seen := {}
	for b: Array in balls:
		var id := int(b[0])
		seen[id] = true
		var tr: PackedVector2Array = _trails.get(id, PackedVector2Array())
		var tt: PackedFloat32Array = _trail_t.get(id, PackedFloat32Array())
		if float(b[5]) > 0.0:
			tr.clear()
			tt.clear()
		else:
			tr.append(b[1])
			tt.append(_t)
			var keep := TRAIL_POWER if power_shot(b) else TRAIL_TIME
			while tt.size() > 2 and _t - tt[0] > keep:
				tr.remove_at(0)
				tt.remove_at(0)
		_trails[id] = tr
		_trail_t[id] = tt
	for id: int in _trails.keys():
		if not seen.has(id):
			_trails.erase(id)
			_trail_t.erase(id)
	queue_redraw()

## The seat's keep still stands (from the latest snapshot).
## Keeps playing this round, standing or fallen.
func active_count() -> int:
	var n := 0
	for row: Array in seats:
		if not row.is_empty() and int(row[2]) & KeepServer.S_ACTIVE != 0:
			n += 1
	return n

## Bricks left in this seat's keep.
func bricks_left(seat: int) -> int:
	if seat < 0 or seat >= seats.size() or (seats[seat] as Array).is_empty():
		return 0
	var b := int(seats[seat][1])
	var n := 0
	while b != 0:
		n += b & 1
		b >>= 1
	return n

func alive(seat: int) -> bool:
	return seat < seats.size() and not (seats[seat] as Array).is_empty() and int(seats[seat][2]) & KeepServer.S_ALIVE != 0

## Bricks the spark in this row still breaks through.
static func pierce_of(b: Array) -> int:
	return int(b[6]) if b.size() > 6 else 0

## A released spark still carrying its extra punch (more than every spark
## gets once they burn hot).
func power_shot(b: Array) -> bool:
	return pierce_of(b) > (1 if round_time >= KeepSim.HOT_AT else 0)

## Keepline's own colour (its GAMES hub card), for its menu and title.
static func identity() -> Color:
	return Color(str(Games.by_id("keep").get("color", "#ff5cf0")))

func color_of(seat: int) -> Color:
	return keep.call("seat_color", seat) if keep != null else Player.COLORS[seat]

# --- Effects (called by the scene on events) ---------------------------------------

func burst(pos: Vector2, n: int, speed: float, life: float, size: float, col: Color, drag := 2.0) -> void:
	for i in range(n):
		var v := Vector2.from_angle(randf() * TAU) * speed * randf_range(0.3, 1.0)
		_parts.append([pos, v, life * randf_range(0.6, 1.0), life, size * randf_range(0.6, 1.2), col, drag, 0])

func debris(pos: Vector2, dir: Vector2, n: int, col: Color) -> void:
	for i in range(n):
		var v := dir.rotated(randf_range(-1.1, 1.1)) * randf_range(80.0, 320.0)
		_parts.append([pos, v, randf_range(0.4, 0.8), 0.8, randf_range(4.0, 9.0), col, 3.5, 1])

func ring(pos: Vector2, r: float, grow: float, life: float, col: Color, width := 4.0) -> void:
	_rings.append([pos, r, grow, life, life, col, width])

func brick_broken(seat: int, bit: int) -> void:
	_flash.append([seat, bit, _t])
	var c := KeepSim.brick_center(seat, bit)
	var out := (c - KeepSim.corner(seat)).normalized()
	debris(c, out, 9, color_of(seat).darkened(0.2))
	burst(c, 6, 160.0, 0.35, 3.0, Color(1, 1, 1, 0.8))

func heart_broken(seat: int) -> void:
	_shattered[seat] = _t
	var h := KeepSim.heart_pos(seat)
	var col := color_of(seat)
	burst(h, 46, 520.0, 1.1, 7.0, col.lightened(0.3), 1.6)
	burst(h, 20, 280.0, 0.8, 4.0, Color.WHITE, 2.0)
	ring(h, 20.0, 700.0, 0.6, col, 8.0)
	ring(h, 10.0, 420.0, 0.8, Color(1, 1, 1, 0.8), 4.0)
	for bit in range(KeepSim.brick_count()):
		var c := KeepSim.brick_center(seat, bit)
		debris(c, (c - KeepSim.corner(seat)).normalized(), 2, col.darkened(0.35))

func ward_hit(seat: int, pos: Vector2) -> void:
	var col := color_of(seat)
	burst(pos, 10, 260.0, 0.3, 3.0, col.lightened(0.4), 4.0)
	ring(pos, 6.0, 160.0, 0.22, Color(col, 0.9), 3.0)

func wall_hit(pos: Vector2) -> void:
	burst(pos, 4, 140.0, 0.22, 2.5, Color(1, 1, 1, 0.6), 5.0)

# --- Drawing ----------------------------------------------------------------------------

func _draw() -> void:
	var size := KeepSim.SIZE
	# Outer wall and floor.
	draw_rect(Rect2(-26, -26, size + 52, size + 52), WALL)
	draw_rect(Rect2(-26, -26, size + 52, size + 52), WALL_EDGE, false, 3.0)
	draw_rect(Rect2(0, 0, size, size), FLOOR)
	for i in range(1, 10):
		var x := size * i / 10.0
		draw_line(Vector2(x, 0), Vector2(x, size), FLOOR_LINE, 2.0)
		draw_line(Vector2(0, x), Vector2(size, x), FLOOR_LINE, 2.0)
	draw_rect(Rect2(0, 0, size, size), Color(0, 0, 0, 0.5), false, 4.0)
	_draw_center()
	for i in range(KeepSim.SEATS):
		_draw_keep(i)
	_draw_orb()
	_draw_balls()
	for r: Array in _rings:
		var a := float(r[3]) / float(r[4])
		var c: Color = r[5]
		draw_arc(r[0], r[1], 0.0, TAU, 40, Color(c, c.a * a), float(r[6]) * a + 1.0, true)
	for p: Array in _parts:
		var a := clampf(float(p[2]) / float(p[3]), 0.0, 1.0)
		var c: Color = p[5]
		var sz := float(p[4]) * (0.4 + 0.6 * a)
		if int(p[7]) == 1:
			var v: Vector2 = p[1]
			var ang := v.angle() + float(p[2]) * 9.0
			draw_set_transform(p[0], ang, Vector2.ONE)
			draw_rect(Rect2(-sz * 0.5, -sz * 0.35, sz, sz * 0.7), Color(c, c.a * a))
			draw_set_transform_matrix(Transform2D.IDENTITY)
		else:
			draw_circle(p[0], sz, Color(c, c.a * a))

## The middle: a compass rose cut in the floor, brightening as the round
## speeds up.
func _draw_center() -> void:
	var c := Vector2(KeepSim.SIZE, KeepSim.SIZE) * 0.5
	var heat := clampf(round_time / KeepSim.HOT_AT, 0.0, 1.0)
	var col := Color(1.0, 0.75 + 0.2 * (1.0 - heat), 0.4, 0.06 + 0.1 * heat)
	draw_arc(c, 120.0, 0.0, TAU, 64, col, 3.0, true)
	draw_arc(c, 60.0, 0.0, TAU, 48, col, 2.0, true)
	for k in range(8):
		var a := k * TAU / 8.0 + PI / 8.0
		var len := 150.0 if k % 2 == 0 else 95.0
		draw_line(c + Vector2.from_angle(a) * 30.0, c + Vector2.from_angle(a) * len, col, 2.0)
	# Diagonal paths toward each keep.
	for i in range(KeepSim.SEATS):
		var h := KeepSim.heart_pos(i)
		draw_dashed_line(c, h + (c - h).normalized() * (KeepSim.WARD_R + 30.0), Color(1, 1, 1, 0.025), 10.0, 22.0)

func _row(i: int) -> Array:
	return seats[i] if i < seats.size() else [0.0, 0, 0, 1.0, 0.0, 0.0]

func _draw_keep(i: int) -> void:
	var row := _row(i)
	var flags := int(row[2])
	var active := flags & KeepServer.S_ACTIVE != 0
	var alive := flags & KeepServer.S_ALIVE != 0
	var c := KeepSim.corner(i)
	var base := KeepSim.base_angle(i)
	var col := color_of(i)
	if not active or not alive:
		_draw_sealed(i, active)
		if active and flags & KeepServer.S_GHOST != 0:
			_draw_ghost_ward(i, row, col)
		return
	# A soft glow of the owner's colour in the corner.
	for k in range(5):
		draw_circle(c, KeepSim.WARD_R * (1.0 - k * 0.16), Color(col, 0.025))
	# The track.
	draw_arc(c, KeepSim.WARD_R, base + 0.02, base + PI * 0.5 - 0.02, 48, Color(col, 0.18), 2.0, true)
	for k in range(9):
		var a := base + PI * 0.5 * k / 8.0
		draw_circle(c + Vector2.from_angle(a) * KeepSim.WARD_R, 2.5, Color(col, 0.3))
	# Bricks: carved stone in the owner's colour.
	var bricks := int(row[1])
	for ring_i in range(KeepSim.RINGS.size()):
		for j in range(int(KeepSim.RINGS[ring_i][2])):
			var bit := KeepSim.brick_bit(ring_i, j)
			var sh := KeepSim.brick_shape(i, ring_i, j)
			if bricks & (1 << bit) == 0:
				# A faint outline where it stood.
				_sector_outline(c, sh[0], sh[1], sh[2], sh[3], Color(col, 0.07), 1.5)
				continue
			var shade := 0.42 + 0.12 * ring_i
			var fill := col.darkened(shade)
			_sector(c, sh[0], sh[1], sh[2], sh[3], fill)
			_sector(c, sh[1] - 5.0, sh[1], sh[2], sh[3], col.darkened(shade - 0.25))
			_sector_outline(c, sh[0], sh[1], sh[2], sh[3], col.lightened(0.1), 1.5)
	for f: Array in _flash:
		if int(f[0]) == i:
			var a := 1.0 - (_t - float(f[2])) / 0.35
			var bit := int(f[1])
			var ring_i := 0
			var j := bit
			while ring_i < KeepSim.RINGS.size() - 1 and j >= int(KeepSim.RINGS[ring_i][2]):
				j -= int(KeepSim.RINGS[ring_i][2])
				ring_i += 1
			var sh := KeepSim.brick_shape(i, ring_i, j)
			_sector(c, sh[0], sh[1], sh[2], sh[3], Color(1, 1, 1, 0.7 * a))
	_draw_heart(i, col, KeepSim.breached(bricks, 1 if round_time >= KeepSim.HOT_AT else 0))
	_draw_ward(i, row, col)

## A crystal heart: a slowly turning gem with a pulsing glow; a breached
## one (open to a straight shot) flashes a red warning.
func _draw_heart(i: int, col: Color, breached := false) -> void:
	var h := KeepSim.heart_pos(i)
	var pulse := 0.5 + 0.5 * sin(_t * 3.0 + i)
	if breached:
		var w := 0.5 + 0.5 * sin(_t * 11.0)
		draw_circle(h, KeepSim.HEART_R + 22.0 + w * 6.0, Color(BREACH, 0.12 + 0.1 * w))
		draw_arc(h, KeepSim.HEART_R + 12.0 + w * 4.0, 0.0, TAU, 40, Color(BREACH, 0.55 + 0.4 * w), 3.0, true)
	draw_circle(h, KeepSim.HEART_R + 14.0 + pulse * 4.0, Color(col, 0.10))
	draw_circle(h, KeepSim.HEART_R + 5.0, Color(col, 0.18))
	var pts := PackedVector2Array()
	var spin := _t * 0.6 + i
	for k in range(6):
		pts.append(h + Vector2.from_angle(spin + k * TAU / 6.0) * KeepSim.HEART_R * (1.0 if k % 2 == 0 else 0.78))
	draw_colored_polygon(pts, col.lightened(0.15))
	var inner := PackedVector2Array()
	for k in range(6):
		inner.append(h + Vector2.from_angle(spin + k * TAU / 6.0) * KeepSim.HEART_R * 0.45)
	draw_colored_polygon(inner, col.lightened(0.6))
	pts.append(pts[0])
	draw_polyline(pts, Color.WHITE, 2.0, true)
	draw_circle(h + Vector2(-8, -8).rotated(spin * 0.2), 5.0, Color(1, 1, 1, 0.65))

## A fallen player's ghost ward: see-through, with a pulsing outline. It
## still bounces sparks (it can't catch).
func _draw_ghost_ward(i: int, row: Array, col: Color) -> void:
	var c := KeepSim.corner(i)
	var a := KeepSim.mid_angle(i) + float(row[0])
	var half := KeepSim.WARD_LEN * float(row[3]) * 0.5 / KeepSim.WARD_R
	var r0 := KeepSim.WARD_R - KeepSim.WARD_T * 0.5
	var r1 := KeepSim.WARD_R + KeepSim.WARD_T * 0.5
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	_sector(c, r0 - 6.0, r1 + 6.0, a - half - 0.02, a + half + 0.02, Color(col, 0.1 + 0.08 * pulse))
	_sector(c, r0, r1, a - half, a + half, Color(col.lightened(0.3), 0.38))
	_sector_outline(c, r0, r1, a - half, a + half, Color(col.lightened(0.5), 0.6 + 0.3 * pulse), 2.0)

func _draw_ward(i: int, row: Array, col: Color) -> void:
	var c := KeepSim.corner(i)
	var a := KeepSim.mid_angle(i) + float(row[0])
	var half := KeepSim.WARD_LEN * float(row[3]) * 0.5 / KeepSim.WARD_R
	var flags := int(row[2])
	var holding := flags & KeepServer.S_HOLD != 0
	var cd := float(row[5])
	var r0 := KeepSim.WARD_R - KeepSim.WARD_T * 0.5
	var r1 := KeepSim.WARD_R + KeepSim.WARD_T * 0.5
	# Glow; stronger while the catch is held and ready.
	var glow := 0.16 + (0.22 if holding and cd <= 0.0 else 0.0)
	_sector(c, r0 - 8.0, r1 + 8.0, a - half - 0.03, a + half + 0.03, Color(col, glow))
	_sector(c, r0, r1, a - half, a + half, col)
	_sector(c, r1 - 4.0, r1, a - half, a + half, col.lightened(0.55))
	_sector(c, r0, r0 + 3.0, a - half, a + half, col.darkened(0.4))
	# Catch-ready studs at the ends.
	var ready := cd <= 0.0
	for e: float in [-1.0, 1.0]:
		var p := c + Vector2.from_angle(a + e * (half - 0.025)) * KeepSim.WARD_R
		draw_circle(p, 4.5, Color.WHITE if ready else Color(1, 1, 1, 0.25))
	if flags & KeepServer.S_WIDE != 0:
		_sector_outline(c, r0 - 5.0, r1 + 5.0, a - half - 0.02, a + half + 0.02, Color(ORB_COLORS[0], 0.5 + 0.4 * sin(_t * 10.0)), 2.0)
	if round_time >= KeepSim.SHRINK_AT:
		# Shrinking wards: a faint ghost of the full ward shows how much is
		# gone, and the ward itself flashes as the shrink starts.
		var full := KeepSim.WARD_LEN * 0.5 / KeepSim.WARD_R
		if full > half + 0.01:
			_sector_outline(c, r0, r1, a - full, a + full, Color(col.lightened(0.2), 0.5), 2.0)
		var since := round_time - KeepSim.SHRINK_AT
		if since < SHRINK_FLASH:
			var pulse := 0.5 + 0.5 * cos(since * TAU * 2.0)
			_sector_outline(c, r0 - 4.0, r1 + 4.0, a - half - 0.02, a + half + 0.02, Color(1, 1, 1, 0.85 * pulse * (1.0 - since / SHRINK_FLASH)), 3.0)

## A fallen (or empty) keep: a grey stone arc across the corner.
func _draw_sealed(i: int, was_active: bool) -> void:
	var c := KeepSim.corner(i)
	var base := KeepSim.base_angle(i)
	var r0 := KeepSim.WARD_R - KeepSim.WARD_T * 0.5
	var r1 := KeepSim.WARD_R + KeepSim.WARD_T * 0.5
	_sector(c, 0.0, r0, base, base + PI * 0.5, Color(0, 0, 0, 0.35))
	_sector(c, r0, r1, base, base + PI * 0.5, STONE)
	_sector_outline(c, r0, r1, base, base + PI * 0.5, STONE_EDGE, 2.0)
	for k in range(1, 8):
		var a := base + PI * 0.5 * k / 8.0
		draw_line(c + Vector2.from_angle(a) * r0, c + Vector2.from_angle(a) * r1, STONE_EDGE, 1.5)
	if was_active:
		# The cracked heart, dim.
		var h := KeepSim.heart_pos(i)
		var col := color_of(i).darkened(0.6)
		var since := _t - float(_shattered.get(i, -10.0))
		var pts := PackedVector2Array()
		for k in range(6):
			pts.append(h + Vector2.from_angle(k * TAU / 6.0 + 0.3) * KeepSim.HEART_R * (0.7 if k % 2 == 0 else 0.5))
		draw_colored_polygon(pts, Color(col, 0.8))
		draw_line(h + Vector2(-18, -10), h + Vector2(14, 12), Color(0, 0, 0, 0.6), 3.0)
		if since < 0.5:
			draw_circle(h, KeepSim.HEART_R * (1.0 + since * 3.0), Color(1, 1, 1, 0.5 * (1.0 - since / 0.5)))

func _draw_orb() -> void:
	var kind := int(orb[0])
	if kind < 0:
		return
	var p: Vector2 = orb[1]
	var left := float(orb[2])
	if left < 3.0 and fmod(_t, 0.3) < 0.12:
		return
	var col: Color = ORB_COLORS[kind % ORB_COLORS.size()]
	var r := KeepSim.ORB_R
	draw_circle(p, r + 10.0 + 3.0 * sin(_t * 5.0), Color(col, 0.12))
	draw_circle(p, r, Color(col.darkened(0.6), 0.9))
	draw_arc(p, r, _t * 2.0, _t * 2.0 + TAU * 0.75, 32, col, 3.0, true)
	draw_arc(p, r - 6.0, -_t * 3.0, -_t * 3.0 + TAU * 0.5, 24, Color(col, 0.6), 2.0, true)
	var up := -get_global_transform().y.normalized()  # keep the icon upright on screen
	var side := Vector2(-up.y, up.x)
	if kind == KeepSim.Power.WIDE:
		# A double-headed arrow.
		draw_line(p - side * 12.0, p + side * 12.0, Color.WHITE, 3.0)
		for e: float in [-1.0, 1.0]:
			var tip := p + side * 13.0 * e
			draw_line(tip, tip - side * 6.0 * e + up * 6.0, Color.WHITE, 3.0)
			draw_line(tip, tip - side * 6.0 * e - up * 6.0, Color.WHITE, 3.0)
	else:
		# A brick with a plus.
		draw_line(p - side * 10.0, p + side * 10.0, Color.WHITE, 4.0)
		draw_line(p - up * 10.0, p + up * 10.0, Color.WHITE, 4.0)

func _draw_balls() -> void:
	for b: Array in balls:
		var p: Vector2 = b[1]
		var wait := float(b[5])
		var last := int(b[4])
		var col := color_of(last) if last >= 0 else SPARK
		if wait > 0.0:
			# Gathering in the middle before launch.
			var k := clampf(1.0 - wait / KeepSim.SPAWN_DELAY, 0.0, 1.0)
			draw_arc(p, 40.0 * (1.0 - k) + KeepSim.BALL_R, 0.0, TAU, 32, Color(SPARK, 0.5 * k + 0.2), 3.0, true)
			if fmod(_t, 0.24) < 0.14:
				draw_circle(p, KeepSim.BALL_R * k, Color(SPARK, 0.8))
			continue
		var pierce := pierce_of(b)
		var power := power_shot(b)
		var tr: PackedVector2Array = _trails.get(int(b[0]), PackedVector2Array())
		var R := KeepSim.BALL_R * SPARK_DRAW
		# A thick comet tail in the colour of whoever sent it, with a white
		# core, tapering to nothing.
		var tw := R * (2.2 if power else 1.8)
		var tc := col.lerp(HOT, 0.5) if pierce > 0 and not power else col
		for k in range(tr.size() - 1):
			var f := float(k + 1) / tr.size()
			draw_line(tr[k], tr[k + 1], Color(tc, 0.7 * f), tw * f, true)
		for k in range(tr.size() - 1):
			var f := float(k + 1) / tr.size()
			draw_line(tr[k], tr[k + 1], Color(1, 1, 1, 0.55 * f * f), tw * 0.35 * f, true)
		if pierce > 0:
			# Burning: a flickering flame halo.
			var fl := 0.5 + 0.5 * sin(_t * 31.0 + float(b[0]) * 1.7)
			draw_circle(p, R * (2.3 + 0.4 * fl), Color(HOT, 0.2 + 0.12 * fl))
		draw_circle(p, R * 2.1, Color(col, 0.22))
		draw_circle(p, R * 1.35, Color(col, 0.75))
		# A dark rim so a spark stands out against a ward of its own colour.
		draw_circle(p, R * 1.0 + 2.0, Color(0, 0, 0, 0.55))
		draw_circle(p, R * (1.1 if power else 1.0), SPARK if pierce == 0 else Color("#fff0c8"))
		draw_circle(p, R * 0.5, Color.WHITE)
		if power:
			draw_arc(p, R * 1.75, _t * 14.0, _t * 14.0 + TAU * 0.7, 18, Color(col.lightened(0.5), 0.95), 3.0, true)
		var held := int(b[3])
		if held >= 0 and held < seats.size():
			# The aim of a held spark.
			var row := _row(held)
			var radial := (p - KeepSim.corner(held)).normalized()
			var dir := radial.rotated(float(row[4]))
			var hc := color_of(held)
			for k in range(7):
				var q := p + dir * (26.0 + k * 26.0)
				draw_circle(q, 4.5 - k * 0.45, Color(hc.lightened(0.4), 0.9 - k * 0.11))
			draw_arc(p, KeepSim.BALL_R + 6.0 + 2.0 * sin(_t * 20.0), 0.0, TAU, 20, Color(hc, 0.9), 2.0, true)

# --- Shapes -------------------------------------------------------------------------------

func _sector(c: Vector2, r0: float, r1: float, a0: float, a1: float, col: Color) -> void:
	var n := maxi(3, ceili((a1 - a0) * r1 / 14.0))
	var pts := PackedVector2Array()
	for k in range(n + 1):
		pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(k) / n)) * r1)
	if r0 <= 0.5:
		pts.append(c)
	else:
		for k in range(n, -1, -1):
			pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(k) / n)) * r0)
	draw_colored_polygon(pts, col)

func _sector_outline(c: Vector2, r0: float, r1: float, a0: float, a1: float, col: Color, w: float) -> void:
	var n := maxi(3, ceili((a1 - a0) * r1 / 14.0))
	var pts := PackedVector2Array()
	for k in range(n + 1):
		pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(k) / n)) * r1)
	for k in range(n, -1, -1):
		pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(k) / n)) * r0)
	pts.append(pts[0])
	draw_polyline(pts, col, w, true)
