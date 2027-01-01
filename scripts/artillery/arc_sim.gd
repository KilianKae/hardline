class_name ArcSim
extends RefCounted
## Arcline's rules, headless and deterministic (the host runs it; tests and
## bots too). The ground is a heightfield of columns COL units wide: `top[i]`
## is the y (screen down) of column i's surface, solid below it down to the
## bedrock. A blast cuts a circle out of every column it crosses and the dirt
## above the hole falls into it, so the surface sinks by the solid length the
## circle removed (`cut`). Girders raise columns (`raise_girder`).
##
## Shells fly on analytic segments (p0 + v0·t + ½·a·t²): the host steps them
## at STEP to find contacts, and peers redraw the very same curves from the
## shot record (`fire` returns it): segments, timed events (blasts with their
## cuts, builds, bounces, splits, lightning, beams, cannon leaps/blinks, props,
## damage, falls, deaths) and the outcome. A peer that applies a record's cuts
## and builds in order ends with the host's terrain exactly.

enum Shell {
	# Row 0: ORDNANCE (Ballistic & Guided)
	STANDARD, CLUSTER, DIGGER, BOUNCER, HOMER, BOOMER, FALCON, TRIPLE,
	# Row 1: EXPLOSIVES (Bombs, Mines & Special Charges)
	FRAG, DYNAMITE, MINE, NAPALM, VENOM, TESLA, BANANA, HOLY,
	# Row 2: DIRECT & CQC (Firearms, Knockback, Critters & Turrets)
	SHOTGUN, GATLING, RAILGUN, FLAMER, BATTER, ROVER, SENTRY, JUMPPACK,
	# Row 3: STRIKES & GEAR (Sky-Targeted & Utilities)
	AIRSTRIKE, CARPET, BUSTER, ORBITAL, ANVIL, METEORS, TELEPORT, GIRDER,
}

enum Ev {
	BOOM, DIG, BOUNCE, SPLIT, FIZZLE, DAMAGE, FALL, DEATH, DIRECT,
	BUILD, LEAP, BLINK, ZAP, BEAM, CHORD, LOCK, PROP_ADD, PROP_DEL, GAS, TRACER,
}

enum Hit { NONE, TERRAIN, CANNON, OUT, APEX, END }
enum PropKind { MINE, SENTRY }

const CAT_SIZE := 8
const CATEGORIES := ["ORDNANCE", "EXPLOSIVES", "DIRECT & CQC", "STRIKES & GEAR"]

const SHELL_NAMES := [
	# Row 0
	"SHELL", "SCATTER", "AUGER", "SKIPPER", "HOMER", "BOOMER", "FALCON", "TRIPLE",
	# Row 1
	"CLUSTER", "DYNAMITE", "MINE", "NAPALM", "VENOM", "TESLA", "BANANA", "HALO",
	# Row 2
	"SHOTGUN", "GATLING", "RAILGUN", "FLAMER", "BATTER", "ROVER", "SENTRY", "JUMPPACK",
	# Row 3
	"AIRSTRIKE", "CARPET", "BUSTER", "ORBITAL", "DONKEY", "ARMAGEDDON", "TELEPORT", "GIRDER",
]

const SHELL_HELP := [
	# Row 0: ORDNANCE
	"Standard heavy mortar shell. Unlimited.",
	"Splits at the top of its arc into five bomblets.",
	"Bores deep into a hillside and caves it in.",
	"Skips off slopes up to three times, then blows.",
	"Seeker missile locks onto the nearest rival mid-flight.",
	"Boomerang shell hooks back to hit behind ridges.",
	"Climbs high, then dives like a hawk onto a rival.",
	"Fires a three-shell fan volley in one pull.",
	# Row 1: EXPLOSIVES
	"Pops on impact into five upward shrapnel bomblets.",
	"Short heavy toss: sticks dead, sizzles, huge crater.",
	"Plants a live proximity mine on the ground.",
	"Shatters into six fire globs that roll down slopes.",
	"Toxic acid canister eats vertical pits and poisons.",
	"Shock battery arcs chain lightning across cannons.",
	"Wild bouncer that splits into five bouncing bananas!",
	"Settles, sings a sacred chord, then levels the hill.",
	# Row 2: DIRECT & CQC
	"Two fast, flat wind-immune slugs in one turn.",
	"Eight-round rapid stream chews tunnels through cover.",
	"Laser-sighted hyper-slug pierces thin dirt crests.",
	"Torrent of buoyant fireballs carried on the wind.",
	"Kinetic ram knocks rival cannons flying across the map!",
	"Motorized critter runs and hops along hills into foes.",
	"Deploys an auto-turret that zaps rivals after turns.",
	"Fires your thrusters to leap cleanly across valleys.",
	# Row 3: STRIKES & GEAR
	"Mark a spot: a jet sweeps five bombs across the ridge.",
	"Mark a spot: six bouncing bombs saturate the hillside.",
	"Mark a spot: drills straight down from orbit through cover.",
	"Mark a spot: orbital satellite laser vaporizes a shaft.",
	"Mark a spot: giant stone donkey slams down to bedrock!",
	"Rains a blazing eight-meteor storm across the whole map!",
	"Mark a spot: blinks your cannon onto the chosen ground.",
	"Mark a spot: raises a solid armored rampart out of the earth.",
]

## Rounds of each weapon per cannon per round (index by Shell; -1 = unlimited).
const AMMO := [
	-1, 2, 2, 3, 2, 2, 1, 2,
	2, 1, 2, 2, 2, 1, 1, 1,
	3, 2, 2, 2, 2, 1, 1, 2,
	1, 1, 1, 1, 1, 1, 1, 2,
]

static func is_target_weapon(kind: int) -> bool:
	return kind in [Shell.AIRSTRIKE, Shell.CARPET, Shell.BUSTER, Shell.ORBITAL, Shell.ANVIL, Shell.TELEPORT, Shell.GIRDER]

static func is_global_weapon(kind: int) -> bool:
	return kind == Shell.METEORS

static func is_flat_weapon(kind: int) -> bool:
	return kind in [Shell.SHOTGUN, Shell.GATLING, Shell.RAILGUN, Shell.BATTER]

static func is_superweapon(kind: int) -> bool:
	return kind in [Shell.BANANA, Shell.HOLY, Shell.CARPET, Shell.ORBITAL, Shell.ANVIL, Shell.METEORS]

static func target_x(power_u: float, w: float) -> float:
	return lerpf(48.0, maxf(48.0, w - 48.0), clampf(power_u, 0.0, 100.0) / 100.0)

static func x_to_target_power(x: float, w: float) -> float:
	return clampf((x - 48.0) / maxf(1.0, w - 96.0) * 100.0, 0.0, 100.0)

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

