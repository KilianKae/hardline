class_name FeudSim
extends RefCounted
## Feudline's rules: a fixed-step simulation without nodes, the same for a match on screen, a
## headless bot match and (later) a host. Sides give orders through the order_* functions, train()
## and set_rally(); step() advances DT seconds and fills `events` for the view.
##
## Sides 0, 2, 4 are one team in the west, 1, 3, 5 the other in the east: (a ^ b) & 1 is 1 for foes.
## A team shares its sight. A realm whose Lord has fallen fights on; a team without Lords has lost.

const D = preload("res://scripts/feud/feud_data.gd")
const DT := 0.1

enum Ev { FALL, VOLLEY, CLASH, CHARGE, BUILT, PLACED, WRECK, FIELD, BURNT, TRAINED, SPOILS, COLLECT, SHOT, OVER, RAISE, BLOW, CRAFT, BELL, WILD, RANK, STRIKE, CAST, RAIN, TOSS, HEAL, LORD, CLEARED }
enum Do { IDLE, MOVE, FIGHT, ATTACK, BUILD, HELP, COLLECT, BLOW, CAST }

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
	var wood_in := 0.0       # the same for food from trees
	var wood_now := 0.0
	var craft := [0, 0, 0]   # the smith's levels: blades, arrows, mail
	var auto := {}           # unit type -> its men use their skill of themselves
	var wits := 1.0          # how often they think of it (a weaker bot's forget)
	var hungry := false
	var lost := false
	var settled := false     # it has had a house
	var stats := {"mined": 0.0, "spoils": 0.0, "lost": 0.0, "killed": 0.0, "stone": 0.0, "wood": 0.0, "trained": 0, "burnt": 0, "fields": 0}

class Unit:
	var id := 0
	var side := 0
	var type := 0
	var pos := Vector2.ZERO
	var dir := Vector2.RIGHT
	var hp := 0.0
	var hp_max := 0.0
	var orders: Array = []    # [{do, pos, target, build, tile, pace}] ; the first is running
	var post := Vector2.ZERO  # where it stands when idle
	var foe := 0              # id of the man or building he fights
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
	var arm := 0.9            # how far a blow reaches
	var horse := false
	var heavy := false
	var fights := true        # masons do not look for a fight, monks for the wounded
	var patient := 0          # the monk: whom he heals
	var hush := 0.0           # seconds until his skill is ready again
	var buff := 0.0           # and how long it still works
	var act := {}             # what holds him just now: a charge {to, dir, left, hit}, a rain {t}
	var still := 0.0          # seconds he has stood: a spearman braces
	var air := 0.0            # seconds until he is on his feet again
	var push := Vector2.ZERO  # the way he flies
	var sturdy := 0.0         # seconds nobody can throw him
	var goad := 0             # who challenged him,
	var goaded := 0.0         # and for how long that holds
	var shot := 0.0           # seconds since an arrow hit, counting down
	var felled := 0.0         # iron of the foes it brought down
	var rank := 0             # 0..3, by that
	var mending := false
	var pile := {}            # the spoils it carries home
	var chop := Vector2i(-1, -1)  # the tile of trees or stones it works on
	var site := 0             # the building it chose to help with, 0: none
	var shun := {}            # sites taken off its chain (site_key): it does not go back to them of its own accord
	var rest := 0.0           # the Lord: seconds until his next great blow
	var wind := 0.0           # seconds the sword has been up
	var aside := 0.0          # seconds it still stands aside after being pushed
	func data() -> Dictionary:
		return D.UNITS[type]
	func braced() -> bool:
		return type == D.Unit.SPEARS and air <= 0.0 and (buff > 0.0 or still >= D.BRACE)
	## How much faster or slower he goes than he is used to.
	func haste() -> float:
		if buff <= 0.0:
			return 1.0
		return 1.45 if type == D.Unit.RIDERS else (0.5 if type == D.Unit.SPEARS else 1.0)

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
	var loops: Array[bool] = []   # beside each on the list: it goes to the end once more when it comes out
	var train := 0.0
	var rung := false         # the bell has told of the Great Work in hand
	var again := false        # whatever is put on the list repeats
	var rally := Vector2.INF
	var fields: Array[Vector2i] = []
	var grow := 0.0
	var cool := 0.0
	var hurt := 0.0
	var sent := 0             # men who went to the gathering place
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

var map := FeudMap.new(0, 1)
var sides: Array[Realm] = []
var units := {}   # id -> Unit
var buildings := {}   # id -> Building
var fields := {}      # block -> id of the farm
var scorched := {}    # block -> time it can be ploughed again
var spoils := []      # [{pos, iron}]
var worked := {}      # tile -> what is left of its trees or stones, once somebody began on them
var cleared := []     # [tile, what it was, who took the last of it], in order: what a client's map must learn
var zones := []       # [{kind, pos, r, side, from, to, power}]: rain, fire, a monk's sanctuary
var arrows := []      # [{at, target, dmg, from, side, pos}]
var events := []
var time := 0.0
var ticks := 0
var winner := -1       # the team (0 west, 1 east) that won
var replica := false   # a client's copy: the host fills it in with what its team may see (feud_wire.gd)
var rng := RandomNumberGenerator.new()
var fog := false      # each side sees only what its own men and houses see
var seen: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]   # per team and block: 0 never, 1 once, 2 now
var met := [{}, {}]   # the enemy buildings each team has seen: they stay on its map
var bare := []        # per side: its last house is gone: the Lord's banner is seen from everywhere
var _late := []       # what happened between two steps, told with the next
var _next := 1
var _piles := 0
var _cells := {}      # square of CELL metres -> the units in it, for finding neighbours
var _fine := {}       # the same in squares of FINE metres, without the big ones: who touches whom
var _big: Array[Unit] = []
var _crowd := {}      # id -> how many fight it hand to hand
var _paths_left := 0  # new paths that may still be found this step: a great army sets off in a wave
const CELL := 10.0
const FINE := 2.8
const BIG := 1.4      # metres; whoever is wider
const PATHS := 14

## `lands`: how many realms fight on each side of the valley.
func start(seed_value := 1, valley := 0, lands := 1) -> void:
	_open(valley, lands)
	rng.seed = seed_value
	for s in sides.size():
		var c := FeudMap.base(s)
		add_unit(s, D.Unit.LORD, FeudMap.center(c))

## An empty valley for a client's copy.
func start_replica(valley: int, lands: int, with_fog: bool) -> void:
	_open(valley, lands)
	replica = true
	fog = with_fog
	if fog:
		for t in 2:
			seen[t].resize(FeudMap.BW * FeudMap.BH)

func _open(valley: int, lands: int) -> void:
	if valley != 0 or lands != FeudMap.lands:
		map = FeudMap.new(valley, lands)
	for s in lands * 2:
		var side := Realm.new()
		side.id = s
		for t: int in D.SKILL:
			side.auto[t] = D.SKILL[t].auto
		sides.append(side)
		bare.append(false)

## Turns the fog of war on, right after start().
func hide() -> void:
	fog = true
	for s in 2:
		seen[s].resize(FeudMap.BW * FeudMap.BH)
		_watch(s)

