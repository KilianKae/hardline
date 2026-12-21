class_name MarblePhysics
extends RefCounted
## Dropline's marble physics: a fixed-step sphere sim against a
## MarbleCourse, the same code on the host (authority over every marble) and
## on each client (predicting its own marble, replaying unacknowledged
## inputs after every snapshot). No engine physics, no randomness: the same
## state, input and time give the same result.
##
## The feel is a trackball's: the stick or keys push the marble (an
## acceleration, never a velocity), slopes pull it downhill, rolling drag is
## light, so it keeps its momentum and you steer by leaning against it.
## Marbles bounce off each other with equal masses: the normal parts of
## their velocities swap (with a little extra kick), so a fast marble
## sends a slow one flying and bumping rivals off the edge is a tactic.

const DT := 1.0 / 60.0
const RADIUS := 0.5
const GRAVITY := 24.0
## Push acceleration on the ground, in the air (m/s²).
const PUSH := 16.0
const PUSH_AIR := 3.5
## Pushing adds no more speed along the way you roll above this (slopes can).
const PUSH_CAP := 10.5
## Pushing against the roll brakes this much harder.
const BRAKE_MULT := 1.35
## Rolling drag (share of ground speed per second) and air drag.
const ROLL_DRAG := 0.42
const AIR_DRAG := 0.05
const MAX_SPEED := 26.0
## Slick ice: pushing and drag shrink to these shares.
const ICE_PUSH := 0.28
const ICE_DRAG := 0.12
## Course bounce: impacts slower than this stick (no jitter), faster bounce.
const BOUNCE_MIN := 3.0
const BOUNCE := 0.38
## Marble on marble: restitution and the least separating speed of a knock.
const KNOCK := 0.92
const KNOCK_MIN := 2.2
## Below the course's floor here by this much: fallen.
const FALL_DEPTH := 5.0
## Seconds from falling to the respawn, and of ghosting after it (no knocks).
const RESPAWN_DELAY := 1.1
const GHOST_TIME := 1.25
## Finished marbles coast to a stop.
const FINISH_DRAG := 2.5
## Short-cooldown hop (clears sweepers, skips gaps, counterplays bumps).
const HOP_IMPULSE := 9.2
const HOP_COOLDOWN := 1.1
## Speed-pad boost strip acceleration and target speed cap.
const BOOST_ACCEL := 28.0
const BOOST_CAP := 19.5

# Events of the last step (MarbleState.events).
const EV_CHECKPOINT := 1
const EV_FINISH := 2
const EV_FALL := 4
const EV_RESPAWN := 8
const EV_LAND := 16
const EV_SWEPT := 32
const EV_HOP := 64
const EV_BOOST := 128

## Input buttons (MB_INPUT's third number): reset and hop.
const BTN_RESET := 1
const BTN_HOP := 2

# Row / state flags.
const F_FINISHED := 1
const F_FROZEN := 2
const F_GROUNDED := 4
const F_SLICK := 8

class MarbleState:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	## Checkpoints passed this course (0..gate_count).
	var cp := 0
	## Nearest centre-line sample (progress).
	var idx := 0
	## Seconds since falling off (-1: on the course).
	var fall := -1.0
	## Seconds of no knocks left (just respawned or started).
	var ghost := 0.0
	var finished := false
	## Held in place (countdown).
	var frozen := false
	var grounded := false
	var slick := false
	## Seconds until the next hop is allowed.
	var hop_cd := 0.0
	## Forward direction of a boost pad touched this step (zero: none).
	var boost_dir := Vector3.ZERO
	## Lateral lane for respawns (the start slot).
	var slot := 0
	## Last step's events (EV_*) and its hardest landing (m/s).
	var events := 0
	var impact := 0.0

	func copy() -> MarbleState:
		var s := MarbleState.new()
		s.pos = pos
		s.vel = vel
		s.cp = cp
		s.idx = idx
		s.fall = fall
		s.ghost = ghost
		s.finished = finished
		s.frozen = frozen
		s.grounded = grounded
		s.slick = slick
		s.hop_cd = hop_cd
		s.slot = slot
		return s

	func flags() -> int:
		var f := 0
		if finished: f |= F_FINISHED
		if frozen: f |= F_FROZEN
		if grounded: f |= F_GROUNDED
		if slick: f |= F_SLICK
		return f

	func set_flags(f: int) -> void:
		finished = f & F_FINISHED != 0
		frozen = f & F_FROZEN != 0
		grounded = f & F_GROUNDED != 0
		slick = f & F_SLICK != 0

	func falling() -> bool:
		return fall >= 0.0

	## Can knock and be knocked.
	func solid() -> bool:
		return fall < 0.0 and ghost <= 0.0 and not frozen

