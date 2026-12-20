class_name GolfBot
extends RefCounted
## A Puttline bot: once its ball rests it picks a moment to putt (a beat
## later, like a person lining up), then tries putts by rolling its own ball
## forward in GolfPhysics with the hole clock of that moment (so the
## pinwheel and the gates are where they will be), alone on the hole, and
## scores each by where it stops on the GolfField (sunk best, water worst).
## Candidates: at the cup, at points along the path, and a fan of bank
## shots at a few strengths; the best two get a finer look. Then skill
## noise on the angle and power, and it putts.
##
## The search runs a few rolls per tick within a shared time budget
## (`think`), so bots never stall the host's frame.

enum Phase { WAIT, PLAN, AIM }

## Angle (rad) and power (share) noise, by skill: easy, normal, hard.
## Easy is a newcomer's first quick game (SkillLadder): measured over 45
## generated holes, a casual player wins about half of 3-hole games against
## three of them, a good one 4 in 5 (tests/golf_ladder_probe.tscn re-measures).
const ANGLE_NOISE := [0.085, 0.03, 0.012]
const POWER_NOISE := [0.16, 0.06, 0.025]
## Seconds from coming to rest to the putt.
const DELAY := [[1.6, 3.0], [1.2, 2.4], [0.9, 1.8]]
## Off the tee everyone goes at once, whatever the level: balls cross early
## and the first seconds of a hole have knocks in them (round 4: easy bots
## sat on the tee for up to 3 s, and a newcomer's first hole could pass
## 13 s with nothing happening to their ball). Only the timing: aim and
## power noise stay, so easy bots are no stronger.
const TEE_DELAY := [0.4, 1.3]
const SIM_DT := 1.0 / 60.0
const SIM_MAX := 7.0
## Charging is shown this long before the putt.
const CHARGE_SHOW := 0.7

var id := 0
var skill := 1
var phase := Phase.WAIT
var rng := RandomNumberGenerator.new()
## The putt it will take: angle, power, at hole time `shoot_at`.
var plan_angle := 0.0
var plan_power := 0.5
var shoot_at := 0.0
## What others see: the aim swinging round, the meter rising.
var aim := 0.0
var power := 0.0
var charging := false
var tried := 0
var _cands: Array = []
var _best_score := INF
var _best: Array = []
var _scored: Array = []
var _refined := false
var _field: GolfField
var _start := Vector2.ZERO

func _init(p_id: int, p_skill: int, seed_v := 0) -> void:
	id = p_id
	skill = clampi(p_skill, 0, 2)
	if seed_v != 0:
		rng.seed = seed_v
	else:
		rng.randomize()

## Per tick. Returns [angle, power] when it putts now, else [].
## `budget_us`: microseconds this bot may spend rolling candidates.
func think(sim: GolfSim, field: GolfField, dt: float, budget_us: int) -> Array:
	var b: GolfPhysics.Ball = sim.balls.get(id)
	if b == null or b.state != GolfPhysics.State.REST or not sim.open or b.strokes >= sim.hole.limit:
		if phase != Phase.WAIT and (b == null or b.state != GolfPhysics.State.REST):
			phase = Phase.WAIT
		charging = false
		power = 0.0
		return []
	if phase == Phase.WAIT:
		_begin(sim, field, b)
	if phase == Phase.PLAN:
		var t0 := Time.get_ticks_usec()
		while not _cands.is_empty() and Time.get_ticks_usec() - t0 < budget_us:
			_try(sim, b, _cands.pop_back())
		if _cands.is_empty() and not _refined:
			_refine()
		if _cands.is_empty() and _refined:
			phase = Phase.AIM
			_finalize()
		elif sim.time >= shoot_at:
			# Out of time: putt the best so far (or the first idea).
			phase = Phase.AIM
			_finalize()
	# Aim swings towards the best idea; the meter rises before the putt.
	var want := plan_angle if phase == Phase.AIM else (float(_best[0]) if not _best.is_empty() else aim)
	aim = lerp_angle(aim, want, minf(1.0, dt * 5.0))
	var left := shoot_at - sim.time
	charging = phase == Phase.AIM and left < CHARGE_SHOW
	power = clampf(1.0 - left / CHARGE_SHOW, 0.0, 1.0) * plan_power if charging else 0.0
	if phase == Phase.AIM and sim.time >= shoot_at:
		phase = Phase.WAIT
		charging = false
		power = 0.0
		return [plan_angle, plan_power]
	return []

