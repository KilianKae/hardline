class_name ArcSim
extends RefCounted
## Arcline's rules, headless and deterministic (the host runs it; tests and
## bots too). The ground is a heightfield of columns COL units wide: `top[i]`
## is the y (screen down) of column i's surface, solid below it down to the
## bedrock. A blast cuts a circle out of every column it crosses and the dirt
## above the hole falls into it, so the surface sinks by the solid length the
## circle removed (`cut`). That makes craters round bowls and lets a digger
## undermine a hill from inside it.
##
## Shells fly on analytic segments (p0 + v0·t + ½·a·t²): the host steps them
## at STEP to find contacts, and peers redraw the very same curves from the
## shot record (`fire` returns it): segments, timed events (blasts with their
## cuts, bounces, splits, damage, falls, deaths) and the outcome. A peer that
## applies a record's cuts in order ends with the host's terrain exactly.

enum Shell { STANDARD, CLUSTER, DIGGER, BOUNCER }
enum Ev { BOOM, DIG, BOUNCE, SPLIT, FIZZLE, DAMAGE, FALL, DEATH, DIRECT }
enum Hit { NONE, TERRAIN, CANNON, OUT, APEX, END }

const SHELL_NAMES := ["SHELL", "SCATTER", "AUGER", "SKIPPER"]
const SHELL_HELP := [
	"Standard round. Unlimited.",
	"Five bomblets at the top of its arc. Forgiving.",
	"Bores into the ground, blows up deep: it caves in.",
	"Skips off the ground up to three times, then blows.",
]
## Rounds of each special shell per cannon per round (index by Shell).
const AMMO := [-1, 2, 2, 2]

const H := 1080.0
const COL := 2.0
const BEDROCK := 1080.0 - 26.0
const GRAVITY := 430.0
const MAX_SPEED := 900.0
## Wind of 1 pushes shells this hard (units/s²); wind runs -10..10.
const WIND_ACCEL := 8.0
const WIND_MAX := 10.0
const STEP := 1.0 / 120.0
const MAX_FLIGHT := 16.0
const HP := 100
## Cannon footprint half-width, body centre height above the ground, hit radius.
const FOOT := 15.0
const BODY_UP := 13.0
const HIT_R := 19.0
const BARREL := 34.0
## A shell ignores its own cannon this long after leaving the barrel.
const SELF_SAFE := 0.25
## Falls: no damage up to FALL_FREE units, then FALL_DMG per unit.
const FALL_FREE := 26.0
const FALL_DMG := 0.42
const FALL_G := 1100.0
const SETTLE_DELAY := 0.18
## Per-turn horizontal movement fuel (world units) and max climbable slope (dy/dx).
const MOVE_FUEL := 50.0
const MOVE_MAX_SLOPE := 1.8

## Per shell: blast radius, max damage at the centre.
const BLAST := {
	Shell.STANDARD: [42.0, 55.0],
	Shell.CLUSTER: [25.0, 25.0],
	Shell.DIGGER: [48.0, 32.0],
	Shell.BOUNCER: [36.0, 46.0],
}
const CLUSTER_EARLY := [32.0, 30.0]  # a scatter shell that lands before its apex
const BOMBLETS := 5
const BOMBLET_SPREAD := 58.0
const DIG_SPEED := 310.0
const DIG_TIME := 0.62
const DIG_R := 21.0
const DIG_EVERY := 0.055
const BOUNCES := 3
const BOUNCE_KEEP := 0.66

class Cannon:
	var seat := 0
	var x := 0.0
	## y of the ground it sits on (the body centre is BODY_UP above).
	var y := 0.0
	var hp := HP
	var alive := true
	var ammo := PackedInt32Array([-1, 2, 2, 2])
	var angle := 45.0
	var power := 60.0
	var fuel := MOVE_FUEL

	func center() -> Vector2:
		return Vector2(x, y - BODY_UP)

	func muzzle(angle_deg: float) -> Vector2:
		var d := Vector2(cos(deg_to_rad(angle_deg)), -sin(deg_to_rad(angle_deg)))
		return center() + Vector2(0, -3) + d * BARREL

	func row() -> Array:
		return [x, y, hp, alive, ammo[1], ammo[2], ammo[3]]

## The most one shot (every bomblet, blast and fall of it) takes off a cannon.
const SHOT_MAX := 80
## Maps the host tries before it settles for one with unfair spawns.
const FAIR_TRIES := 12
## Cannons start at least this far apart.
const SPAWN_GAP := 170.0