## Places a marble (start, new course): still, on the course.
static func place(st: MarbleState, course: MarbleCourse, pos: Vector3, slot: int) -> void:
	st.pos = pos
	st.vel = Vector3.ZERO
	st.cp = 0
	st.idx = course.nearest(pos, course.start.path_i, 40, 40)
	st.fall = -1.0
	st.ghost = 0.0
	st.finished = false
	st.grounded = false
	st.slick = false
	st.hop_cd = 0.0
	st.boost_dir = Vector3.ZERO
	st.slot = slot
	st.events = 0

## One fixed step. `push` is the stick in world xz (length <= 1), `t` the
## course clock (sweepers turn by it), `buttons` BTN_* bits.
static func step(st: MarbleState, push: Vector2, dt: float, course: MarbleCourse, t: float, buttons := 0) -> void:
	st.events = 0
	st.impact = 0.0
	st.boost_dir = Vector3.ZERO
	st.ghost = maxf(0.0, st.ghost - dt)
	st.hop_cd = maxf(0.0, st.hop_cd - dt)
	if st.frozen:
		st.vel = Vector3.ZERO
		return
	if buttons & BTN_RESET and st.fall < 0.0 and not st.finished:
		# Stuck or lost: back to the last checkpoint a little sooner than a fall.
		st.fall = RESPAWN_DELAY * 0.6
		st.events |= EV_FALL
	if st.fall >= 0.0:
		st.fall += dt
		st.vel.y -= GRAVITY * dt
		st.vel *= 1.0 - AIR_DRAG * dt
		st.pos += st.vel * dt
		if st.fall >= RESPAWN_DELAY:
			_respawn(st, course)
		return
	if buttons & BTN_HOP and st.grounded and st.hop_cd <= 0.0 and not st.finished:
		st.vel.y = maxf(st.vel.y, HOP_IMPULSE)
		st.grounded = false
		st.hop_cd = HOP_COOLDOWN
		st.events |= EV_HOP
	if push.length_squared() > 1.0:
		push = push.normalized()
	if st.finished:
		push = Vector2.ZERO
	var a := Vector3(push.x, 0.0, push.y)
	var hv := Vector3(st.vel.x, 0.0, st.vel.z)
	var speed := hv.length()
	if st.grounded:
		var k := PUSH * (ICE_PUSH if st.slick else 1.0)
		if speed > 0.5:
			var along := a.dot(hv / speed)
			if along < 0.0:
				# Leaning against the roll brakes harder.
				a += (hv / speed) * (along * (BRAKE_MULT - 1.0))
			elif speed > PUSH_CAP:
				a -= (hv / speed) * along
		a *= k
	else:
		a *= PUSH_AIR
	st.vel += a * dt
	st.vel.y -= GRAVITY * dt
	if st.grounded:
		var drag := ROLL_DRAG * (ICE_DRAG if st.slick else 1.0)
		if st.finished:
			drag = FINISH_DRAG
		var f := maxf(0.0, 1.0 - drag * dt)
		st.vel.x *= f
		st.vel.z *= f
	else:
		st.vel *= 1.0 - AIR_DRAG * dt
	if st.vel.length_squared() > MAX_SPEED * MAX_SPEED:
		st.vel = st.vel.normalized() * MAX_SPEED
	# Substeps keep fast marbles from tunnelling through thin pieces.
	var travel := st.vel.length() * dt
	var n := clampi(int(ceil(travel / (RADIUS * 0.6))), 1, 4)
	var was_grounded := st.grounded
	st.grounded = false
	st.slick = false
	var sub := dt / n
	for _i in range(n):
		st.pos += st.vel * sub
		_collide_course(st, course, t)
	if st.boost_dir != Vector3.ZERO and not st.finished:
		var bdir := Vector3(st.boost_dir.x, 0.0, st.boost_dir.z).normalized()
		if bdir.length_squared() > 0.5:
			var along := st.vel.dot(bdir)
			if along < BOOST_CAP:
				st.vel += bdir * minf(BOOST_ACCEL * dt, BOOST_CAP - along)
				st.events |= EV_BOOST
	if not was_grounded and st.grounded and st.impact > 4.0:
		st.events |= EV_LAND
	_track(st, course)

