class_name FeudSim
extends RefCounted
## Feudline's rules: a fixed-step simulation without nodes, the same for a match on screen, a
## headless bot match and (later) a host. Sides give orders through the order_* functions, train()
## and set_rally(); step() advances DT seconds and fills `events` for the view.

const D = preload("res://scripts/feud/feud_data.gd")
const DT := 0.1

enum Ev { FALL, VOLLEY, CLASH, CHARGE, BUILT, PLACED, WRECK, FIELD, BURNT, TRAINED, SPOILS, COLLECT, SHOT, OVER, RAISE, BLOW, CRAFT, BELL, WILD, RANK }
enum Do { IDLE, MOVE, FIGHT, ATTACK, BUILD, HELP, COLLECT, BLOW, SHELTER }

class Realm:
	var id := 0
	var iron := D.START_IRON
	var food := D.START_FOOD
	var bonus := 1.0         # times what land and mines give (only a hard bot has more than 1)
	var iron_in := 0.0       # a second, now
	var food_in := 0.0
	var trade := 0           # what the markets do now: 1 sell iron, -1 sell food
	var iron_out := 0.0      # what work is taking
	var food_out := 0.0
	var iron_want := 0.0     # what work would take with full stores
	var food_want := 0.0
	var upkeep := 0.0
	var spoils_in := 0.0     # a second, smoothed
	var spoils_now := 0.0
	var craft := [0, 0, 0]   # the smith's levels: blades, arrows, mail
	var hungry := false
	var lost := false
	var stats := {"mined": 0.0, "spoils": 0.0, "lost": 0.0, "killed": 0.0, "trained": 0, "burnt": 0, "fields": 0}

class Company:
	var id := 0
	var side := 0
	var type := 0
	var pos := Vector2.ZERO
	var dir := Vector2.RIGHT
	var hp := 0.0
	var hp_max := 0.0
	var men := 0
	var men_max := 0
	var orders: Array = []    # [{do, pos, target, build, tile, pace}] ; the first is running
	var post := Vector2.ZERO  # where it stands when idle
	var foe := 0              # id of the company or building it fights
	var burn := Vector2i(-1, -1)  # the field it burns
	var burn_t := 0.0
	var path := PackedVector2Array()
	var goal := Vector2.INF
	var repath := 0
	var path_version := 0
	var moving := false
	var speed_now := 0.0
	var run := 0.0            # metres run without a stop, for a charge
	var cool := 0.0
	var fighting := 0.0       # seconds since it last struck or was struck, counting down
	var working := false
	var work_at := Vector2.ZERO
	var stuck := 0            # seconds without getting anywhere
	var vel := Vector2.ZERO
	var lean := 0.0           # the turn it takes round somebody
	var ease := 1.0           # and how much it slows down for them
	var mark := Vector2.INF   # where it was at the last look at how it gets on
	var speed := 0.0          # from its data, looked up once
	var radius := 0.0
	var reach := 0.0
	var labour := 0.0
	var horse := false
	var inside := 0           # the Lord: the Keep he shelters in
	var felled := 0.0         # iron of the foes it brought down
	var rank := 0             # 0..3, by that
	var refilling := false
	var pile := {}            # the spoils it carries home
	var site := 0             # the building it chose to help with, 0: none
	var rest := 0.0           # the Lord: seconds until his next great blow
	var wind := 0.0           # seconds the sword has been up
	var aside := 0.0          # seconds it still stands aside after being pushed
	func data() -> Dictionary:
		return D.UNITS[type]

class Building:
	var id := 0
	var side := 0
	var type := 0
	var tile := Vector2i.ZERO
	var size := Vector2i.ONE
	var pos := Vector2.ZERO
	var hp := 0.0
	var hp_max := 0.0
	var progress := 0.0       # 1: done
	var queue: Array[int] = []
	var train := 0.0
	var rung := false         # the bell has told of the Great Work in hand
	var again := false        # what comes out goes to the end of the list once more
	var rally := Vector2.INF
	var fields: Array[Vector2i] = []
	var grow := 0.0
	var cool := 0.0
	var hurt := 0.0
	func data() -> Dictionary:
		return D.BUILDS[type]
	func done() -> bool:
		return progress >= 1.0
	func rect() -> Rect2i:
		return Rect2i(tile, size)
	## Metres from p to its walls.
	func gap(p: Vector2) -> float:
		var half := Vector2(size) * FeudMap.TILE * 0.5
		return ((p - pos).abs() - half).max(Vector2.ZERO).length()

var map := FeudMap.new()
var sides: Array[Realm] = []
var companies := {}   # id -> Company
var buildings := {}   # id -> Building
var fields := {}      # block -> id of the farm
var scorched := {}    # block -> time it can be ploughed again
var spoils := []      # [{pos, iron}]
var arrows := []      # [{at, target, dmg, from, side, pos}]
var events := []
var time := 0.0
var ticks := 0
var winner := -1
var rng := RandomNumberGenerator.new()
var fog := false      # each side sees only what its own men and houses see
var seen: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]   # per side and block: 0 never, 1 once, 2 now
var met := [{}, {}]   # the enemy buildings each side has seen: they stay on its map
var bare := [false, false]   # a Lord without a Keep: his banner is seen from everywhere
var _next := 1
var _cells := {}      # square of CELL metres -> the companies in it, for finding neighbours
const CELL := 10.0

func start(seed_value := 1, valley := 0) -> void:
	if valley != 0:
		map = FeudMap.new(valley)
	rng.seed = seed_value
	for s in 2:
		var side := Realm.new()
		side.id = s
		sides.append(side)
		var c := FeudMap.base(s)
		var keep := _add_building(s, D.Build.KEEP, c - Vector2i(2, 2))
		keep.progress = 1.0
		keep.hp = keep.hp_max
		var out := Vector2(1, 0) if s == 0 else Vector2(-1, 0)
		add_company(s, D.Unit.LORD, FeudMap.center(c) + out * 9.0)

## Turns the fog of war on, right after start().
func hide() -> void:
	fog = true
	for s in 2:
		seen[s].resize(FeudMap.BW * FeudMap.BH)
		met[s][side_buildings(1 - s, D.Build.KEEP)[0].id] = true   # everybody knows where the Keeps are
		_watch(s)

