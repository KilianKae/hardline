class_name TiltBot
extends RefCounted
## An AI player for one Tiltline machine: plans a safe path for the ball's
## centre to the lit target (TiltBoard.path_to, a cost field that keeps
## clear of the other holes), then works both sticks like a person would:
## tilt the rod to roll the ball under the next point of the path, and lift
## only while the ball sits where the path climbs. It tilts about the ball,
## so steering never moves the ball up or down by itself.
##
## Skill 0..2 sets how fast it dares to lift and how steady its hands are.

const LOOK := 0.018
const LIFT := [0.55, 0.75, 0.95]
const STEADY := [0.012, 0.006, 0.002]

var sim: TiltSim
var skill := 1
var path := PackedVector2Array()
var _for_code := -1
var _idx := 0
var _rng := RandomNumberGenerator.new()
var _wobble := 0.0
var _wobble_t := 0.0

func _init(machine: TiltSim, bot_skill := 1, rng_seed := 0) -> void:
	sim = machine
	skill = clampi(bot_skill, 0, 2)
	_rng.seed = rng_seed if rng_seed != 0 else randi()

## Stick inputs for this frame: Vector2(left, right), each -1..1.
func update(dt: float) -> Vector2:
	if sim.ball != TiltSim.Ball.ON_BAR:
		path = PackedVector2Array()
		_for_code = -1
		return Vector2.ZERO
	var c := sim.ball_pos()
	if path.is_empty() or _for_code != sim.code():
		path = sim.board.path_to(sim.target, c)
		_for_code = sim.code()
		_idx = 0
		if path.is_empty():
			return Vector2(0.4, 0.4)
	# Follow the path: the nearest point ahead, then a little further on.
	var best := _idx
	var best_d := INF
	for j in range(_idx, mini(path.size(), _idx + 60)):
		var d := c.distance_squared_to(path[j])
		if d < best_d:
			best_d = d
			best = j
	_idx = best
	var j2 := _idx
	while j2 < path.size() - 1 and path[j2].distance_to(c) < LOOK:
		j2 += 1
	var aim := path[j2]
	# A wobbly hand: a slow random drift on the aim point.
	_wobble_t -= dt
	if _wobble_t <= 0.0:
		_wobble_t = _rng.randf_range(0.3, 0.9)
		_wobble = _rng.randf_range(-1.0, 1.0) * STEADY[skill]
	var ex := aim.x + _wobble - c.x
	# Sideways: pick a tilt that brings the ball's speed to what the error wants.
	var v_want := clampf(ex * 4.0, -0.09, 0.09)
	var a_want := (v_want - sim.vs) * 6.0
	var s := clampf(-a_want / (TiltSim.ROLL * TiltSim.G_PLANE), -0.16, 0.16)
	var d_want := TiltSim.W * s / sqrt(1.0 - s * s)
	var d_now := sim.right - sim.left
	var vd := clampf((d_want - d_now) * 12.0, -2.0 * TiltSim.MOTOR_SPEED, 2.0 * TiltSim.MOTOR_SPEED)
	# Up and down: climb only once lined up under the path.
	var vm := 0.0
	var dy := aim.y - c.y
	var lined_up := absf(ex) < 0.005 and absf(sim.vs) < 0.03
	if dy > 0.002 and lined_up:
		vm = TiltSim.MOTOR_SPEED * LIFT[skill] * clampf(dy / 0.008, 0.3, 1.0)
	elif dy < -0.003:
		vm = -TiltSim.MOTOR_SPEED * LIFT[skill] * clampf(-dy / 0.008, 0.3, 1.0)
	# Tilt about the ball: its height only follows vm.
	var f := clampf(sim.u / TiltSim.W, 0.0, 1.0)
	var vl := vm - vd * f
	var vr := vm + vd * (1.0 - f)
	var m := maxf(absf(vl), absf(vr)) / TiltSim.MOTOR_SPEED
	if m > 1.0:
		vl /= m
		vr /= m
	return Vector2(vl, vr) / TiltSim.MOTOR_SPEED
