class_name ArcBot
extends RefCounted
## An Arcline bot's turn. It picks a target, solves for a ballistic shot on a
## copy of the terrain and wind, then evaluates a tactical shortlist from its
## 32-weapon arsenal (direct firearms, seekers, diggers, critters, knockback,
## air strikes, superweapons and utilities) before adding human-like aim noise.

const NOISE_ANGLE := [6.5, 3.6, 1.5]
const NOISE_POWER := [7.5, 4.0, 1.7]
const CORRECT := [0.72, 0.62, 0.45]
const JITTER_ANGLE := [1.8, 1.2, 0.6]
const JITTER_POWER := [2.4, 1.4, 0.7]
const WIND_ERR := [2.0, 1.1, 0.35]
const THINK := [2.0, 1.5, 1.1]
const CROWD_THINK := 0.5
const BATCH := 36
## Time a frame may spend weighing weapons (at least one shot is tried).
const WEIGH_USEC := 3000
## The aiming traces stop for the frame after this long too, however few ran.
const AIM_USEC := 5000
## Look tuning / tests (--arc-force-shell): fire this weapon whenever stocked.
static var force_shell := -1

var seat := 0
var skill := 1
var rng := RandomNumberGenerator.new()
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
## The weapons still to try, weighed one shot at a time (_weigh) so a turn
## never stalls a frame: [kind, angle, power], and where in the list we are.
var _options: Array = []
var _opt_i := 0
var _opt_try := 0
var _opt_sum := 0.0
var _pick: Array = []
var _pick_v := -INF
var _start_angle := 45.0
var _start_power := 60.0
var angle := 45.0
var power := 60.0
var shell := 0
var ready := false
var target_seat := -1
var perfect := false
var target := -1
var opener := false
var _goal2 := Vector2.INF
const NEAR_MISS := 58.0

func _init(p_seat: int, p_skill: int, seed_v := 0) -> void:
	seat = p_seat
	skill = clampi(p_skill, 0, 2)
	if seed_v != 0:
		rng.seed = seed_v
	else:
		rng.randomize()

func begin(sim: ArcSim) -> void:
	_sim = sim.clone()
	if not perfect and not opener:
		_sim.wind = clampf(_sim.wind + rng.randfn(0.0, WIND_ERR[skill]), -ArcSim.WIND_MAX * 1.2, ArcSim.WIND_MAX * 1.2)
	_me = _sim.cannon(seat)
	ready = false
	_done = false
	_options.clear()
	_t = 0.0
	_think = THINK[skill] * rng.randf_range(0.8, 1.25)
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
		var score := absf(c.x - _me.x) * 0.6 + c.hp * 3.0 + rng.randf_range(0.0, 260.0)
		if score < best_score:
			best_score = score
			best = c
	return best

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

func _near_spot(dir: float) -> Vector2:
	var c := _target.center()
	var p := Vector2(c.x + dir * NEAR_MISS, _sim.surface(c.x + dir * NEAR_MISS))
	for k in range(4, 160, 4):
		var x := clampf(c.x + dir * k, 4.0, _sim.width - 4.0)
		p = Vector2(x, _sim.surface(x))
		if p.distance_to(c) >= NEAR_MISS:
			break
	return p

func _score_opener(ang: float, pw: float) -> float:
	var s := _sim.clone()
	var rec := s.fire(seat, ang, pw, ArcSim.Shell.STANDARD)
	if rec.is_empty() or int(rec.self) > 0:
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

func think(dt: float) -> void:
	_t += dt
	if not _options.is_empty():
		var until := Time.get_ticks_usec() + WEIGH_USEC
		while not _options.is_empty() and Time.get_ticks_usec() < until:
			_weigh()
	elif not _done:
		var n := 0
		var stop := Time.get_ticks_usec() + AIM_USEC
		while n < BATCH and _ci < _cands.size() and (n == 0 or Time.get_ticks_usec() < stop):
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
				_finish()
				_done = _options.is_empty()
	var f := clampf(_t / _think, 0.0, 1.0)
	f = f * f * (3.0 - 2.0 * f)
	var disp_a := float(_best[0])
	var disp_p := float(_best[1])
	var want_a := disp_a if _done else lerpf(_start_angle, disp_a, 0.5)
	var want_p := disp_p if _done else lerpf(_start_power, disp_p, 0.5)
	angle = lerpf(_start_angle, want_a, f)
	power = lerpf(_start_power, want_p, f)
	if _done and _t >= _think:
		angle = float(_best[0])
		power = float(_best[1])
		ready = true

