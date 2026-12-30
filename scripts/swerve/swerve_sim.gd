class_name SwerveSim
extends RefCounted
## Swerveline's rules, with no nodes (the host's SwerveServer runs one per
## round; tests, bots' look-ahead and the start-screen card use it too).
##
## Every head always moves forward at the round's pace and turns left or
## right at a fixed rate (so going slower turns tighter). It lays a solid
## trail behind it, with a short random gap now and then. A head that
## touches any trail (its own too), an obstacle or the wall is out. Orbs on
## the floor change things for a few seconds: green ones help whoever takes
## them, red ones hurt everyone else, the white one wipes every trail.
##
## Collisions use an occupancy grid (CELL units a cell): 0 empty, slot+1 a
## head's trail (with the tick it was laid), OUT outside the arena, OBST an
## obstacle. Each tick moves every head first and checks it against the grid
## as it was, then stamps the new trail: two heads meeting go out together,
## whoever's slot comes first. Trails are also kept as strokes (polylines,
## one per stretch between gaps) for drawing and for the network.

const DT := 1.0 / 60.0
const CELL := 1.5
const SPEED := 96.0
## Radians a second at full turn.
const TURN := 3.1
const WIDTH := 5.0
const THIN_W := 2.4
const FAT_W := 11.0
const BOOST_MUL := 1.55
const SLOW_MUL := 0.6
## Path length between gaps, and before the first one.
const GAP_EVERY := Vector2(150.0, 330.0)
const GAP_FIRST := Vector2(70.0, 210.0)
## A gap's length is GAP_BASE + 2 widths (its opening is about GAP_BASE + width).
const GAP_BASE := 17.0
const ORB_R := 13.0
const ORB_LIFE := 15.0
const ORB_FIRST := 1.4
const ORB_EVERY := Vector2(2.4, 4.4)
## A trail point every this many ticks (and where a stroke starts and ends).
const TRAIL_EVERY := 2
const OUT := 250
const OBST := 251
## The pace climbs after this long (and from the moment two are left).
const RAMP_AFTER := 26.0
const RAMP_RATE := 0.02
const DUEL_RAMP := 0.025
const RAMP_MAX := 1.6
## Seconds between a head's near-miss and squeeze callouts.
const CALL_COOL := 1.6

enum Orb { BOOST, SLOW, THIN, GHOST, WRAP, RIVAL_FAST, RIVAL_FAT, RIVAL_REVERSE, WIPE }
## Who an orb is for: 0 you, 1 your rivals, 2 everyone.
const ORB_FOR := [0, 0, 0, 0, 0, 1, 1, 1, 2]
const ORB_TIME := [4.0, 4.5, 6.0, 2.2, 6.0, 3.5, 5.0, 3.2, 0.0]
## Telegraph warning (seconds) before RIVAL_REVERSE actually inverts steering.
const REVERSE_TELEGRAPH := 0.4
const ORB_WEIGHT := [12, 9, 9, 8, 7, 10, 9, 9, 4]
## Reduced RIVAL_REVERSE weight in 2-player duels so 1v1s don't end abruptly.
const REVERSE_DUEL_WEIGHT := 2
const ORB_NAMES := ["SPEED UP", "SLOW DOWN", "THIN TRAIL", "GHOST", "WRAP WALLS", "RIVALS FAST", "RIVALS FAT", "RIVALS REVERSED", "WIPE"]
const ORB_SHORT := ["FAST", "SLOW", "THIN", "GHOST", "WRAP", "RIVALS FAST", "RIVALS FAT", "RIVALS FLIP", "WIPE"]

enum Ev { CRASH, ORB_SPAWN, ORB_TAKE, ORB_GONE, WIPE, NEAR, SQUEEZE, WRAP_JUMP, DUEL, GAP, CUT, SPIRIT, BURST }

