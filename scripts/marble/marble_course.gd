class_name MarbleCourse
extends RefCounted
## One Dropline course: solid pieces (oriented boxes the marbles roll on and
## bounce off), the centre line (progress, bots, respawns), checkpoint gates,
## the finish and the hazards (sweeper arms, slick ice). Built by
## CourseDefs with the cursor methods below: each piece starts where the
## last one ended, so a course reads like a list of track pieces.
##
## Units are metres, +Y up. Everything here is plain data and maths (no
## nodes), the same on every peer, so MarblePhysics can step against it
## headless and the host and the clients agree.

const SOLID := 0
const SLICK := 1
const BOOST := 2
## Floor slab thickness under every walkable piece.
const THICK := 0.8
## Path samples about this far apart.
const STEP := 1.0
## Broadphase cell (xz).
const CELL := 8.0

## Tints the view paints pieces with (theme palette index).
const T_FLOOR := 0
const T_ALT := 1
const T_BRIDGE := 2
const T_ICE := 3
const T_POST := 4
const T_START := 5
const T_FINISH := 6
const T_BANK := 7
const T_BOOST := 8

## Path sample marks.
const M_GAP := 1
const M_ICE := 2
const M_SWEEP := 4
const M_NARROW := 8

class Box:
	var center := Vector3.ZERO
	var basis := Basis.IDENTITY
	var half := Vector3.ONE
	var surface := 0
	var tint := 0
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO

	func _init(c: Vector3, b: Basis, h: Vector3, s := 0, t := 0) -> void:
		center = c
		basis = b
		half = h
		surface = s
		tint = t
		update_bounds()

	func update_bounds() -> void:
		var ext := Vector3(
			absf(basis.x.x) * half.x + absf(basis.y.x) * half.y + absf(basis.z.x) * half.z,
			absf(basis.x.y) * half.x + absf(basis.y.y) * half.y + absf(basis.z.y) * half.z,
			absf(basis.x.z) * half.x + absf(basis.y.z) * half.y + absf(basis.z.z) * half.z)
		lo = center - ext
		hi = center + ext

	## The point of the box nearest to `p` (p itself when inside).
	func closest(p: Vector3) -> Vector3:
		var d := p - center
		var l := Vector3(d.dot(basis.x), d.dot(basis.y), d.dot(basis.z))
		l = l.clamp(-half, half)
		return center + basis.x * l.x + basis.y * l.y + basis.z * l.z

	## For a point inside: the face normal of least penetration and its depth.
	func push_out(p: Vector3) -> Array:
		var d := p - center
		var l := Vector3(d.dot(basis.x), d.dot(basis.y), d.dot(basis.z))
		var best := INF
		var n := Vector3.UP
		for a in range(3):
			var depth := half[a] - absf(l[a])
			if depth < best:
				best = depth
				var axis: Vector3 = basis[a]
				n = axis * (1.0 if l[a] >= 0.0 else -1.0)
		return [n, best]

## A spinning bar over a platform: the bar's box at time t, and the
## velocity of its surface at a point (it shoves marbles along).
class Sweeper:
	var pivot := Vector3.ZERO
	var half := Vector3.ONE
	var omega := 1.0
	var phase := 0.0
	var box: Box

	func _init(p: Vector3, h: Vector3, w: float, ph: float) -> void:
		pivot = p
		half = h
		omega = w
		phase = ph
		box = Box.new(p, Basis.IDENTITY, h, SOLID, T_POST)

	func angle(t: float) -> float:
		return phase + omega * t

	func box_at(t: float) -> Box:
		box.basis = Basis(Vector3.UP, angle(t))
		box.center = pivot
		box.update_bounds()
		return box

	func velocity_at(p: Vector3) -> Vector3:
		return Vector3(0.0, omega, 0.0).cross(p - pivot)

	## How far from the pivot the bar reaches (broadphase, bots).
	func reach() -> float:
		return half.x

