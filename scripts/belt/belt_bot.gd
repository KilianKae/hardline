class_name BeltBot
extends RefCounted
## A bot commander: it runs one Beltline team, on the host only, with the
## same commands a person sends. It plans whole production lines (miners ->
## smelter -> factory / press -> towers) in a copy of the sim, saves up for
## one, lays it piece by piece at its skill's pace, mends what gets shot,
## gathers an army and marches when it is big enough, and flies its drone
## to the scrap.

const D = preload("res://scripts/belt/belt_data.gd")
const Op = BeltSim.Op

## Ticks between two building pieces, ticks between plans, how big the first
## wave is (metal), how much each next one grows (percent).
const PACE := [16, 7, 3]
const PLAN_EVERY := [200, 90, 40]
const FIRST_WAVE := [40, 64, 96]
const WAVE_GROWTH := [112, 118, 125]
## Bots of a wave at most (metal).
const WAVE_MAX := [180, 380, 700]
## No bot factory before this tick: beginners need the time to look round.
const PEACE := [2200, 1000, 0]
const ORDER := [
	["eco", "tower", "runner", "eco", "gunner", "tower", "magnet", "runner", "arc", "eco", "crusher", "tower"],
	["eco", "runner", "tower", "gunner", "magnet", "eco", "tower", "crusher", "arc", "runner", "tower", "gunner", "eco"],
	["runner", "eco", "tower", "eco", "gunner", "magnet", "tower", "crusher", "arc", "eco", "gunner", "tower", "crusher", "runner"],
]

var pid := -1
var team := 0
var skill := 1
var chains: Array = []        # [{name, cmds}]
var _queue: Array = []
var _pending := {}            # the plan it saves up for
var _pending_age := 0
var _next := 0
var _wait := 40
var _pace := 0
var _wave := 0
var _last_attack := 0
var _failed := {}
var _nests := 0
var _magnets := 0
var _rallied := false
var _rng := RandomNumberGenerator.new()
## Plan on a worker thread (the game; tests plan in place).
var threaded := false
var _task := -1
var _draft_what := ""
var _drafted := {}

func _init(team_: int, skill_: int, seed_: int) -> void:
	team = team_
	pid = -1 - team_
	skill = clampi(skill_, 0, 2)
	_wave = FIRST_WAVE[skill]
	_rng.seed = seed_

func fwd() -> int:
	return 1 if team == 0 else -1

## This tick's commands, each [pid, op, ...].
func think(sim: BeltSim) -> Array:
	var out: Array = []
	if sim.winner >= 0:
		return out
	if not _rallied:
		_rallied = true
		var c := sim.core(team)
		var at := Vector2i(c.x + 1 + 12 * fwd(), c.y + 1)
		for k in range(8):
			if sim.map.at(at.x, at.y) != BeltMap.T.ROCK:
				break
			at.x -= fwd()
		out.append([pid, Op.RALLY, at.x, at.y])
	_pace -= 1
	if _pace <= 0 and not _queue.is_empty():
		_pace = PACE[skill]
		var c: Array = _queue[0]
		if int(sim.metal[team]) >= _price(sim, c):
			_queue.pop_front()
			var cmd: Array = [pid]
			cmd.append_array(c)
			out.append(cmd)
	_wait -= 1
	if _wait <= 0 and _queue.is_empty():
		_wait = PLAN_EVERY[skill]
		_plan(sim)
	if sim.tick % 60 == 30 + team * 5:
		_mend(sim)
	if sim.tick % 20 == 7 + team:
		_command(sim, out)
	if sim.tick % 8 == 2 + team:
		out.append(_fly(sim))
	return out

func _price(sim: BeltSim, c: Array) -> int:
	if int(c[0]) == Op.BUILD:
		return D.COST[int(c[1])]
	if int(c[0]) == Op.LINE:
		var n := 0
		var data: PackedInt32Array = c[1]
		for i in range(0, data.size() - 3, 4):
			if sim.at(data[i], data[i + 1]) == null:
				n += int(D.COST[data[i + 3]])
		return n
	return 0

# --- Planning ---------------------------------------------------------------------------------------

func _plan(sim: BeltSim) -> void:
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			stop()
			_take_draft()
		return
	if not _pending.is_empty():
		_pending_age += 1
		if int(sim.metal[team]) >= int(_pending.cost):
			_queue = (_pending.cmds as Array).duplicate()
			chains.append(_pending)
			_pending = {}
			_wait = 10
		elif _pending_age * int(PLAN_EVERY[skill]) > 1600:
			_pending = {}
		return
	var order: Array = ORDER[skill]
	var what: String = order[_next % order.size()]
	# Losing at home: towers before anything else.
	if sim.army(1 - team, 1) > sim.army(team) + 3 and _nests < 1 + sim.tick / 3000:
		what = "tower"
	else:
		_next += 1
	if int(_failed.get(what, 0)) >= 3:
		return
	if what == "magnet":
		_magnets += 1
		if _magnets > 2:
			return
	if sim.tick < int(PEACE[skill]) and what in ["runner", "gunner", "crusher"]:
		_next -= 1
		return
	_draft_what = what
	var copy := sim.clone()
	if threaded:
		BeltSim.rim(1)
		BeltSim.rim(2)
		BeltSim.rim(3)
		_task = WorkerThreadPool.add_task(func() -> void: _drafted = _draft(copy, what))
		return
	_drafted = _draft(copy, what)
	_take_draft()

