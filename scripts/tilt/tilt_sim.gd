class_name TiltSim
extends RefCounted
## One Tiltline machine, simulated: two motors drive the ends of a steel rod
## up and down their guide rails, and a steel ball rolls along the rod while
## it leans back against the playfield. Units are metres and seconds.
##
## The physics, step by step (240 Hz):
## - Each motor follows its stick with a very short spin-up (MOTOR_ACCEL)
##   up to MOTOR_SPEED, and stops quicker still (MOTOR_BRAKE: a geared DC
##   motor's gearbox holds the load); the rod's ends may differ by at most
##   MAX_DIFF (its pivots).
## - The playfield leans back LEAN from vertical, so gravity in its plane is
##   g·cos(LEAN). A solid ball rolling without slipping on the tilted rod
##   accelerates at 5/7·g·sin(θ). The rod's own vertical acceleration under
##   the ball adds to g (lifting hard presses the ball on, dropping lightens it).
## - Rolling resistance and a little air drag; the side walls bounce it back.
## - Over a hole the ball tips into it: the board no longer holds it up
##   behind its centre, and the rim edge it now rests on pushes it toward
##   the hole's middle. Pressed onto the board by g·sin(LEAN), a ball whose
##   centre is e inside the rim feels g·sin(LEAN)·e/sqrt(r² - e²) toward the
##   hole's centre (r: the ball's radius); the part along the rod rolls it.
##   Nothing pulls before its centre is over the hole, and once it is
##   CAPTURE_IN inside the rim it drops in.
## - A sunk ball returns along the tray under the playfield while both
##   motors run the rod back down, then rolls in from the left feeder.
##
## The machine also keeps the game: target (1..10), bonus, balls, score,
## board number. The owner's machine is authoritative for what it predicts;
## the host checks each claim (TiltServer) and its score wins.

enum Ball { ON_BAR, SINKING, RETURNING, OVER }

const W := 0.46
const H := 0.96
const BALL_R := 0.0127
## A target hole's radius (plain holes are 17-21 mm: TiltBoard.radii).
const HOLE_R := 0.016
const ROD_R := 0.004
const BAR_MIN := 0.03
const BAR_MAX := 0.93
const MAX_DIFF := 0.2
const MOTOR_SPEED := 0.17
## Geared DC motors: up to speed in about 20 ms, stopped in about 19 ms (the
## gearbox holds the load). The brake stays just under gravity along the
## board (G_PLANE), so stopping a lift never throws the ball off the rod.
## Crisp motors matter for the keyboard, whose keys are on/off like the real
## machine's microswitch sticks: with a soft 70 ms spin-up, a key-driven
## player missed 8 times as often (docs/playtest/tiltline.md).
const MOTOR_ACCEL := 8.0
const MOTOR_BRAKE := 9.0
## Playfield lean back from vertical (14°), and gravity in its plane.
const LEAN := 0.2443
const G_PLANE := 9.519
const ROLL := 5.0 / 7.0
const ROLL_DRAG := 0.035
const AIR := 0.12
const WALL_E := 0.32
## The ball falls in once its centre is this far inside a hole's rim. It
## only takes a little: tipping back into the hole, it rolls off the back
## of the rod (which sits in front of the board), and nothing then holds it.
const CAPTURE_IN := 0.15 * BALL_R
## The rims are turned with a small bevel: the tip starts this far out.
const RIM_OUT := 0.0005
## Gravity pressing the ball onto the leaning board: g·sin(LEAN).
const G_NORMAL := 2.373
const SINK_TIME := 0.42
## The ball's trip down the return tray before it can roll in again.
const RETURN_TIME := 1.3
const FEED_SPEED := 0.07
const STEP := 1.0 / 240.0

const BALLS := 3
const MAX_BALLS := 5
## Scoring: star n on board b pays n·100·b plus its bonus. The bonus of
## star n starts at BONUS_BASE + BONUS_STEP·n (the higher stars are harder,
## and take longer to climb to) and drains BONUS_DRAIN a second down to
## BONUS_FLOOR, but only while the ball is on the rod: it waits while the
## machine winds the rod down and feeds a ball back.
const BONUS_BASE := 400.0
const BONUS_STEP := 100.0
const BONUS_FLOOR := 100.0
const BONUS_DRAIN := 25.0
const CLEAR_BONUS := 3000

