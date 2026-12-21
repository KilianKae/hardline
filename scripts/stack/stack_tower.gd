class_name StackTower
extends Node2D
## One player's tower: a stone base and the blocks on it, simulated with
## Godot's 2D rigid bodies on the peer that owns it (its player, or on the
## host a couch guest or a bot). Lives in the scene's own physics world
## (StackWorld); towers sit far apart and on their own collision layer.
##
## The piece in play is not physical yet: it falls at a steady speed, steps
## left and right by half a cell and turns by quarter turns, and only where
## it fits. The moment it touches the tower (or the base) it is let go as a
## rigid body and the next piece comes 0.4 s later (in survival, on the
## shared beat). A dropped piece that comes to rest flat with nothing knocked
## off is a clean placement (the curse meter). A piece that falls past the
## base is lost: in survival each collapse (losses COLLAPSE apart) costs a life.
##
## Units outside this file are cells, y up from the top of the base;
## physics is in pixels (PX per cell), y down.

const PX := 32.0
const BASE_W := 7.0
const BASE_H := 3.0
## Gravity on the blocks (cells/s²): lighter than a real toy block so a
## wobble is something you can watch and react to.
const GRAVITY := 30.0
const FALL := 2.0
const SOFT_FALL := 13.0
const RUSH_MUL := 2.4
## A released piece's speed is capped, so a soft drop lands hard but sane.
const RELEASE_MAX := 3.0
const NEXT_DELAY := 0.4
const SPAWN_GAP := 6.5
const SPAWN_MIN := 6.5
## Each piece spawns 1-5 half-cell STEPs (0.5-2.5 cells) off centre, left
## or right, picked from the deal's seed so towers dealt the same blocks get
## the same nudges. A piece nobody touches doesn't land dead centre, so doing
## nothing no longer stacks a column that beats easy bots: idle beat the easy
## bot dealt the same blocks in 6/16 races before, 3/40 after (stack_feel
## --profiles=idle). Smaller or fixed nudges did worse: 1-2 steps left idle
## at 10-12%, and always 3-4 steps let it stack two columns (10/40).
## (A static var so the feel test can try others.)
static var spawn_nudge := [1, 2, 3]
const STEP := 0.5
const MICRO_STEP := 0.25
## How far from the centre the piece in play may go.
const REACH := 7.0
## A piece below this (or this far out) is lost.
const LOST_Y := -5.0
const LOST_X := 16.0
const FRICTION := 0.9
const ICE_FRICTION := 0.03
const MORTAR_FRICTION := 2.8
const LINEAR_DAMP := 0.15
const ANGULAR_DAMP := 1.2
## Clean placement: at rest for SETTLE_T within SETTLE_WINDOW, within
## FLAT_TOL of a quarter turn, nothing lost meanwhile.
const SETTLE_T := 0.3
const SETTLE_WINDOW := 3.5
const SETTLE_V := 0.3
const SETTLE_W := 0.35
const FLAT_TOL := deg_to_rad(10.0)
## Race: the tower must stand over the line this long.
const HOLD := 3.0
const GUST_TIME := 6.0
const GUST_DRIFT := 1.7
const GUST_FORCE := 6.0
const LIVES := 3
## A settled block moving faster than this (cells/s, rad/s) is giving way.
const SLIP_V := 0.8
const SLIP_W := 0.8
## Blocks lost less than this apart are one collapse, which costs one life.
const COLLAPSE := 2.5
## Survival keeps one beat for every tower: a new block each beat, whoever
## dropped theirs fast or slow, so nobody gets more blocks (or fewer) than the
## rest by their pace. The beat quickens with the round clock, from BEAT_START
## to BEAT_END over BEAT_RAMP seconds, and blocks fall to match it (one lands
## in about BEAT_FALL of a beat if left alone).
const BEAT_START := 3.6
const BEAT_END := 1.6
const BEAT_RAMP := 150.0
const BEAT_FALL := 1.0

class Piece:
	var n := 0
	var kind := 0
	var flags := 0
	var body: RigidBody2D
	var released := false
	var age := 0.0
	var still := 0.0
	var judged := false
	## Came to rest once (a block lost after that was knocked off, not dropped off).
	var settled := false
	var lost := false
	var lost_t := 0.0
	var falls_at_release := 0

