class_name KeepSim
extends RefCounted
## Keepline's rules and physics: one round in a square courtyard with a keep
## in each corner. A keep is a heart (its player's life) behind three arcs of
## bricks; in front of them its player slides a ward (a curved paddle) along
## a quarter-circle track. Sparks (balls) bounce around, smash bricks, and a
## spark that reaches a heart knocks that keep out. Last keep standing wins.
##
## Pure and deterministic for a seed: the host runs it (KeepServer), the
## headless test drives it directly, clients only draw its snapshots.
## World units are pixels; the courtyard is SIZE x SIZE with seat 0 in the
## top-left corner and the others clockwise (y down).
##
## Rounds cannot stall: sparks speed up all round, a second spark joins at
## 25 s and a third at 55 s, from 80 s the keeps crumble a brick at a time,
## and from 95 s the wards shrink.

const SIZE := 1000.0
const SEATS := 4
const HEART_R := 34.0
## Heart centre: this far from the corner along the diagonal.
const HEART_OFF := 56.0
## Brick arcs around the corner: inner radius, outer radius, bricks.
const RINGS := [[96.0, 122.0, 3], [130.0, 156.0, 4], [164.0, 190.0, 6]]
const BRICK_GAP := 3.0
const WARD_R := 250.0
const WARD_T := 16.0
const WARD_LEN := 112.0
## Ward speed along its track (radians per second at full input).
const WARD_SPEED := 2.7
const BALL_R := 9.0
const BASE_SPEED := 420.0
const SPEED_RAMP := 0.008
const MAX_SPEED_MUL := 1.85
## A released (caught) spark leaves this much faster.
const RELEASE_BOOST := 1.18
## Max deflection off the ward's normal at its very end.
const DEFLECT := deg_to_rad(58.0)
const MULTI_AT := [25.0, 55.0]
const CRUMBLE_AT := 80.0
const CRUMBLE_EVERY := 1.1
const SHRINK_AT := 95.0
const SHRINK_RATE := 0.02
const SHRINK_MIN := 0.45
## A round that somehow outlives this ends on bricks left.
const HARD_CAP := 180.0
const SPAWN_DELAY := 1.1
const RESPAWN_DELAY := 1.4
# Catch and release.
const HOLD_MAX := 1.4
const CATCH_COOLDOWN := 3.0
const AIM_SPEED := 2.4
# Power-ups: an orb drifts near the middle; the last ward to touch the spark
# that flies through it gets the power.
enum Power { WIDE, MEND }
const POWER_NAMES := ["WIDE WARD", "MEND"]
const POWER_FIRST := 14.0
const POWER_EVERY := 16.0
const POWER_LIFE := 11.0
const ORB_R := 24.0
const WIDE_TIME := 10.0
const WIDE_MUL := 1.55
const MEND_BRICKS := 4

enum Ev { WALL, WARD, BRICK, HEART, CATCH, RELEASE, LAUNCH, POWER, ORB, MULTI, CRUMBLE, SEALED, SPEED }

class Seat:
	var index := 0
	## A player sits here this round (an empty corner is sealed).
	var active := false
	var alive := false
	## Ward centre, as an angle off the middle of its track.
	var off := 0.0
	## Input -1..1 along the track (toward the end with the larger angle).
	var move := 0.0
	## The catch button.
	var hold := false
	## A remote player reports `off` itself (the host only checks it).
	var remote := false
	var bricks := 0
	var wide := 0.0
	var catch_cd := 0.0
	var aim := 0.0
	var vel := 0.0
	var out_order := 0
	var out_time := 0.0
	var out_by := -1
	# Stats for the results.
	var hits := 0
	var smashed := 0
	var kos := 0

class Ball:
	var id := 0
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var last := -1
	var held_by := -1
	var hold_t := 0.0
	var hold_off := 0.0
	## Waiting in the middle before launch (seconds left).
	var wait := 0.0
	var dead := false

var seats: Array[Seat] = []
var balls: Array[Ball] = []
var time := 0.0
var running := false
var powerups := true
var rng := RandomNumberGenerator.new()
## [kind, seat, arg, pos] since the last drain.
var events: Array = []
var winner := -1
var over := false
var orb_kind := -1
var orb_pos := Vector2.ZERO
var orb_left := 0.0
var _next_ball := 1
var _outs := 0
var _crumble_in := 0.0
var _power_in := POWER_FIRST
var _multi_done := 0

