class_name BeltSim
extends RefCounted
## The whole Beltline war as whole numbers: belts, machines, bots, towers,
## drones and scrap, 20 ticks a second. Every peer runs this same sim and the
## host only sends each tick's commands (scripts/belt/belt_server.gd), so
## NOTHING here may depend on floats that differ between machines (no trig),
## on frame time, on a random source other than the state, or on anything
## that is not in `save()`: a peer that joins late starts from `save()` and
## must go on exactly like the others (`checksum()` is compared all the time).

const D = preload("res://scripts/belt/belt_data.gd")
const W := BeltMap.W
const H := BeltMap.H
const U := D.U

## Commands (see `apply`).
enum Op { JOIN, LEAVE, MOVE, BUILD, LINE, REMOVE, RECIPE, ATTACK, RETREAT, RALLY }
## What happened in the last step, for sounds and effects only: [kind, ...].
enum Ev { SHOT, ZAP, BOOM, HIT_CORE, SPAWN, DIED, WRECK, SCRAP, PLACED, REMOVED, REFUSED, ORDER, OVER, DRONE_DOWN, OVERDRIVE }

class Building:
	var id := 0
	var kind := 0
	var team := 0
	var x := 0
	var y := 0
	var dir := 0
	var hp := 0
	## Belts: item | entry dir << 4, front first, and how far along each is.
	var it := PackedInt32Array()
	var pos := PackedInt32Array()
	## Machines: what waits inside, what waits to leave.
	var inv := PackedInt32Array()
	var out := PackedInt32Array()
	var prog := 0
	var cd := 0
	var rr := 0
	## Factory: BeltData.B. Miner: the item it digs.
	var recipe := 0
	## Miner: ore cells under it. Towers: shots left.
	var n := 0
	## Towers: the bot aimed at (for the view; -1 none).
	var aim := -1

	func size() -> int:
		return BeltData.SIZE[kind]
	func cx() -> int:
		return x * U + int(BeltData.SIZE[kind]) * U / 2
	func cy() -> int:
		return y * U + int(BeltData.SIZE[kind]) * U / 2

class Bot:
	var id := 0
	var kind := 0
	var team := 0
	var x := 0
	var y := 0
	var hp := 0
	var cd := 0
	## 0: at the rally flag, 1: marching on the enemy core.
	var order := 0
	## What it fights: 0 nothing, 1 bot, 2 drone (pid), 3 building.
	var tk := 0
	var tid := 0
	# The view's (never saved): where it was a tick ago, where it looks.
	var px := 0
	var py := 0
	var fx := 1
	var fy := 0

class Drone:
	var pid := 0
	var team := 0
	var x := 0
	var y := 0
	var tx := 0
	var ty := 0
	var hp := 0
	var down := 0
	var cd := 0
	var hurt := 0
	var px := 0
	var py := 0

class Scrap:
	var id := 0
	var x := 0
	var y := 0
	var amount := 0
	var ttl := 0

var map: BeltMap
var tick := 0
var next_id := 1
var grid := PackedInt32Array()
var buildings := {}
var list: Array[Building] = []
var bots: Array[Bot] = []
var drones: Array[Drone] = []
var scraps: Array[Scrap] = []
var metal := [0, 0]
## Free metal per 100 ticks on top of the trickle (a bot commander's edge).
var bonus := [0, 0]
var rally := [Vector2i(14, 20), Vector2i(W - 15, 20)]
var core_ids := [0, 0]
## -1: still on; 0 / 1: that team won; 2: a draw.
var winner := -1
## Per team: [bots built, bots lost, bots killed, scrap claimed, metal earned, buildings razed]
var stats := [PackedInt32Array([0, 0, 0, 0, 0, 0]), PackedInt32Array([0, 0, 0, 0, 0, 0])]
## Distance maps: march of blue, march of red, rally of blue, rally of red.
var fields: Array[PackedInt32Array] = []
var field_dirty := PackedInt32Array([1, 1, 1, 1])
var events: Array = []
## Goes up whenever a building appears, goes or turns (the view redraws).
var rev := 0
## Off for planning copies: any price is paid.
var free := false

# --- Setup -----------------------------------------------------------------------------------------

func start(m: BeltMap) -> void:
	map = m
	grid.resize(W * H)
	grid.fill(0)
	metal = [D.START_METAL, D.START_METAL]
	for i in range(4):
		fields.append(PackedInt32Array())
	for t in range(2):
		var c: Vector2i = map.core[t]
		core_ids[t] = _place(D.K.CORE, t, c.x, c.y, 0).id
	_starter_base()
	for i in range(4):
		_make_field(i)
	events.clear()

## Two miners, a smelter and a core line on each side, running from the
## first second: it pays, and it shows how everything here works.
func _starter_base() -> void:
	var probe := clone()
	probe.free = true
	var core: Vector2i = map.core[0]
	var row := BeltPlan.mining_row(probe, 0, BeltMap.T.IRON, 2, core + Vector2i(1, 1))
	if row.is_empty():
		return
	var cmds: Array = row.cmds
	for c: Array in cmds:
		probe.apply(1, c, 0)
	var site := BeltPlan.site(probe, 0, D.K.SMELTER, (row.exit as Vector2i + core + Vector2i(2, 1)) / 2, 1)
	if site.x < 0:
		return
	var b: Array = [Op.BUILD, D.K.SMELTER, site.x, site.y, 0]
	probe.apply(1, b, 0)
	cmds.append(b)
	for leg: Array in [[row.exit, site], [site, core]]:
		var path := BeltPlan.route(probe, 0, leg[0], leg[1])
		if path.is_empty():
			continue
		var line := BeltPlan.line_cmd(path)
		probe.apply(1, line, 0)
		cmds.append(line)
	free = true
	for t in range(2):
		for c: Array in cmds:
			apply(1, c if t == 0 else mirrored(c), t)
	free = false