func _high_ground_x() -> float:
	var best_x := _me.x
	var best_y := _me.y
	for x_step in range(80, int(_sim.width) - 80, 48):
		var fx := float(x_step)
		var sy := _sim.rest_y(fx)
		var safe := true
		for oc in _sim.cannons:
			if oc.alive and oc.seat != seat and absf(oc.x - fx) < 110.0:
				safe = false
				break
		if safe and sy < best_y - 18.0:
			best_y = sy
			best_x = fx
	return best_x

## Tailored (kind, angle, power) candidates for any weapon in the 32-item arsenal.
func _candidates_for(kind: int, base_a: float, base_p: float) -> Array:
	var right := _target.x >= _me.x
	var flat := -1.0 if base_a < 90.0 else 1.0
	match kind:
		ArcSim.Shell.STANDARD, ArcSim.Shell.CLUSTER, ArcSim.Shell.TRIPLE, ArcSim.Shell.FRAG, ArcSim.Shell.NAPALM, ArcSim.Shell.VENOM:
			return [[kind, base_a, base_p]]
		ArcSim.Shell.DIGGER:
			return [[kind, base_a, clampf(base_p - 2.0, 10.0, 100.0)]]
		ArcSim.Shell.BOUNCER:
			return [
				[kind, clampf(base_a + 10.0 * flat, 6.0, 174.0), clampf(base_p - 10.0, 12.0, 100.0)],
				[kind, base_a, clampf(base_p - 6.0, 12.0, 100.0)],
			]
		ArcSim.Shell.HOMER:
			return [
				[kind, lerpf(base_a, 90.0, 0.25), clampf(base_p * 0.94, 24.0, 96.0)],
				[kind, base_a, base_p],
			]
		ArcSim.Shell.BOOMER:
			return _boomer_candidates(right)
		ArcSim.Shell.FALCON:
			return [[kind, 70.0 if right else 110.0, 74.0]]
		ArcSim.Shell.DYNAMITE:
			return [[kind, 45.0 if right else 135.0, clampf(base_p * 2.15, 25.0, 100.0)]]
		ArcSim.Shell.MINE, ArcSim.Shell.SENTRY:
			return [[kind, base_a, clampf(base_p * 1.32, 20.0, 100.0)]]
		ArcSim.Shell.TESLA, ArcSim.Shell.BANANA, ArcSim.Shell.HOLY:
			# They leave the barrel slower than a plain shell.
			var slow: float = {ArcSim.Shell.TESLA: 0.92, ArcSim.Shell.BANANA: 0.95, ArcSim.Shell.HOLY: 0.88}[kind]
			return [
				[kind, base_a, clampf(base_p / slow, 14.0, 100.0)],
				[kind, base_a, clampf(base_p / slow - 6.0, 14.0, 100.0)],
			]
		ArcSim.Shell.SHOTGUN, ArcSim.Shell.GATLING, ArcSim.Shell.RAILGUN, ArcSim.Shell.BATTER:
			var dv := _target.center() - (_me.center() + Vector2(0, -4))
			var deg := clampf(rad_to_deg(atan2(-dv.y, dv.x)), 2.0, 178.0)
			var lift := 0.0 if kind == ArcSim.Shell.RAILGUN else (dv.length() / 330.0) * (1.0 if right else -1.0)
			return [[kind, clampf(deg + lift, 2.0, 178.0), 86.0]]
		ArcSim.Shell.FLAMER:
			return [[kind, base_a, clampf(base_p * 1.35, 30.0, 100.0)]]
		ArcSim.Shell.ROVER:
			return [
				[kind, base_a, clampf(base_p * 1.08, 18.0, 96.0)],
				[kind, clampf(base_a + 8.0 * flat, 10.0, 170.0), clampf(base_p * 0.94, 15.0, 92.0)],
			]
		ArcSim.Shell.JUMPPACK:
			var hx := _high_ground_x()
			var jright := hx >= _me.x
			var dist := clampf(absf(hx - _me.x) / 9.0, 28.0, 88.0)
			return [[kind, 62.0 if jright else 118.0, dist]]
		ArcSim.Shell.AIRSTRIKE, ArcSim.Shell.CARPET, ArcSim.Shell.BUSTER, ArcSim.Shell.ORBITAL, ArcSim.Shell.ANVIL:
			var tu := ArcSim.x_to_target_power(_target.x, _sim.width)
			return [[kind, 45.0 if right else 135.0, tu]]
		ArcSim.Shell.METEORS:
			return [[kind, 55.0 if right else 125.0, 55.0]]
		ArcSim.Shell.TELEPORT:
			var tx := _high_ground_x()
			return [[kind, 90.0, ArcSim.x_to_target_power(tx, _sim.width)]]
		ArcSim.Shell.GIRDER:
			var gx := clampf(_me.x + (54.0 if right else -54.0), 56.0, _sim.width - 56.0)
			return [[kind, 62.0 if right else 118.0, ArcSim.x_to_target_power(gx, _sim.width)]]
	return [[kind, base_a, base_p]]

