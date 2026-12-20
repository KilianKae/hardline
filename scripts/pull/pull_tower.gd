class_name PullTower
extends Node3D
## The Timberline tower: 3 timber blocks a layer, layers crossed, each
## block a RigidBody3D in this node's world. Every peer has one. It is
## dynamic only on the machine whose turn it is (the turn-taker simulates
## its own pull and streams the transforms); everywhere else the blocks are
## frozen and show the streamed transforms.
##
## Units: a block is 1 tall, 1.65 wide and 5 long (a real one is 1.5 x 2.5
## x 7.5 cm). Gravity is GRAVITY, so a fall reads about three times slower
## than a real one: long enough to watch it go.
##
## Most layers have one block a few percent shorter than the others (seeded,
## the same on every peer): the layer above never touches it, so it slides
## out easily, while its neighbours carry the tower and are pinched.
## Finding the loose ones is the game.

const H := 1.0
const W := 1.65
const L := 5.0
## Block centres across a layer.
const SLOT := 1.68
const LAYERS := 15
const STUMP_R := 8.5
static var gravity := 80.0
const FRICTION := 0.55
## Enough damping that a sway dies down within a few seconds.
const LINEAR_DAMP := 0.3
const ANGULAR_DAMP := 0.8
## The tower needs a fine step: at 240 Hz a reloaded tower barely moves.
const PHYSICS_HZ := 240
## Physics steps a frame allowed in Timberline: real time down to 15 fps.
const MAX_STEPS := 16
## Height scatter (fraction of H), kept under the solver's slop so the
## tower settles and sleeps instead of rocking.
static var h_scatter := 0.003
## Chance that a layer has a loose (short) block, and how much shorter.
static var loose_chance := 0.7
static var center_share := 0.8
const LOOSE_MIN := 0.035
const LOOSE_MAX := 0.06
## The hand: a spring along the block's long axis, its lead limited, so the
## pull saturates at FMAX (a pinched block will not come; it drags the tower).
static var hand_k := 1800.0
static var hand_c := 60.0
const LEAD := 0.55
static var fmax := 1000.0
## Soft hold on the slot line and the block's orientation (fingers, not a vice).
const HOLD_LAT := 160.0
const HOLD_LAT_C := 14.0
const HOLD_ROT := 90.0
const HOLD_ROT_C := 9.0
## Out of the tower at this displacement along its axis (fraction of L).
const FREE_AT := 0.96
## Hand speed at full stick (units/s).
const HAND_SPEED := 2.0
## A block came down: dropped this far below where the turn started, or tipped this far.
const FALL_DROP := 0.55
const FALL_TILT_DEG := 32.0
## The tower is down (the round is lost) once this many blocks came down in
## one turn. One or two strays knocked loose are cleared away and play goes on.
const TOPPLE_BLOCKS := 3
## Cleared-away blocks are parked here, out of play (no collision, hidden).
const OUT_Y := -30.0

signal impact(pos: Vector3, strength: float)

var blocks: Array[RigidBody3D] = []
## Per block: size (x long, y tall, z wide).
var dims := PackedVector3Array()
var meshes: Array[MeshInstance3D] = []
var dynamic := false
var seed_value := 0
var layer_count := LAYERS
# The pull.
var held := -1
var axis := Vector3.RIGHT
var grab_origin := Vector3.ZERO
var grab_basis := Basis.IDENTITY
var hand_s := 0.0
var hand_rate := 0.0
var pull_s := 0.0
var pull_v := 0.0
var strain := 0.0
## Sum of the other blocks' speeds (the tower's wobble, for sound and camera).
var wobble := 0.0
## A block left out of the wobble (the one being carried or lowered).
var quiet := -1
## Per block: cleared away (parked, out of play).
var gone: Array[bool] = []
var _last_v := PackedVector3Array()
var _floor: StaticBody3D
var _material: PhysicsMaterial

func _ready() -> void:
	_material = PhysicsMaterial.new()
	_material.friction = FRICTION
	_material.bounce = 0.0
	_floor = StaticBody3D.new()
	_floor.physics_material_override = _material
	# The stump the tower stands on (PullStage draws it), and the ground below.
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = STUMP_R
	cyl.height = 7.0
	cs.shape = cyl
	cs.position = Vector3(0, -3.5, 0)
	_floor.add_child(cs)
	var gs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 2.0, 400.0)
	gs.shape = box
	gs.position = Vector3(0, -8.0, 0)
	_floor.add_child(gs)
	add_child(_floor)