func _init(seed_value := 0) -> void:
	rng.seed = seed_value if seed_value != 0 else randi()
	for i in range(SEATS):
		var s := Seat.new()
		s.index = i
		seats.append(s)

# --- Geometry --------------------------------------------------------------------

static func corner(i: int) -> Vector2:
	return [Vector2(0, 0), Vector2(SIZE, 0), Vector2(SIZE, SIZE), Vector2(0, SIZE)][i]

## The angle (around its corner) where seat i's track starts; it covers a
## quarter turn from there, always pointing into the courtyard.
static func base_angle(i: int) -> float:
	return i * PI * 0.5

static func mid_angle(i: int) -> float:
	return base_angle(i) + PI * 0.25

static func heart_pos(i: int) -> Vector2:
	return corner(i) + Vector2.from_angle(mid_angle(i)) * HEART_OFF

## Unit vector along the track's chord, toward its larger-angle end: the
## direction an input pushes the ward (screen-space sticks are projected on it).
static func chord(i: int) -> Vector2:
	var a := base_angle(i)
	return (Vector2.from_angle(a + PI * 0.5) - Vector2.from_angle(a)).normalized()

static func brick_count() -> int:
	var n := 0
	for r: Array in RINGS:
		n += int(r[2])
	return n

static func full_bricks() -> int:
	return (1 << brick_count()) - 1

## Bit of brick j in ring k.
static func brick_bit(ring: int, j: int) -> int:
	var b := 0
	for k in range(ring):
		b += int(RINGS[k][2])
	return b + j

## [r0, r1, a0, a1] of a brick (angles around its corner).
static func brick_shape(seat: int, ring: int, j: int) -> Array:
	var r0: float = RINGS[ring][0]
	var r1: float = RINGS[ring][1]
	var n: int = RINGS[ring][2]
	var span := PI * 0.5 / n
	var gap := BRICK_GAP / ((r0 + r1) * 0.5)
	var a := base_angle(seat) + j * span
	return [r0, r1, a + gap * 0.5, a + span - gap * 0.5]

static func brick_center(seat: int, bit: int) -> Vector2:
	var ring := 0
	var j := bit
	while ring < RINGS.size() - 1 and j >= int(RINGS[ring][2]):
		j -= int(RINGS[ring][2])
		ring += 1
	var sh := brick_shape(seat, ring, j)
	return corner(seat) + Vector2.from_angle((sh[2] + sh[3]) * 0.5) * (sh[0] + sh[1]) * 0.5

func shrink() -> float:
	if time <= SHRINK_AT:
		return 1.0
	return maxf(SHRINK_MIN, 1.0 - (time - SHRINK_AT) * SHRINK_RATE)

func ward_mul(i: int) -> float:
	return (WIDE_MUL if seats[i].wide > 0.0 else 1.0) * shrink()

## Half the ward's angular width.
func ward_half(i: int) -> float:
	return WARD_LEN * ward_mul(i) * 0.5 / WARD_R

## How far the ward may slide off the middle.
func off_limit(i: int) -> float:
	return maxf(0.0, PI * 0.25 - ward_half(i))

func ward_angle(i: int) -> float:
	return mid_angle(i) + seats[i].off

func speed() -> float:
	return BASE_SPEED * minf(1.0 + SPEED_RAMP * time, MAX_SPEED_MUL)

func alive_count() -> int:
	var n := 0
	for s: Seat in seats:
		if s.alive:
			n += 1
	return n

## The closest point of an annular sector (around `c`, radii r0..r1, angles
## a0..a1 with a1 - a0 < PI) to `p`.
static func sector_closest(c: Vector2, r0: float, r1: float, a0: float, a1: float, p: Vector2) -> Vector2:
	var d := p - c
	var r := d.length()
	var span := a1 - a0
	var rel := fposmod(d.angle() - a0, TAU)
	if rel <= span:
		if r < 0.0001:
			return c + Vector2.from_angle(a0 + span * 0.5) * r0
		return c + d / r * clampf(r, r0, r1)
	# Past one of the radial edges: the nearer one in angle.
	var edge := a1 if rel - span < TAU - rel else a0
	var e := Vector2.from_angle(edge)
	return c + e * clampf(d.dot(e), r0, r1)