# --- Spirits and cut-offs ---------------------------------------------------------
## A head out of the round comes back after SPIRIT_AFTER s as a spirit: it
## steers as before (a little slower), passes through everything, wraps at
## the walls, and every BURST_EVERY s lays BURST_LEN s of real trail. A head
## that dies in anyone else's trail (a spirit's included) is CUT OFF: the
## trail's owner gets a bonus point. A spirit never lays trail within
## BURST_SAFE of a head still going, and its burst is announced (a charging
## ring) BURST_WARN s before, so a wall never appears under someone.
const SPIRIT_AFTER := 1.0
const SPIRIT_MUL := 0.85
const BURST_EVERY := 3.5
## The first wall comes sooner (rounds with few heads are short).
const BURST_FIRST := 1.2
const BURST_LEN := 0.5
const BURST_WARN := 0.8
const BURST_SAFE := 60.0
## A spirit lays walls only while its player steers it: no turn input for
## this long and it goes idle (no charge, no wall), so a spirit left alone
## on the couch never scores. It starts idle until steered.
const SPIRIT_IDLE := 1.0
const CUT_BONUS := 1

class Head:
	var slot := 0
	var pos := Vector2.ZERO
	var ang := 0.0
	var alive := true
	var turn := 0.0
	var dist := 0.0
	var gap_at := 0.0
	var gap_end := -1.0
	## Orb kind -> seconds left.
	var fx := {}
	var stroke: Stroke
	var stroke_no := 0
	var crash_tick := -1
	## What it hit: a slot, -2 the wall, -3 an obstacle.
	var crash_by := -2
	var place := 0
	var points := 0
	var near_cool := 0.0
	var squeeze_cool := 0.0
	var gaps := 0
	## A mirror's speed and gap, as the host's snapshot said (-1: work it out).
	var sp := -1.0
	var gap_flag := false
	## Out of the round but back as a spirit (see SPIRIT_AFTER).
	var spirit := false
	## Left the game: no spirit.
	var gone := false
	## Spirit: seconds to its next burst; seconds of burst left.
	var burst_next := 0.0
	var burst_left := 0.0
	## A mirror's burst state from the snapshot (see burst_state; -1: none sent).
	var burst_flag := -1.0
	## Spirit: seconds since its player last steered it (see SPIRIT_IDLE).
	var quiet := 0.0
	## Rivals this head's trail has cut off this round.
	var cuts := 0

	func in_gap() -> bool:
		return gap_flag or dist < gap_end

class Stroke:
	var slot := 0
	var no := 0
	var width := 5.0
	var pts := PackedVector2Array()
	var ticks := PackedInt32Array()
	var closed := false
	## Laid by a spirit (drawn dashed and pale).
	var spirit := false
	## Points the host has sent.
	var sent := 0

class OrbRec:
	var id := 0
	var kind := 0
	var pos := Vector2.ZERO
	var born := 0

var arena: SwerveArena
var gw := 0
var gh := 0
var occ := PackedByteArray()
var stamp := PackedInt32Array()
var _base := PackedByteArray()
var heads: Array[Head] = []
var strokes: Array[Stroke] = []
var orbs: Array[OrbRec] = []
var events: Array = []
var tick := 0
var pace := 1.0
var duel := false
var started := 0
var rng := RandomNumberGenerator.new()
var orbs_on := true
var spirits_on := true
var _orb_next := 0.0
var _orb_id := 0
## Crashes in the order they happened: [slot, tick].
var crash_log: Array = []

func time() -> float:
	return tick * DT

# --- Setup ---------------------------------------------------------------------------------

## A new round on `a` with one head per slot in `slots` (slot i starts on spawn i).
func start(a: SwerveArena, slots: Array, seed := 0) -> void:
	arena = a
	rng.seed = seed if seed != 0 else randi()
	_build_grid()
	heads.clear()
	strokes.clear()
	orbs.clear()
	events.clear()
	crash_log.clear()
	tick = 0
	pace = 1.0
	duel = false
	for i in range(slots.size()):
		var h := Head.new()
		h.slot = int(slots[i])
		var sp: Array = a.spawns[i % a.spawns.size()]
		h.pos = sp[0]
		h.ang = float(sp[1])
		h.gap_at = rng.randf_range(GAP_FIRST.x, GAP_FIRST.y)
		heads.append(h)
	started = heads.size()
	_orb_next = ORB_FIRST