## Block dimensions for a round (the same on every peer for a seed).
static func make_dims(p_seed: int, layers: int) -> PackedVector3Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var out := PackedVector3Array()
	for k in range(layers):
		# Most layers have one short block (loose: the layer above never
		# touches it). Never a lone tall centre block: the layer above would
		# rock on it like a seesaw.
		var short := -1
		if rng.randf() < loose_chance:
			short = 1 if rng.randf() < center_share else (0 if rng.randf() < 0.5 else 2)
		for s in range(3):
			var h := H * (1.0 + rng.randf_range(-h_scatter, h_scatter))
			if s == short:
				h -= H * rng.randf_range(LOOSE_MIN, LOOSE_MAX)
			var w := W * (1.0 + rng.randf_range(-0.006, 0.006))
			var l := L * (1.0 + rng.randf_range(-0.004, 0.004))
			out.append(Vector3(l, h, w))
	return out

## The fresh tower: each layer sits on the tallest block of the layer below.
## A fresh tower starts already played this many pulls: one block gone from
## each of WORN low layers, all three stacked as a new top layer. It is
## fragile from the first turn (the first topple came after 11-13 pulls on
## a square tower). Picked from the block sizes, so every machine agrees.
const WORN := 3

static func initial_state(d: PackedVector3Array, worn := WORN) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var base := 0.0
	var layers := d.size() / 3
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(d)
	var pulled := {}
	if worn > 0 and layers >= worn + 3:
		var pool: Array = range(1, layers - 2)
		for n in range(worn):
			var li: int = pool.pop_at(rng.randi() % pool.size())
			# The middle block: the layer still stands on both edges, so the
			# start is taller and tippier, not a trap for the first player.
			pulled[li * 3 + 1] = true
	out.resize(d.size() * STRIDE)
	for k in range(layers):
		var top := base
		for s in range(3):
			var i := k * 3 + s
			var off := float(s - 1) * SLOT
			var pos := Vector3(0.0, base + d[i].y * 0.5, off) if k % 2 == 0 else Vector3(off, base + d[i].y * 0.5, 0.0)
			var q := Quaternion.IDENTITY if k % 2 == 0 else Quaternion(Vector3.UP, PI * 0.5)
			_put(out, i, pos, q)
			if not pulled.has(i):
				top = maxf(top, base + d[i].y)
		base = top + 0.0005
	# The pulled blocks make the new top layer.
	var s := 0
	var k := layers
	for i: int in pulled:
		var off := float(s - 1) * SLOT
		var pos := Vector3(0.0, base + d[i].y * 0.5, off) if k % 2 == 0 else Vector3(off, base + d[i].y * 0.5, 0.0)
		_put(out, i, pos, Quaternion.IDENTITY if k % 2 == 0 else Quaternion(Vector3.UP, PI * 0.5))
		s += 1
	return out

static func _put(out: PackedFloat32Array, i: int, p: Vector3, q: Quaternion) -> void:
	var o := i * STRIDE
	var v := [p.x, p.y, p.z, q.x, q.y, q.z, q.w]
	for j in range(7):
		out[o + j] = v[j]

func build(p_seed: int, layers: int, look: Callable = Callable()) -> void:
	seed_value = p_seed
	layer_count = layers
	# Out of the physics space now, not at the end of the frame: the old
	# blocks would sit inside the new ones for a step (a pile of contacts
	# that ran Jolt's job system out of jobs).
	for b in blocks:
		remove_child(b)
		b.queue_free()
	blocks.clear()
	meshes.clear()
	gone.clear()
	held = -1
	dims = make_dims(p_seed, layers)
	_last_v.resize(dims.size())
	for i in range(dims.size()):
		var b := RigidBody3D.new()
		b.set_meta("block", i)
		b.mass = 1.0
		b.gravity_scale = gravity / 9.8
		b.physics_material_override = _material
		b.linear_damp = LINEAR_DAMP
		b.angular_damp = ANGULAR_DAMP
		b.can_sleep = true
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = dims[i]
		cs.shape = box
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		if look.is_valid():
			look.call(mi, i, dims[i])
		else:
			var bm := BoxMesh.new()
			bm.size = dims[i]
			mi.mesh = bm
		b.add_child(mi)
		meshes.append(mi)
		b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		b.freeze = not dynamic
		add_child(b)
		blocks.append(b)
		gone.append(false)
	apply_state(initial_state(dims), true)

func count() -> int:
	return blocks.size()

## Dynamic: this machine simulates (its turn). Frozen: shows streamed frames.
func set_dynamic(on: bool) -> void:
	dynamic = on
	for i in range(blocks.size()):
		var b := blocks[i]
		b.freeze = not on or gone[i]
		if on and not gone[i]:
			b.linear_velocity = Vector3.ZERO
			b.angular_velocity = Vector3.ZERO

