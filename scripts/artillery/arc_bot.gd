class_name ArcBot
extends RefCounted
## An Arcline bot's turn. It picks a target, then solves for a shot by
## flying candidate angles and powers through the real terrain and wind
## (ArcSim.trace on a copy), a batch per frame, refines the best, picks a
## shell for the situation and finally adds hand noise from its skill (less
## each time it fires at the same target: it zeroes in). While it thinks,
## the barrel sweeps toward the answer so the table can watch it aim.

## Aim error like a person's, by skill (easy, normal, hard). The first shot
## at a target is off by NOISE; each next shot at it keeps CORRECT of that
## error (you correct from where the last one landed) plus fresh JITTER.
## Every turn the bot also misreads the wind by WIND_ERR, so a wind change
## costs it a little too.
const NOISE_ANGLE := [6.5, 3.6, 1.5]
const NOISE_POWER := [7.5, 4.0, 1.7]
const CORRECT := [0.72, 0.62, 0.45]
const JITTER_ANGLE := [1.8, 1.2, 0.6]
const JITTER_POWER := [2.4, 1.4, 0.7]
const WIND_ERR := [2.0, 1.1, 0.35]
const THINK := [2.0, 1.5, 1.1]
const CROWD_THINK := 0.5
const BATCH := 36
## Look tuning (--arc-force-shell): fire this shell whenever there is one.
static var force_shell := -1

var seat := 0
var skill := 1
var rng := RandomNumberGenerator.new()
## Per target seat: the aim error [angle, power] of the last shot at it.
var _err := {}

var _sim: ArcSim
var _me: ArcSim.Cannon
var _target: ArcSim.Cannon
var _goal := Vector2.ZERO
var _cands: Array = []
var _ci := 0
var _best := [45.0, 60.0, INF]
var _refine := 0
var _t := 0.0
var _think := 1.5
var _done := false
var _start_angle := 45.0
var _start_power := 60.0
var angle := 45.0
var power := 60.0
var shell := 0
var ready := false
## Tests: aim at this seat (-1: choose), and fire without hand noise.
var target_seat := -1
var perfect := false
## What the bot fired at last.
var target := -1
## The match's opening shot (set for one turn by the host): a near miss on
## `target_seat` that lands NEAR_MISS units short, so the first thing a
## newcomer sees is a shell landing next to them (no damage, a big jolt).
var opener := false
## The opener's second choice: just past the target (a peak can hide the near side).
var _goal2 := Vector2.INF
const NEAR_MISS := 58.0

func _init(p_seat: int, p_skill: int, seed_v := 0) -> void:
	seat = p_seat
	skill = clampi(p_skill, 0, 2)
	if seed_v != 0:
		rng.seed = seed_v
	else:
		rng.randomize()

## A new turn on this state.
func begin(sim: ArcSim) -> void:
	_sim = sim.clone()
	if not perfect and not opener:
		_sim.wind = clampf(_sim.wind + rng.randfn(0.0, WIND_ERR[skill]), -ArcSim.WIND_MAX * 1.2, ArcSim.WIND_MAX * 1.2)
	_me = _sim.cannon(seat)
	ready = false
	_done = false
	_t = 0.0
	_think = THINK[skill] * rng.randf_range(0.8, 1.25)
	# With a crowd, everyone else is waiting: bots make up their minds faster.
	if _sim.alive_count() >= 3:
		_think *= CROWD_THINK
	_start_angle = _me.angle if _me != null else 45.0
	_start_power = _me.power if _me != null else 60.0
	angle = _start_angle
	power = _start_power
	shell = ArcSim.Shell.STANDARD
	_target = _pick_target()
	_cands.clear()
	_ci = 0
	_refine = 0
	_best = [_start_angle, _start_power, INF]
	if _me == null or _target == null:
		_done = true
		return
	_goal = _target.center()
	var right := _target.x > _me.x
	_goal2 = Vector2.INF
	if opener:
		_goal = _near_spot(-1.0 if right else 1.0)
		_goal2 = _near_spot(1.0 if right else -1.0)
	for a in range(12, 88 if opener else 87, 3):
		var ang := float(a) if right else 180.0 - a
		for pw in range(18, 101, 4):
			_cands.append([ang, float(pw)])