## A block sliding to and fro across the track (`pusher`): to the physics
## it is a Sweeper (it only asks box_at(t), then velocity_at for that t).
class PushBlock extends Sweeper:
	## The way it slides (unit, horizontal), how far each way from the
	## pivot, and the block's facing.
	var axis := Vector3.RIGHT
	var amp := 1.0
	var facing := Basis.IDENTITY
	var _t := 0.0

	func _init(p: Vector3, h: Vector3, ax: Vector3, a: float, w: float, ph: float, b: Basis) -> void:
		super(p, h, w, ph)
		axis = ax
		amp = a
		facing = b

	func box_at(t: float) -> Box:
		_t = t
		box.basis = facing
		box.center = pivot + axis * (amp * sin(angle(t)))
		box.update_bounds()
		return box

	## The block's velocity at the time of the last box_at (the same everywhere on it).
	func velocity_at(_p: Vector3) -> Vector3:
		return axis * (amp * omega * cos(angle(_t)))

	func reach() -> float:
		return amp + Vector2(half.x, half.z).length()

## A checkpoint or the finish: a line across the course at a path sample.
class Gate:
	var pos := Vector3.ZERO
	var dir := Vector3.FORWARD
	var width := 4.0
	var path_i := 0

var id := ""
var name := ""
var theme := "meadow"
var blurb := ""
var boxes: Array[Box] = []
var sweepers: Array[Sweeper] = []
## Centre line samples: position on the floor, width, distance from the start.
var path := PackedVector3Array()
var widths := PackedFloat32Array()
var dist := PackedFloat32Array()
## Unit headings (xz) per sample: respawn facing, bots.
var dirs := PackedVector3Array()
## Per sample: M_* bits (what the bots should know about the ground there).
var marks := PackedByteArray()
## Posts to steer round (bots): [centre (xz), radius] pairs.
var obstacles: Array = []
var checkpoints: Array[Gate] = []
## Shortcut planks off the centre line (see `corner_cut`), for bots that
## take them: each [from sample, to sample, plank start, end, width, gap length].
var lanes: Array = []
var start: Gate
var finish: Gate
var par := 40.0
var problems: PackedStringArray = []

var _grid := {}
var _pos := Vector3.ZERO
var _dir := Vector3(0, 0, -1)
var _w := 6.0
var _alt := false
var _mark := 0

# --- Building (cursor) -------------------------------------------------------------

## Begins the course: the start pad (8 marbles in two rows) at `pos` heading `dir`.
func begin(pos: Vector3, dir: Vector3, width := 6.0, pad := 6.0) -> void:
	_pos = pos
	_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	_w = width
	start = Gate.new()
	start.pos = _pos + _dir * (pad * 0.5)
	start.dir = _dir
	start.width = width
	_slab(pad, width, SOLID, T_START)
	start.path_i = _nearest_sample(start.pos)

func cursor() -> Vector3:
	return _pos

func heading() -> Vector3:
	return _dir

func width() -> float:
	return _w

## The traveller's right (turns, offsets).
func _right() -> Vector3:
	return _dir.cross(Vector3.UP)

## A proper rotation whose +Z runs along `fwd` (X is the traveller's left).
static func basis_along(fwd: Vector3) -> Basis:
	var left := Vector3.UP.cross(fwd).normalized()
	var up := fwd.cross(left)
	return Basis(left, up, fwd)

## A flat straight piece (width -1: keep the current width).
func flat(length: float, w := -1.0, surface := SOLID, tint := -1) -> void:
	if w > 0.0:
		_w = w
	var t := tint
	if t < 0:
		t = T_ICE if surface == SLICK else (T_ALT if _alt else T_FLOOR)
	_alt = not _alt
	_slab(length, _w, surface, t)

## A narrow plank without rails.
func bridge(length: float, w := 1.6) -> void:
	var keep := _w
	_w = w
	_slab(length, w, SOLID, T_BRIDGE)
	_w = keep

## Slick ice: you keep your speed, but pushing barely steers.
func ice(length: float, w := -1.0) -> void:
	_mark = M_ICE
	flat(length, w, SLICK, T_ICE)
	_mark = 0

## Speed-pad boost strip: kicks marbles forward along the course.
func boost(length := 6.0, w := -1.0) -> void:
	flat(length, w, BOOST, T_BOOST)

## A sloped piece: `drop` metres down over `length` (negative: uphill).
func ramp(length: float, drop: float, w := -1.0) -> void:
	if w > 0.0:
		_w = w
	var a := _pos
	var b := _pos + _dir * length + Vector3(0, -drop, 0)
	var bs := basis_along((b - a).normalized())
	var slope := a.distance_to(b)
	var c := (a + b) * 0.5 - bs.y * (THICK * 0.5)
	boxes.append(Box.new(c, bs, Vector3(_w * 0.5, THICK * 0.5, slope * 0.5), SOLID, T_ALT if _alt else T_FLOOR))
	_alt = not _alt
	_samples(a, b, _w)
	_pos = b

