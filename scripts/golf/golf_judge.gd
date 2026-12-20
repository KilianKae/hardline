class_name GolfJudge
extends RefCounted
## Plays a generated hole before anyone does, and says whether it is a hole
## people can play and enjoy, and what its par is.
##
## Static checks: the tee spots are clear and dry, the cup sits on open felt,
## there is a dry route from tee to cup (water may be a shortcut, never the
## only way), and every piece stays inside the frame.
##
## Then play: golfers built from GolfBot but seeing like people (a few
## lines along the path and at the cup, a small fan of bank shots, and aim
## and power noise the size of a hand on a mouse and a thumb on a power
## meter), each alone on the hole. "Casual" and "good" players, a few of
## each. Plus an ace probe: the good player's best line from the tee, putted
## again and again with casual hands.
##
## Rejected: holes where casual players get stuck (picked up at the limit,
## or slow), holes that are a coin flip from the tee (the ace probe), and
## holes that play far from the par the course wanted. Par is what the good
## players take, rounded.

## Human models: [angle noise (rad), power noise (share), bank fan size].
const CASUAL := [0.045, 0.085, 6]
const GOOD := [0.022, 0.045, 12]
const RUNS := 4
const PROBE := 24
## Bands (see the class comment).
const MAX_PICKUP := 0.13
const MAX_CASUAL_OVER := 2.4
const MAX_PROBE_CASUAL := 0.12
const MAX_PROBE_GOOD := 0.3
const MAX_GOOD := 4.6
const MIN_GOOD := 1.6
## Tries per hole before settling for a near miss on par, then for anything playable.
const EXACT_TRIES := 6
const NEAR_TRIES := 14
const MAX_TRIES := 24

## A golfer who sees like a person (see the class comment).
class Model extends GolfBot:
	var a_noise := 0.03
	var p_noise := 0.06
	var fan := 8
	func _init(p_id: int, model: Array, seed_v: int) -> void:
		super(p_id, 1, seed_v)
		a_noise = float(model[0])
		p_noise = float(model[1])
		fan = int(model[2])
	func _candidates(hole: GolfHole, field: GolfField, from: Vector2) -> Array:
		var out: Array = []
		for k in range(fan):
			var a := TAU * k / fan + rng.randf_range(-0.1, 0.1)
			for p in [0.35, 0.7]:
				out.append([a, p])
		var here := field.at(from)
		for ahead in [80.0, 160.0, 260.0, 400.0]:
			if ahead > here + 20.0:
				break
			var q := field.ahead_of(from, ahead)
			var dir := q - from
			if dir.length() < 8.0 or not hole.raycast(from, dir.normalized(), dir.length()).is_empty():
				continue
			var rest := field.at(q)
			for k in [0.6, 1.1]:
				out.append([dir.angle(), GolfPhysics.power_for(dir.length() + rest * 0.5 * k)])
		var to_cup := hole.cup - from
		for k in [1.0, 1.15, 1.35]:
			out.append([to_cup.angle(), GolfPhysics.power_for(to_cup.length() * k + 30.0)])
		return out
	func _refine() -> void:
		_refined = true
	func _finalize() -> void:
		if _best.is_empty():
			_best = [aim, 0.5]
		plan_angle = float(_best[0]) + rng.randfn(0.0, a_noise)
		plan_power = clampf(float(_best[1]) * (1.0 + rng.randfn(0.0, p_noise)), 0.03, 1.0)
		_cands.clear()

## Why a hole fails the static checks ("" when it passes).
static func check(h: GolfHole) -> String:
	if not Rect2(28, 28, 944, 564).encloses(h.bounds):
		return "outside the frame"
	for i in range(8):
		var p := h.tee_slot(i)
		if not h.clear_at(p, 2.0) or h.in_sand(p) or h.slope_at(p) != Vector2.ZERO:
			return "tee spot %d blocked" % i
	if not h.clear_at(h.cup, 6.0) or h.in_sand(h.cup) or h.slope_at(h.cup).length() > 0.0:
		return "cup not on open felt"
	for k in range(8):
		var q := h.cup + Vector2.from_angle(TAU * k / 8.0) * 34.0
		if h.in_water(q):
			return "water at the cup"
	if h.tee.distance_to(h.cup) < 260.0:
		return "cup too near the tee"
	for sp: GolfHole.Spinner in h.spinners:
		if sp.c.distance_to(h.tee) < sp.length + 70.0 or sp.c.distance_to(h.cup) < sp.length + 40.0:
			return "pinwheel on the tee or cup"
	var dry := GolfField.new(h, true)
	if dry.at(h.tee) >= GolfField.FAR:
		return "no dry route"
	for i in range(8):
		if dry.at(h.tee_slot(i)) >= GolfField.FAR:
			return "tee spot %d cut off" % i
	return ""