## Sudden death: the flood's surface (y); NO_TIDE until it starts.
const NO_TIDE := 100000.0
const TIDE_START := 50.0
const TIDE_RISE := 34.0
## Sudden death (the flood) once every cannon has had this many turns: a
## duel gets longer to settle it with shells (two players need about 3 hits
## each at a person's hit rate), a crowd less (shells land on more people).
const FLOOD_AFTER := [6, 6, 6, 5, 4, 3, 3, 3, 3]

## Shells hit harder as a round goes on: from lap HEAT_FROM + 1, every lap
## adds HEAT_STEP to blast damage (up to HEAT_MAX; SHOT_MAX still caps one
## shot). Long rounds with a crowd end sooner, and late hits are louder.
const HEAT_FROM := 0
const HEAT_STEP := 0.45
const HEAT_MAX := 2.0
const HEAT_RADIUS := 0.8
## Blast damage multiplier for this turn (the host sets it with heat_for).
var heat := 1.0

## The multiplier on the `turn`-th turn of a round (1-based), n cannons.
static func heat_for(turn: int, n: int) -> float:
	var lap := (maxi(turn, 1) - 1) / maxi(n, 1)
	return minf(HEAT_MAX, 1.0 + HEAT_STEP * maxi(0, lap - HEAT_FROM))

## Turns in a round before the flood starts, for n cannons.
static func flood_turns(n: int) -> int:
	if flood_override > 0:
		return n * flood_override
	return n * int(FLOOD_AFTER[clampi(n, 0, FLOOD_AFTER.size() - 1)])

## Tests and screenshots (--arc-flood): turns per cannon before the flood.
static var flood_override := 0

var width := 1920.0
var top := PackedFloat32Array()
var tide := NO_TIDE
var cannons: Array[Cannon] = []
var wind := 0.0
var _rng := RandomNumberGenerator.new()
## seat -> damage taken during the shot being fired.
var _taken := {}

func columns() -> int:
	return top.size()

# --- Terrain ---------------------------------------------------------------------------

## A fresh landscape from a seed. Styles: 0 rolling downs, 1 mesas, 2 a deep
## valley, 3 twin peaks with a ragged ridge.
func generate(seed_v: int, style: int, w: float) -> void:
	width = w
	_rng.seed = seed_v
	var n := int(ceil(w / COL))
	top.resize(n)
	var base := H * _rng.randf_range(0.56, 0.64)
	var waves: Array = []
	for k in range(5):
		var wl := w / _rng.randf_range(0.6 + k * 1.3, 1.4 + k * 2.4)
		waves.append([TAU / wl, _rng.randf() * TAU, 130.0 / (1.0 + k * 1.35)])
	for i in range(n):
		var x := (i + 0.5) * COL
		var u := x / w
		var y := base
		# Twin Peaks keeps its rolling ground low, so both peaks stand out.
		var roll := 0.45 if style % 4 == 3 else 1.0
		for wv: Array in waves:
			y += sin(x * float(wv[0]) + float(wv[1])) * float(wv[2]) * roll
		match style % 4:
			1:  # mesas: flat tops, sloped steps between them
				var step := 64.0
				var f := y / step
				var q := floorf(f)
				y = (q + smoothstep(0.62, 0.92, f - q)) * step
			2:  # a valley in the middle, high banks
				y += (0.5 - absf(u - 0.5)) * 360.0 - 120.0
			3:  # twin peaks
				y -= (exp(-pow((u - 0.3) / 0.09, 2.0)) + exp(-pow((u - 0.7) / 0.09, 2.0))) * 230.0
				y += sin(x * 0.09) * 5.0
		top[i] = clampf(y, H * 0.24, BEDROCK - 60.0)
	_smooth(2 if style % 4 != 1 else 1)

func _smooth(passes: int) -> void:
	for _p in range(passes):
		var src := top.duplicate()
		for i in range(1, top.size() - 1):
			top[i] = (src[i - 1] + src[i] * 2.0 + src[i + 1]) * 0.25

func col_of(x: float) -> int:
	return int(floor(x / COL))

## Surface y at x (above the bedrock; outside the map: the bedrock).
func surface(x: float) -> float:
	var i := col_of(x)
	if i < 0 or i >= top.size():
		return INF
	return top[i]