func _watch(team: int) -> void:
	var grid := seen[team]
	for i in grid.size():
		if grid[i] == 2:
			grid[i] = 1
	var done := {}   # men who stand together see the same
	for c: Unit in units.values():
		if c.side & 1 == team:
			_reveal(grid, done, c.pos, float(c.data().get("sight", D.SIGHT)) + map.outlook(c.pos))
	for s in range(team, sides.size(), 2):
		bare[s] = sides[s].settled
	for b: Building in buildings.values():
		if b.side & 1 == team:
			_reveal(grid, done, b.pos, float(b.data().get("sight", D.SIGHT_HOUSE)) + map.outlook(b.pos) if b.done() else D.SIGHT_SITE)
			bare[b.side] = false
	seen[team] = grid
	for b: Building in buildings.values():
		if b.side & 1 != team and not met[team].has(b.id):
			var half := Vector2(b.size) * FeudMap.TILE * 0.5 - Vector2.ONE * 0.1
			for k: Vector2 in [Vector2.ZERO, Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				if sees(team, b.pos + half * k):
					met[team][b.id] = true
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
	return seen[side & 1][b.y * FeudMap.BW + b.x] == 2

## Has this side ever seen the ground there?
func been(side: int, p: Vector2) -> bool:
	if not fog:
		return true
	var b := Vector2i(p / 4.0).clamp(Vector2i.ZERO, Vector2i(FeudMap.BW - 1, FeudMap.BH - 1))
	return seen[side & 1][b.y * FeudMap.BW + b.x] > 0

func spots(side: int, c: Unit) -> bool:
	return not fog or replica or (c.side ^ side) & 1 == 0 or sees(side, c.pos) or c.type == D.Unit.LORD and bare[c.side]

func knows(side: int, b: Building) -> bool:
	return not fog or replica or (b.side ^ side) & 1 == 0 or met[side & 1].has(b.id)

func side_units(side: int) -> Array:
	return units.values().filter(func(c: Unit) -> bool: return c.side == side)

func side_buildings(side: int, type := -1) -> Array:
	return buildings.values().filter(func(b: Building) -> bool: return b.side == side and (type < 0 or b.type == type))

## The living enemies of a side, all realms of the other team together.
func foe_units(side: int) -> Array:
	return units.values().filter(func(c: Unit) -> bool: return (c.side ^ side) & 1 == 1)

func foe_buildings(side: int, type := -1) -> Array:
	return buildings.values().filter(func(b: Building) -> bool: return (b.side ^ side) & 1 == 1 and (type < 0 or b.type == type))

func lord(side: int) -> Unit:
	for c: Unit in units.values():
		if c.side == side and c.type == D.Unit.LORD:
			return c
	return null

func team_iron(team: int) -> float:
	var sum := 0.0
	for s in range(team, sides.size(), 2):
		sum += army_iron(s)
	return sum

## Iron tied up in living soldiers.
func army_iron(side: int) -> float:
	var sum := 0.0
	for c: Unit in units.values():
		if c.side == side and D.is_soldier(c.type):
			sum += float(c.data().iron)
	return sum

func add_unit(side: int, type: int, pos: Vector2) -> Unit:
	var c := Unit.new()
	c.id = _next
	_next += 1
	c.side = side
	c.type = type
	c.pos = pos
	c.post = pos
	c.dir = Vector2.RIGHT if side & 1 == 0 else Vector2.LEFT
	c.hp_max = c.data().hp
	c.hp = c.hp_max
	c.speed = c.data().speed
	c.radius = c.data().radius
	c.reach = c.data().range
	c.labour = c.data().labour
	c.horse = c.data().horse or c.data().has("wheels")
	c.arm = c.data().get("arm", 0.9)
	c.heavy = c.data().has("heavy")
	c.fights = type != D.Unit.MASONS and type != D.Unit.MONKS
	units[c.id] = c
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
	for c: Unit in units.values():
		if not map.is_open(FeudMap.tile(c.pos)):
			c.pos = FeudMap.center(map.open_tile(FeudMap.tile(c.pos), c.pos))
	return b

# --- Orders ------------------------------------------------------------------------------

## Where an order goes among those a man has: in place of them all, behind them, or right behind
## the one he is at.
enum Place { NOW, LAST, NEXT }

func _give(c: Unit, order: Dictionary, place: int) -> void:
	if place == Place.NOW:
		c.orders.clear()
		c.shun.clear()
		c.foe = 0
		c.burn = Vector2i(-1, -1)
		c.goal = Vector2.INF
		c.path = PackedVector2Array()
		c.pile = {}
		c.chop = Vector2i(-1, -1)
	else:
		_hold_site(c)
	c.site = 0
	if place == Place.NEXT:
		c.orders.insert(mini(1, c.orders.size()), order)
	else:
		c.orders.append(order)

## The same for work on a building, which is on a chain only once: lined up again it stays where
## it is, as the next one it moves up.
func _give_site(c: Unit, order: Dictionary, place: int, type: int, tile: Vector2i) -> void:
	if place != Place.NOW:
		_hold_site(c)
		var i := chain_at(c, type, tile)
		if i == 0 or i > 0 and place == Place.LAST:
			return
		if i > 0:
			c.orders.remove_at(i)
	c.shun.erase(site_key(type, tile))
	_give(c, order, place)

static func site_key(type: int, tile: Vector2i) -> Vector3i:
	return Vector3i(type, tile.x, tile.y)

## Where on his chain the work on this building stands, begun or not. -1: nowhere.
func chain_at(c: Unit, type: int, tile: Vector2i) -> int:
	for i in c.orders.size():
		var o: Dictionary = c.orders[i]
		if int(o.do) == Do.BUILD and int(o.build) == type and o.tile == tile:
			return i
		if int(o.do) == Do.HELP:
			var b: Building = buildings.get(int(o.target))
			if b != null and b.type == type and b.tile == tile:
				return i
	return -1

## Takes one building off the chains of those who have it. Whoever is at it goes on to the next.
func order_cut(ids: Array, type: int, tile: Vector2i) -> void:
	for c in _living(ids):
		var i := chain_at(c, type, tile)
		if i < 0:
			continue
		if i == 0:
			_next_order(c)
		else:
			c.orders.remove_at(i)
		c.site = 0
		c.shun[site_key(type, tile)] = true

## A builder who helps on a half-built site of his own accord: before anything is lined up behind
## it, that site becomes his first order, or he would walk off and leave it.
func _hold_site(c: Unit) -> void:
	var b: Building = buildings.get(c.site)
	if c.orders.is_empty() and c.labour > 0.0 and c.foe == 0 and b != null and b.side == c.side and not b.done():
		c.orders.append({"do": Do.HELP, "target": b.id, "pos": b.pos})
		c.site = 0

## The own building this order is work on, null while it is not begun.
func site_of(side: int, o: Dictionary) -> Building:
	if int(o.do) == Do.HELP:
		return buildings.get(int(o.target))
	if int(o.do) == Do.BUILD:
		for b: Building in buildings.values():
			if b.tile == o.tile and b.type == int(o.build) and b.side == side:
				return b
	return null

## Who stands in front, unless the player turns the ranks. Each kind has a number of its own.
const RANK := {D.Unit.ARMS: 0, D.Unit.BASTION: 1, D.Unit.ELEPHANTS: 2, D.Unit.SPEARS: 3, D.Unit.AXES: 4, D.Unit.KNIGHTS: 5, D.Unit.RIDERS: 6, D.Unit.LORD: 7, D.Unit.ARCHERS: 8, D.Unit.CROSSBOWS: 9, D.Unit.MONKS: 10, D.Unit.TREBUCHET: 11, D.Unit.MASONS: 12, D.Unit.WARWOLF: 13}

## The place of a kind from front to back. `first`: the kind turned to the front; those who stood
## before it go to the back, in their old order (-1: nobody was turned).
static func rank_of(type: int, first := -1) -> int:
	return RANK[type] if first < 0 else posmod(RANK[type] - RANK[first], RANK.size())

## Metres from man to man in a rank: horses need more.
static func spacing(list: Array) -> float:
	var horses := 0
	for c: Unit in list:
		horses += int(c.radius > 1.0)
	return 2.9 if horses * 3 > list.size() else 2.1

## Sends men to `to` in ranks: spears in front, archers behind, or the kind `first` in front.
## `fight` stops for enemies on the way, and keeps the group together.
func order_move(ids: Array, to: Vector2, fight := false, place: int = Place.NOW, first := -1) -> void:
	var list := _living(ids)
	if list.is_empty():
		return
	var mid := _middle(list, place)
	var fwd := (to - mid).normalized()
	if fwd == Vector2.ZERO:
		fwd = Vector2.RIGHT
	var gap := spacing(list)
	_front_to_back(list, first)
	var rows := _rows(list, _rank_width(list.size()), first)
	_left_to_right(list, rows, fwd.orthogonal())
	_march(list, fit(ranks(rows, to, fwd, gap), to, mid, gap), {}, fight, place)

static func _rank_width(n: int) -> int:
	return clampi(int(ceil(sqrt(n * 2.6))), 1, 16)

## The places of ranks with so many men each, the first one at `to`.
static func ranks(rows: PackedInt32Array, to: Vector2, fwd: Vector2, gap := 2.1) -> PackedVector2Array:
	var out := PackedVector2Array()
	var side := fwd.orthogonal()
	for row in rows.size():
		for i in rows[row]:
			var p := to + side * (i - (rows[row] - 1) * 0.5) * gap - fwd * row * gap
			out.append(p.clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3)))
	return out

static func _front_to_back(list: Array[Unit], first: int) -> void:
	list.sort_custom(func(a: Unit, b: Unit) -> bool:
		return rank_of(a.type, first) < rank_of(b.type, first) if a.type != b.type else a.id < b.id)

## How many stand in each rank. A kind begins a rank of its own; only a single man shares one,
## unless the player turned his kind to the front.
static func _rows(list: Array[Unit], wide: int, first: int) -> PackedInt32Array:
	var many := {}
	for c in list:
		many[c.type] = int(many.get(c.type, 0)) + 1
	var out := PackedInt32Array()
	for i in list.size():
		var fresh := i == 0 or out[-1] >= wide
		if not fresh and list[i].type != list[i - 1].type:
			fresh = list[i - 1].type == first or out[-1] > 1 and many[list[i].type] > 1
		if fresh:
			out.append(0)
		out[-1] += 1
	return out

## Within a rank, whoever stands left goes left, so paths do not cross.
static func _left_to_right(list: Array[Unit], rows: PackedInt32Array, along: Vector2) -> void:
	var at := 0
	for n in rows:
		var row := list.slice(at, at + n)
		row.sort_custom(func(a: Unit, b: Unit) -> bool: return a.pos.dot(along) < b.pos.dot(along))
		for c in row:
			list[at] = c
			at += 1

func _march(list: Array[Unit], spots: PackedVector2Array, more: Dictionary, fight: bool, place: int) -> void:
	var pace := INF
	for c in list:
		pace = minf(pace, c.speed)
	for i in list.size():
		var o := {"do": Do.FIGHT if fight else Do.MOVE, "pos": spots[i], "pace": pace if fight else 0.0}
		o.merge(more)
		_give(list[i], o, place)

func _middle(list: Array[Unit], place: int) -> Vector2:
	var mid := Vector2.ZERO
	for c in list:
		mid += _last_place(c, place) / list.size()
	return mid

## Spreads men along a drawn line, soldiers who hold a line in front (or the kind `first`). Each
## kind has ranks of its own, more of them on a short line. They face away from where they come from.
func order_line(ids: Array, line: PackedVector2Array, fight := false, place: int = Place.NOW, first := -1) -> void:
	var plan := line_plan(ids, line, place, first)
	if not plan.is_empty():
		_march(plan.men, fit(plan.spots, plan.middle, plan.from, plan.gap), {"face": plan.face}, fight, place)

