class_name CarPhysics
extends RefCounted
## Arcade top-down car handling, shared by every car an instance simulates
## (the local player, the host's bots, the time-trial reference run). Pure
## functions over a `CarState` so the same code drives humans, bots and the
## offline lap simulation that sets each track's medal times.
##
## Model (units: px, s, rad): velocity split into forward and lateral parts
## along the heading. Throttle pushes the forward part toward the top speed
## (soft cap), brakes stop then reverse, rolling and air drag slow a coasting
## car. Steering turns the heading directly at a rate that grows from zero
## at a standstill to full at ~150 px/s and eases off at top speed. Lateral
## grip bleeds the sideways speed away (road 9/s, drifting ~2/s, ice ~1/s),
## which is what makes the car slide, scrub and drift.
##
## Drift: hold the drift button while steering above DRIFT_MIN_SPEED. The
## drift locks to that side; steering widens or tightens it. Holding it
## charges three spark levels; releasing fires a mini-turbo (longer for
## higher levels). Bumping a wall or dropping below the minimum speed ends
## the drift and loses the charge.

const MAX_SPEED := 640.0
const ACCEL := 560.0
const BRAKE := 1150.0
const REVERSE_MAX := 230.0
const REVERSE_ACCEL := 420.0
const COAST_DRAG := 70.0
const AIR_DRAG := 0.12
## Yaw rate at full steering lock, before the speed curve (rad/s).
const STEER_RATE := 3.5
## Fraction of the steering rate left at top speed.
const STEER_HIGH := 0.62
const STEER_FULL_AT := 150.0
## Keyboard steering eases toward the target at this rate (per second).
const STEER_EASE := 7.5
## A held steering key at speed first turns at KEY_STEER_START of full lock
## and tightens to full over KEY_STEER_RAMP seconds (slowly rolling, it is
## full at once), so a sweeping corner can be held instead of tapped.
const KEY_STEER_START := 0.5
const KEY_STEER_RAMP := 0.45
## Lateral grip (exponential decay rate of sideways speed, per second).
const GRIP_ROAD := 9.0
const GRIP_OFFROAD := 4.5
const GRIP_DRIFT := 2.2
const GRIP_ICE := 0.9
const GRIP_OIL := 0.5
## Off-road (grass, sand): top speed share and extra slowdown above it.
const OFFROAD_SPEED := 0.55
const OFFROAD_DRAG := 2.6
const MUD_SPEED := 0.45
## Boost (pads, nitro, mini-turbo): top speed and extra push.
const BOOST_SPEED := 1.32
const BOOST_ACCEL := 1500.0
## Slipstream: a small top speed bonus once charged behind another car.
const SLIP_SPEED := 1.08
const SLIP_CHARGE := 0.7
## Drift.
const DRIFT_MIN_SPEED := 230.0
const DRIFT_KEEP_SPEED := 160.0
const DRIFT_STEER := 1.3
## The drift's arc as a share of its yaw: hands off DRIFT_NEUTRAL, steering
## into the drift tightens it up to DRIFT_TIGHT, away widens it down to
## DRIFT_WIDE (gentle sweepers can be drifted too). The arc follows the
## steering with a lag (DRIFT_LEAN_RATE per second), so slamming the stick
## into a corner does not spear the apex.
const DRIFT_NEUTRAL := 0.32
const DRIFT_TIGHT := 0.75
const DRIFT_WIDE := 0.08
const DRIFT_LEAN_RATE := 5.0
## Seconds of drifting for spark levels 1, 2, 3, and the mini-turbo each gives.
const DRIFT_LEVELS := [0.8, 1.7, 2.7]
const DRIFT_BOOSTS := [0.4, 0.85, 1.4]
## Walls: restitution of the inward speed and the scrape along them.
const WALL_BOUNCE := 0.3
const WALL_SCRAPE := 0.9
## Spin-out (oil, rocket): input ignored, the heading whirls round whole
## turns (fast, then slowing) and ends where it started, so a hit costs
## time but never leaves the car facing a wall. Speed bleeds meanwhile.
const SPIN_TURNS_OIL := 1.0
const SPIN_TURNS_ROCKET := 2.0
const SPIN_DRAG := 2.2
## Brief post-spin invulnerability so back-to-back oil/rockets can't chain-stun.
const SPIN_INVULN := 0.8
## Jumps: air time grows with speed; no steering or grip changes in the air.
const JUMP_MIN_SPEED := 260.0
## Body: two circles along the heading (collisions with cars and walls).
const HALF_LEN := 21.0
const HALF_WID := 11.0
const CIRCLE_R := 11.5
const CIRCLE_OFF := 10.0

