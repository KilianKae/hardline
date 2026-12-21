class_name PitSim
extends RefCounted
## One Pitline board and its steel ball, simulated at 240 Hz in metres and
## seconds. Plain RefCounted: the scene, bots and the headless tests all run
## the same code.
##
## The board:
## - Two knobs tilt it, one per axis: `roll` (right side down: positive) and
##   `pitch` (near side down: positive), each at most MAX_TILT. A knob's
##   input (-1..1) asks for a tilt; the board gets there through gearing that
##   turns it at most TILT_RATE, and the hand needs TILT_ACCEL to change the
##   turning speed. That lag is the game: you steer where the ball will be.
## The ball (a 12.7 mm steel bearing, rolling without slipping):
## - On the board it accelerates at 5/7 · g · sin θ along the slope (a solid
##   sphere's rolling inertia takes 2/7), slowed by rolling resistance
##   (C_RR · g, which also holds it still on a nearly level board) and a
##   rolling drag AIR · v (an arcade touch: let go and it settles).
## - Walls are 12.5 mm cells; the ball bounces off with restitution WALL_E
##   and loses a little sliding speed along the wall.
## - Over a hole its contact point leaves the floor and it rests on the rim's
##   edge: it dips, and gravity pulls it in at 5/7 · g · sin φ · cos φ, φ the
##   contact angle. A fast ball can't follow the rim down and skims across,
##   or hits the far rim and is kicked back up and in. Once its centre has
##   dropped CAPTURE_DROP below level it is in.
## - A sunk ball is gone AWAY_TIME (the cost of a fall), then waits on the
##   last checkpoint for HOLD_TIME. The goal cup is the last hole: sinking
##   into it with every checkpoint passed finishes.

enum State { HOLD, ROLL, SINK, AWAY, DONE }

const STEP := 1.0 / 240.0
const MAX_STEPS := 24
const G := 9.81
const BALL_R := 0.00635
const ROLL := 5.0 / 7.0
## 4 degrees: enough to race, gentle enough to steer.
const MAX_TILT := 0.07
const TILT_RATE := 0.36
const TILT_ACCEL := 3.6
const TILT_GAIN := 14.0
const C_RR := 0.0042
## Rolling drag (1/s): once the board is level the ball settles within
## about a second, so letting go stops it (a static var so the feel test can
## try other values).
static var AIR := 1.8
const WALL_E := 0.42
const WALL_SLIDE := 0.9
const BUMPER_E := 0.92
const BUMPER_KICK := 0.022
const RIM_E := 0.22
const CAPTURE_DROP := 0.55 * BALL_R
const SINK_TIME := 0.32
const AWAY_TIME := 1.2
const HOLD_TIME := 0.55
## A rival's checkpoint jolts the board: a kick of this speed (m/s).
const JOLT := 0.03
const JOLT_TIME := 0.35
const JOLT_TRIES := 8
const JOLT_LOOK := 0.8
const JOLT_CLEAR := 0.03

var maze: PitMaze
var state := State.HOLD
var state_t := 0.0
## < 0: held until release() (the countdown); else seconds left.
var hold_left := -1.0
var pos := Vector2.ZERO
var vel := Vector2.ZERO
## Ball centre height above the board surface (BALL_R at rest) and its speed.
var y := BALL_R
var vy := 0.0
## x = roll, y = pitch (radians); their speeds; the knob inputs (-1..1).
var tilt := Vector2.ZERO
var tilt_v := Vector2.ZERO
var input := Vector2.ZERO
## Checkpoints passed (the next one is checkpoints[cp]).
var cp := 0
var falls := 0
var running := false
var clock := 0.0
var finish_time := 0.0
var sink_hole := -1
var sink_from := Vector2.ZERO
## 0..1: how deep the ball sits in a rim now (drawing, sound).
var rim_depth := 0.0
var on_floor := true
## Visual board shake left (seconds) and its strength.
var shake := 0.0
## Path progress: arc length along the maze's line and the segment hint.
var path_s := 0.0
var _path_i := 0
var events: Array = []
var _acc := 0.0
var _rng := RandomNumberGenerator.new()

