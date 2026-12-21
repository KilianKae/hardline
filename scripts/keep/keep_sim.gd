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
## A ward only blocks from the front: a spark that slips past it breaks a
## brick and flies back out, so the bricks are each keep's health.
##
## Rounds cannot stall, and they end on play rather than the clock: sparks
## speed up all round, a second spark joins at 12 s and a third at 28 s;
## from 35 s they burn hot (a miss breaks through a brick: two lost), with
## three or four keeps a fourth spark joins at 48 s, from 65 s the wards
## shrink, and only from 100 s do the keeps crumble a brick at a time.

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
const SPEED_RAMP := 0.016
const MAX_SPEED_MUL := 1.85
## A released (caught) spark leaves this much faster.
const RELEASE_BOOST := 1.18
## Max deflection off the ward's normal at its very end.
const DEFLECT := deg_to_rad(58.0)
## A round opens with one spark per keep, each flying at its own keep (busy
## from the first second). With two or three keeps one more joins here.
const EXTRA_AT := 20.0
## Seconds between the opening sparks' launches.
const OPENING_STAGGER := 0.35
## From here every spark burns hot: it breaks through one brick a pass
## (a miss costs two), so long rounds end on play, not on the clock.
const HOT_AT := 15.0
const CRUMBLE_AT := 75.0
const CRUMBLE_EVERY := 1.1
## Every person is out (the host sets `rush`): the keeps crumble at once,
## this much faster, so nobody watches bots for long.
const RUSH_CRUMBLE := 0.5
const SHRINK_AT := 30.0
const SHRINK_RATE := 0.032
const SHRINK_MIN := 0.4
## A round that somehow outlives this ends on bricks left.
const HARD_CAP := 180.0
const SPAWN_DELAY := 1.1
const RESPAWN_DELAY := 1.4
# Catch and release.
const HOLD_MAX := 1.4
const CATCH_COOLDOWN := 3.0
const AIM_SPEED := 2.4
## A catch pressed this late (after the spark already bounced off the ward)
## still catches it: forgiving for a human, and for the network delay of a
## remote player's button.
const CATCH_GRACE := 0.15
# Power-ups: an orb drifts near the middle; the last ward to touch the spark
# that flies through it gets the power.
enum Power { WIDE, MEND, CURVE, SPLIT }
const POWER_NAMES := ["WIDE WARD", "MEND", "CURVE SHOT", "SPLIT SPARK"]
const POWER_FIRST := 14.0
const POWER_EVERY := 16.0
const POWER_LIFE := 11.0
const ORB_R := 24.0
const WIDE_TIME := 10.0
const WIDE_MUL := 1.55
const MEND_BRICKS := 4
const CURVE_TIME := 10.0
const MAX_BALLS := 8
# Courtyard variants: Classic (open), Center Bumper Pillar, Angled Deflectors.
enum Variant { CLASSIC, PILLAR, DEFLECTORS }
const VARIANT_NAMES := ["CLASSIC", "PILLAR", "DEFLECTORS"]
const PILLAR_R := 52.0
const DEFLECTOR_DIST := 215.0
const DEFLECTOR_HALF := 44.0
const DEFLECTOR_R := 11.0

enum Ev { WALL, WARD, BRICK, HEART, CATCH, RELEASE, LAUNCH, POWER, ORB, MULTI, CRUMBLE, SEALED, SPEED, HOT, SHRINK }