func _build_grid() -> void:
	gw = int(ceil(arena.size.x / CELL))
	gh = int(ceil(arena.size.y / CELL))
	var out := PackedByteArray()
	out.resize(gw)
	out.fill(OUT)
	_base = PackedByteArray()
	var c := arena.size * 0.5
	for y in range(gh):
		var py := (y + 0.5) * CELL
		# Every shape is convex and symmetric: one inside span per row.
		var span := _row_span(py, c.x)
		if span < 0:
			_base.append_array(out)
			continue
		var x0 := clampi(int(floor((c.x - span) / CELL + 0.5)), 0, gw)
		var x1 := clampi(int(ceil((c.x + span) / CELL - 0.5)), x0, gw)
		var row := out.duplicate()
		var inner := PackedByteArray()
		inner.resize(x1 - x0)
		inner.fill(0)
		_base.append_array(row.slice(0, x0))
		_base.append_array(inner)
		_base.append_array(row.slice(x1))
	for o: Array in arena.obstacles:
		var r := float(o[2]) + (float(o[3]) if int(o[0]) == SwerveArena.Ob.BAR else 0.0)
		var cc: Vector2 = o[1]
		for y in range(maxi(0, int((cc.y - r) / CELL) - 1), mini(gh, int((cc.y + r) / CELL) + 2)):
			for x in range(maxi(0, int((cc.x - r) / CELL) - 1), mini(gw, int((cc.x + r) / CELL) + 2)):
				var p := Vector2((x + 0.5) * CELL, (y + 0.5) * CELL)
				if SwerveArena._ob_dist(o, p) <= 0.0:
					_base[y * gw + x] = OBST
	occ = _base.duplicate()
	stamp = PackedInt32Array()
	stamp.resize(gw * gh)

## Half the inside width of the row at y (negative: none).
func _row_span(y: float, cx: float) -> float:
	if not arena.inside(Vector2(cx, y)):
		return -1.0
	var lo := 0.0
	var hi := cx + 2.0
	for _i in range(20):
		var mid := (lo + hi) * 0.5
		if arena.inside(Vector2(cx + mid, y)):
			lo = mid
		else:
			hi = mid
	return lo

# --- Queries -------------------------------------------------------------------------------

func head(slot: int) -> Head:
	for h in heads:
		if h.slot == slot:
			return h
	return null

func alive_count() -> int:
	var n := 0
	for h in heads:
		if h.alive:
			n += 1
	return n

func over() -> bool:
	var a := alive_count()
	return a == 0 or (a <= 1 and started >= 2)

static func width_of(h: Head) -> float:
	var thin := h.fx.has(Orb.THIN)
	var fat := h.fx.has(Orb.RIVAL_FAT)
	if thin and fat:
		return WIDTH
	return THIN_W if thin else (FAT_W if fat else WIDTH)

## True during the brief telegraph warning before RIVAL_REVERSE inverts steering.
static func reverse_telegraphing(h: Head) -> bool:
	return float(h.fx.get(Orb.RIVAL_REVERSE, 0.0)) > ORB_TIME[Orb.RIVAL_REVERSE]

## True when RIVAL_REVERSE is actively inverting steering (after the telegraph).
static func reverse_active(h: Head) -> bool:
	var rem := float(h.fx.get(Orb.RIVAL_REVERSE, 0.0))
	return rem > 0.0 and rem <= ORB_TIME[Orb.RIVAL_REVERSE]

func speed_of(h: Head) -> float:
	if h.sp >= 0.0:
		return h.sp
	var m := pace
	if h.fx.has(Orb.BOOST) or h.fx.has(Orb.RIVAL_FAST):
		m *= BOOST_MUL
	if h.fx.has(Orb.SLOW):
		m *= SLOW_MUL
	return SPEED * m

## Cell content at a world point (OUT past the edge of the grid).
func cell_at(p: Vector2) -> int:
	var x := int(floor(p.x / CELL))
	var y := int(floor(p.y / CELL))
	if x < 0 or y < 0 or x >= gw or y >= gh:
		return OUT
	return occ[y * gw + x]

const PROBE_ANGLES := [0.0, 0.55, -0.55, 1.1, -1.1]
const PROBE_ANGLES_FAT := [0.0, 0.37, -0.37, 0.73, -0.73, 1.1, -1.1]