## A boomerang flies out `d` = 2v²·s/g·(c − k·s) before it is back at the
## height it left (s, c: the angle's sine and cosine; k: pull / gravity).
func _boomer_candidates(right: bool) -> Array:
	var d := absf(_target.x - _me.x)
	var g := ArcSim.GRAVITY * ArcSim.BOOMER_FLOAT
	var toward := (1.0 if right else -1.0) * _sim.wind * ArcSim.WIND_ACCEL * 0.3
	var k := (ArcSim.BOOMER_PULL - toward) / g
	var out: Array = []
	for elev: float in [32.0, 44.0]:
		var s := sin(deg_to_rad(elev))
		var c := cos(deg_to_rad(elev))
		var pw := sqrt(d * g / (2.0 * s * maxf(0.05, c - k * s))) / (ArcSim.MAX_SPEED * ArcSim.BOOMER_SPEED) * 100.0
		for f: float in [0.95, 1.0, 1.05]:
			out.append([ArcSim.Shell.BOOMER, elev if right else 180.0 - elev, clampf(pw * f, 15.0, 100.0)])
	return out

func _finish() -> void:
	if _target == null or _me == null:
		return
	var base_a := float(_best[0])
	var base_p := float(_best[1])
	var ammo := _me.ammo
	if opener:
		shell = ArcSim.Shell.STANDARD
		target = _target.seat
		return

	if force_shell >= 0 and force_shell < ammo.size() and (force_shell == 0 or ammo[force_shell] != 0):
		var forced := _candidates_for(force_shell, base_a, base_p)
		var best_f: Array = forced[0]
		var best_fv := -INF
		for o: Array in forced:
			var fv := _value(int(o[0]), float(o[1]), float(o[2]))
			if fv > best_fv:
				best_fv = fv
				best_f = o
		shell = int(best_f[0])
		_best[0] = float(best_f[1])
		_best[1] = float(best_f[2])
		_add_noise()
		return

	if skill == 0 and not perfect:
		var have: Array = []
		for k in range(1, ammo.size()):
			if ammo[k] > 0 and not (k in [ArcSim.Shell.TELEPORT, ArcSim.Shell.GIRDER, ArcSim.Shell.JUMPPACK]):
				if not ArcSim.is_superweapon(k) or _sim.heat > 1.01:
					have.append(k)
		shell = ArcSim.Shell.STANDARD
		if not have.is_empty() and rng.randf() < 0.36:
			var pick_k := int(have[rng.randi() % have.size()])
			var cands := _candidates_for(pick_k, base_a, base_p)
			shell = pick_k
			_best[0] = float(cands[0][1])
			_best[1] = float(cands[0][2])
		_add_noise()
		return

	var options: Array = [[ArcSim.Shell.STANDARD, base_a, base_p]]
	var flood_close := _sim.tide < ArcSim.NO_TIDE and _me.y > _sim.tide - 95.0
	var blocked := float(_best[2]) > 46.0

	# Escape rising flood water with Teleport or Jump Pack when about to sink!
	if flood_close:
		for esc in [ArcSim.Shell.TELEPORT, ArcSim.Shell.JUMPPACK]:
			if ammo[esc] > 0:
				options.append_array(_candidates_for(esc, base_a, base_p))

	# Build a tactical shortlist of up to 7 stocked offensive weapons so think stays fast.
	var priority: Array[int] = []
	if blocked:
		for k in [ArcSim.Shell.BUSTER, ArcSim.Shell.AIRSTRIKE, ArcSim.Shell.FALCON, ArcSim.Shell.HOMER, ArcSim.Shell.DIGGER]:
			if ammo[k] > 0:
				priority.append(k)
	else:
		for k in [ArcSim.Shell.RAILGUN, ArcSim.Shell.SHOTGUN, ArcSim.Shell.BATTER, ArcSim.Shell.CLUSTER, ArcSim.Shell.FRAG]:
			if ammo[k] > 0:
				priority.append(k)
	var pool: Array[int] = []
	for k in range(1, ammo.size()):
		if ammo[k] <= 0 or k in [ArcSim.Shell.TELEPORT, ArcSim.Shell.JUMPPACK, ArcSim.Shell.GIRDER]:
			continue
		if ArcSim.is_superweapon(k) and _sim.heat <= 1.01 and _me.hp > 55:
			continue
		if not priority.has(k):
			pool.append(k)
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var chosen: Array[int] = []
	for k in priority + pool:
		if chosen.size() >= 7:
			break
		if not chosen.has(k):
			chosen.append(k)
	for k in chosen:
		options.append_array(_candidates_for(k, base_a, base_p))

	_options = options
	_opt_i = 0
	_opt_try = 0
	_opt_sum = 0.0
	_pick = options[0]
	_pick_v = -INF

