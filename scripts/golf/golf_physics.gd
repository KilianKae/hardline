class_name GolfPhysics
extends RefCounted
## Puttline's ball physics: a fixed-step 2D disc sim against a GolfHole, run
## by the host for every ball (and by the bots, for one ball, to try shots).
## No engine physics, no randomness: the same state, hole and clock give the
## same roll.
##
## Built the way Dropline's MarblePhysics is (scripts/marble/): fixed steps,
## substeps sized to the speed so a fast ball never tunnels through a thin
## rail, moving pieces (pinwheels, tide gates) that hand their surface
## velocity to whatever they hit, and equal-mass ball knocks that swap the
## normal parts of the velocities. Dropline's own code works on 3D boxes, so
## it is not called from here; the knock formula is the same one without
## Dropline's minimum kick (resting golf balls must stay put when they touch).
##
## Rolling: a constant deceleration plus a share of the speed (felt), much
## more in sand. Slopes pull with a constant acceleration; a ball rests on a
## slope only where friction can hold it. Height (z) exists for jumps and the
## loop only: rails still stop an airborne ball, nothing else touches it.

const DT := 1.0 / 120.0
const R := 10.0
const CUP_R := 17.0
## Felt: constant deceleration (u/s²) and share of speed lost per second.
const ROLL_A := 180.0
const ROLL_B := 0.55
const SAND_A := 950.0
const SAND_B := 2.8
const STOP_V := 8.0
const MAX_V := 1500.0
## Power 0..1 maps linearly onto the distance a putt rolls on flat felt.
const DIST_MIN := 22.0
const DIST_MAX := 1250.0
## Rails: restitution of the normal part, share of the tangential part kept.
const WALL_E := 0.76
const WALL_T := 0.95
const BLOCKER_E := 0.5
## Bumper posts kick back harder than they were hit, plus this much.
const BUMPER_KICK := 170.0
const BALL_E := 0.9
## The cup: a well that pulls a ball over it towards the centre; slower
## than SINK_V near the centre drops in, faster rattles over the rim.
const CUP_PULL := 2400.0
const SINK_V := 300.0
const SINK_CORE := 0.58
const RIM_DAMP := 0.8
const AIR_G := 1500.0
## Crossing a kicker faster than this (along its launch direction) jumps.
const JUMP_MIN := 240.0
const JUMP_K := 0.45
const LAND_KEEP := 0.88
## Least entry speed that makes it round the loop.
const LOOP_V := 500.0
const LOOP_LANE := 30.0
const TUNNEL_MOUTH := 17.0
const TUNNEL_MIN_V := 230.0
const WATER_WAIT := 1.1
## A ball that has rolled this long without resting is stopped (stuck).
const MAX_ROLL := 18.0
const WALL_EVENT_V := 80.0

enum State { REST, ROLL, AIR, TUNNEL, LOOP, SUNK, WATER, OUT }

## Event kinds: [kind, ball id, arg, pos] (GolfSim adds them per step).
enum Ev { SHOT, WALL, KNOCK, SINK, LIP, SPLASH, SAND, TUNNEL_IN, TUNNEL_OUT, LOOP, LOOP_FAIL,
	JUMP, LAND, OUT, BLOCKER, BUMPER, RESET, TIMEOUT }

static var _speed_table := PackedFloat32Array()

class Ball:
	var id := 0
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var z := 0.0
	var vz := 0.0
	var state := State.REST
	var strokes := 0
	## Where it last came to rest (a splash puts it back here).
	var last_rest := Vector2.ZERO
	## Moving from its own putt (a splash costs a stroke) rather than a knock.
	var own_shot := false
	var wait := 0.0
	var penalty := 0
	var in_cup := false
	var cup_near := 999.0
	var rattled := false
	var in_sand := false
	## Tunnel or loop being ridden, progress (units / radians), direction, speed.
	var link := -1
	var link_s := 0.0
	var link_dir := 1
	var link_v := 0.0
	var link_ok := false
	var link_peak := 0.0
	var link_back := false
	var wall_cd := 0.0
	var rolled := 0.0

	func copy() -> Ball:
		var b := Ball.new()
		b.id = id
		b.pos = pos
		b.vel = vel
		b.z = z
		b.vz = vz
		b.state = state
		b.strokes = strokes
		b.last_rest = last_rest
		b.own_shot = own_shot
		b.wait = wait
		b.penalty = penalty
		b.in_cup = in_cup
		b.cup_near = cup_near
		b.rattled = rattled
		b.in_sand = in_sand
		b.link = link
		b.link_s = link_s
		b.link_dir = link_dir
		b.link_v = link_v
		b.link_ok = link_ok
		b.link_peak = link_peak
		b.link_back = link_back
		b.rolled = rolled
		return b

	## Knocks and is knocked by other balls.
	func solid() -> bool:
		return (state == State.REST or state == State.ROLL or state == State.AIR) and z < 6.0

	func moving() -> bool:
		return state == State.ROLL or state == State.AIR or state == State.TUNNEL or state == State.LOOP or state == State.WATER

	func done() -> bool:
		return state == State.SUNK or state == State.OUT