## Who would stand where on a line: {men, spots, middle, face, from, gap}, or nothing.
func line_plan(ids: Array, line: PackedVector2Array, place: int = Place.NOW, first := -1) -> Dictionary:
	var list := _living(ids)
	if list.is_empty() or line.size() < 2:
		return {}
	var from := _middle(list, place)
	var gap := spacing(list)
	var length := 0.0
	for i in range(1, line.size()):
		length += line[i].distance_to(line[i - 1])
	var along := line[-1] - line[0]
	var face := along.normalized().orthogonal()
	var middle := _on_line(line, length * 0.5)
	if face.dot(middle - from) < 0.0:
		face = -face
	_front_to_back(list, first)
	var wide := clampi(int(length / gap) + 1, 1, list.size())
	var rows := _rows(list, wide, first)
	_left_to_right(list, rows, along)
	var spots := PackedVector2Array()
	for row in rows.size():
		var n := rows[row]
		for i in n:
			var t := (i + 0.5) / n if n < wide or wide == 1 else float(i) / (wide - 1)
			spots.append((_on_line(line, length * t) - face * row * gap).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3)))
	return {"men": list, "spots": spots, "middle": middle, "face": face, "from": from, "gap": gap}

func _living(ids: Array) -> Array[Unit]:
	var list: Array[Unit] = []
	for id: int in ids:
		if units.has(id):
			list.append(units[id])
	return list

func _last_place(c: Unit, place: int) -> Vector2:
	return c.orders[0 if place == Place.NEXT else -1].get("pos", c.pos) if place != Place.NOW and not c.orders.is_empty() else c.pos

static func _on_line(line: PackedVector2Array, at: float) -> Vector2:
	for i in range(1, line.size()):
		var d := line[i].distance_to(line[i - 1])
		if at <= d and d > 0.0:
			return line[i - 1].lerp(line[i], at / d)
		at -= d
	return line[-1]

## Moves places nobody can stand on (or only across the river) to the nearest free ground by `to`.
func fit(spots: PackedVector2Array, to: Vector2, from: Vector2, gap := 2.1) -> PackedVector2Array:
	var middle := map.open_tile(FeudMap.tile(to), from)
	var near := map.around(middle, 14)
	var apart := gap * gap * 0.7
	var used := {}   # tiles given away already
	var out := PackedVector2Array()
	for p in spots:
		var good := near.has(FeudMap.tile(p))
		for q in out:
			good = good and p.distance_squared_to(q) > apart
		if not good:
			var best := INF
			var at := FeudMap.center(middle)
			for t: Vector2i in near:
				if used.has(t):
					continue
				var c := FeudMap.center(t)
				var d := c.distance_squared_to(p) + c.distance_squared_to(to) * 0.3
				if d >= best:
					continue
				var taken := false
				for q in out:
					if c.distance_squared_to(q) < apart:
						taken = true
						break
				if not taken:
					best = d
					at = c
			p = at
			used[FeudMap.tile(at)] = true
		out.append(p)
	return out

func order_attack(ids: Array, target: int, place: int = Place.NOW) -> void:
	for id: int in ids:
		if units.has(id):
			var c: Unit = units[id]
			if c.type == D.Unit.MONKS:   # he only comes along
				if units.has(target) or buildings.has(target):
					_give(c, {"do": Do.FIGHT, "pos": _pos_of(target), "pace": 0.0}, place)
				continue
			_give(c, {"do": Do.ATTACK, "target": target, "pos": Vector2.ZERO}, place)

func order_build(ids: Array, type: int, at: Vector2i, place: int = Place.NOW) -> void:
	for id: int in ids:
		if units.has(id) and float((units[id] as Unit).data().labour) > 0.0:
			_give_site(units[id], {"do": Do.BUILD, "build": type, "tile": at, "pos": build_center(type, at)}, place, type, at)

func order_help(ids: Array, building: int, place: int = Place.NOW) -> void:
	for id: int in ids:
		if units.has(id) and buildings.has(building) and float((units[id] as Unit).data().labour) > 0.0:
			var c: Unit = units[id]
			var b: Building = buildings[building]
			if (c.side ^ b.side) & 1 == 0:
				_give_site(c, {"do": Do.HELP, "target": building, "pos": b.pos}, place, b.type, b.tile)

## Collects everything of the kinds in `what` (D.Take) within `radius` of `at`, nearest first.
func order_collect(ids: Array, at: Vector2, place: int = Place.NOW, radius := 16.0, what: int = D.Take.SPOILS) -> void:
	for id: int in ids:
		if units.has(id) and float((units[id] as Unit).data().labour) > 0.0:
			_give(units[id], {"do": Do.COLLECT, "pos": at, "radius": radius, "what": what, "skip": {}}, place)

func order_blow(id: int, at: Vector2) -> bool:
	var c: Unit = units.get(id)
	if c == null or c.type != D.Unit.LORD or c.rest > 0.0 or sides[c.side].food < D.BLOW_FOOD:
		return false
	# What he was building or collecting goes on afterwards.
	var rest := c.orders.duplicate()
	_give(c, {"do": Do.BLOW, "pos": at}, Place.NOW)
	for o: Dictionary in rest:
		if int(o.do) in [Do.BUILD, Do.HELP, Do.COLLECT]:
			c.orders.append(o)
	c.wind = 0.0
	return true

func order_stop(ids: Array) -> void:
	for id: int in ids:
		if units.has(id):
			var c: Unit = units[id]
			c.orders.clear()
			c.shun.clear()
			c.foe = 0
			c.burn = Vector2i(-1, -1)
			c.path = PackedVector2Array()
			c.goal = Vector2.INF
			c.pile = {}
			c.chop = Vector2i(-1, -1)
			c.post = c.pos

## `loop`: once out it goes to the end of the list again, for ever. Crafts never do.
## A house still being built takes orders too: it starts on them the moment it stands.
## `next`: ahead of all that waits, behind the one at work.
func train(building: int, type: int, loop := false, next := false) -> bool:
	var b: Building = buildings.get(building)
	if b != null and type >= D.SMITH:
		if b.type != D.Build.SMITHY or craft_no(b.side, type - D.SMITH) != "":
			return false
		_line_up(b, type, false, next)
		return true
	if b == null or not D.TRAINS.has(b.type) or b.queue.size() >= 20 or not type in D.TRAINS[b.type]:
		return false
	_line_up(b, type, loop or b.again, next)
	return true

func _line_up(b: Building, type: int, loop: bool, next: bool) -> void:
	var i := mini(int(b.done()), b.queue.size()) if next else b.queue.size()
	b.queue.insert(i, type)
	b.loops.insert(i, loop)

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
	b.loops.remove_at(index)

## The whole list repeats, or nothing on it; what is ordered later follows suit.
func set_again(building: int, on: bool) -> void:
	if buildings.has(building):
		var b: Building = buildings[building]
		b.again = on
		for i in b.loops.size():
			b.loops[i] = on and b.queue[i] < D.SMITH

func set_rally(building: int, at: Vector2) -> void:
	if buildings.has(building):
		(buildings[building] as Building).rally = at

## Tears down one of your own buildings for all its iron.
func raze_own(building: int) -> void:
	var b: Building = buildings.get(building)
	if b != null:
		sides[b.side].iron = minf(D.IRON_CAP, sides[b.side].iron + float(b.data().iron) * b.progress * 0.8)
		_remove_building(b)
		_late.append([Ev.WRECK, b.pos, b.side, b.type, b.size])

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
			if map.at(t) in [FeudMap.SLOPE, FeudMap.CLIFF]:
				return "Too steep to build"
			if map.at(t) != FeudMap.GRASS:
				return "Needs open ground"
			if map.blocked[y * FeudMap.W + x] != 0:
				return "Something stands here"
			if fields.has(t / 2):
				var owner := (buildings[fields[t / 2]] as Building).side
				if owner != side:
					return "Enemy fields" if (owner ^ side) & 1 == 1 else "Your ally's fields"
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
	events = _late if winner < 0 else []
	_late = []
	if winner >= 0:
		return
	ticks += 1
	time += DT
	var jobs := []   # per side: [kind, object, labour]
	for s in sides:
		jobs.append([])
	_paths_left = PATHS * sides.size() / 2
	_sort_cells()
	if ticks % 3 == 0:
		_count_crowds()
	_run_zones()
	if fog and ticks % 3 == 0:
		_watch(ticks / 3 % 2)
	for c: Unit in units.values():
		_think(c, jobs[c.side])
	_separate()
	for b: Building in buildings.values():
		_run_building(b, jobs[b.side])
	for s in sides:
		_economy(s, jobs[s.id])
	_land_arrows()
	for c: Unit in units.values():
		if c.hp <= 0.0:
			units.erase(c.id)
			if c.type == D.Unit.LORD:
				sides[c.side].lost = true
				events.append([Ev.LORD, c.pos, c.side])
	for b: Building in buildings.values():
		if b.hp <= 0.0:
			_wreck(b)
	for t in 2:
		if winner < 0 and range(t, sides.size(), 2).all(func(s: int) -> bool: return sides[s].lost):
			winner = 1 - t
			events.append([Ev.OVER, winner])

func _count_crowds() -> void:
	_crowd.clear()
	for c: Unit in units.values():
		if c.foe != 0 and c.reach <= 0.0:
			_crowd[c.foe] = int(_crowd.get(c.foe, 0)) + 1

## A wounded man at rest beside a yard is patched up, for a price.
func _mend(c: Unit) -> void:
	c.mending = false
	if c.hp >= c.hp_max or c.fighting > 0.0 or c.type == D.Unit.LORD:
		return
	for b: Building in buildings.values():
		if b.side == c.side and D.TRAINS.has(b.type) and b.done() and b.gap(c.pos) < D.MEND_NEAR + c.radius:
			var s := sides[c.side]
			var part := minf(D.MEND * 4.0 * DT, 1.0 - c.hp / c.hp_max)   # called every 4th tick
			var iron := float(c.data().iron) * part * D.MEND_COST
			var food := float(c.data().food) * part * D.MEND_COST
			if s.iron < iron or s.food < food:
				return
			s.iron -= iron
			s.food -= food
			c.hp = minf(c.hp_max, c.hp + c.hp_max * part)
			c.mending = true
			return