var board: TiltBoard
var seed := 1
## Which board generator (TiltBoard.GEN fresh, 1 classic): from the setup.
var gen := TiltBoard.GEN
## Rod end heights (centre line at the rails) and their speeds.
var left := BAR_MIN
var right := BAR_MIN
var v_left := 0.0
var v_right := 0.0
var _a_left := 0.0
var _a_right := 0.0
## The ball: x of its centre and speed along the rod.
var u := BALL_R + 0.01
var vs := 0.0
var ball := Ball.ON_BAR
var sink_hole := -1
var sink_t := 0.0
var return_t := 0.0
var return_from := Vector2.ZERO
## 0..1: how far the ball has dipped into a rim (drawing).
var rim_depth := 0.0
var rim_hole := -1
## Ball spin about its axis, for drawing (radians).
var spin := 0.0
var target := 1
var bonus := bonus_start(1)
var balls := BALLS
var score := 0
## Practice (warm-up): a lost ball is given straight back, nothing scores.
var practice := false
## Points per star are multiplied by this: 2 in the FRENZY (the round's last
## TiltServer.FRENZY seconds; the scene sets it, the host counts it too).
var mult := 1
## Events since the owner last read them: ["wall", speed], ["drop", hole,
## kind], ["target", star, bonus, points, code, at], ["miss", kind, balls,
## code, at], ["clear", next_board], ["over", score], ["fed"].
var events: Array = []
var _acc := 0.0

func _init(board_seed := 1, generator := TiltBoard.GEN) -> void:
	seed = board_seed
	gen = generator
	board = TiltBoard.make(seed, 1, gen)

## A new game on board 1 of `board_seed` (generator `generator`, or the
## one it had when 0).
func reset(board_seed: int, is_practice := false, generator := 0) -> void:
	seed = board_seed
	if generator > 0:
		gen = generator
	board = TiltBoard.make(seed, 1, gen)
	practice = is_practice
	left = BAR_MIN
	right = BAR_MIN
	v_left = 0.0
	v_right = 0.0
	u = BALL_R + 0.01
	vs = FEED_SPEED
	ball = Ball.ON_BAR
	sink_hole = -1
	target = 1
	bonus = bonus_start(1)
	balls = BALLS
	score = 0
	rim_depth = 0.0
	events.clear()

func board_number() -> int:
	return board.number

## Target and board in one int for the wire: board * 16 + target.
func code() -> int:
	return board.number * 16 + target

static func bonus_start(star: int) -> float:
	return BONUS_BASE + BONUS_STEP * star

static func star_points(star: int, board_no: int) -> int:
	return star * 100 * maxi(1, board_no)

## How long the bonus waits after a ball drops at `at`: the drop, then the
## rod winding down from there (at least the tray's roll) before the feed.
static func hold_time(at: Vector2) -> float:
	return SINK_TIME + maxf(RETURN_TIME, maxf(0.0, at.y - BAR_MIN) / MOTOR_SPEED + 0.15)

static func slope_sin(l: float, r: float) -> float:
	var d := r - l
	return d / sqrt(W * W + d * d)

func bar_y(x: float) -> float:
	return lerpf(left, right, x / W)

## The ball's centre on the playfield (metres).
func ball_pos() -> Vector2:
	match ball:
		Ball.SINKING:
			return board.holes[sink_hole] if sink_hole >= 0 else Vector2(u, bar_y(u))
		Ball.RETURNING:
			return return_from
	var d := right - left
	var cos_t := W / sqrt(W * W + d * d)
	return Vector2(u, bar_y(u) + (BALL_R + ROD_R) / cos_t)

## Advance by dt with stick inputs in [-1, 1] (up positive).
func step(dt: float, in_left: float, in_right: float) -> void:
	_acc += minf(dt, 0.1)
	while _acc >= STEP:
		_acc -= STEP
		_tick(STEP, clampf(in_left, -1.0, 1.0), clampf(in_right, -1.0, 1.0))

func _tick(dt: float, in_l: float, in_r: float) -> void:
	if ball == Ball.OVER:
		in_l = 0.0
		in_r = 0.0
	elif ball == Ball.RETURNING or ball == Ball.SINKING:
		# The machine runs the rod back down by itself.
		in_l = -1.0 if ball == Ball.RETURNING else 0.0
		in_r = in_l
	if ball == Ball.ON_BAR:
		bonus = maxf(BONUS_FLOOR, bonus - BONUS_DRAIN * dt)
	_motors(dt, in_l, in_r)
	match ball:
		Ball.ON_BAR:
			_roll(dt)
		Ball.SINKING:
			sink_t += dt
			if sink_t >= SINK_TIME:
				_sunk()
		Ball.RETURNING:
			return_t += dt
			if return_t >= RETURN_TIME and left <= BAR_MIN + 0.0005 and right <= BAR_MIN + 0.0005:
				ball = Ball.ON_BAR
				u = BALL_R + 0.004
				vs = FEED_SPEED
				_event(["fed"])

