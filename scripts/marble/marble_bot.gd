class_name MarbleBot
extends RefCounted
## A Dropline bot: reads its marble's state and the course's centre line and
## returns a push, like a player's stick. It aims at a point ahead on the
## line, picks a safe speed for what is coming (narrow planks, turns, ice,
## jumps need speed), and steers by the difference between the velocity it
## wants and the one it has, so it handles momentum the way a player must.
## Harder bots roll faster, look further ahead and shoulder rivals that come
## alongside on wide ground.

const SKILL_SPEED := [7.6, 9.2, 10.6]
const SKILL_NARROW := [0.75, 0.9, 1.0]
const SKILL_GAIN := [2.0, 2.6, 3.2]

var skill := 1
var _rng := RandomNumberGenerator.new()
var _wobble := 0.0
var _wobble_t := 0.0
var _bully := 0.0
## Unsticking: seconds stalled, and a short back-off when wedged (against
## a post, or a rival trying to pass the same post the other way).
var _stuck_t := 0.0
var _unstick := 0.0
var _unstick_dir := Vector2.ZERO
## Waiting on purpose (a sweeper arm): not stuck.
var _waiting := false
## The post being passed and on which side (kept, so a post dead ahead
## doesn't flip the choice every tick and pin the marble behind it).
var _pass := [-1, 0.0]
## Shortcut planks (MarbleCourse.corner_cut, its `lanes`): the chance a bot
## takes one, by skill, and the choice made for each (decided once, as it
## comes up; after a fall, the safe way round).
const SKILL_RISK := [0.0, 0.3, 0.55]
## The chance to take a shortcut (-1: by skill). Test player models set 0.
var risk := -1.0
var _lane_pick := {}

## Keeping a race (audit 4: easy bots finished 7-10 s behind, a time trial
## after the first chute). A bot well behind the leading human rolls
## faster and one well ahead of every human eases off, so a newcomer has
## someone to pass and be passed by. Hard bots race flat out. The host
## sets `pace` every tick (pace_for); 1 is the bot's own speed.
const PACE_GAP := 6.0
const PACE_SPAN := 18.0
const PACE_BOOST := [0.3, 0.15, 0.0]
const PACE_EASE := [0.25, 0.12, 0.0]
var pace := 1.0

## The pace for a bot of `p_skill` at `dist` metres along, with humans at
## `humans` (their distances; none: 1).
static func pace_for(p_skill: int, dist: float, humans: Array) -> float:
	if humans.is_empty():
		return 1.0
	var lead := -INF
	for h: float in humans:
		lead = maxf(lead, h)
	var k := clampi(p_skill, 0, 2)
	if lead - dist > PACE_GAP:
		return 1.0 + float(PACE_BOOST[k]) * clampf((lead - dist - PACE_GAP) / PACE_SPAN, 0.0, 1.0)
	if dist - lead > PACE_GAP:
		return 1.0 - float(PACE_EASE[k]) * clampf((dist - lead - PACE_GAP) / PACE_SPAN, 0.0, 1.0)
	return 1.0

## The bots' skill for a pick: 0-2 as picked, or -1 to follow SkillLadder's
## quick-play level for `ladder_id` (MarbleConfig.bot_level uses it).
static func pick_level(pick: int, ladder_id: String) -> int:
	return SkillLadder.quick_skill(ladder_id) if pick < 0 else clampi(pick, 0, 2)

func _init(p_skill := 1, seed := 0) -> void:
	skill = clampi(p_skill, 0, 2)
	_rng.seed = seed if seed != 0 else randi()

