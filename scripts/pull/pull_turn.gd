class_name PullTurn
extends RefCounted
## One turn on the machine whose turn it is: pick a block, slide it out,
## carry it up, set it on top, and the tower has to stand for SETTLE
## seconds. Driven by an intent each physics frame (PullInput for a person,
## PullBot for a bot), so people and bots play by the same hands.
##
## Intent keys (all optional): nav Vector2i (a step of the cursor), pick int
## (a block under the mouse), rotate int (turn the view a corner), grab
## bool, pull float (-1 push .. 1 pull toward you), release bool, slot int
## (step the drop slot), slot_pick int, drop bool.

enum Stage { SELECT, PULL, CARRY, PLACE, LOWER, SETTLE, DONE, FALLING }

const SETTLE := 2.0
## Each lap of the table makes a turn this much shorter, down to TURN_MIN
## (by lap, so a big table doesn't rush the second round of turns).
const TURN_SHRINK := 3.0
const TURN_MIN := 15.0

static func limit_for(turn_time: float, turns_this_round: int, players: int) -> float:
	var cap := turn_time
	if players >= 5:
		cap = minf(cap, maxf(TURN_MIN, turn_time - 5.0 * float(players - 4)))
	if cap < TURN_MIN:
		return cap
	return maxf(TURN_MIN, cap - TURN_SHRINK * float(turns_this_round / maxi(1, players)))
const CARRY_TIME := 0.7
const HOVER := 1.6
const LOWER_SPEED := 2.4
## A frozen tower wakes at the first grab; until then it rests exactly as it was handed over.
const FALL_STREAM := 4.6

var tower: PullTower
var stage := Stage.SELECT
var sel := -1
## View corner 0..3: the camera looks from yaw 45 + 90 * corner degrees.
var corner := 0
var start := PackedFloat32Array()
var locked := PackedInt32Array()
var slots: Array = []
var slot_i := 1
var _drop_asked := false
var limit := 30.0
var time_left := 30.0
var timed_out := false
var t_stage := 0.0
var result := -1
var fell_block := -1
var events: Array = []
## The pull rate the hand is actually at (smoothed from the intent).
var rate := 0.0
var taken := -1
var _woken := false
## Blocks that came down this turn (TOPPLE_BLOCKS of them and the tower is down).
var downs := PackedInt32Array()
var _carry_from := Transform3D()
var _hover := Transform3D()
var _target := Transform3D()
var _ref := PackedFloat32Array()

func _init(t: PullTower) -> void:
	tower = t

func begin(state: PackedFloat32Array, p_limit: float, p_corner: int) -> void:
	start = state
	_ref = state
	limit = p_limit
	time_left = p_limit
	timed_out = false
	_drop_asked = false
	corner = p_corner
	stage = Stage.SELECT
	t_stage = 0.0
	result = -1
	fell_block = -1
	taken = -1
	rate = 0.0
	_woken = false
	downs = PackedInt32Array()
	events.clear()
	tower.release_hold()
	tower.set_dynamic(false)
	tower.apply_state(state)
	locked = PullTower.locked(state)
	sel = -1
	_pick_default()

static func yaw_of(c: int) -> float:
	return deg_to_rad(45.0 + 90.0 * float(posmod(c, 4)))

## The direction from the tower toward the camera, flat.
static func view_dir(c: int) -> Vector3:
	var y := yaw_of(c)
	return Vector3(sin(y), 0.0, cos(y))

func is_candidate(i: int) -> bool:
	return i >= 0 and i < tower.count() and not i in locked and i != taken and not i in downs \
		and not PullTower.is_out(start, i)

## Candidates by layer (bottom up), each sorted left to right as seen from the view.
func rows() -> Array:
	var s := tower.state()
	var right := view_dir(corner).cross(Vector3.UP) * -1.0
	var out: Array = []
	for layer: PackedInt32Array in PullTower.layers_of(s):
		var row: Array = []
		for i in layer:
			if is_candidate(i):
				row.append(i)
		row.sort_custom(func(a: int, b: int) -> bool:
			return PullTower.pos_of(s, a).dot(right) < PullTower.pos_of(s, b).dot(right))
		if not row.is_empty():
			out.append(row)
	return out

func _pick_default() -> void:
	var rs := rows()
	if rs.is_empty():
		return
	var mid: Array = rs[rs.size() / 2]
	sel = int(mid[mid.size() / 2])