func _pick_target() -> ArcSim.Cannon:
	if target_seat >= 0:
		return _sim.cannon(target_seat)
	var best: ArcSim.Cannon = null
	var best_score := INF
	for c in _sim.cannons:
		if c.seat == seat or not c.alive:
			continue
		# Near and weak targets first, with a little whim.
		var score := absf(c.x - _me.x) * 0.6 + c.hp * 3.0 + rng.randf_range(0.0, 260.0)
		if score < best_score:
			best_score = score
			best = c
	return best

## Where this aim lands (distance to the goal; a hit on yourself is the worst).
func _score(ang: float, pw: float) -> float:
	if opener:
		return _score_opener(ang, pw)
	var p := ArcSim.Proj.new()
	p.p0 = _me.muzzle(ang)
	p.v0 = ArcSim.launch_velocity(ang, pw)
	p.a = _sim.accel()
	p.safe_until = ArcSim.SELF_SAFE
	var h := _sim.trace(p, 0.0, seat)
	var at: Vector2 = h.pos
	match int(h.hit):
		ArcSim.Hit.CANNON:
			if int(h.seat) == seat:
				return 9999.0
			if opener:
				return 400.0
			return 0.0 if int(h.seat) == _target.seat else 25.0
		ArcSim.Hit.TERRAIN:
			var d := at.distance_to(_goal)
			if _goal2 != Vector2.INF:
				d = minf(d, at.distance_to(_goal2) + 6.0)
			if at.distance_to(_me.center()) < 60.0:
				d += 2000.0
			return d
	return 5000.0

## The first ground point to one side (`dir`) that is NEAR_MISS from the
## target in a straight line: on a steep slope that is closer sideways.
func _near_spot(dir: float) -> Vector2:
	var c := _target.center()
	var p := Vector2(c.x + dir * NEAR_MISS, _sim.surface(c.x + dir * NEAR_MISS))
	for k in range(4, 160, 4):
		var x := clampf(c.x + dir * k, 4.0, _sim.width - 4.0)
		p = Vector2(x, _sim.surface(x))
		if p.distance_to(c) >= NEAR_MISS:
			break
	return p

## The opener, judged by really firing it on a copy (one shot a match, so
## the cost is fine): the blast nearest either near-miss spot, no damage.
func _score_opener(ang: float, pw: float) -> float:
	var s := _sim.clone()
	var rec := s.fire(seat, ang, pw, ArcSim.Shell.STANDARD)
	if rec.is_empty():
		return 9999.0
	if int(rec.self) > 0:
		return 9999.0
	var d := 5000.0
	for e: Array in rec.events:
		if int(e[1]) == ArcSim.Ev.BOOM:
			var at: Vector2 = e[4]
			d = minf(at.distance_to(_goal), at.distance_to(_goal2) + 6.0)
			break
	if int(rec.dealt) > 0:
		d += 400.0
	return d

## Called every frame of the bot's turn; `ready` turns true with the shot.
func think(dt: float) -> void:
	_t += dt
	if not _done:
		var n := 0
		while n < BATCH and _ci < _cands.size():
			var c: Array = _cands[_ci]
			_ci += 1
			n += 1
			var s := _score(float(c[0]), float(c[1]))
			if s < float(_best[2]):
				_best = [float(c[0]), float(c[1]), s]
		if _ci >= _cands.size():
			if _refine < 3 and float(_best[2]) > 2.0:
				_refine += 1
				var step_a := 3.0 / pow(2.0, _refine)
				var step_p := 4.0 / pow(2.0, _refine)
				_cands.clear()
				_ci = 0
				for da in [-1, 0, 1]:
					for dp in [-1, 0, 1]:
						if da != 0 or dp != 0:
							_cands.append([clampf(float(_best[0]) + da * step_a, 1.0, 179.0), clampf(float(_best[1]) + dp * step_p, 5.0, 100.0)])
			else:
				_done = true
				_finish()
	# The barrel sweeps toward the answer as the bot thinks.
	var f := clampf(_t / _think, 0.0, 1.0)
	f = f * f * (3.0 - 2.0 * f)
	var want_a := float(_best[0]) if _done else lerpf(_start_angle, float(_best[0]), 0.5)
	var want_p := float(_best[1]) if _done else lerpf(_start_power, float(_best[1]), 0.5)
	angle = lerpf(_start_angle, want_a, f)
	power = lerpf(_start_power, want_p, f)
	if _done and _t >= _think:
		angle = float(_best[0])
		power = float(_best[1])
		ready = true