func _take_draft() -> void:
	if _drafted.is_empty():
		_failed[_draft_what] = int(_failed.get(_draft_what, 0)) + 1
		return
	_pending = _drafted
	_drafted = {}
	_pending_age = 0

## Before it is dropped: no thread may outlive it.
func stop() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

class Draft:
	var sim: BeltSim
	var team := 0
	var cmds: Array = []
	var ok := true

	func run(c: Array) -> void:
		sim.apply(1, c, team)
		cmds.append(c)

	func put(kind: int, at: Vector2i, arg := 0) -> bool:
		if at.x < 0 or not sim.can_place(team, kind, at.x, at.y):
			ok = false
			return false
		run([BeltSim.Op.BUILD, kind, at.x, at.y, arg])
		return true

	func link(a: Vector2i, b: Vector2i) -> bool:
		var path := BeltPlan.route(sim, team, a, b)
		if path.is_empty():
			ok = false
			return false
		run(BeltPlan.line_cmd(path))
		return true

func _draft(sim: BeltSim, what: String) -> Dictionary:
	var d := Draft.new()
	d.sim = sim.clone()
	d.sim.free = true
	d.team = team
	var c := sim.core(team)
	var home := Vector2i(c.x + 1, c.y + 1)
	match what:
		"eco": _draft_eco(d, home)
		"runner": _draft_army(d, home, D.B.RUNNER, 3)
		"gunner": _draft_army(d, home, D.B.GUNNER, 2)
		"crusher": _draft_army(d, home, D.B.CRUSHER, 2)
		"tower": _draft_tower(d, sim, home)
		"arc": _draft_arc(d, sim, home)
		"magnet":
			d.put(D.K.MAGNET, BeltPlan.site(d.sim, team, D.K.MAGNET, home + Vector2i(10 * fwd(), _rng.randi_range(-3, 3)), 0, 6))
	if not d.ok or d.cmds.is_empty():
		return {}
	var cost := 0
	for cmd: Array in d.cmds:
		cost += _price(sim, cmd)
	return {"name": what, "cmds": d.cmds, "cost": cost}

## Miners on a field and a smelter for them; the smelter's place, (-1, -1): no.
func _draft_plates(d: Draft, ore: int, miners: int, toward: Vector2i) -> Vector2i:
	var row := BeltPlan.mining_row(d.sim, team, ore, miners, toward)
	if row.is_empty() or int(row.ore) < miners * 2:
		d.ok = false
		return Vector2i(-1, -1)
	for c: Array in row.cmds:
		d.run(c)
	var exit: Vector2i = row.exit
	var at := BeltPlan.site(d.sim, team, D.K.SMELTER, (exit * 2 + toward) / 3, 1)
	if not d.put(D.K.SMELTER, at) or not d.link(exit, at):
		return Vector2i(-1, -1)
	return at

func _draft_eco(d: Draft, home: Vector2i) -> void:
	var ore := BeltMap.T.IRON if _rng.randi() % 3 > 0 else BeltMap.T.COPPER
	var at := _draft_plates(d, ore, 4, home)
	if at.x >= 0:
		d.link(at, home)

func _draft_army(d: Draft, home: Vector2i, bot: int, miners: int) -> void:
	var spot := home + Vector2i((5 + _rng.randi_range(0, 4)) * fwd(), _rng.randi_range(-7, 7))
	var iron := _draft_plates(d, BeltMap.T.IRON, miners, spot)
	if iron.x < 0:
		return
	var at := BeltPlan.site(d.sim, team, D.K.FACTORY, (spot * 2 + iron) / 3, 1)
	if not d.put(D.K.FACTORY, at, bot) or not d.link(iron, at):
		return
	if int(D.BOT_COPPER[bot]) > 0:
		var copper := _draft_plates(d, BeltMap.T.COPPER, miners, at)
		if copper.x >= 0:
			d.link(copper, at)

## A splitter with three gun towers round it, fed by a press (the one that
## is there already, or a line of its own).
func _draft_tower(d: Draft, sim: BeltSim, home: Vector2i) -> void:
	var y := home.y + int([-3, 4, -8, 9, 0, -12, 13][_nests % 7])
	var near := Vector2i(home.x + (9 + (_nests % 3) * 2) * fwd(), clampi(y, 3, BeltMap.H - 4))
	var hub := _nest_site(d, near)
	if hub.x < 0:
		d.ok = false
		return
	d.put(D.K.SPLITTER, hub)
	for o: Vector2i in [Vector2i(fwd(), 0), Vector2i(0, 1), Vector2i(0, -1)]:
		d.put(D.K.TURRET, hub + o)
	var press := _nearest(sim, D.K.PRESS, hub)
	if press != null and _nests % 3 != 0:
		if d.link(Vector2i(press.x, press.y), hub):
			_nests += 1
		return
	var plates := _draft_plates(d, BeltMap.T.IRON, 2, hub)
	if plates.x < 0:
		return
	var at := BeltPlan.site(d.sim, team, D.K.PRESS, (plates + hub) / 2, 1)
	if d.put(D.K.PRESS, at) and d.link(plates, at) and d.link(at, hub):
		_nests += 1