## Surface kinds the track reports under a car.
enum Surface { ROAD, OFFROAD, ICE, OIL, MUD }

## One car's simulated state.
class CarState:
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var rot := 0.0
	var steer := 0.0          # smoothed -1..1 (drawn on the front wheels)
	var key_hold := 0.0       # seconds a steering key has been held (keyboard)
	var drift_lean := 0.0     # lagged steering into the drift, -1..1
	var drifting := false
	var drift_dir := 0
	var drift_time := 0.0
	var drift_level := 0
	var boost := 0.0          # seconds of boost left
	var spin := 0.0           # seconds of spin-out left
	var spin_total := 0.0     # length of this spin-out
	var spin_from := 0.0      # heading when it started (and when it ends)
	var spin_turns := 1.0
	var spin_invuln := 0.0    # post-spin invulnerability left (s)
	var air := 0.0            # seconds in the air left
	var air_total := 0.0
	var slip := 0.0           # slipstream charge 0..SLIP_CHARGE (+ hold)
	var surface := Surface.ROAD
	var braking := false
	var reversing := false
	var wall_hit := 0.0       # inward speed of the last wall contact (fx)
	var drift_boost_fired := 0  # level of a mini-turbo fired this step (fx)
	var level_up := 0           # spark level reached this step (fx)
	var landed := false         # touched down this step (fx)

	func forward() -> Vector2:
		return Vector2.from_angle(rot)

	func speed() -> float:
		return vel.dot(forward())

	func copy_from(o: CarState) -> void:
		pos = o.pos; vel = o.vel; rot = o.rot; steer = o.steer
		key_hold = o.key_hold; drift_lean = o.drift_lean
		drifting = o.drifting; drift_dir = o.drift_dir; drift_time = o.drift_time
		drift_level = o.drift_level; boost = o.boost; spin = o.spin; air = o.air
		spin_total = o.spin_total; spin_from = o.spin_from; spin_turns = o.spin_turns
		spin_invuln = o.spin_invuln
		air_total = o.air_total; slip = o.slip; surface = o.surface

	## The two collision circle centres.
	func circles() -> Array[Vector2]:
		var f := forward() * CIRCLE_OFF
		return [pos + f, pos - f]

## Driver intent for one step.
class CarInput:
	var throttle := 0.0   # 0..1
	var brake := 0.0      # 0..1 (brakes, then reverses)
	var steer := 0.0      # -1..1 (positive turns clockwise on screen)
	var drift := false    # held
	var analog := false   # steer from a stick: no easing

	func clear() -> void:
		throttle = 0.0; brake = 0.0; steer = 0.0; drift = false; analog = false

## Steering share at a forward speed (zero when parked, full from
## STEER_FULL_AT, easing to STEER_HIGH at top speed).
static func steer_factor(v: float) -> float:
	var a := absf(v)
	var low := clampf(a / STEER_FULL_AT, 0.0, 1.0)
	var high := lerpf(1.0, STEER_HIGH, clampf((a - STEER_FULL_AT) / (MAX_SPEED - STEER_FULL_AT), 0.0, 1.2))
	return low * high

## Tightest radius the car can hold at speed v without drifting.
static func min_radius(v: float) -> float:
	var w := STEER_RATE * steer_factor(v)
	return v / maxf(w, 0.001)