class Seat:
	var index := 0
	## A player sits here this round (an empty corner is sealed).
	var active := false
	var alive := false
	## A person (not a bot) sits here: once their keep falls, their ward
	## stays as a ghost that still bounces sparks (no catching), so they
	## keep playing, steering sparks at the keeps still standing.
	var ghost := false
	## Ward centre, as an angle off the middle of its track.
	var off := 0.0
	## Input -1..1 along the track (toward the end with the larger angle).
	var move := 0.0
	## The catch button.
	var hold := false
	## The catch button on the previous step (a fresh press may catch late).
	var was_hold := false
	## A remote player's lag in seconds (KeepServer sets it): a spark that
	## misses their ward waits this long at the ward line in case a late
	## report shows the ward was there in time (favour the defender).
	var grace := 0.0
	## A remote player reports `off` itself (the host only checks it).
	var remote := false
	var bricks := 0
	var wide := 0.0
	var curve := 0.0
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
	## Bricks it may still break through without bouncing (a released
	## power shot, or any spark once they burn hot), until a ward hits it.
	var pierce := 0
	## Curve-shot angular velocity (rad/s); bends velocity in flight.
	var spin := 0.0
	## The ward it last bounced off the front of, and when (a late catch).
	var bounce_by := -1
	var bounce_t := -10.0
	## Its state as it reached the front of a remote player's ward (seat,
	## time, pos, vel), for that seat's grace.
	var entry_seat := -1
	var entry_t := -10.0
	var entry_pos := Vector2.ZERO
	var entry_vel := Vector2.ZERO
	## Waiting at the ward line of entry_seat since pend_t (it missed, but
	## a late report may still save it).
	var pend := false
	var pend_t := 0.0
	## The seat whose miss is final: no second wait at the same keep.
	var missed := -1

var seats: Array[Seat] = []
var balls: Array[Ball] = []
var time := 0.0
var running := false
var powerups := true
var variant: int = Variant.CLASSIC
var rng := RandomNumberGenerator.new()
## [kind, seat, arg, pos] since the last drain.
var events: Array = []
var winner := -1
var over := false
var orb_kind := -1
var orb_pos := Vector2.ZERO
var orb_left := 0.0
var _next_ball := 1
## Sparks saved by a remote ward's grace (a late report covered them).
var saves := 0
var _outs := 0
var _crumble_in := 0.0
var _power_in := POWER_FIRST
var _multi_done := 0
## When extra sparks join this round (EXTRA_AT with two or three keeps).
var _multi_at: Array = []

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

func hot() -> bool:
	return time >= HOT_AT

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

## Four symmetrically angled stone deflectors for Variant.DEFLECTORS: [[p0, p1], ...].
static func deflectors() -> Array:
	var mid := Vector2(SIZE, SIZE) * 0.5
	var out: Array = []
	for k in range(4):
		var a := k * PI * 0.5
		var c := mid + Vector2.from_angle(a) * DEFLECTOR_DIST
		var dir := Vector2.from_angle(a + PI * 0.25)
		out.append([c - dir * DEFLECTOR_HALF, c + dir * DEFLECTOR_HALF])
	return out

static func seg_closest(a: Vector2, b: Vector2, p: Vector2) -> Vector2:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return a
	return a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0)

# --- Round ------------------------------------------------------------------------

## The opening sparks go one to each keep, this seat's first (-1: any
## order). The host sets it to the solo player in a quick game.
var first_at := -1
var rush := false
var _launches := 0
## The round's opening: the keep each opening spark flies at, in order.
var _opening: Array = []
var _start_sparks := 1