## Launch speed for a putt of `power` (0..1): the speed that rolls
## DIST_MIN + power * (DIST_MAX - DIST_MIN) on flat felt.
## Built up front (static init): the course judge calls this from a worker
## thread while bots call it here, so it must never be filled lazily.
static func _static_init() -> void:
	_build_table()

static func shot_speed(power: float) -> float:
	if _speed_table.is_empty():
		_build_table()
	var x := clampf(power, 0.0, 1.0) * (_speed_table.size() - 1)
	var i := mini(int(x), _speed_table.size() - 2)
	return lerpf(_speed_table[i], _speed_table[i + 1], x - i)

## Inverse of shot_speed's distance: the power that rolls `dist` on the flat.
static func power_for(dist: float) -> float:
	return clampf((dist - DIST_MIN) / (DIST_MAX - DIST_MIN), 0.0, 1.0)

## How far a ball starting at speed v rolls on flat felt (dv/dt = -A - B v).
static func roll_distance(v: float, a := ROLL_A, b := ROLL_B) -> float:
	return v / b - a / (b * b) * log(1.0 + b * v / a)

static func _build_table() -> void:
	_speed_table.resize(101)
	for i in range(101):
		var want := DIST_MIN + (DIST_MAX - DIST_MIN) * i / 100.0
		var lo := 0.0
		var hi := MAX_V
		for _k in range(40):
			var mid := (lo + hi) * 0.5
			if roll_distance(mid) < want:
				lo = mid
			else:
				hi = mid
		_speed_table[i] = (lo + hi) * 0.5

## Puts a putt on a resting ball.
static func shoot(b: Ball, angle: float, power: float) -> void:
	b.vel = Vector2.from_angle(angle) * shot_speed(power)
	b.state = State.ROLL
	b.strokes += 1
	b.own_shot = true
	b.last_rest = b.pos
	b.rolled = 0.0
	b.in_cup = false
	b.rattled = false
	b.cup_near = 999.0

## One step of one ball (no other balls: GolfSim knocks pairs). Appends
## [kind, id, arg, pos] events to `ev`.
static func step_ball(b: Ball, hole: GolfHole, t: float, dt: float, ev: Array) -> void:
	b.wall_cd = maxf(0.0, b.wall_cd - dt)
	match b.state:
		State.SUNK, State.OUT:
			return
		State.REST:
			# Pinwheels and gates still shove a resting ball.
			if _blockers_touch(b, hole, t):
				b.state = State.ROLL
				_collide(b, hole, t, ev)
			return
		State.WATER:
			b.wait -= dt
			return
		State.TUNNEL:
			_ride_tunnel(b, hole, dt, ev)
			return
		State.LOOP:
			_ride_loop(b, hole, dt, ev)
			return
	b.rolled += dt
	var prev := b.pos
	if b.state == State.AIR:
		b.vz -= AIR_G * dt
		b.z += b.vz * dt
		if b.z <= 0.0:
			b.z = 0.0
			if b.vz < -200.0:
				b.vz = -b.vz * 0.28
				b.z = 0.01
				ev.append([Ev.LAND, b.id, int(b.vel.length()), b.pos])
			else:
				b.vz = 0.0
				b.state = State.ROLL
			b.vel *= LAND_KEEP
	else:
		_roll_forces(b, hole, dt)
	if b.vel.length_squared() > MAX_V * MAX_V:
		b.vel = b.vel.normalized() * MAX_V
	var travel := b.vel.length() * dt
	var n := clampi(ceili(travel / (R * 0.5)), 1, 8)
	var sub := dt / n
	for k in range(n):
		b.pos += b.vel * sub
		_collide(b, hole, t + sub * (k + 1), ev)
	if b.state != State.ROLL:
		return
	_after_move(b, hole, prev, ev)