## Plays the hole: casual and good golfers, alone, RUNS each, and the ace probe.
## `stop` (optional) is asked between runs: leaving mid-judge must not hitch.
## Returns {} when stopped.
static func measure(h: GolfHole, field: GolfField, seed_v: int, stop: Callable = Callable()) -> Dictionary:
	var out := {"casual": [], "good": [], "casual_out": 0, "aces": 0, "secs": []}
	for model: Array in [CASUAL, GOOD]:
		for r in range(RUNS):
			if stop.is_valid() and bool(stop.call()):
				return {}
			var res := _play(h, field, model, seed_v * 13 + r * 101 + (7 if model == GOOD else 0))
			(out.casual if model == CASUAL else out.good).append(res[0])
			if model == CASUAL and not bool(res[1]):
				out.casual_out += 1
			if int(res[0]) == 1:
				out.aces += 1
			out.secs.append(res[2])
	var probe := _probe(h, field, seed_v)
	out["probe_casual"] = probe[0]
	out["probe_good"] = probe[1]
	return out

## One golfer alone: [strokes, holed, seconds].
static func _play(h: GolfHole, field: GolfField, model: Array, seed_v: int) -> Array:
	var sim := GolfSim.new(h)
	sim.open = true
	sim.add_ball(1)
	var m := Model.new(1, model, seed_v)
	var t := 0.0
	while t < h.time_limit and not sim.all_done():
		var shot := m.think(sim, field, 1.0 / 30.0, 1000000)
		if not shot.is_empty():
			sim.shoot(1, float(shot[0]), float(shot[1]))
		sim.step(1.0 / 30.0)
		sim.drain_events()
		t += 1.0 / 30.0
	var b: GolfPhysics.Ball = sim.balls[1]
	var holed := b.state == GolfPhysics.State.SUNK
	if not sim.all_done():
		sim.time_out()
	return [sim.score_of(1), holed, t]

## The good golfer's best line from the tee, putted PROBE times with casual
## hands and with good hands: the share that drops. [casual, good].
static func _probe(h: GolfHole, field: GolfField, seed_v: int) -> Array:
	var sim := GolfSim.new(h)
	sim.open = true
	var b := sim.add_ball(1)
	var m := Model.new(1, GOOD, seed_v + 5)
	m.fan = 20
	# Let it plan without the clock running out.
	var plan: Array = []
	for _i in range(4000):
		var shot := m.think(sim, field, 1.0 / 30.0, 1000000)
		if not shot.is_empty():
			plan = [m._best[0], m._best[1], sim.time]
			break
		sim.time += 1.0 / 30.0
	if plan.is_empty():
		return [0.0, 0.0]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 99
	var res: Array = []
	for model: Array in [CASUAL, GOOD]:
		var hits := 0
		for _k in range(PROBE):
			var a := float(plan[0]) + rng.randfn(0.0, float(model[0]))
			var p := clampf(float(plan[1]) * (1.0 + rng.randfn(0.0, float(model[1]))), 0.03, 1.0)
			if _sinks(h, b, a, p, float(plan[2])):
				hits += 1
		res.append(float(hits) / PROBE)
	return res

static func _sinks(h: GolfHole, from: GolfPhysics.Ball, angle: float, pw: float, t0: float) -> bool:
	var b := from.copy()
	GolfPhysics.shoot(b, angle, pw)
	var ev: Array = []
	var t := t0
	for _i in range(int(7.0 * 60.0)):
		GolfPhysics.step_ball(b, h, t, 1.0 / 60.0, ev)
		t += 1.0 / 60.0
		if b.state == GolfPhysics.State.SUNK:
			return true
		if b.state == GolfPhysics.State.REST or b.state == GolfPhysics.State.WATER:
			return false
	return false

static func mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for v: Variant in a:
		s += float(v)
	return s / a.size()