# --- State ------------------------------------------------------------------------

const STRIDE := 7

func state() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(blocks.size() * STRIDE)
	for i in range(blocks.size()):
		var t := blocks[i].global_transform
		var q := t.basis.get_rotation_quaternion()
		var o := i * STRIDE
		out[o] = t.origin.x
		out[o + 1] = t.origin.y
		out[o + 2] = t.origin.z
		out[o + 3] = q.x
		out[o + 4] = q.y
		out[o + 5] = q.z
		out[o + 6] = q.w
	return out

static func xf_of(s: PackedFloat32Array, i: int) -> Transform3D:
	var o := i * STRIDE
	var q := Quaternion(s[o + 3], s[o + 4], s[o + 5], s[o + 6])
	if not q.is_normalized():
		q = q.normalized() if q.length_squared() > 0.0001 else Quaternion.IDENTITY
	return Transform3D(Basis(q), Vector3(s[o], s[o + 1], s[o + 2]))

static func pos_of(s: PackedFloat32Array, i: int) -> Vector3:
	var o := i * STRIDE
	return Vector3(s[o], s[o + 1], s[o + 2])

## Teleports every block (velocities zeroed); `sleep` lets them rest until touched.
func apply_state(s: PackedFloat32Array, sleep := false) -> void:
	if s.size() != blocks.size() * STRIDE:
		return
	for i in range(blocks.size()):
		var b := blocks[i]
		_set_gone(i, is_out(s, i))
		b.global_transform = xf_of(s, i)
		if not b.freeze:
			b.linear_velocity = Vector3.ZERO
			b.angular_velocity = Vector3.ZERO
			if sleep:
				b.sleeping = true
		_last_v[i] = Vector3.ZERO

## Takes block i out of play: parked under the ground, no collision, hidden.
func park(i: int) -> void:
	if i < 0 or i >= blocks.size():
		return
	if i == held:
		release_hold()
	_set_gone(i, true)
	blocks[i].global_transform = Transform3D(Basis.IDENTITY, Vector3(float(i) * 0.2, OUT_Y, 0.0))

func _set_gone(i: int, on: bool) -> void:
	var b := blocks[i]
	if gone[i] == on:
		return
	gone[i] = on
	b.freeze = on or not dynamic
	(b.get_child(0) as CollisionShape3D).disabled = on
	meshes[i].visible = not on
	if on:
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO

## Frozen display: moves blocks between two streamed frames (k 0..1).
func show_frames(a: PackedFloat32Array, b: PackedFloat32Array, k: float) -> void:
	var n := blocks.size()
	if a.size() != n * STRIDE or b.size() != n * STRIDE:
		return
	var dt := maxf(0.001, get_process_delta_time())
	var w := 0.0
	for i in range(n):
		var ta := xf_of(a, i)
		var tb := xf_of(b, i)
		var was := blocks[i].global_position
		meshes[i].visible = not is_out(b, i)
		blocks[i].global_transform = ta.interpolate_with(tb, k)
		# Speeds from the motion, for sounds and the camera, as if simulated.
		var v := (blocks[i].global_position - was) / dt
		if v.length() > 60.0:
			v = Vector3.ZERO  # a jump (a new turn's state), not motion
		if i != held and i != quiet:
			w += v.length()
			if (v - _last_v[i]).length() > 2.4 and _last_v[i].length() > 1.0:
				impact.emit(blocks[i].global_position, (v - _last_v[i]).length())
		_last_v[i] = v
	wobble = w

# --- Rules on a state (no physics: the host checks streamed frames) --------------------

## Cleared away: parked under the ground.
static func is_out(s: PackedFloat32Array, i: int) -> bool:
	if s.size() <= i * STRIDE + 1:
		return false
	return s[i * STRIDE + 1] < OUT_Y * 0.5

## Whether block i came down from `ref` to `now` (dropped or tipped).
static func is_down(ref: PackedFloat32Array, now: PackedFloat32Array, i: int) -> bool:
	if is_out(ref, i):
		return false
	var a := xf_of(ref, i)
	var b := xf_of(now, i)
	if b.origin.y < a.origin.y - FALL_DROP * H:
		return true
	return a.basis.y.normalized().dot(b.basis.y.normalized()) < cos(deg_to_rad(FALL_TILT_DEG))

