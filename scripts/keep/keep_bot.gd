class_name KeepBot
extends RefCounted
## A keep's AI (host only): predicts where the next spark crosses its ward's
## track (bouncing off the walls on the way), slides there late and a bit
## off depending on skill, and tries to angle the return at the weakest
## opponent. Normal and hard bots sometimes catch a spark and aim the
## release. Writes the seat's `move` and `hold` like a player's input.

const REACT := [0.30, 0.17, 0.08]
## Aim error (radians along the track).
const ERR := [0.27, 0.17, 0.13]
## How much a second of watching shrinks the misjudgement of a spark.
const REFINE := [1.0, 0.8, 0.6]
## Wall bounces it sees ahead.
const FORESIGHT := [1, 2, 4]
const TOP := [0.72, 0.92, 1.0]
const CATCH := [0.0, 0.22, 0.4]

var seat := 0
var skill := 1
var rng := RandomNumberGenerator.new()
var _think_in := 0.0
var _target := 0.0
var _want_catch := false
var _was_holding := false
var _hold_for := 0.0
var _victim := -1
## The spark being read (its id and heading) and the misjudgement of it.
var _threat := ""
var _err := 0.0

func _init(p_seat: int, p_skill: int, seed_value := 0) -> void:
	seat = p_seat
	skill = clampi(p_skill, 0, 2)
	rng.seed = seed_value if seed_value != 0 else randi()

func think(sim: KeepSim, dt: float) -> void:
	var s := sim.seats[seat]
	if not s.alive or not sim.running:
		s.move = 0.0
		s.hold = false
		_was_holding = false
		if not sim.running:
			# Idle between rounds: drift to the middle.
			s.move = clampf(-s.off / 0.08, -1.0, 1.0) * 0.5
		return
	var held := sim.held_ball(seat)
	if held != null:
		if not _was_holding:
			_hold_for = rng.randf_range(0.25, 0.9)
			_victim = _pick_victim(sim)
		_was_holding = true
		_hold_for -= dt
		var desired := 0.0
		if _victim >= 0:
			var a := (held.pos - KeepSim.corner(seat)).angle()
			desired = clampf(angle_difference(a, (KeepSim.heart_pos(_victim) - held.pos).angle()), -KeepSim.DEFLECT, KeepSim.DEFLECT)
		s.move = clampf((desired - s.aim) / 0.12, -1.0, 1.0)
		s.hold = _hold_for > 0.0 or absf(desired - s.aim) > 0.05
		return
	_was_holding = false
	_think_in -= dt
	if _think_in <= 0.0:
		_think_in = REACT[skill] * rng.randf_range(0.7, 1.3)
		_plan(sim)
	s.move = clampf((_target - s.off) / 0.05, -1.0, 1.0) * TOP[skill]
	s.hold = _want_catch

func _plan(sim: KeepSim) -> void:
	var s := sim.seats[seat]
	var c := KeepSim.corner(seat)
	var mid := KeepSim.mid_angle(seat)
	var radius := KeepSim.WARD_R + KeepSim.WARD_T * 0.5 + KeepSim.BALL_R
	var best_t := INF
	var best_a := 0.0
	var best_p := Vector2.ZERO
	var best_key := ""
	for b: KeepSim.Ball in sim.balls:
		if b.dead or b.held_by >= 0 or b.wait > 0.0:
			continue
		var res := KeepSim.predict_cross(b.pos, b.vel, c, radius, 3.0, FORESIGHT[skill])
		if res.is_empty():
			continue
		var p: Vector2 = res[1]
		var a := (p - c).angle()
		if absf(angle_difference(mid, a)) > PI * 0.25 + 0.08:
			continue
		if float(res[0]) < best_t:
			best_t = float(res[0])
			best_a = a
			best_p = p
			best_key = "%d:%d" % [b.id, int(b.vel.angle() * 20.0)]
	var lim := sim.off_limit(seat)
	var half := sim.ward_half(seat)
	if best_t == INF:
		# Nothing coming: shade toward the nearest spark's side, near the middle.
		_want_catch = false
		var nearest: KeepSim.Ball = null
		for b: KeepSim.Ball in sim.balls:
			if not b.dead and (nearest == null or b.pos.distance_to(c) < nearest.pos.distance_to(c)):
				nearest = b
		_target = 0.0
		if nearest != null:
			_target = clampf(angle_difference(mid, (nearest.pos - c).angle()) * 0.5, -lim, lim)
		return
	_want_catch = s.catch_cd <= 0.0 and rng.randf() < CATCH[skill]
	var k := 0.0
	if not _want_catch:
		var victim := _pick_victim(sim)
		if victim >= 0 and skill > 0:
			var want := angle_difference(best_a, (KeepSim.heart_pos(victim) - best_p).angle())
			k = clampf(want / KeepSim.DEFLECT, -0.8, 0.8)
		else:
			k = rng.randf_range(-0.5, 0.5)
	# One misjudgement per spark and heading (bigger when it is far off),
	# refined a little on each look.
	if best_key != _threat:
		_threat = best_key
		_err = rng.randfn(0.0, ERR[skill]) * clampf(0.5 + best_t, 0.6, 1.6)
	else:
		_err *= pow(REFINE[skill], REACT[skill])
	_target = clampf(angle_difference(mid, best_a) - k * half * 0.9 + _err, -lim, lim)

## A living opponent: for hard bots a breached keep (an open path to its
## heart), else the one with the fewest bricks; normal bots go for a breach
## half the time; otherwise any.
func _pick_victim(sim: KeepSim) -> int:
	var others: Array = []
	var open: Array = []
	for o: KeepSim.Seat in sim.seats:
		if o.alive and o.index != seat:
			others.append(o)
			if KeepSim.breached(o.bricks):
				open.append(o)
	if others.is_empty():
		return -1
	if skill >= 2:
		var pool: Array = open if not open.is_empty() else others
		pool.sort_custom(func(a: KeepSim.Seat, b: KeepSim.Seat) -> bool: return KeepSim._bits(a.bricks) < KeepSim._bits(b.bricks))
		return (pool[0] as KeepSim.Seat).index
	if skill == 1 and not open.is_empty() and rng.randf() < 0.5:
		return (open[rng.randi() % open.size()] as KeepSim.Seat).index
	return (others[rng.randi() % others.size()] as KeepSim.Seat).index