## Advances `c` by dt. `top_mult` scales the top speed (bot skill, catch-up).
static func step(c: CarState, inp: CarInput, dt: float, top_mult := 1.0) -> void:
	c.drift_boost_fired = 0
	c.level_up = 0
	c.landed = false
	var fwd := c.forward()
	var right := Vector2(-fwd.y, fwd.x)
	var vf := c.vel.dot(fwd)
	var vr := c.vel.dot(right)

	# Steering input (keyboard eases, sticks are direct).
	var want_steer := clampf(inp.steer, -1.0, 1.0)
	if inp.analog:
		c.steer = want_steer
		c.key_hold = 0.0
	else:
		if want_steer == 0.0 or signf(want_steer) != signf(c.steer) and c.steer != 0.0:
			c.key_hold = 0.0
		else:
			c.key_hold += dt
		var start := lerpf(1.0, KEY_STEER_START, clampf((absf(vf) - 150.0) / 300.0, 0.0, 1.0))
		want_steer *= lerpf(start, 1.0, clampf(c.key_hold / KEY_STEER_RAMP, 0.0, 1.0))
		c.steer = move_toward(c.steer, want_steer, STEER_EASE * dt)
	var controllable := c.spin <= 0.0 and c.air <= 0.0

	# Air: keep the momentum, no control.
	if c.air > 0.0:
		c.air -= dt
		c.pos += c.vel * dt
		if c.air <= 0.0:
			c.air = 0.0
			c.landed = true
			c.vel *= 0.95
		c.boost = maxf(0.0, c.boost - dt)
		c.spin_invuln = maxf(0.0, c.spin_invuln - dt)
		return

	# Spin-out: heading whirls, speed bleeds, no input.
	if c.spin > 0.0:
		c.spin = maxf(0.0, c.spin - dt)
		if c.spin <= 0.0:
			c.spin_invuln = SPIN_INVULN
		var k := 1.0 - c.spin / maxf(c.spin_total, 0.01)
		var turned := (1.0 - (1.0 - k) * (1.0 - k)) * TAU * c.spin_turns
		c.rot = wrapf(c.spin_from + turned * (1.0 if c.drift_dir >= 0 else -1.0), -PI, PI)
		c.vel *= exp(-SPIN_DRAG * dt)
		c.pos += c.vel * dt
		c.drifting = false
		c.drift_time = 0.0
		c.drift_level = 0
		c.boost = 0.0
		return

	# Top speed for this surface and state.
	var top := MAX_SPEED * top_mult
	var surface_top := 1.0
	match c.surface:
		Surface.OFFROAD: surface_top = OFFROAD_SPEED
		Surface.MUD: surface_top = MUD_SPEED
	if c.boost > 0.0:
		top *= BOOST_SPEED
		surface_top = maxf(surface_top, 0.9)  # a boost powers through grass
	elif c.slip >= SLIP_CHARGE:
		top *= SLIP_SPEED
	var limit := top * surface_top

	# Engine and brakes along the heading.
	c.braking = false
	c.reversing = false
	if controllable:
		# A boost pushes up to the boost top speed, never past it (the soft
		# cap alone let it run on to 2.4x top speed).
		if c.boost > 0.0 and vf < limit:
			vf = minf(vf + BOOST_ACCEL * dt, limit)
		if inp.throttle > 0.0 and vf >= -10.0:
			var share := clampf(vf / limit, 0.0, 1.0)
			vf += ACCEL * inp.throttle * (1.0 - share * share) * dt
		elif inp.throttle > 0.0:
			vf += BRAKE * inp.throttle * dt  # throttle while rolling back: brake
		if inp.brake > 0.0:
			if vf > 15.0:
				vf -= BRAKE * inp.brake * dt
				c.braking = true
			elif inp.throttle <= 0.0:
				vf = maxf(vf - REVERSE_ACCEL * inp.brake * dt, -REVERSE_MAX)
				c.reversing = vf < -5.0
	# Drag: rolling, air, and the soft cap above the surface's top speed.
	var coast := COAST_DRAG if inp.throttle <= 0.0 or not controllable else COAST_DRAG * 0.25
	vf = move_toward(vf, 0.0, coast * dt)
	vf -= vf * AIR_DRAG * dt * absf(vf) / MAX_SPEED
	if vf > limit:
		var over_rate := OFFROAD_DRAG if surface_top < 1.0 else 1.6
		vf = limit + (vf - limit) * exp(-over_rate * dt)

	# Drift state.
	if c.drifting:
		if not inp.drift or vf < DRIFT_KEEP_SPEED:
			if inp.drift == false and c.drift_level > 0:
				c.boost = maxf(c.boost, DRIFT_BOOSTS[c.drift_level - 1])
				c.drift_boost_fired = c.drift_level
			c.drifting = false
			c.drift_time = 0.0
			c.drift_level = 0
	elif inp.drift and absf(c.steer) > 0.35 and vf > DRIFT_MIN_SPEED and controllable:
		c.drifting = true
		c.drift_dir = 1 if c.steer > 0.0 else -1
		c.drift_time = 0.0
		c.drift_level = 0
		c.drift_lean = 0.0
	if c.drifting:
		c.drift_lean = move_toward(c.drift_lean, clampf(c.steer * c.drift_dir, -1.0, 1.0), DRIFT_LEAN_RATE * dt)
		# Leaning into the drift tightens it and charges a little faster.
		c.drift_time += dt * (0.9 + 0.3 * clampf(c.drift_lean, 0.0, 1.0))
		var lvl := 0
		for i in range(DRIFT_LEVELS.size()):
			if c.drift_time >= DRIFT_LEVELS[i]:
				lvl = i + 1
		if lvl > c.drift_level:
			c.drift_level = lvl
			c.level_up = lvl

	# Turning.
	var dir := 1.0 if vf >= 0.0 else -1.0
	var yaw := 0.0
	if c.drifting:
		yaw = c.drift_dir * drift_amount(c.drift_lean) * STEER_RATE * DRIFT_STEER * steer_factor(vf)
	else:
		yaw = c.steer * STEER_RATE * steer_factor(vf) * dir
	c.rot = wrapf(c.rot + yaw * dt, -PI, PI)

	# Grip: bleed the sideways speed.
	var grip := GRIP_ROAD
	match c.surface:
		Surface.OFFROAD: grip = GRIP_OFFROAD
		Surface.ICE: grip = GRIP_ICE
		Surface.OIL: grip = GRIP_OIL
		Surface.MUD: grip = GRIP_OFFROAD
	if c.drifting:
		grip = minf(grip, GRIP_DRIFT)
	vr *= exp(-grip * dt)

	# Rebuild the velocity on the new heading: forward speed follows the
	# nose (arcade), the leftover sideways speed is the slide.
	var nf := c.forward()
	var nr := Vector2(-nf.y, nf.x)
	c.vel = nf * vf + nr * vr
	c.pos += c.vel * dt
	c.boost = maxf(0.0, c.boost - dt)
	c.spin_invuln = maxf(0.0, c.spin_invuln - dt)