## Per shell: [blast radius, max damage at the centre].
const BLAST := {
	Shell.STANDARD: [42.0, 55.0],
	Shell.CLUSTER: [25.0, 25.0],
	Shell.DIGGER: [48.0, 32.0],
	Shell.BOUNCER: [36.0, 46.0],
	Shell.HOMER: [38.0, 50.0],
	Shell.BOOMER: [38.0, 52.0],
	Shell.FALCON: [44.0, 56.0],
	Shell.TRIPLE: [28.0, 28.0],
	Shell.FRAG: [24.0, 23.0],
	Shell.DYNAMITE: [56.0, 68.0],
	Shell.MINE: [42.0, 52.0],
	Shell.NAPALM: [16.0, 13.0],
	Shell.VENOM: [20.0, 15.0],
	Shell.TESLA: [26.0, 36.0],
	Shell.BANANA: [28.0, 26.0],
	Shell.HOLY: [66.0, 75.0],
	Shell.SHOTGUN: [20.0, 28.0],
	Shell.GATLING: [14.0, 10.0],
	Shell.RAILGUN: [18.0, 52.0],
	Shell.FLAMER: [16.0, 11.0],
	Shell.BATTER: [28.0, 32.0],
	Shell.ROVER: [48.0, 60.0],
	Shell.SENTRY: [18.0, 18.0],
	Shell.JUMPPACK: [20.0, 18.0],
	Shell.AIRSTRIKE: [30.0, 27.0],
	Shell.CARPET: [24.0, 22.0],
	Shell.BUSTER: [46.0, 54.0],
	Shell.ORBITAL: [26.0, 28.0],
	Shell.ANVIL: [40.0, 14.0],
	Shell.METEORS: [33.0, 32.0],
	Shell.TELEPORT: [16.0, 0.0],
	Shell.GIRDER: [16.0, 0.0],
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
## The boomerang's pull back toward the shooter (units/s²) and its share of
## gravity: out past the ridge, then down its far side.
const BOOMER_PULL := 150.0
const BOOMER_FLOAT := 0.64
const BOOMER_SPEED := 0.96
## How deep the orbital beam burns its shaft (the drop hurts as well).
const ORBITAL_DEPTH := 80.0
const GIRDER_HALF := 56.0
const GIRDER_THICK := 22.0
const MINE_TRIGGER_R := 38.0
const SENTRY_RANGE := 540.0

class Cannon:
	var seat := 0
	var x := 0.0
	## y of the ground it sits on (the body centre is BODY_UP above).
	var y := 0.0
	var hp := HP
	var alive := true
	var ammo := PackedInt32Array(AMMO)
	var angle := 45.0
	var power := 60.0
	var fuel := MOVE_FUEL

	func center() -> Vector2:
		return Vector2(x, y - BODY_UP)

	func muzzle(angle_deg: float) -> Vector2:
		var d := Vector2(cos(deg_to_rad(angle_deg)), -sin(deg_to_rad(angle_deg)))
		return center() + Vector2(0, -3) + d * BARREL

	func row() -> Array:
		return [x, y, hp, alive, ammo.duplicate()]

## Persistent battlefield object (mine or auto-sentry).
class FieldProp:
	var id := 0
	var kind := PropKind.MINE
	var owner := 0
	var x := 0.0
	var y := 0.0
	var ttl := 5

	func row() -> Array:
		return [id, kind, owner, x, y, ttl]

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
## Sudden death (the flood) once every cannon has had this many turns.
const FLOOD_AFTER := [6, 6, 6, 5, 4, 3, 3, 3, 3]

## Shells hit harder as a round goes on: from lap HEAT_FROM + 1, every lap
## adds HEAT_STEP to blast damage (up to HEAT_MAX; SHOT_MAX still caps one shot).
const HEAT_FROM := 0
const HEAT_STEP := 0.45
const HEAT_MAX := 2.0
const HEAT_RADIUS := 0.8
## Blast damage multiplier for this turn (the host sets it with heat_for).
var heat := 1.0

static func heat_for(turn: int, n: int) -> float:
	var lap := (maxi(turn, 1) - 1) / maxi(n, 1)
	return minf(HEAT_MAX, 1.0 + HEAT_STEP * maxi(0, lap - HEAT_FROM))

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
var props: Array[FieldProp] = []
var _next_prop_id := 1
var wind := 0.0
var _rng := RandomNumberGenerator.new()
## seat -> damage taken during the shot being fired.
var _taken := {}
## The ground as the shot found it (see _finish_events).
var _before := PackedFloat32Array()
## seat -> time until a leaping cannon touches down (skip vertical fall settle meanwhile).
var _leaping_until := {}

func columns() -> int:
	return top.size()

# --- Terrain ---------------------------------------------------------------------------

## A fresh landscape from a seed. Styles: 0 rolling downs, 1 mesas, 2 a deep
## valley, 3 twin peaks with a ragged ridge.
func generate(seed_v: int, style: int, w: float) -> void:
	width = w
	_rng.seed = seed_v
	props.clear()
	_next_prop_id = 1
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
		var roll := 0.45 if style % 4 == 3 else 1.0
		for wv: Array in waves:
			y += sin(x * float(wv[0]) + float(wv[1])) * float(wv[2]) * roll
		match style % 4:
			1:
				var step := 64.0
				var f := y / step
				var q := floorf(f)
				y = (q + smoothstep(0.62, 0.92, f - q)) * step
			2:
				y += (0.5 - absf(u - 0.5)) * 360.0 - 120.0
			3:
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

## Surface y at x (above the bedrock; outside the map: INF).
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

## Raises a tilted armored rampart / girder across columns around `at`.
func raise_girder(at: Vector2, tilt_deg: float, half_len := GIRDER_HALF) -> void:
	var rad := deg_to_rad(clampf(tilt_deg, -38.0, 38.0))
	var span_x := maxf(18.0, cos(rad) * half_len)
	var slope := tan(rad)
	var a := maxi(0, col_of(at.x - span_x))
	var b := mini(top.size() - 1, col_of(at.x + span_x))
	for i in range(a, b + 1):
		var dx := (i + 0.5) * COL - at.x
		var edge := clampf(1.0 - absf(dx) / span_x, 0.0, 1.0)
		var bevel := minf(1.0, edge * 6.0)
		var cap_y := clampf(at.y + dx * slope - GIRDER_THICK * 0.5 * bevel, H * 0.14, BEDROCK - 12.0)
		if cap_y < top[i]:
			top[i] = cap_y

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

func place(order: Array) -> void:
	cannons.clear()
	props.clear()
	_next_prop_id = 1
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

func refill_fuel(seat := -1) -> void:
	for c in cannons:
		if c.alive and (seat < 0 or c.seat == seat):
			c.fuel = MOVE_FUEL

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
		var climb := c.y - ny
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

class Proj:
	var id := 0
	var shooter := 0
	var kind := Shell.STANDARD
	var t0 := 0.0
	var p0 := Vector2.ZERO
	var v0 := Vector2.ZERO
	var a := Vector2.ZERO
	var bounces := 0
	var max_bounces := 0
	var bounce_keep := BOUNCE_KEEP
	var bomblet := false
	var digging := false
	var dig_end := 0.0
	var next_dig := 0.0
	var resting := false
	var rest_end := 0.0
	var steer_at := INF
	var steer_end := 0.0
	var target_seat := -1
	var roving := false
	var rove_dir := 1.0
	var rove_end := 0.0
	var pierce_left := 0
	var safe_until := 0.0
	var angle_hint := 45.0

	func pos(t: float) -> Vector2:
		var dt := t - t0
		return p0 + v0 * dt + a * (0.5 * dt * dt)

	func vel(t: float) -> Vector2:
		return v0 + a * (t - t0)

func trace(p: Proj, from_t: float, shooter: int, stop_apex := false, end_t := INF) -> Dictionary:
	var t := from_t
	var prev := p.pos(t)
	var limit := minf(p.t0 + MAX_FLIGHT, end_t)
	var apex_t := INF
	if stop_apex and p.a.y > 0.0:
		apex_t = p.t0 - p.v0.y / p.a.y
		if apex_t <= from_t + 0.0001:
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
var _next_proj_id := 0

func _ev(t: float, kind: Ev, a := -1, b := -1, pos := Vector2.ZERO, f1 := 0.0, f2 := 0.0) -> void:
	_events.append([t, kind, a, b, pos, f1, f2])

func _seg(p: Proj, t1: float) -> void:
	if t1 > p.t0:
		_segs.append([p.t0, t1, p.p0, p.v0, p.a, p.kind, p.id, p.bomblet])

func _new_proj(shooter: int, kind: int, t0: float, p0: Vector2, v0: Vector2, a: Vector2, safe := SELF_SAFE) -> Proj:
	var p := Proj.new()
	p.id = _next_proj_id
	_next_proj_id += 1
	p.shooter = shooter
	p.kind = kind as Shell
	p.t0 = t0
	p.p0 = p0
	p.v0 = v0
	p.a = a
	p.safe_until = t0 + safe
	return p

## Deterministic hash RNG for spread / meteor placement so replays and clones match.
func _det_rng(seat: int, angle_deg: float, power: float, kind: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	var h := int(round(angle_deg * 37.0)) * 73856093 ^ int(round(power * 53.0)) * 19349663 ^ (seat + 3) * 83492791 ^ (kind + 11) * 2654435761
	if not top.is_empty():
		h ^= int(round(top[top.size() / 2] * 17.0)) * 374761393
	r.seed = absi(h) + 1
	return r

func fire(seat: int, angle_deg: float, power: float, kind: int) -> Dictionary:
	return _resolve_shots([[seat, angle_deg, power, kind]], false)

func fire_volley(shots: Array) -> Dictionary:
	return _resolve_shots(shots, true)

func _spawn_weapon(active: Array[Proj], seat: int, c: Cannon, angle_deg: float, power: float, kind: int) -> void:
	var muz := c.muzzle(angle_deg)
	var dir := Vector2(cos(deg_to_rad(angle_deg)), -sin(deg_to_rad(angle_deg)))
	var std_v := launch_velocity(angle_deg, power)
	var std_a := accel()
	var rng := _det_rng(seat, angle_deg, power, kind)
	match kind:
		Shell.STANDARD, Shell.CLUSTER, Shell.DIGGER:
			active.append(_new_proj(seat, kind, 0.0, muz, std_v, std_a))
		Shell.BOUNCER:
			var p := _new_proj(seat, kind, 0.0, muz, std_v, std_a)
			p.max_bounces = BOUNCES
			p.bounce_keep = BOUNCE_KEEP
			active.append(p)
		Shell.HOMER:
			var p := _new_proj(seat, kind, 0.0, muz, std_v * 0.92, std_a)
			p.steer_at = 0.30
			p.steer_end = 2.50
			active.append(p)
		Shell.BOOMER:
			var back := -1.0 if dir.x >= 0.0 else 1.0
			var ba := Vector2(back * BOOMER_PULL + wind * WIND_ACCEL * 0.3, GRAVITY * BOOMER_FLOAT)
			active.append(_new_proj(seat, kind, 0.0, muz, std_v * BOOMER_SPEED, ba, 0.34))
		Shell.FALCON:
			var up_ang := clampf(angle_deg, 35.0, 145.0)
			var fv := launch_velocity(up_ang, maxf(power, 48.0)) * 0.95
			active.append(_new_proj(seat, kind, 0.0, c.muzzle(up_ang), fv, Vector2(wind * WIND_ACCEL * 0.4, GRAVITY)))
		Shell.TRIPLE:
			for k in range(3):
				var da := (k - 1) * 4.5
				var dp := 1.0 + (k - 1) * 0.055
				var ang_k := clampf(angle_deg + da, 2.0, 178.0)
				active.append(_new_proj(seat, kind, k * 0.09, c.muzzle(ang_k), launch_velocity(ang_k, power) * dp, std_a))
		Shell.FRAG, Shell.NAPALM, Shell.VENOM:
			active.append(_new_proj(seat, kind, 0.0, muz, std_v, std_a))
		Shell.DYNAMITE:
			var dv := launch_velocity(angle_deg, clampf(power, 15.0, 100.0)) * 0.44
			active.append(_new_proj(seat, kind, 0.0, muz, dv, Vector2(wind * WIND_ACCEL * 0.25, GRAVITY * 1.15), 0.18))
		Shell.MINE, Shell.SENTRY:
			var mv := std_v * 0.72
			var p := _new_proj(seat, kind, 0.0, muz, mv, Vector2(wind * WIND_ACCEL * 0.4, GRAVITY))
			p.max_bounces = 1 if kind == Shell.MINE else 0
			p.bounce_keep = 0.34
			active.append(p)
		Shell.TESLA:
			var p := _new_proj(seat, kind, 0.0, muz, std_v * 0.92, std_a)
			p.max_bounces = 1
			p.bounce_keep = 0.45
			active.append(p)
		Shell.BANANA:
			var p := _new_proj(seat, kind, 0.0, muz, std_v * 0.95, std_a)
			p.max_bounces = 1
			p.bounce_keep = 0.80
			active.append(p)
		Shell.HOLY:
			var p := _new_proj(seat, kind, 0.0, muz, std_v * 0.90, Vector2(wind * WIND_ACCEL * 0.5, GRAVITY * 1.05))
			p.max_bounces = 1
			p.bounce_keep = 0.36
			active.append(p)
		Shell.SHOTGUN:
			for k in range(2):
				var sa := clampf(angle_deg + (k - 0.5) * 1.1, 0.0, 180.0)
				var sv := Vector2(cos(deg_to_rad(sa)), -sin(deg_to_rad(sa))) * (980.0 + power * 2.2)
				active.append(_new_proj(seat, kind, k * 0.24, c.muzzle(sa), sv, Vector2(0.0, 85.0), 0.08))
		Shell.GATLING:
			for k in range(8):
				var jitter := rng.randf_range(-2.3, 2.3)
				var ga := clampf(angle_deg + jitter, 0.0, 180.0)
				var gv := Vector2(cos(deg_to_rad(ga)), -sin(deg_to_rad(ga))) * (920.0 + power * 1.8 + rng.randf_range(-35.0, 35.0))
				active.append(_new_proj(seat, kind, k * 0.065, c.muzzle(ga), gv, Vector2(0.0, 95.0), 0.07))
		Shell.RAILGUN:
			var rv := dir * 1820.0
			var p := _new_proj(seat, kind, 0.0, muz, rv, Vector2.ZERO, 0.04)
			p.pierce_left = 4
			active.append(p)
		Shell.FLAMER:
			for k in range(8):
				var fa := clampf(angle_deg + rng.randf_range(-4.5, 4.5), 1.0, 179.0)
				var sp := (290.0 + power * 2.7) * rng.randf_range(0.86, 1.12)
				var fv := Vector2(cos(deg_to_rad(fa)), -sin(deg_to_rad(fa))) * sp
				var p := _new_proj(seat, kind, k * 0.055, c.muzzle(fa), fv, Vector2(wind * WIND_ACCEL * 1.5, 195.0), 0.08)
				p.bomblet = true
				active.append(p)
		Shell.BATTER:
			var bv := dir * (820.0 + power * 2.6)
			var p := _new_proj(seat, kind, 0.0, muz, bv, Vector2(0.0, 130.0), 0.07)
			p.angle_hint = angle_deg
			active.append(p)
		Shell.ROVER:
			var rv := std_v * 0.76
			var p := _new_proj(seat, kind, 0.0, muz, rv, std_a)
			p.rove_dir = 1.0 if dir.x >= 0.0 else -1.0
			active.append(p)
		Shell.JUMPPACK:
			_do_jumppack(seat, c, angle_deg, power)
		Shell.AIRSTRIKE:
			var tx := target_x(power, width)
			var sweep := 1.0 if angle_deg <= 90.0 else -1.0
			for k in range(5):
				var bx := tx + (k - 2) * 48.0 * sweep - sweep * 150.0
				var p := _new_proj(seat, kind, 0.08 * k, Vector2(bx, -70.0), Vector2(sweep * 215.0, 360.0), Vector2(wind * WIND_ACCEL * 0.45, GRAVITY), 0.0)
				p.bomblet = true
				active.append(p)
		Shell.CARPET:
			var tx := target_x(power, width)
			var sweep := 1.0 if angle_deg <= 90.0 else -1.0
			for k in range(6):
				var bx := tx + (k - 2.5) * 52.0 * sweep - sweep * 130.0
				var p := _new_proj(seat, kind, 0.075 * k, Vector2(bx, -80.0), Vector2(sweep * 185.0, 340.0), Vector2(wind * WIND_ACCEL * 0.35, GRAVITY), 0.0)
				p.max_bounces = 1
				p.bounce_keep = 0.58
				p.bomblet = true
				active.append(p)
		Shell.BUSTER:
			var tx := target_x(power, width)
			_ev(0.02, Ev.LOCK, -1, -1, Vector2(tx, minf(surface(tx), H * 0.8)))
			var p := _new_proj(seat, kind, 0.14, Vector2(tx, -80.0), Vector2(0.0, 620.0), Vector2(0.0, 120.0), 0.0)
			active.append(p)
		Shell.ORBITAL:
			_do_orbital(seat, target_x(power, width))
		Shell.ANVIL:
			var tx := target_x(power, width)
			var p := _new_proj(seat, kind, 0.10, Vector2(tx, -90.0), Vector2(0.0, 520.0), Vector2(0.0, GRAVITY * 1.25), 0.0)
			p.max_bounces = 4
			active.append(p)
		Shell.METEORS:
			var slant := (1.0 if angle_deg <= 90.0 else -1.0) * 140.0 + wind * 8.0
			var count := 8
			var span := (width - 140.0) / float(count)
			var slots: Array[int] = []
			for k in range(count):
				slots.append(k)
			for k in range(count - 1, 0, -1):
				var j := rng.randi_range(0, k)
				var tmp := slots[k]
				slots[k] = slots[j]
				slots[j] = tmp
			for k in range(count):
				var mx := 70.0 + (slots[k] + rng.randf_range(0.15, 0.85)) * span
				if k == 0 and absf(mx - c.x) < 75.0:
					mx = clampf(mx + (130.0 if mx < width * 0.5 else -130.0), 60.0, width - 60.0)
				var p := _new_proj(seat, kind, 0.12 * k, Vector2(mx - slant * 0.35, -90.0 - rng.randf_range(0.0, 60.0)), Vector2(slant, rng.randf_range(400.0, 520.0)), Vector2(wind * WIND_ACCEL * 0.3, GRAVITY * 0.9), 0.0)
				p.bomblet = true
				active.append(p)
		Shell.TELEPORT:
			_do_teleport(seat, c, target_x(power, width))
		Shell.GIRDER:
			_do_girder(seat, target_x(power, width), angle_deg)

func _resolve_shots(shots: Array, is_volley: bool) -> Dictionary:
	_events = []
	_segs = []
	_stats = {"damage": {}, "kills": {}, "self": 0}
	_next_proj_id = 0
	_before = top.duplicate()
	_taken.clear()
	_leaping_until.clear()
	var active: Array[Proj] = []
	var fired_list: Array = []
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
		if not is_target_weapon(kind):
			c.angle = angle_deg
			c.power = power
		if first_seat < 0:
			first_seat = seat
			first_kind = kind
			first_angle = angle_deg
			first_power = power
		_spawn_weapon(active, seat, c, angle_deg, power, kind)
		fired_list.append([seat, angle_deg, power, kind])
	if fired_list.is_empty():
		return {}

	# Proximity check at turn resolution start (in case someone drove onto an armed mine).
	_check_mine_proximity(0.03, first_seat)

	var now := 0.0
	var guard := 0
	var max_guard := 360 * maxi(1, fired_list.size())
	while not active.is_empty() and guard < max_guard:
		guard += 1
		var best: Proj = null
		var best_hit := {}
		for p in active:
			var h: Dictionary
			if p.resting:
				h = {"hit": Hit.END, "t": p.rest_end, "pos": p.p0, "seat": -1}
			elif p.roving:
				var stop := minf(p.t0 + 0.09, p.rove_end)
				h = {"hit": Hit.END, "t": stop, "pos": p.pos(stop), "seat": -1}
			elif p.digging:
				var stop := minf(p.next_dig, p.dig_end)
				h = {"hit": Hit.END, "t": stop, "pos": p.pos(stop), "seat": -1}
			else:
				var stop_apex := (p.kind == Shell.CLUSTER and not p.bomblet) or (p.kind == Shell.FALCON and p.target_seat < 0)
				# Only the earliest contact counts: look no further than it.
				var end_t := minf(p.steer_at, float(best_hit.t)) if best != null else p.steer_at
				h = trace(p, maxf(now, p.t0), p.shooter, stop_apex, end_t)
			if best == null or float(h.t) < float(best_hit.t):
				best = p
				best_hit = h
		now = float(best_hit.t)
		var at: Vector2 = best_hit.pos
		var hit: int = best_hit.hit

		if best.resting:
			_seg(best, now)
			active.erase(best)
			_blast(now, at, best.kind, best.shooter, false)
			continue

		if best.roving:
			_step_rover(active, best, now, at)
			continue

		if best.digging:
			var r := DIG_R if best.kind != Shell.BUSTER else 24.0
			cut(at, r)
			_ev(now, Ev.DIG, best.id, -1, at, r)
			var buster_hit := false
			if best.kind == Shell.BUSTER:
				for oc in cannons:
					if oc.alive and absf(oc.x - at.x) < 52.0 and at.y >= oc.center().y - 8.0:
						buster_hit = true
						break
			if now >= best.dig_end - 0.0001 or buster_hit or at.y >= BEDROCK - 6.0:
				_seg(best, now)
				active.erase(best)
				_blast(now, at, best.kind, best.shooter, false)
			else:
				best.next_dig = now + DIG_EVERY
			continue

		# Mid-flight homing guidance step.
		if hit == Hit.END and best.steer_at < INF and absf(now - best.steer_at) < 0.001:
			_step_homer(best, now, at)
			continue

		match hit:
			Hit.OUT, Hit.END:
				_seg(best, now)
				active.erase(best)
				_ev(now, Ev.FIZZLE, best.id, -1, at)
			Hit.APEX:
				_seg(best, now)
				if best.kind == Shell.FALCON:
					var foe := _nearest_foe(at, best.shooter)
					if foe != null:
						best.target_seat = foe.seat
						_ev(now, Ev.LOCK, foe.seat, best.id, foe.center())
						var aim_d := (foe.center() - at).normalized()
						best.t0 = now
						best.p0 = at
						best.v0 = aim_d * 650.0
						best.a = Vector2(0.0, 95.0)
					else:
						best.target_seat = 999
						best.t0 = now
						best.p0 = at
						best.v0 = Vector2(best.vel(now).x, 380.0)
				else:
					active.erase(best)
					_ev(now, Ev.SPLIT, best.id, -1, at)
					var v := best.vel(now)
					for k in range(BOMBLETS):
						var spread := (k - (BOMBLETS - 1) * 0.5) * BOMBLET_SPREAD
						var b := _new_proj(best.shooter, Shell.CLUSTER, now, at, Vector2(v.x + spread, -60.0 + absf(spread) * 0.25), best.a, 0.1)
						b.bomblet = true
						active.append(b)
			Hit.CANNON, Hit.TERRAIN:
				if hit == Hit.CANNON:
					_ev(now, Ev.DIRECT, int(best_hit.seat), best.id, at)
				_on_impact(active, best, now, at, hit, int(best_hit.seat))

	var dur := now
	dur = _tick_props_end_of_shot(_last_event(dur), first_seat)
	dur = _finish_events(_last_event(dur), first_seat)
	var dealt := 0
	for s: int in _stats.damage:
		if s != first_seat or is_volley:
			dealt += int(_stats.damage[s])
	var cans: Array = []
	for k in cannons:
		cans.append(k.row())
	var out := {
		"seat": first_seat, "shell": first_kind, "angle": first_angle, "power": first_power, "wind": wind,
		"segs": _segs, "events": _events, "duration": dur, "cannons": cans, "props": prop_rows(),
		"dealt": dealt, "kills": (_stats.kills as Dictionary).keys().size(), "self": int(_stats.self),
	}
	if is_volley:
		out["volley"] = fired_list
	return out

func _last_event(t: float) -> float:
	for e: Array in _events:
		t = maxf(t, float(e[0]))
	return t

## Puts the events in playing order. Peers cut and build in that order, and
## cuts don't commute: when a delayed blast (a mine's fuse, venom's later
## waves) was resolved here before an earlier one, the ground is redone in
## playing order, so host and peers end with the same columns. Then whoever
## stands on changed ground settles. Returns the shot's length.
func _finish_events(dur: float, shooter: int) -> float:
	const GROUND := [Ev.BOOM, Ev.DIG, Ev.BUILD]
	var in_order := true
	var last := -1.0
	for i in range(_events.size()):
		var e: Array = _events[i]
		if int(e[1]) in GROUND:
			in_order = in_order and float(e[0]) >= last
			last = float(e[0])
	_sort_events()
	if not in_order:
		top = _before.duplicate()
		for e: Array in _events:
			if int(e[1]) == Ev.BUILD:
				raise_girder(e[4], float(e[5]), float(e[6]))
			elif int(e[1]) in GROUND:
				cut(e[4], float(e[5]))
	var n := _events.size()
	_leaping_until.clear()
	_settle_cannons(dur, shooter)
	for c in cannons:
		var ny := rest_y(c.x)
		if ny < c.y - 0.5:
			_lift(dur, c, ny)
	_settle_props(dur)
	if _events.size() > n:
		_sort_events()
		dur = _last_event(dur)
	for e: Array in _events:
		if int(e[1]) == Ev.LEAP:
			dur = maxf(dur, float(e[6]))
	return dur

## Sorted by time; events at the same moment keep their order (sort_custom
## alone would shuffle them).
func _sort_events() -> void:
	var keyed: Array = []
	for i in range(_events.size()):
		keyed.append([float(_events[i][0]), i])
	keyed.sort()
	var out: Array = []
	for k: Array in keyed:
		out.append(_events[int(k[1])])
	_events = out

## The ground rose under a cannon: it rides up on it.
func _lift(t: float, c: Cannon, ny: float) -> void:
	var old := Vector2(c.x, c.y)
	c.y = ny
	_ev(t, Ev.LEAP, c.seat, int(round(ny * 10.0)), old, c.x, t + 0.15)

func _on_impact(active: Array[Proj], best: Proj, now: float, at: Vector2, hit: int, hit_seat: int) -> void:
	# Railgun pierces thin dirt ridges before detonating.
	if best.kind == Shell.RAILGUN and hit == Hit.TERRAIN and best.pierce_left > 0:
		var dir := best.vel(now).normalized()
		var ahead := at + dir * 24.0
		if not solid(ahead) or best.pierce_left >= 3:
			_seg(best, now)
			cut(at, 11.0)
			_ev(now, Ev.DIG, best.id, -1, at, 11.0)
			best.pierce_left -= 1
			best.t0 = now + 0.004
			best.p0 = at + dir * 10.0
			if not solid(best.p0) or best.pierce_left > 0:
				return

	# Diggers and Bunker Busters bore through terrain.
	if (best.kind == Shell.DIGGER or best.kind == Shell.BUSTER) and hit == Hit.TERRAIN:
		_seg(best, now)
		var dir := Vector2(0.0, 1.0) if best.kind == Shell.BUSTER else (best.vel(now).normalized() + Vector2(0, 0.55)).normalized()
		best.t0 = now
		best.p0 = at
		best.v0 = dir * (DIG_SPEED if best.kind == Shell.DIGGER else 360.0)
		best.a = Vector2.ZERO
		best.digging = true
		best.dig_end = now + (DIG_TIME if best.kind == Shell.DIGGER else 0.48)
		best.next_dig = now
		return

	# Concrete Donkey / Anvil slams vertically down to bedrock!
	if best.kind == Shell.ANVIL:
		_seg(best, now)
		_blast(now, at, Shell.ANVIL, best.shooter, false)
		if best.bounces < best.max_bounces and at.y < BEDROCK - 16.0:
			best.bounces += 1
			best.t0 = now
			best.p0 = Vector2(at.x, minf(at.y, surface(at.x)) - 4.0)
			best.v0 = Vector2(0.0, -310.0)
			best.a = Vector2(0.0, GRAVITY * 1.45)
			_ev(now, Ev.BOUNCE, best.id, best.bounces, at, 310.0)
		else:
			active.erase(best)
		return

	# Rover (Sheep) lands on terrain and starts running/hopping along the hills.
	if best.kind == Shell.ROVER and hit == Hit.TERRAIN:
		_seg(best, now)
		best.roving = true
		best.rove_end = now + 1.65
		var sy := minf(at.y, surface(at.x)) - 5.0
		best.t0 = now
		best.p0 = Vector2(at.x, sy)
		var nx := clampf(at.x + best.rove_dir * 19.0, 32.0, width - 32.0)
		var ny := surface(nx) - 5.0
		best.v0 = (Vector2(nx, ny) - best.p0) / 0.09 - Vector2(0.0, 220.0) * 0.045
		best.a = Vector2(0.0, 220.0)
		_ev(now, Ev.BOUNCE, best.id, 1, at, 180.0)
		return

	# Generic terrain bouncing (Skipper, Banana first hop, Carpet, Tesla, Halo, Mine).
	if hit == Hit.TERRAIN and best.bounces < best.max_bounces:
		var v := best.vel(now)
		var nrm := normal_at(at.x)
		var out := v.bounce(nrm) * best.bounce_keep
		if out.length() >= 75.0:
			_seg(best, now)
			best.bounces += 1
			best.t0 = now
			best.p0 = at + nrm * 1.8
			best.v0 = out
			_ev(now, Ev.BOUNCE, best.id, best.bounces, at, out.length())
			return

	# Dynamite & Halo settle briefly on a fuse/chord before blowing.
	if best.kind in [Shell.DYNAMITE, Shell.HOLY] and not best.resting:
		_seg(best, now)
		var rest_pos := Vector2(at.x, minf(at.y, surface(at.x)) - 3.0)
		var fuse := 0.72 if best.kind == Shell.DYNAMITE else 0.86
		best.resting = true
		best.t0 = now
		best.p0 = rest_pos
		best.v0 = Vector2.ZERO
		best.a = Vector2.ZERO
		best.rest_end = now + fuse
		if best.kind == Shell.HOLY:
			_ev(now, Ev.CHORD, best.shooter, -1, rest_pos, fuse)
		else:
			_ev(now, Ev.LOCK, -1, best.id, rest_pos, fuse)
		return

	# Mine & Sentry deploy persistent battlefield props.
	if best.kind in [Shell.MINE, Shell.SENTRY]:
		_seg(best, now)
		active.erase(best)
		_deploy_prop(now, at, PropKind.MINE if best.kind == Shell.MINE else PropKind.SENTRY, best.shooter)
		return

	# Splitting impact bombs: Cluster (FRAG), Banana, Napalm, Venom.
	if best.kind == Shell.FRAG and not best.bomblet:
		_seg(best, now)
		active.erase(best)
		_blast(now, at, Shell.FRAG, best.shooter, false)
		_ev(now, Ev.SPLIT, best.id, -1, at)
		var nrm := normal_at(at.x)
		for k in range(5):
			var ang := nrm.angle() + (k - 2) * 0.30
			var sp := 230.0 + (k % 2) * 35.0
			var b := _new_proj(best.shooter, Shell.FRAG, now, at + nrm * 4.0, Vector2.from_angle(ang) * sp, accel(), 0.08)
			b.bomblet = true
			active.append(b)
		return

	if best.kind == Shell.BANANA and not best.bomblet:
		_seg(best, now)
		active.erase(best)
		_blast(now, at, Shell.BANANA, best.shooter, false)
		_ev(now, Ev.SPLIT, best.id, -1, at)
		var nrm := normal_at(at.x)
		for k in range(5):
			var ang := -PI * 0.5 + (k - 2) * 0.33
			var sp := 285.0 + absf(k - 2) * 24.0
			var b := _new_proj(best.shooter, Shell.BANANA, now, at + nrm * 4.0, Vector2.from_angle(ang) * sp, accel(), 0.08)
			b.bomblet = true
			b.max_bounces = 1
			b.bounce_keep = 0.72
			active.append(b)
		return

	if best.kind == Shell.NAPALM and not best.bomblet:
		_seg(best, now)
		active.erase(best)
		_blast(now, at, Shell.NAPALM, best.shooter, false)
		_ev(now, Ev.SPLIT, best.id, -1, at)
		var nrm := normal_at(at.x)
		for k in range(6):
			var spread := (k - 2.5) * 46.0 + wind * 5.0
			var b := _new_proj(best.shooter, Shell.NAPALM, now, at + nrm * 3.0, Vector2(spread, -145.0 - (k % 2) * 35.0), Vector2(wind * WIND_ACCEL * 1.2, GRAVITY * 0.9), 0.06)
			b.bomblet = true
			b.max_bounces = 1
			b.bounce_keep = 0.42
			active.append(b)
		return

	if best.kind == Shell.VENOM and not best.bomblet:
		_seg(best, now)
		active.erase(best)
		_do_venom(now, at, best.shooter)
		return

	if best.kind == Shell.TESLA:
		_seg(best, now)
		active.erase(best)
		_blast(now, at, Shell.TESLA, best.shooter, false)
		_do_tesla_chain(now + 0.04, at, best.shooter)
		return

	if best.kind == Shell.BATTER:
		_seg(best, now)
		active.erase(best)
		_blast(now, at, Shell.BATTER, best.shooter, false)
		_do_batter_knockback(now, at, best.shooter, best.angle_hint, hit_seat)
		return

	_seg(best, now)
	active.erase(best)
	var early := best.kind == Shell.CLUSTER and not best.bomblet
	_blast(now, at, best.kind, best.shooter, early)

func _nearest_foe(at: Vector2, shooter: int) -> Cannon:
	var best: Cannon = null
	var best_d := INF
	for c in cannons:
		if c.alive and c.seat != shooter:
			var d := at.distance_to(c.center())
			if d < best_d:
				best_d = d
				best = c
	return best

func _step_homer(p: Proj, now: float, at: Vector2) -> void:
	_seg(p, now)
	var cur_v := p.vel(now)
	if p.target_seat < 0:
		var foe := _nearest_foe(at, p.shooter)
		if foe != null and at.distance_to(foe.center()) < 900.0:
			p.target_seat = foe.seat
			_ev(now, Ev.LOCK, foe.seat, p.id, foe.center())
		else:
			p.target_seat = 999
	var tc := cannon(p.target_seat)
	if tc != null and tc.alive and now < p.steer_end:
		var want := (tc.center() - at).normalized()
		var cur_dir := cur_v.normalized() if cur_v.length() > 1.0 else want
		var diff := cur_dir.angle_to(want)
		var turn_max := 0.28  # rad per 0.10 s guidance tick
		var next_dir := cur_dir.rotated(clampf(diff, -turn_max, turn_max))
		var sp := clampf(cur_v.length() * 1.03, 380.0, 760.0)
		p.t0 = now
		p.p0 = at
		p.v0 = next_dir * sp
		p.a = Vector2(wind * WIND_ACCEL * 0.25, GRAVITY * 0.35)
		p.steer_at = now + 0.10
	else:
		p.t0 = now
		p.p0 = at
		p.v0 = cur_v
		p.a = accel()
		p.steer_at = INF

func _step_rover(active: Array[Proj], p: Proj, now: float, at: Vector2) -> void:
	_seg(p, now)
	for oc in cannons:
		if oc.alive and (oc.seat != p.shooter or now > p.safe_until + 0.25):
			if at.distance_to(oc.center()) <= HIT_R + 14.0:
				active.erase(p)
				_blast(now, at, Shell.ROVER, p.shooter, false)
				return
	if now >= p.rove_end - 0.001 or at.x <= 36.0 or at.x >= width - 36.0 or (tide < NO_TIDE and at.y >= tide - 2.0):
		active.erase(p)
		_blast(now, at, Shell.ROVER, p.shooter, false)
		return
	var step_x := 20.0
	var nx := clampf(at.x + p.rove_dir * step_x, 34.0, width - 34.0)
	var cur_sy := surface(at.x)
	var next_sy := surface(nx)
	if cur_sy - next_sy > step_x * 2.3:
		# Steep cliff wall: blow right against it!
		active.erase(p)
		_blast(now, Vector2(at.x, cur_sy - 4.0), Shell.ROVER, p.shooter, false)
		return
	var dt := 0.09
	var g := 320.0
	var p_start := Vector2(at.x, cur_sy - 5.0)
	var p_end := Vector2(nx, next_sy - 5.0)
	p.t0 = now
	p.p0 = p_start
	p.v0 = (p_end - p_start) / dt - Vector2(0.0, g) * (0.5 * dt)
	p.a = Vector2(0.0, g)

func _do_venom(now: float, at: Vector2, shooter: int) -> void:
	_ev(now, Ev.GAS, shooter, -1, at, 62.0, 1.3)
	# Corrosive acid eats narrow vertical pits downward in 3 bubbling ticks.
	for wave in range(3):
		var t_w := now + wave * 0.18
		for k in range(-2, 3):
			var px := clampf(at.x + k * 14.0, 20.0, width - 20.0)
			var py := minf(BEDROCK - 4.0, surface(px) + 4.0)
			var r := 13.0 if k == 0 else 10.0
			cut(Vector2(px, py), r)
			_ev(t_w, Ev.DIG, -1, 2, Vector2(px, py), r)
		for c in cannons:
			if c.alive and c.center().distance_to(at) <= 68.0:
				_hurt(t_w + 0.02, c, int(round(14.0 * heat)), shooter, at)
		_settle_cannons(t_w + 0.03, shooter)
		_settle_props(t_w + 0.03)

func _do_tesla_chain(now: float, origin: Vector2, shooter: int) -> void:
	var hit_set := {}
	var frontier: Array = [[-1, origin, 30.0]]
	var hop := 0
	while not frontier.is_empty() and hop < 3:
		var next_f: Array = []
		for node: Array in frontier:
			var from_seat := int(node[0])
			var from_pos: Vector2 = node[1]
			var base_dmg := float(node[2])
			var reach := 165.0 if hop == 0 else 185.0
			for c in cannons:
				if not c.alive or hit_set.has(c.seat):
					continue
				if hop == 0 and c.seat == shooter and from_pos.distance_to(c.center()) > 75.0:
					continue
				if from_pos.distance_to(c.center()) <= reach:
					hit_set[c.seat] = true
					var tz := now + hop * 0.09
					_ev(tz, Ev.ZAP, shooter, c.seat, from_pos, c.center().x, c.center().y)
					_hurt(tz + 0.01, c, int(round(base_dmg * heat)), shooter, c.center())
					next_f.append([c.seat, c.center(), base_dmg * 0.72])
		frontier = next_f
		hop += 1

func _do_batter_knockback(now: float, at: Vector2, shooter: int, angle_hint: float, direct_seat: int) -> void:
	var reach := 58.0
	for c in cannons:
		if not c.alive:
			continue
		var d := at.distance_to(c.center())
		if d > reach and c.seat != direct_seat:
			continue
		if c.seat == shooter and d > 26.0:
			continue
		var k := 1.0 if c.seat == direct_seat else clampf(1.0 - d / (reach * 1.15), 0.4, 1.0)
		var dir_x := 1.0 if c.x > at.x + 2.0 else (-1.0 if c.x < at.x - 2.0 else (1.0 if cos(deg_to_rad(angle_hint)) >= 0.0 else -1.0))
		var vel := Vector2(dir_x * (240.0 + 200.0 * k), -(245.0 + 175.0 * k))
		_arc_cannon(now + 0.03, c, vel, GRAVITY * 1.12, shooter, true)

func _do_jumppack(seat: int, c: Cannon, angle_deg: float, power: float) -> void:
	for o in cannons:
		if o.alive and o.seat != seat and o.center().distance_to(c.center()) < 48.0:
			_hurt(0.03, o, int(round(18.0 * heat)), seat, c.center())
	var vel := launch_velocity(angle_deg, clampf(power, 18.0, 100.0)) * 0.76
	_arc_cannon(0.02, c, vel, GRAVITY * 0.95, seat, false, wind * WIND_ACCEL * 0.35)

func _arc_cannon(t0: float, c: Cannon, vel0: Vector2, grav: float, by: int, deal_fall: bool, ax := 0.0) -> void:
	var p := Vector2(c.x, c.y - 6.0)
	var v := vel0
	var dt := 0.0
	var step := 0.016
	while dt < 2.6:
		dt += step
		v += Vector2(ax, grav) * step
		p += v * step
		if p.x < 40.0:
			p.x = 40.0
			v.x = absf(v.x) * 0.42
		elif p.x > width - 40.0:
			p.x = width - 40.0
			v.x = -absf(v.x) * 0.42
		if dt > 0.14 and p.y >= rest_y(p.x):
			break
	var nx := clampf(p.x, 40.0, width - 40.0)
	for o in cannons:
		if o != c and o.alive and absf(nx - o.x) < FOOT * 1.5:
			nx = clampf(nx + (FOOT * 1.6 if nx >= o.x else -FOOT * 1.6), 40.0, width - 40.0)
	var ny := rest_y(nx)
	var old_pos := Vector2(c.x, c.y)
	var t1 := t0 + maxf(0.18, dt)
	_ev(t0, Ev.LEAP, c.seat, int(round(ny * 10.0)), old_pos, nx, t1)
	c.x = nx
	c.y = ny
	_leaping_until[c.seat] = t1
	if deal_fall and c.alive and ny - old_pos.y > FALL_FREE:
		_hurt(t1, c, int(round((ny - old_pos.y - FALL_FREE) * FALL_DMG * 0.85)), by, Vector2(nx, ny), true)
	if tide < NO_TIDE and c.alive and ny > tide - 2.0:
		c.alive = false
		c.hp = 0
		_ev(t1 + 0.04, Ev.DEATH, c.seat, by, c.center())
		if c.seat != by:
			_stats.kills[c.seat] = true
	_check_mine_proximity(t1 + 0.04, by)

func _do_orbital(shooter: int, tx: float) -> void:
	var top_y := minf(surface(tx), H * 0.75)
	var bot_y := minf(BEDROCK - 4.0, top_y + ORBITAL_DEPTH)
	_ev(0.02, Ev.LOCK, -1, -1, Vector2(tx, top_y))
	_ev(0.28, Ev.BEAM, shooter, -1, Vector2(tx, top_y), bot_y, 0.55)
	var steps := 6
	for k in range(steps):
		var cy := lerpf(top_y + 6.0, bot_y, float(k) / float(steps - 1))
		var r := 25.0 * (1.0 + (heat - 1.0) * 0.4)
		var t_k := 0.30 + k * 0.045
		cut(Vector2(tx, cy), r)
		if k == steps - 1:
			_ev(t_k, Ev.BOOM, Shell.ORBITAL, 0, Vector2(tx, cy), r)
		else:
			_ev(t_k, Ev.DIG, -1, 3, Vector2(tx, cy), r)
	for c in cannons:
		if not c.alive:
			continue
		var dx := absf(c.x - tx)
		if dx < 42.0 and c.center().y <= bot_y + 34.0:
			var dmg := int(round(float(BLAST[Shell.ORBITAL][1]) * heat * (1.0 - dx / 48.0 * 0.55)))
			_hurt(0.36, c, dmg, shooter, Vector2(tx, c.center().y))
	_settle_cannons(0.56, shooter)
	_settle_props(0.56)

func _do_teleport(seat: int, c: Cannon, tx: float) -> void:
	var nx := clampf(tx, 42.0, width - 42.0)
	for o in cannons:
		if o != c and o.alive and absf(nx - o.x) < FOOT * 1.8:
			nx = clampf(nx + (FOOT * 2.0 if nx >= o.x else -FOOT * 2.0), 42.0, width - 42.0)
	var ny := rest_y(nx)
	var from_p := Vector2(c.x, c.y)
	c.x = nx
	c.y = ny
	_ev(0.20, Ev.BLINK, seat, int(round(ny * 10.0)), from_p, nx, 0.0)
	if tide < NO_TIDE and c.alive and ny > tide - 2.0:
		c.alive = false
		c.hp = 0
		_ev(0.28, Ev.DEATH, seat, seat, c.center())
	_check_mine_proximity(0.26, seat)

func _do_girder(shooter: int, tx: float, angle_deg: float) -> void:
	var tilt := clampf((90.0 - angle_deg) * 0.42, -32.0, 32.0)
	var sy := minf(surface(tx), BEDROCK - 20.0)
	var at := Vector2(tx, sy - 16.0)
	raise_girder(at, tilt, GIRDER_HALF)
	_ev(0.14, Ev.BUILD, shooter, -1, at, tilt, GIRDER_HALF)
	# Lift any cannon or prop standing on the raised columns cleanly onto the girder top.
	for c in cannons:
		var ny := rest_y(c.x)
		if ny < c.y - 0.5:
			_lift(0.15, c, ny)
	_settle_props(0.16)

func _deploy_prop(t: float, at: Vector2, kind: int, owner: int) -> void:
	var px := clampf(at.x, 36.0, width - 36.0)
	var py := surface(px)
	if tide < NO_TIDE and py > tide - 2.0:
		_ev(t, Ev.FIZZLE, -1, -1, Vector2(px, py))
		return
	var pr := FieldProp.new()
	pr.id = _next_prop_id
	_next_prop_id += 1
	pr.kind = kind as PropKind
	pr.owner = owner
	pr.x = px
	pr.y = py
	pr.ttl = 6 if kind == PropKind.MINE else 4
	props.append(pr)
	_ev(t, Ev.PROP_ADD, pr.id, pr.kind, Vector2(px, py), float(owner), float(pr.ttl))
	if kind == PropKind.MINE:
		for c in cannons:
			if c.alive and c.seat != owner and c.center().distance_to(Vector2(px, py)) <= MINE_TRIGGER_R + 6.0:
				_trigger_mine(t + 0.32, pr)
				return

func _check_mine_proximity(t: float, _actor: int) -> void:
	var to_blow: Array[FieldProp] = []
	for pr in props:
		if pr.kind != PropKind.MINE:
			continue
		for c in cannons:
			if c.alive and c.center().distance_to(Vector2(pr.x, pr.y)) <= MINE_TRIGGER_R:
				to_blow.append(pr)
				break
	for pr in to_blow:
		if props.has(pr):
			_trigger_mine(t, pr)

func _trigger_mine(t: float, pr: FieldProp) -> void:
	if not props.has(pr):
		return
	props.erase(pr)
	var p := Vector2(pr.x, pr.y)
	_ev(t, Ev.LOCK, -1, pr.id, p)
	_ev(t + 0.08, Ev.PROP_DEL, pr.id, pr.kind, p)
	_blast(t + 0.08, p, Shell.MINE, pr.owner, false)

func _settle_props(t: float) -> void:
	var keep: Array[FieldProp] = []
	for pr in props:
		pr.y = surface(pr.x)
		if (tide < NO_TIDE and pr.y > tide - 2.0) or pr.y >= BEDROCK + 2.0:
			_ev(t, Ev.PROP_DEL, pr.id, pr.kind, Vector2(pr.x, pr.y))
		else:
			keep.append(pr)
	props = keep

func _has_los(a: Vector2, b: Vector2) -> bool:
	var dist := a.distance_to(b)
	var steps := maxi(2, int(dist / 10.0))
	for k in range(1, steps):
		var q := a.lerp(b, float(k) / float(steps))
		if solid(q):
			return false
	return true

func _tick_props_end_of_shot(t_end: float, active_shooter: int) -> float:
	var t := t_end
	var expired: Array[FieldProp] = []
	for pr in props:
		if pr.kind == PropKind.SENTRY:
			var owner_c := cannon(pr.owner)
			if owner_c == null or not owner_c.alive:
				expired.append(pr)
				continue
			var origin := Vector2(pr.x, pr.y - 12.0)
			var best_t: Cannon = null
			var best_d := SENTRY_RANGE
			for c in cannons:
				if c.alive and c.seat != pr.owner:
					var d := origin.distance_to(c.center())
					if d < best_d and _has_los(origin, c.center() + Vector2(0, -4.0)):
						best_d = d
						best_t = c
			if best_t != null:
				t += 0.22
				var hit_p := best_t.center()
				_ev(t, Ev.TRACER, pr.owner, best_t.seat, origin, hit_p.x, hit_p.y)
				_blast(t + 0.04, hit_p, Shell.SENTRY, pr.owner, false)
				pr.ttl -= 1
			elif active_shooter == pr.owner:
				pr.ttl -= 1
			if pr.ttl <= 0:
				expired.append(pr)
		elif pr.kind == PropKind.MINE and active_shooter == pr.owner:
			pr.ttl -= 1
			if pr.ttl <= 0:
				expired.append(pr)
	for pr in expired:
		if props.has(pr):
			props.erase(pr)
			_ev(t + 0.05, Ev.PROP_DEL, pr.id, pr.kind, Vector2(pr.x, pr.y))
	return t

## A blast: the cut, blast damage, chain-detonating nearby mines, then the ground settles.
func _blast(t: float, at: Vector2, kind: int, shooter: int, early: bool) -> void:
	var spec: Array = CLUSTER_EARLY if early else BLAST.get(kind, [32.0, 35.0])
	var r: float = float(spec[0]) * (1.0 + (heat - 1.0) * HEAT_RADIUS)
	var maxd: float = float(spec[1])
	if r > 0.5:
		cut(at, r)
		_ev(t, Ev.BOOM, kind, 1 if early else 0, at, r)
	if maxd > 0.1:
		for c in cannons:
			if not c.alive:
				continue
			var reach := r + HIT_R
			var d := at.distance_to(c.center())
			if d >= reach:
				continue
			var dmg := int(round(maxd * heat * (clampf(1.0 - d / reach, 0.0, 1.0) * 0.85 + 0.15)))
			_hurt(t + 0.02, c, dmg, shooter, at)
	_settle_cannons(t, shooter)
	_settle_props(t + 0.02)
	# Sympathetic detonation of nearby mines or destruction of sentries caught in the blast!
	var hit_props: Array[FieldProp] = []
	for pr in props:
		if at.distance_to(Vector2(pr.x, pr.y)) <= r + 18.0:
			hit_props.append(pr)
	for pr in hit_props:
		if not props.has(pr):
			continue
		if pr.kind == PropKind.MINE:
			_trigger_mine(t + 0.10, pr)
		else:
			props.erase(pr)
			_ev(t + 0.06, Ev.PROP_DEL, pr.id, pr.kind, Vector2(pr.x, pr.y))

func _settle_cannons(t: float, shooter: int) -> void:
	for c in cannons:
		if float(_leaping_until.get(c.seat, -1.0)) > t + 0.01:
			continue
		var ny := rest_y(c.x)
		if ny > c.y + 0.5:
			var drop := ny - c.y
			var t0 := t + SETTLE_DELAY
			var t1 := t0 + sqrt(2.0 * drop / FALL_G)
			_ev(t0, Ev.FALL, c.seat, -1, Vector2(c.x, c.y), ny, t1)
			c.y = ny
			if c.alive and drop > FALL_FREE:
				_hurt(t1, c, int(round((drop - FALL_FREE) * FALL_DMG)), shooter, Vector2(c.x, ny), true)
			if tide < NO_TIDE and c.alive and ny > tide - 2.0:
				c.alive = false
				c.hp = 0
				_ev(t1 + 0.04, Ev.DEATH, c.seat, shooter, c.center())
				if c.seat != shooter:
					_stats.kills[c.seat] = true

func _hurt(t: float, c: Cannon, dmg: int, by: int, at: Vector2, fall := false) -> void:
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

## A peer's copy: what one event of a shot record changes (the ground, the
## cannons, the mines and sentries). The view plays the rest.
func apply_event(e: Array) -> void:
	var pos: Vector2 = e[4]
	var c := cannon(int(e[2]))
	match int(e[1]):
		Ev.BOOM, Ev.DIG:
			cut(pos, float(e[5]))
			_props_on_ground()
		Ev.BUILD:
			raise_girder(pos, float(e[5]), float(e[6]))
			_props_on_ground()
		Ev.DAMAGE:
			if c != null:
				c.hp = maxi(0, c.hp - int(e[5]))
		Ev.FALL:
			if c != null:
				c.y = float(e[5])
		Ev.LEAP, Ev.BLINK:
			if c != null:
				c.x = float(e[5])
				c.y = int(e[3]) / 10.0
		Ev.DEATH:
			if c != null:
				c.alive = false
				c.hp = 0
		Ev.PROP_ADD:
			var pr := FieldProp.new()
			pr.id = int(e[2])
			pr.kind = int(e[3]) as PropKind
			pr.owner = int(e[5])
			pr.x = pos.x
			pr.y = pos.y
			pr.ttl = int(e[6])
			props.append(pr)
		Ev.PROP_DEL:
			for pr in props:
				if pr.id == int(e[2]):
					props.erase(pr)
					break

func _props_on_ground() -> void:
	for pr in props:
		pr.y = surface(pr.x)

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
	props = props.filter(func(pr: FieldProp) -> bool: return pr.y <= tide - 2.0)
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
		c.ammo = PackedInt32Array(AMMO)
		if r.size() >= 6 and r[5] is PackedInt32Array:
			var src := r[5] as PackedInt32Array
			for k in range(mini(c.ammo.size(), src.size())):
				c.ammo[k] = src[k]
		elif r.size() >= 8:
			c.ammo[1] = int(r[5])
			c.ammo[2] = int(r[6])
			c.ammo[3] = int(r[7])
		cannons.append(c)

func prop_rows() -> Array:
	var out: Array = []
	for pr in props:
		out.append(pr.row())
	return out

func load_props(rows: Array) -> void:
	props.clear()
	var max_id := 0
	for r: Array in rows:
		if r.size() < 6:
			continue
		var pr := FieldProp.new()
		pr.id = int(r[0])
		pr.kind = int(r[1]) as PropKind
		pr.owner = int(r[2])
		pr.x = float(r[3])
		pr.y = float(r[4])
		pr.ttl = int(r[5])
		max_id = maxi(max_id, pr.id)
		props.append(pr)
	_next_prop_id = max_id + 1

func clone() -> ArcSim:
	var s := ArcSim.new()
	s.width = width
	s.top = top.duplicate()
	s.wind = wind
	s.tide = tide
	s.heat = heat
	s.load_rows(cannon_rows())
	s.load_props(prop_rows())
	return s