func _init(p_maze: PitMaze, p_seed := 1) -> void:
	maze = p_maze
	_rng.seed = p_seed
	reset()

## Back to the start, held, clock stopped and zeroed.
func reset() -> void:
	state = State.HOLD
	state_t = 0.0
	hold_left = -1.0
	pos = maze.start
	vel = Vector2.ZERO
	y = BALL_R
	vy = 0.0
	cp = 0
	falls = 0
	running = false
	clock = 0.0
	finish_time = 0.0
	sink_hole = -1
	rim_depth = 0.0
	path_s = 0.0
	_path_i = 0
	events.clear()

## The countdown is over: the ball rolls and the clock runs.
func release() -> void:
	running = true
	if state == State.HOLD:
		hold_left = 0.0

## Free rolling without a race (warm-up).
func practice() -> void:
	reset()
	hold_left = 0.0

## Board orientation for a tilt: the view uses the same basis, the sim its
## inverse applied to gravity (see local_gravity).
static func board_basis(t: Vector2) -> Basis:
	return Basis.from_euler(Vector3(t.y, 0.0, -t.x))

## Gravity in board coordinates: x, the normal (pressing into the board,
## positive), z.
static func local_gravity(t: Vector2) -> Vector3:
	var cp_ := cos(t.y)
	return Vector3(G * cp_ * sin(t.x), G * cp_ * cos(t.x), G * sin(t.y))

func respawn_point() -> Vector2:
	return maze.checkpoints[cp - 1] if cp > 0 else maze.start

## Runs whole 240 Hz steps for `delta` seconds of real time.
func advance(delta: float) -> void:
	_acc += delta
	var n := 0
	while _acc >= STEP and n < MAX_STEPS:
		_acc -= STEP
		step(STEP)
		n += 1
	if n == MAX_STEPS:
		_acc = 0.0
	if n > 0:
		var pr: Array = maze.project(pos, _path_i)
		_path_i = int(pr[1])
		path_s = maxf(minf(float(pr[0]), maze.cp_s[cp] + 0.02), path_s - 0.08) if state == State.ROLL else path_s

func progress() -> float:
	if state == State.DONE:
		return 1.0
	return clampf(path_s / maxf(maze.length, 0.001), 0.0, 0.999)

func step(dt: float) -> void:
	_tilt_step(dt)
	state_t += dt
	if shake > 0.0:
		shake = maxf(0.0, shake - dt)
	match state:
		State.HOLD:
			vel = Vector2.ZERO
			y = BALL_R
			vy = 0.0
			if hold_left >= 0.0:
				hold_left -= dt
				if hold_left <= 0.0:
					_set_state(State.ROLL)
		State.ROLL:
			_roll(dt)
		State.SINK:
			var k := clampf(state_t / SINK_TIME, 0.0, 1.0)
			pos = sink_from.lerp(maze.holes[sink_hole], minf(1.0, k * 1.6))
			y = BALL_R * (1.0 - CAPTURE_DROP / BALL_R) - k * k * 0.03
			if k >= 1.0:
				if sink_hole == maze.goal_hole() and cp >= maze.checkpoints.size():
					finish_time = clock
					_set_state(State.DONE)
					events.append(["finish", clock])
				else:
					falls += 1
					_set_state(State.AWAY)
					events.append(["fall", sink_hole, sink_hole == maze.goal_hole()])
		State.AWAY:
			if state_t >= AWAY_TIME:
				pos = respawn_point()
				vel = Vector2.ZERO
				y = BALL_R
				vy = 0.0
				rim_depth = 0.0
				path_s = maze.cp_s[cp - 1] if cp > 0 else 0.0
				var pr: Array = maze.project(pos, 0, 0, maze.path.size())
				_path_i = int(pr[1])
				hold_left = HOLD_TIME
				_set_state(State.HOLD)
				events.append(["respawn", cp])
	if running and state != State.DONE:
		clock += dt

func _set_state(s: State) -> void:
	state = s
	state_t = 0.0

