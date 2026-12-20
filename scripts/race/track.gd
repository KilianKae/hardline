class_name RaceTrack
extends RefCounted
## A closed racing circuit built from a few control points (TrackDefs):
## a centripetal Catmull-Rom spline resampled every STEP px into the
## centreline, a constant road half-width `hw`, then `runoff` px of grass,
## sand or snow out to the barrier. Everything about the circuit is asked in
## track space: `s` (distance along the centreline from the start line,
## 0..length) and `d` (signed lateral offset, positive to the driver's right).
##
## Walls are implicit: a car further than hw + runoff from the centreline
## (measured at its own stretch of road, found by a windowed search around
## the last known sample) is pushed back. The windowed search also makes
## figure-eight crossings work: a car on the bridge only ever sees its own
## stretch. Laps and race distance come from the same search (Tracker).
##
## Bots get a racing line (an elastic band pulled tight between the
## barriers) and a speed profile from the car's turning limits with a
## braking pass, computed once per track.

const STEP := 16.0
## Samples searched on each side of the hint (covers ~0.7 s at top speed per update).
const WINDOW := 34
## Control points are drawn at a small scale and stretched by this.
const DEFAULT_SCALE := 1.4
const KINDS := ["boost", "items", "jump", "ice", "oil", "mud", "bridge"]

var id := ""
var name := ""
var theme := "meadow"
var laps := 3
var hw := 92.0
var runoff := 56.0
var seed := 0
## Centreline samples (closed loop: sample count wraps to 0).
var pts := PackedVector2Array()
var cum := PackedFloat32Array()      # distance at each sample
var tans := PackedVector2Array()     # unit tangent
var rights := PackedVector2Array()   # unit normal to the driver's right
var curv := PackedFloat32Array()     # signed curvature (1/px), + turns right
var length := 0.0
var count := 0
var bounds := Rect2()
## Features in track space: {kind, s, len, d, w} (+ per kind data).
var features: Array = []
## Item box world positions (with their s), boost pads and patches as
## [s0, s1, d0, d1] rectangles for quick tests.
var boxes: Array = []        # [{pos, s, d}]
var boost_pads: Array = []   # [s0, s1, d0, d1]
var jumps: Array = []        # [s0, s1]
var patches: Array = []      # [s0, s1, d0, d1, surface]
var bridges: Array = []      # [s0, s1]
## Bots: racing line offset and target speed per sample.
var line := PackedFloat32Array()
var line_speed := PackedFloat32Array()
## Time-trial medal times (seconds per lap): reference lap from simulating
## the hard bot, filled by `RaceRef` (bronze, silver, gold).
var medals := PackedFloat32Array()
## Validation problems found while building (empty for a good track).
var problems: Array[String] = []

# --- Building ------------------------------------------------------------------

## `full` false skips the racing line (random tracks validate first).
static func from_def(def: Dictionary, full := true) -> RaceTrack:
	var t := RaceTrack.new()
	t.id = str(def.get("id", "track"))
	t.name = str(def.get("name", t.id))
	t.theme = str(def.get("theme", "meadow"))
	t.laps = int(def.get("laps", 3))
	t.hw = float(def.get("hw", 92.0))
	t.runoff = float(def.get("runoff", 56.0))
	t.seed = int(def.get("seed", hash(t.id)))
	var ctrl := PackedVector2Array()
	var k := float(def.get("scale", DEFAULT_SCALE))
	for p: Array in def.get("points", []):
		ctrl.append(Vector2(float(p[0]), float(p[1])) * k)
	t._build_centreline(ctrl, bool(def.get("reverse", false)))
	t._place_features(def.get("features", []))
	t._validate()
	if full:
		t._racing_line()
	return t

