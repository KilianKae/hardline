class_name SumoBot
extends RefCounted
## An Edgeline bot: reads its marble, the rivals and the ring, and returns
## a push and buttons like a player's stick. Like Dropline's MarbleBot it
## steers by the difference between the velocity it wants and the one it
## has, so it handles momentum the way a player must.
##
## What it wants, in order: not to fall (if where it will be in a moment is
## no ground, or is about to crumble, it brakes and heads for the middle);
## to get on the inside of a rival (between them and the middle) and push
## them outward; and to dash when lined up and close, so the ram lands.
## Harder bots look further ahead, keep a wider margin from the edge, aim
## better, dash more readily and sidestep incoming dashes.

## Skills: 0 easy, 1 normal, 2 hard, and 3 ROOKIE, below easy: only quick
## play's first rung uses it (SumoConfig.QUICK_LADDER), so a newcomer's first
## matches are winnable.
const ROOKIE := 3
const SKILL_SPEED := [5.4, 8.0, 9.4, 4.6]
const SKILL_MARGIN := [0.9, 1.5, 2.0, 1.3]
const SKILL_LOOK := [0.35, 0.5, 0.62, 0.35]
const SKILL_GAIN := [2.0, 2.6, 3.2, 1.7]
## Seconds of patience after the dash is ready before it may be used again (min, max).
const SKILL_PATIENCE := [[1.5, 4.0], [0.8, 2.6], [0.4, 1.6], [2.5, 5.0]]
const SKILL_DODGE := [0.0, 0.4, 0.8, 0.0]
const SKILL_THINK := [0.4, 0.22, 0.1, 0.5]
const SKILL_AIM := [0.62, 0.2, 0.06, 0.7]
## How late a bot sees its rivals (s): a person's reaction time, so bots
## can't answer a dash the instant it starts.
const SKILL_LAG := [0.65, 0.28, 0.15, 0.75]
## How far ahead a bot reads the crumble's warning (share of the ring's warn
## time): a rookie notices a tile going late, like a newcomer.
const SKILL_FLOOR := [0.5, 0.65, 0.8, 0.1]
## The opening (round seconds, the countdown's 3 included): easy bots and
## rookies come at someone at once and dash readily and a bit wild, so the
## first seconds bring shoves, near misses and an early fall, and a newcomer
## has something to dodge. They still aim badly and react late: beatable.
const OPENING := 20.0
const SKILL_OPEN := [true, true, false, true]
const OPEN_PATIENCE := [0.3, 1.2]
## ... and they follow a rival nearer the edge than they should.
const OPEN_MARGIN := 0.6
## Target choice: how much less tempting a rival someone else is charging
## is, and how much more tempting a rival busy charging someone else is.
const CHASED := 3.0
const CHASER := 1.5
## Brake from full speed takes about this many metres per (m/s)^2.
const BRAKE := 1.0 / (2.0 * 21.0)

var skill := 1
var target_id := -1
var _rng := RandomNumberGenerator.new()
var _think_in := 0.0
var _aim_err := 0.0
var _patience := 1.0
var _dodge := Vector2.ZERO
var _dodge_t := 0.0
var _hold := 0.0
var _wander := Vector2.ZERO
## Temperament: a hunter chases anyone; a holder keeps the middle and only
## engages rivals that come within `reach` of it.
var reach := INF
var _post := Vector2.ZERO
var _idle := 0.0
## id -> recent copies of that rival's state (oldest first).
var _seen := {}
var _blocked := 0.0
var _flip := 0.0
## Seconds of lag on rivals (-1: the skill's own). A test's human model,
## which has its own reaction delay, sets 0.
var lag := -1.0
## A test's human model plays as itself: no bots' wild opening, and it reads
## the crumble's warning like a careful player (-1: the skill's own).
var wild := true
var floor_read := -1.0

func _init(p_skill := 1, seed_value := 0) -> void:
	skill = clampi(p_skill, 0, ROOKIE)
	_rng.seed = seed_value if seed_value != 0 else randi()
	if _rng.randf() < 0.45:
		reach = _rng.randf_range(4.0, 6.0)
		_post = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.5, 2.5)