func solid(p: Vector2) -> bool:
	var i := col_of(p.x)
	if i < 0 or i >= top.size():
		return false
	return p.y >= top[i]

## The highest ground under a cannon footprint at x.
func rest_y(x: float) -> float:
	var a := maxi(0, col_of(x - FOOT))
	var b := mini(top.size() - 1, col_of(x + FOOT))
	var y := BEDROCK
	for i in range(a, b + 1):
		y = minf(y, top[i])
	return y

## Upward surface normal at x.
func normal_at(x: float) -> Vector2:
	var k := 4
	var i := clampi(col_of(x), k, top.size() - 1 - k)
	var slope := (top[i + k] - top[i - k]) / (2.0 * k * COL)
	return Vector2(slope, -1.0).normalized()

## Cuts a circle and lets the dirt above settle into it. Returns the most
## any column sank.
func cut(c: Vector2, r: float) -> float:
	var a := maxi(0, col_of(c.x - r))
	var b := mini(top.size() - 1, col_of(c.x + r))
	var most := 0.0
	for i in range(a, b + 1):
		var dx := (i + 0.5) * COL - c.x
		if absf(dx) >= r:
			continue
		var hc := sqrt(r * r - dx * dx)
		var lo := maxf(c.y - hc, top[i])
		var hi := minf(c.y + hc, BEDROCK)
		var lost := hi - lo
		if lost > 0.0:
			top[i] = minf(top[i] + lost, BEDROCK)
			most = maxf(most, lost)
	return most

## Flattens the ground under a cannon spot (round setup).
func flatten(x: float, half: float) -> void:
	var a := maxi(0, col_of(x - half))
	var b := mini(top.size() - 1, col_of(x + half))
	var sum := 0.0
	for i in range(a, b + 1):
		sum += top[i]
	var y := sum / float(b - a + 1)
	for i in range(a, b + 1):
		var f := clampf(absf((i + 0.5) * COL - x) / half, 0.0, 1.0)
		top[i] = lerpf(y, top[i], f * f)

# --- Round setup ------------------------------------------------------------------------

## Cannons spread over the map, evenly with some jitter. `order` lists the
## seats left to right.
func place(order: Array) -> void:
	cannons.clear()
	var n := order.size()
	var slots: Array[float] = []
	for k in range(n):
		var span := width / float(n)
		slots.append(span * (k + 0.5) + _rng.randf_range(-0.22, 0.22) * span)
	for k in range(n):
		var c := Cannon.new()
		c.seat = int(order[k])
		c.x = clampf(slots[k], 70.0, width - 70.0)
		flatten(c.x, FOOT * 2.2)
		cannons.append(c)
	cannons.sort_custom(func(p: Cannon, q: Cannon) -> bool: return p.seat < q.seat)
	for c in cannons:
		c.y = rest_y(c.x)
		c.power = 62.0
	# The opening aim faces the nearest rival at the first clear angle, so
	# the very first press never blows up on your own hillside.
	for c in cannons:
		var near := INF
		var right := c.x < width * 0.5
		for o in cannons:
			if o != c and absf(o.x - c.x) < near:
				near = absf(o.x - c.x)
				right = o.x > c.x
		c.angle = 45.0 if right else 135.0
		for a in [45.0, 52.0, 38.0, 60.0, 68.0, 76.0]:
			var ang: float = a if right else 180.0 - a
			if _lands_far(c, ang, c.power, 140.0):
				c.angle = ang
				break

## Why these spawns would be unfair ("" when they are fine): cannons too
## close, or one boxed in so it can't lob a shell clear toward a rival, or
## whose opening aim blows up in its own face. The host rerolls the map.
func spawn_problem() -> String:
	for c in cannons:
		for o in cannons:
			if o != c and absf(o.x - c.x) < SPAWN_GAP:
				return "too close"
		var rivals_left := false
		var rivals_right := false
		for o in cannons:
			if o != c:
				rivals_left = rivals_left or o.x < c.x
				rivals_right = rivals_right or o.x > c.x
		for side in [-1.0, 1.0]:
			if (side < 0.0 and not rivals_left) or (side > 0.0 and not rivals_right):
				continue
			var open := 0
			for a in range(25, 81, 5):
				var ang := float(a) if side > 0.0 else 180.0 - a
				if _lands_far(c, ang, 80.0, 260.0):
					open += 1
			if open < 4:
				return "boxed in"
		if not _lands_far(c, c.angle, c.power, 140.0):
			return "opening aim hits itself"
	return ""