static func in_sector(c: Vector2, r0: float, r1: float, a0: float, a1: float, p: Vector2) -> bool:
	var d := p - c
	var r := d.length()
	return r >= r0 and r <= r1 and fposmod(d.angle() - a0, TAU) <= a1 - a0

# --- Round ------------------------------------------------------------------------

## A fresh round: full keeps for the active seats, wards in the middle.
func start_round(active: Array) -> void:
	time = 0.0
	running = true
	over = false
	winner = -1
	_outs = 0
	_next_ball = 1
	_multi_done = 0
	_crumble_in = 0.0
	_power_in = POWER_FIRST
	orb_kind = -1
	balls.clear()
	events.clear()
	for s: Seat in seats:
		s.active = active.has(s.index)
		s.alive = s.active
		s.bricks = full_bricks() if s.active else 0
		s.off = 0.0
		s.move = 0.0
		s.hold = false
		s.wide = 0.0
		s.catch_cd = 0.0
		s.aim = 0.0
		s.vel = 0.0
		s.out_order = 0
		s.out_time = 0.0
		s.out_by = -1
		s.hits = 0
		s.smashed = 0
		s.kos = 0
	_spawn_ball(SPAWN_DELAY)

func _spawn_ball(wait: float) -> Ball:
	var b := Ball.new()
	b.id = _next_ball
	_next_ball += 1
	b.pos = Vector2(SIZE, SIZE) * 0.5
	b.wait = wait
	balls.append(b)
	return b

func _launch(b: Ball) -> void:
	var targets: Array = []
	for s: Seat in seats:
		if s.alive:
			targets.append(s.index)
	var aim := Vector2(1, 0)
	if not targets.is_empty():
		var t: int = targets[rng.randi() % targets.size()]
		aim = (heart_pos(t) - b.pos).normalized()
	aim = aim.rotated(rng.randf_range(-0.42, 0.42))
	b.vel = aim * speed()
	b.last = -1
	_event(Ev.LAUNCH, -1, b.id, b.pos)

func _event(kind: int, seat: int, arg: int, pos: Vector2) -> void:
	events.append([kind, seat, arg, pos])

func drain_events() -> Array:
	var out := events
	events = []
	return out

# --- Step ---------------------------------------------------------------------------

func step(dt: float) -> void:
	_move_wards(dt)
	if not running or over:
		return
	time += dt
	for s: Seat in seats:
		s.wide = maxf(0.0, s.wide - dt)
		s.catch_cd = maxf(0.0, s.catch_cd - dt)
	_pace(dt)
	_power_tick(dt)
	var sp := speed()
	for b: Ball in balls.duplicate():
		if b.dead:
			continue
		if b.wait > 0.0:
			b.wait -= dt
			if b.wait <= 0.0:
				_launch(b)
			continue
		if b.held_by >= 0:
			_hold_tick(b, dt)
			continue
		b.vel = b.vel.normalized() * maxf(sp, b.vel.length() * 0.995)
		var dist := b.vel.length() * dt
		var steps := maxi(1, ceili(dist / 4.0))
		var h := dt / steps
		for k in range(steps):
			b.pos += b.vel * h
			_collide(b)
			if b.dead or b.held_by >= 0:
				break
	balls = balls.filter(func(b: Ball) -> bool: return not b.dead)
	_keep_ball_count()
	_check_end()

func _move_wards(dt: float) -> void:
	for s: Seat in seats:
		var lim := off_limit(s.index)
		var before := s.off
		var holding := false
		for b: Ball in balls:
			if b.held_by == s.index:
				holding = true
		if holding:
			s.aim = clampf(s.aim + s.move * AIM_SPEED * dt, -DEFLECT, DEFLECT)
		elif not s.remote:
			s.off += clampf(s.move, -1.0, 1.0) * WARD_SPEED * dt
		s.off = clampf(s.off, -lim, lim)
		if dt > 0.0:
			s.vel = lerpf(s.vel, (s.off - before) / dt, 0.5)