## [push (world xz, length <= 1), buttons] for this step. `rivals` maps
## id -> SumoState for every other marble in the round.
func think(me: SumoPhysics.SumoState, arena: SumoArena, rivals: Dictionary, t: float, dt: float) -> Array:
	if not me.alive() or me.frozen:
		return [Vector2.ZERO, 0]
	rivals = _late(rivals, dt)
	var p := Vector2(me.pos.x, me.pos.z)
	var v := Vector2(me.vel.x, me.vel.z)
	var speed := v.length()
	_think_in -= dt
	_hold -= dt
	_dodge_t -= dt
	_flip = maxf(0.0, _flip - dt)
	var opening := _opening(t)
	if me.dash_cd > 0.0:
		var pat: Array = OPEN_PATIENCE if opening else SKILL_PATIENCE[skill]
		_patience = _rng.randf_range(pat[0], pat[1])
	else:
		_patience -= dt
	if _think_in <= 0.0:
		_think_in = float(SKILL_THINK[skill]) * _rng.randf_range(0.7, 1.3)
		_aim_err = _rng.randf_range(-1.0, 1.0) * float(SKILL_AIM[skill])
		_pick_target(me, arena, rivals, t)
		_check_dodge(me, rivals)
		if _rng.randf() < 0.3:
			_wander = Vector2.from_angle(_rng.randf() * TAU) * 0.6
	var margin: float = SKILL_MARGIN[skill] * (OPEN_MARGIN if opening else 1.0)
	var look: float = SKILL_LOOK[skill]
	# The turntable's post owns the very middle: hold a ring round it.
	var core := _core(arena, t)
	var home := arena.home_for(p)
	if core > 0.0:
		home = (p.normalized() if p.length() > 0.1 else Vector2(1, 0)) * (core + 0.9)
	var to_home := home - p
	var home_dir := to_home.normalized() if to_home.length() > 0.3 else Vector2.ZERO
	# Danger: where we stop if we brake now, and where we'll be in a moment.
	var stop_at := p + (v.normalized() * (speed * speed * BRAKE + margin * 0.5) if speed > 0.3 else Vector2.ZERO)
	var soon := p + v * look
	var warn := t + arena.warn * (float(SKILL_FLOOR[skill]) if floor_read < 0.0 else floor_read)
	var here_ok := arena.floor_ok(p, warn)
	var danger := 0.0
	if not arena.floor_ok(stop_at, warn) or not arena.floor_ok(soon, warn):
		danger = 1.0
	elif not here_ok:
		danger = 0.8
	else:
		# Close to the edge in the way we roll (or outward when still).
		var probe := v.normalized() if speed > 1.0 else -home_dir
		if probe != Vector2.ZERO:
			var room := arena.edge_distance(p, probe, warn, margin + 2.0)
			danger = clampf(1.0 - room / (margin + 1.5), 0.0, 1.0) * 0.6
	var want := Vector2.ZERO
	var buttons := 0
	var target: SumoPhysics.SumoState = rivals.get(target_id)
	if target != null and not target.alive():
		target = null
	if target != null:
		var tp := Vector2(target.pos.x, target.pos.z)
		var tv := Vector2(target.vel.x, target.vel.z)
		var lead := tp + tv * clampf(p.distance_to(tp) / 10.0, 0.05, 0.35)
		var out_dir := tp.normalized() if tp.length() > 0.3 else Vector2.from_angle(target.pos.x + target.pos.z)
		if arena.hole_r > 0.0 and tp.length() < arena.home_for(tp).length():
			# On a ring round a hole, the hole is the nearer edge: shove them in.
			out_dir = -out_dir
		if core > 0.0 and tp.length() < core + 0.3:
			# Hiding by the post: shove it straight off the hub.
			out_dir = (tp - p).normalized()
		# Get on the inside: behind them as seen from the edge, then charge.
		var stage := tp - out_dir * 1.8
		var to_t := lead - p
		var inside := (p - tp).dot(out_dir) < -0.4
		if inside and core > 0.0 and p.length() > core and tp.length() > core \
				and Geometry2D.get_closest_point_to_segment(Vector2.ZERO, p, tp).length() < core * 0.8:
			inside = false
		# Two marbles chasing each other round the post (the table carries
		# both): after a while, go round the other way to meet.
		var blocked := core > 0.0 and Geometry2D.get_closest_point_to_segment(Vector2.ZERO, p, tp).length() < 0.9
		_blocked = _blocked + dt if blocked else maxf(0.0, _blocked - dt)
		if _blocked > 3.0:
			_blocked = 0.0
			_flip = 2.0
		var aim: Vector2
		if inside or p.distance_to(tp) < 1.6:
			aim = to_t.normalized()
		else:
			# Round them on the side we are already on.
			var side := signf(out_dir.cross(p - tp))
			if core > 0.0:
				# Round the post, not through it.
				stage = stage.normalized() * maxf(stage.length(), core + 0.8)
			if side == 0.0:
				side = 1.0
			if _flip > 0.0:
				side = -side
			aim = (stage - p).normalized() + out_dir.orthogonal() * side * 0.35
			aim = aim.normalized()
		if blocked:
			# The post is in the way: round it (and a little outward).
			var r_dir := p.normalized() if p.length() > 0.1 else Vector2(1, 0)
			# The short way round (the other way if that keeps failing).
			var turn := signf(p.cross(tp))
			if turn == 0.0:
				turn = 1.0
			if _flip > 0.0:
				turn = -turn
			aim = (r_dir.orthogonal() * turn + r_dir * 0.5).normalized()
		aim = aim.rotated(_aim_err)
		want = aim * float(SKILL_SPEED[skill])
		# Dash: lined up, close, rival further out than us, and safe beyond.
		var dist := p.distance_to(tp)
		# Near the edge it is a finisher: no patience needed.
		var room := arena.edge_distance(tp, (tp - p).normalized(), warn, 6.0)
		var ready := _patience <= 0.0 or room < 3.0
		# In the opening a wild bot charges from where it is, not only from the inside.
		var charge := inside or (opening and dist < 2.8)
		if ready and me.dash_cd <= 0.0 and danger < (0.85 if opening else 0.3) and dist < 3.4 and charge:
			var line := to_t.normalized()
			var facing := line.dot(v.normalized()) if speed > 1.5 else 1.0
			if line.dot(aim) > (0.85 if opening else 0.95) and facing > 0.6:
				var land := p + line * 3.0
				# (A wild opener doesn't look where it lands: a missed dash can
				# carry it off, a near miss for whoever it went for.)
				if opening or arena.floor_ok(land, warn) or arena.floor_ok(tp, warn):
					buttons |= SumoPhysics.BTN_DASH
	else:
		# No one to go for: drift to our spot near the middle.
		var spot := arena.home_for(p) + _post * clampf(arena.safe_radius(t) / arena.ring_r, 0.2, 1.0)
		if core > 0.0:
			spot = (spot if spot.length() > 0.1 else Vector2(1, 0)).normalized() * maxf(spot.length(), core + 1.0)
		want = (spot - p).limit_length(3.0) * 1.6 + _wander * 2.0
	# Don't pile on: shy away from marbles crowding us (not the target).
	var crowd_push := Vector2.ZERO
	for id: int in rivals:
		if id == target_id:
			continue
		var o: SumoPhysics.SumoState = rivals[id]
		if not o.alive():
			continue
		var rel := p - Vector2(o.pos.x, o.pos.z)
		var dd := rel.length()
		if dd < 2.2 and dd > 0.01:
			crowd_push += rel / dd * (2.2 - dd)
	want += crowd_push * 2.0
	# Hold the middle: the closer the edge behind us, the stronger the pull in.
	if home_dir != Vector2.ZERO:
		var behind := arena.edge_distance(p, -home_dir, warn, margin + 3.0)
		if behind < margin + 2.5:
			want += home_dir * (margin + 2.5 - behind) * 2.2
	if _dodge_t > 0.0 and danger < 0.6:
		want = want * 0.3 + _dodge * float(SKILL_SPEED[skill])
	if danger > 0.0:
		var back := home_dir if home_dir != Vector2.ZERO else -v.normalized()
		var safe_v := back * float(SKILL_SPEED[skill]) * 0.8
		want = want.lerp(safe_v, clampf(danger * 1.2, 0.0, 1.0))
		if danger >= 1.0:
			# Brake hard against the roll first.
			want = back * 4.0 - v * 0.6
	var push: Vector2 = (want - v) * (float(SKILL_GAIN[skill]) / maxf(4.0, float(SKILL_SPEED[skill])))
	if push.length() > 1.0:
		push = push.normalized()
	return [push, buttons]

