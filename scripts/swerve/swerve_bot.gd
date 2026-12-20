class_name SwerveBot
extends RefCounted
## A Swerveline bot: every so often (its reaction beat) it tries a handful
## of steering plans on the host's grid (hold a turn for a moment, then
## another), scores each by how far it gets before hitting anything, how
## much room is left at its end, orbs it passes and (hard bots) how well it
## cuts across a rival's line, and steers by the best one until the next
## beat. Gaps in trails are just free floor to it, so it slips through them.
##
## Skills differ in how far ahead they look, how often they think, how
## noisy their judgement is and what they go for:
##   easy   looks 0.55 s ahead for trails (1.1 s for walls, so it loses
##          to people, not to the arena), thinks 4 times a second, wanders
##          when the floor is open and grabs orbs on a whim;
##   normal looks 0.85 s ahead with two-step plans, 8 times a second;
##   hard   looks 1.3 s ahead, 12 times a second, likes open floor, takes
##          every orb it safely can, treats the road just ahead of every
##          rival as trail already (it will be by the time it gets there)
##          and cuts across rivals' lines only well in front of them.

const HORIZON := [0.55, 0.85, 1.3]
const BEAT := [0.24, 0.13, 0.085]
const TWO_STEP := [false, true, true]
const NOISE := [70.0, 30.0, 9.0]
const ORB_WANT := [0.7, 0.8, 1.0]
const WANDER := [0.9, 0.35, 0.0]
const CUT := [0.15, 0.6, 1.2]
const ROOM := [0.25, 0.7, 1.0]
## How far ahead walls and obstacles are seen (trails only to HORIZON).
const WALL_LOOK := [1.1, 1.3, 1.6]
## Rivals' roads ahead count as trail (hard).
const AWARE := [false, false, true]
const STEPS_PER_S := 24.0
const NAMES := ["easy", "normal", "hard"]

var skill := 1
var rng := RandomNumberGenerator.new()
# This bot's knobs (from its skill; a human model sets its own).
var horizon := 1.0
var beat := 0.1
var two_step := true
var noise := 14.0
var orb_want := 0.8
var wander := 0.35
var cut := 0.25
var room_k := 0.7
var fine := false
var aware := false
var wall_look := 1.0
var turn := 0.0
var _cool := 0.0
var _wander := 0.0
var _wander_in := 0.0
## How much this bot has turned lately (radians, fading over ~4 s): a bot
## that keeps circling one way prefers to straighten out when it safely can.
var _spin := 0.0
## Plans tried (tests count them).
var plans := 0

func _init(p_skill := 1, seed := 0) -> void:
	skill = clampi(p_skill, 0, 2)
	rng.seed = seed if seed != 0 else randi()
	horizon = HORIZON[skill]
	beat = BEAT[skill]
	two_step = TWO_STEP[skill]
	noise = NOISE[skill]
	orb_want = ORB_WANT[skill]
	wander = WANDER[skill]
	cut = CUT[skill]
	room_k = ROOM[skill]
	fine = skill == 2
	aware = AWARE[skill]
	wall_look = WALL_LOOK[skill]
	_cool = rng.randf() * beat

## The turn for this tick (-1..1).
func think(sim: SwerveSim, h: SwerveSim.Head, dt: float) -> float:
	_cool -= dt
	_wander_in -= dt
	_spin = _spin * exp(-dt / 4.0) + turn * SwerveSim.TURN * dt
	if _wander_in <= 0.0:
		_wander_in = rng.randf_range(0.5, 1.6)
		# Gentle bends: an easy bot drifts, it doesn't spin itself into a knot.
		_wander = [-0.55, -0.3, 0.0, 0.0, 0.3, 0.55][rng.randi() % 6]
	if _cool > 0.0:
		return turn
	_cool = beat * rng.randf_range(0.8, 1.25)
	turn = decide(sim, h)
	return turn