## Collision radius of a head with trail width `w` (shared by probe() and SwerveView).
static func hit_radius(w: float) -> float:
	return w * 0.5 + 0.8

## What a head with this width would hit at p heading `ang`: 0 nothing, a
## slot + 1, OUT or OBST. Its own trail laid after `own_after` is skipped
## (the neck behind it); `ghost` passes trails, `wrap` passes the edge.
func probe(slot: int, p: Vector2, ang: float, w: float, own_after: int, ghost := false, wrap := false) -> int:
	var r := hit_radius(w)
	var angles: Array = PROBE_ANGLES_FAT if w > WIDTH else PROBE_ANGLES
	for a: float in angles:
		var q := p + Vector2.from_angle(ang + a) * r
		var x := int(floor(q.x / CELL))
		var y := int(floor(q.y / CELL))
		var v := OUT
		var i := -1
		if x >= 0 and y >= 0 and x < gw and y < gh:
			i = y * gw + x
			v = occ[i]
		if v == 0:
			continue
		if v == OUT:
			if wrap:
				continue
			return OUT
		if v == OBST:
			return OBST
		if ghost:
			continue
		if v == slot + 1 and stamp[i] > own_after:
			continue
		return v
	return 0

## A head's free run along a straight line (bots, tests), up to max_d.
func ray(slot: int, p: Vector2, dir: Vector2, max_d: float, own_after: int) -> float:
	var d := 0.0
	while d < max_d:
		d += 4.0
		var v := cell_at(p + dir * d)
		if v == 0:
			continue
		if v >= OUT or v != slot + 1:
			return d
		var x := int(floor((p.x + dir.x * d) / CELL))
		var y := int(floor((p.y + dir.y * d) / CELL))
		if stamp[y * gw + x] <= own_after:
			return d
	return max_d

func own_grace(h: Head) -> int:
	var step := maxf(0.5, speed_of(h) * DT)
	return int(ceil((width_of(h) * 1.2 + 4.0) / step)) + 2

# --- Tick ----------------------------------------------------------------------------------

## One tick. `turns`: slot -> -1..1 (left negative), missing slots go straight.
func step(turns: Dictionary) -> void:
	events.clear()
	tick += 1
	var t := time()
	if t > RAMP_AFTER:
		pace = minf(RAMP_MAX, pace + RAMP_RATE * DT)
	if duel:
		pace = minf(RAMP_MAX, pace + DUEL_RAMP * DT)
	var moved: Array = []   # [head, positions to stamp, width]
	var crashed: Array[Head] = []
	for h in heads:
		if not h.alive:
			continue
		_tick_fx(h)
		var tv := clampf(float(turns.get(h.slot, 0.0)), -1.0, 1.0)
		if reverse_active(h):
			tv = -tv
		h.turn = tv
		h.ang = wrapf(h.ang + tv * TURN * DT, -PI, PI)
		var w := width_of(h)
		var ghost := h.fx.has(Orb.GHOST)
		var wrap := h.fx.has(Orb.WRAP)
		var step_len := speed_of(h) * DT
		var n := maxi(1, int(ceil(step_len / maxf(1.0, w * 0.45))))
		var grace := tick - own_grace(h)
		var stamps := PackedVector2Array()
		var dir := Vector2.from_angle(h.ang)
		var hit := 0
		for k in range(n):
			var np := h.pos + dir * (step_len / n)
			if wrap and not arena.inside(np):
				np = _wrap_point(np, dir)
				_end_stroke(h)
				events.append([Ev.WRAP_JUMP, h.slot, 0, np])
			h.pos = np
			h.dist += step_len / n
			hit = probe(h.slot, h.pos, h.ang, w, grace, ghost, wrap)
			if hit != 0:
				break
			if not ghost and not h.in_gap():
				stamps.append(h.pos)
		if hit != 0:
			h.alive = false
			h.crash_tick = tick
			h.crash_by = hit - 1 if hit < OUT else (-2 if hit == OUT else -3)
			crashed.append(h)
			continue
		moved.append([h, stamps, w])
	# Stamp after everyone moved (fair head-on meetings).
	for m: Array in moved:
		var h: Head = m[0]
		for p: Vector2 in m[1]:
			_stamp(p, float(m[2]) * 0.5, h.slot)
		_gaps_and_strokes(h, float(m[2]))
		_callouts(h, float(m[2]))
	for h in crashed:
		_crash(h)
	if spirits_on:
		_spirits(turns)
	_orbs_tick(t)