## The push for this step (world xz, length <= 1). `t` is the course
## clock (the sweepers turn by it): given, the bot times its run past the
## sweeper arms; left out (-1), it rolls on regardless.
func think(st: MarblePhysics.MarbleState, course: MarbleCourse, others: Array, dt: float, t := -1.0) -> Vector2:
	if st.falling() or st.frozen or st.finished:
		# Came off a shortcut: next time round, the safe way.
		if st.falling() and not _lane_pick.is_empty():
			for li: int in _lane_pick:
				_lane_pick[li] = false
		return Vector2.ZERO
	_wobble_t -= dt
	if _wobble_t <= 0.0:
		_wobble_t = _rng.randf_range(0.4, 1.2)
		_wobble = _rng.randf_range(-1.0, 1.0) * (0.35 - skill * 0.12)
	var n := course.path.size()
	var i := clampi(st.idx, 0, n - 1)
	var pos := st.pos
	var hv := Vector2(st.vel.x, st.vel.z)
	var speed := hv.length()
	if _unstick > 0.0:
		_unstick -= dt
		return _unstick_dir
	if st.grounded and speed < 0.4 and not _waiting:
		_stuck_t += dt
		if _stuck_t > 0.7:
			_stuck_t = 0.0
			_unstick = _rng.randf_range(0.35, 0.6)
			var f := Vector2(course.dirs[i].x, course.dirs[i].z)
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			_unstick_dir = (-f * 0.5 + Vector2(-f.y, f.x) * side).normalized()
			return _unstick_dir
	else:
		_stuck_t = 0.0
	var vmax: float = SKILL_SPEED[skill] * pace
	# What is coming within a short braking distance.
	var scan := 3.0 + speed * 0.9
	var k := i
	var need_speed := 0.0
	var d0 := course.dist[i]
	while k < n - 1 and course.dist[k] - d0 < scan:
		var ahead_m := course.dist[k] - d0
		var w := course.widths[k]
		var m := course.marks[k]
		if m & MarbleCourse.M_GAP != 0:
			need_speed = maxf(need_speed, 7.5)
		elif w < 3.2:
			var safe := (3.2 + w * 1.6) * float(SKILL_NARROW[skill])
			vmax = minf(vmax, safe + ahead_m * 0.45)
		if m & MarbleCourse.M_ICE != 0:
			vmax = minf(vmax, 7.5 + ahead_m * 0.4)
		k += 1
	# Corners: how far the line turns over the next few metres.
	var jt := _ahead(course, i, 3.0 + speed * 0.5)
	var bend := course.dirs[i].angle_to(course.dirs[jt])
	var lane := _lane_for(course, i, pos)
	# On a shortcut the centre line's corner isn't ahead: the plank is straight.
	if bend > 0.6 and lane.is_empty():
		vmax = minf(vmax, lerpf(vmax, 5.0 + skill * 0.6, clampf((bend - 0.6) / 1.0, 0.0, 1.0)))
	if not lane.is_empty():
		var lw := float(lane[4])
		if lw < 3.2:
			vmax = minf(vmax, (3.2 + lw * 2.0) * float(SKILL_NARROW[skill]))
		if float(lane[5]) > 0.0:
			need_speed = maxf(need_speed, 7.8)
	vmax = maxf(vmax, need_speed)
	var line := _line(course, pos, speed, i, _wobble, _pass, lane)
	var dir: Vector2 = line[0]
	var fwd: Vector2 = line[1]
	var half_w: float = line[2]
	var edge: float = line[3]
	_waiting = false
	if t >= 0.0 and not course.sweepers.is_empty():
		vmax = _sweep_speed(course, st, vmax, t, dt)
		_waiting = vmax < 0.5
	var want := dir * vmax
	# Shoulder a rival alongside (harder bots, wide ground only).
	_bully = maxf(0.0, _bully - dt)
	if skill >= 1 and half_w > 2.4 and edge < 0.5:
		for o: MarblePhysics.MarbleState in others:
			if o == st or not o.solid():
				continue
			var rel := Vector2(o.pos.x - pos.x, o.pos.z - pos.z)
			if rel.length() < 2.4 and absf(o.pos.y - pos.y) < 1.0 and absf(rel.dot(fwd)) < 1.2:
				want += rel.normalized() * (2.5 + skill)
				break
	var push: Vector2 = (want - hv) * (float(SKILL_GAIN[skill]) / maxf(4.0, vmax))
	if push.length() > 1.0:
		push = push.normalized()
	return push