func _begin(sim: GolfSim, field: GolfField, b: GolfPhysics.Ball) -> void:
	phase = Phase.PLAN
	_field = field
	_start = b.pos
	var d: Array = TEE_DELAY if b.strokes == 0 else DELAY[skill]
	shoot_at = sim.time + rng.randf_range(float(d[0]), float(d[1]))
	_best_score = INF
	_best = []
	_scored = []
	_refined = false
	_cands = _candidates(sim.hole, field, b.pos)
	aim = (sim.hole.cup - b.pos).angle() if aim == 0.0 else aim

## [angle, power] ideas, the likeliest last (they are popped from the back).
func _candidates(hole: GolfHole, field: GolfField, from: Vector2) -> Array:
	var out: Array = []
	# A fan of bank shots.
	var fan := 12 if skill == 0 else 18
	for k in range(fan):
		var a := TAU * k / fan + rng.randf_range(-0.05, 0.05)
		for p in [0.3, 0.55, 0.85]:
			out.append([a, p])
	# Along the path to the cup.
	var here := field.at(from)
	for ahead in [60.0, 130.0, 220.0, 340.0, 500.0]:
		if ahead > here + 20.0:
			break
		var q := field.ahead_of(from, ahead)
		var dir := q - from
		if dir.length() < 8.0:
			continue
		var hit := hole.raycast(from, dir.normalized(), dir.length())
		if not hit.is_empty():
			continue  # not in sight
		var rest := field.at(q)
		for k in [0.6, 1.0, 1.4]:
			out.append([dir.angle(), GolfPhysics.power_for(dir.length() + rest * 0.5 * k)])
	# Straight at the cup: just enough, firm, and a lot.
	var to_cup := hole.cup - from
	for k in [1.0, 1.12, 1.3, 0.9]:
		out.append([to_cup.angle(), GolfPhysics.power_for(to_cup.length() * k + 30.0)])
	return out

func _try(sim: GolfSim, b: GolfPhysics.Ball, cand: Array) -> void:
	tried += 1
	var s := _roll(sim.hole, b, float(cand[0]), float(cand[1]), shoot_at)
	_scored.append([s, cand[0], cand[1]])
	if s < _best_score:
		_best_score = s
		_best = cand

## Where the putt ends up, as a score (lower is better).
func _roll(hole: GolfHole, from: GolfPhysics.Ball, angle: float, pw: float, t0: float) -> float:
	var b := from.copy()
	GolfPhysics.shoot(b, angle, pw)
	var ev: Array = []
	var t := t0
	var elapsed := 0.0
	while elapsed < SIM_MAX:
		GolfPhysics.step_ball(b, hole, t, SIM_DT, ev)
		t += SIM_DT
		elapsed += SIM_DT
		match b.state:
			GolfPhysics.State.SUNK:
				return -1000.0 + elapsed
			GolfPhysics.State.WATER:
				return _field.at(_start) + (400.0 if b.penalty > 0 else 60.0)
			GolfPhysics.State.REST:
				break
	var score := _field.at(b.pos)
	if score >= GolfField.FAR:
		score = _field.at(_start) + 500.0
	if hole.in_sand(b.pos):
		score += 25.0
	# Close to the cup: being near is worth more than the path says.
	return score

func _refine() -> void:
	_refined = true
	if skill == 0 or _scored.is_empty():
		return
	_scored.sort_custom(func(a: Array, c: Array) -> bool: return float(a[0]) < float(c[0]))
	for i in range(mini(2, _scored.size())):
		var s: Array = _scored[i]
		if float(s[0]) < -900.0 and i == 0:
			return  # it already sinks
		for da in [-0.05, -0.025, 0.025, 0.05]:
			_cands.append([float(s[1]) + da, float(s[2])])
		for dp in [-0.05, 0.05]:
			_cands.append([float(s[1]), clampf(float(s[2]) + dp, 0.0, 1.0)])

func _finalize() -> void:
	if _best.is_empty():
		_best = [aim, 0.5]
	plan_angle = float(_best[0]) + rng.randfn(0.0, ANGLE_NOISE[skill])
	plan_power = clampf(float(_best[1]) * (1.0 + rng.randfn(0.0, POWER_NOISE[skill])), 0.03, 1.0)
	_cands.clear()
