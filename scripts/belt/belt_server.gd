class_name BeltServer
extends RefCounted
## The Beltline host's authority (lives on the host's scene). It owns the
## roster and the one true BeltSim, and turns what people and bot commanders
## ask for into numbered ticks:
##
##   BL_TICK   20 Hz, reliable: the tick's commands. Every peer runs the same
##             sim on them, so belts, bots and shots never cross the network.
##   sum       every SUM_TICKS the tick carries the host's checksum; a peer
##             that gets another one asks for BL_STATE (the whole war, a few
##             KB packed) and carries on from there.
##
## Phases: LOBBY (choose sides) -> PLAY -> OVER (the report) -> PLAY ... A
## side without people is run by a BeltBot. People may join any time: they
## get the state in their WELCOME, and take a bot commander's side over with
## everything it has built.

enum Phase { LOBBY, PLAY, OVER }

const D = preload("res://scripts/belt/belt_data.gd")
const FRAMES := 60 / D.TPS
const SUM_TICKS := 40
const OVER_TIME := 45.0
const CMDS_PER_TICK := 24
const LINE_MAX := 400
## A bot commander's extra metal per 5 s for every person past the first on
## the other side, by skill, and its own edge.
const EXTRA_PER_FOE := [3, 6, 10]
const EDGE := [0, 0, 5]

class Rec:
	var id := 0
	var name := ""
	var team := 0

var scene: Node
var sim: BeltSim
var phase := Phase.LOBBY
var players := {}
var left := 0.0
var coop := false
var skill := 1
## Host scene: called after every tick it ran.
var stepped := Callable()
var ladder_level := -1
var _brains := [null, null]
var _cmds: Array = []
var _moves := {}
var _count := {}
var _asked := {}
var _frame := 0
var _seed := 0
var _had_people := false
var _rng := RandomNumberGenerator.new()
var stats := {"ticks": 0, "cmds": 0, "rejected": 0, "resyncs": 0, "wars": 0, "bytes": 0, "late": 0}

func _init(s: Node) -> void:
	scene = s
	_rng.randomize()
	BeltConfig.ensure()
	coop = BeltConfig.coop and not BeltConfig.is_quick()
	skill = BeltConfig.bot_skill()
	_seed = BeltConfig.first_seed if BeltConfig.first_seed >= 0 else _rng.randi() % 100000

func shutdown() -> void:
	for b: BeltBot in _brains:
		if b != null:
			b.stop()
	_brains = [null, null]

# --- Who plays ----------------------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.BL_CMD: _on_cmd(from, msg)
		Proto.BL_MOVE:
			if players.has(from):
				_moves[from] = msg[1]
		Proto.BL_SEAT: seat(from, int(msg[1]))
		Proto.BL_RESYNC:
			# At most one a second each: the state is the big message here.
			if players.has(from) and phase != Phase.LOBBY and Net.now() - float(_asked.get(from, -9.0)) > 1.0:
				_asked[from] = Net.now()
				stats.resyncs += 1
				print("[belt-host] %s asked for the state at tick %d (host %d)" % [players[from].name, int(msg[1]), sim.tick])
				Net.send_to(from, [Proto.BL_STATE, sim.pack()])

func add_local(id: int, pname: String) -> void:
	_add(id, pname)
	send_lobby()

func _add(id: int, pname: String) -> Rec:
	var r := Rec.new()
	r.id = id
	r.name = pname
	r.team = _side_for_new()
	players[id] = r
	print("[belt-host] %s joined %s (%d players)" % [pname, D.TEAM_NAMES[r.team], players.size()])
	return r

func on_team(team: int) -> int:
	var n := 0
	for r: Rec in players.values():
		if r.team == team:
			n += 1
	return n

func _side_for_new() -> int:
	if coop:
		return 0
	return 0 if on_team(0) <= on_team(1) else 1

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if players.size() >= Net.MAX_PLAYERS:
		Net.refuse(from, "Every seat is taken")
		return
	_had_people = true
	Net.accept(from)
	var r := _add(from, Settings.clean_name(pname))
	# The state first, then every tick after it: nothing is missed between.
	Net.send_to(from, [Proto.WELCOME, from, Proto.PROTOCOL, {"game": "belt", "lobby": lobby(),
		"state": sim.pack() if phase != Phase.LOBBY else PackedByteArray()}])
	if phase == Phase.PLAY:
		stats.late += 1
		_cmds.append([from, BeltSim.Op.JOIN, r.team])
		_staff()
	send_lobby()

func remove_player(id: int) -> void:
	if not players.has(id):
		return
	players.erase(id)
	_moves.erase(id)
	Net.broadcast([Proto.LEFT, id])
	if phase == Phase.PLAY:
		_cmds.append([id, BeltSim.Op.LEAVE])
		_staff()
	send_lobby()

func seat(id: int, team: int) -> void:
	var r: Rec = players.get(id)
	if r == null or phase != Phase.LOBBY or coop:
		return
	r.team = clampi(team, 0, 1)
	send_lobby()

func set_mode(coop_: bool) -> void:
	if phase != Phase.LOBBY:
		return
	coop = coop_
	BeltConfig.coop = coop
	var i := 0
	for r: Rec in players.values():
		r.team = 0 if coop else i % 2
		i += 1
	send_lobby()

func set_skill(s: int) -> void:
	if phase == Phase.LOBBY:
		skill = clampi(s, 0, 2)
		BeltConfig.skill = skill
		send_lobby()

func lobby() -> Dictionary:
	var rows: Array = []
	for r: Rec in players.values():
		rows.append([r.id, r.name, r.team])
	return {"players": rows, "phase": phase, "coop": coop, "skill": skill, "quick": BeltConfig.is_quick(),
		"bots": [_brains[0] != null or on_team(0) == 0, _brains[1] != null or on_team(1) == 0]}