func _tilt_step(dt: float) -> void:
	for k in range(2):
		var want := clampf(input[k], -1.0, 1.0) * MAX_TILT
		var rate := clampf((want - tilt[k]) * TILT_GAIN, -TILT_RATE, TILT_RATE)
		tilt_v[k] = move_toward(tilt_v[k], rate, TILT_ACCEL * dt)
		var t := tilt[k] + tilt_v[k] * dt
		if absf(t) > MAX_TILT:
			t = signf(t) * MAX_TILT
			tilt_v[k] = 0.0
		tilt[k] = t

## Support under the ball at `p`: [height of its centre when resting there,
## hole index or -1, signed overhang s (how far past the rim)]. Height < 0:
## nothing holds it (inside a hole).
func _support(p: Vector2) -> Array:
	var c := PitMaze.cell_of(p)
	var best := -1
	var best_d := PitMaze.HOLE_R
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var h := maze.hole_at(c.x + dx, c.y + dy)
			if h < 0:
				continue
			var d := p.distance_to(maze.holes[h])
			if d < best_d:
				best_d = d
				best = h
	if best < 0:
		return [BALL_R, -1, 0.0]
	var s := PitMaze.HOLE_R - best_d
	if s >= BALL_R:
		return [-1.0, best, s]
	return [sqrt(BALL_R * BALL_R - s * s), best, s]

func _roll(dt: float) -> void:
	var g := local_gravity(tilt)
	var g_plane := Vector2(g.x, g.z)
	var before: Array = _support(pos)
	var sup0: float = before[0]
	var grounded := sup0 >= 0.0 and y <= sup0 + 0.00015
	var on_rim := grounded and int(before[1]) >= 0
	# Rolling on the board (or round a rim's edge) takes 5/7 of gravity;
	# rolling resistance and air act before the move (so a ball held by
	# rolling resistance does not creep).
	vel += g_plane * (ROLL if grounded else 1.0) * dt
	if grounded:
		var sp := vel.length()
		var drag := C_RR * g.y * (1.0 + 3.0 * rim_depth) * dt
		if sp <= drag:
			vel = Vector2.ZERO
		else:
			vel -= vel / sp * drag
	vel *= 1.0 - AIR * dt
	vy -= g.y * (ROLL if on_rim else 1.0) * dt
	pos += vel * dt
	y += vy * dt
	# Floor or rim under the new position.
	var sup: Array = _support(pos)
	var h: float = sup[0]
	var hole: int = sup[1]
	rim_depth = 0.0
	on_floor = false
	if h >= 0.0 and y <= h:
		if hole < 0:
			if vy < -0.06:
				events.append(["land", -vy])
				vy = -vy * 0.18
			else:
				vy = 0.0
			y = BALL_R
			on_floor = true
		else:
			var s: float = sup[2]
			var away := pos - maze.holes[hole]
			var d := away.length()
			var u := away / d if d > 1e-7 else Vector2.RIGHT
			var n := Vector3(-s * u.x, h, -s * u.y) / BALL_R
			var v3 := Vector3(vel.x, vy, vel.y)
			var vn := v3.dot(n)
			if vn < 0.0:
				var e := RIM_E if vn < -0.05 else 0.0
				if vn < -0.05:
					events.append(["rim", -vn])
				v3 -= (1.0 + e) * vn * n
				vel = Vector2(v3.x, v3.z)
				vy = v3.y
			y = h
			on_floor = true
		rim_depth = clampf((BALL_R - y) / CAPTURE_DROP, 0.0, 1.0)
	if hole >= 0 and y < BALL_R - CAPTURE_DROP:
		sink_hole = hole
		sink_from = pos
		vel = Vector2.ZERO
		_set_state(State.SINK)
		events.append(["sink", hole])
		return
	_walls()
	_bumpers()
	if cp < maze.checkpoints.size() and pos.distance_to(maze.checkpoints[cp]) < PitMaze.CP_R:
		cp += 1
		events.append(["cp", cp - 1, clock])