func _nest_site(d: Draft, near: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in range(maxi(3, near.y - 7), mini(BeltMap.H - 3, near.y + 8)):
		for x in range(maxi(3, near.x - 7), mini(BeltMap.W - 3, near.x + 8)):
			var q := (x - near.x) * (x - near.x) + (y - near.y) * (y - near.y)
			if q >= best_d:
				continue
			var ok := true
			for j in range(-2, 3):
				for i in range(-2, 3):
					if d.sim.at(x + i, y + j) != null or d.sim.map.at(x + i, y + j) != BeltMap.T.GROUND:
						ok = false
						break
				if not ok:
					break
			if ok and BeltMap.in_zone(team, x - 1, 3):
				best = Vector2i(x, y)
				best_d = q
	return best

func _draft_arc(d: Draft, sim: BeltSim, home: Vector2i) -> void:
	var at := BeltPlan.site(d.sim, team, D.K.TESLA, home + Vector2i((10 + _rng.randi_range(0, 3)) * fwd(), _rng.randi_range(-5, 5)), 1)
	if not d.put(D.K.TESLA, at):
		return
	var plates := _draft_plates(d, BeltMap.T.COPPER, 1, at)
	if plates.x >= 0:
		d.link(plates, at)

func _nearest(sim: BeltSim, kind: int, to: Vector2i) -> BeltSim.Building:
	var best: BeltSim.Building = null
	var best_d := 1 << 30
	for b in sim.list:
		if b.team == team and b.kind == kind:
			var q := (b.x - to.x) * (b.x - to.x) + (b.y - to.y) * (b.y - to.y)
			if q < best_d:
				best_d = q
				best = b
	return best

## Puts back what the enemy shot.
func _mend(sim: BeltSim) -> void:
	if not _queue.is_empty():
		return
	for ch: Dictionary in chains:
		for c: Array in ch.cmds:
			if int(c[0]) == Op.BUILD:
				if sim.at(int(c[2]), int(c[3])) == null and sim.can_place(team, int(c[1]), int(c[2]), int(c[3])):
					_queue.append(c)
			elif int(c[0]) == Op.LINE:
				var data: PackedInt32Array = c[1]
				var lost := PackedInt32Array()
				for i in range(0, data.size() - 3, 4):
					if sim.at(data[i], data[i + 1]) == null:
						lost.append_array(data.slice(i, i + 4))
				if not lost.is_empty():
					_queue.append([Op.LINE, lost])
			if _queue.size() >= 4:
				return

# --- Fighting ----------------------------------------------------------------------------------------

func _command(sim: BeltSim, out: Array) -> void:
	var worth := 0
	var home := 0
	for b in sim.bots:
		if b.team == team and b.order == 0:
			worth += D.bot_value(b.kind)
			home += 1
	var full := sim.army(team) >= D.TEAM_CAP - 4
	var bored := sim.tick - _last_attack > 2600 and worth >= 24
	if home > 0 and (worth >= _wave or full or bored):
		out.append([pid, Op.ATTACK])
		_last_attack = sim.tick
		_wave = mini(WAVE_MAX[skill], _wave * int(WAVE_GROWTH[skill]) / 100 + 4)

## Where its drone goes: scrap it can reach alive, else over its own front.
func _fly(sim: BeltSim) -> Array:
	var d := sim.drone(pid)
	var c := sim.core(team)
	var tx := c.cx() + 7 * D.U * fwd()
	var ty := c.cy()
	if d != null:
		var best := 1 << 60
		var bold: int = [2, 6, 10][skill]
		for s in sim.scraps:
			var over := (s.x / D.U - BeltMap.W / 2) * fwd()
			if over > bold:
				continue
			var q := (s.x - d.x) * (s.x - d.x) + (s.y - d.y) * (s.y - d.y)
			if q < best and (skill == 0 or not _hot(sim, s.x, s.y)):
				best = q
				tx = s.x
				ty = s.y
		if best == 1 << 60:
			for b in sim.list:
				if b.team == team and b.hp < int(D.HP[b.kind]) and b.kind != D.K.CORE:
					tx = b.cx() - D.U * fwd()
					ty = b.cy()
					break
	return [pid, Op.MOVE, tx, ty]

## Enemy guns reach that spot.
func _hot(sim: BeltSim, x: int, y: int) -> bool:
	var n := 0
	for u in sim.bots:
		if u.team != team and BeltSim._near(u.x, u.y, x, y, 5 * D.U):
			n += 1
			if n > 2:
				return true
	for b in sim.list:
		if b.team != team and (b.kind == D.K.TURRET or b.kind == D.K.TESLA or b.kind == D.K.CORE) and BeltSim._near(b.cx(), b.cy(), x, y, 8 * D.U):
			return true
	return false