## A banked trough going down: a flat middle strip and two tilted side
## panels that steer marbles back to the middle (fast marbles ride up and over).
func chute(length: float, drop: float, w := -1.0, bank_deg := 28.0) -> void:
	if w > 0.0:
		_w = w
	var a := _pos
	var b := _pos + _dir * length + Vector3(0, -drop, 0)
	var bs := basis_along((b - a).normalized())
	var lat := bs.x
	var up := bs.y
	var slope := a.distance_to(b)
	var mid := _w * 0.4
	var bank := deg_to_rad(bank_deg)
	var side := (_w - mid) * 0.5 / cos(bank)
	var c := (a + b) * 0.5
	boxes.append(Box.new(c - up * (THICK * 0.5), bs, Vector3(mid * 0.5, THICK * 0.5, slope * 0.5), SOLID, T_FLOOR))
	for s: float in [-1.0, 1.0]:
		# The panel rises outward from the strip's edge; its normal leans in.
		var out := lat * s
		var l2 := out * cos(bank) + up * sin(bank)
		var u2 := up * cos(bank) - out * sin(bank)
		var edge := c + out * (mid * 0.5)
		var pc := edge + l2 * (side * 0.5) - u2 * (THICK * 0.5)
		boxes.append(Box.new(pc, Basis(l2 * s, u2, bs.z), Vector3(side * 0.5 + 0.05, THICK * 0.5, slope * 0.5), SOLID, T_BANK))
	_samples(a, b, _w)
	_pos = b

## Narrows (or widens) from the current width to `w_to` over `length`.
func funnel(length: float, w_to: float) -> void:
	var w0 := _w
	var a := _pos
	var b := _pos + _dir * length
	var right := _right()
	var inner := minf(w0, w_to)
	boxes.append(Box.new((a + b) * 0.5 - Vector3(0, THICK * 0.5, 0), basis_along(_dir), Vector3(inner * 0.5, THICK * 0.5, length * 0.5), SOLID, T_ALT if _alt else T_FLOOR))
	var reach := maxf(w0, w_to) * 0.5
	for s: float in [-1.0, 1.0]:
		var e0 := a + right * (w0 * 0.5 * s)
		var e1 := b + right * (w_to * 0.5 * s)
		var ez := (e1 - e0).normalized()
		var bz := basis_along(ez)
		# The side piece reaches from the tapered edge in towards the middle.
		var inward := -bz.x if bz.x.dot(right * s) > 0.0 else bz.x
		var depth := reach * 0.9
		var c := (e0 + e1) * 0.5 + inward * (depth * 0.5) - Vector3(0, THICK * 0.5, 0)
		boxes.append(Box.new(c, bz, Vector3(depth * 0.5, THICK * 0.5, e0.distance_to(e1) * 0.5), SOLID, T_ALT if _alt else T_FLOOR))
	_alt = not _alt
	var n := maxi(1, int(ceil(length / STEP)))
	for i in range(1, n + 1):
		var k := float(i) / n
		_add_sample(a.lerp(b, k), lerpf(w0, w_to, k))
	_pos = b
	_w = w_to

## A square corner: side +1 turns right, -1 left.
func turn(side: int) -> void:
	var right := _right()
	var s := right * float(signi(side))
	var corner := _pos + _dir * (_w * 0.5)
	boxes.append(Box.new(corner - Vector3(0, THICK * 0.5, 0), basis_along(_dir), Vector3(_w * 0.5, THICK * 0.5, _w * 0.5), SOLID, T_ALT if _alt else T_FLOOR))
	_alt = not _alt
	# The centre line bends on a quarter circle round the inner corner.
	var pivot := _pos + s * (_w * 0.5)
	var from := _pos - pivot
	var n := maxi(3, int(ceil(_w * 0.5 * PI * 0.5 / STEP)))
	for i in range(1, n + 1):
		var ang := (PI * 0.5) * float(i) / n
		# Rotate `from` towards the travel direction about the vertical.
		var v := from * cos(ang) + _dir * (from.length() * sin(ang))
		_add_sample(pivot + v, _w)
	_pos = corner + s * (_w * 0.5)
	_dir = s.normalized()

## A sheer step down: the next piece starts `h` lower.
func drop(h: float) -> void:
	_pos.y -= h