## The best plan's first turn, now.
func decide(sim: SwerveSim, h: SwerveSim.Head) -> float:
	var firsts: Array = [-1.0, -0.45, 0.0, 0.45, 1.0] if fine else [-1.0, 0.0, 1.0]
	var seconds: Array = [-1.0, 0.0, 1.0] if two_step else []
	var hz := horizon
	var best := -1e9
	var best_turn := 0.0
	var best_safe := 0.0
	var rival := _nearest_rival(sim, h)
	var near := _rivals_near(sim, h) if aware else []
	for a: float in firsts:
		var opts: Array = seconds if not seconds.is_empty() else [a]
		var t1 := hz * 0.35 if not seconds.is_empty() else hz
		var top := -1e9
		for b: float in opts:
			var s := _rollout(sim, h, a, t1, b, hz - t1, rival, near)
			top = maxf(top, s)
		top += rng.randfn(0.0, noise)
		if absf(_spin) > 5.0 and signf(a) == signf(_spin):
			# Coiling: most of a circle lately, the same way. Looks robotic.
			top -= 110.0 * absf(a) * minf(1.0, (absf(_spin) - 5.0) / 2.0 + 0.4)
		if top > best:
			best = top
			best_turn = a
	best_safe = best
	# Easy bots meander while the floor ahead is open.
	if wander > 0.0 and best_safe > SwerveSim.SPEED * hz * 0.9 and rng.randf() < wander:
		var w := _rollout(sim, h, _wander, hz * 1.6, _wander, 0.0, null, [])
		if w > SwerveSim.SPEED * hz * 1.6 * 0.85:
			return _wander
	return best_turn

## As a spirit: get across the road just ahead of a rival still going, so
## the next burst lands there. Easy spirits drift and pick anyone; hard ones
## go for the leader in points and time the cut.
func spirit_think(sim: SwerveSim, h: SwerveSim.Head, dt: float) -> float:
	_cool -= dt
	if _cool > 0.0:
		return turn
	_cool = beat * rng.randf_range(0.8, 1.25)
	var best: SwerveSim.Head = null
	var bd := INF
	for o in sim.heads:
		if not o.alive:
			continue
		var d := o.pos.distance_to(h.pos) - (float(o.points) * 30.0 if skill == 2 else 0.0)
		if d < bd:
			bd = d
			best = o
	if best == null:
		turn = 0.0
		return turn
	# Where the rival will be when the next burst is half laid.
	var lead_t := clampf(h.burst_next + SwerveSim.BURST_LEN * 0.5, 0.3, 1.6)
	var aim := best.pos + Vector2.from_angle(best.ang) * sim.speed_of(best) * lead_t
	var want := (aim - h.pos).angle() + rng.randfn(0.0, [0.6, 0.3, 0.1][skill])
	var diff := wrapf(want - h.ang, -PI, PI)
	turn = clampf(diff * 2.5, -1.0, 1.0)
	return turn

## Rivals close enough to matter: [pos, dir * speed, half widths].
func _rivals_near(sim: SwerveSim, h: SwerveSim.Head) -> Array:
	var out: Array = []
	var reach := SwerveSim.SPEED * horizon * 2.2
	for o in sim.heads:
		if o == h or not o.alive or o.pos.distance_to(h.pos) > reach:
			continue
		out.append([o.pos, Vector2.from_angle(o.ang) * sim.speed_of(o), (SwerveSim.width_of(o) + SwerveSim.width_of(h)) * 0.5 + 6.0])
	return out

func _nearest_rival(sim: SwerveSim, h: SwerveSim.Head) -> SwerveSim.Head:
	if cut <= 0.0:
		return null
	var best: SwerveSim.Head = null
	var bd := 220.0
	for o in sim.heads:
		if o == h or not o.alive:
			continue
		var d := o.pos.distance_to(h.pos)
		if d < bd:
			bd = d
			best = o
	return best

