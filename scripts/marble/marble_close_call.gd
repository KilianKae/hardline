class_name MarbleCloseCall
extends RefCounted
## Close calls: a rolling marble whose centre comes within EDGE metres of a
## side edge (no floor there, beside it: a step or a jump ahead is no
## close call) and is back on safe ground a
## moment later without falling. The game cheers each one ("CLOSE ONE!");
## the playtest harness counts them (docs/playtest/dropline.md). One per
## COOLDOWN seconds.

const EDGE := 0.3
## Back with floor all round for this long: saved.
const SAFE_FOR := 0.25
## Teetering longer than this without coming back safe isn't a close call
## (rolling along a plank's edge, say): forget it.
const GIVE_UP := 2.5
const COOLDOWN := 2.0

var count := 0
var _teeter := -1.0
var _safe := 0.0
var _last := -99.0

## Steps with the marble's state after a physics step at time `t`; true on
## the step a close call completes.
func step(st: MarblePhysics.MarbleState, c: MarbleCourse, t: float, dt := MarblePhysics.DT) -> bool:
	if st.events & MarblePhysics.EV_FALL or st.falling() or st.finished or st.frozen:
		_teeter = -1.0
		if st.events & MarblePhysics.EV_FALL:
			_last = t
		return false
	if not st.grounded:
		return false
	var hv := Vector2(st.vel.x, st.vel.z)
	var edge := hv.length() >= 1.5 and _near_edge(st, c, hv)
	if _teeter >= 0.0:
		if t - _teeter > GIVE_UP:
			_teeter = -1.0
			_last = t
			return false
		if edge:
			_safe = 0.0
			return false
		_safe += dt
		if _safe >= SAFE_FOR:
			_teeter = -1.0
			_last = t
			count += 1
			return true
		return false
	if edge and t - _last >= COOLDOWN:
		_teeter = t
		_safe = 0.0
	return false

static func _near_edge(st: MarblePhysics.MarbleState, c: MarbleCourse, hv: Vector2) -> bool:
	var side := Vector3(-hv.y, 0.0, hv.x).normalized() * EDGE
	return not c.floor_under(st.pos + side) or not c.floor_under(st.pos - side)