## A windless shot from c lands at least `far` away (or off the map).
func _lands_far(c: Cannon, ang: float, pw: float, far: float) -> bool:
	var p := Proj.new()
	p.p0 = c.muzzle(ang)
	p.v0 = launch_velocity(ang, pw)
	p.a = Vector2(0.0, GRAVITY)
	p.safe_until = SELF_SAFE
	var h := trace(p, 0.0, c.seat)
	match int(h.hit):
		Hit.TERRAIN:
			return absf((h.pos as Vector2).x - c.x) >= far
		Hit.CANNON:
			return int(h.seat) != c.seat
	return true

func cannon(seat: int) -> Cannon:
	for c in cannons:
		if c.seat == seat:
			return c
	return null

func alive_count() -> int:
	var n := 0
	for c in cannons:
		if c.alive:
			n += 1
	return n

## Resets per-turn movement fuel for one cannon (or all alive cannons if seat < 0).
func refill_fuel(seat := -1) -> void:
	for c in cannons:
		if c.alive and (seat < 0 or c.seat == seat):
			c.fuel = MOVE_FUEL

## Moves cannon `seat` horizontally by up to `dx` along the terrain slope,
## spending its per-turn `fuel` allowance. Returns the signed distance moved.
func move_cannon(seat: int, dx: float) -> float:
	var c := cannon(seat)
	if c == null or not c.alive or c.fuel <= 0.001 or absf(dx) <= 0.001:
		return 0.0
	var dir := signf(dx)
	var rem := minf(absf(dx), c.fuel)
	var start_x := c.x
	while rem > 0.001:
		var step := minf(COL, rem)
		var nx := clampf(c.x + dir * step, 40.0, width - 40.0)
		var actual := absf(nx - c.x)
		if actual <= 0.0001:
			break
		var blocked := false
		for o in cannons:
			if o != c and o.alive and absf(nx - o.x) < FOOT * 2.0:
				blocked = true
				break
		if blocked:
			break
		var ny := rest_y(nx)
		var climb := c.y - ny  # positive when moving uphill (screen y is down)
		if climb > actual * MOVE_MAX_SLOPE:
			break
		c.x = nx
		c.y = ny
		c.fuel = maxf(0.0, c.fuel - actual)
		rem -= actual
	return c.x - start_x

func roll_wind(first := false) -> void:
	if first or _rng.randf() < 0.25:
		wind = _rng.randf_range(-WIND_MAX, WIND_MAX) * (0.7 if first else 1.0)
	else:
		wind = clampf(wind + _rng.randf_range(-4.5, 4.5), -WIND_MAX, WIND_MAX)
	wind = snappedf(wind, 0.1)

func accel() -> Vector2:
	return Vector2(wind * WIND_ACCEL, GRAVITY)

static func launch_velocity(angle_deg: float, power: float) -> Vector2:
	var sp := MAX_SPEED * clampf(power, 0.0, 100.0) / 100.0
	var a := deg_to_rad(angle_deg)
	return Vector2(cos(a), -sin(a)) * sp

# --- Flight ------------------------------------------------------------------------------

## One shell (or bomblet) in flight: its current analytic segment.
class Proj:
	var id := 0
	var shooter := 0
	var kind := Shell.STANDARD
	var t0 := 0.0
	var p0 := Vector2.ZERO
	var v0 := Vector2.ZERO
	var a := Vector2.ZERO
	var bounces := 0
	var bomblet := false
	var digging := false
	var dig_end := 0.0
	var next_dig := 0.0
	var safe_until := 0.0

	func pos(t: float) -> Vector2:
		var dt := t - t0
		return p0 + v0 * dt + a * (0.5 * dt * dt)

	func vel(t: float) -> Vector2:
		return v0 + a * (t - t0)