## Just the centreline of a set of control points (for generators that
## want to check corners before paying for features, validation and the
## racing line). Returns the tightest corner radius and where it is.
static func tightest(def: Dictionary) -> Array:
	var t := RaceTrack.new()
	t.hw = float(def.get("hw", 92.0))
	t.runoff = float(def.get("runoff", 56.0))
	var ctrl := PackedVector2Array()
	var k := float(def.get("scale", DEFAULT_SCALE))
	for p: Array in def.get("points", []):
		ctrl.append(Vector2(float(p[0]), float(p[1])) * k)
	t._build_centreline(ctrl, false)
	var min_r := INF
	var at := Vector2.ZERO
	for i in range(t.count):
		var r := 1.0 / maxf(absf(t.curv[i]), 0.00001)
		if r < min_r:
			min_r = r
			at = t.pts[i] / k
	return [min_r, at, t.length, t.hw + t.runoff + 12.0]

func finish_build() -> void:
	if line.is_empty():
		_racing_line()

func _build_centreline(ctrl: PackedVector2Array, reverse: bool) -> void:
	if reverse:
		ctrl.reverse()
	var n := ctrl.size()
	# Dense centripetal Catmull-Rom, then resample at STEP.
	var dense := PackedVector2Array()
	for i in range(n):
		var p0 := ctrl[(i - 1 + n) % n]
		var p1 := ctrl[i]
		var p2 := ctrl[(i + 1) % n]
		var p3 := ctrl[(i + 2) % n]
		var seg := p1.distance_to(p2)
		var parts := maxi(8, int(seg / 4.0))
		for k in range(parts):
			dense.append(_centripetal(p0, p1, p2, p3, float(k) / parts))
	var total := 0.0
	var dcum := PackedFloat32Array()
	dcum.resize(dense.size() + 1)
	for i in range(dense.size()):
		dcum[i] = total
		total += dense[i].distance_to(dense[(i + 1) % dense.size()])
	dcum[dense.size()] = total
	count = maxi(16, int(round(total / STEP)))
	var step := total / count
	pts.resize(count)
	cum.resize(count)
	var j := 0
	for i in range(count):
		var want := i * step
		while j < dense.size() - 1 and dcum[j + 1] < want:
			j += 1
		var a := dense[j]
		var b := dense[(j + 1) % dense.size()]
		var span := dcum[j + 1] - dcum[j]
		var f := (want - dcum[j]) / span if span > 0.0 else 0.0
		pts[i] = a.lerp(b, f)
		cum[i] = want
	length = total
	tans.resize(count)
	rights.resize(count)
	curv.resize(count)
	for i in range(count):
		var t := (pts[(i + 1) % count] - pts[(i - 1 + count) % count]).normalized()
		tans[i] = t
		rights[i] = Vector2(-t.y, t.x)
	for i in range(count):
		var a := tans[(i - 2 + count) % count]
		var b := tans[(i + 2) % count]
		curv[i] = a.angle_to(b) / (4.0 * step)
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	bounds = r.grow(hw + runoff + 260.0)