## Tries one shot of the option at hand: as aimed, then a near miss either
## side. After its last try the option gets its score; after the last option
## the best one is taken.
func _weigh() -> void:
	var o: Array = _options[_opt_i]
	var kind := int(o[0])
	var e: float = 0.0 if perfect else float(NOISE_POWER[skill]) * 0.6
	if ArcSim.is_target_weapon(kind):
		e *= 0.28
	var v := _value(kind, float(o[1]), clampf(float(o[2]) + e * [0.0, 1.0, -1.0][_opt_try], 2.0, 100.0))
	_opt_sum += v
	_opt_try += 1
	var once := e <= 0.0 or v <= -1000.0 or kind in [ArcSim.Shell.METEORS, ArcSim.Shell.TELEPORT, ArcSim.Shell.JUMPPACK, ArcSim.Shell.GIRDER]
	if _opt_try < 3 and not once:
		return
	var score := _opt_sum / _opt_try
	if kind == ArcSim.Shell.STANDARD:
		score += 5.0
	else:
		score += rng.randf_range(-3.5, 4.5)
		if kind == ArcSim.Shell.BOUNCER and score > 25.0:
			score += 10.0
	if score > _pick_v:
		_pick_v = score
		_pick = o
	_opt_i += 1
	_opt_try = 0
	_opt_sum = 0.0
	if _opt_i < _options.size():
		return
	_options = []
	shell = int(_pick[0])
	_best[0] = float(_pick[1])
	_best[1] = float(_pick[2])
	_add_noise()
	_done = true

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
	var p_scale := 0.28 if ArcSim.is_target_weapon(shell) else 1.0
	_best[0] = clampf(float(_best[0]) + float(e[0]), 0.0, 180.0)
	_best[1] = clampf(float(_best[1]) + float(e[1]) * p_scale, 2.0, 100.0)

func _value(kind: int, ang: float, pw: float) -> float:
	var s := _sim.clone()
	var old_y := _me.y
	var rec := s.fire(seat, ang, pw, kind)
	if rec.is_empty():
		return -INF
	var me := s.cannon(seat)
	var v := float(rec.dealt) + float(rec.kills) * 48.0 - float(rec.self) * 1.6
	if me != null and not me.alive:
		v -= 250.0
	elif me != null and kind in [ArcSim.Shell.TELEPORT, ArcSim.Shell.JUMPPACK] and _sim.tide < ArcSim.NO_TIDE:
		var climb := old_y - me.y
		if climb > 25.0:
			v += climb * 0.65
	elif kind == ArcSim.Shell.SENTRY and s.props.size() > _sim.props.size():
		v += 16.0
	return v