## Nothing for `length` metres: jump it (from a drop or a kicker).
func gap(length: float) -> void:
	var a := _pos
	var b := _pos + _dir * length
	_mark = M_GAP
	_samples(a, b, _w)
	_mark = 0
	_pos = b

## A short lip that tosses marbles up (before a gap).
func kicker(length: float, rise: float) -> void:
	ramp(length, -rise)

## A platform with a spinning bar across it (and the post it turns on).
## `arm`: the bar's half length (-1: it reaches the platform's ends).
func sweeper(length: float, w := -1.0, omega := 1.3, phase := 0.0, arm := -1.0) -> void:
	if w > 0.0:
		_w = w
	var mid := _pos + _dir * (length * 0.5)
	_slab(length, _w, SOLID, T_ALT if _alt else T_FLOOR)
	_alt = not _alt
	if arm <= 0.0:
		arm = maxf(length, _w) * 0.5 - 0.3
	var from := path.size()
	for i in range(from - int(length / STEP) - 1, from):
		if i >= 0:
			marks[i] |= M_SWEEP
	sweepers.append(Sweeper.new(mid + Vector3(0, 0.38, 0), Vector3(arm, 0.36, 0.22), omega, phase))
	boxes.append(Box.new(mid + Vector3(0, 0.6, 0), Basis.IDENTITY, Vector3(0.4, 0.6, 0.4), SOLID, T_POST))
	obstacles.append([Vector2(mid.x, mid.z), 0.6])

## A platform with staggered posts to weave through. `inset`: how far in
## from the edges (share of the width) the outer posts of a 3-post row stand.
func posts(length: float, w := -1.0, rows := 3, inset := 0.12) -> void:
	if w > 0.0:
		_w = w
	var a := _pos
	_slab(length, _w, SOLID, T_ALT if _alt else T_FLOOR)
	_alt = not _alt
	var right := _right()
	for r in range(rows):
		var along := length * (r + 1.0) / (rows + 1.0)
		var offsets: Array = [-0.25, 0.25] if r % 2 == 0 else [-0.5 + inset, 0.0, 0.5 - inset]
		for o: float in offsets:
			var p := a + _dir * along + right * (o * _w)
			boxes.append(Box.new(p + Vector3(0, 0.55, 0), basis_along(_dir), Vector3(0.35, 0.55, 0.35), SOLID, T_POST))
			obstacles.append([Vector2(p.x, p.z), 0.5])

## A platform with blocks sliding across it (`count` of them, in turn):
## each sweeps from edge to edge and a little past, so one that meets you
## near an edge shoves you off. Slip by behind one.
func pusher(length: float, w := -1.0, count := 2, omega := 1.9, phase := 0.0, depth := 1.0) -> void:
	if w > 0.0:
		_w = w
	var a := _pos
	var from := path.size()
	_slab(length, _w, SOLID, T_ALT if _alt else T_FLOOR)
	_alt = not _alt
	for i in range(from - 1, path.size()):
		if i >= 0:
			marks[i] |= M_SWEEP
	var right := _right()
	var hw := 0.85
	# The block's outer face runs 0.35 m past the edge at each end of its travel.
	var amp := _w * 0.5 - hw + 0.35
	for k in range(count):
		var along := length * (k + 1.0) / (count + 1.0)
		var p := a + _dir * along + Vector3(0, 0.4, 0)
		var ph := phase + PI * k
		sweepers.append(PushBlock.new(p, Vector3(hw, 0.4, depth * 0.5), right, amp, omega, ph, Basis(right, Vector3.UP, -_dir)))

## A deck tilted sideways (`deg`, + the right side low), no rails (not
## "tilt": Edgeline's SumoArena, a MarbleCourse, has a member of that name): you
## roll towards the low edge unless you push against it. It sits a step
## below the piece before (the high edge level with it) and the piece
## after starts level with its low edge.
func tilt_deck(length: float, deg: float, w := -1.0) -> void:
	if w > 0.0:
		_w = w
	var ang := deg_to_rad(deg)
	var right := _right()
	var sink := _w * 0.5 * sin(absf(ang)) + 0.04
	var a := _pos - Vector3(0, sink, 0)
	var b := a + _dir * length
	var base := basis_along(_dir)
	# Rotating about the travel axis: +deg brings the right side down.
	var bs := base.rotated(_dir, ang)
	var c := (a + b) * 0.5 - bs.y * (THICK * 0.5)
	boxes.append(Box.new(c, bs, Vector3(_w * 0.5 / cos(ang), THICK * 0.5, length * 0.5), SOLID, T_ALT if _alt else T_FLOOR))
	_alt = not _alt
	_samples(a, b, _w)
	_pos = b - Vector3(0, sink, 0)