func _motors(dt: float, in_l: float, in_r: float) -> void:
	var old_l := v_left
	var old_r := v_right
	v_left = _motor_toward(v_left, in_l * MOTOR_SPEED, dt)
	v_right = _motor_toward(v_right, in_r * MOTOR_SPEED, dt)
	var nl := left + v_left * dt
	var nr := right + v_right * dt
	if nl < BAR_MIN or nl > BAR_MAX:
		nl = clampf(nl, BAR_MIN, BAR_MAX)
		v_left = 0.0
	if nr < BAR_MIN or nr > BAR_MAX:
		nr = clampf(nr, BAR_MIN, BAR_MAX)
		v_right = 0.0
	# The rod's pivots: the ends can only be MAX_DIFF apart. The end that
	# moved into the limit stops there.
	if absf(nl - nr) > MAX_DIFF:
		if absf(nl - left) >= absf(nr - right):
			nl = nr + signf(nl - nr) * MAX_DIFF
			v_left = 0.0
		else:
			nr = nl + signf(nr - nl) * MAX_DIFF
			v_right = 0.0
	_a_left = (v_left - old_l) / dt
	_a_right = (v_right - old_r) / dt
	left = nl
	right = nr

## Spin up at MOTOR_ACCEL; slow down (or reverse through zero) at MOTOR_BRAKE.
static func _motor_toward(v: float, want: float, dt: float) -> float:
	var slowing := absf(want) < absf(v) or signf(want) != signf(v)
	if slowing and v != 0.0:
		var stopped := move_toward(v, 0.0 if signf(want) != signf(v) else want, MOTOR_BRAKE * dt)
		if stopped != 0.0 or signf(want) == signf(v):
			return stopped
		return move_toward(0.0, want, MOTOR_ACCEL * dt)
	return move_toward(v, want, MOTOR_ACCEL * dt)

func _roll(dt: float) -> void:
	var d := right - left
	var rod_len := sqrt(W * W + d * d)
	var sin_t := d / rod_len
	var cos_t := W / rod_len
	var a_bar := lerpf(_a_left, _a_right, clampf(u / W, 0.0, 1.0))
	var g := maxf(0.5, G_PLANE + a_bar)
	var a := -ROLL * g * sin_t
	# Rims: dip toward the nearest open hole; fall in inside the capture ring.
	var c := Vector2(u, bar_y(u) + (BALL_R + ROD_R) / cos_t)
	var tangent := Vector2(cos_t, sin_t)
	rim_depth = 0.0
	rim_hole = -1
	var holes := board.holes
	var radii := board.radii
	for i in range(holes.size()):
		var h := holes[i]
		var rim := radii[i] + RIM_OUT
		var dy := h.y - c.y
		if dy > rim or dy < -rim:
			continue
		var dx := h.x - c.x
		if dx > rim or dx < -rim:
			continue
		var dist := sqrt(dx * dx + dy * dy)
		var capture := radii[i] - CAPTURE_IN
		if dist < capture:
			_capture(i)
			return
		if dist < rim:
			var depth := (rim - dist) / (rim - capture)
			var e := rim - dist
			var pull := G_NORMAL * e / sqrt(BALL_R * BALL_R - e * e)
			a += pull * Vector2(dx, dy).dot(tangent) / maxf(dist, 0.0001)
			if depth > rim_depth:
				rim_depth = depth
				rim_hole = i
	# Rolling resistance (more while dipped into a rim) and air.
	var drag := ROLL_DRAG * (1.0 + 1.5 * rim_depth)
	if absf(vs) < 0.004 and absf(a) <= drag * g / G_PLANE * 1.2:
		vs = 0.0
	else:
		vs += a * dt
		vs -= signf(vs) * minf(absf(vs), drag * dt)
		vs -= vs * AIR * dt
	u += vs * cos_t * dt
	spin += vs * dt / BALL_R
	var lo := BALL_R
	var hi := W - BALL_R
	if u < lo or u > hi:
		u = clampf(u, lo, hi)
		if absf(vs) > 0.03:
			_event(["wall", absf(vs)])
		vs = -vs * WALL_E

func _capture(i: int) -> void:
	ball = Ball.SINKING
	sink_hole = i
	sink_t = 0.0
	vs = 0.0
	rim_depth = 1.0
	_event(["drop", i, board.kinds[i]])