var slot := 0
var tower_seed := 1
var mode := "race"
## Height of the finish line (race).
var finish := 15.0
## Spawning pieces (false in the countdown, the results, or when out).
var running := false
var practice := false
var out := false
var deal := PackedInt32Array()
## The next piece's number in the deal.
var next_n := 0
var placed := 0
var falls := 0
var lives := LIVES
var height := 0.0
var hold_t := 0.0
var finished := false
var active: Piece
var pieces: Array[Piece] = []
## Curses waiting for the next pieces: F_ICE / F_BLOAT, and rush pieces left.
var pending: Array[int] = []
var rush_left := 0
var gust_left := 0.0
var gust_dir := 1.0
var speed_mul := 1.0
var clock := 0.0
var _collapse_at := -100.0
## [kind, args...] since the last read (the scene plays sounds and sends claims).
var events: Array = []
# Input for this tick (set by a player, a bot or the autopilot): a step
# left (-1) or right (1), a quarter turn clockwise (1) or back (-1), soft drop.
var in_move := 0
var in_turn := 0
var in_drop := false
var in_micro := false
var _next_in := 0.0
## Survival: time to the next beat, and time run since the start.
var _beat_in := 0.0
var _run_t := 0.0
var _base: StaticBody2D
var _layer := 1
var _mat: PhysicsMaterial
var _ice: PhysicsMaterial
var _mortar: PhysicsMaterial
var _shape_cache := {}

func _init(p_slot := 0) -> void:
	slot = p_slot
	_layer = 1 << (p_slot % 20)
	position = Vector2(p_slot * 4000.0, 0.0)
	_mat = PhysicsMaterial.new()
	_mat.friction = FRICTION
	_mat.bounce = 0.0
	_ice = PhysicsMaterial.new()
	_ice.friction = ICE_FRICTION
	_ice.bounce = 0.05
	_mortar = PhysicsMaterial.new()
	_mortar.friction = MORTAR_FRICTION
	_mortar.bounce = 0.0

func _ready() -> void:
	_base = StaticBody2D.new()
	_base.collision_layer = _layer
	_base.collision_mask = _layer
	_base.physics_material_override = _mat
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(BASE_W, BASE_H) * PX
	shape.shape = rect
	shape.position = Vector2(0, BASE_H * 0.5 * PX)
	_base.add_child(shape)
	add_child(_base)

# --- Rounds ---------------------------------------------------------------------

## A fresh tower for a round (or warm-up practice).
func reset(p_seed: int, p_mode := "race", p_finish := 15.0) -> void:
	clear()
	tower_seed = p_seed
	mode = p_mode
	finish = p_finish
	deal = StackPieces.deal(p_seed, 400)
	next_n = 0
	placed = 0
	falls = 0
	lives = LIVES
	_collapse_at = -100.0
	height = 0.0
	hold_t = 0.0
	finished = false
	out = false
	running = false
	practice = false
	pending.clear()
	rush_left = 0
	gust_left = 0.0
	speed_mul = 1.0
	clock = 0.0
	_next_in = 0.0
	_beat_in = 0.0
	_run_t = 0.0

func clear() -> void:
	for p in pieces:
		if is_instance_valid(p.body):
			p.body.queue_free()
	pieces.clear()
	if active != null and is_instance_valid(active.body):
		active.body.queue_free()
	active = null
	events.clear()

func start() -> void:
	running = true
	_next_in = 0.0

func stop() -> void:
	running = false

# --- Curses ------------------------------------------------------------------------

func curse(kind: int) -> void:
	match kind:
		StackCurses.FROST: pending.append(StackPieces.F_ICE)
		StackCurses.BLOAT: pending.append(StackPieces.F_BLOAT)
		StackCurses.RUSH: rush_left += 3
		StackCurses.GUST:
			gust_left = GUST_TIME
			gust_dir = -1.0 if randf() < 0.5 else 1.0
		StackCurses.MORTAR:
			pending.append(StackPieces.F_MORTAR)
		StackCurses.CLEANSE:
			var kept: Array[int] = []
			for fl in pending:
				if fl & StackPieces.F_MORTAR:
					kept.append(StackPieces.F_MORTAR)
			pending = kept
			rush_left = 0
			gust_left = 0.0
			if active != null and (active.flags & (StackPieces.F_ICE | StackPieces.F_RUSH)):
				active.flags &= ~(StackPieces.F_ICE | StackPieces.F_RUSH)
				if is_instance_valid(active.body):
					active.body.physics_material_override = _mortar if (active.flags & StackPieces.F_MORTAR) else _mat
	events.append(["cursed", kind])

# --- Tick ----------------------------------------------------------------------------