## Where to roll: towards a point ahead on the line (further when fast),
## pulled back in from the edges, round the posts. `passing` is the post being
## passed and its side ([index, side], updated). Returns [dir, the line's
## heading, its half width, how near the edge (0 middle .. 1.5)].
func _line(course: MarbleCourse, pos: Vector3, speed: float, i: int, wobble: float, passing: Array, lane: Array = []) -> Array:
	var look := 2.2 + speed * 0.28 + skill * 0.4
	var target := course.path[_ahead(course, i, look)]
	var here := course.path[i]
	var fwd := Vector2(course.dirs[i].x, course.dirs[i].z)
	var half_w := course.widths[i] * 0.5
	if not lane.is_empty():
		# Along the shortcut plank instead: its own straight line.
		var la: Vector3 = lane[2]
		var lb: Vector3 = lane[3]
		var u := Vector2(lb.x - la.x, lb.z - la.z)
		var ll := u.length()
		u /= ll
		var along := Vector2(pos.x - la.x, pos.z - la.z).dot(u)
		var at := clampf(along, 0.0, ll)
		here = la.lerp(lb, at / ll)
		target = la.lerp(lb, clampf(along + look, 0.0, ll) / ll)
		fwd = u
		half_w = float(lane[4]) * 0.5
	var to := Vector2(target.x - pos.x, target.z - pos.z)
	if to.length() < 0.01:
		to = fwd
	var dir := to.normalized()
	# Stay near the middle: the line's sideways offset pulls back in.
	var right := Vector2(-fwd.y, fwd.x)
	var lateral := Vector2(pos.x - here.x, pos.z - here.z).dot(right)
	var edge := clampf(absf(lateral) / maxf(0.5, half_w - 0.5), 0.0, 1.5)
	dir = (dir - right * signf(lateral) * edge * edge * 0.6 + right * wobble * 0.3).normalized()
	dir = _avoid(course, pos, dir, lateral, passing)
	return [dir, fwd, half_w, edge]

## The shortcut this bot rides here, if it chose to take it ([] if not).
## It heads for the plank from a little before its start, and keeps to it
## until it is off the far end (measured from where it is: the centre
## line goes round the corner, far from the plank).
func _lane_for(course: MarbleCourse, i: int, pos: Vector3) -> Array:
	for li in range(course.lanes.size()):
		var ln: Array = course.lanes[li]
		if i < int(ln[0]) - 4 or i > int(ln[1]):
			continue
		if not _lane_pick.has(li):
			_lane_pick[li] = _rng.randf() < (float(SKILL_RISK[skill]) if risk < 0.0 else risk)
		if _lane_pick[li]:
			# Off the plank's far end: back to the centre line.
			var lb: Vector3 = ln[3]
			var la: Vector3 = ln[2]
			var u := Vector2(lb.x - la.x, lb.z - la.z).normalized()
			if Vector2(pos.x - lb.x, pos.z - lb.z).dot(u) > 0.3:
				_lane_pick[li] = false
				return []
			return ln
	return []

## Sweeper arms: the speed to roll at past them. A bar that spans the
## platform crosses your line somewhere whatever you do, and when it meets
## you on its leading side it bulldozes you off, so the bot plays it out:
## a few times a second it runs MarblePhysics ahead on a copy of its marble:
## rolling on and a dash, and if both go over the edge, a crawl and (before
## the arms' reach) a stop, keeping the one that gets furthest. Easy bots look
## less far ahead and so misjudge more often.
const SWEEP_LOOK := [0.8, 1.3, 1.7]
const SWEEP_EVERY := 0.1
var _plan_v := -1.0
var _plan_in := 0.0