func _watch(side: int) -> void:
	var grid := seen[side]
	for i in grid.size():
		if grid[i] == 2:
			grid[i] = 1
	var done := {}   # men who stand together see the same
	for c: Company in companies.values():
		if c.side == side:
			_reveal(grid, done, c.pos, float(c.data().get("sight", D.SIGHT)))
	bare[side] = true
	for b: Building in buildings.values():
		if b.side == side:
			_reveal(grid, done, b.pos, float(b.data().get("sight", D.SIGHT_HOUSE)) if b.done() else D.SIGHT_SITE)
			if b.type == D.Build.KEEP:
				bare[side] = false
	seen[side] = grid
	for b: Building in buildings.values():
		if b.side != side and not met[side].has(b.id):
			var half := Vector2(b.size) * FeudMap.TILE * 0.5 - Vector2.ONE * 0.1
			for k: Vector2 in [Vector2.ZERO, Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				if sees(side, b.pos + half * k):
					met[side][b.id] = true
					break

func _reveal(grid: PackedByteArray, done: Dictionary, at: Vector2, r: float) -> void:
	var mid := Vector2i(at / 4.0)
	var key := Vector3i(mid.x, mid.y, int(r))
	if done.has(key):
		return
	done[key] = true
	var far := r / 4.0
	for y in range(maxi(0, mid.y - int(far)), mini(FeudMap.BH, mid.y + int(far) + 1)):
		var wide := int(sqrt(far * far - (y - mid.y) * (y - mid.y)))
		for i in range(y * FeudMap.BW + maxi(0, mid.x - wide), y * FeudMap.BW + mini(FeudMap.BW, mid.x + wide + 1)):
			grid[i] = 2

func sees(side: int, p: Vector2) -> bool:
	if not fog:
		return true
	var b := Vector2i(p / 4.0).clamp(Vector2i.ZERO, Vector2i(FeudMap.BW - 1, FeudMap.BH - 1))
	return seen[side][b.y * FeudMap.BW + b.x] == 2

## Has this side ever seen the ground there?
func been(side: int, p: Vector2) -> bool:
	if not fog:
		return true
	var b := Vector2i(p / 4.0).clamp(Vector2i.ZERO, Vector2i(FeudMap.BW - 1, FeudMap.BH - 1))
	return seen[side][b.y * FeudMap.BW + b.x] > 0

func spots(side: int, c: Company) -> bool:
	return not fog or c.side == side or sees(side, c.pos) or c.type == D.Unit.LORD and bare[c.side]

func knows(side: int, b: Building) -> bool:
	return not fog or b.side == side or met[side].has(b.id)

func side_companies(side: int) -> Array:
	return companies.values().filter(func(c: Company) -> bool: return c.side == side)

func side_buildings(side: int, type := -1) -> Array:
	return buildings.values().filter(func(b: Building) -> bool: return b.side == side and (type < 0 or b.type == type))

func lord(side: int) -> Company:
	for c: Company in companies.values():
		if c.side == side and c.type == D.Unit.LORD:
			return c
	return null

## Iron tied up in living soldiers.
func army_iron(side: int) -> float:
	var sum := 0.0
	for c: Company in companies.values():
		if c.side == side and D.is_soldier(c.type):
			sum += float(c.data().iron) * c.men / c.men_max
	return sum

func add_company(side: int, type: int, pos: Vector2) -> Company:
	var c := Company.new()
	c.id = _next
	_next += 1
	c.side = side
	c.type = type
	c.pos = pos
	c.post = pos
	c.dir = Vector2.RIGHT if side == 0 else Vector2.LEFT
	c.hp_max = c.data().hp
	c.hp = c.hp_max
	c.men_max = c.data().men
	c.speed = c.data().speed
	c.radius = c.data().radius
	c.reach = c.data().range
	c.labour = c.data().labour
	c.horse = c.data().horse or c.data().has("wheels")
	c.men = c.men_max
	companies[c.id] = c
	return c

func _add_building(side: int, type: int, at: Vector2i) -> Building:
	var b := Building.new()
	b.id = _next
	_next += 1
	b.side = side
	b.type = type
	b.tile = at
	b.size = b.data().size
	b.pos = (Vector2(at) + Vector2(b.size) * 0.5) * FeudMap.TILE
	b.hp_max = b.data().hp
	b.hp = b.hp_max * 0.05
	buildings[b.id] = b
	map.set_blocked(b.rect(), true)
	# Fields under it are gone.
	for y in range(at.y, at.y + b.size.y):
		for x in range(at.x, at.x + b.size.x):
			_drop_field(Vector2i(x, y) / 2)
	# Nobody is walled in.
	for c: Company in companies.values():
		if not map.is_open(FeudMap.tile(c.pos)) and c.inside == 0:
			c.pos = FeudMap.center(map.open_tile(FeudMap.tile(c.pos), c.pos))
	return b

# --- Orders ------------------------------------------------------------------------------

func _give(c: Company, order: Dictionary, queue: bool) -> void:
	if not queue:
		c.inside = 0
		c.orders.clear()
		c.foe = 0
		c.burn = Vector2i(-1, -1)
		c.goal = Vector2.INF
		c.path = PackedVector2Array()
	c.orders.append(order)

## Who stands in front.
const RANK := {D.Unit.ARMS: 0, D.Unit.SPEARS: 1, D.Unit.KNIGHTS: 2, D.Unit.RIDERS: 3, D.Unit.LORD: 4, D.Unit.ARCHERS: 5, D.Unit.CROSSBOWS: 6, D.Unit.TREBUCHET: 7, D.Unit.MASONS: 8, D.Unit.BASTION: 0, D.Unit.ELEPHANTS: 0, D.Unit.WARWOLF: 9}

## Sends companies to `to` in ranks: spears in front, archers behind. `fight` stops for enemies on
## the way, and keeps the group together.
func order_move(ids: Array, to: Vector2, fight := false, queue := false) -> void:
	var list := _living(ids)
	if list.is_empty():
		return
	var mid := Vector2.ZERO
	var pace := INF
	for c in list:
		mid += _last_place(c, queue) / list.size()
		pace = minf(pace, c.speed)
	var fwd := (to - mid).normalized()
	if fwd == Vector2.ZERO:
		fwd = Vector2.RIGHT
	var spots := fit(ranks(list.size(), to, fwd), to, mid)
	var side := fwd.orthogonal()
	list.sort_custom(func(a: Company, b: Company) -> bool:
		if RANK[a.type] != RANK[b.type]:
			return RANK[a.type] < RANK[b.type]
		return a.id < b.id)
	# Within a rank, whoever stands left goes left, so paths do not cross.
	var wide := _rank_width(list.size())
	for r in range(0, list.size(), wide):
		var row := list.slice(r, r + wide)
		row.sort_custom(func(a: Company, b: Company) -> bool: return a.pos.dot(side) < b.pos.dot(side))
		for i in row.size():
			_give(row[i], {"do": Do.FIGHT if fight else Do.MOVE, "pos": spots[r + i], "pace": pace if fight else 0.0}, queue)

static func _rank_width(n: int) -> int:
	return clampi(int(ceil(sqrt(n * 2.0))), 1, 8)

static func ranks(n: int, to: Vector2, fwd: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var wide := _rank_width(n)
	var side := fwd.orthogonal()
	for i in n:
		var row := i / wide
		var in_row := mini(wide, n - row * wide)
		var p := to + side * ((i % wide) - (in_row - 1) * 0.5) * 5.6 - fwd * row * 5.2
		out.append(p.clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3)))
	return out

## Spreads companies along a drawn line, soldiers who hold a line in front. Too short a line for
## all makes several ranks. They face away from where they come from.
func order_line(ids: Array, line: PackedVector2Array, fight := false, queue := false) -> void:
	var list := _living(ids)
	if list.is_empty() or line.size() < 2:
		return
	var mid := Vector2.ZERO
	var pace := INF
	for c in list:
		mid += _last_place(c, queue) / list.size()
		pace = minf(pace, c.speed)
	var plan := line_spots(line, list.size(), mid)
	var spots := fit(plan[0], plan[2], mid)
	var wide: int = plan[1]
	list.sort_custom(func(a: Company, b: Company) -> bool:
		return RANK[a.type] < RANK[b.type] if RANK[a.type] != RANK[b.type] else a.id < b.id)
	var along := line[-1] - line[0]
	var face: Vector2 = plan[3]
	for r in range(0, list.size(), wide):
		var row := list.slice(r, r + wide)
		row.sort_custom(func(a: Company, b: Company) -> bool: return a.pos.dot(along) < b.pos.dot(along))
		for i in row.size():
			_give(row[i], {"do": Do.FIGHT if fight else Do.MOVE, "pos": spots[r + i], "pace": pace if fight else 0.0, "face": face}, queue)

func _living(ids: Array) -> Array[Company]:
	var list: Array[Company] = []
	for id: int in ids:
		if companies.has(id):
			list.append(companies[id])
	return list

func _last_place(c: Company, queue: bool) -> Vector2:
	return c.orders[-1].get("pos", c.pos) if queue and not c.orders.is_empty() else c.pos

## [places, how many in a rank, the line's middle, the way they face] for n companies on a line.
static func line_spots(line: PackedVector2Array, n: int, from: Vector2) -> Array:
	var length := 0.0
	for i in range(1, line.size()):
		length += line[i].distance_to(line[i - 1])
	var wide := clampi(int(length / 5.0) + 1, 1, n)
	var along := (line[-1] - line[0]).normalized()
	var face := along.orthogonal()
	var middle := _on_line(line, length * 0.5)
	if face.dot(middle - from) < 0.0:
		face = -face
	var out := PackedVector2Array()
	for i in n:
		var row := i / wide
		var in_row := mini(wide, n - row * wide)
		var t := (i % wide + 0.5) / in_row if in_row < wide or wide == 1 else float(i % wide) / (wide - 1)
		out.append((_on_line(line, length * t) - face * row * 5.2).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3)))
	return [out, wide, middle, face]

static func _on_line(line: PackedVector2Array, at: float) -> Vector2:
	for i in range(1, line.size()):
		var d := line[i].distance_to(line[i - 1])
		if at <= d and d > 0.0:
			return line[i - 1].lerp(line[i], at / d)
		at -= d
	return line[-1]