static func _centripetal(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t0 := 0.0
	var t1 := t0 + sqrt(maxf(p0.distance_to(p1), 0.01))
	var t2 := t1 + sqrt(maxf(p1.distance_to(p2), 0.01))
	var t3 := t2 + sqrt(maxf(p2.distance_to(p3), 0.01))
	var tt := lerpf(t1, t2, t)
	var a1 := p0 * ((t1 - tt) / (t1 - t0)) + p1 * ((tt - t0) / (t1 - t0))
	var a2 := p1 * ((t2 - tt) / (t2 - t1)) + p2 * ((tt - t1) / (t2 - t1))
	var a3 := p2 * ((t3 - tt) / (t3 - t2)) + p3 * ((tt - t2) / (t3 - t2))
	var b1 := a1 * ((t2 - tt) / (t2 - t0)) + a2 * ((tt - t0) / (t2 - t0))
	var b2 := a2 * ((t3 - tt) / (t3 - t1)) + a3 * ((tt - t1) / (t3 - t1))
	return b1 * ((t2 - tt) / (t2 - t1)) + b2 * ((tt - t1) / (t2 - t1))

## Features: `at` is a share of the lap (0..1), `len`/`d`/`w` in px.
func _place_features(list: Array) -> void:
	features.clear()
	boxes.clear()
	boost_pads.clear()
	jumps.clear()
	patches.clear()
	bridges.clear()
	for f: Dictionary in list:
		var kind := str(f.get("kind", ""))
		var s := wrapf(float(f.get("at", 0.0)) * length, 0.0, length)
		var flen := float(f.get("len", 60.0))
		var d := float(f.get("d", 0.0))
		var w := float(f.get("w", 60.0))
		var e := {"kind": kind, "s": s, "len": flen, "d": d, "w": w}
		match kind:
			"boost":
				boost_pads.append([s, s + flen, d - w * 0.5, d + w * 0.5])
			"items":
				var across := int(f.get("count", 4))
				var spread := hw * 0.62
				for k in range(across):
					var dd := lerpf(-spread, spread, float(k) / maxf(1.0, across - 1.0)) if across > 1 else 0.0
					boxes.append({"pos": at(s, dd), "s": s, "d": dd})
			"jump":
				e.w = hw * 2.0
				jumps.append([s, s + flen])
			"ice":
				patches.append([s, s + flen, d - w * 0.5, d + w * 0.5, CarPhysics.Surface.ICE])
			"oil":
				patches.append([s, s + flen, d - w * 0.5, d + w * 0.5, CarPhysics.Surface.OIL])
			"mud":
				patches.append([s, s + flen, d - w * 0.5, d + w * 0.5, CarPhysics.Surface.MUD])
			"bridge":
				s = wrapf(s - flen * 0.5, 0.0, length)
				e.s = s
				bridges.append([s, s + flen])
			_:
				continue
		features.append(e)

# --- Queries -------------------------------------------------------------------

func index_at(s: float) -> int:
	return int(wrapf(s, 0.0, length) / length * count) % count

## World point at (s, d), interpolated between samples.
func at(s: float, d := 0.0) -> Vector2:
	s = wrapf(s, 0.0, length)
	var f := s / length * count
	var i := int(f) % count
	var j := (i + 1) % count
	var k := f - floorf(f)
	var c := pts[i].lerp(pts[j], k)
	var r := rights[i].lerp(rights[j], k).normalized()
	return c + r * d

func tangent_at(s: float) -> Vector2:
	var f := wrapf(s, 0.0, length) / length * count
	var i := int(f) % count
	return tans[i].lerp(tans[(i + 1) % count], f - floorf(f)).normalized()

func angle_at(s: float) -> float:
	return tangent_at(s).angle()

## Nearest sample to `p`, searching WINDOW samples around `hint` (or the
## whole loop when hint < 0).
func nearest(p: Vector2, hint: int) -> int:
	var best := -1
	var best_d := INF
	if hint < 0:
		for i in range(count):
			var dd := pts[i].distance_squared_to(p)
			if dd < best_d:
				best_d = dd
				best = i
		return best
	for k in range(-WINDOW, WINDOW + 1):
		var i := (hint + k + count) % count
		var dd := pts[i].distance_squared_to(p)
		if dd < best_d:
			best_d = dd
			best = i
	return best

## Track coordinates of `p` near sample `i` (from `nearest`):
## Vector2(s, d), s refined on the neighbouring segments.
func project(p: Vector2, i: int) -> Vector2:
	var best_s := cum[i]
	var best_d := (p - pts[i]).dot(rights[i])
	var best_dist := INF
	var step := length / count
	for o: int in [-1, 0]:
		var a := (i + o + count) % count
		var b := (a + 1) % count
		var ab := pts[b] - pts[a]
		var l2 := ab.length_squared()
		var t := clampf((p - pts[a]).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
		var q := pts[a] + ab * t
		var dist := q.distance_squared_to(p)
		if dist < best_dist:
			best_dist = dist
			best_s = wrapf(cum[a] + t * step, 0.0, length)
			var r := rights[a].lerp(rights[b], t).normalized()
			best_d = (p - q).dot(r)
	return Vector2(best_s, best_d)

## Wrapped s difference b - a in (-length/2, length/2].
func ds(a: float, b: float) -> float:
	var x := b - a
	if x > length * 0.5:
		x -= length
	elif x < -length * 0.5:
		x += length
	return x

func _in_range(s: float, s0: float, s1: float) -> bool:
	var rel := wrapf(s - s0, 0.0, length)
	return rel <= s1 - s0

## Surface under a point at (s, d).
func surface(s: float, d: float) -> int:
	for p: Array in patches:
		if _in_range(s, p[0], p[1]) and d >= p[2] and d <= p[3]:
			return p[4]
	if absf(d) > hw:
		return CarPhysics.Surface.MUD if theme == "volcano" and absf(d) > hw + runoff * 0.5 else CarPhysics.Surface.OFFROAD
	return CarPhysics.Surface.ROAD

func on_boost(s: float, d: float) -> bool:
	for p: Array in boost_pads:
		if _in_range(s, p[0], p[1]) and d >= p[2] and d <= p[3]:
			return true
	return false

func on_jump(s: float) -> bool:
	for j: Array in jumps:
		if _in_range(s, j[0], j[1]):
			return true
	return false

func on_bridge(s: float) -> bool:
	for b: Array in bridges:
		if _in_range(s, b[0] - 40.0, b[1] + 40.0):
			return true
	return false

## Wall limit (|d| a car's circle centre may reach).
func wall_limit() -> float:
	return hw + runoff - CarPhysics.CIRCLE_R

## Starting grid: slot 0 on pole. Two staggered columns behind the line.
func grid(slot: int) -> Array:
	var row := slot / 2
	var col := slot % 2
	var s := wrapf(-(70.0 + row * 78.0 + col * 39.0), 0.0, length)
	var d := (-0.42 if col == 0 else 0.42) * hw
	return [at(s, d), angle_at(s), s]

# --- Bots ----------------------------------------------------------------------

func _racing_line() -> void:
	line.resize(count)
	line_speed.resize(count)
	var lim := hw - 26.0
	for i in range(count):
		line[i] = 0.0
	# Elastic band: pull each point toward the middle of its neighbours,
	# clamped between the kerbs; a few passes at two scales.
	for scale_k: int in [6, 3, 1]:
		for _iter in range(90):
			for i in range(count):
				var a := (i - scale_k + count) % count
				var b := (i + scale_k) % count
				var pa := pts[a] + rights[a] * line[a]
				var pb := pts[b] + rights[b] * line[b]
				var mid := (pa + pb) * 0.5
				var want := (mid - pts[i]).dot(rights[i])
				line[i] = clampf(lerpf(line[i], want, 0.55), -lim, lim)
	# Keep off hazards a little (ice, oil, mud patches) and jumps straight.
	# Speed: tightest radius of the line around each point, the car's
	# steering limit there, then a braking pass backward around the loop.
	var lp := PackedVector2Array()
	lp.resize(count)
	for i in range(count):
		lp[i] = pts[i] + rights[i] * line[i]
	for i in range(count):
		var a := lp[(i - 3 + count) % count]
		var b := lp[i]
		var c := lp[(i + 3) % count]
		var r := _radius(a, b, c)
		line_speed[i] = _speed_for_radius(r)
	var brake := 820.0
	for _pass in range(2):
		for k in range(count - 1, -1, -1):
			var i := k
			var nxt := (i + 1) % count
			var dsx := length / count
			var cap := sqrt(line_speed[nxt] * line_speed[nxt] + 2.0 * brake * dsx)
			if line_speed[i] > cap:
				line_speed[i] = cap
	# Patches slow bots down a little.
	for p: Array in patches:
		var i0 := index_at(p[0])
		var i1 := index_at(p[1])
		var i := i0
		var guard := 0
		while i != i1 and guard < count:
			line_speed[i] = minf(line_speed[i], CarPhysics.MAX_SPEED * 0.8)
			i = (i + 1) % count
			guard += 1

static func _radius(a: Vector2, b: Vector2, c: Vector2) -> float:
	var ab := a.distance_to(b)
	var bc := b.distance_to(c)
	var ca := c.distance_to(a)
	var area2 := absf((b - a).cross(c - a))
	if area2 < 0.0001:
		return 100000.0
	return ab * bc * ca / (2.0 * area2)

## Fastest speed whose steering radius still fits `r` (binary search).
static func _speed_for_radius(r: float) -> float:
	var lo := 80.0
	var hi := CarPhysics.MAX_SPEED * 1.05
	for _i in range(24):
		var mid := (lo + hi) * 0.5
		if CarPhysics.min_radius(mid) * 0.92 <= r:
			lo = mid
		else:
			hi = mid
	return lo

# --- Validation ----------------------------------------------------------------

func _validate() -> void:
	problems.clear()
	var wall := hw + runoff
	# Corners tighter than the barrier offset would fold the inner wall.
	var min_r := INF
	var min_at := 0
	for i in range(count):
		var r := 1.0 / maxf(absf(curv[i]), 0.00001)
		if r < min_r:
			min_r = r
			min_at = i
	if min_r < wall + 12.0:
		problems.append("corner too tight at s=%d: radius %d < %d" % [int(cum[min_at]), int(min_r), int(wall + 12.0)])
	# Distinct stretches of road must not overlap (bridges excepted).
	var sep := wall * 2.0 + 30.0
	var stride := 3
	var reported := 0
	for i in range(0, count, stride):
		for j in range(i + stride, count, stride):
			var along := absf(ds(cum[i], cum[j]))
			if along < sep * 2.2:
				continue
			if pts[i].distance_to(pts[j]) < sep:
				if on_bridge(cum[i]) or on_bridge(cum[j]):
					continue
				if reported < 4:
					problems.append("stretches at s=%d and s=%d are %d px apart (< %d)" % [int(cum[i]), int(cum[j]), int(pts[i].distance_to(pts[j])), int(sep)])
				reported += 1
	if length < 3000.0:
		problems.append("lap too short: %d px" % int(length))

## A short number for the layout (a host and its clients build generated
## circuits themselves, from the id: this tells them they agree).
func shape() -> int:
	var h := int(round(length)) * 7 + count * 131
	for i in range(0, count, maxi(1, count / 16)):
		h = (h * 31 + int(round(pts[i].x)) * 3 + int(round(pts[i].y))) & 0x3fffffff
	return h

## Summary line for tools and tests.
func describe() -> String:
	var min_r := INF
	for i in range(count):
		min_r = minf(min_r, 1.0 / maxf(absf(curv[i]), 0.00001))
	return "%s (%s): %d px, %d samples, min radius %d, %d boxes, %d pads, %d jumps, %d patches, %d bridges%s" % [
		name, id, int(length), count, int(min_r), boxes.size(), boost_pads.size(), jumps.size(),
		patches.size(), bridges.size(), "" if problems.is_empty() else "  PROBLEMS: " + "; ".join(problems)]

## Progress tracker for one car: follows its stretch of road, counts line
## crossings and gives a race distance that only moves along the road.
class Tracker:
	var track: RaceTrack
	var idx := 0
	var s := 0.0
	var d := 0.0
	## Start-line crossings: 0 on the grid, 1 during lap 1, laps + 1 at the finish.
	var crossings := 0
	var wrong_way := 0.0

	func _init(t: RaceTrack, start_s: float) -> void:
		track = t
		reset_to(start_s, 0.0)
		crossings = 0

	func reset_to(start_s: float, lateral: float) -> void:
		s = wrapf(start_s, 0.0, track.length)
		idx = track.index_at(s)
		d = lateral

	## Moves along to `p`; returns the signed distance travelled along the road.
	func update(p: Vector2) -> float:
		idx = track.nearest(p, idx)
		var sd := track.project(p, idx)
		var moved := track.ds(s, sd.x)
		var before := s
		s = sd.x
		d = sd.y
		# Crossing the start line (s wraps).
		if moved > 0.0 and s < before and before - s > track.length * 0.5:
			crossings += 1
		elif moved < 0.0 and s > before and s - before > track.length * 0.5:
			crossings -= 1
		return moved

	## Race distance: negative on the grid, laps * length at the finish.
	func distance() -> float:
		return (crossings - 1) * track.length + s

	func lap(total_laps: int) -> int:
		return clampi(crossings, 1, total_laps)