func step(dt: float) -> void:
	clock += dt
	gust_left = maxf(0.0, gust_left - dt)
	var beat_on := on_beat()
	if running and not out:
		_run_t += dt
		if beat_on:
			_beat_in -= dt
	if running and not out and active == null:
		_next_in -= dt
		if _next_in <= 0.0 and (not beat_on or _beat_in <= 0.0):
			if beat_on:
				var b := beat()
				# Late by more than half a beat (a slow drop): a fresh beat from now.
				_beat_in = b if _beat_in < -0.5 * b else _beat_in + b
				speed_mul = maxf(1.0, SPAWN_GAP / (BEAT_FALL * b) / FALL)
			_spawn()
	if active != null:
		_control(dt)
	_watch(dt)
	in_move = 0
	in_turn = 0
	in_micro = false

## Survival rounds run on the shared beat (not the warm-up).
func on_beat() -> bool:
	return mode == "survival" and not practice

## Seconds between blocks now (survival).
func beat() -> float:
	return lerpf(BEAT_START, BEAT_END, clampf(_run_t / BEAT_RAMP, 0.0, 1.0))

## Survival: seconds until the next block comes (0 when it is due).
func beat_left() -> float:
	return maxf(0.0, _beat_in) if on_beat() else 0.0

func _spawn() -> void:
	var p := Piece.new()
	p.n = next_n
	p.kind = deal[next_n % deal.size()]
	next_n += 1
	if not pending.is_empty():
		p.flags |= pending.pop_front()
	if rush_left > 0:
		rush_left -= 1
		p.flags |= StackPieces.F_RUSH
	var body := _make_body(p.kind, p.flags)
	body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = 0
	var y := maxf(height + SPAWN_GAP, SPAWN_MIN)
	body.position = _px(Vector2(spawn_x(tower_seed, p.n) if mode == "race" else 0.0, y))
	add_child(body)
	p.body = body
	active = p
	events.append(["spawn", p.n, p.kind, p.flags])

## Where piece n of the deal from `seed` spawns across (cells).
static func spawn_x(seed: int, n: int) -> float:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed, n, "nudge"])
	var steps: int = spawn_nudge[r.randi() % spawn_nudge.size()]
	return steps * STEP * (1.0 if r.randi() % 2 == 0 else -1.0)

func _control(dt: float) -> void:
	var b := active.body
	if in_turn != 0:
		var to := b.transform.rotated_local(in_turn * PI * 0.5)
		if _fits(to):
			b.transform = to
			events.append(["turn", in_turn])
		else:
			# A kick: try half a cell either side.
			for dx: float in [STEP, -STEP, 2 * STEP, -2 * STEP]:
				var kicked := to.translated(Vector2(dx * PX, 0))
				if absf(kicked.origin.x / PX) <= REACH and _fits(kicked):
					b.transform = kicked
					events.append(["turn", in_turn])
					break
	if in_move != 0:
		var step_sz := MICRO_STEP if in_micro else STEP
		var moved := b.transform.translated(Vector2(in_move * step_sz * PX, 0))
		if absf(moved.origin.x / PX) <= REACH and _fits(moved):
			b.transform = moved
			events.append(["move", in_move])
	var sp := FALL * speed_mul
	if active.flags & StackPieces.F_RUSH:
		sp *= RUSH_MUL
	if in_drop:
		sp = maxf(sp, SOFT_FALL)
	var motion := Vector2(0, sp * PX * dt)
	if gust_left > 0.0:
		var side := Vector2(gust_dir * GUST_DRIFT * PX * dt, 0)
		var at := b.transform.translated(side)
		if absf(at.origin.x / PX) <= REACH and not b.test_move(global_transform * at, Vector2.ZERO):
			b.transform = at
	var hit := KinematicCollision2D.new()
	if b.position.y > 1.0 * PX:
		# Steered clear of the plinth: below its top it is on its own.
		_release(minf(sp, RELEASE_MAX))
	elif b.test_move(b.global_transform, motion, hit, 0.08):
		b.position += hit.get_travel()
		_release(minf(sp, RELEASE_MAX))
	else:
		b.position += motion

## Let go: the piece joins the tower as a rigid body.
func _release(speed: float) -> void:
	var p := active
	active = null
	p.body.collision_layer = _layer
	p.body.freeze = false
	if p.flags & StackPieces.F_MORTAR:
		p.body.linear_velocity = Vector2(0.0, minf(speed, 1.5) * PX)
	else:
		p.body.linear_velocity = Vector2((gust_dir * GUST_DRIFT if gust_left > 0.0 else 0.0) * PX, speed * PX)
	p.released = true
	p.falls_at_release = falls
	pieces.append(p)
	placed += 1
	_next_in = NEXT_DELAY
	events.append(["drop", p.n, speed])