## The same command for the other side of the map.
static func mirrored(c: Array) -> Array:
	var out := c.duplicate(true)
	if int(c[0]) == Op.BUILD:
		out[2] = W - int(c[2]) - int(D.SIZE[int(c[1])])
		out[4] = flip_dir(int(c[4])) if int(c[1]) == D.K.BELT else int(c[4])
	elif int(c[0]) == Op.LINE:
		var data: PackedInt32Array = (c[1] as PackedInt32Array).duplicate()
		for i in range(0, data.size() - 3, 4):
			data[i] = W - 1 - data[i]
			data[i + 2] = flip_dir(data[i + 2])
		out[1] = data
	return out

static func flip_dir(d: int) -> int:
	return 2 - d if d % 2 == 0 else d

## A copy to plan in (grid and buildings; no bots, drones or scrap).
func clone() -> BeltSim:
	var s := BeltSim.new()
	s.map = map
	s.grid = grid.duplicate()
	s.next_id = next_id
	s.core_ids = core_ids.duplicate()
	s.metal = metal.duplicate()
	for i in range(4):
		s.fields.append(PackedInt32Array())
	for b in list:
		var c := Building.new()
		c.id = b.id
		c.kind = b.kind
		c.team = b.team
		c.x = b.x
		c.y = b.y
		c.dir = b.dir
		c.hp = b.hp
		c.recipe = b.recipe
		c.n = b.n
		c.inv = b.inv.duplicate()
		c.out = b.out.duplicate()
		s.buildings[c.id] = c
		s.list.append(c)
	return s

# --- Looking things up -----------------------------------------------------------------------------

func at(x: int, y: int) -> Building:
	if x < 0 or y < 0 or x >= W or y >= H:
		return null
	var id := grid[y * W + x]
	return buildings[id] if id != 0 else null

func core(team: int) -> Building:
	return buildings.get(core_ids[team])

func drone(pid: int) -> Drone:
	for d in drones:
		if d.pid == pid:
			return d
	return null

func bot_by_id(id: int) -> Bot:
	for b in bots:
		if b.id == id:
			return b
	return null

func army(team: int, order := -1) -> int:
	var n := 0
	for b in bots:
		if b.team == team and (order < 0 or b.order == order):
			n += 1
	return n

func seconds() -> int:
	return tick / D.TPS

func overdrive() -> bool:
	return tick >= D.OVERDRIVE

## "" when `team` may put `kind` at x, y, else why not.
func why_not(team: int, kind: int, x: int, y: int) -> String:
	if kind <= D.K.CORE or kind >= D.KINDS:
		return "?"
	var s: int = D.SIZE[kind]
	if x < 0 or y < 0 or x + s > W or y + s > H:
		return "Off the map"
	if not BeltMap.in_zone(team, x, s):
		return "Too far over the middle"
	var ore := 0
	for j in range(y, y + s):
		for i in range(x, x + s):
			var t := map.at(i, j)
			if t == BeltMap.T.ROCK:
				return "Rock is in the way"
			if t >= BeltMap.T.IRON:
				ore += 1
			var b := at(i, j)
			if b != null:
				if b.team == team and D.is_line(kind) and D.is_line(b.kind) and not (b.kind == kind and kind != D.K.BELT):
					continue
				return "Something is in the way"
	if kind == D.K.MINER and ore == 0:
		return "Miners go on ore"
	if D.solid(kind):
		for b in bots:
			if b.x > x * U - 60 and b.x < (x + s) * U + 60 and b.y > y * U - 60 and b.y < (y + s) * U + 60 and b.team != team:
				return "Enemy bots are in the way"
	return ""

func can_place(team: int, kind: int, x: int, y: int) -> bool:
	return why_not(team, kind, x, y) == ""

## Whether a player's drone is near enough to work on x, y.
## (a bot commander, pid below 0, works from its desk).
func in_reach(d: Drone, x: int, y: int) -> bool:
	if d.pid < 0:
		return true
	var dx := x * U + U / 2 - d.x
	var dy := y * U + U / 2 - d.y
	return dx * dx + dy * dy <= (D.REACH * U) * (D.REACH * U)

# --- Commands ----------------------------------------------------------------------------------------

## One command of player `pid`. `team` is given when there is no drone for it
## (planning, a bot commander's builds): no reach check then.
## [JOIN, team] [LEAVE] [MOVE, x, y] [BUILD, kind, x, y, dir/recipe]
## [LINE, PackedInt32Array of x, y, dir, kind] [REMOVE, x, y]
## [RECIPE, x, y, recipe] [ATTACK] [RETREAT] [RALLY, x, y]
func apply(pid: int, c: Array, team := -1) -> void:
	var op := int(c[0])
	if op == Op.JOIN:
		_join(pid, int(c[1]))
		return
	if op == Op.LEAVE:
		for i in range(drones.size()):
			if drones[i].pid == pid:
				drones.remove_at(i)
				break
		return
	var d: Drone = null
	if team < 0:
		d = drone(pid)
		if d == null:
			return
		team = d.team
	if winner >= 0:
		return
	match op:
		Op.MOVE:
			if d != null:
				d.tx = clampi(int(c[1]), 0, W * U)
				d.ty = clampi(int(c[2]), 0, H * U)
		Op.BUILD:
			var kind := int(c[1])
			var x := int(c[2])
			var y := int(c[3])
			_try_build(pid, team, d, kind, x, y, int(c[4]))
		Op.LINE:
			var data: PackedInt32Array = c[1]
			for i in range(0, data.size() - 3, 4):
				var kind := data[i + 3]
				if not D.is_line(kind):
					continue
				if not _try_build(pid, team, d, kind, data[i], data[i + 1], data[i + 2]):
					break
		Op.REMOVE:
			var b := at(int(c[1]), int(c[2]))
			if b == null or b.team != team or b.kind == D.K.CORE or (d != null and not in_reach(d, int(c[1]), int(c[2]))):
				return
			var back := int(D.COST[b.kind]) * D.REFUND / 4 * b.hp / int(D.HP[b.kind])
			metal[team] += back
			events.append([Ev.REMOVED, team, b.cx(), b.cy(), b.kind, back])
			_delete(b)
		Op.RECIPE:
			var b := at(int(c[1]), int(c[2]))
			if b != null and b.team == team and b.kind == D.K.FACTORY:
				var r := clampi(int(c[3]), 0, D.BOTS - 1)
				if r != b.recipe:
					b.recipe = r
					b.prog = 0
					rev += 1
		Op.ATTACK, Op.RETREAT:
			var want := 1 if op == Op.ATTACK else 0
			var n := 0
			for b in bots:
				if b.team == team and b.order != want:
					b.order = want
					b.tk = 0
					n += 1
			events.append([Ev.ORDER, team, want, n, pid])
		Op.RALLY:
			var x := clampi(int(c[1]), 0, W - 1)
			var y := clampi(int(c[2]), 0, H - 1)
			if map.at(x, y) == BeltMap.T.ROCK:
				return
			rally[team] = Vector2i(x, y)
			field_dirty[2 + team] = 1
			events.append([Ev.ORDER, team, 2, 0, pid])