## More sparks, then crumbling keeps, as the round goes on.
func _pace(dt: float) -> void:
	while _multi_done < MULTI_AT.size() and time >= float(MULTI_AT[_multi_done]):
		_multi_done += 1
		_event(Ev.MULTI, -1, _multi_done + 1, Vector2(SIZE, SIZE) * 0.5)
	if time >= CRUMBLE_AT:
		_crumble_in -= dt
		if _crumble_in <= 0.0:
			_crumble_in = CRUMBLE_EVERY
			for s: Seat in seats:
				if s.alive and s.bricks != 0:
					var bits: Array = []
					for i in range(brick_count()):
						if s.bricks & (1 << i):
							bits.append(i)
					# Outer bricks go first.
					var bit: int = bits[bits.size() - 1 - (rng.randi() % mini(3, bits.size()))]
					s.bricks &= ~(1 << bit)
					_event(Ev.CRUMBLE, s.index, bit, brick_center(s.index, bit))
	if time >= HARD_CAP and not over:
		# Nobody fell: the keep with the most bricks left takes it.
		var best := -1
		var best_n := -1
		for s: Seat in seats:
			if s.alive:
				var n := _bits(s.bricks)
				if n > best_n:
					best_n = n
					best = s.index
		for s: Seat in seats:
			if s.alive and s.index != best:
				_knock_out(s.index, -1)

func want_balls() -> int:
	return 1 + _multi_done

func _keep_ball_count() -> void:
	var n := 0
	for b: Ball in balls:
		if not b.dead:
			n += 1
	while n < want_balls() and alive_count() >= 2:
		_spawn_ball(RESPAWN_DELAY)
		n += 1

func _check_end() -> void:
	if over:
		return
	var alive := alive_count()
	if alive <= 1:
		over = true
		running = false
		for s: Seat in seats:
			if s.alive:
				winner = s.index

static func _bits(x: int) -> int:
	var n := 0
	while x != 0:
		x &= x - 1
		n += 1
	return n

# --- Collisions ---------------------------------------------------------------------

func _collide(b: Ball) -> void:
	_walls(b)
	for s: Seat in seats:
		if b.dead or b.held_by >= 0:
			return
		var c := corner(s.index)
		var r := b.pos.distance_to(c)
		if r > WARD_R + WARD_T + BALL_R:
			continue
		if not s.alive:
			_sealed(b, s.index)
			continue
		if _ward(b, s.index):
			continue
		if r < float(RINGS[RINGS.size() - 1][1]) + BALL_R and s.bricks != 0:
			_bricks(b, s.index)
		if b.pos.distance_to(heart_pos(s.index)) < HEART_R + BALL_R:
			_knock_out(s.index, b.last)
			b.dead = true
			return
	if powerups and orb_kind >= 0 and b.last >= 0 and seats[b.last].alive and b.pos.distance_to(orb_pos) < ORB_R + BALL_R:
		_grant(b.last, orb_kind)

func _walls(b: Ball) -> void:
	var hit := false
	if b.pos.x < BALL_R:
		b.pos.x = BALL_R
		b.vel.x = absf(b.vel.x)
		hit = true
	elif b.pos.x > SIZE - BALL_R:
		b.pos.x = SIZE - BALL_R
		b.vel.x = -absf(b.vel.x)
		hit = true
	if b.pos.y < BALL_R:
		b.pos.y = BALL_R
		b.vel.y = absf(b.vel.y)
		hit = true
	elif b.pos.y > SIZE - BALL_R:
		b.pos.y = SIZE - BALL_R
		b.vel.y = -absf(b.vel.y)
		hit = true
	if hit:
		_unflatten(b)
		_event(Ev.WALL, -1, b.id, b.pos)

## Never let a spark run (nearly) parallel to a wall: it would rattle along
## the open side walls without ever coming near a keep.
func _unflatten(b: Ball) -> void:
	var sp := b.vel.length()
	if sp < 1.0:
		return
	var v := b.vel / sp
	var lo := 0.3
	if absf(v.x) < lo:
		v.x = lo * (signf(v.x) if v.x != 0.0 else (1.0 if rng.randf() < 0.5 else -1.0))
	elif absf(v.y) < lo:
		v.y = lo * (signf(v.y) if v.y != 0.0 else (1.0 if rng.randf() < 0.5 else -1.0))
	b.vel = v.normalized() * sp

