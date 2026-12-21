class_name SumoPhysics
extends RefCounted
## Edgeline's marble physics: Dropline's MarblePhysics (rolling, slopes,
## ice, the turntable's sweepers, marble-on-marble knocks) wrapped with the
## sumo rules, the same on the host and on a predicting client.
##
## What it adds: a DASH (a burst along the stick on a cooldown) that makes
## you a ram for a moment, so a dash that lands launches the rival and
## keeps your own momentum; a little extra knockback on every knock; the
## turntable carrying marbles round; bumpers that fling; and falling: below
## OUT_Y you are falling, for good (the host decides "out"; in the warm-up
## it puts you back).

const DT := MarblePhysics.DT
const RADIUS := MarblePhysics.RADIUS
const GRAVITY := MarblePhysics.GRAVITY
## Dash: new horizontal velocity = old * KEEP + stick * SPEED (m/s).
const DASH_SPEED := 8.4
const DASH_KEEP := 0.35
const DASH_COOLDOWN := 3.2
## Seconds after a dash during which a knock is a ram.
const RAM_TIME := 0.32
## A ram: the rival takes this share of the knock's impulse on top, the
## rammer gets back this share of what it lost.
const RAM_BONUS := 0.35
const RAM_KEEP := 0.5
## Bracing: a marble pushing into a knock acts heavier; it takes this share
## less of the impulse and the other side takes it back.
const BRACE := 0.5
## Every knock: this share of the impulse again, both ways.
const KNOCK_BOOST := -0.12
## Sudden death (round 5: final duels ran 50-70 s): once two marbles have
## been alone for SUDDEN_GRACE s, every knock grows, up to SUDDEN_MAX more of
## the impulse both ways after another SUDDEN_RAMP s. The host decides knocks;
## a client's prediction uses the same number.
const SUDDEN_GRACE := 10.0
const SUDDEN_RAMP := 15.0
const SUDDEN_MAX := 1.2
## Extra grip on stone (share of ground speed per second, on top of
## Dropline's rolling drag): a knocked marble can dig in and recover.
const GRIP := 1.4
## A little grip on ice too (round 3: ice rings ran shortest), so a knocked
## marble slides but can still save itself.
const ICE_GRIP := 0.35
## Turntable grip (per second, towards the table's own motion).
const CARRY := 1.4
## Bumpers: the least speed they send you off at, and the gain on the speed you hit them with.
const BUMPER_KICK := 10.5
const BUMPER_GAIN := 1.2
## Below this a marble is falling (no way back).
const OUT_Y := -1.4

## Input buttons (SU_INPUT's third number).
const BTN_DASH := 2

# Events (MarblePhysics' first six bits, then ours).
const EV_FALL := MarblePhysics.EV_FALL
const EV_LAND := MarblePhysics.EV_LAND
const EV_DASH := 64
const EV_BUMPER := 128

const F_OUT := 16

class SumoState extends MarblePhysics.MarbleState:
	var dash_cd := 0.0
	var ram := 0.0
	## Heavy Iron pickup duration remaining (s): resists knockback and hits harder.
	var iron := 0.0
	## Out of the round (host's verdict): drawn falling, never steps again.
	var out := false
	## The bumper hit in the last step (-1 none).
	var bumper := -1
	## The last step's push (bracing).
	var push := Vector2.ZERO

	func sflags() -> int:
		return flags() | (F_OUT if out else 0)

	func set_sflags(f: int) -> void:
		set_flags(f)
		out = f & F_OUT != 0

	func copy_from(o: SumoState) -> void:
		pos = o.pos
		vel = o.vel
		fall = o.fall
		ghost = o.ghost
		frozen = o.frozen
		grounded = o.grounded
		slick = o.slick
		dash_cd = o.dash_cd
		ram = o.ram
		iron = o.iron
		out = o.out

	## In the round and on the ring.
	func alive() -> bool:
		return not out and fall < 0.0

## Puts a marble at p, still and on the ring.
static func place(st: SumoState, p: Vector3) -> void:
	st.pos = p
	st.vel = Vector3.ZERO
	st.fall = -1.0
	st.ghost = 0.0
	st.out = false
	st.grounded = false
	st.slick = false
	st.dash_cd = 0.0
	st.ram = 0.0
	st.iron = 0.0
	st.events = 0
	st.finished = false
	st.cp = 0
	st.idx = 0

## One fixed step at arena time t. `push` is the stick in world xz.
static func step(st: SumoState, push: Vector2, dt: float, arena: SumoArena, t: float, buttons := 0) -> void:
	st.dash_cd = maxf(0.0, st.dash_cd - dt)
	st.ram = maxf(0.0, st.ram - dt)
	st.iron = maxf(0.0, st.iron - dt)
	st.bumper = -1
	st.push = push.limit_length(1.0) if not st.frozen else Vector2.ZERO
	if st.out or st.fall >= 0.0:
		# Falling for good: no ground, no pushing.
		st.events = 0
		if st.fall >= 0.0:
			st.fall += dt
		st.ghost = maxf(0.0, st.ghost - dt)
		if st.pos.y > -80.0:
			st.vel.y -= GRAVITY * dt
			st.vel *= 1.0 - MarblePhysics.AIR_DRAG * dt
			st.pos += st.vel * dt
		return
	arena.update(t)
	var dashed := false
	if buttons & BTN_DASH and st.dash_cd <= 0.0 and not st.frozen:
		var dir := push
		if dir.length() < 0.25:
			dir = Vector2(st.vel.x, st.vel.z)
		if dir.length() > 0.1:
			dir = dir.normalized()
			var hv := Vector2(st.vel.x, st.vel.z) * DASH_KEEP + dir * DASH_SPEED
			st.vel.x = hv.x
			st.vel.z = hv.y
			st.dash_cd = DASH_COOLDOWN
			st.ram = RAM_TIME
			dashed = true
	MarblePhysics.step(st, push, dt, arena, t, 0)
	if dashed:
		st.events |= EV_DASH
	if st.fall >= 0.0:
		return
	if st.grounded:
		var g := maxf(0.0, 1.0 - (ICE_GRIP if st.slick else GRIP) * dt)
		st.vel.x *= g
		st.vel.z *= g
	if st.grounded and arena.spin != 0.0 and arena.table_r > 0.0:
		_carry(st, arena, t, dt)
	if not arena.bumpers.is_empty():
		_bumpers(st, arena)
	if st.pos.y < OUT_Y:
		st.fall = 0.0
		st.events |= EV_FALL