## Wall cells round the ball: push out and bounce (twice, for corners).
func _walls() -> void:
	for _pass in range(2):
		var c := PitMaze.cell_of(pos)
		var deepest := 0.0
		var push := Vector2.ZERO
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if not maze.is_wall(c.x + dx, c.y + dy):
					continue
				var lo := Vector2((c.x + dx) * PitMaze.CELL - PitMaze.W * 0.5, (c.y + dy) * PitMaze.CELL - PitMaze.H * 0.5)
				var q := pos.clamp(lo, lo + Vector2(PitMaze.CELL, PitMaze.CELL))
				var delta := pos - q
				var dist := delta.length()
				if dist >= BALL_R:
					continue
				var n := delta / dist if dist > 1e-7 else (pos - (lo + Vector2(PitMaze.CELL, PitMaze.CELL) * 0.5)).normalized()
				var depth := BALL_R - dist
				if depth > deepest:
					deepest = depth
					push = n
		if deepest <= 0.0:
			return
		pos += push * deepest
		var vn := vel.dot(push)
		if vn < 0.0:
			var tangent := vel - push * vn
			if vn < -0.02:
				events.append(["wall", -vn])
				tangent *= WALL_SLIDE
			vel = tangent - push * vn * WALL_E

## Brass bumper pegs: lively elastic bounce with a crisp kick.
func _bumpers() -> void:
	var min_d := BALL_R + PitMaze.BUMPER_R
	for bp in maze.bumpers:
		var delta := pos - bp
		var dist := delta.length()
		if dist >= min_d:
			continue
		var n := delta / dist if dist > 1e-7 else Vector2.RIGHT
		pos = bp + n * min_d
		var vn := vel.dot(n)
		if vn < 0.0:
			var tangent := vel - n * vn
			var out_n := minf(0.28, -vn * BUMPER_E + BUMPER_KICK)
			vel = tangent + n * out_n
			if vn < -0.015:
				events.append(["bumper", -vn, bp])

## A rival passed a checkpoint: the table shakes and the ball gets a small
## kick. Fair: the kick never points at a hole within JOLT_CLEAR, and never
## rolls the ball into one by itself (looking JOLT_LOOK ahead with the knobs
## held as they are); if every way would, or it is going in anyway, the
## board only shakes.
func jolt() -> void:
	shake = JOLT_TIME
	if state != State.ROLL:
		return
	# Never toward a hole close by, nor one it would roll into.
	var near := Vector2.ZERO
	var best := JOLT_CLEAR
	for h in range(maze.holes.size() - 1):
		var d := pos.distance_to(maze.holes[h])
		if d < best:
			best = d
			near = (maze.holes[h] - pos).normalized()
	var a0 := _rng.randf() * TAU
	for i in range(JOLT_TRIES):
		var kick := Vector2.from_angle(a0 + i * TAU / JOLT_TRIES) * JOLT
		if kick.dot(near) <= 0.0 and not _sinks_with(kick):
			vel += kick
			return

## Whether the ball, given `kick` now and the knobs held, drops within
## JOLT_LOOK (a throwaway copy: this board is untouched).
func _sinks_with(kick: Vector2) -> bool:
	var t := PitSim.new(maze)
	t.state = State.ROLL
	t.pos = pos
	t.vel = vel + kick
	t.y = y
	t.vy = vy
	t.tilt = tilt
	t.tilt_v = tilt_v
	t.input = input
	t.cp = cp
	for i in range(int(JOLT_LOOK / STEP)):
		t.step(STEP)
		if t.state != State.ROLL:
			return true
		if t.vel == Vector2.ZERO and t.rim_depth == 0.0:
			return false  # at rest on the floor: the kick has died out
	return false

## Host told us our claim did not hold: back to checkpoint `to` (0 = start).
func put_back(to: int) -> void:
	cp = clampi(to, 0, maze.checkpoints.size())
	if state == State.DONE:
		state = State.ROLL
	pos = respawn_point()
	vel = Vector2.ZERO
	y = BALL_R
	vy = 0.0
	hold_left = HOLD_TIME
	_set_state(State.HOLD)
	path_s = maze.cp_s[cp - 1] if cp > 0 else 0.0
	var pr: Array = maze.project(pos, 0, 0, maze.path.size())
	_path_i = int(pr[1])

func speed() -> float:
	return vel.length()

## Flags for the wire: the state, and whether it is gone from the board.
func flags() -> int:
	return int(state)