func _join(pid: int, team: int) -> void:
	if drone(pid) != null:
		return
	var d := Drone.new()
	d.pid = pid
	d.team = clampi(team, 0, 1)
	_drone_home(d)
	drones.append(d)

func _drone_home(d: Drone) -> void:
	var c := core(d.team)
	d.x = c.cx() + (3 * U if d.team == 0 else -3 * U)
	d.y = c.cy()
	d.px = d.x
	d.py = d.y
	d.tx = d.x
	d.ty = d.y
	d.hp = D.DRONE_HP
	d.down = 0

func _try_build(pid: int, team: int, d: Drone, kind: int, x: int, y: int, arg: int) -> bool:
	if kind <= D.K.CORE or kind >= D.KINDS:
		return false
	if d != null and (d.down > 0 or not in_reach(d, x, y)):
		return true  # a line may start or end out of reach: skip that tile
	var old := at(x, y)
	if old != null and old.kind == kind and old.team == team and kind == D.K.BELT:
		if old.dir != arg & 3:
			old.dir = arg & 3
			rev += 1
		return true
	if not can_place(team, kind, x, y):
		return true
	var cost: int = D.COST[kind]
	if not free and int(metal[team]) < cost:
		events.append([Ev.REFUSED, pid, cost - int(metal[team])])
		return false
	if old != null:
		if not free:
			metal[team] += int(D.COST[old.kind]) * D.REFUND / 4
		_delete(old)
	if not free:
		metal[team] -= cost
	var b := _place(kind, team, x, y, arg)
	events.append([Ev.PLACED, team, b.cx(), b.cy(), kind, pid])
	return true

func _place(kind: int, team: int, x: int, y: int, arg: int) -> Building:
	var b := Building.new()
	b.id = next_id
	next_id += 1
	b.kind = kind
	b.team = team
	b.x = x
	b.y = y
	b.hp = D.HP[kind]
	if D.is_line(kind):
		b.dir = arg & 3
		if kind != D.K.BELT:
			b.it.resize(4)
			b.it.fill(-1)
			b.pos.resize(4)
			b.pos.fill(0)
	else:
		b.inv.resize(D.ITEMS)
		b.out.resize(D.ITEMS)
	match kind:
		D.K.FACTORY:
			b.recipe = clampi(arg, 0, D.BOTS - 1)
		D.K.TURRET:
			b.n = D.TURRET_START
		D.K.TESLA:
			b.n = D.TESLA_START
		D.K.MINER:
			var iron := 0
			var copper := 0
			for j in range(y, y + 2):
				for i in range(x, x + 2):
					if map.at(i, j) == BeltMap.T.IRON:
						iron += 1
					elif map.at(i, j) == BeltMap.T.COPPER:
						copper += 1
			b.recipe = D.Item.IRON_ORE if iron >= copper else D.Item.COPPER_ORE
			b.n = maxi(iron, copper)
	var s: int = D.SIZE[kind]
	for j in range(y, y + s):
		for i in range(x, x + s):
			grid[j * W + i] = b.id
	buildings[b.id] = b
	list.append(b)
	rev += 1
	if D.solid(kind):
		_dirty(1 - team)
	return b

func _dirty(team: int) -> void:
	field_dirty[team] = 1
	field_dirty[2 + team] = 1

func _delete(b: Building) -> void:
	var s: int = D.SIZE[b.kind]
	for j in range(b.y, b.y + s):
		for i in range(b.x, b.x + s):
			grid[j * W + i] = 0
	buildings.erase(b.id)
	list.erase(b)
	rev += 1
	if D.solid(b.kind):
		_dirty(1 - b.team)

# --- A tick ------------------------------------------------------------------------------------------

## `cmds`: [[pid, op, ...], ...] in the host's order.
func step(cmds: Array) -> void:
	events.clear()
	tick += 1
	for c: Array in cmds:
		apply(int(c[0]), c.slice(1))
	if winner >= 0:
		_move_drones()
		return
	for t in range(2):
		if tick % D.TRICKLE == 0:
			metal[t] += 1
		if int(bonus[t]) > 0 and tick % 100 == 0:
			metal[t] += int(bonus[t])
	if tick == D.OVERDRIVE:
		events.append([Ev.OVERDRIVE])
	if tick % 3 == 0:
		var f := (tick / 3) % 4
		if field_dirty[f] != 0:
			_make_field(f)
	_run_buildings()
	_run_bots()
	_move_drones()
	_run_scrap()
	_bury()
	if winner < 0 and tick >= D.TIME_LIMIT:
		var a: int = core(0).hp * 100 + stats[0][5] * 10 + stats[0][2]
		var b: int = core(1).hp * 100 + stats[1][5] * 10 + stats[1][2]
		winner = 2 if a == b else (0 if a > b else 1)
		events.append([Ev.OVER, winner])

# --- Belts and machines --------------------------------------------------------------------------------