## Moves places nobody can stand on (or only across the river) to the nearest free ground by `to`.
func fit(spots: PackedVector2Array, to: Vector2, from: Vector2) -> PackedVector2Array:
	var middle := map.open_tile(FeudMap.tile(to), from)
	var near := map.around(middle, 14)
	var out := PackedVector2Array()
	for p in spots:
		var good := near.has(FeudMap.tile(p))
		for q in out:
			good = good and p.distance_squared_to(q) > 16.0
		if not good:
			var best := INF
			var at := FeudMap.center(middle)
			for t: Vector2i in near:
				var c := FeudMap.center(t)
				var d := c.distance_squared_to(p) + c.distance_squared_to(to) * 0.3
				if d >= best:
					continue
				var taken := false
				for q in out:
					if c.distance_squared_to(q) < 20.0:
						taken = true
						break
				if not taken:
					best = d
					at = c
			p = at
		out.append(p)
	return out

func order_attack(ids: Array, target: int, queue := false) -> void:
	for id: int in ids:
		if companies.has(id):
			_give(companies[id], {"do": Do.ATTACK, "target": target, "pos": Vector2.ZERO}, queue)

func order_build(ids: Array, type: int, at: Vector2i, queue := false) -> void:
	for id: int in ids:
		if companies.has(id) and float((companies[id] as Company).data().labour) > 0.0:
			_give(companies[id], {"do": Do.BUILD, "build": type, "tile": at, "pos": build_center(type, at)}, queue)

func order_help(ids: Array, building: int, queue := false) -> void:
	for id: int in ids:
		if companies.has(id) and buildings.has(building) and float((companies[id] as Company).data().labour) > 0.0:
			_give(companies[id], {"do": Do.HELP, "target": building, "pos": (buildings[building] as Building).pos}, queue)

func order_collect(ids: Array, at: Vector2, queue := false, radius := 16.0) -> void:
	for id: int in ids:
		if companies.has(id) and float((companies[id] as Company).data().labour) > 0.0:
			_give(companies[id], {"do": Do.COLLECT, "pos": at, "radius": radius}, queue)

func order_blow(id: int, at: Vector2) -> bool:
	var c: Company = companies.get(id)
	if c == null or c.type != D.Unit.LORD or c.rest > 0.0 or sides[c.side].food < D.BLOW_FOOD:
		return false
	# What he was building goes on afterwards.
	var rest := c.orders.duplicate()
	_give(c, {"do": Do.BLOW, "pos": at}, false)
	for o: Dictionary in rest:
		if int(o.do) in [Do.BUILD, Do.HELP]:
			c.orders.append(o)
	c.wind = 0.0
	return true

## Only the Lord, and only into his own Keep.
func order_shelter(id: int) -> void:
	var c: Company = companies.get(id)
	var keeps := side_buildings(c.side, D.Build.KEEP) if c != null else []
	if c != null and c.type == D.Unit.LORD and not keeps.is_empty():
		_give(c, {"do": Do.SHELTER, "target": keeps[0].id, "pos": keeps[0].pos}, false)

func order_stop(ids: Array) -> void:
	for id: int in ids:
		if companies.has(id):
			var c: Company = companies[id]
			c.orders.clear()
			c.inside = 0
			c.foe = 0
			c.burn = Vector2i(-1, -1)
			c.path = PackedVector2Array()
			c.goal = Vector2.INF
			c.post = c.pos

func train(building: int, type: int) -> bool:
	var b: Building = buildings.get(building)
	if b != null and type >= D.SMITH:
		if b.type != D.Build.SMITHY or not b.done() or craft_no(b.side, type - D.SMITH) != "":
			return false
		b.queue.append(type)
		return true
	if b == null or not D.TRAINS.has(b.type) or not b.done() or b.queue.size() >= 10 or not type in D.TRAINS[b.type]:
		return false
	b.queue.append(type)
	return true

## "" when the smith can take up this craft's next level, else why not.
func craft_no(side: int, craft: int) -> String:
	var level: int = sides[side].craft[craft]
	if level >= 3:
		return "Nothing better can be made"
	if level >= 1 and not has_done(side, D.Build.CASTLE):
		return "Level II needs a Castle"
	for b: Building in buildings.values():
		if b.side == side and b.queue.has(D.SMITH + craft):
			return "At work on it"
	return ""

## What the house works on now, with its cost.
func job(b: Building) -> Dictionary:
	var what: int = b.queue[0]
	return D.order(what, sides[b.side].craft[what - D.SMITH] if what >= D.SMITH else 0)

## Takes the last one waiting off a yard's list. Work already done on the first is refunded.
func untrain(building: int, index: int) -> void:
	var b: Building = buildings.get(building)
	if b == null or index < 0 or index >= b.queue.size():
		return
	if index == 0:
		var d := job(b)
		sides[b.side].iron += float(d.iron) * b.train
		sides[b.side].food += float(d.food) * b.train
		b.train = 0.0
	b.queue.remove_at(index)

func set_again(building: int, on: bool) -> void:
	if buildings.has(building):
		(buildings[building] as Building).again = on

func set_rally(building: int, at: Vector2) -> void:
	if buildings.has(building):
		(buildings[building] as Building).rally = at

## Tears down one of your own buildings for all its iron.
func raze_own(building: int) -> void:
	var b: Building = buildings.get(building)
	if b != null and b.type != D.Build.KEEP:
		sides[b.side].iron = minf(D.IRON_CAP, sides[b.side].iron + float(b.data().iron) * b.progress * 0.8)
		_remove_building(b)
		events.append([Ev.WRECK, b.pos, b.side, b.type, b.size])

# --- Placing -----------------------------------------------------------------------------

static func build_center(type: int, at: Vector2i) -> Vector2:
	return (Vector2(at) + Vector2(D.BUILDS[type].size) * 0.5) * FeudMap.TILE

## The top left tile for a building centred on p; a mine snaps to a vein nearby.
func snap(type: int, p: Vector2) -> Vector2i:
	var size: Vector2i = D.BUILDS[type].size
	if type == D.Build.MANOR:
		for b: Building in buildings.values():
			if b.type == D.Build.FARM and b.gap(p) < 2.0:
				return b.tile
	if type in [D.Build.MINE, D.Build.DEEP]:
		var best := Vector2i(-1, -1)
		var near := 7.0
		for v in map.veins:
			var d := ((Vector2(v) + Vector2.ONE) * FeudMap.TILE).distance_to(p)
			if d < near:
				near = d
				best = v
		if best.x >= 0:
			return best
	return Vector2i((p / FeudMap.TILE - Vector2(size) * 0.5).round())

func has_done(side: int, type: int) -> bool:
	for b: Building in buildings.values():
		if b.side == side and b.type == type and b.done():
			return true
	return false

## The finished building at `at` that a deep mine or a manor would take the place of.
func old_at(side: int, type: int, at: Vector2i) -> Building:
	for b: Building in buildings.values():
		if b.tile == at and b.side == side and b.type == D.BUILDS[type].on and b.done():
			return b
	return null

## "" when it can stand there, else why not.
func why_not(side: int, type: int, at: Vector2i) -> String:
	var size: Vector2i = D.BUILDS[type].size
	if D.BUILDS[type].has("needs") and not has_done(side, D.BUILDS[type].needs):
		return "Needs a %s" % D.BUILDS[D.BUILDS[type].needs].name
	if D.BUILDS[type].has("on"):
		return "" if old_at(side, type, at) != null else "Choose one of your %ss" % str(D.BUILDS[D.BUILDS[type].on].name).to_lower()
	if type == D.Build.MINE:
		if not map.vein_at(at):
			return "Mines need an ore vein"
	for y in range(at.y, at.y + size.y):
		for x in range(at.x, at.x + size.x):
			var t := Vector2i(x, y)
			if not FeudMap.inside(t):
				return "Off the map"
			if map.at(t) != FeudMap.GRASS:
				return "Needs open ground"
			if map.blocked[y * FeudMap.W + x] != 0:
				return "Something stands here"
			if fields.has(t / 2) and (buildings[fields[t / 2]] as Building).side != side:
				return "Enemy fields"
	if type != D.Build.MINE:
		var r := Rect2i(at, size)
		for v in map.veins:
			if r.intersects(Rect2i(v, Vector2i(2, 2))):
				return "Keep the ore vein free"
	return ""