func _tick_fx(h: Head) -> void:
	for k: int in h.fx.keys():
		h.fx[k] = float(h.fx[k]) - DT
		if float(h.fx[k]) <= 0.0:
			if k == Orb.GHOST and probe(h.slot, h.pos, h.ang, width_of(h), tick - own_grace(h)) != 0:
				# A ghost never ends inside a trail: it lasts until clear.
				h.fx[k] = 0.05
				continue
			h.fx.erase(k)

## Heads out on the same tick share a place.
func _crash(h: Head) -> void:
	h.place = alive_count() + 1
	crash_log.append([h.slot, tick])
	_end_stroke(h)
	# One point to everyone still going for each head that's out.
	for o in heads:
		if o.alive:
			o.points += 1
	events.append([Ev.CRASH, h.slot, h.crash_by, h.pos])
	if h.crash_by >= 0 and h.crash_by != h.slot:
		var c := head(h.crash_by)
		# A head-on meeting (both out this tick) is a draw, not a cut-off.
		if c != null and c.crash_tick != tick:
			c.points += CUT_BONUS
			c.cuts += 1
			events.append([Ev.CUT, c.slot, h.slot, h.pos])
	if not duel and started >= 3 and alive_count() == 2:
		duel = true
		events.append([Ev.DUEL, -1, 0, h.pos])
	if alive_count() == 1:
		for o in heads:
			if o.alive:
				o.place = 1

## Spirits: move, charge, and lay their short walls.
func _spirits(turns: Dictionary) -> void:
	for h in heads:
		if h.alive or h.gone or h.crash_tick < 0:
			continue
		if not h.spirit:
			if (tick - h.crash_tick) * DT >= SPIRIT_AFTER:
				h.spirit = true
				h.burst_next = BURST_FIRST
				h.burst_left = 0.0
				h.quiet = SPIRIT_IDLE
				h.fx.clear()
				events.append([Ev.SPIRIT, h.slot, 0, h.pos])
			continue
		var tv := clampf(float(turns.get(h.slot, 0.0)), -1.0, 1.0)
		h.turn = tv
		h.quiet = 0.0 if tv != 0.0 else h.quiet + DT
		var steered := h.quiet < SPIRIT_IDLE
		h.ang = wrapf(h.ang + tv * TURN * DT, -PI, PI)
		var dir := Vector2.from_angle(h.ang)
		var step_len := SPEED * pace * SPIRIT_MUL * DT
		var np := h.pos + dir * step_len
		if not arena.inside(np):
			np = _wrap_point(np, dir)
			_end_stroke(h)
		var laying := h.burst_left > 0.0
		if laying:
			h.burst_left -= DT
			var safe := steered and _spirit_safe(np)
			if safe:
				var n := maxi(1, int(ceil(step_len / (WIDTH * 0.45))))
				for k in range(n):
					var q := h.pos.lerp(np, float(k + 1) / n)
					if h.pos.distance_to(np) < step_len * 2.0:
						_stamp(q, WIDTH * 0.5, h.slot)
			h.pos = np
			h.dist += step_len
			if safe:
				if h.stroke == null:
					_new_stroke(h, WIDTH)
					h.stroke.spirit = true
				elif tick % TRAIL_EVERY == 0:
					_point(h)
			else:
				_end_stroke(h)
			if h.burst_left <= 0.0:
				_end_stroke(h)
		else:
			h.pos = np
			h.dist += step_len
			if steered:
				h.burst_next -= DT
			if h.burst_next <= 0.0:
				h.burst_left = BURST_LEN
				h.burst_next = BURST_EVERY
				events.append([Ev.BURST, h.slot, 0, h.pos])

func _spirit_safe(p: Vector2) -> bool:
	for o in heads:
		if o.alive and o.pos.distance_to(p) < BURST_SAFE:
			return false
	var v := cell_at(p)
	return v != OBST and v != OUT

