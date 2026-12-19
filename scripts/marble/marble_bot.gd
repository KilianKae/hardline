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

func _init(p_skill := 1, seed := 0) -> void:
	skill = clampi(p_skill, 0, 2)
	_rng.seed = seed if seed != 0 else randi()

## The push for this step (world xz, length <= 1).
func think(st: MarblePhysics.MarbleState, course: MarbleCourse, others: Array, dt: float) -> Vector2:
	if st.falling() or st.frozen or st.finished:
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
	# Where to aim: a point ahead on the line, further when fast.
	var look := 2.2 + speed * 0.28 + skill * 0.4
	var j := _ahead(course, i, look)
	var target := course.path[j]
	var vmax: float = SKILL_SPEED[skill]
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
	if bend > 0.6:
		vmax = minf(vmax, lerpf(vmax, 5.0 + skill * 0.6, clampf((bend - 0.6) / 1.0, 0.0, 1.0)))
	vmax = maxf(vmax, need_speed)
	var to := Vector2(target.x - pos.x, target.z - pos.z)
	if to.length() < 0.01:
		to = Vector2(course.dirs[i].x, course.dirs[i].z)
	var dir := to.normalized()
	# Stay near the middle: the line's sideways offset pulls back in.
	var here := course.path[i]
	var fwd := Vector2(course.dirs[i].x, course.dirs[i].z)
	var right := Vector2(-fwd.y, fwd.x)
	var lateral := Vector2(pos.x - here.x, pos.z - here.z).dot(right)
	var half_w := course.widths[i] * 0.5
	var edge := clampf(absf(lateral) / maxf(0.5, half_w - 0.5), 0.0, 1.5)
	dir = (dir - right * signf(lateral) * edge * edge * 0.6 + right * _wobble * 0.3).normalized()
	dir = _avoid(course, pos, dir, right, lateral, half_w)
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

## Bends `dir` round posts on the way: the nearest one ahead within the
## marble's lane pushes it to whichever side has more room.
func _avoid(course: MarbleCourse, pos: Vector3, dir: Vector2, right: Vector2, lateral: float, half_w: float) -> Vector2:
	var p := Vector2(pos.x, pos.z)
	var best := INF
	var steer := 0.0
	for ob: Array in course.obstacles:
		var rel: Vector2 = (ob[0] as Vector2) - p
		var along := rel.dot(dir)
		if along < 0.2 or along > 5.5 or along > best:
			continue
		var side := rel.dot(Vector2(-dir.y, dir.x))
		var clear := float(ob[1]) + 0.75
		if absf(side) > clear:
			continue
		best = along
		# Pass on the side away from the post, or towards the middle when dead ahead.
		var away := -signf(side) if absf(side) > 0.15 else -signf(lateral if absf(lateral) > 0.1 else 1.0)
		steer = away * (clear - absf(side)) / clear * clampf(2.2 - along * 0.3, 0.6, 2.0)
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