## The rival to go for: near, and the nearer the edge the juicier. Sticks
## with one for a moment so it commits.
func _pick_target(me: SumoPhysics.SumoState, arena: SumoArena, rivals: Dictionary, t: float) -> void:
	if _hold > 0.0 and rivals.has(target_id) and (rivals[target_id] as SumoPhysics.SumoState).alive():
		return
	var p := Vector2(me.pos.x, me.pos.z)
	var best := -1
	var best_score := INF
	var ring := maxf(2.0, arena.safe_radius(t))
	var core := _core(arena, t)
	# A holder waits for rivals to come near, but not for ever, and never
	# in a duel.
	var alive := 0
	for id: int in rivals:
		if (rivals[id] as SumoPhysics.SumoState).alive():
			alive += 1
	var limit := reach + _idle * 1.5 if alive > 1 and not _opening(t) else INF
	for id: int in rivals:
		var o: SumoPhysics.SumoState = rivals[id]
		if not o.alive() or o.ghost > 0.0:
			continue
		var op := Vector2(o.pos.x, o.pos.z)
		var d := p.distance_to(op)
		if d > limit:
			continue
		# A rival already in a scrum is less tempting (spreads the fights out).
		# ... and so is one someone else is already charging (they go for the
		# busy chaser instead: bots shove each other, not only you).
		var crowd := 0
		var chased := 0
		for id2: int in rivals:
			var o2: SumoPhysics.SumoState = rivals[id2]
			if id2 == id or not o2.alive():
				continue
			var rel := op - Vector2(o2.pos.x, o2.pos.z)
			if rel.length() < 2.6:
				crowd += 1
			var v2 := Vector2(o2.vel.x, o2.vel.z)
			if rel.length() < 7.0 and v2.length() > 2.0 and v2.normalized().dot(rel.normalized()) > 0.8:
				chased += 1
		var score := d - (op.length() / ring) * 4.0 + crowd * 2.8 + chased * CHASED + _rng.randf() * 2.0
		if chased == 0 and id2_chasing(o, op, p):
			# This rival is charging someone else: its back is turned.
			score -= CHASER
		if op.length() < core + 0.5:
			score += 4.0
		if score < best_score:
			best_score = score
			best = id
	target_id = best
	_idle = 0.0 if best >= 0 else _idle + _hold_or_think()
	_hold = _rng.randf_range(1.2, 2.6)