## Spirit charge for the view: 0..1 until the burst, 1.5 while laying, and
## 2 + the charge while idle (nobody steering it: no charge, no wall).
func burst_state(h: Head) -> float:
	if h.burst_flag >= 0.0:
		return h.burst_flag
	if not h.spirit:
		return 0.0
	var charge := clampf(1.0 - h.burst_next / BURST_EVERY, 0.0, 1.0)
	if h.quiet >= SPIRIT_IDLE:
		return 2.0 + charge
	if h.burst_left > 0.0:
		return 1.5
	return charge

static func spirit_idle(state: float) -> bool:
	return state >= 2.0

func _stamp(p: Vector2, r: float, slot: int, at := -1) -> void:
	if at < 0:
		at = tick
	var rr := r + CELL * 0.35
	var x0 := maxi(0, int(floor((p.x - rr) / CELL)))
	var x1 := mini(gw - 1, int(floor((p.x + rr) / CELL)))
	var y0 := maxi(0, int(floor((p.y - rr) / CELL)))
	var y1 := mini(gh - 1, int(floor((p.y + rr) / CELL)))
	var v := slot + 1
	for y in range(y0, y1 + 1):
		var cy := (y + 0.5) * CELL - p.y
		for x in range(x0, x1 + 1):
			var cx := (x + 0.5) * CELL - p.x
			if cx * cx + cy * cy > rr * rr:
				continue
			var i := y * gw + x
			var o := occ[i]
			if o == 0 or o == v:
				occ[i] = v
				stamp[i] = at

## The other end of the chord through p along dir: where a head going out
## of the edge comes back in.
func _wrap_point(p: Vector2, dir: Vector2) -> Vector2:
	var t := 2.0
	var max_t := arena.size.length() + 10.0
	# Back into the arena, then across it to the far edge.
	while t < max_t and not arena.inside(p - dir * t):
		t += 2.0
	while t < max_t and arena.inside(p - dir * t):
		t += 2.0
	return p - dir * (t - 4.0)

func _gaps_and_strokes(h: Head, w: float) -> void:
	var ghost := h.fx.has(Orb.GHOST)
	if h.in_gap() or ghost:
		if h.stroke != null:
			_end_stroke(h)
	else:
		if h.dist >= h.gap_at and h.gap_end < h.gap_at:
			# A gap opens here.
			h.gap_end = h.dist + GAP_BASE + w * 2.0
			h.gap_at = h.gap_end + rng.randf_range(GAP_EVERY.x, GAP_EVERY.y)
			h.gaps += 1
			_point(h)
			_end_stroke(h)
			events.append([Ev.GAP, h.slot, 0, h.pos])
			return
		if h.stroke != null and absf(h.stroke.width - w) > 0.01:
			_point(h)
			_end_stroke(h)
		if h.stroke == null:
			_new_stroke(h, w)
		elif tick % TRAIL_EVERY == 0:
			_point(h)

func _new_stroke(h: Head, w: float) -> void:
	var s := Stroke.new()
	s.slot = h.slot
	s.no = h.stroke_no
	h.stroke_no += 1
	s.width = w
	h.stroke = s
	strokes.append(s)
	_point(h)

func _point(h: Head) -> void:
	if h.stroke == null:
		return
	var s := h.stroke
	if not s.ticks.is_empty() and s.ticks[s.ticks.size() - 1] == tick:
		return
	s.pts.append(h.pos)
	s.ticks.append(tick)

func _end_stroke(h: Head) -> void:
	if h.stroke == null:
		return
	_point(h)
	h.stroke.closed = true
	h.stroke = null