## The blocks that came down this turn: any block but `taken` compared with
## the turn's start, and `taken` itself compared with `placed` (where it was
## set down) once it is on top. Blocks already out at the start don't count.
static func came_down(start: PackedFloat32Array, now: PackedFloat32Array, taken := -1, placed := PackedFloat32Array()) -> PackedInt32Array:
	var out := PackedInt32Array()
	if start.size() != now.size():
		return out
	for i in range(start.size() / STRIDE):
		if i == taken:
			if placed.size() == now.size() and is_down(placed, now, i):
				out.append(i)
		elif is_down(start, now, i):
			out.append(i)
	return out

## How far the tower has moved from `start` (the most any block but `skip`
## has shifted): what SWAY shows. A settle after waking is hundredths; a
## dragging layer or a lean is tenths.
static func shift(start: PackedFloat32Array, now: PackedFloat32Array, skip := -1) -> float:
	if start.size() != now.size():
		return 0.0
	var m := 0.0
	for i in range(start.size() / STRIDE):
		if i == skip or is_out(start, i) or is_out(now, i) or is_down(start, now, i):
			continue
		m = maxf(m, pos_of(start, i).distance_to(pos_of(now, i)))
	return m

## SWAY full at this shift.
const SWAY_FULL := 0.6

## Adds what came down now to a turn's running list (blocks that fell stay fallen).
static func gather(acc: PackedInt32Array, more: PackedInt32Array) -> void:
	for i in more:
		if not i in acc:
			acc.append(i)

## The first block of a toppled tower (TOPPLE_BLOCKS or more came down), else -1.
static func fallen(ref: PackedFloat32Array, now: PackedFloat32Array, skip := -1) -> int:
	var d := came_down(ref, now, skip)
	return d[0] if d.size() >= TOPPLE_BLOCKS else -1

## Blocks grouped into layers, bottom up: Array of PackedInt32Array.
static func layers_of(s: PackedFloat32Array) -> Array:
	var n := s.size() / STRIDE
	var order: Array = []
	for i in range(n):
		if not is_out(s, i):
			order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return s[a * STRIDE + 1] < s[b * STRIDE + 1])
	var out: Array = []
	var cur := PackedInt32Array()
	var cur_y := -100.0
	for i: int in order:
		var y := s[i * STRIDE + 1]
		if cur.is_empty() or y - cur_y < 0.5 * H:
			cur.append(i)
			cur_y = y if cur.size() == 1 else lerpf(cur_y, y, 1.0 / cur.size())
		else:
			out.append(cur)
			cur = PackedInt32Array([i])
			cur_y = y
	if not cur.is_empty():
		out.append(cur)
	return out

## Blocks a player may not pull: the top layer, and when it is not full the
## full layer under it too.
static func locked(s: PackedFloat32Array) -> PackedInt32Array:
	var ls := layers_of(s)
	var out := PackedInt32Array()
	if ls.is_empty():
		return out
	var top: PackedInt32Array = ls[ls.size() - 1]
	out.append_array(top)
	if top.size() < 3 and ls.size() >= 2:
		out.append_array(ls[ls.size() - 2])
	return out

## Whether a block's long axis runs along world x (else z).
static func along_x(xf: Transform3D) -> bool:
	return absf(xf.basis.x.x) >= absf(xf.basis.x.z)

## Where the block taken can go: Array of Transform3D (free slots on top).
## `skip` is the block being placed (not part of the tower any more).
static func place_slots(s: PackedFloat32Array, d: PackedVector3Array, skip: int) -> Array:
	var n := s.size() / STRIDE
	var keep := PackedFloat32Array()
	var ids := PackedInt32Array()
	for i in range(n):
		if i == skip:
			continue
		ids.append(i)
	var ls := layers_of(s)
	# Layers without the skipped block (it may be in the air already).
	var layers: Array = []
	for layer: PackedInt32Array in ls:
		var l2 := PackedInt32Array()
		for i in layer:
			if i != skip:
				l2.append(i)
		if not l2.is_empty():
			layers.append(l2)
	if layers.is_empty():
		return []
	var top: PackedInt32Array = layers[layers.size() - 1]
	var h := d[skip].y if skip >= 0 and skip < d.size() else H
	var out: Array = []
	if top.size() >= 3 or layers.size() == 1:
		# A new layer across the top one.
		var c := Vector3.ZERO
		var top_y := -100.0
		for i in top:
			var p := pos_of(s, i)
			c += p
			top_y = maxf(top_y, p.y + d[i].y * 0.5)
		c /= top.size()
		var ax := along_x(xf_of(s, top[0]))
		var basis := Basis(Vector3.UP, PI * 0.5) if ax else Basis.IDENTITY
		var across := Vector3.RIGHT if ax else Vector3.BACK
		for k in [-1, 0, 1]:
			var p := Vector3(c.x, top_y + h * 0.5, c.z) + across * (float(k) * SLOT)
			out.append(Transform3D(basis, p))
		return out
	# Fill the open slots of the top layer: centred on the full layer below.
	var below: PackedInt32Array = layers[layers.size() - 2]
	var c2 := Vector3.ZERO
	var below_top := -100.0
	for i in below:
		var p := pos_of(s, i)
		c2 += p
		below_top = maxf(below_top, p.y + d[i].y * 0.5)
	c2 /= below.size()
	var ax2 := along_x(xf_of(s, top[0]))
	var basis2 := Basis.IDENTITY if ax2 else Basis(Vector3.UP, PI * 0.5)
	var across2 := Vector3.BACK if ax2 else Vector3.RIGHT
	for k in [-1, 0, 1]:
		var p := Vector3(c2.x, below_top + h * 0.5, c2.z) + across2 * (float(k) * SLOT)
		var taken := false
		for i in top:
			var q := pos_of(s, i)
			if absf((q - p).dot(across2)) < SLOT * 0.5:
				taken = true
		if not taken:
			out.append(Transform3D(basis2, p))
	return out