## On the turntable: grip drags the marble towards the table's own motion.
static func _carry(st: SumoState, arena: SumoArena, t: float, dt: float) -> void:
	var r2 := st.pos.x * st.pos.x + st.pos.z * st.pos.z
	if r2 > arena.table_r * arena.table_r or not arena.table_alive(t):
		return
	var surf := Vector3(0.0, arena.spin, 0.0).cross(Vector3(st.pos.x, 0.0, st.pos.z))
	var k := minf(1.0, CARRY * dt)
	st.vel.x += (surf.x - st.vel.x) * k
	st.vel.z += (surf.z - st.vel.z) * k

## Round bumpers: push out, and send the marble off at least BUMPER_KICK.
static func _bumpers(st: SumoState, arena: SumoArena) -> void:
	for i in range(arena.bumpers.size()):
		var b: SumoArena.Bumper = arena.bumpers[i]
		if not b.alive or st.pos.y > b.y + 1.4 or st.pos.y < b.y - 0.4:
			continue
		var d := Vector2(st.pos.x - b.pos.x, st.pos.z - b.pos.y)
		var reach := b.r + RADIUS
		var d2 := d.length_squared()
		if d2 >= reach * reach:
			continue
		var n := d / sqrt(d2) if d2 > 1e-8 else Vector2(1, 0)
		st.pos.x = b.pos.x + n.x * reach
		st.pos.z = b.pos.y + n.y * reach
		var hv := Vector2(st.vel.x, st.vel.z)
		var vn := hv.dot(n)
		if vn < 0.5:
			hv += n * (maxf(-vn * BUMPER_GAIN, BUMPER_KICK) - vn)
			st.vel.x = hv.x
			st.vel.z = hv.y
			st.events |= EV_BUMPER
			st.bumper = i

## Knocks two marbles apart (MarblePhysics.knock) with the sumo extras.
## Returns the closing speed (0: no knock). `b_static`: a client's own
## marble against a remote one it cannot move.
static func knock(a: SumoState, b: SumoState, b_static := false, extra := 0.0) -> float:
	var va := a.vel
	var s := MarblePhysics.knock(a, b, b_static)
	if s <= 0.0:
		return 0.0
	var n := b.pos - a.pos
	if n.length_squared() < 1e-8:
		return s
	n = n.normalized()
	# The impulse each side took along n.
	var j := maxf(0.0, (va - a.vel).dot(n))
	var boost := j * (KNOCK_BOOST + extra)
	a.vel -= n * boost
	if not b_static:
		b.vel += n * boost
	# Whoever leans into the knock is heavier.
	var n2 := Vector2(n.x, n.z).normalized()
	var lean := clampf(a.push.dot(n2), 0.0, 1.0) - clampf(-b.push.dot(n2), 0.0, 1.0)
	if lean != 0.0:
		var shift := n * (j * BRACE * lean)
		a.vel += shift
		if not b_static:
			b.vel += shift
	# Heavy Iron pickup: heavier marble resists knockback and delivers extra impulse.
	var iron_diff := (1.0 if a.iron > 0.0 else 0.0) - (1.0 if b.iron > 0.0 else 0.0)
	if iron_diff != 0.0:
		var ishift := n * (j * 0.42 * iron_diff)
		a.vel += ishift
		if not b_static:
			b.vel += ishift
	if a.ram > 0.0 and b.ram <= 0.0:
		# a rammed b: b flies, a ploughs on.
		a.vel += n * (j * RAM_KEEP)
		if not b_static:
			b.vel += n * (j * RAM_BONUS)
		a.ram = 0.0
	elif b.ram > 0.0 and a.ram <= 0.0:
		a.vel -= n * (j * RAM_BONUS)
		if not b_static:
			b.vel -= n * (j * RAM_KEEP)
		b.ram = 0.0
	return s

## The sudden-death share for a duel `duel_s` seconds old (0 below the grace;
## negative duel_s: no duel).
static func sudden(duel_s: float) -> float:
	if duel_s < SUDDEN_GRACE:
		return 0.0
	return clampf((duel_s - SUDDEN_GRACE) / SUDDEN_RAMP, 0.0, 1.0) * SUDDEN_MAX

## Every pair once (the host's step): [i, k, closing speed, rammer index or -1].
static func knock_all(states: Array, extra := 0.0) -> Array:
	var hits: Array = []
	for i in range(states.size()):
		for k in range(i + 1, states.size()):
			var a: SumoState = states[i]
			var b: SumoState = states[k]
			var ram := i if a.ram > 0.0 and b.ram <= 0.0 else (k if b.ram > 0.0 and a.ram <= 0.0 else -1)
			var s := knock(a, b, false, extra)
			if s > 0.0:
				hits.append([i, k, s, ram])
	return hits