## The blocks a farm at `at` would plough, best first.
func farm_plan(at: Vector2i, own: Array = [], count := D.FIELD_MAX) -> Array[Vector2i]:
	var size: Vector2i = D.BUILDS[D.Build.FARM].size
	var rect := Rect2i(at, size)
	var mid := build_center(D.Build.FARM, at)
	var c := FeudMap.block(mid)
	var found := []
	for by in range(maxi(0, c.y - D.FIELD_REACH), mini(FeudMap.BH, c.y + D.FIELD_REACH + 1)):
		for bx in range(maxi(0, c.x - D.FIELD_REACH), mini(FeudMap.BW, c.x + D.FIELD_REACH + 1)):
			var b := Vector2i(bx, by)
			var s := map.soil[by * FeudMap.BW + bx]
			if s == 0 or fields.has(b) or own.has(b) or float(scorched.get(b, 0.0)) > time:
				continue
			var r := Rect2i(b * 2, Vector2i(2, 2))
			var d := FeudMap.block_center(b).distance_to(mid)
			if d > D.FIELD_REACH * 4.0 or r.intersects(rect) or not _block_free(b):
				continue
			found.append([float(D.FIELD_YIELD[s]) * 14.0 - d, b])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var out: Array[Vector2i] = []
	for f: Array in found.slice(0, count):
		out.append(f[1])
	return out

func _block_free(b: Vector2i) -> bool:
	for dy in 2:
		for dx in 2:
			if map.blocked[(b.y * 2 + dy) * FeudMap.W + b.x * 2 + dx] != 0:
				return false
	for v in map.veins:
		if Rect2i(v, Vector2i(2, 2)).intersects(Rect2i(b * 2, Vector2i(2, 2))):
			return false
	return true

func field_yield(b: Vector2i) -> float:
	return float(D.FIELD_YIELD[map.soil[b.y * FeudMap.BW + b.x]])

# --- The step ----------------------------------------------------------------------------

func step() -> void:
	events.clear()
	if winner >= 0:
		return
	ticks += 1
	time += DT
	var jobs := [[], []]   # per side: [kind, object, labour]
	_sort_cells()
	if fog and ticks % 3 == 0:
		_watch(ticks / 3 % 2)
	for c: Company in companies.values():
		_think(c, jobs[c.side])
	_separate()
	for b: Building in buildings.values():
		_run_building(b, jobs[b.side])
	for s in sides:
		_economy(s, jobs[s.id])
	_land_arrows()
	for c: Company in companies.values():
		if c.hp <= 0.0:
			companies.erase(c.id)
			if c.type == D.Unit.LORD:
				sides[c.side].lost = true
	for b: Building in buildings.values():
		if b.hp <= 0.0:
			_wreck(b)
	if sides[0].lost or sides[1].lost:
		winner = 1 if sides[0].lost else 0
		events.append([Ev.OVER, winner])

## A company at rest beside its yard gets new men, and pays for them.
func _refill(c: Company) -> void:
	c.refilling = false
	if c.hp >= c.hp_max or c.fighting > 0.0 or c.type == D.Unit.LORD:
		return
	for b: Building in buildings.values():
		if b.side == c.side and b.done() and D.TRAINS.has(b.type) and b.gap(c.pos) < D.REFILL_NEAR + c.radius:
			var s := sides[c.side]
			var part := minf(D.REFILL * 4.0 * DT, 1.0 - c.hp / c.hp_max)   # called every 4th tick
			var iron := float(c.data().iron) * part * D.REFILL_COST
			var food := float(c.data().food) * part * D.REFILL_COST
			if s.iron < iron or s.food < food:
				return
			s.iron -= iron
			s.food -= food
			c.hp = minf(c.hp_max, c.hp + c.hp_max * part)
			c.men = maxi(c.men, int(ceil(c.hp / c.hp_max * c.men_max - 0.01)))
			c.refilling = true
			return

func _credit(id: int, iron: float) -> void:
	var c: Company = companies.get(id)
	if c == null or not D.is_soldier(c.type):
		return
	c.felled += iron
	while c.rank < 3 and c.felled >= float(D.RANK_AT[c.rank]) * float(c.data().iron):
		c.rank += 1
		events.append([Ev.RANK, c.pos, c.side, c.type, c.rank])

func _think(c: Company, jobs: Array) -> void:
	c.cool = maxf(0.0, c.cool - DT)
	c.rest = maxf(0.0, c.rest - DT)
	c.fighting = maxf(0.0, c.fighting - DT)
	c.working = false
	c.moving = false
	c.speed_now = 0.0
	if c.type == D.Unit.LORD and c.fighting <= 0.0:
		c.hp = minf(c.hp_max, c.hp + 5.0 * DT)
	if c.data().has("guns"):
		_guns(c)
	if c.type == D.Unit.ELEPHANTS and c.hp < c.hp_max * D.WILD:
		_wild(c)
		return
	var order: Dictionary = c.orders[0] if not c.orders.is_empty() else {"do": Do.IDLE}
	var scan := (ticks + c.id) % 4 == 0
	match int(order.do):
		Do.IDLE:
			if c.labour > 0.0 and c.foe == 0 and _idle_work(c, jobs, scan):
				return
			if scan:
				_refill(c)
				_look(c, c.post, 13.0)
			if not _engage(c, c.post, maxf(20.0, c.reach)) and c.pos.distance_to(c.post) > (1.5 if c.vel != Vector2.ZERO else 3.0):
				if c.aside > 0.0:
					c.aside -= DT
				elif _go(c, c.post, 0.0):
					c.post = c.pos
		Do.MOVE:
			c.foe = 0
			if _go(c, order.pos, 0.0):
				_next_order(c)
		Do.FIGHT:
			if scan:
				_look(c, c.pos, 14.0)
			if not _engage(c, c.pos, maxf(26.0, c.reach)) and _go(c, order.pos, float(order.pace)):
				_next_order(c)
		Do.ATTACK:
			c.foe = int(order.target)
			if fog and companies.has(c.foe) and not spots(c.side, companies[c.foe]):   # out of sight: on to where he went
				order.do = Do.FIGHT
				order.pos = (companies[c.foe] as Company).pos
				order.pace = 0.0
				c.foe = 0
				return
			if companies.has(c.foe) and companies[c.foe].inside != 0:   # he hides: at the walls, then
				c.foe = companies[c.foe].inside
			if not _engage(c, c.pos, INF):
				_next_order(c)
		Do.BUILD:
			_do_build(c, order, jobs)
		Do.HELP:
			var b: Building = buildings.get(int(order.target))
			if b == null or not _needs_help(b, true):
				_next_order(c)
			elif _reach(c, b):
				jobs.append(["help", b, c.labour, c])
		Do.SHELTER:
			var keep: Building = buildings.get(int(order.target))
			if keep == null:
				c.inside = 0
				_next_order(c)
			elif c.inside != 0:
				c.hp = minf(c.hp_max, c.hp + 15.0 * DT)
			elif _reach(c, keep):
				c.inside = keep.id
		Do.BLOW:
			_blow(c, order.pos)
		Do.COLLECT:
			if float(c.pile.get("iron", 0.0)) <= 0.01:
				c.pile = _spoils_near(order.pos, float(order.radius), c.pos)
			var p := c.pile
			if p.is_empty():
				_next_order(c)
			else:
				_collect(c, p)

func _next_order(c: Company) -> void:
	if not c.orders.is_empty():
		var done: Dictionary = c.orders.pop_front()
		if done.has("face"):
			c.dir = done.face
	c.foe = 0
	c.burn = Vector2i(-1, -1)
	c.goal = Vector2.INF
	c.path = PackedVector2Array()
	c.post = c.pos

func _do_build(c: Company, order: Dictionary, jobs: Array) -> void:
	var type := int(order.build)
	var at: Vector2i = order.tile
	for b: Building in buildings.values():
		if b.tile == at and b.type == type and b.side == c.side:
			if b.done():
				_next_order(c)
			elif _reach(c, b):
				jobs.append(["help", b, c.labour, c])
			return
	if why_not(c.side, type, at) != "":
		_next_order(c)
		return
	var size: Vector2i = D.BUILDS[type].size
	var half := Vector2(size) * FeudMap.TILE * 0.5
	var gap := ((c.pos - (order.pos as Vector2)).abs() - half).max(Vector2.ZERO).length()
	if gap > 3.5:
		_go(c, order.pos, 0.0)
		return
	var land: Array[Vector2i] = []
	if D.BUILDS[type].has("on"):   # the old one makes room, its iron comes back, its fields stay
		var old := old_at(c.side, type, at)
		sides[c.side].iron += float(old.data().iron)
		land = old.fields.duplicate()
		_remove_building(old)
	var b := _add_building(c.side, type, at)
	for f in land:
		b.fields.append(f)
		fields[f] = b.id
	events.append([Ev.PLACED, b.pos, b.side, b.type, b.id])

func _needs_help(b: Building, yards: bool) -> bool:
	return not b.done() or b.hp < b.hp_max - 1.0 or (yards and (D.TRAINS.has(b.type) or b.type == D.Build.SMITHY))