## The tower's height (top of the highest block), for cameras.
static func height_of(s: PackedFloat32Array, d: PackedVector3Array) -> float:
	var top := 0.0
	for i in range(s.size() / STRIDE):
		if is_out(s, i):
			continue
		top = maxf(top, s[i * STRIDE + 1] + (d[i].y * 0.5 if i < d.size() else H * 0.5))
	return top

# --- The pull ---------------------------------------------------------------------

## Takes hold of block i from its end nearest `from` (a camera position).
func grab(i: int, from: Vector3) -> void:
	if i < 0 or i >= blocks.size():
		return
	held = i
	var b := blocks[i]
	b.sleeping = false
	var bx := b.global_basis.x
	bx.y = 0.0
	bx = bx.normalized()
	# The axis points from the tower toward the hand: pulling is +.
	axis = bx if (from - b.global_position).dot(bx) >= 0.0 else -bx
	grab_origin = b.global_position
	grab_basis = b.global_basis.orthonormalized()
	hand_s = 0.0
	hand_rate = 0.0
	pull_s = 0.0
	pull_v = 0.0
	strain = 0.0
	b.gravity_scale = 0.0
	for o in blocks:
		o.sleeping = false

func release_hold() -> void:
	if held >= 0 and held < blocks.size():
		blocks[held].gravity_scale = gravity / 9.8
	held = -1
	strain = 0.0

## Out of the tower (far enough along its axis either way).
func pulled_free() -> bool:
	return held >= 0 and absf(pull_s) >= FREE_AT * dims[held].x

func _physics_process(delta: float) -> void:
	if not dynamic:
		return
	var w := 0.0
	for i in range(blocks.size()):
		var b := blocks[i]
		var v := b.linear_velocity
		if i != held and i != quiet:
			w += v.length()
			var dv := (v - _last_v[i]).length()
			if dv > 1.6:
				impact.emit(b.global_position, dv)
		_last_v[i] = v
	wobble = w
	if held < 0:
		return
	var hb := blocks[held]
	if hb.freeze:
		return
	var p := hb.global_position
	var v2 := hb.linear_velocity
	pull_s = (p - grab_origin).dot(axis)
	pull_v = v2.dot(axis)
	hand_s += hand_rate * delta
	hand_s = clampf(hand_s, pull_s - LEAD, pull_s + LEAD)
	var f := clampf(hand_k * (hand_s - pull_s) - hand_c * pull_v, -fmax, fmax)
	strain = absf(hand_s - pull_s) / LEAD
	hb.apply_central_force(axis * f)
	# Keep to the slot line (horizontal only: the tower carries it up and down).
	var lat := p - grab_origin - axis * pull_s
	lat.y = 0.0
	var vlat := v2 - axis * pull_v
	vlat.y = 0.0
	hb.apply_central_force((-lat * HOLD_LAT - vlat * HOLD_LAT_C).limit_length(fmax * 0.3))
	# And level, square to its slot.
	var q := (grab_basis * hb.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := q.get_angle()
	if ang > PI:
		ang -= TAU
	var rot_err := q.get_axis() * ang if absf(ang) > 0.0001 else Vector3.ZERO
	hb.apply_torque((rot_err * HOLD_ROT - hb.angular_velocity * HOLD_ROT_C).limit_length(fmax * 0.6))
