class_name GolfSim
extends RefCounted
## One hole being played: every ball on it, the hole clock (pinwheels and
## gates move by it), and the rules a ball meets on its own: a splash puts
## it back where it was putted from (one stroke more if it was its own putt,
## none if another ball knocked it in), a ball that comes to rest on its
## last stroke is picked up. Fixed GolfPhysics.DT steps, so the host and
## the tests roll the same way.

var hole: GolfHole
## id -> GolfPhysics.Ball
var balls := {}
## Tee slot of each id (0-7).
var slots := {}
var time := 0.0
## Balls may be putted (the host holds them during the hole's intro).
var open := false
## [kind, id, arg, pos] since the last drain.
var events: Array = []
var _acc := 0.0

func _init(h: GolfHole) -> void:
	hole = h

func add_ball(id: int) -> GolfPhysics.Ball:
	var b := GolfPhysics.Ball.new()
	b.id = id
	var used := {}
	for s: int in slots.values():
		used[s] = true
	var slot := 0
	while used.has(slot) and slot < 7:
		slot += 1
	slots[id] = slot
	b.pos = free_spot(hole.tee_slot(slot))
	b.last_rest = b.pos
	balls[id] = b
	return b

func remove_ball(id: int) -> void:
	balls.erase(id)
	slots.erase(id)

## A putt from `id`'s resting ball (false when it may not putt now).
func shoot(id: int, angle: float, power: float) -> bool:
	var b: GolfPhysics.Ball = balls.get(id)
	if b == null or not open or b.state != GolfPhysics.State.REST or b.strokes >= hole.limit:
		return false
	if not is_finite(angle) or not is_finite(power):
		return false
	GolfPhysics.shoot(b, angle, clampf(power, 0.0, 1.0))
	events.append([GolfPhysics.Ev.SHOT, id, b.strokes, b.pos])
	return true

func step(dt: float) -> void:
	_acc += dt
	var n := 0
	while _acc >= GolfPhysics.DT and n < 8:
		_acc -= GolfPhysics.DT
		n += 1
		step_fixed()
	if n >= 8:
		_acc = 0.0

func step_fixed() -> void:
	var dt := GolfPhysics.DT
	var list: Array = balls.values()
	for b: GolfPhysics.Ball in list:
		var was := b.state
		GolfPhysics.step_ball(b, hole, time, dt, events)
		if b.state == GolfPhysics.State.WATER and b.wait <= 0.0:
			_reset(b)
		elif b.state == GolfPhysics.State.REST and was != GolfPhysics.State.REST:
			_rested(b)
	for i in range(list.size()):
		for k in range(i + 1, list.size()):
			var s := GolfPhysics.knock(list[i], list[k])
			if s > 40.0:
				var a: GolfPhysics.Ball = list[i]
				var c: GolfPhysics.Ball = list[k]
				events.append([GolfPhysics.Ev.KNOCK, a.id, c.id, (a.pos + c.pos) * 0.5])
	time += dt

func _rested(b: GolfPhysics.Ball) -> void:
	if b.strokes >= hole.limit:
		_pick_up(b, GolfPhysics.Ev.OUT)

func _pick_up(b: GolfPhysics.Ball, kind: int) -> void:
	b.state = GolfPhysics.State.OUT
	b.vel = Vector2.ZERO
	events.append([kind, b.id, GolfPhysics.unfinished_score(b.strokes, hole.limit), b.pos])

func _reset(b: GolfPhysics.Ball) -> void:
	b.strokes += b.penalty
	b.penalty = 0
	b.pos = free_spot(b.last_rest, b.id)
	b.vel = Vector2.ZERO
	b.z = 0.0
	b.state = GolfPhysics.State.REST
	b.own_shot = false
	b.in_sand = hole.in_sand(b.pos)
	events.append([GolfPhysics.Ev.RESET, b.id, b.strokes, b.pos])
	if b.strokes >= hole.limit:
		_pick_up(b, GolfPhysics.Ev.OUT)

## The nearest spot to `want` clear of rails and other balls.
func free_spot(want: Vector2, except := -1) -> Vector2:
	for ring in range(0, 12):
		var n := 1 if ring == 0 else ring * 8
		for k in range(n):
			var p := want + Vector2.from_angle(TAU * k / n + ring * 0.37) * (ring * 12.0)
			if ring > 0 and not hole.clear_at(p):
				continue
			if ring == 0 and not hole.on_green(p):
				continue
			var ok := true
			for o: GolfPhysics.Ball in balls.values():
				if o.id != except and o.solid() and o.pos.distance_to(p) < GolfPhysics.R * 2.0 + 1.0:
					ok = false
					break
			if ok:
				return p
	return want

func drain_events() -> Array:
	var e := events
	events = []
	return e

## Every ball sunk or picked up.
func all_done() -> bool:
	for b: GolfPhysics.Ball in balls.values():
		if not b.done():
			return false
	return true

func done_count() -> int:
	var n := 0
	for b: GolfPhysics.Ball in balls.values():
		if b.done():
			n += 1
	return n

## The clock ran out: everyone still out there is picked up.
func time_out() -> void:
	for b: GolfPhysics.Ball in balls.values():
		if not b.done():
			_pick_up(b, GolfPhysics.Ev.TIMEOUT)

## Strokes this hole for a finished ball.
func score_of(id: int) -> int:
	var b: GolfPhysics.Ball = balls.get(id)
	if b == null:
		return hole.limit + 1
	if b.state == GolfPhysics.State.SUNK:
		return b.strokes
	return GolfPhysics.unfinished_score(b.strokes, hole.limit)