## Offers `item` to the building at x, y, moving in direction d. True: taken.
func _give(x: int, y: int, d: int, item: int, team: int) -> bool:
	if x < 0 or y < 0 or x >= W or y >= H:
		return false
	var id := grid[y * W + x]
	if id == 0:
		return false
	var b: Building = buildings[id]
	if b.team != team:
		return false
	match b.kind:
		D.K.BELT:
			if d == (b.dir + 2) & 3:
				return false
			var n := b.pos.size()
			if n > 0 and b.pos[n - 1] < D.BELT_GAP:
				return false
			b.it.append(item | d << 4)
			b.pos.append(0)
			return true
		D.K.JUNCTION:
			if b.it[d] >= 0:
				return false
			b.it[d] = item
			b.pos[d] = 0
			return true
		D.K.SPLITTER:
			if b.it[0] >= 0:
				return false
			b.it[0] = item | d << 4
			b.pos[0] = 0
			return true
		D.K.CORE:
			b.prog += int(D.ITEM_VALUE[item])
			metal[team] += b.prog / 2
			stats[team][4] += b.prog / 2
			b.prog %= 2
			return true
		D.K.SMELTER:
			if item > D.Item.COPPER_ORE or b.inv[item] >= D.IN_CAP:
				return false
			b.inv[item] += 1
			return true
		D.K.PRESS:
			if item != D.Item.IRON or b.inv[item] >= D.IN_CAP:
				return false
			b.inv[item] += 1
			return true
		D.K.FACTORY:
			var cap := 0
			if item == D.Item.IRON:
				cap = int(D.BOT_IRON[b.recipe]) * 2
			elif item == D.Item.COPPER:
				cap = int(D.BOT_COPPER[b.recipe]) * 2
			if b.inv[item] >= cap:
				return false
			b.inv[item] += 1
			return true
		D.K.TURRET:
			if item != D.Item.AMMO or b.n > D.TURRET_SHOTS - D.AMMO_SHOTS:
				return false
			b.n += D.AMMO_SHOTS
			return true
		D.K.TESLA:
			if item != D.Item.COPPER or b.n > D.TESLA_CAP - D.TESLA_ZAPS:
				return false
			b.n += D.TESLA_ZAPS
			return true
	return false

## Tiles round a building of size s, with the way out to each: x, y, dir.
static var _rims := {}
static func rim(s: int) -> PackedInt32Array:
	if _rims.has(s):
		return _rims[s]
	var out := PackedInt32Array()
	for i in range(s):
		out.append_array([s, i, 0])
	for i in range(s):
		out.append_array([i, s, 1])
	for i in range(s):
		out.append_array([-1, i, 2])
	for i in range(s):
		out.append_array([i, -1, 3])
	_rims[s] = out
	return out

## Hands one finished item to a neighbour: a machine that wants it, or a belt
## leading away (miners: any belt beside them).
func _hand_out(b: Building) -> void:
	var item := -1
	for k in range(D.ITEMS):
		if b.out[k] > 0:
			item = k
			break
	if item < 0:
		return
	var r := rim(D.SIZE[b.kind])
	var n := r.size() / 3
	for k in range(n):
		var i := (b.rr + k) % n
		var x := b.x + r[i * 3]
		var y := b.y + r[i * 3 + 1]
		var d := r[i * 3 + 2]
		var nb := at(x, y)
		if nb == null or nb.team != b.team or nb.kind == D.K.SPLITTER or nb.kind == D.K.JUNCTION:
			continue
		if nb.kind == D.K.BELT and nb.dir != d and b.kind != D.K.MINER:
			continue
		if _give(x, y, d, item, b.team):
			b.out[item] -= 1
			b.rr = (i + 1) % n
			return

func _run_buildings() -> void:
	for b in list:
		match b.kind:
			D.K.BELT:
				var n := b.pos.size()
				if n == 0:
					continue
				var top := U
				for i in range(n):
					var p := b.pos[i] + D.BELT_SPEED
					if p > top:
						p = maxi(top, b.pos[i])
					b.pos[i] = p
					top = p - D.BELT_GAP
				if b.pos[0] >= U:
					if _give(b.x + int(D.DX[b.dir]), b.y + int(D.DY[b.dir]), b.dir, b.it[0] & 15, b.team):
						b.it.remove_at(0)
						b.pos.remove_at(0)
			D.K.JUNCTION:
				for d in range(4):
					if b.it[d] < 0:
						continue
					b.pos[d] = mini(U, b.pos[d] + D.BELT_SPEED * 2)
					if b.pos[d] >= U and _give(b.x + int(D.DX[d]), b.y + int(D.DY[d]), d, b.it[d], b.team):
						b.it[d] = -1
			D.K.SPLITTER:
				if b.it[0] < 0:
					continue
				b.pos[0] = mini(U, b.pos[0] + D.BELT_SPEED * 2)
				if b.pos[0] < U:
					continue
				var came := b.it[0] >> 4
				for k in range(4):
					var d := (b.rr + k) & 3
					if d == (came + 2) & 3:
						continue
					if _give(b.x + int(D.DX[d]), b.y + int(D.DY[d]), d, b.it[0] & 15, b.team):
						b.it[0] = -1
						b.rr = (d + 1) & 3
						break
			D.K.MINER:
				if b.out[b.recipe] < D.OUT_CAP:
					b.prog += b.n
					if b.prog >= D.MINE_WORK:
						b.prog -= D.MINE_WORK
						b.out[b.recipe] += 1
				if b.out[b.recipe] > 0:
					_hand_out(b)
			D.K.SMELTER:
				var ore: int = D.Item.IRON_ORE if b.inv[0] >= b.inv[1] else D.Item.COPPER_ORE
				if b.inv[ore] > 0 and b.out[ore + 2] < D.OUT_CAP:
					b.prog += 1
					if b.prog >= D.SMELT_TICKS:
						b.prog = 0
						b.inv[ore] -= 1
						b.out[ore + 2] += 1
				if b.out[2] > 0 or b.out[3] > 0:
					_hand_out(b)
			D.K.PRESS:
				if b.inv[D.Item.IRON] > 0 and b.out[D.Item.AMMO] < D.OUT_CAP:
					b.prog += 1
					if b.prog >= D.PRESS_TICKS:
						b.prog = 0
						b.inv[D.Item.IRON] -= 1
						b.out[D.Item.AMMO] += 1
				if b.out[D.Item.AMMO] > 0:
					_hand_out(b)
			D.K.FACTORY:
				_run_factory(b)
			D.K.TURRET, D.K.TESLA, D.K.CORE:
				_run_tower(b)
			D.K.MAGNET:
				if (tick + b.id) % 10 == 0:
					for s in scraps:
						if s.amount > 0 and _near(s.x, s.y, b.cx(), b.cy(), D.MAGNET_R):
							_claim(s, b.team, b.cx(), b.cy())
							break