func _credit(id: int, iron: float) -> void:
	var c: Unit = units.get(id)
	if c == null or not D.is_soldier(c.type):
		return
	c.felled += iron
	while c.rank < 3 and c.felled >= float(D.RANK_AT[c.rank]) * float(c.data().iron):
		c.rank += 1
		events.append([Ev.RANK, c.pos, c.side, c.type, c.rank])

func _think(c: Unit, jobs: Array) -> void:
	c.cool = maxf(0.0, c.cool - DT)
	c.rest = maxf(0.0, c.rest - DT)
	c.fighting = maxf(0.0, c.fighting - DT)
	c.hush = maxf(0.0, c.hush - DT)
	c.buff = maxf(0.0, c.buff - DT)
	c.shot = maxf(0.0, c.shot - DT)
	c.sturdy = maxf(0.0, c.sturdy - DT)
	c.goaded = maxf(0.0, c.goaded - DT)
	c.working = false
	c.moving = false
	c.speed_now = 0.0
	if c.type == D.Unit.LORD and c.fighting <= 0.0:
		c.hp = minf(c.hp_max, c.hp + 5.0 * DT)
	if c.air > 0.0:
		_fly(c)
		return
	if not c.act.is_empty() and _acting(c):
		return
	if c.type >= D.Unit.BASTION and c.type <= D.Unit.WARWOLF and c.data().has("guns"):
		_guns(c)
	if c.type == D.Unit.ELEPHANTS and c.hp < c.hp_max * D.WILD:
		_wild(c)
		return
	var order: Dictionary = c.orders[0] if not c.orders.is_empty() else {"do": Do.IDLE}
	var scan := (ticks + c.id) % 4 == 0
	if c.goaded > 0.0 and _alive(c.goad):   # challenged: he sees nobody else
		c.foe = c.goad
		_engage(c, c.pos, INF)
		return
	if scan and c.hush <= 0.0 and D.SKILL.has(c.type) and sides[c.side].auto[c.type]:
		_of_himself(c)
		if not c.act.is_empty():
			return
	if c.type == D.Unit.MONKS and int(order.do) != Do.MOVE and _tend(c, scan):
		return
	match int(order.do):
		Do.IDLE:
			if c.labour > 0.0 and c.foe == 0 and _idle_work(c, jobs, scan):
				return
			if scan:
				_mend(c)
				_look(c, c.post, 13.0)
			if not _engage(c, c.post, maxf(20.0, c.reach)) and c.pos.distance_to(c.post) > (1.0 if c.vel != Vector2.ZERO else 2.4):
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
			if fog and units.has(c.foe) and not spots(c.side, units[c.foe]):   # out of sight: on to where he went
				order.do = Do.FIGHT
				order.pos = (units[c.foe] as Unit).pos
				order.pace = 0.0
				c.foe = 0
				return
			if not _engage(c, c.pos, INF):
				_next_order(c)
		Do.BUILD:
			_do_build(c, order, jobs)
		Do.HELP:
			var b: Building = buildings.get(int(order.target))
			if b == null or not _needs_help(b, b.side == c.side and c.orders.size() == 1):   # a yard needs hands for ever: not with more to do
				_next_order(c)
			elif _reach(c, b):
				jobs.append(["help", b, c.labour, c])
		Do.BLOW:
			_blow(c, order.pos)
		Do.CAST:
			c.foe = 0
			if c.hush > 0.0:
				_next_order(c)
			elif c.pos.distance_to(order.pos) <= float(D.SKILL[c.type].reach):
				var at: Vector2 = order.pos
				_next_order(c)
				_cast(c, at)
			elif _go(c, order.pos, 0.0):
				_next_order(c)
		Do.COLLECT:
			if c.chop.x < 0 and float(c.pile.get("iron", 0.0)) <= 0.01 and not _find_work(c, order):
				_next_order(c)
			elif c.chop.x >= 0:
				_clear(c, order)
			elif not c.pile.is_empty():
				_collect(c, c.pile)

func _next_order(c: Unit) -> void:
	if not c.orders.is_empty():
		var done: Dictionary = c.orders.pop_front()
		if done.has("face"):
			c.dir = done.face
	c.foe = 0
	c.burn = Vector2i(-1, -1)
	c.goal = Vector2.INF
	c.path = PackedVector2Array()
	c.pile = {}
	c.chop = Vector2i(-1, -1)
	c.post = c.pos

func _do_build(c: Unit, order: Dictionary, jobs: Array) -> void:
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
func _idle_work(c: Unit, jobs: Array, scan: bool) -> bool:
	if scan or c.burn.x >= 0:
		c.burn = Vector2i(-1, -1)
	var best: Building = buildings.get(c.site)
	if scan or best != null and not _needs_help(best, false):
		best = null
		var near := 16.0
		for b: Building in buildings.values():
			if b.side == c.side and _needs_help(b, false) and b.hurt <= 0.0 and not c.shun.has(site_key(b.type, b.tile)):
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

func _reach(c: Unit, b: Building) -> bool:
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

## The next thing to collect for an order: a heap (c.pile) or a tile of trees or stones (c.chop).
## False when nothing is left that he could reach.
func _find_work(c: Unit, order: Dictionary) -> bool:
	var what: int = order.what
	var at: Vector2 = order.pos
	var radius: float = order.radius
	var near := INF
	c.pile = _spoils_near(at, radius, c.pos) if what & D.Take.SPOILS else {}
	if not c.pile.is_empty():
		near = c.pos.distance_to(c.pile.pos)
	if what & D.TAKE_ALL == D.Take.SPOILS:
		return not c.pile.is_empty()
	var taken := {}   # better one nobody else is at
	for o: Unit in units.values():
		if o != c and o.side == c.side and o.chop.x >= 0:
			taken[o.chop] = int(taken.get(o.chop, 0)) + 1
	var waits := false
	for t in growth(at, radius, what):
		var d := FeudMap.center(t).distance_to(c.pos) + 4.0 * int(taken.get(t, 0))
		if d >= near or not map.in_reach(t):
			continue
		if order.skip.has(t):   # he did not get there: later once more, but not for ever
			var tries: Array = order.skip[t]
			if tries[0] >= 3:
				continue
			if tries[1] > ticks:
				waits = true
				continue
		near = d
		c.chop = t
	if c.chop.x >= 0:
		c.pile = {}
	return waits or c.chop.x >= 0 or not c.pile.is_empty()