func _watch(dt: float) -> void:
	var top := 0.0
	var any_lost := false
	for i in range(pieces.size() - 1, -1, -1):
		var p := pieces[i]
		var b := p.body
		if p.lost:
			p.lost_t += dt
			if p.lost_t > 1.2:
				b.queue_free()
				pieces.remove_at(i)
			continue
		p.age += dt
		var c := _cells(b.position)
		if c.y < LOST_Y or absf(c.x) > LOST_X:
			_lose(p)
			any_lost = true
			continue
		var v := b.linear_velocity.length() / PX
		var w := absf(b.angular_velocity)
		# The wind catches fresh blocks, not the whole tower (pushing every
		# block at once tips the tower like tilting gravity).
		if gust_left > 0.0 and not b.sleeping and p.age < SETTLE_WINDOW:
			b.apply_central_force(Vector2(gust_dir * GUST_FORCE * PX * b.mass, 0))
		var at_rest := b.sleeping or (v < SETTLE_V and w < SETTLE_W)
		p.still = p.still + dt if at_rest else 0.0
		if p.still >= SETTLE_T and not p.settled:
			p.settled = true
			events.append(["settled", p.n])
		if not p.judged:
			if falls > p.falls_at_release:
				p.judged = true
				events.append(["messy", p.n])
			elif p.still >= SETTLE_T:
				p.judged = true
				var clean := _flat(b.rotation)
				events.append(["clean" if clean else "messy", p.n])
			elif p.age > SETTLE_WINDOW:
				p.judged = true
				events.append(["messy", p.n])
		if p.age > 0.25 and (at_rest or v < 1.5):
			top = maxf(top, StackPieces.top_of(p.kind, c, -b.rotation, p.flags))
	height = top
	if any_lost:
		pass
	if mode == "race" and running and not finished and not practice:
		if height >= finish:
			var before := hold_t
			hold_t += dt
			if int(before) != int(hold_t) or before == 0.0:
				events.append(["hold", hold_t])
			if hold_t >= HOLD:
				finished = true
				events.append(["finish", height])
		elif hold_t > 0.0:
			hold_t = 0.0
			events.append(["hold_lost"])

func _lose(p: Piece) -> void:
	p.lost = true
	p.lost_t = 0.0
	p.body.collision_layer = 0
	p.body.collision_mask = 0
	falls += 1
	var cost := false
	if mode == "survival" and not practice and clock - _collapse_at > COLLAPSE:
		lives = maxi(0, lives - 1)
		cost = true
	_collapse_at = clock
	# [n, where, cost a life, had settled (knocked loose, not dropped off)]
	events.append(["lost", p.n, _cells(p.body.position), cost, p.settled])

## Within FLAT_TOL of a quarter turn.
static func _flat(rot: float) -> bool:
	var q := fposmod(rot, PI * 0.5)
	return q < FLAT_TOL or q > PI * 0.5 - FLAT_TOL

## The host says this tower is out of lives (or the local count got there).
func knock_out() -> void:
	if out:
		return
	out = true
	running = false
	if active != null:
		active.body.queue_free()
		active = null
	events.append(["out"])

# --- Geometry -------------------------------------------------------------------------

func _px(c: Vector2) -> Vector2:
	return Vector2(c.x * PX, -c.y * PX)

func _cells(px: Vector2) -> Vector2:
	return Vector2(px.x / PX, -px.y / PX)

func _make_body(kind: int, flags: int) -> RigidBody2D:
	var s := StackPieces.scale_for(flags)
	var body := RigidBody2D.new()
	body.collision_layer = _layer
	body.collision_mask = _layer
	body.physics_material_override = _ice if flags & StackPieces.F_ICE else (_mortar if flags & StackPieces.F_MORTAR else _mat)
	body.linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	body.angular_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	body.linear_damp = 2.2 if flags & StackPieces.F_MORTAR else LINEAR_DAMP
	body.angular_damp = 8.0 if flags & StackPieces.F_MORTAR else ANGULAR_DAMP
	body.mass = (5.5 if flags & StackPieces.F_MORTAR else 4.0) * s * s
	body.center_of_mass_mode = RigidBody2D.CENTER_OF_MASS_MODE_CUSTOM
	var com := StackPieces.centroid(kind) * s
	body.center_of_mass = Vector2(com.x, -com.y) * PX
	body.continuous_cd = RigidBody2D.CCD_MODE_CAST_SHAPE
	body.can_sleep = true
	for bx: Array in StackPieces.boxes(kind):
		var c: Vector2 = bx[0]
		var cs := CollisionShape2D.new()
		cs.shape = _rect(bx[1] * s * PX - Vector2.ONE * 0.6)
		cs.position = Vector2(c.x, -c.y) * s * PX
		body.add_child(cs)
	return body