## Near misses (a trail just beside the head) and squeezes (trails both
## sides at once: through a gap or down a corridor).
func _callouts(h: Head, w: float) -> void:
	h.near_cool -= DT
	h.squeeze_cool -= DT
	if h.fx.has(Orb.GHOST):
		return
	var grace := tick - own_grace(h) - 20
	var side := w * 0.5 + 7.0
	var left := _foreign(h, h.pos + Vector2.from_angle(h.ang - PI * 0.5) * side, grace)
	var right := _foreign(h, h.pos + Vector2.from_angle(h.ang + PI * 0.5) * side, grace)
	if left and right and h.squeeze_cool <= 0.0:
		h.squeeze_cool = CALL_COOL * 1.5
		h.near_cool = CALL_COOL
		events.append([Ev.SQUEEZE, h.slot, 0, h.pos])
		return
	if h.near_cool <= 0.0:
		var ahead := h.pos + Vector2.from_angle(h.ang) * (w * 0.5 + 6.0)
		if _foreign(h, ahead, grace) or ((left or right) and absf(h.turn) > 0.5):
			h.near_cool = CALL_COOL
			events.append([Ev.NEAR, h.slot, 0, h.pos])

func _foreign(h: Head, p: Vector2, own_after: int) -> bool:
	var x := int(floor(p.x / CELL))
	var y := int(floor(p.y / CELL))
	if x < 0 or y < 0 or x >= gw or y >= gh:
		return true
	var i := y * gw + x
	var v := occ[i]
	if v == 0:
		return false
	if v == h.slot + 1:
		return stamp[i] <= own_after
	return true

# --- Orbs ----------------------------------------------------------------------------------

func _orbs_tick(t: float) -> void:
	var keep: Array[OrbRec] = []
	for o in orbs:
		if (tick - o.born) * DT > ORB_LIFE:
			events.append([Ev.ORB_GONE, -1, o.id, o.pos])
			continue
		var taker: Head = null
		for h in heads:
			if h.alive and h.pos.distance_to(o.pos) <= ORB_R + width_of(h) * 0.5:
				taker = h
				break
		if taker != null:
			_take(taker, o)
			continue
		keep.append(o)
	orbs = keep
	if not orbs_on:
		return
	if t >= _orb_next and orbs.size() < 2 + started / 3:
		_orb_next = t + rng.randf_range(ORB_EVERY.x, ORB_EVERY.y)
		_spawn_orb()

func _spawn_orb() -> void:
	var weights: Array = ORB_WEIGHT.duplicate()
	if started <= 2:
		weights[Orb.RIVAL_REVERSE] = REVERSE_DUEL_WEIGHT
	var total := 0
	for wgt: int in weights:
		total += wgt
	var pick := rng.randi() % total
	var kind := 0
	for k in range(weights.size()):
		pick -= int(weights[k])
		if pick < 0:
			kind = k
			break
	# A wipe early on would undo nothing: not before 8 s.
	if kind == Orb.WIPE and time() < 8.0:
		kind = Orb.BOOST
	for _try in range(40):
		var p := Vector2(rng.randf_range(30.0, arena.size.x - 30.0), rng.randf_range(30.0, arena.size.y - 30.0))
		if arena.solid(p, 26.0) or arena.edge_room(p) < 30.0 or not _clear(p, 20.0):
			continue
		var near := false
		for h in heads:
			if h.alive and h.pos.distance_to(p) < 70.0:
				near = true
		for o in orbs:
			if o.pos.distance_to(p) < 80.0:
				near = true
		if near:
			continue
		var o := OrbRec.new()
		_orb_id += 1
		o.id = _orb_id
		o.kind = kind
		o.pos = p
		o.born = tick
		orbs.append(o)
		events.append([Ev.ORB_SPAWN, kind, o.id, p])
		return

## No trail or wall within r of p.
func _clear(p: Vector2, r: float) -> bool:
	for gx in range(-2, 3):
		for gy in range(-2, 3):
			if cell_at(p + Vector2(gx, gy) * (r * 0.5)) != 0:
				return false
	return true

func _take(h: Head, o: OrbRec) -> void:
	events.append([Ev.ORB_TAKE, h.slot, o.kind, o.pos, o.id])
	match int(ORB_FOR[o.kind]):
		0:
			h.fx[o.kind] = ORB_TIME[o.kind]
		1:
			var dur: float = ORB_TIME[o.kind] + (REVERSE_TELEGRAPH if o.kind == Orb.RIVAL_REVERSE else 0.0)
			for r in heads:
				if r != h and r.alive:
					r.fx[o.kind] = dur
		2:
			wipe()