## Where a projectile first meets something from `from_t` on:
## {hit: Hit, t, pos, seat}. `shooter` is ignored until `p.safe_until`.
func trace(p: Proj, from_t: float, shooter: int, stop_apex := false, end_t := INF) -> Dictionary:
	var t := from_t
	var prev := p.pos(t)
	var limit := minf(p.t0 + MAX_FLIGHT, end_t)
	var apex_t := INF
	if stop_apex and p.a.y > 0.0:
		apex_t = p.t0 - p.v0.y / p.a.y
		if apex_t <= from_t:
			apex_t = INF
	while t < limit:
		var nt := minf(t + STEP, limit)
		if nt >= apex_t:
			nt = apex_t
		var cur := p.pos(nt)
		var hit := _contact(p, prev, cur, t, nt, shooter)
		if not hit.is_empty():
			return hit
		if nt >= apex_t:
			return {"hit": Hit.APEX, "t": nt, "pos": cur, "seat": -1}
		if cur.x < -260.0 or cur.x > width + 260.0 or cur.y > H + 50.0:
			return {"hit": Hit.OUT, "t": nt, "pos": cur, "seat": -1}
		prev = cur
		t = nt
	return {"hit": Hit.END if end_t < INF else Hit.OUT, "t": limit, "pos": p.pos(limit), "seat": -1}

## Contact on the move from a (time ta) to b (time tb): sub-steps a few
## units long, then bisection to the moment of contact.
func _contact(p: Proj, a: Vector2, b: Vector2, ta: float, tb: float, shooter: int) -> Dictionary:
	var sub := maxi(1, ceili(a.distance_to(b) / 5.0))
	var t_prev := ta
	for k in range(1, sub + 1):
		var tk := lerpf(ta, tb, float(k) / sub)
		var q := p.pos(tk)
		var what := _touch(p, q, tk, shooter)
		if what[0] != Hit.NONE:
			var lo := t_prev
			var hi := tk
			for _i in range(10):
				var mid := (lo + hi) * 0.5
				if _touch(p, p.pos(mid), mid, shooter)[0] != Hit.NONE:
					hi = mid
				else:
					lo = mid
			var w2 := _touch(p, p.pos(hi), hi, shooter)
			if w2[0] == Hit.NONE:
				w2 = what
			return {"hit": w2[0], "t": hi, "pos": p.pos(hi), "seat": w2[1]}
		t_prev = tk
	return {}

func _touch(p: Proj, q: Vector2, t: float, shooter: int) -> Array:
	for c in cannons:
		if not c.alive:
			continue
		if c.seat == shooter and t < p.safe_until:
			continue
		if q.distance_squared_to(c.center()) < HIT_R * HIT_R:
			return [Hit.CANNON, c.seat]
	if solid(q):
		return [Hit.TERRAIN, -1]
	return [Hit.NONE, -1]

# --- A shot --------------------------------------------------------------------------------

var _events: Array = []
var _segs: Array = []
var _stats := {}

func _ev(t: float, kind: Ev, a := -1, b := -1, pos := Vector2.ZERO, f1 := 0.0, f2 := 0.0) -> void:
	_events.append([t, kind, a, b, pos, f1, f2])

func _seg(p: Proj, t1: float) -> void:
	if t1 > p.t0:
		_segs.append([p.t0, t1, p.p0, p.v0, p.a, p.kind, p.id, p.bomblet])

## Fires `seat`'s cannon and plays the shot out (terrain and cannons change).
## Returns the record peers replay. Uses a special shell's ammo.
func fire(seat: int, angle_deg: float, power: float, kind: int) -> Dictionary:
	return _resolve_shots([[seat, angle_deg, power, kind]], false)

## Fires multiple cannons simultaneously (Simultaneous Turns mode).
## `shots`: Array of [seat, angle_deg, power, kind]. Returns a combined shot record.
func fire_volley(shots: Array) -> Dictionary:
	return _resolve_shots(shots, true)