## A corner with a shortcut: `lead` metres of straight, a square turn to
## `side` (+1 right, -1 left), `reach` + 2 metres of straight after it, and a
## plank (`cut_w` wide, no rails) straight across the void inside the corner,
## from the inner edge `reach` metres before the corner to `reach` metres
## after it: about 0.6 × `reach` shorter than going round. With `cut_gap`
## above 0 the plank has a gap in its middle: at speed you clear it, slow
## you drop in. `cut_step` lowers the track after the corner, and the
## plank beyond the gap with it: you land on a lower lip, not into the far
## plank's end face. The centre line (respawns, bots) goes round the corner;
## `follow_cut` sends it over the plank instead (tests: a player who always
## takes it). Needs `lead` > `reach`.
func corner_cut(side: int, lead: float, reach: float, cut_w: float, cut_gap := 0.0, follow_cut := false, cut_step := 0.0) -> void:
	var sd := float(signi(side)) if side != 0 else 1.0
	var p0 := _pos
	var i0 := path.size() - 1
	var w := _w
	flat(lead)
	var s := _right() * sd
	var d0 := _dir
	var inner := _pos + s * (w * 0.5)
	turn(side)
	drop(cut_step)
	flat(reach + 2.0)
	var e1 := inner - d0 * reach
	var e2 := inner + s * reach - Vector3(0, cut_step, 0)
	# The plank, on the line through the two inner-edge points, its ends
	# reaching in over the track (a hair higher, so it doesn't flicker there).
	var along := Vector3(e2.x - e1.x, 0.0, e2.z - e1.z).normalized()
	var span := Vector2(e2.x - e1.x, e2.z - e1.z).length()
	var lift := Vector3(0, 0.005, 0)
	var bs := basis_along(along)
	var over := cut_w * 0.5
	var a := e1 - along * over
	var total := span + 2.0 * over
	var pieces: Array = [[0.0, total]] if cut_gap <= 0.0 else [[0.0, (total - cut_gap) * 0.5], [(total + cut_gap) * 0.5, total]]
	for pc: Array in pieces:
		var c := a + along * ((float(pc[0]) + float(pc[1])) * 0.5) + lift - Vector3(0, THICK * 0.5, 0)
		if float(pc[0]) > 0.0:
			c.y -= cut_step
		boxes.append(Box.new(c, bs, Vector3(cut_w * 0.5, THICK * 0.5, (float(pc[1]) - float(pc[0])) * 0.5), SOLID, T_BRIDGE))
	var i1 := path.size() - 1
	if follow_cut:
		# Over the plank: drop the samples round the corner, run straight.
		var keep := i0 + 1
		path.resize(keep)
		widths.resize(keep)
		dist.resize(keep)
		dirs.resize(keep)
		marks.resize(keep)
		var end := _pos
		_dir = d0
		_samples(p0, e1, w)
		var flat_e2 := Vector3(e2.x, e1.y, e2.z)
		var mid0 := e1.lerp(flat_e2, 0.5 - cut_gap * 0.5 / span)
		_samples(e1, mid0, cut_w)
		if cut_gap > 0.0:
			_mark = M_GAP
			_samples(mid0, e1.lerp(flat_e2, 0.5 + cut_gap * 0.5 / span) - Vector3(0, cut_step, 0), cut_w)
			_mark = 0
		_samples(path[path.size() - 1], e2, cut_w)
		_dir = s.normalized()
		_samples(e2, end, w)
		i1 = path.size() - 1
	lanes.append([i0 + 1, i1, e1, e2, cut_w, cut_gap])

## A checkpoint across the course here (falling respawns you at the last one).
func checkpoint() -> void:
	var g := Gate.new()
	g.pos = _pos
	g.dir = _dir
	g.width = _w
	g.path_i = maxi(0, path.size() - 1)
	checkpoints.append(g)