func _run_factory(b: Building) -> void:
	var iron: int = D.BOT_IRON[b.recipe]
	var copper: int = D.BOT_COPPER[b.recipe]
	if b.prog == 0:
		if b.inv[2] < iron or b.inv[3] < copper or army(b.team) >= D.TEAM_CAP:
			return
	b.prog += 1
	if b.prog < int(D.BOT_TICKS[b.recipe]):
		return
	# Changing the plan mid-build resets prog, so the plates are still here.
	b.inv[2] -= iron
	b.inv[3] -= copper
	b.prog = 0
	var u := Bot.new()
	u.id = next_id
	next_id += 1
	u.kind = b.recipe
	u.team = b.team
	u.hp = D.BOT_HP[u.kind]
	u.x = b.cx()
	u.y = b.cy() + ((next_id * 37) % 121) - 60
	u.px = u.x
	u.py = u.y
	u.fx = 1 if b.team == 0 else -1
	bots.append(u)
	stats[b.team][0] += 1
	events.append([Ev.SPAWN, b.team, u.x, u.y, u.kind])

static func _near(ax: int, ay: int, bx: int, by: int, r: int) -> bool:
	var dx := ax - bx
	var dy := ay - by
	return dx * dx + dy * dy <= r * r

func _run_tower(b: Building) -> void:
	if b.cd > 0:
		b.cd -= 1
		return
	var tesla := b.kind == D.K.TESLA
	if b.kind != D.K.CORE and b.n <= 0:
		b.aim = -1
		return
	var r: int = D.TESLA_RANGE if tesla else (D.CORE_RANGE if b.kind == D.K.CORE else D.TURRET_RANGE)
	var cx := b.cx()
	var cy := b.cy()
	var best: Bot = null
	var best_d := r * r + 1
	var marks: Array[Bot] = []
	for u in bots:
		if u.team == b.team or u.hp <= 0:
			continue
		var dx := u.x - cx
		var dy := u.y - cy
		var d := dx * dx + dy * dy
		if d <= r * r and tesla:
			marks.append(u)
		if d < best_d:
			best_d = d
			best = u
	if best == null:
		b.aim = -1
		if tesla:
			b.cd = 4
			return
		for dr in drones:
			if dr.team != b.team and dr.down == 0 and _near(dr.x, dr.y, cx, cy, r):
				b.cd = D.TURRET_CD * 2
				if b.kind != D.K.CORE:
					b.n -= 1
				events.append([Ev.SHOT, b.team, cx, cy, dr.x, dr.y, 0])
				_hurt_drone(dr, D.TURRET_DMG)
				return
		b.cd = 4
		return
	b.aim = best.id
	if tesla:
		b.cd = D.TESLA_CD
		b.n -= 1
		_hit_bot(best, D.TESLA_DMG, true)
		var ev: Array = [Ev.ZAP, b.team, cx, cy, best.x, best.y]
		var left := 2
		for u in marks:
			if left > 0 and u != best and u.hp > 0:
				_hit_bot(u, D.TESLA_DMG, true)
				ev.append_array([u.x, u.y])
				left -= 1
		events.append(ev)
		return
	if b.kind == D.K.CORE:
		b.cd = D.CORE_CD
		_hit_bot(best, D.CORE_DMG)
	else:
		b.cd = D.TURRET_CD
		b.n -= 1
		_hit_bot(best, D.TURRET_DMG)
	events.append([Ev.SHOT, b.team, cx, cy, best.x, best.y, 1])

func _hit_bot(u: Bot, dmg: int, pierce := false) -> void:
	u.hp -= dmg if pierce else maxi(1, dmg - int(D.BOT_ARMOR[u.kind]))

func _hurt_drone(d: Drone, dmg: int) -> void:
	d.hp -= dmg
	d.hurt = 60
	if d.hp <= 0 and d.down == 0:
		d.down = D.DRONE_DOWN
		events.append([Ev.DRONE_DOWN, d.pid, d.x, d.y])

func _hurt_building(b: Building, dmg: int) -> void:
	if b.hp <= 0:
		return
	b.hp -= dmg
	if b.kind == D.K.CORE:
		events.append([Ev.HIT_CORE, b.team, b.hp])
	if b.hp > 0:
		return
	if b.kind == D.K.CORE:
		b.hp = 0
		if winner < 0:
			winner = 1 - b.team
			events.append([Ev.OVER, winner])

# --- Bots ------------------------------------------------------------------------------------------------

func _run_bots() -> void:
	# Who stands on which tile, to push crowds apart.
	var crowd := {}
	for u in bots:
		var c := (u.y / U) * W + u.x / U
		if crowd.has(c):
			(crowd[c] as Array).append(u)
		else:
			crowd[c] = [u]
	for u in bots:
		u.px = u.x
		u.py = u.y
		if u.hp <= 0:
			continue
		if u.cd > 0:
			u.cd -= 1
		if (tick + u.id) % 5 == 0:
			_pick_target(u)
		var moved := false
		if u.tk != 0:
			moved = _fight(u)
		if not moved and u.tk == 0:
			_march(u)
		_push_apart(u, crowd)