func _finish() -> void:
	if _target == null:
		return
	# Try the answer with every shell left (on a copy: blasts, cave-ins,
	# falls and all) and keep the one that does the most.
	var options: Array = [[ArcSim.Shell.STANDARD, float(_best[0]), float(_best[1])]]
	var ammo := _me.ammo
	if opener:
		shell = ArcSim.Shell.STANDARD
		target = _target.seat
		return
	if skill == 0 and force_shell < 0 and not perfect:
		# An easy bot doesn't plan its shells: now and then it just tries one.
		var have: Array = []
		for k in [ArcSim.Shell.CLUSTER, ArcSim.Shell.DIGGER, ArcSim.Shell.BOUNCER]:
			if ammo[k] > 0:
				have.append(k)
		shell = ArcSim.Shell.STANDARD
		if not have.is_empty() and rng.randf() < 0.3:
			shell = int(have[rng.randi() % have.size()])
		_add_noise()
		return
	if ammo[ArcSim.Shell.CLUSTER] > 0:
		options.append([ArcSim.Shell.CLUSTER, float(_best[0]), float(_best[1])])
	if ammo[ArcSim.Shell.DIGGER] > 0:
		for dp in [-1.5, -3.0]:
			options.append([ArcSim.Shell.DIGGER, float(_best[0]), float(_best[1]) + dp])
	if ammo[ArcSim.Shell.BOUNCER] > 0:
		# Skippers want a flatter, softer throw that lands short and hops in.
		var flat := -1.0 if float(_best[0]) < 90.0 else 1.0
		for da in [0.0, 8.0, 16.0]:
			for dp in [-6.0, -12.0, -18.0]:
				options.append([ArcSim.Shell.BOUNCER, clampf(float(_best[0]) + da * flat, 5.0, 175.0), clampf(float(_best[1]) + dp, 10.0, 100.0)])
	if force_shell >= 0:
		options = options.filter(func(o: Array) -> bool: return int(o[0]) == force_shell or int(o[0]) == 0)
		if options.size() > 1:
			options.pop_front()
	var pick: Array = options[0]
	var pick_v := -INF
	# Judge each shell over the misses this hand really makes (the answer
	# and a near miss either side): a spread shell is forgiving.
	var e: float = 0.0 if perfect else float(NOISE_POWER[skill]) * 0.6
	for o: Array in options:
		var v := _value(int(o[0]), float(o[1]), float(o[2]))
		if e > 0.0 and v > -1000.0:
			v = (v + _value(int(o[0]), float(o[1]), float(o[2]) + e) + _value(int(o[0]), float(o[1]), float(o[2]) - e)) / 3.0
		if int(o[0]) == ArcSim.Shell.STANDARD:
			v += 6.0  # specials are scarce: only for a clear gain
		else:
			v += rng.randf_range(-4.0, 4.0)
			# A skipper that lands at all is worth showing off: hops read
			# well and the lower damage is offset by the surprise angle.
			if int(o[0]) == ArcSim.Shell.BOUNCER and v > 25.0:
				v += 14.0
		if v > pick_v:
			pick_v = v
			pick = o
	shell = int(pick[0])
	_best[0] = float(pick[1])
	_best[1] = float(pick[2])
	_add_noise()

## Hand noise on the answer (see NOISE / CORRECT / JITTER).
func _add_noise() -> void:
	target = _target.seat
	if perfect:
		return
	var e: Array
	if _err.has(_target.seat):
		var last: Array = _err[_target.seat]
		e = [float(last[0]) * CORRECT[skill] + rng.randfn(0.0, JITTER_ANGLE[skill]),
			float(last[1]) * CORRECT[skill] + rng.randfn(0.0, JITTER_POWER[skill])]
	else:
		e = [rng.randfn(0.0, NOISE_ANGLE[skill]), rng.randfn(0.0, NOISE_POWER[skill])]
	_err[_target.seat] = e
	_best[0] = clampf(float(_best[0]) + float(e[0]), 0.0, 180.0)
	_best[1] = clampf(float(_best[1]) + float(e[1]), 5.0, 100.0)

## What a shot would do: damage to rivals and knock-outs, minus own harm.
func _value(kind: int, ang: float, pw: float) -> float:
	var s := _sim.clone()
	var rec := s.fire(seat, ang, pw, kind)
	if rec.is_empty():
		return -INF
	var me := s.cannon(seat)
	var v := float(rec.dealt) + float(rec.kills) * 45.0 - float(rec.self) * 1.6
	if me != null and not me.alive:
		v -= 200.0
	return v