## The tiles with trees or stones, as `what` asks, whose middle lies in the circle.
func growth(at: Vector2, radius: float, what: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var lo := FeudMap.tile(at - Vector2(radius, radius))
	var hi := FeudMap.tile(at + Vector2(radius, radius))
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var g := map.ground[y * FeudMap.W + x]
			if g == FeudMap.WOODS and what & D.Take.TREES or g == FeudMap.ROCK and what & D.Take.STONES:
				if FeudMap.center(Vector2i(x, y)).distance_squared_to(at) <= radius * radius:
					out.append(Vector2i(x, y))
	return out

## Iron (x) and food (y) that a circle holds, as far as `side` knows.
func worth(side: int, at: Vector2, radius: float, what: int) -> Vector2:
	var sum := Vector2.ZERO
	if what & D.Take.SPOILS:
		for p: Dictionary in spoils:
			if (p.pos as Vector2).distance_squared_to(at) <= radius * radius and been(side, p.pos):
				sum.x += float(p.iron)
	for t in growth(at, radius, what):
		if map.at(t) == FeudMap.ROCK:
			sum.x += float(worked.get(t, D.STONE_IRON))
		else:
			sum.y += float(worked.get(t, D.TREE_FOOD))
	return sum

## Fells the trees or breaks the stones of his tile.
func _clear(c: Unit, order: Dictionary) -> void:
	var t := c.chop
	var was := map.at(t)
	if was != FeudMap.WOODS and was != FeudMap.ROCK:   # somebody else was faster
		c.chop = Vector2i(-1, -1)
		return
	var p := FeudMap.center(t)
	if c.pos.distance_to(p) > 3.2:
		if (_go(c, p, 0.0) or c.stuck > 8) and c.pos.distance_to(p) > 3.2:
			order.skip[t] = [int(order.skip.get(t, [0])[0]) + 1, ticks + 30]
			c.chop = Vector2i(-1, -1)
			c.stuck = 0
		return
	var s := sides[c.side]
	var rock := was == FeudMap.ROCK
	var left := float(worked.get(t, D.STONE_IRON if rock else D.TREE_FOOD))
	var take := minf(left, c.labour * (D.STONE_PER_LABOUR if rock else D.TREE_PER_LABOUR) * DT)
	worked[t] = left - take
	if rock:
		s.iron = minf(D.IRON_CAP, s.iron + take)
		s.spoils_now += take
		s.stats.stone += take
	else:
		s.food = minf(D.FOOD_CAP, s.food + take)
		s.wood_now += take
		s.stats.wood += take
	c.dir = (p - c.pos).normalized() if c.pos.distance_to(p) > 0.3 else c.dir
	c.working = true
	c.work_at = p
	if left - take <= 0.01:
		worked.erase(t)
		map.clear(t)
		c.chop = Vector2i(-1, -1)
		cleared.append([t, was, c.side])
		events.append([Ev.CLEARED, p, c.side, t, was])

func _collect(c: Unit, p: Dictionary) -> void:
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
func _go(c: Unit, to: Vector2, pace_limit: float) -> bool:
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
	if again and _paths_left <= 0 and map.walk(c.pos, to, horse) == INF:
		c.moving = true   # next step, then
		return false
	if again:
		if drift > 1.0:
			c.stuck = 0
			c.mark = Vector2.INF
		c.goal = to
		c.path = map.path(c.pos, to, horse)
		if c.path.size() > 1:
			_paths_left -= 1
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
	speed *= map.pace(FeudMap.tile(c.pos), horse) * c.haste()
	c.moving = true
	c.speed_now = speed
	# Getting on? If not for a while: another path, then shoulder through.
	if (ticks + c.id) % 10 == 0:
		if c.mark != Vector2.INF and c.pos.distance_to(c.mark) < speed * 0.3:
			c.stuck += 1
			if last and left < 4.5 and c.stuck > 1:   # somebody stands there: this will do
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
	c.vel = c.vel.move_toward(want, c.speed * (3.5 if c.radius > 1.0 else 6.0) * DT)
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
const AHEAD := 0.9    # seconds a man looks ahead for others

## Sets the turn (and slowing down) that gets on towards `dir` without running into anybody.
func _steer(c: Unit, dir: Vector2, speed: float) -> void:
	c.ease = 1.0
	if c.stuck > 3:
		c.lean = 0.0
		return
	var others: Array[Unit] = []
	var cell := Vector2i(c.pos / CELL)
	var r := c.radius
	var reach := r + 1.4 + speed * AHEAD
	var wide := reach * reach
	for y in range(cell.y - 1, cell.y + 2):
		for x in range(cell.x - 1, cell.x + 2):
			var list: Variant = _cells.get(Vector2i(x, y))
			if list == null:
				continue
			for o: Unit in list:
				var gap := o.pos - c.pos
				if gap.length_squared() > wide or o == c or o.id == c.foe or gap.dot(dir) < 0.0:
					continue
				if (o.side ^ c.side) & 1 == 0 and o.moving and o.vel.dot(dir) > speed * 0.5:   # he goes the same way
					continue
				others.append(o)
				if others.size() > 9:
					break
	if others.is_empty():
		c.lean = 0.0
		return
	var score := -INF
	var turned := 0.0
	for turn: float in TURNS:
		var d := dir.rotated(turn)
		if turn != 0.0 and map.solid_at((c.pos + d * (r + 1.0)).clamp(Vector2.ONE, FeudMap.SIZE - Vector2.ONE)):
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
			elif (o.side ^ c.side) & 1 == 0 and not o.moving and o.foe == 0 and not o.working:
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

## The units within `r` metres of `at` (as they stood when the step began).
func near(at: Vector2, r: float) -> Array[Unit]:
	var out: Array[Unit] = []
	var lo := Vector2i((at - Vector2(r, r)) / CELL)
	var hi := Vector2i((at + Vector2(r, r)) / CELL)
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var list: Variant = _cells.get(Vector2i(x, y))
			if list != null:
				for c: Unit in list:
					if c.pos.distance_squared_to(at) <= r * r:
						out.append(c)
	return out

func _sort_cells() -> void:
	_cells.clear()
	_fine.clear()
	_big.clear()
	for c: Unit in units.values():
		var k := Vector2i(c.pos / CELL)
		if _cells.has(k):
			_cells[k].append(c)
		else:
			_cells[k] = [c]
		if c.radius > BIG:
			_big.append(c)
			continue
		k = Vector2i(c.pos / FINE)
		if _fine.has(k):
			_fine[k].append(c)
		else:
			_fine[k] = [c]

## Men keep off each other, and off walls. Whoever stands idle makes way for whoever walks.
func _separate() -> void:
	_sort_cells()
	for c: Unit in units.values():
		if not c.moving:
			c.run = 0.0
			c.vel = Vector2.ZERO
			c.still += DT
		else:
			c.still = 0.0
	for i in _big.size():
		for o in near(_big[i].pos, _big[i].radius + BIG):
			if o.radius <= BIG:
				_part(_big[i], o)
		for j in range(i + 1, _big.size()):
			_part(_big[i], _big[j])
	for k: Vector2i in _fine:
		var here: Array = _fine[k]
		for i in here.size():
			for j in range(i + 1, here.size()):
				_part(here[i], here[j])
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
			var there: Variant = _fine.get(k + d)
			if there != null:
				for a: Unit in here:
					for b: Unit in there:
						_part(a, b)

func _part(a: Unit, b: Unit) -> void:
	var gap := a.pos - b.pos
	var need := (a.radius + b.radius) * (0.92 if (a.side ^ b.side) & 1 == 0 else 0.85)
	if gap.x > need or gap.x < -need or gap.y > need or gap.y < -need:
		return
	var d := gap.length()
	if d >= need or a.air > 0.0 or b.air > 0.0:
		return
	var off := gap / d if d > 0.01 else Vector2.RIGHT.rotated(a.id * 2.4)
	var push := minf((need - d) * 0.5, 0.32)
	var wa := _gives(a, b)
	var wb := _gives(b, a)
	_shove(a, _aside(off, b) * push * wa if wa > 1.5 else off * push * wa)
	_shove(b, _aside(-off, a) * push * wb if wb > 1.5 else -off * push * wb)

## Out of a walker's way, not along in front of him.
func _aside(off: Vector2, walker: Unit) -> Vector2:
	var way := walker.vel.normalized()
	var side := way.orthogonal() * (1.0 if off.dot(way.orthogonal()) >= 0.0 else -1.0)
	return (off + side * 1.6).normalized()

## How far `c` lets `by` push it: hardly when it fights or works, gladly when it only stands there.
func _gives(c: Unit, by: Unit) -> float:
	if c.radius > BIG or by.radius > BIG:   # an engine goes its way, men step aside
		return 0.15 if c.radius > by.radius else 1.4
	if c.moving:
		return 0.35 if c.stuck > 3 or not by.moving and (by.side ^ c.side) & 1 == 0 and by.fighting <= 0.0 and not by.working else 1.0
	if c.fighting > 0.0 or c.working:
		return 0.2
	# Not for one who only strolls back to his own place, or two would push each other round for ever.
	if by.moving and (by.side ^ c.side) & 1 == 0 and (not by.orders.is_empty() or by.foe != 0):
		c.aside = 1.6
		return 1.7
	return 1.0

func _shove(c: Unit, by: Vector2) -> void:
	var p := (c.pos + by).clamp(Vector2(2, 2), FeudMap.SIZE - Vector2(2, 2))
	if not map.solid_at(p):
		c.pos = p

# --- Fighting ----------------------------------------------------------------------------

func _pos_of(id: int) -> Vector2:
	if units.has(id):
		return (units[id] as Unit).pos
	return (buildings[id] as Building).pos

func _alive(id: int) -> bool:
	return id != 0 and (units.has(id) or buildings.has(id))

func _gap_to(c: Unit, id: int) -> float:
	if units.has(id):
		var o: Unit = units[id]
		return maxf(0.0, c.pos.distance_to(o.pos) - c.radius - o.radius)
	return maxf(0.0, (buildings[id] as Building).gap(c.pos) - c.radius)

## Finds the best enemy in reach of `from`: men before walls, and the ones it is good against.
func _look(c: Unit, from: Vector2, sight: float) -> void:
	if not c.fights:
		c.foe = 0
		return
	var reach := maxf(sight, c.reach + 3.0)
	var hold := float(c.data().get("hold", 0.0))
	if hold > 0.0:   # siege: walls first
		var wall := 0
		var close := INF
		for b: Building in buildings.values():
			if (b.side ^ c.side) & 1 == 1 and knows(c.side, b):
				var d := b.gap(c.pos)
				if d < close and d < c.reach + 2.0:
					close = d
					wall = b.id
		if wall != 0:
			c.foe = wall
			return
	var best := 0
	var score := INF
	for o: Unit in near(from, reach + 2.0):
		if (o.side ^ c.side) & 1 == 0 or hold > 0.0 and o.pos.distance_to(c.pos) < hold or fog and not spots(c.side, o):
			continue
		var s := o.pos.distance_to(c.pos) - D.versus(c.type, o.type) * 4.0
		if c.reach <= 0.0:   # not where his friends already crowd round one
			s += maxf(0.0, float(_crowd.get(o.id, 0)) - 2.0 * o.radius) * 1.5
		if o.id == c.foe:
			s -= 3.0
		if s < score:
			score = s
			best = o.id
	if best == 0 and c.type == D.Unit.RIDERS and c.burn.x < 0:
		c.burn = _field_near(c, from, 14.0)
	if best == 0 and c.burn.x < 0:
		for b: Building in buildings.values():
			if (b.side ^ c.side) & 1 == 1 and b.gap(from) < reach and knows(c.side, b):
				var s := b.gap(c.pos) + (0.0 if b.data().dps == 0.0 else -4.0)
				if s < score:
					score = s
					best = b.id
	if best != 0:
		c.burn = Vector2i(-1, -1)
	c.foe = best

func _field_near(c: Unit, from: Vector2, radius: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var near := INF
	for f: Vector2i in fields:
		if ((buildings[fields[f]] as Building).side ^ c.side) & 1 == 0:
			continue
		var p := FeudMap.block_center(f)
		if p.distance_to(from) <= radius:
			var d := p.distance_to(c.pos)
			if d < near:
				near = d
				best = f
	return best

## Fights its foe, or burns its field. False when there is nothing to do.
func _engage(c: Unit, from: Vector2, leash: float) -> bool:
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
	var shoot := c.reach + map.reach_over(c.pos, at) if c.reach > 0.0 else 0.0   # farther from a hill
	if gap > (shoot if shoot > 0.0 else c.arm):
		_go(c, at, 0.0)
		return true
	if gap < float(c.data().get("hold", 0.0)) and units.has(c.foe):
		c.foe = 0
		return false
	c.dir = c.dir.slerp((at - c.pos).normalized(), 0.4).normalized() if absf(c.dir.angle_to(at - c.pos)) < 3.0 else (at - c.pos).normalized()
	c.path = PackedVector2Array()
	c.goal = Vector2.INF
	c.fighting = 1.5
	if d.has("guns") or c.cool > 0.0:
		return true
	c.cool = float(d.swing) * (0.62 if c.type == D.Unit.CROSSBOWS and c.buff > 0.0 else 1.0)
	var foe: Unit = units.get(c.foe)
	if shoot > 0.0:
		c.cool *= rng.randf_range(0.92, 1.08)   # a line does not shoot as one man for long
		_shoot(c.pos, c.foe, _might(c), c.type, c.side, 1, c.id)
		return true
	events.append([Ev.STRIKE, c.pos, c.id, c.side])
	if foe == null:
		_hurt_building(buildings[c.foe], _might(c) * raze(c.type, buildings[c.foe]))
		events.append([Ev.CLASH, c.pos + c.dir * 1.2, c.side, false])
		return true
	var hit := _might(c) * D.versus(c.type, foe.type)
	var charge := float(d.get("charge", 0.0))
	if charge > 0.0 and (c.run >= D.CHARGE_RUN or c.type == D.Unit.RIDERS and c.buff > 0.0):
		events.append([Ev.CHARGE, foe.pos, c.side])
		if foe.braced() and (foe.buff > 0.0 or _faces(foe, c.pos)):
			_hurt(c, charge * D.BRACE_BACK, foe.side, foe.id)   # onto the points
			_toss(c, c.pos - foe.pos, 3.0)
			return true
		hit += charge * D.versus(c.type, foe.type)
		_toss(foe, foe.pos - c.pos, 5.0)
	c.run = 0.0
	if not _faces(foe, c.pos, -0.35):
		hit *= D.REAR
	_hurt(foe, hit, c.side, c.id)
	events.append([Ev.CLASH, c.pos.lerp(foe.pos, 0.6), c.side, true])
	if d.has("trample"):
		for o in near(foe.pos, float(d.trample) + 1.0):
			if (o.side ^ c.side) & 1 == 1 and o != foe:
				_hurt(o, hit * 0.5, c.side, c.id)
				if not o.braced():
					_toss(o, o.pos - c.pos, 6.0)
		if not foe.braced():
			_toss(foe, foe.pos - c.pos, 6.0)
	elif d.has("cleave"):
		var more: int = d.cleave
		for o in near(c.pos, c.radius + c.arm + 1.0):
			if more > 0 and (o.side ^ c.side) & 1 == 1 and o != foe and c.dir.dot((o.pos - c.pos).normalized()) > 0.1:
				more -= 1
				_hurt(o, _might(c) * 0.5 * D.versus(c.type, o.type), c.side, c.id)
	return true

## Does he look that way? At -0.35 everything but his back counts.
static func _faces(c: Unit, at: Vector2, how := 0.3) -> bool:
	return c.dir.dot((at - c.pos).normalized()) > how

## What a blow of his does, before whom it meets.
func _might(c: Unit) -> float:
	var might := float(c.data().hit) * (1.0 + D.RANK_GAIN * c.rank)
	if D.is_soldier(c.type):
		if sides[c.side].hungry:
			might *= D.HUNGRY
		if c.reach <= 0.0:
			might *= 1.0 + D.CRAFT_GAIN * sides[c.side].craft[D.Craft.BLADES]
	return might

## Throws a man off his feet, `far` metres.
func _toss(c: Unit, way: Vector2, far: float) -> void:
	if c.heavy or c.sturdy > 0.0 or c.air > 0.0 or c.type == D.Unit.ARMS and c.buff > 0.0:
		return
	c.air = D.TOSS
	c.sturdy = D.TOSS + D.STURDY
	c.push = (way.normalized() if way.length() > 0.01 else Vector2.RIGHT) * far / (D.TOSS * 0.55)
	c.act = {}
	c.run = 0.0
	c.vel = Vector2.ZERO
	c.path = PackedVector2Array()
	c.goal = Vector2.INF
	events.append([Ev.TOSS, c.pos, c.id])

func _fly(c: Unit) -> void:
	c.air = maxf(0.0, c.air - DT)
	c.fighting = maxf(c.fighting, 0.5)
	if c.air > D.TOSS * 0.45:
		_shove(c, c.push * DT)
	if c.air <= 0.0 and c.orders.is_empty():
		c.post = c.pos

# --- Skills ------------------------------------------------------------------------------

func order_auto(side: int, type: int, on: bool) -> void:
	sides[side].auto[type] = on

## Tells men of one kind to use their skill, at `at` where it needs a place. Returns how many can.
func order_cast(ids: Array, type: int, at := Vector2.INF) -> int:
	var n := 0
	var spot := at
	var lanes := charge_lanes(ids, at) if type == D.Unit.KNIGHTS else {}
	for c in _living(ids):
		at = lanes.get(c.id, spot)
		if c.type != type or c.hush > 0.0 or c.air > 0.0 or not c.act.is_empty():
			continue
		if D.SKILL[type].at != "ground" or c.pos.distance_to(at) <= float(D.SKILL[type].reach):
			n += int(_cast(c, at))
		else:   # closer first, then on with what he was at
			var rest := c.orders.duplicate()
			_give(c, {"do": Do.CAST, "pos": at}, Place.NOW)
			c.orders.append_array(rest)
			n += 1
	return n

## Knights ride side by side, not all at one point: {id: where his lane ends}.
func charge_lanes(ids: Array, at: Vector2) -> Dictionary:
	var riders := _living(ids).filter(func(c: Unit) -> bool: return c.type == D.Unit.KNIGHTS and c.hush <= 0.0)
	var mid := Vector2.ZERO
	for c: Unit in riders:
		mid += c.pos / riders.size()
	var across := (at - mid).normalized().orthogonal()
	var lanes := {}
	for c: Unit in riders:   # those far apart close up on the way
		lanes[c.id] = at + across * clampf((c.pos - mid).dot(across), riders.size() * -1.5, riders.size() * 1.5)
	return lanes

func _cast(c: Unit, at := Vector2.INF) -> bool:
	var k: Dictionary = D.SKILL[c.type]
	match c.type:
		D.Unit.SPEARS, D.Unit.CROSSBOWS, D.Unit.RIDERS:
			c.buff = k.last
		D.Unit.ARCHERS:
			c.act = {"t": float(k.last)}
			c.dir = (at - c.pos).normalized()
			_rain(c, at)
		D.Unit.AXES:
			var prey := _axe_prey(c)
			if prey == null:
				return false
			c.dir = (prey.pos - c.pos).normalized()
			arrows.append({"at": time + c.pos.distance_to(prey.pos) / 20.0, "target": prey.id, "dmg": D.AXE_HIT * (1.0 + D.RANK_GAIN * c.rank), "type": c.type, "side": c.side, "pos": prey.pos, "who": c.id, "from": c.pos})
			events.append([Ev.VOLLEY, c.pos, prey.pos, c.pos.distance_to(prey.pos) / 20.0, 1, c.side, c.type, c.id])
		D.Unit.ARMS:
			c.buff = k.last
			for o in near(c.pos, float(k.radius)):
				if (o.side ^ c.side) & 1 == 1 and o.type != D.Unit.LORD and not o.data().has("great") and o.fights:
					o.goad = c.id
					o.goaded = k.last
		D.Unit.KNIGHTS:
			var way := at - c.pos
			if way.length() < 3.0:
				return false
			c.act = {"dir": way.normalized(), "left": minf(way.length() + 3.0, float(k.reach)), "hit": {}}
			c.path = PackedVector2Array()
			c.goal = Vector2.INF
		D.Unit.TREBUCHET:
			c.act = {"t": 0.8}
			c.dir = (at - c.pos).normalized()
			var flight := maxf(0.6, c.pos.distance_to(at) / 18.0)
			zones.append({"kind": D.Unit.TREBUCHET, "pos": at, "r": float(k.radius), "side": c.side, "from": time + flight, "to": time + flight + float(k.last), "power": 1, "who": c.id})
			events.append([Ev.VOLLEY, c.pos, at, flight, 1, c.side, c.type, c.id])
			c.cool = c.data().swing
		D.Unit.MONKS:
			zones.append({"kind": D.Unit.MONKS, "pos": c.pos, "r": float(k.radius), "side": c.side, "from": time, "to": time + float(k.last), "power": 1, "who": c.id})
	c.hush = k.rest
	events.append([Ev.CAST, c.pos, c.side, c.type, c.id])
	return true

func _axe_prey(c: Unit) -> Unit:
	var most: float = D.SKILL[D.Unit.AXES].reach
	var foe: Unit = units.get(c.foe)
	if foe != null and (foe.side ^ c.side) & 1 == 1 and foe.pos.distance_to(c.pos) < most:
		return foe
	var best: Unit = null
	for o in near(c.pos, most):
		if (o.side ^ c.side) & 1 == 1 and spots(c.side, o) and (best == null or o.pos.distance_squared_to(c.pos) < best.pos.distance_squared_to(c.pos)):
			best = o
	return best

## Archers who aim at the same place make one rain, only thicker.
func _rain(c: Unit, at: Vector2) -> void:
	var k: Dictionary = D.SKILL[D.Unit.ARCHERS]
	events.append([Ev.RAIN, at, c.pos, c.side, k.radius])
	for z: Dictionary in zones:
		if z.kind == D.Unit.ARCHERS and z.side == c.side and float(z.from) > time - 0.4 and (z.pos as Vector2).distance_to(at) < 3.0:
			z.power = mini(int(z.power) + 1, D.RAIN_MOST)
			return
	zones.append({"kind": D.Unit.ARCHERS, "pos": at, "r": float(k.radius), "side": c.side, "from": time + 0.9, "to": time + 0.9 + 2.5, "power": 1, "who": c.id})

func _run_zones() -> void:
	if zones.is_empty():
		return
	zones = zones.filter(func(z: Dictionary) -> bool: return float(z.to) > time)
	if ticks % 5 != 0:
		return
	for z: Dictionary in zones:
		if float(z.from) > time or z.kind == D.Unit.MONKS:
			continue
		var fire: bool = z.kind == D.Unit.TREBUCHET
		for o in near(z.pos, float(z.r) + 0.4):
			if (o.side ^ int(z.side)) & 1 == 0:
				continue
			if fire:
				_hurt(o, D.FIRE_HIT, z.side, z.who)
			else:
				var hit: float = D.RAIN_HIT * int(z.power) * (1.0 + D.CRAFT_GAIN * sides[z.side].craft[D.Craft.ARROWS]) * minf(1.0, D.versus(D.Unit.ARCHERS, o.type))
				hit *= 1.0 - float(o.data().get("shield", 0.0)) * 0.5   # they come from above
				if o.buff > 0.0 and o.type in [D.Unit.SPEARS, D.Unit.CROSSBOWS]:
					hit *= D.WALLED
				if map.in_woods(o.pos):
					hit *= 0.5
				o.shot = 1.0
				_hurt(o, hit, z.side, z.who)
		if fire:
			for b: Building in buildings.values():
				if (b.side ^ int(z.side)) & 1 == 1 and b.gap(z.pos) < float(z.r):
					_hurt_building(b, D.FIRE_HIT * 3.0)
			for f: Vector2i in fields.keys():
				if ((buildings[fields[f]] as Building).side ^ int(z.side)) & 1 == 1 and FeudMap.block_center(f).distance_to(z.pos) < float(z.r):
					_burn(f, z.side)

## A charge or a rain in hand. False once it is over.
func _acting(c: Unit) -> bool:
	if c.act.has("t"):
		c.act.t = float(c.act.t) - DT
		c.fighting = 1.0
		if float(c.act.t) <= 0.0:
			c.act = {}
		return true
	var dir: Vector2 = c.act.dir
	var step := D.RIDE_SPEED * DT * maxf(0.55, map.pace(FeudMap.tile(c.pos), true))
	var to := (c.pos + dir * step).clamp(Vector2(2, 2), FeudMap.SIZE - Vector2(2, 2))
	c.act.left = float(c.act.left) - step
	if map.solid_at(to) or float(c.act.left) <= 0.0:
		c.act = {}
		c.foe = 0
		if c.orders.is_empty():
			c.post = c.pos
		return false
	c.pos = to
	c.dir = dir
	c.vel = dir * D.RIDE_SPEED
	c.moving = true
	c.speed_now = D.RIDE_SPEED
	c.fighting = 1.0
	c.run += step
	for o in near(c.pos, c.radius + 1.3):
		if (o.side ^ c.side) & 1 == 0 or c.act.hit.has(o.id) or (o.pos - c.pos).dot(dir) < -0.5:
			continue
		c.act.hit[o.id] = true
		events.append([Ev.CHARGE, o.pos, c.side])
		if o.braced() and (o.buff > 0.0 or _faces(o, c.pos)):
			_hurt(c, D.RIDE_BACK * (1.0 + D.RANK_GAIN * o.rank), o.side, o.id)
			c.act = {}
			_toss(c, -dir, 3.0)
			return true
		_hurt(o, D.RIDE_HIT * D.versus(c.type, o.type) * (1.0 + D.RANK_GAIN * c.rank), c.side, c.id)
		if o.heavy:   # he stops at that
			c.act = {}
			return true
		_toss(o, dir + dir.orthogonal() * signf(dir.cross(o.pos - c.pos) + 0.01) * 1.4, 5.5)
	return true

## When a man thinks of his skill himself.
func _of_himself(c: Unit) -> void:
	if sides[c.side].wits < 1.0 and rng.randf() > sides[c.side].wits * 0.25:
		return
	var foe: Unit = units.get(c.foe)
	var marching := not c.orders.is_empty() and int(c.orders[0].do) == Do.MOVE
	match c.type:
		D.Unit.SPEARS:
			if c.shot > 0.0 and not marching:
				_cast(c)
				return
			for o in near(c.pos, 11.0):
				if (o.side ^ c.side) & 1 == 1 and o.radius > 1.0 and o.moving and not _faces(c, o.pos) and (c.pos - o.pos).dot(o.vel) > 0.0:
					_cast(c)
					return
		D.Unit.CROSSBOWS:
			if marching or c.foe == 0 or c.fighting <= 0.0 or c.pos.distance_to(_pos_of(c.foe) if _alive(c.foe) else c.pos) < 6.0:
				return
			_cast(c)
		D.Unit.ARCHERS:
			if foe == null or marching or foe.pos.distance_to(c.pos) > 24.0:
				return
			var n := 0
			for o in near(foe.pos, 4.5):
				if (o.side ^ c.side) & 1 == 1:
					n += 1 if not o.moving else 0
			if n >= 4:
				_cast(c, foe.pos)
		D.Unit.AXES:
			if foe != null and not marching:
				_cast(c)
		D.Unit.RIDERS:
			if foe != null and foe.reach > 0.0 and foe.pos.distance_to(c.pos) > 7.0 and foe.pos.distance_to(c.pos) < 24.0 or marching and c.shot > 0.0 and c.hp < c.hp_max * 0.6:
				_cast(c)
		D.Unit.ARMS:
			var n := 0
			for o in near(c.pos, 6.5):
				n += int((o.side ^ c.side) & 1 == 1 and o.fights)
			if n >= 3 and not marching:
				_cast(c)
		D.Unit.KNIGHTS:
			if foe == null or marching:
				return
			var d := foe.pos.distance_to(c.pos)
			if d < 7.0 or d > 24.0 or foe.type == D.Unit.SPEARS or not map.no_wall(c.pos, foe.pos):
				return
			var dir := (foe.pos - c.pos) / d
			for o in near(c.pos + dir * d * 0.5, d * 0.5 + 2.0):   # no points in the way
				if (o.side ^ c.side) & 1 == 1 and o.braced() and absf(dir.cross(o.pos - c.pos)) < 2.4 and (o.buff > 0.0 or _faces(o, c.pos)):
					return
			_cast(c, foe.pos)
		D.Unit.TREBUCHET:
			if foe == null or foe.moving or foe.pos.distance_to(c.pos) < 12.0 or foe.pos.distance_to(c.pos) > c.reach:
				return
			var n := 0
			for o in near(foe.pos, 4.5):
				n += int((o.side ^ c.side) & 1 == 1)
			if n >= 4:
				_cast(c, foe.pos)
		D.Unit.MONKS:
			var n := 0
			for o in near(c.pos, 6.0):
				n += int((o.side ^ c.side) & 1 == 0 and o.fighting > 0.5 and o.fights and o.hp < o.hp_max * 0.85)
			if n >= 4:
				_cast(c)

## The monk sees to the worst hurt close by. False when all are well.
func _tend(c: Unit, scan: bool) -> bool:
	if scan:
		c.patient = 0
		var worst := 0.97
		for o in near(c.pos, 14.0):
			if (o.side ^ c.side) & 1 == 0 and o != c and o.air <= 0.0 and not o.data().has("great") and o.type != D.Unit.TREBUCHET:
				var share := o.hp / o.hp_max + o.pos.distance_to(c.pos) * 0.012
				if share < worst:
					worst = share
					c.patient = o.id
	var p: Unit = units.get(c.patient)
	if p == null or p.hp >= p.hp_max:
		c.patient = 0
		return false
	if p.pos.distance_to(c.pos) > c.reach:
		_go(c, p.pos, 0.0)
		return true
	c.path = PackedVector2Array()
	c.goal = Vector2.INF
	c.dir = (p.pos - c.pos).normalized() if p.pos.distance_to(c.pos) > 0.1 else c.dir
	p.hp = minf(p.hp_max, p.hp + float(c.data().heal) * (1.0 + D.RANK_GAIN * c.rank) * DT)
	c.working = true
	c.work_at = p.pos
	if scan:
		events.append([Ev.HEAL, p.pos, c.pos, c.side])
	return true

# --- Great Works, and what flies ---------------------------------------------------------

## A Walking Keep shoots at the nearest few, whatever else it does.
func _guns(c: Unit) -> void:
	if c.cool > 0.0:
		return
	var foes := near(c.pos, 27.0).filter(func(o: Unit) -> bool: return (o.side ^ c.side) & 1 == 1)
	if foes.is_empty():
		return
	foes.sort_custom(func(a: Unit, b: Unit) -> bool: return a.pos.distance_squared_to(c.pos) < b.pos.distance_squared_to(c.pos))
	var n: int = c.data().guns
	c.cool = c.data().swing
	c.fighting = 1.5
	for i in mini(n, foes.size()):
		_shoot(c.pos, foes[i].id, _might(c), c.type, c.side, 2, c.id)

## Elephants near death: no order reaches them, and they trample whoever is there.
func _wild(c: Unit) -> void:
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
			_hurt(o, 100.0 * DT, o.side ^ 1)
			_toss(o, o.pos - c.pos, 5.0)
	_hurt(c, c.hp_max * 0.006 * DT * 10.0 * 0.5, c.side ^ 1)   # and soon they lie down

func _blow(c: Unit, at: Vector2) -> void:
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
	for o: Unit in units.values():
		var d := o.pos.distance_to(at) - o.radius * 0.5
		if (o.side ^ c.side) & 1 == 1 and d < D.BLOW_RADIUS:
			_hurt(o, D.BLOW_HIT * (D.BLOW_LORD if o.type == D.Unit.LORD else 1.0) * lerpf(1.0, 0.6, clampf(d / D.BLOW_RADIUS, 0.0, 1.0)), c.side, c.id)
			_toss(o, o.pos - at, 6.5)
	for b: Building in buildings.values():
		if (b.side ^ c.side) & 1 == 1 and b.gap(at) < D.BLOW_RADIUS * 0.6:
			_hurt_building(b, D.BLOW_HIT * D.BLOW_WALLS)
	_next_order(c)

func _shoot(from: Vector2, target: int, dmg: float, type: int, side: int, men: int, who := 0) -> void:
	var to := _pos_of(target)
	var flight := maxf(0.35, from.distance_to(to) / (18.0 if D.UNITS[type].has("splash") else D.ARROW_SPEED))
	if units.has(target):
		var t: Unit = units[target]
		if t.moving:   # aimed ahead of a walking man
			to += t.dir * t.speed_now * flight * 0.9
	dmg *= 1.0 + D.CRAFT_GAIN * sides[side].craft[D.Craft.ARROWS]
	arrows.append({"at": time + flight, "target": target, "dmg": dmg, "type": type, "side": side, "pos": to, "who": who, "from": from})
	events.append([Ev.VOLLEY, from, to, flight, men, side, type, who])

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
			for o: Unit in near(a.pos, splash + 2.0):
				if (o.side ^ int(a.side)) & 1 == 1:
					var d := maxf(0.0, o.pos.distance_to(a.pos) - o.radius)
					if d < splash:
						_hurt(o, float(a.dmg) * D.versus(a.type, o.type) * (1.0 - 0.5 * d / splash), int(a.side), int(a.who))
						_toss(o, o.pos - (a.pos as Vector2), 4.0)
			for b: Building in buildings.values():
				if (b.side ^ int(a.side)) & 1 == 1 and b.gap(a.pos) < splash * 0.5:
					_hurt_building(b, float(a.dmg) * raze(a.type, b))
			continue
		if units.has(id) or not buildings.has(id):
			var c: Unit = units.get(id)
			if c == null or c.pos.distance_to(a.pos) > c.radius + 1.0:   # he is gone: whoever stands there now
				c = null
				for o in near(a.pos, 1.3):
					if (o.side ^ int(a.side)) & 1 == 1:
						c = o
						break
				if c == null:
					continue
			_arrow_hits(c, a, 1.0)
			var on := float(D.UNITS[a.type].get("pierce", 0.0))
			if on > 0.0:
				var way := ((a.pos as Vector2) - (a.from as Vector2)).normalized()
				for o in near((a.pos as Vector2) + way * on * 0.5, on * 0.5 + 1.0):
					if o != c and (o.side ^ int(a.side)) & 1 == 1 and (o.pos - a.pos).dot(way) > 0.0 and absf(way.cross(o.pos - a.pos)) < o.radius + 0.35:
						_arrow_hits(o, a, 0.55)
		elif buildings.has(id):
			_hurt_building(buildings[id], float(a.dmg) * raze(a.type, buildings[id]))
	arrows = flying

func _arrow_hits(c: Unit, a: Dictionary, k: float) -> void:
	var from: Vector2 = a.from
	k *= D.versus(a.type, c.type)
	c.shot = 1.0
	if a.type != D.Unit.AXES:
		if c.buff > 0.0 and c.type in [D.Unit.SPEARS, D.Unit.CROSSBOWS]:
			k *= D.WALLED
		elif a.type != D.Unit.CROSSBOWS and _faces(c, from, 0.2):
			k *= 1.0 - float(c.data().get("shield", 0.0))
		elif not _faces(c, from, -0.35):
			k *= D.REAR
	if map.in_woods(c.pos):
		k *= 0.5
	_hurt(c, float(a.dmg) * k, int(a.side), int(a.who))

func _hurt(c: Unit, dmg: float, by: int, who := 0) -> void:
	if c.hp <= 0.0:
		return
	if D.is_soldier(c.type):
		dmg *= 1.0 - D.RANK_GAIN * c.rank
		dmg *= 1.0 - D.CRAFT_GAIN * sides[c.side].craft[D.Craft.MAIL]
	if c.type == D.Unit.ARMS and c.buff > 0.0:
		dmg *= D.GUARDED
	else:
		for z: Dictionary in zones:
			if z.kind == D.Unit.MONKS and (int(z.side) ^ c.side) & 1 == 0 and (z.pos as Vector2).distance_squared_to(c.pos) < float(z.r) * float(z.r):
				dmg *= D.GUARDED
				break
	c.hp -= dmg
	c.fighting = maxf(c.fighting, 1.0)
	if c.hp > 0.0:
		return
	var iron := float(c.data().iron)
	sides[c.side].stats.lost += iron
	sides[by].stats.killed += iron
	if who != 0 and (by ^ c.side) & 1 == 1:
		_credit(who, iron)
	events.append([Ev.FALL, c.pos, c.side, c.type, c.dir])
	if c.data().has("great"):   # a Great Work bursts apart
		for i in 6:
			_drop_spoils(c.pos + Vector2.from_angle(i * TAU / 6.0) * 4.6, iron * D.SPOILS / 6.0)
		events.append([Ev.WRECK, c.pos, c.side, -1, Vector2i(4, 4)])
	else:
		_drop_spoils(c.pos, iron * D.SPOILS)

func _drop_spoils(at: Vector2, iron: float) -> void:
	at = at.clamp(Vector2(2, 2), FeudMap.SIZE - Vector2(2, 2))
	if map.solid(FeudMap.tile(at)):
		at = FeudMap.center(map.open_tile(FeudMap.tile(at), at))
	for p: Dictionary in spoils:
		if (p.pos as Vector2).distance_squared_to(at) < 9.0:
			p.pos = (p.pos as Vector2).lerp(at, iron / (float(p.iron) + iron))
			p.iron = float(p.iron) + iron
			return
	_piles += 1
	spoils.append({"id": _piles, "pos": at, "iron": iron, "seed": rng.randi() % 1000})
	events.append([Ev.SPOILS, at, iron])

## The share of a soldier's blow or shot that tells on this house.
static func raze(type: int, b: Building) -> float:
	return maxf(float(D.UNITS[type].raze), float(b.data().get("frail", 0.0)))

func _hurt_building(b: Building, dmg: float) -> void:
	b.hp -= dmg
	b.hurt = 4.0

func _wreck(b: Building) -> void:
	_remove_building(b)
	var iron := float(b.data().iron) * b.progress * D.SPOILS_BUILDING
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
	var whose := (buildings[fields[f]] as Building).side
	_drop_field(f)
	scorched[f] = time + D.SCORCH
	sides[by].stats.burnt += 1
	events.append([Ev.BURNT, FeudMap.block_center(f), whose, f])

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
		var foes := []
		for c: Unit in near(b.pos, float(b.data().range) + 10.0):
			if (c.side ^ b.side) & 1 == 1 and c.air <= 0.0 and b.gap(c.pos) < float(b.data().range) + map.reach_over(b.pos, c.pos):
				foes.append([b.gap(c.pos), c.id])
		if not foes.is_empty():
			foes.sort()
			b.cool = D.VOLLEY
			var bows: int = b.data().bows
			for i in bows:   # few foes get several arrows each
				_shoot(b.pos, foes[i % foes.size()][1], float(b.data().dps) * D.VOLLEY / bows, D.Unit.ARCHERS, b.side, 2)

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
	if not s.lost:
		iron += D.LORD_IRON
		food += D.LORD_FOOD
	for b: Building in buildings.values():
		if b.side != s.id or not b.done():
			continue
		match b.type:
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
			b.hp = minf(b.hp_max, b.hp + b.hp_max * labour * DT / float(b.data().work) * 0.5)
			continue
		elif not b.queue.is_empty():
			cost = job(b)
		else:
			continue
		var part := labour * DT / float(cost.work)
		plans.append([b, part, float(cost.iron) * part, float(cost.food) * part, not b.done()])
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
		if p[4]:   # work on the walls; with several builders one may finish them before the others' turn
			if b.done():
				continue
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
				if b.loops.pop_front():
					b.queue.append(type)
					b.loops.append(true)
				if type >= D.SMITH:
					s.craft[type - D.SMITH] += 1
					events.append([Ev.CRAFT, b.pos, b.side, type - D.SMITH, s.craft[type - D.SMITH]])
				else:
					_muster(b, type)
	s.iron = minf(s.iron, D.IRON_CAP)
	s.food = minf(s.food, D.FOOD_CAP)
	s.spoils_in = lerpf(s.spoils_in, s.spoils_now / DT, 0.15)
	s.spoils_now = 0.0
	s.wood_in = lerpf(s.wood_in, s.wood_now / DT, 0.15)
	s.wood_now = 0.0

func _finish(b: Building) -> void:
	sides[b.side].settled = true
	if D.is_farm(b.type) and b.fields.size() < D.field_max(b.type):
		_plough(b)
	events.append([Ev.BUILT, b.pos, b.side, b.type, b.id])

func _muster(b: Building, type: int) -> void:
	# Masons stay at the yard: only soldiers march to the rally point.
	var mason := type == D.Unit.MASONS
	var out := b.rally if b.rally != Vector2.INF and not mason else b.pos + (Vector2.RIGHT if b.side & 1 == 0 else Vector2.LEFT) * 9.0
	if not mason and D.UNITS[type].radius < BIG:   # each finds a place of his own round the flag
		out = (out + Vector2.from_angle(b.sent * 2.4) * 1.5 * sqrt(b.sent % 30)).clamp(Vector2(3, 3), FeudMap.SIZE - Vector2(3, 3))
		b.sent += 1
	var gate := FeudMap.center(map.open_tile(FeudMap.tile(b.pos), out))
	var c := add_unit(b.side, type, gate)
	sides[b.side].stats.trained += 1
	order_move([c.id], out, not mason)
	events.append([Ev.TRAINED, c.pos, c.side, type, c.id])