## Idle hands find something to do close by: finish a building, repair, then pick up spoils.
func _idle_work(c: Company, jobs: Array, scan: bool) -> bool:
	if scan or c.burn.x >= 0:
		c.burn = Vector2i(-1, -1)
	var best: Building = buildings.get(c.site)
	if scan or best != null and not _needs_help(best, false):
		best = null
		var near := 16.0
		for b: Building in buildings.values():
			if b.side == c.side and _needs_help(b, false) and b.hurt <= 0.0:
				var d := b.gap(c.post)
				if d < near:
					near = d
					best = b
		c.site = best.id if best != null else 0
	if best != null:
		if _reach(c, best):
			jobs.append(["help", best, c.labour, c])
		return true
	if scan and float(c.pile.get("iron", 0.0)) <= 0.01:
		c.pile = _spoils_near(c.post, 16.0, c.pos)
	var p := c.pile
	if float(p.get("iron", 0.0)) > 0.01 and (p.pos as Vector2).distance_to(c.post) < 18.0:
		_collect(c, p)
		return true
	return false

func _reach(c: Company, b: Building) -> bool:
	if b.gap(c.pos) > 3.6:
		_go(c, b.pos, 0.0)
		return false
	c.dir = (b.pos - c.pos).normalized()
	c.working = true
	c.work_at = b.pos
	return true

func _spoils_near(at: Vector2, radius: float, from: Vector2) -> Dictionary:
	var best := {}
	var near := INF
	for p: Dictionary in spoils:
		var q: Vector2 = p.pos
		if q.distance_squared_to(at) <= radius * radius:
			var d := q.distance_squared_to(from)
			if d < near:
				near = d
				best = p
	return best

func _collect(c: Company, p: Dictionary) -> void:
	if c.pos.distance_to(p.pos) > 3.4:
		_go(c, p.pos, 0.0)
		if c.stuck > 8:   # out of reach: leave it
			spoils.erase(p)
			p.iron = 0.0
		return
	var s := sides[c.side]
	var take := minf(p.iron, c.labour * D.COLLECT_PER_LABOUR * DT)
	p.iron = float(p.iron) - take
	s.iron = minf(D.IRON_CAP, s.iron + take)
	s.stats.spoils += take
	s.spoils_now += take
	c.working = true
	c.work_at = p.pos
	if float(p.iron) <= 0.01:
		p.iron = 0.0
		c.pile = {}
		spoils.erase(p)
		events.append([Ev.COLLECT, p.pos, c.side])

# --- Moving ------------------------------------------------------------------------------

## One step towards `to`. True once there, or as near as it gets.
func _go(c: Company, to: Vector2, pace_limit: float) -> bool:
	if c.pos.distance_to(to) < 0.8:
		c.path = PackedVector2Array()
		c.vel = Vector2.ZERO
		return true
	var horse := c.horse
	# A new path for a new goal, or when something was built, or when pushed off the old one. A goal
	# that only drifts (a foe on the move) is followed: straight when near, else every so often.
	var drift := c.goal.distance_to(to)
	var again := false
	if drift > 1.0 and drift < 8.0 and ticks < c.repath and not c.path.is_empty():
		if c.path.size() == 1 and c.pos.distance_to(to) < 12.0 and map.no_wall(c.pos, to):
			c.path[0] = to
	elif drift > 1.0 or (c.path_version != map.version and ticks > c.repath):
		again = true
	elif c.path.is_empty():
		if ticks < c.repath:
			return true
		again = true
	elif ticks > c.repath and (ticks + c.id) % 5 == 0 and not map.no_wall(c.pos, c.path[0]):
		again = true
	if again:
		if drift > 1.0:
			c.stuck = 0
			c.mark = Vector2.INF
		c.goal = to
		c.path = map.path(c.pos, to, horse)
		c.path_version = map.version
		c.repath = ticks + 8 + (c.id * 7) % 8
	if c.path.is_empty():
		return true
	# Corners are passed, not touched: on to the next as soon as the way there is open.
	while c.path.size() > 1 and (c.pos.distance_to(c.path[0]) < 0.8 or (ticks + c.id) % 3 == 0 and c.pos.distance_to(c.path[0]) < 14.0
			and map.walk(c.pos, c.path[1], horse) <= map.walk(c.pos, c.path[0], horse) + map.walk(c.path[0], c.path[1], horse) + 0.3):
		c.path.remove_at(0)
	var at := c.path[0]
	var last := c.path.size() == 1
	var left := c.pos.distance_to(at)
	var speed := c.speed
	if pace_limit > 0.0:
		speed = minf(speed, pace_limit)
	speed *= map.pace(FeudMap.tile(c.pos), horse)
	c.moving = true
	c.speed_now = speed
	# Getting on? If not for a while: another path, then shoulder through.
	if (ticks + c.id) % 10 == 0:
		if c.mark != Vector2.INF and c.pos.distance_to(c.mark) < speed * 0.3:
			c.stuck += 1
			if last and left < 7.0 and c.stuck > 1:   # somebody stands there: this will do
				c.path = PackedVector2Array()
				c.vel = Vector2.ZERO
				c.stuck = 0
				c.repath = ticks + 10
				return true
			if c.stuck % 3 == 2:
				c.path = map.path(c.pos, to, horse)
				c.lean = -c.lean
		else:
			c.stuck = 0
		c.mark = c.pos
	if last and left <= speed * DT:
		c.pos = at
		c.run += left
		c.path = PackedVector2Array()
		c.vel = Vector2.ZERO
		return at.distance_to(to) < 6.0
	if (ticks + c.id) % 2 == 0 or c.vel == Vector2.ZERO:   # the turn round others holds for two steps
		_steer(c, (at - c.pos) / maxf(left, 0.001), speed)
	var want := ((at - c.pos) / maxf(left, 0.001)).rotated(c.lean) * speed * c.ease
	c.vel = c.vel.move_toward(want, c.speed * 3.5 * DT)
	var from := c.pos
	var step := c.vel * DT
	for by: Vector2 in [step, Vector2(step.x, 0), Vector2(0, step.y)]:   # along a wall, not into it
		var p := (c.pos + by).clamp(Vector2(2, 2), FeudMap.SIZE - Vector2(2, 2))
		if not map.solid_at(p) or map.solid_at(c.pos):
			c.pos = p
			break
	var moved := c.pos - from
	if moved.length() > 0.02:
		c.dir = c.dir.slerp(moved.normalized(), 0.35).normalized() if absf(c.dir.angle_to(moved)) < 3.0 else moved.normalized()
	c.run += moved.length()
	return false

const TURNS := [0.0, 0.35, -0.35, 0.75, -0.75, 1.2, -1.2, 1.7, -1.7]
const AHEAD := 1.5    # seconds a company looks ahead for others

## Sets the turn (and slowing down) that gets on towards `dir` without running into anybody.
func _steer(c: Company, dir: Vector2, speed: float) -> void:
	c.ease = 1.0
	if c.stuck > 3:
		c.lean = 0.0
		return
	var others: Array[Company] = []
	var cell := Vector2i(c.pos / CELL)
	var r := c.radius
	var reach := r + 2.6 + speed * AHEAD
	for y in range(cell.y - 1, cell.y + 2):
		for x in range(cell.x - 1, cell.x + 2):
			var list: Variant = _cells.get(Vector2i(x, y))
			if list == null:
				continue
			for o: Company in list:
				if o != c and o.id != c.foe and o.pos.distance_squared_to(c.pos) < reach * reach and (o.pos - c.pos).dot(dir) > -r:
					others.append(o)
	if others.is_empty():
		c.lean = 0.0
		return
	var score := -INF
	var turned := 0.0
	for turn: float in TURNS:
		var d := dir.rotated(turn)
		if turn != 0.0 and map.solid_at((c.pos + d * 2.6).clamp(Vector2.ONE, FeudMap.SIZE - Vector2.ONE)):
			continue
		var s := cos(turn) - (0.0 if turn == 0.0 or c.lean * turn > 0.0 else 0.12)
		for o in others:
			var gap := o.pos - c.pos
			var v := d * speed - (o.vel if o.moving else Vector2.ZERO)
			var need := (r + o.radius) * 0.92
			var vv := v.length_squared()
			var t := clampf(gap.dot(v) / vv, 0.0, AHEAD) if vv > 0.01 else 0.0
			var miss := (gap - v * t).length()
			if miss >= need:
				continue
			var hit := (1.0 - miss / need) * (1.2 - t / AHEAD)
			if t <= 0.0:   # touching already, and drawing apart
				hit *= 0.25
			elif o.side == c.side and not o.moving and o.foe == 0 and not o.working:
				hit *= 0.45   # he will step aside
			s -= hit * 2.0
		if s > score:
			score = s
			turned = turn
		if turn == 0.0 and s > 0.98:
			break
	c.lean = turned
	# Nowhere good to go: wait a moment rather than shove.
	c.ease = 1.0 if score > -0.2 else 0.35