func _nav(step: Vector2i) -> void:
	var rs := rows()
	if rs.is_empty():
		return
	var r := -1
	var c := 0
	for k in range(rs.size()):
		var at: int = (rs[k] as Array).find(sel)
		if at >= 0:
			r = k
			c = at
	if r < 0:
		_pick_default()
		return
	if step.y != 0:
		# Rows run bottom up: Up (+y) goes up the tower.
		var nr := clampi(r + step.y, 0, rs.size() - 1)
		if nr != r:
			var row: Array = rs[nr]
			# Keep the same side: left, middle, right.
			var frac := float(c) / maxf(1.0, float((rs[r] as Array).size() - 1))
			sel = int(row[roundi(frac * float(row.size() - 1))])
	elif step.x != 0:
		var row2: Array = rs[r]
		sel = int(row2[clampi(c + step.x, 0, row2.size() - 1)])
	events.append(["select", sel])

## One physics frame.
func step(dt: float, intent: Dictionary) -> void:
	t_stage += dt
	if stage < Stage.SETTLE:
		time_left -= dt
		if time_left <= 0.0 and not timed_out:
			timed_out = true
			events.append(["time"])
	if timed_out and stage < Stage.SETTLE:
		intent = {}
		tower.hand_rate = 0.0
	match stage:
		Stage.SELECT: _select(intent)
		Stage.PULL: _pull(dt, intent)
		Stage.CARRY: _carry(dt)
		Stage.PLACE: _place(dt, intent)
		Stage.LOWER: _lower(dt)
		Stage.SETTLE:
			if t_stage >= SETTLE:
				# It stood. Strays knocked loose this turn are cleared away.
				for i in downs:
					tower.park(i)
				if not downs.is_empty():
					events.append(["cleared", downs.size()])
				_set_stage(Stage.DONE)
				result = 0
				events.append(["stood"])
		Stage.FALLING:
			pass
	if stage <= Stage.SETTLE and _woken:
		var tk := taken if taken >= 0 else (sel if stage == Stage.PULL else -1)
		var before := downs.size()
		PullTower.gather(downs, PullTower.came_down(start, tower.state(), tk, _ref if stage == Stage.SETTLE else PackedFloat32Array()))
		if downs.size() >= PullTower.TOPPLE_BLOCKS:
			fell_block = downs[0]
			result = 1
			tower.release_hold()
			_set_stage(Stage.FALLING)
			events.append(["fell", fell_block])
		elif downs.size() > before:
			events.append(["stray", downs.size()])

func _set_stage(s: Stage) -> void:
	stage = s
	t_stage = 0.0

func _select(intent: Dictionary) -> void:
	if int(intent.get("rotate", 0)) != 0:
		corner = posmod(corner + int(intent.rotate), 4)
		events.append(["rotate", corner])
	var pick := int(intent.get("pick", -1))
	if pick >= 0 and is_candidate(pick) and pick != sel:
		sel = pick
		events.append(["select", sel])
	var nav: Vector2i = intent.get("nav", Vector2i.ZERO)
	if nav != Vector2i.ZERO:
		_nav(nav)
	if not is_candidate(sel):
		_pick_default()
	if bool(intent.get("grab", false)) and is_candidate(sel):
		if not _woken:
			_woken = true
			tower.set_dynamic(true)
			tower.apply_state(start, true)
		var b := tower.blocks[sel]
		tower.grab(sel, b.global_position + view_dir(corner) * 40.0)
		rate = 0.0
		_set_stage(Stage.PULL)
		events.append(["grab", sel])

func _pull(dt: float, intent: Dictionary) -> void:
	if bool(intent.get("release", false)):
		tower.hand_rate = 0.0
		tower.release_hold()
		_set_stage(Stage.SELECT)
		events.append(["let_go", sel])
		return
	var want := clampf(float(intent.get("pull", 0.0)), -1.0, 1.0)
	rate = move_toward(rate, want, dt * 4.0)
	tower.hand_rate = rate * PullTower.HAND_SPEED
	if tower.pulled_free():
		_take_out()

## Out of the tower: lift it clear (no collisions while it is carried).
func _take_out() -> void:
	taken = sel
	tower.hand_rate = 0.0
	tower.release_hold()
	var b := tower.blocks[sel]
	b.freeze = true
	b.collision_layer = 0
	b.collision_mask = 0
	_carry_from = b.global_transform
	slots = PullTower.place_slots(tower.state(), tower.dims, sel)
	slot_i = slots.size() / 2
	_hover = _hover_xf()
	_set_stage(Stage.CARRY)
	events.append(["free", sel])

func _hover_xf() -> Transform3D:
	if slots.is_empty():
		return _carry_from
	var t: Transform3D = slots[clampi(slot_i, 0, slots.size() - 1)]
	return Transform3D(t.basis, t.origin + Vector3.UP * HOVER)