func _resolve_shots(shots: Array, is_volley: bool) -> Dictionary:
	_events = []
	_segs = []
	_stats = {"damage": {}, "kills": {}, "self": 0}
	var active: Array[Proj] = []
	var fired_list: Array = []
	var next_id := 0
	var first_seat := -1
	var first_kind := Shell.STANDARD
	var first_angle := 45.0
	var first_power := 60.0
	for s: Array in shots:
		var seat := int(s[0])
		var angle_deg := clampf(float(s[1]), 0.0, 180.0)
		var power := clampf(float(s[2]), 0.0, 100.0)
		var kind := clampi(int(s[3]), 0, Shell.size() - 1)
		var c := cannon(seat)
		if c == null or not c.alive:
			continue
		if c.ammo[kind] == 0:
			kind = Shell.STANDARD
		if c.ammo[kind] > 0:
			c.ammo[kind] -= 1
		c.angle = angle_deg
		c.power = power
		if first_seat < 0:
			first_seat = seat
			first_kind = kind
			first_angle = angle_deg
			first_power = power
		var first := Proj.new()
		first.id = next_id
		next_id += 1
		first.shooter = seat
		first.kind = kind as Shell
		first.p0 = c.muzzle(angle_deg)
		first.v0 = launch_velocity(angle_deg, power)
		first.a = accel()
		first.safe_until = SELF_SAFE
		active.append(first)
		fired_list.append([seat, angle_deg, power, kind])
	if active.is_empty():
		return {}
	var now := 0.0
	var guard := 0
	var max_guard := 200 * maxi(1, fired_list.size())
	_taken.clear()
	while not active.is_empty() and guard < max_guard:
		guard += 1
		# The projectile whose next contact comes first goes next.
		var best: Proj = null
		var best_hit := {}
		for p in active:
			var h: Dictionary
			if p.digging:
				var stop := minf(p.next_dig, p.dig_end)
				h = {"hit": Hit.END, "t": stop, "pos": p.pos(stop), "seat": -1}
			else:
				h = trace(p, maxf(now, p.t0), p.shooter, p.kind == Shell.CLUSTER and not p.bomblet)
			if best == null or float(h.t) < float(best_hit.t):
				best = p
				best_hit = h
		now = float(best_hit.t)
		var at: Vector2 = best_hit.pos
		var hit: int = best_hit.hit
		if best.digging:
			var r := DIG_R
			cut(at, r)
			_ev(now, Ev.DIG, best.id, -1, at, r)
			if now >= best.dig_end - 0.0001:
				_seg(best, now)
				active.erase(best)
				_blast(now, at, best.kind, best.shooter, false)
			else:
				best.next_dig = now + DIG_EVERY
			continue
		match hit:
			Hit.OUT, Hit.END:
				_seg(best, now)
				active.erase(best)
				_ev(now, Ev.FIZZLE, best.id, -1, at)
			Hit.APEX:
				_seg(best, now)
				active.erase(best)
				_ev(now, Ev.SPLIT, best.id, -1, at)
				var v := best.vel(now)
				for k in range(BOMBLETS):
					var b := Proj.new()
					b.id = next_id
					next_id += 1
					b.shooter = best.shooter
					b.kind = Shell.CLUSTER
					b.bomblet = true
					b.t0 = now
					b.p0 = at
					var spread := (k - (BOMBLETS - 1) * 0.5) * BOMBLET_SPREAD
					b.v0 = Vector2(v.x + spread, -60.0 + absf(spread) * 0.25)
					b.a = best.a
					b.safe_until = now + 0.1
					active.append(b)
			Hit.CANNON, Hit.TERRAIN:
				if hit == Hit.CANNON:
					_ev(now, Ev.DIRECT, int(best_hit.seat), best.id, at)
				if best.kind == Shell.DIGGER and hit == Hit.TERRAIN:
					_seg(best, now)
					var dir := best.vel(now).normalized()
					dir = (dir + Vector2(0, 0.55)).normalized()
					best.t0 = now
					best.p0 = at
					best.v0 = dir * DIG_SPEED
					best.a = Vector2.ZERO
					best.digging = true
					best.dig_end = now + DIG_TIME
					best.next_dig = now
				elif best.kind == Shell.BOUNCER and hit == Hit.TERRAIN and best.bounces < BOUNCES:
					var v := best.vel(now)
					var nrm := normal_at(at.x)
					var out := v.bounce(nrm) * BOUNCE_KEEP
					if out.length() < 90.0:
						_seg(best, now)
						active.erase(best)
						_blast(now, at, best.kind, best.shooter, false)
					else:
						_seg(best, now)
						best.bounces += 1
						best.t0 = now
						best.p0 = at + nrm * 1.5
						best.v0 = out
						_ev(now, Ev.BOUNCE, best.id, best.bounces, at, out.length())
				else:
					_seg(best, now)
					active.erase(best)
					var early := best.kind == Shell.CLUSTER and not best.bomblet
					_blast(now, at, best.kind, best.shooter, early)
	var dur := now
	for e: Array in _events:
		dur = maxf(dur, float(e[0]))
	_events.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var dealt := 0
	for s: int in _stats.damage:
		if s != first_seat or is_volley:
			dealt += int(_stats.damage[s])
	var cans: Array = []
	for k in cannons:
		cans.append(k.row())
	var out := {
		"seat": first_seat, "shell": first_kind, "angle": first_angle, "power": first_power, "wind": wind,
		"segs": _segs, "events": _events, "duration": dur, "cannons": cans,
		"dealt": dealt, "kills": (_stats.kills as Dictionary).keys().size(), "self": int(_stats.self),
	}
	if is_volley:
		out["volley"] = fired_list
	return out