## The drift arc (share of the drift yaw) for a lean into the drift -1..1.
static func drift_amount(lean: float) -> float:
	if lean >= 0.0:
		return DRIFT_NEUTRAL + lean * (DRIFT_TIGHT - DRIFT_NEUTRAL)
	return DRIFT_NEUTRAL + lean * (DRIFT_NEUTRAL - DRIFT_WIDE)

## The lean into the drift that gives arc `amount` (the inverse, clamped).
static func drift_lean_for(amount: float) -> float:
	if amount >= DRIFT_NEUTRAL:
		return clampf((amount - DRIFT_NEUTRAL) / (DRIFT_TIGHT - DRIFT_NEUTRAL), 0.0, 1.0)
	return clampf((amount - DRIFT_NEUTRAL) / (DRIFT_NEUTRAL - DRIFT_WIDE), -1.0, 0.0)

## Pushes the car back inside the walls. `inward` is the unit normal at the
## contact pointing back toward the road, `depth` how far past the wall the
## car's body is. Returns the inward speed it hit with.
static func hit_wall(c: CarState, inward: Vector2, depth: float) -> float:
	c.pos += inward * depth
	var vn := c.vel.dot(inward)
	if vn >= 0.0:
		return 0.0
	var tangent := c.vel - inward * vn
	c.vel = tangent * WALL_SCRAPE - inward * vn * WALL_BOUNCE
	# Glancing hits turn the nose along the wall, so the car does not stick.
	var along := tangent.normalized() if tangent.length() > 20.0 else Vector2.ZERO
	if along != Vector2.ZERO:
		var target := along.angle()
		var diff := wrapf(target - c.rot, -PI, PI)
		if absf(diff) < PI * 0.5:
			c.rot = wrapf(c.rot + diff * 0.18, -PI, PI)
	if -vn > 120.0 and c.drifting:
		c.drifting = false
		c.drift_time = 0.0
		c.drift_level = 0
	c.wall_hit = -vn
	return -vn