static func _collide_course(st: MarbleState, course: MarbleCourse, t: float) -> void:
	var r := RADIUS
	for pass_i in range(2):
		var hit := false
		for item in course.near_sphere(st.pos, r):
			var box: MarbleCourse.Box
			var surf_v := Vector3.ZERO
			var sw: MarbleCourse.Sweeper = null
			if item is MarbleCourse.Sweeper:
				sw = item
				box = sw.box_at(t)
			else:
				box = item
			var p := st.pos
			if p.x < box.lo.x - r or p.x > box.hi.x + r or p.y < box.lo.y - r or p.y > box.hi.y + r or p.z < box.lo.z - r or p.z > box.hi.z + r:
				continue
			var c := box.closest(p)
			var d := p - c
			var dist2 := d.length_squared()
			if dist2 >= r * r:
				continue
			var nrm: Vector3
			var depth: float
			if dist2 > 1e-10:
				var dist := sqrt(dist2)
				nrm = d / dist
				depth = r - dist
			else:
				var po: Array = box.push_out(p)
				nrm = po[0]
				depth = float(po[1]) + r
			if sw != null:
				surf_v = sw.velocity_at(c)
				st.events |= EV_SWEPT
			st.pos += nrm * depth
			var rel := st.vel - surf_v
			var vn := rel.dot(nrm)
			if vn < 0.0:
				var e := BOUNCE if -vn > BOUNCE_MIN else 0.0
				rel -= nrm * (vn * (1.0 + e))
				st.vel = rel + surf_v
				if nrm.y > 0.55:
					st.impact = maxf(st.impact, -vn)
			if nrm.y > 0.55:
				st.grounded = true
				if box.surface == MarbleCourse.SLICK:
					st.slick = true
				elif box.surface == MarbleCourse.BOOST:
					st.boost_dir = box.basis.z
			hit = true
		if not hit:
			break

static func _track(st: MarbleState, course: MarbleCourse) -> void:
	st.idx = course.nearest(st.pos, st.idx)
	if st.pos.y < course.floor_at(st.idx) - FALL_DEPTH:
		st.fall = 0.0
		st.events |= EV_FALL
		return
	if st.finished:
		return
	var gates := course.gate_count()
	if st.cp < gates:
		var g: MarbleCourse.Gate = course.checkpoints[st.cp]
		if _passed(st, g):
			st.cp += 1
			st.events |= EV_CHECKPOINT
	elif _passed(st, course.finish):
		st.finished = true
		st.events |= EV_FINISH

## Over the gate's line, on its side of the course (within its width).
static func _passed(st: MarbleState, g: MarbleCourse.Gate) -> bool:
	if st.idx < g.path_i - 1:
		return false
	var rel := st.pos - g.pos
	if rel.dot(g.dir) < 0.0:
		return false
	var right := Vector3.UP.cross(g.dir)
	return absf(rel.dot(right)) < g.width * 0.5 + 1.5 and absf(rel.y) < 4.0

static func _respawn(st: MarbleState, course: MarbleCourse) -> void:
	st.pos = course.respawn(st.cp, st.slot)
	st.vel = Vector3.ZERO
	st.idx = course.respawn_index(st.cp)
	st.fall = -1.0
	st.ghost = GHOST_TIME
	st.grounded = false
	st.hop_cd = 0.0
	st.events |= EV_RESPAWN

## Knocks two marbles apart (equal masses). Moves only `a` when `b_static`
## (a client predicting its own marble against a remote one it can't push).
## Returns the closing speed of the knock (0: none).
static func knock(a: MarbleState, b: MarbleState, b_static := false) -> float:
	if not a.solid() or not b.solid():
		return 0.0
	var d := b.pos - a.pos
	var dist2 := d.length_squared()
	var reach := RADIUS * 2.0
	if dist2 >= reach * reach or dist2 < 1e-8:
		return 0.0
	var dist := sqrt(dist2)
	var n := d / dist
	var overlap := reach - dist
	if b_static:
		a.pos -= n * overlap
	else:
		a.pos -= n * (overlap * 0.5)
		b.pos += n * (overlap * 0.5)
	var closing := (a.vel - b.vel).dot(n)
	if closing <= 0.0:
		return 0.0
	# Equal masses: each takes half the impulse; a knock always separates
	# at KNOCK_MIN at least so even a slow nudge pushes.
	var j := maxf(closing * (1.0 + KNOCK) * 0.5, (closing + KNOCK_MIN) * 0.5)
	a.vel -= n * j
	if not b_static:
		b.vel += n * j
	return closing

## Every pair once (the host's step).
static func knock_all(states: Array) -> Array:
	var hits: Array = []
	for i in range(states.size()):
		for k in range(i + 1, states.size()):
			var s := knock(states[i], states[k])
			if s > 0.0:
				hits.append([i, k, s])
	return hits

## Total momentum (tests).
static func momentum(states: Array) -> Vector3:
	var m := Vector3.ZERO
	for s: MarbleState in states:
		m += s.vel
	return m