func _sunk() -> void:
	var kind := board.kinds[sink_hole]
	return_from = board.holes[sink_hole]
	var code_then := code()
	if kind == target:
		var b := int(bonus)
		var pts := (star_points(target, board.number) + b) * mult
		if not practice:
			score += pts
		_event(["target", target, b, pts, code_then, return_from])
		target += 1
		bonus = bonus_start(mini(target, TiltBoard.TARGETS))
		if target == 5:
			TiltBoard.prefetch(seed, board.number + 1, gen)
		if target > TiltBoard.TARGETS:
			if not practice:
				score += CLEAR_BONUS
				balls = mini(balls + 1, MAX_BALLS)
			var next := board.number + 1
			board = TiltBoard.make(seed, next, gen)
			target = 1
			bonus = bonus_start(1)
			_event(["clear", next])
	else:
		if not practice:
			balls -= 1
		_event(["miss", kind, balls, code_then, return_from])
	sink_hole = -1
	if balls <= 0:
		ball = Ball.OVER
		_event(["over", score])
		return
	ball = Ball.RETURNING
	return_t = 0.0

## A rival's star bumps this cabinet (TiltServer's JOLT): the ball is kicked
## along the rod at this speed (m/s), `dir` -1 left or +1 right. Measured
## with the human models so keys and pad lose about the same share more
## (docs/playtest/tiltline.md, R4-1).
static var jolt_speed := 0.06

## Kick the ball along the rod (only while it is on the rod).
## `power > 1.0` (3-star streak jolt) hits harder and nudges the rod into a slight tilt.
func jolt(dir: float, power := 1.0) -> bool:
	if ball != Ball.ON_BAR:
		return false
	var d := signf(dir)
	if d == 0.0:
		d = 1.0
	vs += d * jolt_speed * power
	if power > 1.1:
		var nudge := 0.008 * d
		var nl := clampf(left + nudge, BAR_MIN, BAR_MAX)
		var nr := clampf(right - nudge, BAR_MIN, BAR_MAX)
		if absf(nl - nr) <= MAX_DIFF:
			left = nl
			right = nr
	_event(["jolted", d])
	return true

func _event(e: Array) -> void:
	if events.size() < 64:
		events.append(e)

## The host's word wins: score, balls, target and board as it counted them.
func apply_authority(new_score: int, code_value: int, new_balls: int) -> void:
	score = new_score
	balls = new_balls
	var bn := code_value / 16
	var t := code_value % 16
	if bn != board.number:
		board = TiltBoard.make(seed, bn, gen)
	target = clampi(t, 1, TiltBoard.TARGETS)
	if balls <= 0 and ball != Ball.SINKING:
		ball = Ball.OVER

## Keyboard keys are all or nothing; a key drives its motor at this much of
## full speed (sticks are proportional and can go to 1). Measured with the
## keyboard human model (docs/playtest/tiltline.md).
static var key_drive := 1.0
## ...and while the keys tilt the rod (one key, or the two opposed), this
## much of that: a lift stays quick, a roll is easier to catch.
static var key_tilt := 1.0

## A key's first key_fine_t seconds drive its motor at key_fine of that: a
## tap nudges, a hold drives. An 80 ms tap at full speed moved an end 10 mm,
## a 1.2° step: keys couldn't set the gentle slopes a stick does, and the
## keyboard model lost its balls rolling sideways into the next hole.
static var key_fine := 0.5
static var key_fine_t := 0.1
## With no key held, the rod eases itself level at up to this much of full
## motor speed per end (0 = off): letting go stops the roll instead of
## leaving the rod tilted. Keyboard only; sticks hold any slope they like.
## Both measured with the keyboard model (docs/playtest/tiltline.md, R3-1).
static var key_level := 0.1
## ...and not quite level: tilted against the ball's roll by this many metres
## of end difference per m/s (at most 1 cm), so letting go also brakes it.
static var key_brake := 0.0

## Motor drive from keyboard keys (l, r each -1, 0 or 1), `held` how long
## each key has been down (s), `diff` the rod's left end minus its right (m),
## `roll` the ball's speed along the rod (m/s, + toward the right).
static func keys_drive(keys: Vector2, held := Vector2(9.0, 9.0), diff := 0.0, roll := 0.0) -> Vector2:
	var d := keys * key_drive
	if not is_equal_approx(keys.x, keys.y):
		d *= key_tilt
	if held.x < key_fine_t:
		d.x *= key_fine
	if held.y < key_fine_t:
		d.y *= key_fine
	if keys == Vector2.ZERO and key_level > 0.0:
		# Rolling right wants the right end up (diff < 0) to brake it.
		var aim := clampf(-roll * key_brake, -0.01, 0.01)
		var off := diff - aim
		var k := clampf(absf(off) / 0.02, 0.0, 1.0) * key_level * signf(off)
		d = Vector2(-k, k)
	return d