static func _roll_forces(b: Ball, hole: GolfHole, dt: float) -> void:
	var sand := hole.in_sand(b.pos)
	var a := SAND_A if sand else ROLL_A
	var k := SAND_B if sand else ROLL_B
	var slope := hole.slope_at(b.pos)
	var sp := b.vel.length()
	if sp > 0.0001:
		var dec := (a + k * sp) * dt
		if dec >= sp:
			b.vel = Vector2.ZERO
		else:
			b.vel -= b.vel * (dec / sp)
	var sl := slope.length()
	if sl > 0.0:
		if b.vel.length() < STOP_V * 2.0 and sl <= a * 0.92:
			pass  # friction holds it
		else:
			b.vel += slope * dt
	# The cup's well.
	var d := hole.cup - b.pos
	var dist := d.length()
	if dist < CUP_R and dist > 0.01:
		b.vel += d / dist * CUP_PULL * dt

static func _after_move(b: Ball, hole: GolfHole, prev: Vector2, ev: Array) -> void:
	# Water and the edge of the world.
	if hole.in_water(b.pos) or not hole.on_green(b.pos):
		_splash(b, ev)
		return
	var sand := hole.in_sand(b.pos)
	if sand and not b.in_sand and b.vel.length() > 60.0:
		ev.append([Ev.SAND, b.id, 0, b.pos])
	b.in_sand = sand
	# The cup.
	var to_cup := hole.cup - b.pos
	var dist := to_cup.length()
	var sp := b.vel.length()
	if dist < CUP_R:
		b.in_cup = true
		b.cup_near = minf(b.cup_near, dist)
		if dist < CUP_R * SINK_CORE:
			if sp < SINK_V:
				_sink(b, hole, ev)
				return
			if not b.rattled:
				b.rattled = true
				b.vel *= RIM_DAMP
		if sp < STOP_V * 3.0:
			_sink(b, hole, ev)
			return
	elif b.in_cup:
		b.in_cup = false
		b.rattled = false
		if b.cup_near < CUP_R * 0.9:
			ev.append([Ev.LIP, b.id, int(sp), b.pos])
		b.cup_near = 999.0
	# Kickers.
	for i in range(hole.jumps.size()):
		var j: Array = hole.jumps[i]
		var a: Vector2 = j[0]
		var e: Vector2 = j[1]
		var dir: Vector2 = j[2]
		var s0 := (prev - a).dot(dir)
		var s1 := (b.pos - a).dot(dir)
		if s0 < 0.0 and s1 >= 0.0:
			var along := e - a
			var u := (b.pos - a).dot(along) / along.length_squared()
			var fwd := b.vel.dot(dir)
			if u >= -0.05 and u <= 1.05 and fwd > JUMP_MIN:
				b.state = State.AIR
				b.vz = fwd * JUMP_K
				b.z = 0.5
				ev.append([Ev.JUMP, b.id, int(fwd), b.pos])
				return
	# Tunnel mouths.
	for i in range(hole.tunnels.size()):
		var tn: GolfHole.Tunnel = hole.tunnels[i]
		for end in range(2):
			var m := tn.mouth(end)
			if b.pos.distance_to(m) < TUNNEL_MOUTH and b.vel.dot(tn.into(end)) > 0.0:
				b.state = State.TUNNEL
				b.link = i
				b.link_dir = 1 if end == 0 else -1
				b.link_s = 0.0
				b.link_v = maxf(sp, TUNNEL_MIN_V)
				b.pos = m
				ev.append([Ev.TUNNEL_IN, b.id, i, m])
				return
	# Loop entries.
	for i in range(hole.loops.size()):
		var lp: GolfHole.Loop = hole.loops[i]
		var s0 := (prev - lp.at).dot(lp.dir)
		var s1 := (b.pos - lp.at).dot(lp.dir)
		if s0 < 0.0 and s1 >= 0.0 and absf((b.pos - lp.at).dot(lp.side())) < LOOP_LANE:
			var fwd := b.vel.dot(lp.dir)
			if fwd > 0.0:
				b.state = State.LOOP
				b.link = i
				b.link_s = 0.0
				b.link_v = fwd
				b.link_ok = fwd >= LOOP_V
				b.link_back = false
				b.link_peak = TAU if b.link_ok else minf(PI * 0.75, acos(clampf(1.0 - fwd * fwd / (2.0 * lp.g() * lp.radius), -1.0, 1.0)))
				b.pos = lp.at
				b.z = 0.0
				return
	# Rest.
	sp = b.vel.length()
	if sp < STOP_V:
		var slope := hole.slope_at(b.pos)
		var a := SAND_A if b.in_sand else ROLL_A
		if slope.length() <= a * 0.92 or b.rolled > MAX_ROLL:
			_rest(b)
	elif b.rolled > MAX_ROLL:
		_rest(b)