func _sweep_speed(course: MarbleCourse, st: MarblePhysics.MarbleState, vmax: float, t: float, dt: float) -> float:
	var near := false
	var outside := true
	for sw: MarbleCourse.Sweeper in course.sweepers:
		var d := Vector2(sw.pivot.x - st.pos.x, sw.pivot.z - st.pos.z).length()
		if d < sw.reach() + 8.0 and absf(sw.pivot.y - st.pos.y) < 2.5:
			near = true
			if d < sw.reach() + MarblePhysics.RADIUS + 0.8:
				outside = false
	if not near:
		_plan_v = -1.0
		_plan_in = _rng.randf_range(0.0, SWEEP_EVERY)
		return vmax
	_plan_in -= dt
	if _plan_in > 0.0 and _plan_v >= 0.0:
		return minf(_plan_v, vmax * 1.3) if _plan_v > 0.0 else 0.0
	# Bots replan at staggered moments: a pack arriving together would
	# otherwise all play their plans out in the same tick.
	_plan_in = SWEEP_EVERY * _rng.randf_range(0.6, 1.4)
	var horizon: float = SWEEP_LOOK[skill]
	# Rolling on and a dash are always played out (rolling on wins ties
	# within a metre: no dithering at the bar); a crawl and a stop only
	# when both of those go over the edge.
	var best := vmax
	var best_score := _rollout(course, st, vmax, t, horizon) + 1.0
	var dash := minf(vmax * 1.3, 12.0)
	var ds := _rollout(course, st, dash, t, horizon)
	if ds > best_score:
		best_score = ds
		best = dash
	if best_score < -900.0:
		var plans := [3.5]
		if outside:
			plans.append(0.0)
		for v: float in plans:
			var score := _rollout(course, st, v, t, horizon)
			if score > best_score:
				best_score = score
				best = v
	_plan_v = best
	return best

## How far along the course a marble gets in `horizon` seconds rolling at
## `v` down the line (a fall scores far below any progress, later is better).
func _rollout(course: MarbleCourse, st: MarblePhysics.MarbleState, v: float, t: float, horizon: float) -> float:
	var sim := st.copy()
	var step := MarblePhysics.DT * 2.0
	var tau := 0.0
	var gain := float(SKILL_GAIN[skill]) / maxf(4.0, v)
	var passing := _pass.duplicate()
	while tau < horizon:
		var hv := Vector2(sim.vel.x, sim.vel.z)
		var line := _line(course, sim.pos, hv.length(), sim.idx, 0.0, passing)
		var push := ((line[0] as Vector2) * v - hv) * gain
		MarblePhysics.step(sim, push.limit_length(1.0), step, course, t + tau)
		tau += step
		# Gone over the edge (well before the physics calls it a fall).
		if sim.falling() or sim.pos.y < course.floor_at(sim.idx) - 0.8:
			return -1000.0 + tau * 10.0
	return course.dist[sim.idx]

## Bends `dir` round posts on the way: the nearest one ahead within the
## marble's lane pushes it to whichever side has more room.
func _avoid(course: MarbleCourse, pos: Vector3, dir: Vector2, lateral: float, passing: Array) -> Vector2:
	var p := Vector2(pos.x, pos.z)
	var best := INF
	var steer := 0.0
	var chosen := -1
	for oi in range(course.obstacles.size()):
		var ob: Array = course.obstacles[oi]
		var rel: Vector2 = (ob[0] as Vector2) - p
		var along := rel.dot(dir)
		if along < 0.2 or along > 5.5 or along > best:
			continue
		var side := rel.dot(Vector2(-dir.y, dir.x))
		var clear := float(ob[1]) + 0.75
		if absf(side) > clear:
			continue
		best = along
		chosen = oi
		# Pass on the side away from the post, or towards the middle when
		# dead ahead; once picked, the side sticks until this post is passed.
		var away := -signf(side) if absf(side) > 0.15 else -signf(lateral if absf(lateral) > 0.1 else 1.0)
		if oi == int(passing[0]) and float(passing[1]) != 0.0:
			away = float(passing[1])
		steer = away * (clear - absf(side)) / clear * clampf(2.2 - along * 0.3, 0.6, 2.0)
	if chosen != int(passing[0]):
		passing[0] = chosen
		passing[1] = signf(steer)
	if steer == 0.0:
		return dir
	return (dir + Vector2(-dir.y, dir.x) * steer).normalized()

## The sample `metres` along the line from `i`.
static func _ahead(course: MarbleCourse, i: int, metres: float) -> int:
	var n := course.path.size()
	var d := course.dist[i] + metres
	var j := i
	while j < n - 1 and course.dist[j] < d:
		j += 1
	return j