func send_lobby() -> void:
	Net.broadcast([Proto.BL_LOBBY, lobby()])

## A bot commander for every side without people, none for the others.
func _staff() -> void:
	for t in range(2):
		var people := on_team(t)
		if people > 0 and _brains[t] != null:
			(_brains[t] as BeltBot).stop()
			_brains[t] = null
			_cmds.append([-1 - t, BeltSim.Op.LEAVE])
		elif people == 0 and _brains[t] == null:
			var b := BeltBot.new(t, skill, _rng.randi())
			b.threaded = true
			_brains[t] = b
			_cmds.append([-1 - t, BeltSim.Op.JOIN, t])

# --- A war -----------------------------------------------------------------------------------------------

func start_war() -> void:
	shutdown()
	_cmds.clear()
	_moves.clear()
	sim = BeltSim.new()
	sim.start(BeltMap.generate(_seed))
	for t in range(2):
		if on_team(t) == 0:
			sim.bonus[t] = int(EDGE[skill]) + int(EXTRA_PER_FOE[skill]) * maxi(0, on_team(1 - t) - 1)
	for r: Rec in players.values():
		sim.apply(r.id, [BeltSim.Op.JOIN, r.team])
	_staff()
	phase = Phase.PLAY
	stats.wars += 1
	print("[belt-host] war %d on \"%s\" (seed %d): %d v %d people, bots %s" % [stats.wars, sim.map.name, _seed, on_team(0), on_team(1), BeltConfig.SKILL_NAMES[skill]])
	_seed = (_seed * 7 + 7919) % 1000003
	Net.broadcast([Proto.BL_STATE, sim.pack()])
	send_lobby()

func _on_cmd(from: int, msg: Array) -> void:
	if not players.has(from) or phase != Phase.PLAY:
		return
	var n := int(_count.get(from, 0)) + 1
	_count[from] = n
	var op := int(msg[1])
	var a := int(msg[2])
	var b := int(msg[3])
	var c := int(msg[4])
	var d := int(msg[5])
	var data: PackedFloat32Array = msg[6]
	if n > CMDS_PER_TICK or data.size() > LINE_MAX or absi(a) > 100000 or absi(b) > 100000 or absi(c) > 100000 or absi(d) > 100000:
		stats.rejected += 1
		return
	match op:
		BeltSim.Op.BUILD: _cmds.append([from, op, a, b, c, d])
		BeltSim.Op.REMOVE, BeltSim.Op.RALLY: _cmds.append([from, op, a, b])
		BeltSim.Op.RECIPE: _cmds.append([from, op, a, b, c])
		BeltSim.Op.ATTACK, BeltSim.Op.RETREAT: _cmds.append([from, op])
		BeltSim.Op.LINE:
			var line := PackedInt32Array()
			for f in data:
				line.append(clampi(int(f), -1, 1000))
			_cmds.append([from, op, line])
		_:
			stats.rejected += 1
			return
	stats.cmds += 1

## Called at 60 Hz by the host's scene.
func tick_once() -> void:
	if phase == Phase.LOBBY:
		return
	if phase == Phase.OVER:
		left -= 1.0 / 60.0
		if left <= 0.0 and not Party.active():
			start_war()
			return
	_frame += 1
	if _frame < FRAMES:
		return
	_frame = 0
	for i in range(BeltConfig.speed):
		_run_tick()

func _run_tick() -> void:
	for id: int in _moves:
		var p: Vector2 = _moves[id]
		_cmds.append([id, BeltSim.Op.MOVE, int(clampf(p.x, 0.0, 65536.0)), int(clampf(p.y, 0.0, 65536.0))])
	_moves.clear()
	_count.clear()
	if phase == Phase.PLAY:
		for b: BeltBot in _brains:
			if b != null:
				_cmds.append_array(b.think(sim))
	var cmds := _cmds
	_cmds = []
	sim.step(cmds)
	stats.ticks += 1
	Net.broadcast([Proto.BL_TICK, sim.tick, cmds, sim.checksum() if sim.tick % SUM_TICKS == 0 else 0], true, Net.local_id)
	if stepped.is_valid():
		stepped.call()
	if sim.winner >= 0 and phase == Phase.PLAY:
		_finish()

func _finish() -> void:
	phase = Phase.OVER
	left = OVER_TIME
	for b: BeltBot in _brains:
		if b != null:
			b.stop()
	var report := {"winner": sim.winner, "seconds": sim.seconds(), "stats": [Array(sim.stats[0]), Array(sim.stats[1])], "map": sim.map.name}
	Net.broadcast([Proto.BL_END, report])
	print("[belt-host] %s after %d:%02d, stats %s" % ["a draw" if sim.winner == 2 else D.TEAM_NAMES[sim.winner] + " wins", sim.seconds() / 60, sim.seconds() % 60, sim.stats])
	var me: Rec = players.get(Net.local_id)
	if BeltConfig.is_quick() and not _had_people and players.size() == 1 and me != null and sim.winner < 2:
		ladder_level = SkillLadder.report(BeltConfig.LADDER_ID, sim.winner == me.team)
		skill = BeltConfig.bot_skill()
	send_lobby()

## The host, after a war: the same people again, or back to choosing sides.
func rematch() -> void:
	if phase == Phase.OVER:
		start_war()

func to_lobby() -> void:
	if phase == Phase.OVER:
		shutdown()
		phase = Phase.LOBBY
		send_lobby()

func summary() -> String:
	return "wars %d ticks %d cmds %d rejected %d resyncs %d late %d players %d" % [stats.wars, stats.ticks, stats.cmds, stats.rejected, stats.resyncs, stats.late, players.size()]