## Bounces a spark off whatever it overlaps (closest point `q`); returns the
## surface normal, or zero when it does not touch or already moves away.
func _contact(b: Ball, q: Vector2) -> Vector2:
	var d := b.pos - q
	var dist := d.length()
	if dist >= BALL_R:
		return Vector2.ZERO
	var n := d / dist if dist > 0.0001 else -b.vel.normalized()
	b.pos = q + n * (BALL_R + 0.25)
	if b.vel.dot(n) >= 0.0:
		return Vector2.ZERO
	return n

func _ward(b: Ball, i: int) -> bool:
	var c := corner(i)
	var a := ward_angle(i)
	var half := ward_half(i)
	var q := sector_closest(c, WARD_R - WARD_T * 0.5, WARD_R + WARD_T * 0.5, a - half, a + half, b.pos)
	var n := _contact(b, q)
	if n == Vector2.ZERO:
		return false
	var s := seats[i]
	var radial := (b.pos - c).normalized()
	var facing := n.dot(radial)
	if facing > 0.45:
		# The front of the ward: where it hits along the ward picks the angle.
		var hit_a := (b.pos - c).angle()
		var k := clampf(angle_difference(a, hit_a) / maxf(half, 0.01), -1.0, 1.0)
		var english := clampf(s.vel * 0.06, -0.25, 0.25)
		var out := Vector2.from_angle(hit_a).rotated(k * DEFLECT + english)
		var sp := maxf(b.vel.length(), speed())
		s.hits += 1
		b.last = i
		if s.hold and s.catch_cd <= 0.0 and not _holding(i):
			b.held_by = i
			b.hold_t = 0.0
			b.hold_off = angle_difference(a, hit_a)
			s.aim = 0.0
			b.vel = out * sp
			_event(Ev.CATCH, i, b.id, b.pos)
			return true
		b.vel = out * sp
	else:
		b.vel = b.vel.bounce(n)
		b.last = i
	_event(Ev.WARD, i, b.id, b.pos)
	return true

func _holding(i: int) -> bool:
	for b: Ball in balls:
		if b.held_by == i:
			return true
	return false

func held_ball(i: int) -> Ball:
	for b: Ball in balls:
		if b.held_by == i:
			return b
	return null

func _hold_tick(b: Ball, dt: float) -> void:
	var s := seats[b.held_by]
	b.hold_t += dt
	var c := corner(s.index)
	var a := ward_angle(s.index) + b.hold_off
	b.pos = c + Vector2.from_angle(a) * (WARD_R + WARD_T * 0.5 + BALL_R + 1.0)
	if not s.alive or not s.hold or b.hold_t >= HOLD_MAX:
		var out := Vector2.from_angle(a).rotated(s.aim)
		b.vel = out * speed() * RELEASE_BOOST
		b.last = s.index
		b.held_by = -1
		s.catch_cd = CATCH_COOLDOWN
		s.aim = 0.0
		_event(Ev.RELEASE, s.index, b.id, b.pos)

## A knocked-out (or empty) corner is sealed by a full arc of stone.
func _sealed(b: Ball, i: int) -> void:
	var a := base_angle(i)
	var q := sector_closest(corner(i), WARD_R - WARD_T * 0.5, WARD_R + WARD_T * 0.5, a, a + PI * 0.5, b.pos)
	var n := _contact(b, q)
	if n != Vector2.ZERO:
		b.vel = b.vel.bounce(n)
		_event(Ev.WALL, i, b.id, b.pos)