static func _rest(b: Ball) -> void:
	b.vel = Vector2.ZERO
	b.state = State.REST
	b.last_rest = b.pos
	b.own_shot = false
	b.in_cup = false
	b.rattled = false

static func _sink(b: Ball, hole: GolfHole, ev: Array) -> void:
	# Knocked in by a rival before your first putt: that is still one stroke.
	b.strokes = maxi(b.strokes, 1)
	ev.append([Ev.SINK, b.id, b.strokes, b.pos])
	b.state = State.SUNK
	b.vel = Vector2.ZERO
	b.pos = hole.cup
	b.z = 0.0

## Into the water (or off the felt into the bay): back where it was putted from.
static func _splash(b: Ball, ev: Array) -> void:
	b.penalty = 1 if b.own_shot else 0
	b.state = State.WATER
	b.wait = WATER_WAIT
	b.vel = Vector2.ZERO
	ev.append([Ev.SPLASH, b.id, b.penalty, b.pos])

static func _ride_tunnel(b: Ball, hole: GolfHole, dt: float, ev: Array) -> void:
	var tn: GolfHole.Tunnel = hole.tunnels[b.link]
	b.link_v = maxf(TUNNEL_MIN_V, b.link_v - 90.0 * dt)
	b.link_s += b.link_v * dt
	if b.link_s >= tn.length:
		var end := 1 if b.link_dir > 0 else 0
		var out := -tn.into(end)
		b.pos = tn.mouth(end) + out * 2.0
		b.vel = out * b.link_v
		b.state = State.ROLL
		b.link = -1
		ev.append([Ev.TUNNEL_OUT, b.id, 0, b.pos])
		return
	b.pos = tn.at(b.link_s if b.link_dir > 0 else tn.length - b.link_s)

static func _ride_loop(b: Ball, hole: GolfHole, dt: float, ev: Array) -> void:
	var lp: GolfHole.Loop = hole.loops[b.link]
	var g := lp.g()
	var v2 := b.link_v * b.link_v - 2.0 * g * lp.radius * (1.0 - cos(b.link_s))
	var v := sqrt(maxf(v2, 0.0))
	if b.link_back:
		b.link_s -= maxf(v, 60.0) / lp.radius * dt
		if b.link_s <= 0.0:
			b.state = State.ROLL
			b.pos = lp.at - lp.dir * 2.0
			b.vel = -lp.dir * b.link_v * 0.3  # a gentle roll back: you retry from near the hoop
			b.z = 0.0
			b.link = -1
			ev.append([Ev.LOOP_FAIL, b.id, 0, b.pos])
			return
	else:
		b.link_s += maxf(v, 60.0) / lp.radius * dt
		if not b.link_ok and b.link_s >= b.link_peak:
			b.link_s = b.link_peak
			b.link_back = true
		elif b.link_ok and b.link_s >= TAU:
			b.state = State.ROLL
			b.pos = lp.at + lp.shift + lp.dir * 2.0
			b.vel = lp.dir * b.link_v * 0.92
			b.z = 0.0
			b.link = -1
			ev.append([Ev.LOOP, b.id, 0, b.pos])
			return
	b.pos = lp.ground(b.link_s)
	b.z = lp.height(b.link_s)

## Pushes the ball out of everything it overlaps and bounces it.
static func _collide(b: Ball, hole: GolfHole, t: float, ev: Array) -> void:
	var cell := hole.cell_of(b.pos)
	var near: PackedInt32Array = hole.grid.get(cell, PackedInt32Array())
	for i in near:
		var a := hole.seg_a[i]
		var e := hole.seg_b[i]
		var r := hole.seg_r[i]
		var c := _closest(a, e, b.pos)
		var d := b.pos - c
		var reach := R + r
		var dist2 := d.length_squared()
		if dist2 >= reach * reach:
			continue
		var dist := sqrt(dist2)
		var nrm := d / dist if dist > 0.0001 else Vector2.UP
		b.pos += nrm * (reach - dist)
		var vn := b.vel.dot(nrm)
		if vn < 0.0:
			var bump := hole.seg_bump[i] != 0
			var vt := b.vel - nrm * vn
			if bump:
				b.vel = vt - nrm * (vn - BUMPER_KICK)
				if b.wall_cd <= 0.0:
					ev.append([Ev.BUMPER, b.id, int(-vn), c])
					b.wall_cd = 0.06
			else:
				b.vel = vt * WALL_T - nrm * vn * WALL_E
				if -vn > WALL_EVENT_V and b.wall_cd <= 0.0:
					ev.append([Ev.WALL, b.id, int(-vn), c])
					b.wall_cd = 0.06
	for sp: GolfHole.Spinner in hole.spinners:
		if b.pos.distance_squared_to(sp.c) > (sp.length + R + sp.arm_r) * (sp.length + R + sp.arm_r):
			continue
		for k in range(sp.arms):
			var dir := Vector2.from_angle(sp.angle(t, k))
			_moving_hit(b, sp.c + dir * sp.hub_r, sp.c + dir * sp.length, sp.arm_r, sp.c, sp.speed, Vector2.ZERO, ev)
		_moving_hit(b, sp.c, sp.c, sp.hub_r, sp.c, sp.speed, Vector2.ZERO, ev)
	for mv: GolfHole.Mover in hole.movers:
		var off := mv.offset(t)
		_moving_hit(b, mv.a + off, mv.b + off, mv.radius, Vector2.ZERO, 0.0, mv.velocity(t), ev)

