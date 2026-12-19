class_name TiltBot
extends RefCounted
## An AI player for one Tiltline machine: plans a safe path for the ball's
## centre to the lit target (TiltBoard.path_to, a cost field that keeps
## clear of the other holes), then works both sticks like a person would:
## tilt the rod to roll the ball under the next point of the path, and lift
## only while the ball sits where the path climbs. It tilts about the ball,
## so steering never moves the ball up or down by itself.
##
## Skill 0..2 sets how long it looks at a new board position before it
## moves, how fast it dares to lift and to roll the ball, and how steady its
## hands are (a slow drift of its aim: the cause of its misses in tight gaps).
## Each bot also has its own temperament around its skill (a quicker or
## slower hand, more or less thought, a steadier or shakier aim), so a row of
## bots of one skill does not play like clones.
## Next to a hole it waits until the ball is lined up under the path before
## it lifts; where nothing dangerous is above the ball it lifts on a looser
## line-up, like a person does in open space (and so it never hovers for
## ever beside a wall, trimming a few millimetres).

const LOOK := 0.018
const LIFT := [0.28, 0.45, 0.65]
## Fastest it lets the ball roll along the rod (m/s).
const ROLL_MAX := [0.04, 0.055, 0.08]
const STEADY := [0.0135, 0.011, 0.0078]
## Seconds it takes to find the next star once the ball is back on the rod.
const THINK := [2.4, 1.4, 0.7]
## Line-up before lifting (m), and the most it may be off when the column
## above the ball is clear (m).
const TIGHT := 0.005
const LOOSE := 0.02

var sim: TiltSim
var skill := 1
var path := PackedVector2Array()
var _for_code := -1
var _idx := 0
var _rng := RandomNumberGenerator.new()
var _wobble := 0.0
var _wobble_t := 0.0
## Progress along the path: re-plan from where the ball is when it stalls.
var _best_idx := 0
var _stall := 0.0
var _think := 0.0
## Its temperament: factors on lift and roll speed, think time, hand drift.
var _pace := 1.0
var _ponder := 1.0
var _shake := 1.0

func _init(machine: TiltSim, bot_skill := 1, rng_seed := 0) -> void:
	sim = machine
	skill = clampi(bot_skill, 0, 2)
	_rng.seed = rng_seed if rng_seed != 0 else randi()
	_pace = _rng.randf_range(0.85, 1.12)
	_ponder = _rng.randf_range(0.7, 1.5)
	_shake = _rng.randf_range(0.8, 1.25)

## Stick inputs for this frame: Vector2(left, right), each -1..1.
func update(dt: float) -> Vector2:
	if sim.ball != TiltSim.Ball.ON_BAR:
		path = PackedVector2Array()
		_for_code = -1
		return Vector2.ZERO
	var c := sim.ball_pos()
	var vs := sim.vs
	if path.is_empty() or _for_code != sim.code():
		path = sim.board.path_to(sim.target, c)
		_for_code = sim.code()
		_idx = 0
		_best_idx = 0
		_stall = 0.0
		_think = THINK[skill] * _ponder * _rng.randf_range(0.7, 1.3)
		if path.is_empty():
			return Vector2(0.4, 0.4)
	if _think > 0.0:
		_think -= dt
		return Vector2.ZERO
	# Follow the path: the nearest point ahead, then a little further on.
	var best := _idx
	var best_d := INF
	for j in range(_idx, mini(path.size(), _idx + 60)):
		var d := c.distance_squared_to(path[j])
		if d < best_d:
			best_d = d
			best = j
	_idx = best
	_stall += dt
	if _idx > _best_idx:
		_best_idx = _idx
		_stall = 0.0
	if _stall > 3.0:
		path = sim.board.path_to(sim.target, c)
		_idx = 0
		_best_idx = 0
		_stall = 0.0
		if path.is_empty():
			return Vector2(0.4, 0.4)
	var j2 := _idx
	while j2 < path.size() - 1 and path[j2].distance_to(c) < LOOK:
		j2 += 1
	var aim := path[j2]
	# A wobbly hand: a slow random drift on the aim point.
	_wobble_t -= dt
	if _wobble_t <= 0.0:
		_wobble_t = _rng.randf_range(0.3, 0.9)
		_wobble = _rng.randf_range(-1.0, 1.0) * STEADY[skill] * _shake
	var ex := aim.x + _wobble - c.x
	# Sideways: pick a tilt that brings the ball's speed to what the error wants.
	var roll_max: float = ROLL_MAX[skill] * _pace
	var v_want := clampf(ex * 4.0, -roll_max, roll_max)
	var a_want := (v_want - vs) * 6.0
	var s := clampf(-a_want / (TiltSim.ROLL * TiltSim.G_PLANE), -0.16, 0.16)
	var d_want := TiltSim.W * s / sqrt(1.0 - s * s)
	var d_now := sim.right - sim.left
	var vd := clampf((d_want - d_now) * 12.0, -2.0 * TiltSim.MOTOR_SPEED, 2.0 * TiltSim.MOTOR_SPEED)
	# Up and down: climb only once lined up under the path.
	var vm := 0.0
	var dy := aim.y - c.y
	var lined_up := (absf(ex) < TIGHT and absf(vs) < 0.03) or (absf(ex) < LOOSE and _clear_above(c, vs, dy + 0.006))
	if dy > 0.002 and lined_up:
		vm = TiltSim.MOTOR_SPEED * LIFT[skill] * _pace * clampf(dy / 0.008, 0.3, 1.0)
	elif dy < -0.003:
		vm = -TiltSim.MOTOR_SPEED * LIFT[skill] * _pace * clampf(-dy / 0.008, 0.3, 1.0)
	# Tilt about the ball: its height only follows vm.
	var f := clampf(sim.u / TiltSim.W, 0.0, 1.0)
	var vl := vm - vd * f
	var vr := vm + vd * (1.0 - f)
	var m := maxf(absf(vl), absf(vr)) / TiltSim.MOTOR_SPEED
	if m > 1.0:
		vl /= m
		vr /= m
	return Vector2(vl, vr) / TiltSim.MOTOR_SPEED

## Lifting keeps the ball's x: is the column straight above it, `up` metres
## high, clear of every hole but the target, allowing for where its roll
## takes it on the way? Then the bot may lift without being lined up to the
## millimetre (the rolling ball sticks and slips, so a perfect line-up can
## take for ever, most of all beside a side wall where the rod tilts slowest).
func _clear_above(c: Vector2, vs: float, up: float) -> bool:
	var holes := sim.board.holes
	var drift := 0.004 + absf(vs) * 0.3 - TiltBoard.CLEAR_IN * 0.001
	for i in range(holes.size()):
		if sim.board.kinds[i] == sim.target:
			continue
		var h := holes[i]
		var reach := sim.board.radii[i] + drift
		var dx := absf(h.x - c.x)
		if dx >= reach or h.y < c.y - 0.02:
			continue
		# Lowest height of the ball's centre that comes too near this hole.
		if h.y - sqrt(reach * reach - dx * dx) < c.y + up:
			return false
	return true