func _carry(dt: float) -> void:
	var k := clampf(t_stage / CARRY_TIME, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	var a := _carry_from.origin
	var out := a + tower.axis * 3.0 + Vector3.UP * 2.0
	var d := _hover.origin
	var up := d + Vector3.UP * 2.5 + tower.axis * 2.0
	var p := a.bezier_interpolate(out, up, d, e)
	var q := _carry_from.basis.get_rotation_quaternion().slerp(_hover.basis.get_rotation_quaternion(), e)
	tower.blocks[taken].global_transform = Transform3D(Basis(q), p)
	if k >= 1.0:
		_set_stage(Stage.PLACE)

func _place(dt: float, intent: Dictionary) -> void:
	slots = PullTower.place_slots(tower.state(), tower.dims, taken)
	if slots.is_empty():
		return
	var n := slots.size()
	var step_i := int(intent.get("slot", 0))
	if step_i != 0:
		slot_i = clampi(slot_i + step_i, 0, n - 1)
		events.append(["slot", slot_i])
	var sp := int(intent.get("slot_pick", -1))
	if sp >= 0 and sp < n and sp != slot_i:
		slot_i = sp
		events.append(["slot", slot_i])
	slot_i = clampi(slot_i, 0, n - 1)
	var want := _hover_xf()
	var b := tower.blocks[taken]
	var cur := b.global_transform
	b.global_transform = Transform3D(cur.basis.slerp(want.basis, minf(1.0, dt * 10.0)), cur.origin.lerp(want.origin, minf(1.0, dt * 9.0)))
	# A press while the block is still swinging over is kept, not lost.
	if bool(intent.get("drop", false)):
		_drop_asked = true
	if _drop_asked and t_stage > 0.25:
		_drop_asked = false
		_target = _drop_target()
		_set_stage(Stage.LOWER)
		events.append(["drop", slot_i])

## Where the block comes to rest: on whatever is highest under its footprint.
func _drop_target() -> Transform3D:
	var t: Transform3D = slots[slot_i]
	var d := tower.dims[taken]
	var s := tower.state()
	var half := Vector3(d.x, 0.0, d.z) * 0.5
	var top := 0.0
	for i in range(tower.count()):
		if i == taken:
			continue
		var xf := PullTower.xf_of(s, i)
		var aabb := xf * AABB(-tower.dims[i] * 0.5, tower.dims[i])
		# Footprint overlap in the block's own frame (axis-aligned enough).
		var rel := t.affine_inverse() * xf.origin
		var other := (t.basis.inverse() * xf.basis).get_euler()
		var ext := tower.dims[i] * 0.5
		var ox := absf(cos(other.y)) * ext.x + absf(sin(other.y)) * ext.z
		var oz := absf(sin(other.y)) * ext.x + absf(cos(other.y)) * ext.z
		if absf(rel.x) < half.x + ox and absf(rel.z) < half.z + oz:
			top = maxf(top, aabb.end.y)
	return Transform3D(t.basis, Vector3(t.origin.x, top + d.y * 0.5 + 0.03, t.origin.z))

func _lower(dt: float) -> void:
	var b := tower.blocks[taken]
	var cur := b.global_transform
	var to := _target.origin
	var p := cur.origin
	p.x = lerpf(p.x, to.x, minf(1.0, dt * 12.0))
	p.z = lerpf(p.z, to.z, minf(1.0, dt * 12.0))
	p.y = move_toward(p.y, to.y, LOWER_SPEED * dt)
	b.global_transform = Transform3D(cur.basis.slerp(_target.basis, minf(1.0, dt * 12.0)), p)
	if absf(p.y - to.y) < 0.001:
		b.global_transform = _target
		b.collision_layer = 1
		b.collision_mask = 1
		b.freeze = false
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.gravity_scale = PullTower.gravity / 9.8
		# From here the block is part of the tower: it must stay where it was set.
		_ref = start.duplicate()
		var s := tower.state()
		for k in range(PullTower.STRIDE):
			_ref[taken * PullTower.STRIDE + k] = s[taken * PullTower.STRIDE + k]
		_set_stage(Stage.SETTLE)
		events.append(["place", taken])

## Where the camera should look during this turn (shared with spectators).
func focus_y() -> float:
	if sel >= 0 and sel < tower.count():
		return tower.blocks[sel].global_position.y
	return PullTower.height_of(start, tower.dims) * 0.5

func clock_running() -> bool:
	return stage < Stage.SETTLE and not timed_out