func _rect(size: Vector2) -> RectangleShape2D:
	var key := "%d:%d" % [int(size.x * 10.0), int(size.y * 10.0)]
	if not _shape_cache.has(key):
		var r := RectangleShape2D.new()
		r.size = size
		_shape_cache[key] = r
	return _shape_cache[key]

## Whether the piece in play fits at `xf` (nothing of this tower there).
func _fits(xf: Transform2D) -> bool:
	var space := get_world_2d().direct_space_state
	var q := PhysicsShapeQueryParameters2D.new()
	q.collision_mask = _layer
	for child in active.body.get_children():
		var cs := child as CollisionShape2D
		if cs == null:
			continue
		q.shape = cs.shape
		q.transform = global_transform * xf * Transform2D(0.0, cs.position)
		if not space.intersect_shape(q, 1).is_empty():
			return false
	return true

## Where the piece in play, moved to x and turned to `ang` (cells, y up),
## would stop if let fall straight down from `from_y`: the pivot's y, or -INF
## when it misses the tower and the plinth. A shape cast, so it sees a block
## that pokes a hair over an edge, which a few rays down would miss.
func drop_pivot(x: float, ang: float, from_y: float) -> float:
	var space := get_world_2d().direct_space_state
	var q := PhysicsShapeQueryParameters2D.new()
	q.collision_mask = _layer
	var dist := from_y + BASE_H + 1.0
	q.motion = Vector2(0.0, dist * PX)
	var xf := global_transform * Transform2D(-ang, _px(Vector2(x, from_y)))
	var safe := 1.0
	for child in active.body.get_children():
		var cs := child as CollisionShape2D
		if cs == null:
			continue
		q.shape = cs.shape
		q.transform = xf * Transform2D(0.0, cs.position)
		var r := space.cast_motion(q)
		safe = minf(safe, r[0])
	if safe >= 1.0:
		return -INF
	return from_y - safe * dist

## Where the piece in play would land if it fell straight down from here:
## its pivot (cells), or Vector2.INF with no piece or nothing under it (the
## local pane draws a ghost there).
func ghost() -> Vector2:
	if active == null:
		return Vector2.INF
	var pos := active_cells()
	var y := drop_pivot(pos.x, active_angle(), pos.y)
	return Vector2.INF if y == -INF else Vector2(pos.x, y)

## The wire rows for this tower (see StackPieces.ROW), the piece in play last.
func rows() -> PackedFloat32Array:
	var out_rows := PackedFloat32Array()
	for p in pieces:
		_row(out_rows, p, StackPieces.F_LOST if p.lost else 0)
	if active != null:
		_row(out_rows, active, StackPieces.F_ACTIVE)
	return out_rows

func _row(a: PackedFloat32Array, p: Piece, extra: int) -> void:
	var c := _cells(p.body.position)
	var f := p.flags | extra
	if gust_left > 0.0:
		f |= StackPieces.F_GUST
	if p.settled and not p.lost and (p.body.linear_velocity.length() > SLIP_V * PX or absf(p.body.angular_velocity) > SLIP_W):
		f |= StackPieces.F_SLIP
	a.append_array([float(p.n), float(p.kind), c.x, c.y, -p.body.rotation, float(f)])

## The tower's top surface at x (cells), by a ray down through the tower:
## the height of the first block or the base hit, or -INF over nothing.
func surface_at(x: float, from_y := 60.0) -> float:
	var space := get_world_2d().direct_space_state
	var q := PhysicsRayQueryParameters2D.create(global_position + _px(Vector2(x, from_y)), global_position + _px(Vector2(x, -BASE_H)), _layer)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return -INF
	return _cells(hit.position - global_position).y

## A settled piece count, for the claims.
func standing() -> int:
	var n := 0
	for p in pieces:
		if not p.lost:
			n += 1
	return n

func active_cells() -> Vector2:
	return _cells(active.body.position) if active != null else Vector2.ZERO

func active_angle() -> float:
	return -active.body.rotation if active != null else 0.0