## The companies within `r` metres of `at` (as they stood when the step began).
func near(at: Vector2, r: float) -> Array[Company]:
	var out: Array[Company] = []
	var lo := Vector2i((at - Vector2(r, r)) / CELL)
	var hi := Vector2i((at + Vector2(r, r)) / CELL)
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var list: Variant = _cells.get(Vector2i(x, y))
			if list != null:
				for c: Company in list:
					if c.pos.distance_squared_to(at) <= r * r:
						out.append(c)
	return out

func _sort_cells() -> void:
	_cells.clear()
	for c: Company in companies.values():
		if c.inside != 0:
			continue
		var k := Vector2i(c.pos / CELL)
		if _cells.has(k):
			_cells[k].append(c)
		else:
			_cells[k] = [c]

## Companies keep off each other, and off walls. Whoever stands idle makes way for whoever walks.
func _separate() -> void:
	_sort_cells()
	for c: Company in companies.values():
		if not c.moving:
			c.run = 0.0
			c.vel = Vector2.ZERO
	for k: Vector2i in _cells:
		var here: Array = _cells[k]
		for i in here.size():
			for j in range(i + 1, here.size()):
				_part(here[i], here[j])
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
			var there: Variant = _cells.get(k + d)
			if there != null:
				for a: Company in here:
					for b: Company in there:
						_part(a, b)

func _part(a: Company, b: Company) -> void:
	var gap := a.pos - b.pos
	var need := (a.radius + b.radius) * (0.92 if a.side == b.side else 0.8)
	if gap.x > need or gap.x < -need or gap.y > need or gap.y < -need:
		return
	var d := gap.length()
	if d >= need:
		return
	var off := gap / d if d > 0.01 else Vector2.RIGHT.rotated(a.id * 2.4)
	var push := minf((need - d) * 0.5, 0.32)
	var wa := _gives(a, b)
	var wb := _gives(b, a)
	_shove(a, _aside(off, b) * push * wa if wa > 1.5 else off * push * wa)
	_shove(b, _aside(-off, a) * push * wb if wb > 1.5 else -off * push * wb)

## Out of a walker's way, not along in front of him.
func _aside(off: Vector2, walker: Company) -> Vector2:
	var way := walker.vel.normalized()
	var side := way.orthogonal() * (1.0 if off.dot(way.orthogonal()) >= 0.0 else -1.0)
	return (off + side * 1.6).normalized()

## How far `c` lets `by` push it: hardly when it fights or works, gladly when it only stands there.
func _gives(c: Company, by: Company) -> float:
	if c.moving:
		return 0.35 if c.stuck > 3 or not by.moving and by.side == c.side and by.fighting <= 0.0 and not by.working else 1.0
	if c.fighting > 0.0 or c.working:
		return 0.2
	# Not for one who only strolls back to his own place, or two would push each other round for ever.
	if by.moving and by.side == c.side and (not by.orders.is_empty() or by.foe != 0):
		c.aside = 1.6
		return 1.7
	return 1.0

func _shove(c: Company, by: Vector2) -> void:
	var p := (c.pos + by).clamp(Vector2(2, 2), FeudMap.SIZE - Vector2(2, 2))
	if not map.solid_at(p):
		c.pos = p

# --- Fighting ----------------------------------------------------------------------------

func _pos_of(id: int) -> Vector2:
	if companies.has(id):
		return (companies[id] as Company).pos
	return (buildings[id] as Building).pos

func _alive(id: int) -> bool:
	return id != 0 and (companies.has(id) and companies[id].inside == 0 or buildings.has(id))

func _gap_to(c: Company, id: int) -> float:
	if companies.has(id):
		var o: Company = companies[id]
		return maxf(0.0, c.pos.distance_to(o.pos) - c.radius - o.radius)
	return maxf(0.0, (buildings[id] as Building).gap(c.pos) - c.radius)

## Finds the best enemy in reach of `from`: men before walls, and the ones it is good against.
func _look(c: Company, from: Vector2, sight: float) -> void:
	if c.type == D.Unit.MASONS:
		c.foe = 0
		return
	var reach := maxf(sight, c.reach + 3.0)
	var hold := float(c.data().get("hold", 0.0))
	if hold > 0.0:   # siege: walls first
		var wall := 0
		var close := INF
		for b: Building in buildings.values():
			if b.side != c.side and knows(c.side, b):
				var d := b.gap(c.pos)
				if d < close and d < c.reach + 2.0:
					close = d
					wall = b.id
		if wall != 0:
			c.foe = wall
			return
	var best := 0
	var score := INF
	for o: Company in near(from, reach + 2.0):
		if o.side == c.side or hold > 0.0 and o.pos.distance_to(c.pos) < hold or fog and not spots(c.side, o):
			continue
		var s := o.pos.distance_to(c.pos) - D.versus(c.type, o.type) * 5.0
		if o.id == c.foe:
			s -= 3.0
		if s < score:
			score = s
			best = o.id
	if best == 0 and c.type == D.Unit.RIDERS and c.burn.x < 0:
		c.burn = _field_near(c, from, 14.0)
	if best == 0 and c.burn.x < 0:
		for b: Building in buildings.values():
			if b.side != c.side and b.gap(from) < reach and knows(c.side, b):
				var s := b.gap(c.pos) + (0.0 if b.data().dps == 0.0 else -4.0)
				if s < score:
					score = s
					best = b.id
	if best != 0:
		c.burn = Vector2i(-1, -1)
	c.foe = best