## The finish line here, then a run-out pad of `pad` metres.
func finish_line(pad := 8.0, w := -1.0) -> void:
	if w > 0.0:
		_w = w
	finish = Gate.new()
	finish.pos = _pos
	finish.dir = _dir
	finish.width = _w
	finish.path_i = maxi(0, path.size() - 1)
	_slab(pad, _w, SOLID, T_FINISH)
	# A low kerb round the run-out so finished marbles stay put.
	var right := _right()
	var a := finish.pos
	var b := _pos
	for s: float in [-1.0, 1.0]:
		var c := (a + b) * 0.5 + right * ((_w * 0.5 + 0.2) * s) + Vector3(0, 0.25, 0)
		boxes.append(Box.new(c, basis_along(_dir), Vector3(0.2, 0.55, pad * 0.5), SOLID, T_POST))
	boxes.append(Box.new(b + _dir * 0.2 + Vector3(0, 0.25, 0), basis_along(_dir), Vector3(_w * 0.5 + 0.4, 0.55, 0.2), SOLID, T_POST))

func _slab(length: float, w: float, surface: int, tint: int) -> void:
	var a := _pos
	var b := _pos + _dir * length
	var c := (a + b) * 0.5 - Vector3(0, THICK * 0.5, 0)
	boxes.append(Box.new(c, basis_along(_dir), Vector3(w * 0.5, THICK * 0.5, length * 0.5), surface, tint))
	_samples(a, b, w)
	_pos = b

func _samples(a: Vector3, b: Vector3, w: float) -> void:
	if path.is_empty():
		_add_sample(a, w)
	var n := maxi(1, int(ceil(a.distance_to(b) / STEP)))
	for i in range(1, n + 1):
		_add_sample(a.lerp(b, float(i) / n), w)

func _add_sample(p: Vector3, w: float) -> void:
	var d := 0.0
	if not path.is_empty():
		var last := path[path.size() - 1]
		d = dist[dist.size() - 1] + last.distance_to(p)
		var h := p - last
		h.y = 0.0
		dirs[dirs.size() - 1] = h.normalized() if h.length() > 0.001 else _dir
	path.append(p)
	widths.append(w)
	dist.append(d)
	dirs.append(_dir)
	marks.append(_mark | (M_NARROW if w < 3.0 else 0))