## Car-on-car: pushes `c` out of `other` (which this instance does not move
## when it is someone else's car) and trades the closing speed like equal
## masses. `share` is how much of the separation `c` takes (1 when the other
## car is remote, 0.5 when both are simulated here). Returns the impact speed.
static func bump(c: CarState, other_pos: Vector2, other_rot: float, other_vel: Vector2, share := 1.0) -> float:
	var mine := c.circles()
	var of := Vector2.from_angle(other_rot) * CIRCLE_OFF
	var theirs: Array[Vector2] = [other_pos + of, other_pos - of]
	var best_depth := 0.0
	var best_n := Vector2.ZERO
	for a in mine:
		for b in theirs:
			var d := a - b
			var dist := d.length()
			var depth := CIRCLE_R * 2.0 - dist
			if depth > best_depth:
				best_depth = depth
				best_n = d / dist if dist > 0.01 else Vector2.RIGHT.rotated(c.rot + PI * 0.5)
	if best_depth <= 0.0:
		return 0.0
	c.pos += best_n * best_depth * share
	var rel := (c.vel - other_vel).dot(best_n)
	if rel >= 0.0:
		return 0.0
	# Equal masses, a little bouncy: each takes half the exchange.
	c.vel -= best_n * rel * 0.5 * 1.35
	if c.drifting and -rel > 200.0:
		c.drift_time *= 0.5
	return -rel

## Starts a jump if fast enough (ramps): air time grows with speed.
static func launch(c: CarState) -> bool:
	if c.air > 0.0 or c.spin > 0.0:
		return false
	var v := c.speed()
	if v < JUMP_MIN_SPEED:
		return false
	c.air_total = 0.28 + 0.45 * clampf(v / MAX_SPEED, 0.0, 1.3)
	c.air = c.air_total
	c.drifting = false
	c.drift_time = 0.0
	c.drift_level = 0
	return true

## True while spinning or in post-spin invulnerability.
static func spin_immune(c: CarState) -> bool:
	return c.spin > 0.0 or c.spin_invuln > 0.0

## Spin-out (oil: `hard` false; rocket: true, nearly stops the car).
static func spin_out(c: CarState, hard: bool) -> void:
	if spin_immune(c):
		return
	c.spin = 1.25 if hard else 0.9
	c.spin_total = c.spin
	# Spin from the way the car is travelling, so it ends pointing down the road.
	c.spin_from = c.vel.angle() if c.vel.length() > 60.0 else c.rot
	c.spin_turns = SPIN_TURNS_ROCKET if hard else SPIN_TURNS_OIL
	c.drift_dir = 1 if randf() < 0.5 else -1
	if hard:
		c.vel *= 0.25
	c.drifting = false
	c.drift_time = 0.0
	c.drift_level = 0
	c.boost = 0.0

## Air height 0..1 for drawing (a hop).
static func air_height(c: CarState) -> float:
	if c.air <= 0.0 or c.air_total <= 0.0:
		return 0.0
	var t := 1.0 - c.air / c.air_total
	return sin(t * PI)