func _pick_target(u: Bot) -> void:
	var r: int = D.BOT_RANGE[u.kind]
	# At home they come out to meet attackers; marching, they fight what is near.
	var see := maxi(r + 200, 4 * U if u.order == 1 else 7 * U)
	var best := see * see
	u.tk = 0
	for e in bots:
		if e.team == u.team or e.hp <= 0:
			continue
		var dx := e.x - u.x
		var dy := e.y - u.y
		var d := dx * dx + dy * dy
		if d < best:
			best = d
			u.tk = 1
			u.tid = e.id
	if u.tk != 0:
		return
	# Buildings, towers first; belts and walls only when they stand in the way.
	var rb := r + U
	for b in list:
		if b.team == u.team or b.hp <= 0 or D.is_line(b.kind) or b.kind == D.K.WALL:
			continue
		var gap := gap_to(b, u.x, u.y)
		if gap > rb:
			continue
		var d := gap * gap
		if b.kind == D.K.TURRET or b.kind == D.K.TESLA:
			d /= 16
		if u.tk == 0 or d < best:
			best = d
			u.tk = 3
			u.tid = b.id
	if u.tk != 0:
		return
	for dr in drones:
		if dr.team != u.team and dr.down == 0 and _near(dr.x, dr.y, u.x, u.y, r):
			u.tk = 2
			u.tid = dr.pid
			return

## How far x, y is from a building's edge.
static func gap_to(b: Building, x: int, y: int) -> int:
	var half: int = int(D.SIZE[b.kind]) * U / 2
	var dx := maxi(0, absi(x - b.cx()) - half)
	var dy := maxi(0, absi(y - b.cy()) - half)
	return isqrt(dx * dx + dy * dy)

## A whole square root (sqrt is exact to the last bit on every machine).
static func isqrt(v: int) -> int:
	var r := int(sqrt(float(v)))
	while r * r > v:
		r -= 1
	while (r + 1) * (r + 1) <= v:
		r += 1
	return r

## Shoots at or closes in on its target. False: the target is gone.
func _fight(u: Bot) -> bool:
	var tx := 0
	var ty := 0
	var gap := 0
	var e: Bot = null
	var dr: Drone = null
	var b: Building = null
	match u.tk:
		1:
			e = bot_by_id(u.tid)
			if e == null or e.hp <= 0:
				u.tk = 0
				return false
			tx = e.x
			ty = e.y
			gap = isqrt((tx - u.x) * (tx - u.x) + (ty - u.y) * (ty - u.y))
		2:
			dr = drone(u.tid)
			if dr == null or dr.down > 0:
				u.tk = 0
				return false
			tx = dr.x
			ty = dr.y
			gap = isqrt((tx - u.x) * (tx - u.x) + (ty - u.y) * (ty - u.y))
		3:
			b = buildings.get(u.tid)
			if b == null or b.hp <= 0:
				u.tk = 0
				return false
			tx = b.cx()
			ty = b.cy()
			gap = gap_to(b, u.x, u.y)
	if gap > int(D.BOT_RANGE[u.kind]):
		if u.tk == 2:
			u.tk = 0
			return false
		_step_to(u, tx, ty)
		return true
	u.fx = tx - u.x
	u.fy = ty - u.y
	if u.cd > 0:
		return true
	u.cd = D.BOT_CD[u.kind]
	var dmg: int = D.BOT_DMG[u.kind]
	dmg = dmg * D.fury(tick) / 100
	events.append([Ev.SHOT if u.kind != D.B.CRUSHER else Ev.BOOM, u.team, u.x, u.y, tx, ty, u.kind + 2])
	if e != null:
		_hit_bot(e, dmg)
		if u.kind == D.B.CRUSHER:
			for o in bots:
				if o != e and o.team != u.team and o.hp > 0 and _near(o.x, o.y, tx, ty, U):
					_hit_bot(o, dmg / 2)
	elif dr != null:
		_hurt_drone(dr, dmg)
	else:
		_hurt_building(b, dmg * int(D.BOT_SIEGE[u.kind]) / 4)
	return true

func _march(u: Bot) -> void:
	var f := fields[u.team if u.order == 1 else 2 + u.team]
	if f.is_empty():
		return
	var cx := clampi(u.x / U, 0, W - 1)
	var cy := clampi(u.y / U, 0, H - 1)
	var here := f[cy * W + cx]
	if u.order == 0 and here <= 14 + mini(20, bots.size() / 2):
		return
	var best := here
	var bx := -1
	var by := -1
	for j in range(maxi(0, cy - 1), mini(H, cy + 2)):
		for i in range(maxi(0, cx - 1), mini(W, cx + 2)):
			var v := f[j * W + i]
			if v >= best:
				continue
			if i != cx and j != cy and (_walled(u.team, i, cy) or _walled(u.team, cx, j)):
				continue
			best = v
			bx = i
			by = j
	if bx < 0:
		return
	var blocker := at(bx, by)
	if blocker != null and blocker.team != u.team and D.solid(blocker.kind):
		u.tk = 3
		u.tid = blocker.id
		return
	_step_to(u, bx * U + U / 2, by * U + U / 2)