## A blast: the cut, blast damage, then the ground settles and cannons fall.
func _blast(t: float, at: Vector2, kind: int, shooter: int, early: bool) -> void:
	var spec: Array = CLUSTER_EARLY if early else BLAST[kind]
	# Hotter rounds dig wider craters too (HEAT_RADIUS of the extra heat).
	var r: float = float(spec[0]) * (1.0 + (heat - 1.0) * HEAT_RADIUS)
	var maxd: float = spec[1]
	cut(at, r)
	_ev(t, Ev.BOOM, kind, 1 if early else 0, at, r)
	for c in cannons:
		if not c.alive:
			continue
		var reach := r + HIT_R
		var d := at.distance_to(c.center())
		if d >= reach:
			continue
		var dmg := int(round(maxd * heat * (clampf(1.0 - d / reach, 0.0, 1.0) * 0.85 + 0.15)))
		_hurt(t + 0.02, c, dmg, shooter, at)
	# The ground settled: anyone left hanging drops.
	for c in cannons:
		var ny := rest_y(c.x)
		if ny > c.y + 0.5:
			var drop := ny - c.y
			var t0 := t + SETTLE_DELAY
			var t1 := t0 + sqrt(2.0 * drop / FALL_G)
			_ev(t0, Ev.FALL, c.seat, -1, Vector2(c.x, c.y), ny, t1)
			c.y = ny
			if c.alive and drop > FALL_FREE:
				_hurt(t1, c, int(round((drop - FALL_FREE) * FALL_DMG)), shooter, Vector2(c.x, ny), true)

func _hurt(t: float, c: Cannon, dmg: int, by: int, at: Vector2, fall := false) -> void:
	# No single shot takes more than SHOT_MAX off one cannon, blasts and
	# falls together: a cannon at full health always survives one hit.
	# The cap grows with the heat: late in a round one big hit can finish you.
	var cap := mini(HP, int(round(SHOT_MAX * heat)))
	dmg = mini(dmg, cap - int(_taken.get(c.seat, 0)))
	if dmg <= 0 or not c.alive:
		return
	_taken[c.seat] = int(_taken.get(c.seat, 0)) + dmg
	c.hp = maxi(0, c.hp - dmg)
	_ev(t, Ev.DAMAGE, c.seat, by, at, float(dmg), 1.0 if fall else 0.0)
	if c.seat == by:
		_stats.self = int(_stats.self) + dmg
	else:
		_stats.damage[c.seat] = int((_stats.damage as Dictionary).get(c.seat, 0)) + dmg
	if c.hp <= 0:
		c.alive = false
		_ev(t + 0.05, Ev.DEATH, c.seat, by, c.center())
		if c.seat != by:
			_stats.kills[c.seat] = true

## The flood rises one step (starting just under the lowest cannon). Returns
## the seats it sank.
func rise() -> Array:
	if tide >= NO_TIDE:
		var low := 0.0
		for c in cannons:
			if c.alive:
				low = maxf(low, c.y)
		tide = low + TIDE_START
	else:
		tide -= TIDE_RISE
	var sunk: Array = []
	for c in cannons:
		if c.alive and c.y > tide - 2.0:
			c.alive = false
			c.hp = 0
			sunk.append(c.seat)
	return sunk

# --- Snapshots of the whole state (welcome, turns) --------------------------------------

func cannon_rows() -> Array:
	var out: Array = []
	for c in cannons:
		out.append([c.seat] + c.row())
	return out

func load_rows(rows: Array) -> void:
	cannons.clear()
	for r: Array in rows:
		var c := Cannon.new()
		c.seat = int(r[0])
		c.x = float(r[1])
		c.y = float(r[2])
		c.hp = int(r[3])
		c.alive = bool(r[4])
		c.ammo = PackedInt32Array([-1, int(r[5]), int(r[6]), int(r[7])])
		cannons.append(c)

## A copy for look-ahead (bots).
func clone() -> ArcSim:
	var s := ArcSim.new()
	s.width = width
	s.top = top.duplicate()
	s.wind = wind
	s.tide = tide
	s.heat = heat
	s.load_rows(cannon_rows())
	return s