## Whether rival `o` (at op) is rolling hard at someone other than us (at p).
static func id2_chasing(o: SumoPhysics.SumoState, op: Vector2, p: Vector2) -> bool:
	var v := Vector2(o.vel.x, o.vel.z)
	if v.length() < 2.0:
		return false
	return v.normalized().dot((p - op).normalized()) < 0.5

## A rival dashing at us: step aside (harder bots, sometimes).
func _check_dodge(me: SumoPhysics.SumoState, rivals: Dictionary) -> void:
	if _dodge_t > 0.0 or _rng.randf() >= float(SKILL_DODGE[skill]):
		return
	var p := Vector2(me.pos.x, me.pos.z)
	for id: int in rivals:
		var o: SumoPhysics.SumoState = rivals[id]
		if not o.alive() or o.ram <= 0.0:
			continue
		var rel := p - Vector2(o.pos.x, o.pos.z)
		var ov := Vector2(o.vel.x, o.vel.z)
		if rel.length() < 4.5 and ov.length() > 4.0 and rel.normalized().dot(ov.normalized()) > 0.8:
			var side := ov.normalized().orthogonal()
			# Sidestep towards the middle, not off the edge.
			if side.dot(-p) < 0.0:
				side = -side
			_dodge = side
			_dodge_t = 0.35
			return

## Radius of the turntable's post-and-hub the bots keep clear of (0: none).
static func _core(arena: SumoArena, t: float) -> float:
	if arena.post == null or not arena.table_alive(t):
		return 0.0
	return 1.6

func _opening(t: float) -> bool:
	return wild and t < OPENING and bool(SKILL_OPEN[skill])

func _hold_or_think() -> float:
	return float(SKILL_THINK[skill])

## The rivals as this bot sees them: SKILL_LAG seconds ago.
func _late(rivals: Dictionary, dt: float) -> Dictionary:
	var ticks := maxi(0, roundi((float(SKILL_LAG[skill]) if lag < 0.0 else lag) / maxf(dt, 1e-3)))
	if ticks == 0:
		return rivals
	var out := {}
	for id: int in rivals:
		var q: Array = _seen.get(id, [])
		var c := SumoPhysics.SumoState.new()
		c.copy_from(rivals[id])
		q.append(c)
		while q.size() > ticks + 1:
			q.pop_front()
		_seen[id] = q
		out[id] = q[0]
	return out