func _nearest_sample(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for i in range(path.size()):
		var d := path[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best

## Closes the course: broadphase grid and checks.
func done() -> MarbleCourse:
	if finish == null:
		finish_line()
	_grid.clear()
	for b: Box in boxes:
		_register(b, b.lo, b.hi)
	for s: Sweeper in sweepers:
		var r := s.reach() + 0.5
		_register(s, s.pivot - Vector3(r, 1, r), s.pivot + Vector3(r, 1, r))
	_validate()
	return self

func _register(item: Object, lo: Vector3, hi: Vector3) -> void:
	for cx in range(int(floor(lo.x / CELL)), int(floor(hi.x / CELL)) + 1):
		for cz in range(int(floor(lo.z / CELL)), int(floor(hi.z / CELL)) + 1):
			var key := Vector2i(cx, cz)
			if not _grid.has(key):
				_grid[key] = []
			(_grid[key] as Array).append(item)

func _validate() -> void:
	problems.clear()
	if checkpoints.size() < 2:
		problems.append("fewer than 2 checkpoints")
	var last := -1
	for g: Gate in checkpoints:
		if g.path_i <= last:
			problems.append("checkpoints out of order")
		last = g.path_i
	if finish.path_i <= last:
		problems.append("finish before the last checkpoint")
	if length() < 120.0:
		problems.append("too short (%.0f m)" % length())

## Boxes and sweepers whose cell holds `p` (each once).
func near(p: Vector3) -> Array:
	var key := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
	return _grid.get(key, [])

## The items of the cells a sphere at `p` (radius r) touches.
func near_sphere(p: Vector3, r: float) -> Array:
	var x0 := int(floor((p.x - r) / CELL))
	var x1 := int(floor((p.x + r) / CELL))
	var z0 := int(floor((p.z - r) / CELL))
	var z1 := int(floor((p.z + r) / CELL))
	if x0 == x1 and z0 == z1:
		return _grid.get(Vector2i(x0, z0), [])
	var out: Array = []
	for cx in range(x0, x1 + 1):
		for cz in range(z0, z1 + 1):
			for item in _grid.get(Vector2i(cx, cz), []):
				if not out.has(item):
					out.append(item)
	return out

# --- Queries -----------------------------------------------------------------------

## Whether there is solid floor right under `p` (a marble's centre resting
## there): close calls, the edge a marble teeters on.
func floor_under(p: Vector3) -> bool:
	var q := p - Vector3(0, 0.62, 0)
	for item in near_sphere(q, 0.1):
		if item is Box and (item as Box).closest(q).distance_squared_to(q) < 0.0025:
			return true
	return false

func length() -> float:
	return dist[dist.size() - 1] if not dist.is_empty() else 0.0

func gate_count() -> int:
	return checkpoints.size()

## The nearest path sample to `p`, searched a little behind and ahead of
## `hint` (marbles never skip far along the course in one step).
func nearest(p: Vector3, hint: int, back := 8, ahead := 22) -> int:
	var lo := clampi(hint - back, 0, path.size() - 1)
	var hi := clampi(hint + ahead, 0, path.size() - 1)
	var best := clampi(hint, 0, path.size() - 1)
	var bd := INF
	for i in range(lo, hi + 1):
		var q := path[i]
		var dx := p.x - q.x
		var dz := p.z - q.z
		var dy := (p.y - q.y) * 1.6
		var d := dx * dx + dz * dz + dy * dy
		if d < bd:
			bd = d
			best = i
	return best

## Respawn point after a fall: the last gate passed (`cp` checkpoints done),
## spread sideways by slot so marbles do not land on each other.
func respawn(cp: int, slot: int) -> Vector3:
	var g: Gate = start if cp <= 0 else checkpoints[mini(cp, checkpoints.size()) - 1]
	var right := Vector3.UP.cross(g.dir)
	var lanes := maxi(1, int(floor((g.width - 0.6) / 1.15)))
	var lane := slot % lanes
	var off := (lane - (lanes - 1) * 0.5) * 1.15
	# Just behind the gate line: checkpoints sit at the end of a piece.
	return g.pos - g.dir * 1.2 + right * off + Vector3(0, 0.5 + 0.02, 0)

func respawn_index(cp: int) -> int:
	var g: Gate = start if cp <= 0 else checkpoints[mini(cp, checkpoints.size()) - 1]
	return g.path_i

## Start pad slot (0..7): two rows of four.
func grid(slot: int) -> Vector3:
	var right := Vector3.UP.cross(start.dir)
	var row := slot / 4
	var col := slot % 4
	var spacing := minf(1.3, (start.width - 0.8) / 4.0)
	return start.pos + start.dir * (0.9 - row * 1.6) + right * ((col - 1.5) * spacing) + Vector3(0, 0.5 + 0.02, 0)

func floor_at(i: int) -> float:
	return path[clampi(i, 0, path.size() - 1)].y

## A short hash of everything the physics touches (boxes, sweepers, gates,
## centre line), rounded to the millimetre: two peers with the same hash
## race on the same course.
func geometry_hash() -> String:
	var parts := PackedStringArray()
	var q := func(v: Vector3) -> String: return "%d,%d,%d" % [roundi(v.x * 1000.0), roundi(v.y * 1000.0), roundi(v.z * 1000.0)]
	for b: Box in boxes:
		parts.append("%s|%s|%s|%s|%s|%d" % [q.call(b.center), q.call(b.basis.x), q.call(b.basis.y), q.call(b.basis.z), q.call(b.half), b.surface])
	for s: Sweeper in sweepers:
		parts.append("S%s|%s|%d|%d" % [q.call(s.pivot), q.call(s.half), roundi(s.omega * 1000.0), roundi(s.phase * 1000.0)])
		if s is PushBlock:
			parts.append("L%s|%d|%s" % [q.call((s as PushBlock).axis), roundi((s as PushBlock).amp * 1000.0), q.call((s as PushBlock).facing.z)])
	for g: Gate in checkpoints + [start, finish]:
		parts.append("G%s|%s|%d|%d" % [q.call(g.pos), q.call(g.dir), roundi(g.width * 1000.0), g.path_i])
	for i in range(0, path.size(), 4):
		parts.append("P%s|%d" % [q.call(path[i]), roundi(widths[i] * 1000.0)])
	return "|".join(parts).md5_text().substr(0, 12)

## Course summary for tests.
func describe() -> String:
	return "%s (%s): %.0f m, %d pieces, %d checkpoints, %d sweepers, drop %.1f m%s" % [
		id, name, length(), boxes.size(), checkpoints.size(), sweepers.size(),
		path[0].y - path[path.size() - 1].y,
		"" if problems.is_empty() else "  PROBLEMS: " + ", ".join(problems)]