## A hit on a moving capsule: `spin` (rad/s about `pivot`) and `lin` give
## the surface's velocity where it touches.
static func _moving_hit(b: Ball, a: Vector2, e: Vector2, r: float, pivot: Vector2, spin: float, lin: Vector2, ev: Array) -> void:
	var c := _closest(a, e, b.pos)
	var d := b.pos - c
	var reach := R + r
	var dist2 := d.length_squared()
	if dist2 >= reach * reach:
		return
	var dist := sqrt(dist2)
	var nrm := d / dist if dist > 0.0001 else Vector2.UP
	b.pos += nrm * (reach - dist)
	var surf := lin
	if spin != 0.0:
		var arm := c - pivot
		surf = Vector2(-arm.y, arm.x) * spin
	var rel := b.vel - surf
	var vn := rel.dot(nrm)
	if vn < 0.0:
		rel -= nrm * (vn * (1.0 + BLOCKER_E))
		b.vel = rel + surf
		if b.state == State.REST:
			b.state = State.ROLL
		if b.wall_cd <= 0.0 and -vn > WALL_EVENT_V:
			ev.append([Ev.BLOCKER, b.id, int(-vn), c])
			b.wall_cd = 0.08
	# Always clear of the piece's sweep, even with no closing speed.
	var sn := surf.dot(nrm)
	if sn > b.vel.dot(nrm):
		b.vel += nrm * (sn - b.vel.dot(nrm))
		if b.state == State.REST:
			b.state = State.ROLL

static func _blockers_touch(b: Ball, hole: GolfHole, t: float) -> bool:
	for sp: GolfHole.Spinner in hole.spinners:
		var reach := sp.length + R + sp.arm_r
		if b.pos.distance_squared_to(sp.c) > reach * reach:
			continue
		for k in range(sp.arms):
			var dir := Vector2.from_angle(sp.angle(t, k))
			if _closest(sp.c, sp.c + dir * sp.length, b.pos).distance_to(b.pos) < R + sp.arm_r:
				return true
	for mv: GolfHole.Mover in hole.movers:
		var off := mv.offset(t)
		if _closest(mv.a + off, mv.b + off, b.pos).distance_to(b.pos) < R + mv.radius:
			return true
	return false

static func _closest(a: Vector2, e: Vector2, p: Vector2) -> Vector2:
	var ab := e - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return a
	return a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0)

## Two balls of equal mass bounce apart. Returns the closing speed (0: none).
## When `enabled` is false (Pure Golf / No-Collision mode), balls pass through each other.
static func knock(a: Ball, b: Ball, enabled := true) -> float:
	if not enabled or not a.solid() or not b.solid():
		return 0.0
	var d := b.pos - a.pos
	var reach := R * 2.0
	var dist2 := d.length_squared()
	if dist2 >= reach * reach:
		return 0.0
	var dist := sqrt(dist2)
	var n := d / dist if dist > 0.0001 else Vector2.RIGHT
	var overlap := reach - dist
	if a.state == State.REST and b.state != State.REST:
		b.pos += n * overlap
	elif b.state == State.REST and a.state != State.REST:
		a.pos -= n * overlap
	else:
		a.pos -= n * (overlap * 0.5)
		b.pos += n * (overlap * 0.5)
	var closing := (a.vel - b.vel).dot(n)
	if closing <= 0.0:
		return 0.0
	var j := closing * (1.0 + BALL_E) * 0.5
	a.vel -= n * j
	b.vel += n * j
	for x: Ball in [a, b]:
		if x.state == State.REST and x.vel.length() > STOP_V:
			x.state = State.ROLL
			x.rolled = 0.0
	return closing

## Score for a hole that was not finished: strokes + 2, at most limit + 1.
static func unfinished_score(strokes: int, limit: int) -> int:
	return mini(strokes + 2, limit + 1)