## Rock, or an enemy building, for `team`'s bots (they float over their own).
func _walled(team: int, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= W or y >= H or map.cells[y * W + x] == BeltMap.T.ROCK:
		return true
	var id := grid[y * W + x]
	if id == 0:
		return false
	var b: Building = buildings[id]
	return b.team != team and b.kind != D.K.BELT and b.kind != D.K.JUNCTION and b.kind != D.K.SPLITTER

func _step_to(u: Bot, tx: int, ty: int) -> void:
	var dx := tx - u.x
	var dy := ty - u.y
	var d := isqrt(dx * dx + dy * dy)
	if d == 0:
		return
	var s := mini(int(D.BOT_SPEED[u.kind]), d)
	u.fx = dx
	u.fy = dy
	_shift(u, dx * s / d, dy * s / d)

## Moves a bot, sliding along what it cannot enter.
func _shift(u: Bot, mx: int, my: int) -> void:
	var nx := clampi(u.x + mx, 20, W * U - 20)
	var ny := clampi(u.y + my, 20, H * U - 20)
	if not _walled(u.team, nx / U, ny / U):
		u.x = nx
		u.y = ny
	elif not _walled(u.team, nx / U, u.y / U):
		u.x = nx
	elif not _walled(u.team, u.x / U, ny / U):
		u.y = ny
	elif _walled(u.team, u.x / U, u.y / U):
		u.x = nx  # caught inside something new: walk out
		u.y = ny

func _push_apart(u: Bot, crowd: Dictionary) -> void:
	var cx := u.x / U
	var cy := u.y / U
	var mx := 0
	var my := 0
	for j in range(cy - 1, cy + 2):
		for i in range(cx - 1, cx + 2):
			var here: Variant = crowd.get(j * W + i)
			if here == null:
				continue
			for o: Bot in here:
				if o == u or o.hp <= 0:
					continue
				var dx := u.x - o.x
				var dy := u.y - o.y
				var r: int = int(D.BOT_R[u.kind]) + int(D.BOT_R[o.kind])
				if absi(dx) >= r or absi(dy) >= r:
					continue
				var d := isqrt(dx * dx + dy * dy)
				if d >= r:
					continue
				if d == 0:
					dx = 1 if u.id > o.id else -1
					dy = 1 if u.id % 2 == 0 else -1
					d = 1
				var k := (r - d) / 4 + 1
				if int(D.BOT_R[o.kind]) < int(D.BOT_R[u.kind]):
					k /= 3
				mx += dx * k / d
				my += dy * k / d
	if mx != 0 or my != 0:
		_shift(u, clampi(mx, -30, 30), clampi(my, -30, 30))

# --- Drones, scrap, the dead -------------------------------------------------------------------------------

func _move_drones() -> void:
	for d in drones:
		d.px = d.x
		d.py = d.y
		if d.down > 0:
			d.down -= 1
			if d.down == 0:
				_drone_home(d)
			continue
		var dx := d.tx - d.x
		var dy := d.ty - d.y
		var n := isqrt(dx * dx + dy * dy)
		if n > 0:
			var s := mini(D.DRONE_SPEED, n)
			d.x += dx * s / n
			d.y += dy * s / n
		if winner >= 0:
			continue
		if d.hurt > 0:
			d.hurt -= 1
		elif d.hp < D.DRONE_HP and tick % 4 == 0:
			d.hp += 1
		if d.cd > 0:
			d.cd -= 1
		else:
			_drone_gun(d)
		if (tick + d.pid) % 10 == 0:
			_drone_repair(d)
		for s in scraps:
			if s.amount > 0 and _near(s.x, s.y, d.x, d.y, D.PICK_R):
				_claim(s, d.team, d.x, d.y, d.pid)

func _drone_gun(d: Drone) -> void:
	var best: Bot = null
	var best_d := D.DRONE_RANGE * D.DRONE_RANGE
	for u in bots:
		if u.team == d.team or u.hp <= 0:
			continue
		var q := (u.x - d.x) * (u.x - d.x) + (u.y - d.y) * (u.y - d.y)
		if q < best_d:
			best_d = q
			best = u
	if best == null:
		d.cd = 3
		return
	d.cd = D.DRONE_CD
	_hit_bot(best, D.DRONE_DMG)
	events.append([Ev.SHOT, d.team, d.x, d.y, best.x, best.y, 5])

func _drone_repair(d: Drone) -> void:
	for b in list:
		if b.team == d.team and b.kind != D.K.CORE and b.hp < int(D.HP[b.kind]) and _near(b.cx(), b.cy(), d.x, d.y, D.REPAIR_R):
			b.hp = mini(int(D.HP[b.kind]), b.hp + D.REPAIR_HP)
			return

func _claim(s: Scrap, team: int, x: int, y: int, pid := 0) -> void:
	metal[team] += s.amount
	stats[team][3] += s.amount
	events.append([Ev.SCRAP, team, s.x, s.y, x, y, s.amount, pid])
	s.amount = 0

func _drop(x: int, y: int, amount: int) -> void:
	if amount <= 0:
		return
	for s in scraps:
		if s.amount > 0 and _near(s.x, s.y, x, y, 180):
			s.amount += amount
			s.ttl = D.SCRAP_TICKS
			return
	var n := Scrap.new()
	n.id = next_id
	next_id += 1
	n.x = x
	n.y = y
	n.amount = amount
	n.ttl = D.SCRAP_TICKS
	scraps.append(n)

func _run_scrap() -> void:
	var i := 0
	while i < scraps.size():
		var s := scraps[i]
		s.ttl -= 1
		if s.amount <= 0 or s.ttl <= 0:
			scraps.remove_at(i)
		else:
			i += 1

## Bots out of hp drop all the metal they were made of, buildings half.
func _bury() -> void:
	var i := 0
	while i < bots.size():
		var u := bots[i]
		if u.hp <= 0:
			stats[u.team][1] += 1
			stats[1 - u.team][2] += 1
			events.append([Ev.DIED, u.team, u.x, u.y, u.kind])
			_drop(u.x, u.y, D.bot_value(u.kind))
			bots.remove_at(i)
		else:
			i += 1
	i = 0
	while i < list.size():
		var b := list[i]
		if b.hp <= 0 and b.kind != D.K.CORE:
			stats[1 - b.team][5] += 1
			events.append([Ev.WRECK, b.team, b.cx(), b.cy(), b.kind])
			_drop(b.cx(), b.cy(), int(D.COST[b.kind]) / 2)
			_delete(b)
		else:
			i += 1

# --- Ways ----------------------------------------------------------------------------------------------------

## Distances from every tile to the goal of field f (tens; a rock never, an
## enemy building at the price of shooting through it).
func _make_field(f: int) -> void:
	field_dirty[f] = 0
	var team := f % 2
	var dist := PackedInt32Array()
	dist.resize(W * H)
	dist.fill(1 << 28)
	var cost := PackedInt32Array()
	cost.resize(W * H)
	for i in range(W * H):
		if map.cells[i] == BeltMap.T.ROCK:
			cost[i] = -1
		elif grid[i] != 0:
			var b: Building = buildings[grid[i]]
			if b.team != team and D.solid(b.kind):
				cost[i] = 60 if b.kind == D.K.WALL else 40
	var ring: Array[PackedInt32Array] = []
	for i in range(128):
		ring.append(PackedInt32Array())
	var open := 0
	if f < 2:
		var c := core(1 - team)
		for j in range(c.y, c.y + 3):
			for i in range(c.x, c.x + 3):
				dist[j * W + i] = 0
				ring[0].append(j * W + i)
				open += 1
	else:
		var r: Vector2i = rally[team]
		dist[r.y * W + r.x] = 0
		ring[0].append(r.y * W + r.x)
		open = 1
	var at_d := 0
	while open > 0:
		var slot := at_d & 127
		var cells := ring[slot]
		if cells.is_empty():
			at_d += 1
			continue
		ring[slot] = PackedInt32Array()
		open -= cells.size()
		for c in cells:
			if dist[c] != at_d:
				continue
			var x := c % W
			var y := c / W
			for j in range(maxi(0, y - 1), mini(H, y + 2)):
				for i in range(maxi(0, x - 1), mini(W, x + 2)):
					var n := j * W + i
					if n == c or cost[n] < 0:
						continue
					var step_cost := 10
					if i != x and j != y:
						if cost[y * W + i] != 0 or cost[j * W + x] != 0:
							continue
						step_cost = 14
					var nd := at_d + step_cost + cost[n]
					if nd < dist[n]:
						dist[n] = nd
						ring[nd & 127].append(n)
						open += 1
		# More cells of this same distance cannot appear (every step costs).
		at_d += 1
	fields[f] = dist

# --- The whole state, for late joiners, resyncs and checks -------------------------------------------------------

func save(with_fields := true) -> Array:
	var bl: Array = []
	for b in list:
		bl.append([PackedInt32Array([b.id, b.kind, b.team, b.x, b.y, b.dir, b.hp, b.prog, b.cd, b.rr, b.recipe, b.n, b.aim]),
			b.it, b.pos, b.inv, b.out])
	var ul := PackedInt32Array()
	for u in bots:
		ul.append_array([u.id, u.kind, u.team, u.x, u.y, u.hp, u.cd, u.order, u.tk, u.tid])
	var dl := PackedInt64Array()
	for d in drones:
		dl.append_array([d.pid, d.team, d.x, d.y, d.tx, d.ty, d.hp, d.down, d.cd, d.hurt])
	var sl := PackedInt32Array()
	for s in scraps:
		sl.append_array([s.id, s.x, s.y, s.amount, s.ttl])
	return [map.seed, tick, next_id, metal[0], metal[1], bonus[0], bonus[1], rally[0], rally[1], core_ids[0], core_ids[1],
		winner, stats[0], stats[1], field_dirty, bl, ul, dl, sl, fields if with_fields else []]

static func restore(a: Array) -> BeltSim:
	var s := BeltSim.new()
	s.map = BeltMap.generate(int(a[0]))
	s.grid.resize(W * H)
	s.tick = a[1]
	s.next_id = a[2]
	s.metal = [a[3], a[4]]
	s.bonus = [a[5], a[6]]
	s.rally = [a[7], a[8]]
	s.core_ids = [a[9], a[10]]
	s.winner = a[11]
	s.stats = [a[12], a[13]]
	s.field_dirty = a[14]
	for r: Array in a[15]:
		var v: PackedInt32Array = r[0]
		var b := Building.new()
		b.id = v[0]
		b.kind = v[1]
		b.team = v[2]
		b.x = v[3]
		b.y = v[4]
		b.dir = v[5]
		b.hp = v[6]
		b.prog = v[7]
		b.cd = v[8]
		b.rr = v[9]
		b.recipe = v[10]
		b.n = v[11]
		b.aim = v[12]
		b.it = r[1]
		b.pos = r[2]
		b.inv = r[3]
		b.out = r[4]
		s.buildings[b.id] = b
		s.list.append(b)
		var n: int = D.SIZE[b.kind]
		for j in range(b.y, b.y + n):
			for i in range(b.x, b.x + n):
				s.grid[j * W + i] = b.id
	var ul: PackedInt32Array = a[16]
	for i in range(0, ul.size(), 10):
		var u := Bot.new()
		u.id = ul[i]
		u.kind = ul[i + 1]
		u.team = ul[i + 2]
		u.x = ul[i + 3]
		u.y = ul[i + 4]
		u.px = u.x
		u.py = u.y
		u.fx = 1 if u.team == 0 else -1
		u.hp = ul[i + 5]
		u.cd = ul[i + 6]
		u.order = ul[i + 7]
		u.tk = ul[i + 8]
		u.tid = ul[i + 9]
		s.bots.append(u)
	var dl: PackedInt64Array = a[17]
	for i in range(0, dl.size(), 10):
		var d := Drone.new()
		d.pid = dl[i]
		d.team = dl[i + 1]
		d.x = dl[i + 2]
		d.y = dl[i + 3]
		d.px = d.x
		d.py = d.y
		d.tx = dl[i + 4]
		d.ty = dl[i + 5]
		d.hp = dl[i + 6]
		d.down = dl[i + 7]
		d.cd = dl[i + 8]
		d.hurt = dl[i + 9]
		s.drones.append(d)
	var sl: PackedInt32Array = a[18]
	for i in range(0, sl.size(), 5):
		var c := Scrap.new()
		c.id = sl[i]
		c.x = sl[i + 1]
		c.y = sl[i + 2]
		c.amount = sl[i + 3]
		c.ttl = sl[i + 4]
		s.scraps.append(c)
	for f: PackedInt32Array in a[19]:
		s.fields.append(f)
	s.rev = 1
	return s

func pack() -> PackedByteArray:
	return var_to_bytes(save()).compress(FileAccess.COMPRESSION_DEFLATE)

static func unpack(bytes: PackedByteArray) -> BeltSim:
	var raw := bytes.decompress_dynamic(1 << 24, FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():
		return null
	var v: Variant = bytes_to_var(raw)
	return restore(v) if v is Array and (v as Array).size() == 20 else null

func checksum() -> int:
	return hash(var_to_bytes(save(false)))