func _field_near(c: Company, from: Vector2, radius: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var near := INF
	for f: Vector2i in fields:
		if (buildings[fields[f]] as Building).side == c.side:
			continue
		var p := FeudMap.block_center(f)
		if p.distance_to(from) <= radius:
			var d := p.distance_to(c.pos)
			if d < near:
				near = d
				best = f
	return best

## Fights its foe, or burns its field. False when there is nothing to do.
func _engage(c: Company, from: Vector2, leash: float) -> bool:
	if c.burn.x >= 0 and c.foe == 0:
		if not fields.has(c.burn) or FeudMap.block_center(c.burn).distance_to(from) > leash:
			c.burn = Vector2i(-1, -1)
			return false
		var at := FeudMap.block_center(c.burn)
		if c.pos.distance_to(at) > 2.5:
			c.burn_t = 0.0
			_go(c, at, 0.0)
			return true
		c.burn_t += DT
		if c.burn_t >= D.BURN_TIME:
			c.burn_t = 0.0
			_burn(c.burn, c.side)
			c.burn = Vector2i(-1, -1)
		return true
	if not _alive(c.foe):
		c.foe = 0
		return false
	var at := _pos_of(c.foe)
	if at.distance_to(from) > leash + 6.0:
		c.foe = 0
		return false
	var d := c.data()
	var gap := _gap_to(c, c.foe)
	var shoot: float = d.range
	if gap > (shoot if shoot > 0.0 else 0.9):
		_go(c, at, 0.0)
		return true
	if gap < float(c.data().get("hold", 0.0)) and companies.has(c.foe):
		c.foe = 0
		return false
	c.dir = c.dir.slerp((at - c.pos).normalized(), 0.4).normalized() if absf(c.dir.angle_to(at - c.pos)) < 3.0 else (at - c.pos).normalized()
	c.path = PackedVector2Array()
	c.goal = Vector2.INF
	c.fighting = 1.5
	var might := float(d.dps) * c.men / c.men_max * (D.HUNGRY if sides[c.side].hungry and D.is_soldier(c.type) else 1.0)
	might *= 1.0 + D.RANK_GAIN * c.rank
	if D.is_soldier(c.type) and shoot <= 0.0:
		might *= 1.0 + D.CRAFT_GAIN * sides[c.side].craft[D.Craft.BLADES]
	if c.data().has("guns"):
		return true
	if shoot > 0.0:
		if c.cool <= 0.0:
			c.cool = c.data().get("volley", D.VOLLEY)
			_shoot(c.pos, c.foe, might * c.cool, c.type, c.side, c.men, c.id)
		return true
	var foe: Company = companies.get(c.foe)
	if foe != null:
		var dmg := might * DT * D.versus(c.type, foe.type)
		var charge := float(c.data().get("charge", 0.0))
		if charge > 0.0 and c.run >= D.CHARGE_RUN:
			if foe.type == D.Unit.SPEARS and foe.dir.dot((c.pos - foe.pos).normalized()) > 0.3:
				_hurt(c, charge * 0.7, foe.side)   # onto the points
			else:
				dmg += charge * D.versus(c.type, foe.type) * c.men / c.men_max
			events.append([Ev.CHARGE, foe.pos, c.side])
		_hurt(foe, dmg, c.side, c.id)
		if c.data().has("trample"):
			for o in near(foe.pos, float(c.data().trample) + 1.0):
				if o.side != c.side and o != foe:
					_hurt(o, dmg * 0.5, c.side, c.id)
	else:
		_hurt_building(buildings[c.foe], might * DT * float(d.raze))
	c.run = 0.0
	if (ticks + c.id * 3) % 6 == 0:
		events.append([Ev.CLASH, c.pos.lerp(at, 0.5) if foe != null else c.pos + c.dir * 2.0, c.side, foe != null])
	return true

## A Walking Keep shoots at the nearest few, whatever else it does.
func _guns(c: Company) -> void:
	if c.cool > 0.0:
		return
	var foes := near(c.pos, 27.0).filter(func(o: Company) -> bool: return o.side != c.side)
	if foes.is_empty():
		return
	foes.sort_custom(func(a: Company, b: Company) -> bool: return a.pos.distance_squared_to(c.pos) < b.pos.distance_squared_to(c.pos))
	var n: int = c.data().guns
	c.cool = c.data().volley
	c.fighting = 1.5
	for i in mini(n, foes.size()):
		_shoot(c.pos, foes[i].id, float(c.data().dps) * (1.0 + D.RANK_GAIN * c.rank) * c.cool / n, c.type, c.side, 5, c.id)

## Elephants near death: no order reaches them, and they trample whoever is there.
func _wild(c: Company) -> void:
	if c.wind <= 0.0:
		c.wind = 1.0
		c.orders.clear()
		c.foe = 0
		events.append([Ev.WILD, c.pos, c.side])
	if c.path.is_empty() or c.pos.distance_to(c.goal) < 3.0 or c.goal == Vector2.INF:
		c.post = (c.pos + Vector2.from_angle(rng.randf() * TAU) * 22.0).clamp(Vector2(8, 8), FeudMap.SIZE - Vector2(8, 8))
	_go(c, c.post, 0.0)
	c.fighting = 1.5
	for o in near(c.pos, 6.5):
		if o != c:
			_hurt(o, float(c.data().dps) * 0.45 * DT, 1 - o.side)
	_hurt(c, c.hp_max * 0.006 * DT * 10.0 * 0.5, 1 - c.side)   # and soon they lie down

func _blow(c: Company, at: Vector2) -> void:
	if c.wind <= 0.0 and c.pos.distance_to(at) > D.BLOW_REACH:
		if _go(c, at, 0.0):
			_next_order(c)
		return
	if c.wind <= 0.0:
		if sides[c.side].food < D.BLOW_FOOD or c.rest > 0.0:
			_next_order(c)
			return
		sides[c.side].food -= D.BLOW_FOOD
		events.append([Ev.RAISE, at, c.side])
	c.dir = (at - c.pos).normalized() if at.distance_to(c.pos) > 0.5 else c.dir
	c.wind += DT
	if c.wind < D.BLOW_WIND:
		return
	c.wind = 0.0
	c.rest = D.BLOW_REST
	c.fighting = 1.5
	events.append([Ev.BLOW, at, c.side])
	for o: Company in companies.values():
		var d := o.pos.distance_to(at) - o.radius * 0.5
		if o.side != c.side and o.inside == 0 and d < D.BLOW_RADIUS:
			_hurt(o, D.BLOW_HIT * (D.BLOW_LORD if o.type == D.Unit.LORD else 1.0) * lerpf(1.0, 0.6, clampf(d / D.BLOW_RADIUS, 0.0, 1.0)), c.side)
	for b: Building in buildings.values():
		if b.side != c.side and b.gap(at) < D.BLOW_RADIUS * 0.6:
			_hurt_building(b, D.BLOW_HIT * D.BLOW_WALLS)
	_next_order(c)

func _shoot(from: Vector2, target: int, dmg: float, type: int, side: int, men: int, who := 0) -> void:
	var to := _pos_of(target)
	var flight := maxf(0.35, from.distance_to(to) / (18.0 if D.UNITS[type].has("splash") else D.ARROW_SPEED))
	if companies.has(target):
		var t: Company = companies[target]
		if t.moving:   # aimed ahead of a walking company
			to += t.dir * t.speed_now * flight * 0.8
	dmg *= 1.0 + D.CRAFT_GAIN * sides[side].craft[D.Craft.ARROWS]
	arrows.append({"at": time + flight, "target": target, "dmg": dmg, "type": type, "side": side, "pos": to, "who": who})
	events.append([Ev.VOLLEY, from, to, flight, men, side, type])

func _land_arrows() -> void:
	if arrows.is_empty():
		return
	var flying := []
	for a: Dictionary in arrows:
		if float(a.at) > time:
			flying.append(a)
			continue
		var id := int(a.target)
		var splash := float(D.UNITS[a.type].get("splash", 0.0))
		if splash > 0.0:
			events.append([Ev.SHOT, a.pos, a.side, splash])
			for o: Company in near(a.pos, splash + 2.0):
				if o.side != a.side:
					var d := maxf(0.0, o.pos.distance_to(a.pos) - o.radius)
					if d < splash:
						_hurt(o, float(a.dmg) * D.versus(a.type, o.type) * (1.0 - 0.5 * d / splash), int(a.side), int(a.who))
			for b: Building in buildings.values():
				if b.side != a.side and b.gap(a.pos) < splash * 0.5:
					_hurt_building(b, float(a.dmg) * float(D.UNITS[a.type].raze))
			continue
		if companies.has(id) and companies[id].inside == 0:
			var c: Company = companies[id]
			var miss := c.pos.distance_to(a.pos)
			var k := clampf(1.4 - miss / 5.0, 0.25, 1.0) * D.versus(a.type, c.type)
			if map.in_woods(c.pos):
				k *= 0.5
			_hurt(c, float(a.dmg) * k, int(a.side), int(a.who))
		elif buildings.has(id):
			_hurt_building(buildings[id], float(a.dmg) * float(D.UNITS[a.type].raze))
	arrows = flying

func _hurt(c: Company, dmg: float, by: int, who := 0) -> void:
	if D.is_soldier(c.type):
		dmg *= 1.0 - D.RANK_GAIN * c.rank
		dmg *= 1.0 - D.CRAFT_GAIN * sides[c.side].craft[D.Craft.MAIL]
	c.hp -= dmg
	c.fighting = maxf(c.fighting, 1.0)
	var men := clampi(int(ceil(c.hp / c.hp_max * c.men_max)), 0, c.men_max)
	while c.men > men:
		c.men -= 1
		var iron := float(c.data().iron) / c.men_max
		var at := c.pos + Vector2.from_angle(rng.randf() * TAU) * rng.randf() * c.radius
		if iron > 150.0:   # a Great Work bursts apart
			for i in 6:
				_drop_spoils(at + Vector2.from_angle(i * TAU / 6.0) * 4.6, iron * D.SPOILS / 6.0)
			events.append([Ev.WRECK, at, c.side, -1, Vector2i(4, 4)])
			iron *= 0.0
		sides[c.side].stats.lost += float(c.data().iron) / c.men_max
		sides[by].stats.killed += float(c.data().iron) / c.men_max
		if who != 0 and by != c.side:
			_credit(who, float(c.data().iron) / c.men_max)
		events.append([Ev.FALL, at, c.side, c.type, c.dir])
		if iron > 0.0:
			_drop_spoils(at, iron * D.SPOILS)

func _drop_spoils(at: Vector2, iron: float) -> void:
	at = at.clamp(Vector2(2, 2), FeudMap.SIZE - Vector2(2, 2))
	if map.solid(FeudMap.tile(at)):
		at = FeudMap.center(map.open_tile(FeudMap.tile(at), at))
	for p: Dictionary in spoils:
		if (p.pos as Vector2).distance_squared_to(at) < 12.0:
			p.pos = (p.pos as Vector2).lerp(at, iron / (float(p.iron) + iron))
			p.iron = float(p.iron) + iron
			return
	spoils.append({"pos": at, "iron": iron, "seed": rng.randi() % 1000})
	events.append([Ev.SPOILS, at, iron])

func _hurt_building(b: Building, dmg: float) -> void:
	b.hp -= dmg
	b.hurt = 4.0

func _wreck(b: Building) -> void:
	_remove_building(b)
	var iron := float(b.data().iron) * b.progress * D.SPOILS_BUILDING
	if b.type == D.Build.KEEP:
		iron = 400.0
	if iron > 5.0:
		for i in 4:
			_drop_spoils(b.pos + Vector2.from_angle(i * TAU / 4.0 + 0.6) * b.size.x * 0.8, iron / 4.0)
	events.append([Ev.WRECK, b.pos, b.side, b.type, b.size])

func _remove_building(b: Building) -> void:
	buildings.erase(b.id)
	map.set_blocked(b.rect(), false)
	for f in b.fields:
		fields.erase(f)

func _drop_field(f: Vector2i) -> void:
	if fields.has(f):
		var farm: Building = buildings.get(fields[f])
		if farm != null:
			farm.fields.erase(f)
		fields.erase(f)

func _burn(f: Vector2i, by: int) -> void:
	_drop_field(f)
	scorched[f] = time + D.SCORCH
	sides[by].stats.burnt += 1
	events.append([Ev.BURNT, FeudMap.block_center(f), 1 - by, f])

# --- Buildings and the economy -----------------------------------------------------------

func _run_building(b: Building, jobs: Array) -> void:
	b.hurt = maxf(0.0, b.hurt - DT)
	b.cool = maxf(0.0, b.cool - DT)
	if not b.done():
		return
	if not b.queue.is_empty():
		jobs.append(["help", b, float(b.data().labour), null])
	if D.is_farm(b.type) and b.fields.size() < D.field_max(b.type):
		b.grow += DT
		if b.grow >= D.FIELD_TIME:
			_plough(b)
	if float(b.data().dps) > 0.0 and b.cool <= 0.0 and (ticks + b.id) % 3 == 0:
		var best := 0
		var gap: float = b.data().range
		for c: Company in near(b.pos, gap + 6.0):
			if c.side != b.side:
				var d := b.gap(c.pos)
				if d < gap:
					gap = d
					best = c.id
		if best != 0:
			b.cool = D.VOLLEY
			_shoot(b.pos, best, float(b.data().dps) * D.VOLLEY, D.Unit.ARCHERS, b.side, 6)

func _plough(b: Building) -> void:
	var plan := farm_plan(b.tile, [], 1)
	if plan.is_empty():
		b.grow = D.FIELD_TIME * 0.5   # nothing free: look again soon
		return
	b.grow = 0.0
	fields[plan[0]] = b.id
	b.fields.append(plan[0])
	sides[b.side].stats.fields += 1
	events.append([Ev.FIELD, FeudMap.block_center(plan[0]), b.side, plan[0], b.fields.size()])

func _economy(s: Realm, jobs: Array) -> void:
	var iron := 0.0
	var food := 0.0
	for b: Building in buildings.values():
		if b.side != s.id or not b.done():
			continue
		match b.type:
			D.Build.KEEP:
				iron += D.KEEP_IRON
				food += D.KEEP_FOOD
			D.Build.MINE:
				iron += D.MINE_IRON
			D.Build.DEEP:
				iron += D.DEEP_IRON
			D.Build.FARM:
				for f in b.fields:
					food += field_yield(f)
			D.Build.MANOR:
				for f in b.fields:
					food += field_yield(f) * D.MANOR_YIELD
	var stalls := side_buildings(s.id, D.Build.MARKET).filter(func(b: Building) -> bool: return b.done()).size()
	var gap := s.iron / D.IRON_CAP - s.food / D.FOOD_CAP
	# Once begun it goes on until the stores are level.
	s.trade = 0 if stalls == 0 else (1 if gap > (0.02 if s.trade > 0 else D.TRADE_GAP) else (-1 if gap < -(0.02 if s.trade < 0 else D.TRADE_GAP) else 0))
	s.upkeep = army_iron(s.id) / 100.0 * D.UPKEEP
	iron *= s.bonus
	food *= s.bonus
	s.stats.mined += iron * DT
	if s.trade > 0:
		iron -= D.SELL_IRON[0] * stalls
		food += D.SELL_IRON[1] * stalls
	elif s.trade < 0:
		food -= D.SELL_FOOD[0] * stalls
		iron += D.SELL_FOOD[1] * stalls
	s.iron_in = iron
	s.food_in = food
	s.iron += iron * DT
	s.food += (food - s.upkeep) * DT
	s.hungry = s.food <= 0.0 and s.upkeep > 0.0
	s.food = maxf(0.0, s.food)
	# What everyone would use at full speed, then what the stores allow.
	var iron_want := 0.0
	var food_want := 0.0
	var plans := []
	for j: Array in jobs:
		var b: Building = j[1]
		var labour: float = j[2]
		var cost: Dictionary
		if not b.done():
			cost = b.data()
		elif b.hp < b.hp_max - 1.0 and j[3] != null:
			b.hp = minf(b.hp_max, b.hp + b.hp_max * labour * DT / float(b.data().work) * 0.5 if b.type != D.Build.KEEP else b.hp + labour * 3.0 * DT)
			continue
		elif not b.queue.is_empty():
			cost = job(b)
		else:
			continue
		var part := labour * DT / float(cost.work)
		plans.append([b, part, float(cost.iron) * part, float(cost.food) * part])
		iron_want += float(cost.iron) * part
		food_want += float(cost.food) * part
	s.iron_want = iron_want / DT
	s.food_want = food_want / DT
	var ki := 1.0 if iron_want <= s.iron else s.iron / iron_want
	var kf := 1.0 if food_want <= s.food else s.food / food_want
	s.iron_out = 0.0
	s.food_out = 0.0
	for p: Array in plans:
		var b: Building = p[0]
		var k := minf(ki if p[2] > 0.0 else 1.0, kf if p[3] > 0.0 else 1.0)
		s.iron = maxf(0.0, s.iron - p[2] * k)
		s.food = maxf(0.0, s.food - p[3] * k)
		s.iron_out += p[2] * k / DT
		s.food_out += p[3] * k / DT
		if not b.done():
			var before := b.progress
			b.progress = minf(1.0, b.progress + p[1] * k)
			b.hp = minf(b.hp_max, b.hp + b.hp_max * 0.95 * (b.progress - before))
			if b.done():
				_finish(b)
		elif not b.queue.is_empty():
			if not b.rung and b.queue[0] < D.SMITH and D.UNITS[b.queue[0]].has("great"):
				b.rung = true
				events.append([Ev.BELL, b.pos, b.side, b.queue[0]])
			b.train += p[1] * k
			if b.train >= 1.0:
				b.train = 0.0
				b.rung = false
				var type: int = b.queue.pop_front()
				if b.again and type < D.SMITH:
					b.queue.append(type)
				if type >= D.SMITH:
					s.craft[type - D.SMITH] += 1
					events.append([Ev.CRAFT, b.pos, b.side, type - D.SMITH, s.craft[type - D.SMITH]])
				else:
					_muster(b, type)
	s.iron = minf(s.iron, D.IRON_CAP)
	s.food = minf(s.food, D.FOOD_CAP)
	s.spoils_in = lerpf(s.spoils_in, s.spoils_now / DT, 0.15)
	s.spoils_now = 0.0

func _finish(b: Building) -> void:
	if D.is_farm(b.type) and b.fields.size() < D.field_max(b.type):
		_plough(b)
	events.append([Ev.BUILT, b.pos, b.side, b.type, b.id])

func _muster(b: Building, type: int) -> void:
	# Masons stay at the yard: only soldiers march to the rally point.
	var mason := type == D.Unit.MASONS
	var out := b.rally if b.rally != Vector2.INF and not mason else b.pos + (Vector2.RIGHT if b.side == 0 else Vector2.LEFT) * 9.0
	var gate := FeudMap.center(map.open_tile(FeudMap.tile(b.pos), out))
	var c := add_company(b.side, type, gate)
	sides[b.side].stats.trained += 1
	order_move([c.id], out, not mason)
	events.append([Ev.TRAINED, c.pos, c.side, type, c.id])
