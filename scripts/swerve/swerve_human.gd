class_name SwerveHuman
extends RefCounted
## A model of a person playing Swerveline, for tests (the headless playtest
## and the in-game `--swerve-human` driver). It plans like a bot but with a
## person's limits: it looks less far ahead, judges worse, and everything it
## decides reaches the controls a reaction time later. On keys a turn is all
## or nothing and a press lasts at least `hold` seconds; on a pad the stick
## is analog, a little shaky and rarely pushed all the way.
##
## A person sees the whole floor, so walls and trails a second or more away
## are in view; what they lack is speed and precision. So it plans from
## where its head will be once its reaction time has passed (the controls
## it is already holding keep acting meanwhile), not from where it is.
##
## Profiles (reaction, look-ahead, how often it re-plans, judgement noise,
## how much it goes for orbs, shortest key press):
##   novice  0.34 s, 0.9 s, every 0.2 s, very noisy, ignores most orbs
##   casual  0.26 s, 1.15 s, every 0.14 s, noisy
##   expert  0.19 s, 1.5 s, every 0.09 s, steady, takes orbs

const PROFILES := {
	"novice": {"react": 0.34, "horizon": 0.9, "beat": 0.2, "noise": 60.0, "orbs": 0.25, "hold": 0.1, "two": false},
	"casual": {"react": 0.26, "horizon": 1.15, "beat": 0.14, "noise": 30.0, "orbs": 0.55, "hold": 0.07, "two": true},
	"expert": {"react": 0.19, "horizon": 1.5, "beat": 0.09, "noise": 10.0, "orbs": 0.9, "hold": 0.05, "two": true},
}

var profile := "casual"
var device := "keys"
var react := 0.26
var hold := 0.07
var planner: SwerveBot
var rng := RandomNumberGenerator.new()
var _queue: Array = []   # [due time, turn]
var _t := 0.0
var _out := 0.0
var _held_for := 0.0
var _stick_gain := 1.0
var _ahead := SwerveSim.Head.new()
## On a pad: the raw stick deflection this tick (the in-game driver moves
## the test pad's stick by this; the game maps it as for any pad).
var stick := 0.0

func _init(p_profile := "casual", p_device := "keys", seed := 0) -> void:
	profile = p_profile if PROFILES.has(p_profile) else "casual"
	device = "pad" if p_device == "pad" else "keys"
	rng.seed = seed if seed != 0 else randi()
	var pr: Dictionary = PROFILES[profile]
	react = float(pr.react)
	hold = float(pr.hold)
	planner = SwerveBot.new(1, rng.randi())
	planner.horizon = float(pr.horizon)
	planner.beat = float(pr.beat)
	planner.noise = float(pr.noise)
	planner.orb_want = float(pr.orbs)
	planner.two_step = bool(pr.two)
	planner.wander = 0.0
	planner.cut = 0.0
	planner.room_k = 0.6
	planner.fine = device == "pad"
	_stick_gain = rng.randf_range(0.78, 0.95)

## Where h will be a reaction time from now on the controls held now.
func _lead(sim: SwerveSim, h: SwerveSim.Head) -> SwerveSim.Head:
	var g := _ahead
	g.slot = h.slot
	g.alive = true
	g.fx = h.fx
	g.sp = -1.0
	var sp := sim.speed_of(h)
	var p := h.pos
	var ang := h.ang
	var rev := -1.0 if h.fx.has(SwerveSim.Orb.RIVAL_REVERSE) else 1.0
	var steps := 6
	var dt := react / steps
	var q := 0
	var held := _out
	for i in range(steps):
		# What it already decided reaches the controls on the way.
		var at := _t + (i + 0.5) * dt
		while q < _queue.size() and float(_queue[q][0]) <= at:
			held = _as_control(float(_queue[q][1]))
			q += 1
		ang += held * rev * SwerveSim.TURN * dt
		var np := p + Vector2.from_angle(ang) * sp * dt
		# Never past a wall or trail: plan from just short of it.
		if sim.probe(h.slot, np, ang, SwerveSim.width_of(h), sim.tick - sim.own_grace(h) - int(react * 60.0)) != 0:
			break
		p = np
	g.pos = p
	g.ang = ang
	return g

func _as_control(v: float) -> float:
	if device == "keys":
		return signf(v) if absf(v) > 0.3 else 0.0
	var raw := v * _stick_gain
	return signf(raw) * clampf((absf(raw) - SwerveLocal.DEAD) / (SwerveLocal.FULL - SwerveLocal.DEAD), 0.0, 1.0)

## The controls this tick (-1..1): what it decided a reaction time ago.
func control(sim: SwerveSim, h: SwerveSim.Head, dt: float) -> float:
	_t += dt
	# A spirit hunts: it heads across a rival's road (no walls to fear).
	var want := planner.think(sim, _lead(sim, h), dt) if h.alive else planner.spirit_think(sim, h, dt)
	if _queue.is_empty() or absf(float(_queue[_queue.size() - 1][1]) - want) > 0.01:
		_queue.append([_t + react * rng.randf_range(0.85, 1.2), want])
	while not _queue.is_empty() and float(_queue[0][0]) <= _t:
		var next := float(_queue.pop_front()[1])
		if device == "keys":
			var k := signf(next) if absf(next) > 0.3 else 0.0
			# A press is never shorter than `hold`.
			if k != _out and _held_for >= hold:
				_out = k
				_held_for = 0.0
			elif k != _out:
				_queue.push_front([_t + hold - _held_for, next])
				break
		else:
			_out = next
	_held_for += dt
	if device == "pad":
		# The stick as SwerveLocal reads it: a dead zone, full turn at 0.7.
		var raw := clampf(_out * _stick_gain + rng.randfn(0.0, 0.06), -1.0, 1.0)
		stick = raw
		return signf(raw) * clampf((absf(raw) - SwerveLocal.DEAD) / (SwerveLocal.FULL - SwerveLocal.DEAD), 0.0, 1.0)
	return _out