## Hold turn `a` for t1 s, then `b` for t2 s: distance survived, plus room
## at the end, orbs on the way and a cut across a rival's line.
func _rollout(sim: SwerveSim, h: SwerveSim.Head, a: float, t1: float, b: float, t2: float, rival: SwerveSim.Head, near: Array) -> float:
	plans += 1
	var p := h.pos
	var ang := h.ang
	var sp := sim.speed_of(h)
	var w := SwerveSim.width_of(h)
	var dt := 1.0 / STEPS_PER_S
	var ghost := h.fx.has(SwerveSim.Orb.GHOST)
	var wrap := h.fx.has(SwerveSim.Orb.WRAP)
	var rev := -1.0 if h.fx.has(SwerveSim.Orb.RIVAL_REVERSE) else 1.0
	var grace := sim.tick - sim.own_grace(h)
	var total := t1 + t2
	var n := int(ceil(total * STEPS_PER_S))
	var score := 0.0
	var bonus := 0.0
	var got := {}
	var rdir := Vector2.ZERO
	var rsp := 0.0
	if rival != null:
		rdir = Vector2.from_angle(rival.ang)
		rsp = sim.speed_of(rival)
	for i in range(n):
		var t := (i + 1) * dt
		var tv := a if t <= t1 else b
		ang += tv * rev * SwerveSim.TURN * dt
		p += Vector2.from_angle(ang) * sp * dt
		if wrap and not sim.arena.inside(p):
			# Through the edge: count it as open floor, stop looking.
			score += sp * (total - t)
			break
		var hit := sim.probe(h.slot, p, ang, w, grace, ghost, wrap)
		if hit != 0:
			return score - 400.0 + bonus * 0.2
		if i % 2 == 0:
			for r: Array in near:
				# Where that rival will have laid trail by now, going straight on
				# (its head included, a little beyond).
				var r0: Vector2 = r[0]
				var r1: Vector2 = r0 + (r[1] as Vector2) * (t + 0.15)
				if Geometry2D.get_closest_point_to_segment(p, r0, r1).distance_to(p) < float(r[2]):
					return score - 260.0 + bonus * 0.2
		score += sp * dt
		for o in sim.orbs:
			if not got.has(o.id) and p.distance_to(o.pos) < SwerveSim.ORB_R + w * 0.5 + 3.0:
				got[o.id] = true
				bonus += 55.0 * orb_want * (0.4 if o.kind == SwerveSim.Orb.SLOW and skill == 2 else 1.0)
		if rival != null and i % 3 == 0:
			# Crossing the rival's road ahead of it, before it gets there.
			var rel := p - rival.pos
			var along := rel.dot(rdir)
			if along > 25.0 and along < 160.0 and absf(rel.cross(rdir)) < 10.0 and t < along / maxf(1.0, rsp):
				bonus += 30.0 * cut
	# Past the horizon, walls and obstacles still count (on the last turn).
	var wall_steps := int(ceil(maxf(0.0, wall_look - total) * STEPS_PER_S * 0.5))
	var wp := p
	var wa := ang
	for i in range(wall_steps):
		wa += b * rev * SwerveSim.TURN * dt * 2.0
		wp += Vector2.from_angle(wa) * sp * dt * 2.0
		var v := sim.probe(h.slot, wp, wa, w, grace, true, wrap)
		if v == SwerveSim.OUT or v == SwerveSim.OBST:
			return score - 300.0 + i * 4.0 + bonus * 0.2
	# Room left at the end of the plan.
	var room := 0.0
	var fwd := Vector2.from_angle(ang)
	for k: float in [0.0, 0.5, -0.5, 1.1, -1.1]:
		room += sim.ray(h.slot, p, fwd.rotated(k), 150.0, grace)
	return score + room * 0.25 * room_k + bonus

static func skill_name(s: int) -> String:
	return NAMES[clampi(s, 0, 2)]