func _bricks(b: Ball, i: int) -> void:
	var s := seats[i]
	var c := corner(i)
	var best_bit := -1
	var best_q := Vector2.ZERO
	var best_d := BALL_R
	for ring in range(RINGS.size()):
		for j in range(int(RINGS[ring][2])):
			var bit := brick_bit(ring, j)
			if s.bricks & (1 << bit) == 0:
				continue
			var sh := brick_shape(i, ring, j)
			var q := sector_closest(c, sh[0], sh[1], sh[2], sh[3], b.pos)
			var d := q.distance_to(b.pos)
			if d < best_d:
				best_d = d
				best_bit = bit
				best_q = q
	if best_bit < 0:
		return
	var n := _contact(b, best_q)
	if n != Vector2.ZERO:
		b.vel = b.vel.bounce(n)
	s.bricks &= ~(1 << best_bit)
	if b.last >= 0 and b.last != i:
		seats[b.last].smashed += 1
	_event(Ev.BRICK, i, best_bit, brick_center(i, best_bit))

func _knock_out(i: int, by: int) -> void:
	var s := seats[i]
	if not s.alive:
		return
	s.alive = false
	_outs += 1
	s.out_order = _outs
	s.out_time = time
	s.out_by = by
	s.bricks = 0
	s.wide = 0.0
	if by >= 0 and by != i:
		seats[by].kos += 1
	_event(Ev.HEART, i, by, heart_pos(i))
	# Sparks caught inside the fallen keep burn out (they come back from
	# the middle), and one it held is let go.
	for b: Ball in balls:
		if b.held_by == i:
			b.held_by = -1
			b.dead = true
		elif not b.dead and b.pos.distance_to(corner(i)) < WARD_R + WARD_T + BALL_R:
			b.dead = true
	_event(Ev.SEALED, i, 0, corner(i))
	_check_end()

# --- Power-ups ------------------------------------------------------------------------

func _power_tick(dt: float) -> void:
	if not powerups:
		return
	if orb_kind >= 0:
		orb_left -= dt
		if orb_left <= 0.0:
			orb_kind = -1
			_event(Ev.ORB, -1, -1, orb_pos)
		return
	_power_in -= dt
	if _power_in <= 0.0 and alive_count() >= 2:
		_power_in = POWER_EVERY
		orb_kind = rng.randi() % Power.size()
		var mid := Vector2(SIZE, SIZE) * 0.5
		orb_pos = mid + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(40.0, 190.0)
		orb_left = POWER_LIFE
		_event(Ev.ORB, -1, orb_kind, orb_pos)

func _grant(i: int, kind: int) -> void:
	var s := seats[i]
	orb_kind = -1
	match kind:
		Power.WIDE:
			s.wide = WIDE_TIME
		Power.MEND:
			var mended := 0
			for bit in range(brick_count()):
				if mended >= MEND_BRICKS:
					break
				if s.bricks & (1 << bit) == 0:
					s.bricks |= 1 << bit
					mended += 1
	_event(Ev.POWER, i, kind, orb_pos)

# --- Bots and prediction -----------------------------------------------------------------

## Where and when a spark (ignoring keeps and wards) next crosses into the
## circle of `radius` around `c`, bouncing off the outer walls on the way:
## [time, point], or [] within `horizon` seconds. A spark already inside
## gives []. Sees at most `bounces` wall bounces ahead.
static func predict_cross(pos: Vector2, vel: Vector2, c: Vector2, radius: float, horizon: float, bounces := 4) -> Array:
	var p := pos
	var v := vel
	var t := 0.0
	for bounce in range(bounces + 1):
		if v.length_squared() < 1.0:
			return []
		var d := p - c
		var cc := d.length_squared() - radius * radius
		if cc <= 0.0:
			return []
		var a := v.length_squared()
		var bq := 2.0 * d.dot(v)
		var disc := bq * bq - 4.0 * a * cc
		var tc := INF
		if disc >= 0.0 and bq < 0.0:
			tc = (-bq - sqrt(disc)) / (2.0 * a)
		var tw := INF
		var axis := -1
		for k in range(2):
			var lo := BALL_R
			var hi := SIZE - BALL_R
			var pv := p[k]
			var vv := v[k]
			var tt := INF
			if vv < 0.0:
				tt = (lo - pv) / vv
			elif vv > 0.0:
				tt = (hi - pv) / vv
			if tt < tw:
				tw = tt
				axis = k
		if tc <= tw:
			if t + tc > horizon:
				return []
			return [t + tc, p + v * tc]
		if t + tw > horizon or axis < 0:
			return []
		p += v * tw
		t += tw
		v[axis] = -v[axis]
	return []