## The verdict on a measured hole: {ok, why, par}.
static func verdict(m: Dictionary, want: int, attempt: int) -> Dictionary:
	var good := mean(m.good)
	var casual := mean(m.casual)
	var par := clampi(roundi(good), 2, 4)
	var why := ""
	if float(m.casual_out) / RUNS > MAX_PICKUP:
		why = "casual players stuck (%d of %d picked up)" % [m.casual_out, RUNS]
	elif casual - par > MAX_CASUAL_OVER:
		why = "too hard for casual players (%.1f on a par %d)" % [casual, par]
	elif good > MAX_GOOD:
		why = "too long (good players %.1f)" % good
	elif good < MIN_GOOD:
		why = "a tap-in (good players %.1f)" % good
	elif float(m.probe_casual) > MAX_PROBE_CASUAL or float(m.probe_good) > MAX_PROBE_GOOD:
		why = "an ace-fest (%.0f%% casual, %.0f%% good from the tee)" % [float(m.probe_casual) * 100.0, float(m.probe_good) * 100.0]
	elif attempt < EXACT_TRIES and par != want:
		why = "par %d, the course wants %d" % [par, want]
	elif attempt < NEAR_TRIES and absi(par - want) > 1:
		why = "par %d, the course wants %d" % [par, want]
	return {"ok": why == "", "why": why, "par": par, "good": good, "casual": casual}

## Lays out and judges hole `index` of a course until one passes.
## Returns {attempt, par, limit, time, hash, name, tries, log, stats, fallback}.
static func plan_hole(course_seed: int, index: int, theme: String, want: int, taken: Array, stop: Callable = Callable()) -> Dictionary:
	var log: Array = []
	var t0 := Time.get_ticks_msec()
	for attempt in range(MAX_TRIES):
		if stop.is_valid() and bool(stop.call()):
			break
		var d := GolfGen.make(course_seed, index, attempt, theme, want, taken)
		var h := GolfHole.build("gen", d)
		var why := check(h)
		if why != "":
			log.append("%d: %s" % [attempt, why])
			continue
		var field := GolfField.new(h)
		var m := measure(h, field, GolfGen.hole_seed(course_seed, index, attempt), stop)
		if m.is_empty():
			break
		var v := verdict(m, want, attempt)
		if not bool(v.ok):
			log.append("%d: %s" % [attempt, v.why])
			continue
		var par := int(v.par)
		var time := 35.0 + 10.0 * par + (5.0 if not (h.spinners.is_empty() and h.movers.is_empty()) else 0.0)
		h.par = par
		h.limit = par + 3
		h.time_limit = time
		return {"attempt": attempt, "par": par, "limit": par + 3, "time": time, "hash": geo_hash(h),
			"name": h.name, "tries": attempt + 1, "log": log, "fallback": false, "ms": Time.get_ticks_msec() - t0,
			"stats": {"good": v.good, "casual": v.casual, "casual_out": m.casual_out, "aces": m.aces,
				"probe_casual": m.probe_casual, "probe_good": m.probe_good, "features": d.features, "shape": d.shape}}
	return {"attempt": -1, "fallback": true, "tries": MAX_TRIES, "log": log, "ms": Time.get_ticks_msec() - t0}

## A fingerprint of everything that moves a ball: rails, zones, pieces, tee,
## cup. Rounded to a hundredth, so host and client agree on the same layout.
static func geo_hash(h: GolfHole) -> int:
	var parts := PackedStringArray()
	var q := func(v: Vector2) -> String: return "%d,%d" % [roundi(v.x * 100.0), roundi(v.y * 100.0)]
	for i in range(h.seg_a.size()):
		parts.append("%s|%s|%d" % [q.call(h.seg_a[i]), q.call(h.seg_b[i]), roundi(h.seg_r[i] * 100.0)])
	for group: Array in [h.green, h.blocks, h.sand, h.water]:
		parts.append("#")
		for poly: PackedVector2Array in group:
			for p: Vector2 in poly:
				parts.append(q.call(p))
	for s: Array in h.slopes:
		parts.append("s%s" % q.call(s[1]))
	for sp: GolfHole.Spinner in h.spinners:
		parts.append("p%s|%d|%d|%d|%d" % [q.call(sp.c), sp.arms, roundi(sp.length * 100.0), roundi(sp.speed * 1000.0), roundi(sp.phase * 1000.0)])
	for mv: GolfHole.Mover in h.movers:
		parts.append("m%s|%s|%s|%d" % [q.call(mv.a), q.call(mv.b), q.call(mv.amp), roundi(mv.speed * 1000.0)])
	for tn: GolfHole.Tunnel in h.tunnels:
		for p: Vector2 in tn.points:
			parts.append("t%s" % q.call(p))
	for j: Array in h.jumps:
		parts.append("j%s|%s" % [q.call(j[0]), q.call(j[1])])
	parts.append("c%s|%s" % [q.call(h.cup), q.call(h.tee)])
	return "".join(parts).hash()
