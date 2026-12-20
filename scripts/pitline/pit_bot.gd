class_name PitBot
extends RefCounted
## An AI player on its own board: it reads its ball and works the two knobs
## like a person would, through the same gearing (it only sets the knob
## inputs). It follows the maze's racing line a little ahead of the ball,
## slows where the line says to take care (holes, bends), and leads for the
## board's lag by steering on where the ball will be, not where it is.
## Skill changes its speed, its reaction time and how steady its hands are.

const SPEED := [0.05, 0.075, 0.17]
const REACT := [0.11, 0.06, 0.025]
const NOISE := [0.22, 0.1, 0.035]
const LEAD := [0.08, 0.13, 0.13]
const GAIN := 5.5
## Pacing against the people in the race (pace_for): per skill, how hard
## the bot eases off per metre it leads the best human along the line, the
## range its speed may go (easy can push to normal's pace when it trails
## and drop well under half when ahead: it stays in the race with you), and
## how far behind it would like to be by the end (m: a hair, so the finish
## is yours to win or lose). A bot that trails never slows down. Hard does
## not pace.
## Tuned with tests/pitline_first30_test.gd (docs/playtest/pitline.md).
static var PACE_K := [24.0, 2.0, 0.0]
static var PACE_MIN := [0.35, 0.75, 1.0]
static var PACE_MAX := [1.5, 1.2, 1.0]
static var PACE_END := [0.006, 0.0, 0.0]
const NAMES := ["Bearing", "Marble", "Ratchet", "Dowel", "Gimbal", "Pinion", "Rivet", "Spindle"]

var sim: PitSim
var skill := 1
## Speed factor set each frame by the host from the race (pace_for).
var pace := 1.0
var _rng := RandomNumberGenerator.new()
var _think := 0.0
var _out := Vector2.ZERO
var _noise := Vector2.ZERO
var _best_s := 0.0
var _stuck := 0.0

func _init(p_sim: PitSim, p_skill := 1, p_seed := 7) -> void:
	sim = p_sim
	skill = clampi(p_skill, 0, 2)
	_rng.seed = p_seed

## The knob inputs for this frame.
func drive(dt: float) -> Vector2:
	_think -= dt
	if _think > 0.0:
		return _out
	_think = REACT[skill] * _rng.randf_range(0.7, 1.3)
	if sim.state != PitSim.State.ROLL:
		# Waiting for the ball: level the board.
		_out = Vector2.ZERO
		_best_s = sim.path_s
		_stuck = 0.0
		return _out
	var m := sim.maze
	var s := sim.path_s
	if s > _best_s + 0.004:
		_best_s = s
		_stuck = 0.0
	else:
		_stuck += REACT[skill]
	var speed := sim.vel.length()
	var look := 0.014 + speed * 0.12 + (0.03 if _stuck > 2.5 else 0.0)
	var target := m.point_at(s + look, sim._path_i)
	var care := m.care_at(s + look * 0.6, sim._path_i)
	var vmax: float = SPEED[skill] * care * pace
	# Where the ball will be once the board has followed (the knobs lag).
	var g := PitSim.local_gravity(sim.tilt)
	var a_now := Vector2(g.x, g.z) * PitSim.ROLL - sim.vel * PitSim.AIR
	var lead: float = LEAD[skill]
	var v_soon := sim.vel + a_now * lead
	var p_soon := sim.pos + sim.vel * lead + a_now * (0.5 * lead * lead)
	var to := target - p_soon
	var want := to.normalized() * minf(vmax, to.length() * 6.0 + 0.02) if to.length() > 0.0005 else Vector2.ZERO
	# Close the speed gap, plus the lean that holds the wanted speed against
	# the rolling drag.
	var a := (want - v_soon) * GAIN + want * PitSim.AIR
	var amax := PitSim.ROLL * PitSim.G * sin(PitSim.MAX_TILT)
	a = a.limit_length(amax)
	if _rng.randf() < 0.3:
		_noise = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * NOISE[skill]
	var k := PitSim.ROLL * PitSim.G
	_out = Vector2(asin(clampf(a.x / k, -1, 1)), asin(clampf(a.y / k, -1, 1))) / PitSim.MAX_TILT + _noise
	_out = _out.clamp(Vector2(-1, -1), Vector2(1, 1))
	return _out

## The speed factor for a bot `lead` metres ahead of the best human still
## racing along the line (negative: behind), `done` of the way round
## (0..1). No human racing: 1.
static func pace_for(p_skill: int, lead: float, done := 0.0) -> float:
	var k := clampi(p_skill, 0, 2)
	var want: float = -float(PACE_END[k]) * clampf(done, 0.0, 1.0)
	var p := clampf(1.0 - (lead - want) * float(PACE_K[k]), float(PACE_MIN[k]), float(PACE_MAX[k]))
	return maxf(p, 1.0) if lead < 0.0 else p

static func bot_name(i: int) -> String:
	return NAMES[i % NAMES.size()]