## Every trail goes (the WIPE orb).
func wipe() -> void:
	occ = _base.duplicate()
	for h in heads:
		if h.stroke != null:
			h.stroke.closed = true
			h.stroke = null
	strokes.clear()
	_mirror.clear()
	events.append([Ev.WIPE, -1, 0, Vector2.ZERO])

## Tests: place an orb.
func put_orb(kind: int, p: Vector2) -> OrbRec:
	var o := OrbRec.new()
	_orb_id += 1
	o.id = _orb_id
	o.kind = kind
	o.pos = p
	o.born = tick
	orbs.append(o)
	return o

# --- Mirror ----------------------------------------------------------------------------------
# Every peer (the host too, through its loopback) keeps a mirror of the
# round built only from the host's messages: the view draws it, and a bot
# on a client (tests) steers by its grid. A mirror is never stepped.

var _mirror := {}

func mirror_start(a: SwerveArena, n: int) -> void:
	var slots: Array = []
	for i in range(n):
		slots.append(i)
	start(a, slots, 1)
	orbs_on = false
	_mirror.clear()

## One SW_TRAIL piece: [slot, stroke, from, pts, ticks, width, closed, spirit].
func apply_piece(pc: Array) -> void:
	if pc.size() < 7 or not (pc[3] is PackedVector2Array) or not (pc[4] is PackedInt32Array):
		return
	var slot := int(pc[0])
	var key := slot * 65536 + int(pc[1])
	var s: Stroke = _mirror.get(key)
	if s == null:
		s = Stroke.new()
		s.slot = slot
		s.no = int(pc[1])
		s.width = clampf(float(pc[5]), 1.0, 20.0)
		s.spirit = pc.size() > 7 and bool(pc[7])
		_mirror[key] = s
		strokes.append(s)
	var pts: PackedVector2Array = pc[3]
	var ticks: PackedInt32Array = pc[4]
	var from := int(pc[2])
	for i in range(mini(pts.size(), ticks.size())):
		if from + i < s.pts.size():
			continue
		var p := pts[i]
		if not p.is_finite():
			continue
		if not s.pts.is_empty():
			_stamp_seg(s.pts[s.pts.size() - 1], p, s.width * 0.5, slot, ticks[i])
		else:
			_stamp(p, s.width * 0.5, slot, ticks[i])
		s.pts.append(p)
		s.ticks.append(ticks[i])
		tick = maxi(tick, ticks[i])
	s.closed = bool(pc[6])

func _stamp_seg(a: Vector2, b: Vector2, r: float, slot: int, at: int) -> void:
	var d := a.distance_to(b)
	var n := maxi(1, int(ceil(d / maxf(0.8, r * 0.8))))
	if d > 60.0:
		n = 1  # a jump (wrap): no line across the arena
	for k in range(1, n + 1):
		_stamp(a.lerp(b, float(k) / n), r, slot, at)

## One SW_SNAP row (SwerveServer.head_row).
func apply_row(row: Array) -> Head:
	var slot := int(row[0])
	var h := head(slot)
	if h == null:
		h = Head.new()
		h.slot = slot
		heads.append(h)
	h.pos = row[1]
	h.ang = float(row[2])
	h.sp = float(row[3])
	h.turn = float(row[4])
	var flags := int(row[6])
	h.alive = flags & 1 != 0
	h.gap_flag = flags & 2 != 0
	h.spirit = flags & 32 != 0
	h.burst_flag = maxf(0.0, float(row[9])) if row.size() > 9 else -1.0
	h.fx.clear()
	var fx: PackedFloat32Array = row[8]
	for k in range(fx.size()):
		if fx[k] > 0.0:
			h.fx[k] = fx[k]
	return h

func mirror_orb(id: int, kind: int, p: Vector2) -> void:
	for o in orbs:
		if o.id == id:
			return
	var o := OrbRec.new()
	o.id = id
	o.kind = clampi(kind, 0, Orb.size() - 1)
	o.pos = p
	o.born = tick
	orbs.append(o)

func remove_orb(id: int) -> void:
	for i in range(orbs.size()):
		if orbs[i].id == id:
			orbs.remove_at(i)
			return

## A mirror stroke by slot and number (null: none yet).
func mirror_stroke(slot: int, no: int) -> Stroke:
	return _mirror.get(slot * 65536 + no)