## A fresh round: full keeps for the active seats, wards in the middle.
func start_round(active: Array) -> void:
	time = 0.0
	_launches = 0
	rush = false
	running = true
	over = false
	winner = -1
	_outs = 0
	_next_ball = 1
	_multi_done = 0
	_multi_at = [EXTRA_AT] if active.size() < SEATS else []
	_start_sparks = maxi(1, active.size())
	_opening = active.duplicate()
	for i in range(_opening.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp: int = _opening[i]
		_opening[i] = _opening[j]
		_opening[j] = tmp
	if first_at in _opening:
		_opening.erase(first_at)
		_opening.push_front(first_at)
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
		s.curve = 0.0
		s.catch_cd = 0.0
		s.aim = 0.0
		s.vel = 0.0
		s.out_order = 0
		s.out_time = 0.0
		s.out_by = -1
		s.hits = 0
		s.smashed = 0
		s.kos = 0
	for i in range(_start_sparks):
		_spawn_ball(SPAWN_DELAY + i * OPENING_STAGGER)

func _spawn_ball(wait: float) -> Ball:
	var b := Ball.new()
	b.id = _next_ball
	_next_ball += 1
	var mid := Vector2(SIZE, SIZE) * 0.5
	if variant == Variant.PILLAR:
		var a := (b.id - 1) * PI * 0.5 + PI * 0.25
		b.pos = mid + Vector2.from_angle(a) * (PILLAR_R + BALL_R + 22.0)
	else:
		b.pos = mid
	b.wait = wait
	balls.append(b)
	return b

func _launch(b: Ball) -> void:
	var targets: Array = []
	for s: Seat in seats:
		if s.alive:
			targets.append(s.index)
	var aim := Vector2(1, 0)
	# An opening spark flies nearly straight at its own keep: everyone gets
	# an easy first touch at once.
	var opening := _launches < _opening.size() and int(_opening[_launches]) in targets
	var t := -1
	if opening:
		t = _opening[_launches]
	elif not targets.is_empty():
		t = targets[rng.randi() % targets.size()]
	_launches += 1
	if t >= 0:
		if variant == Variant.PILLAR:
			var mid := Vector2(SIZE, SIZE) * 0.5
			var to_h := (heart_pos(t) - mid).normalized()
			b.pos = mid + to_h * (PILLAR_R + BALL_R + 22.0)
		aim = (heart_pos(t) - b.pos).normalized()
	aim = aim.rotated(rng.randf_range(-0.12, 0.12) if opening else rng.randf_range(-0.42, 0.42))
	b.vel = aim * speed()
	b.last = -1
	b.spin = 0.0
	b.pierce = 1 if hot() else 0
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
		s.curve = maxf(0.0, s.curve - dt)
		s.catch_cd = maxf(0.0, s.catch_cd - dt)
	_pace(dt)
	_power_tick(dt)
	_late_catch()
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
		if b.pend:
			_pend_tick(b)
			if b.pend or b.dead:
				continue
		if absf(b.spin) > 0.01:
			b.vel = b.vel.rotated(b.spin * dt)
			b.spin *= maxf(0.0, 1.0 - 0.55 * dt)
		b.vel = b.vel.normalized() * maxf(sp, b.vel.length() * 0.995)
		var dist := b.vel.length() * dt
		var steps := maxi(1, ceili(dist / 4.0))
		var h := dt / steps
		for k in range(steps):
			b.pos += b.vel * h
			_collide(b)
			if b.dead or b.held_by >= 0 or b.pend:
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

## A catch pressed just after a spark bounced off the ward's front pulls it
## back onto the ward.
func _late_catch() -> void:
	for s: Seat in seats:
		var pressed := s.hold and not s.was_hold
		s.was_hold = s.hold
		if not pressed or not s.alive or s.catch_cd > 0.0 or _holding(s.index):
			continue
		for b: Ball in balls:
			if b.dead or b.held_by >= 0 or b.bounce_by != s.index or time - b.bounce_t > CATCH_GRACE:
				continue
			var c := corner(s.index)
			var a := ward_angle(s.index)
			var half := ward_half(s.index)
			b.held_by = s.index
			b.hold_t = 0.0
			b.hold_off = clampf(angle_difference(a, (b.pos - c).angle()), -half, half)
			b.bounce_by = -1
			s.aim = 0.0
			b.pos = c + Vector2.from_angle(a + b.hold_off) * (WARD_R + WARD_T * 0.5 + BALL_R + 1.0)
			_event(Ev.CATCH, s.index, b.id, b.pos)
			break

## More sparks, hot sparks, shrinking wards, then crumbling keeps, as the
## round goes on.
func _pace(dt: float) -> void:
	while _multi_done < _multi_at.size() and time >= float(_multi_at[_multi_done]):
		_multi_done += 1
		_event(Ev.MULTI, -1, want_balls(), Vector2(SIZE, SIZE) * 0.5)
	if time >= HOT_AT and time - dt < HOT_AT:
		_event(Ev.HOT, -1, 0, Vector2(SIZE, SIZE) * 0.5)
	if time >= SHRINK_AT and time - dt < SHRINK_AT:
		_event(Ev.SHRINK, -1, 0, Vector2(SIZE, SIZE) * 0.5)
	if time >= CRUMBLE_AT or rush:
		_crumble_in -= dt
		if _crumble_in <= 0.0:
			_crumble_in = CRUMBLE_EVERY * (RUSH_CRUMBLE if rush else 1.0)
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
	return _start_sparks + _multi_done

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

## Whether a straight line from outside reaches the heart without crossing
## a brick (the keep is breached: one more spark there knocks it out).
## `depth` > 0: a spark that smashes through that many bricks (a hot one)
## reaches the heart somewhere.
static func breached(bricks: int, depth := 0) -> bool:
	const SAMPLES := 40
	for k in range(SAMPLES):
		var rel := (k + 0.5) / SAMPLES * PI * 0.5
		var left := 0
		for ring in range(RINGS.size()):
			var n: int = RINGS[ring][2]
			var j := mini(n - 1, int(rel / (PI * 0.5 / n)))
			if bricks & (1 << brick_bit(ring, j)) != 0:
				left += 1
		if left <= depth:
			return true
	return false

static func _bits(x: int) -> int:
	var n := 0
	while x != 0:
		x &= x - 1
		n += 1
	return n

# --- Collisions ---------------------------------------------------------------------

func _collide(b: Ball) -> void:
	_walls(b)
	_obstacles(b)
	for s: Seat in seats:
		if b.dead or b.held_by >= 0 or b.pend:
			return
		var c := corner(s.index)
		var r := b.pos.distance_to(c)
		if r > WARD_R + WARD_T + BALL_R:
			if b.missed == s.index:
				b.missed = -1
			continue
		if not s.alive:
			if s.ghost and s.active and _ward(b, s.index):
				continue
			_sealed(b, s.index)
			continue
		if _ward(b, s.index):
			b.entry_seat = -1
			continue
		if s.grace > 0.0 and b.missed != s.index and _grace_check(b, s, r):
			return
		if r < float(RINGS[RINGS.size() - 1][1]) + BALL_R and s.bricks != 0:
			_bricks(b, s.index)
		if b.pos.distance_to(heart_pos(s.index)) < HEART_R + BALL_R:
			_knock_out(s.index, b.last)
			b.dead = true
			return
	if powerups and orb_kind >= 0 and b.last >= 0 and seats[b.last].alive and b.pos.distance_to(orb_pos) < ORB_R + BALL_R:
		_grant(b.last, orb_kind, b)

## A remote player's ward: note where a spark reaches its front, and hold
## a spark that got past it at that point (returns true when it waits).
func _grace_check(b: Ball, s: Seat, r: float) -> bool:
	var c := corner(s.index)
	var front := WARD_R + WARD_T * 0.5 + BALL_R
	var inward := (b.pos - c).dot(b.vel) < 0.0
	if inward and r <= front and r >= WARD_R and (b.entry_seat != s.index or time - b.entry_t > 0.3):
		b.entry_seat = s.index
		b.entry_t = time
		b.entry_pos = c + (b.pos - c) / r * front
		b.entry_vel = b.vel
	if r < WARD_R and b.entry_seat == s.index and time - b.entry_t < 0.3:
		b.pend = true
		b.pend_t = time
		b.pos = b.entry_pos
		b.vel = b.entry_vel
		return true
	return false

## A spark waiting at a remote ward's line: saved once a report puts the
## ward over it (it bounces as if hit then), let through when the grace runs out.
func _pend_tick(b: Ball) -> void:
	var i := b.entry_seat
	if i < 0 or not seats[i].alive:
		b.pend = false
		return
	var s := seats[i]
	var c := corner(i)
	var e := (b.entry_pos - c).angle()
	if absf(angle_difference(ward_angle(i), e)) <= ward_half(i) + BALL_R / WARD_R:
		b.pend = false
		# Just inside the front face, so the ward's own bounce (or catch) applies.
		b.pos = c + Vector2.from_angle(e) * (WARD_R + WARD_T * 0.5 + BALL_R - 1.0)
		b.vel = b.entry_vel
		if not _ward(b, i):
			b.vel = b.vel.bounce(Vector2.from_angle(e))
			b.last = i
		b.entry_seat = -1
		saves += 1
	elif time - b.pend_t >= s.grace:
		b.pend = false
		b.missed = i
		b.entry_seat = -1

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
		b.spin = 0.0
		_unflatten(b)
		_event(Ev.WALL, -1, b.id, b.pos)

func _obstacles(b: Ball) -> void:
	if variant == Variant.PILLAR:
		var mid := Vector2(SIZE, SIZE) * 0.5
		var d := b.pos - mid
		var dist := d.length()
		var min_d := PILLAR_R + BALL_R
		if dist < min_d:
			var n := d / dist if dist > 0.0001 else -b.vel.normalized()
			b.pos = mid + n * (min_d + 0.25)
			if b.vel.dot(n) < 0.0:
				var max_sp := BASE_SPEED * MAX_SPEED_MUL * RELEASE_BOOST
				b.vel = b.vel.bounce(n).normalized() * minf(max_sp, maxf(speed(), b.vel.length() * 1.04))
				b.spin = 0.0
				_event(Ev.WALL, -1, b.id, b.pos)
	elif variant == Variant.DEFLECTORS:
		var min_d := DEFLECTOR_R + BALL_R
		for seg: Array in deflectors():
			var q := seg_closest(seg[0], seg[1], b.pos)
			var d := b.pos - q
			var dist := d.length()
			if dist < min_d:
				var n := d / dist if dist > 0.0001 else -b.vel.normalized()
				b.pos = q + n * (min_d + 0.25)
				if b.vel.dot(n) < 0.0:
					b.vel = b.vel.bounce(n)
					b.spin = 0.0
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
	# A ward only blocks from the front: a spark that got past it (and
	# bounced off a brick) flies back out through it instead of rattling
	# between the ward's back and the bricks until the heart breaks.
	if b.pos.distance_to(c) < WARD_R or (b.pos - c).dot(b.vel) >= 0.0:
		return false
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
		if s.alive and s.hold and s.catch_cd <= 0.0 and not _holding(i):
			b.held_by = i
			b.hold_t = 0.0
			b.hold_off = angle_difference(a, hit_a)
			s.aim = 0.0
			b.vel = out * sp
			_event(Ev.CATCH, i, b.id, b.pos)
			return true
		b.vel = out * sp
		b.spin = _curve_spin(s, k)
		b.bounce_by = i
		b.bounce_t = time
	else:
		b.vel = b.vel.bounce(n)
		b.spin = 0.0
		b.last = i
	b.pierce = 1 if hot() else 0
	_event(Ev.WARD, i, b.id, b.pos)
	return true

func _curve_spin(s: Seat, k: float) -> float:
	if s.curve <= 0.0:
		return 0.0
	if absf(s.vel) > 0.35:
		return clampf(s.vel * 0.45, -2.0, 2.0)
	return (1.45 if k >= 0.0 else -1.45)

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
		b.spin = (1.6 if s.aim >= 0.0 else -1.6) if s.curve > 0.0 else 0.0
		b.last = s.index
		b.held_by = -1
		b.pierce = 2 if hot() else 1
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
		b.spin = 0.0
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
	if b.pierce > 0:
		b.pierce -= 1
	else:
		var n := _contact(b, best_q)
		if n != Vector2.ZERO:
			b.vel = b.vel.bounce(n)
			b.spin = 0.0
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
	s.curve = 0.0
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
		var r_lo := PILLAR_R + ORB_R + 26.0 if variant == Variant.PILLAR else 40.0
		var r_hi := 145.0 if variant == Variant.DEFLECTORS else 190.0
		orb_pos = mid + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(r_lo, r_hi)
		orb_left = POWER_LIFE
		_event(Ev.ORB, -1, orb_kind, orb_pos)

func _grant(i: int, kind: int, trigger_ball: Ball = null) -> void:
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
		Power.CURVE:
			s.curve = CURVE_TIME
		Power.SPLIT:
			var src := trigger_ball
			if src == null or src.dead or src.wait > 0.0 or src.held_by >= 0:
				for b: Ball in balls:
					if not b.dead and b.wait <= 0.0 and b.held_by < 0:
						src = b
						if b.last == i:
							break
			if balls.size() < MAX_BALLS:
				var nb := Ball.new()
				nb.id = _next_ball
				_next_ball += 1
				nb.last = i
				if src != null:
					var base_v := src.vel if src.vel.length_squared() > 1.0 else (Vector2(SIZE, SIZE) * 0.5 - heart_pos(i)).normalized() * speed()
					src.vel = base_v.rotated(-0.24)
					nb.pos = src.pos
					nb.vel = base_v.rotated(0.24)
					nb.pierce = src.pierce
					nb.spin = -src.spin
				else:
					nb.pos = orb_pos if orb_pos != Vector2.ZERO else Vector2(SIZE, SIZE) * 0.5
					nb.vel = (Vector2(SIZE, SIZE) * 0.5 - heart_pos(i)).normalized().rotated(0.24) * speed()
					nb.pierce = 1 if hot() else 0
				balls.append(nb)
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
